#include "SoloqTeam.hpp"

#include "ArenaTeam.h"
#include "ArenaTeamMgr.h"
#include "CharacterCache.h"
#include "DatabaseEnv.h"
#include "Log.h"
#include "ObjectAccessor.h"
#include "Player.h"
#include "SharedDefines.h"
#include "Types.hpp"

#include <algorithm>
#include <string>
#include <vector>

#include <fmt/ranges.h>

namespace arenacraft::soloq
{
namespace
{
constexpr uint16 GoldSeatMmr    = tuning::InitialMmr + 150;
constexpr uint16 DiamondSeatMmr = tuning::InitialMmr + 250;

void RefreshSoloqMemberFields(Player& player, uint8 slot, ArenaTeamMember const& member)
{
  player.SetArenaTeamInfoField(slot, ARENA_TEAM_GAMES_WEEK, member.WeekGames);
  player.SetArenaTeamInfoField(slot, ARENA_TEAM_GAMES_SEASON, member.SeasonGames);
  player.SetArenaTeamInfoField(slot, ARENA_TEAM_WINS_SEASON, member.SeasonWins);
  player.SetArenaTeamInfoField(slot, ARENA_TEAM_PERSONAL_RATING, member.PersonalRating);
}
} // namespace

ArenaTeam* FindSoloqTeam(Player* player)
{
  if (!player)
    return nullptr;

  return sArenaTeamMgr->GetArenaTeamByCaptain(player->GetGUID(), ARENA_TYPE_5v5);
}

bool CreateSoloqTeam(Player* player)
{
  if (!player || player->GetArenaTeamId(ARENA_SLOT_5v5) != 0)
    return false;

  ArenaTeam*        team = new ArenaTeam();
  std::string const name = std::string(player->GetName()) + "'s SoloQ";
  if (!team->Create(player->GetGUID(), ARENA_TYPE_5v5, name, 0, 0, 0, 0, 0))
  {
    delete team;
    return false;
  }

  sArenaTeamMgr->AddArenaTeam(team);

  ArenaTeamStats stats = team->GetStats();
  stats.Rating         = static_cast<uint16>(tuning::InitialRating);
  team->SetArenaTeamStats(stats);

  if (ArenaTeamMember* member = team->GetMember(player->GetGUID()))
  {
    member->PersonalRating   = static_cast<uint16>(tuning::InitialRating);
    member->MatchMakerRating = static_cast<uint16>(tuning::InitialMmr);

    // Populate the client's PvP-pane fields too; AddMember only sets id/type.
    RefreshSoloqMemberFields(*player, team->GetSlot(), *member);
  }

  team->SaveToDB(true);
  team->NotifyStatsChanged();
  return true;
}

bool ResetSoloqTeam(Player* player)
{
  ArenaTeam* team = FindSoloqTeam(player);
  if (!team)
    return false;

  ArenaTeamStats stats = team->GetStats();
  stats.Rating         = static_cast<uint16>(tuning::InitialRating);
  stats.WeekGames      = 0;
  stats.WeekWins       = 0;
  stats.SeasonGames    = 0;
  stats.SeasonWins     = 0;

  // Mirror ArenaTeam::FinishGame: rank is 1 + the number of teams of this type
  // with a strictly higher rating.
  stats.Rank = 1;
  for (auto itr = sArenaTeamMgr->GetArenaTeamMapBegin(); itr != sArenaTeamMgr->GetArenaTeamMapEnd(); ++itr)
    if (itr->second->GetType() == team->GetType() && itr->second->GetStats().Rating > stats.Rating)
      ++stats.Rank;

  if (ArenaTeamMember* member = team->GetMember(player->GetGUID()))
  {
    // Keep MatchMakerRating/MaxMMR: only the visible rating is reset.
    member->PersonalRating = static_cast<uint16>(tuning::InitialRating);
    member->WeekGames      = 0;
    member->WeekWins       = 0;
    member->SeasonGames    = 0;
    member->SeasonWins     = 0;

    RefreshSoloqMemberFields(*player, team->GetSlot(), *member);
  }

  team->SetArenaTeamStats(stats);
  team->SaveToDB(true);
  team->NotifyStatsChanged();
  return true;
}

std::optional<SoloqResetResult> ResetSoloqLadder(bool seedSeats)
{
  std::vector<uint32> goldAccounts;
  std::vector<uint32> diamondAccounts;
  if (seedSeats)
  {
    if (!LoginDatabase.Query("SELECT table_name FROM information_schema.tables "
                             "WHERE table_schema = DATABASE() AND table_name = 'account_seat'"))
    {
      LOG_ERROR("server", "SoloQ: cannot use tournament seats; check the auth DB account_seat table.");
      return std::nullopt;
    }

    // Include a sentinel so an empty seat table can be distinguished from a failed query.
    QueryResult seats = LoginDatabase.Query(
        "SELECT account_id, tier FROM account_seat UNION ALL SELECT NULL, NULL ORDER BY account_id");
    if (!seats)
      return std::nullopt;

    do
    {
      Field* fields = seats->Fetch();
      if (fields[0].IsNull())
        continue;

      uint32 const           account = fields[0].Get<uint32>();
      std::string_view const tier    = fields[1].Get<std::string_view>();
      if (tier == "Gold")
        goldAccounts.push_back(account);
      else if (tier == "Diamond")
        diamondAccounts.push_back(account);
    } while (seats->NextRow());
  }

  CharacterDatabaseTransaction transaction = CharacterDatabase.BeginTransaction();
  transaction->Append("UPDATE arena_team SET rating = {}, weekGames = 0, weekWins = 0, seasonGames = 0, "
                      "seasonWins = 0, `rank` = 0 WHERE type = {}",
                      tuning::InitialRating, +ARENA_TYPE_5v5);
  transaction->Append("UPDATE arena_team_member atm JOIN arena_team at ON at.arenaTeamId = atm.arenaTeamId "
                      "SET atm.personalRating = {}, atm.weekGames = 0, atm.weekWins = 0, atm.seasonGames = 0, "
                      "atm.seasonWins = 0 WHERE at.type = {}",
                      tuning::InitialRating, +ARENA_TYPE_5v5);
  transaction->Append("REPLACE INTO character_arena_stats (guid, slot, matchMakerRating, maxMMR) "
                      "SELECT DISTINCT atm.guid, {}, {}, {} FROM arena_team_member atm "
                      "JOIN arena_team at ON at.arenaTeamId = atm.arenaTeamId WHERE at.type = {}",
                      +ARENA_SLOT_5v5, tuning::InitialMmr, tuning::InitialMmr, +ARENA_TYPE_5v5);

  auto appendSeatUpdate = [&](std::vector<uint32> const& accounts, uint16 mmr)
  {
    if (accounts.empty())
      return;

    transaction->Append("UPDATE character_arena_stats cas JOIN characters c ON c.guid = cas.guid "
                        "JOIN arena_team_member atm ON atm.guid = cas.guid "
                        "JOIN arena_team at ON at.arenaTeamId = atm.arenaTeamId "
                        "SET cas.matchMakerRating = {}, cas.maxMMR = {} "
                        "WHERE cas.slot = {} AND at.type = {} AND c.account IN ({})",
                        mmr, mmr, +ARENA_SLOT_5v5, +ARENA_TYPE_5v5, fmt::join(accounts, ", "));
  };
  appendSeatUpdate(goldAccounts, GoldSeatMmr);
  appendSeatUpdate(diamondAccounts, DiamondSeatMmr);

  // This command runs on the world thread between gameplay updates. Drain earlier
  // 5v5 writes even when the characters DB uses more than one worker.
  ArenaTeam::WaitFor5v5Writes();
  if (!CharacterDatabase.AsyncCommitTransaction(std::move(transaction)).m_future.get())
    return std::nullopt;

  SoloqResetResult result;
  for (auto itr = sArenaTeamMgr->GetArenaTeamMapBegin(); itr != sArenaTeamMgr->GetArenaTeamMapEnd(); ++itr)
  {
    ArenaTeam* team = itr->second;
    if (team->GetType() != ARENA_TYPE_5v5)
      continue;

    ++result.teams;
    ArenaTeamStats stats{};
    stats.Rating = tuning::InitialRating;
    team->SetArenaTeamStats(stats);
    for (ArenaTeamMember& member : team->GetMembers())
    {
      ++result.members;
      uint32 const account = sCharacterCache->GetCharacterAccountIdByGuid(member.Guid);
      uint16       mmr     = tuning::InitialMmr;
      if (std::ranges::binary_search(goldAccounts, account))
        mmr = GoldSeatMmr;
      else if (std::ranges::binary_search(diamondAccounts, account))
        mmr = DiamondSeatMmr;

      member.PersonalRating   = tuning::InitialRating;
      member.MatchMakerRating = mmr;
      member.MaxMMR           = mmr;
      member.WeekGames        = 0;
      member.WeekWins         = 0;
      member.SeasonGames      = 0;
      member.SeasonWins       = 0;
    }

    for (ArenaTeamMember const& member : team->GetMembers())
      if (Player* player = ObjectAccessor::FindConnectedPlayer(member.Guid))
      {
        RefreshSoloqMemberFields(*player, team->GetSlot(), member);
        team->Query(player->GetSession());
        team->SendStats(player->GetSession());
        team->Roster(player->GetSession());
      }
  }
  return result;
}

std::optional<SoloqTeamInfo> GetSoloqTeamInfo(Player* player)
{
  ArenaTeam* team = FindSoloqTeam(player);
  if (!team)
    return std::nullopt;

  ArenaTeamMember* member = team->GetMember(player->GetGUID());
  return SoloqTeamInfo{team->GetRating(), member ? member->MatchMakerRating : 0u};
}

bool ApplySoloqResult(Player* player, uint32_t rating, uint32_t mmr, bool won)
{
  if (!player)
    return false;

  ArenaTeam* team = FindSoloqTeam(player);
  if (!team)
    return false;

  ArenaTeamStats stats = team->GetStats();
  stats.Rating         = static_cast<uint16>(rating);
  stats.WeekGames += 1;
  stats.SeasonGames += 1;
  if (won)
  {
    stats.WeekWins += 1;
    stats.SeasonWins += 1;
  }

  // Mirror ArenaTeam::FinishGame: rank is 1 + the number of teams of this type
  // with a strictly higher rating.
  stats.Rank = 1;
  for (auto itr = sArenaTeamMgr->GetArenaTeamMapBegin(); itr != sArenaTeamMgr->GetArenaTeamMapEnd(); ++itr)
    if (itr->second->GetType() == team->GetType() && itr->second->GetStats().Rating > stats.Rating)
      ++stats.Rank;

  if (ArenaTeamMember* member = team->GetMember(player->GetGUID()))
  {
    member->PersonalRating   = static_cast<uint16>(rating);
    member->MatchMakerRating = static_cast<uint16>(mmr);
    if (member->MatchMakerRating > member->MaxMMR)
      member->MaxMMR = member->MatchMakerRating;

    member->WeekGames += 1;
    member->SeasonGames += 1;
    if (won)
    {
      member->WeekWins += 1;
      member->SeasonWins += 1;
    }

    // The client's PvP pane reads these player fields, so without them the
    // personal rating and record stay stale until the next login.
    RefreshSoloqMemberFields(*player, team->GetSlot(), *member);
    player->UpdateAchievementCriteria(ACHIEVEMENT_CRITERIA_TYPE_HIGHEST_PERSONAL_RATING, member->PersonalRating,
                                      team->GetType());
  }

  team->SetArenaTeamStats(stats);
  team->SaveToDB(true);
  team->NotifyStatsChanged();
  return true;
}
} // namespace arenacraft::soloq
