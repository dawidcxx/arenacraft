/*
 * This file is part of the AzerothCore Project. See AUTHORS file for Copyright information
 *
 * This program is free software; you can redistribute it and/or modify it
 * under the terms of the GNU Affero General Public License as published by the
 * Free Software Foundation; either version 3 of the License, or (at your
 * option) any later version.
 *
 * This program is distributed in the hope that it will be useful, but WITHOUT
 * ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or
 * FITNESS FOR A PARTICULAR PURPOSE. See the GNU Affero General Public License for
 * more details.
 *
 * You should have received a copy of the GNU General Public License along
 * with this program. If not, see <http://www.gnu.org/licenses/>.
 */

#include "Arena.h"
#include "ArenaTeamMgr.h"
#include "Chat.h"
#include "Composition.hpp"
#include "Group.h"
#include "GroupMgr.h"
#include "Log.h"
#include "ObjectAccessor.h"
#include "Pet.h"
#include "Player.h"
#include "ReplayPlayback.hpp"
#include "ReplayRecorder.hpp"
#include "ScriptMgr.h"
#include "Solo2v2Team.hpp"
#include "World.h"
#include "WorldSession.h"
// #include "WorldStatePackets.h"
#include <algorithm>
#include <cmath>
#include <span>
#include <vector>

namespace
{
// Arenacraft: hand each arena team its conjured supplies up front instead of
// making the mage/warlock spend the preparation window casting. A mage brings
// a Refreshment Table, a warlock a Soulwell. The object is owned by that
// player, which is what keeps the enemy team out: the generic spellcaster
// partyOnly check (GameObject::Use) and go_soulwell's own IsInSameRaidWith
// check both resolve the owner against the user's group. The per-team BG group
// built by AddPlayer is exactly the team, so this also works in cross-faction
// soloq.
enum ArenaSupply : uint8
{
  ARENA_SUPPLY_REFRESHMENT_TABLE = 0,
  ARENA_SUPPLY_SOULWELL          = 1,
  ARENA_SUPPLY_COUNT
};

constexpr uint32 ArenaSupplyEntries[ARENA_SUPPLY_COUNT] = {
    193061, // Refreshment Table
    193169, // Soulwell
};

// A tuned drop spot for a supply (world coords + orientation).
struct ArenaSupplySpawn
{
  float x;
  float y;
  float z;
  float o;
};

// Sideways offset (yards) from the team's start spot, used as the fallback for
// arenas without hand-placed coords below. The sign flips table/soulwell to
// opposite sides of the spawn so they never share a pixel.
constexpr float ArenaSupplySideOffset[ARENA_SUPPLY_COUNT] = {3.0f, -3.0f};

// Hand-placed supply spots, indexed [teamId][supply]. teamId 0 is
// TEAM_ALLIANCE (gold), 1 is TEAM_HORDE (green). Arenas not listed fall back to
// the start-position offset.
ArenaSupplySpawn const* HardcodedArenaSupply(BattlegroundTypeId bgTypeId, TeamId teamId, uint8 supply)
{
  // Ruins of Lordaeron
  static constexpr ArenaSupplySpawn RuinsOfLordaeron[PVP_TEAMS_COUNT][ARENA_SUPPLY_COUNT] = {
      // TEAM_ALLIANCE (gold)
      {
          {1273.6768f, 1736.2134f, 31.603804f, 4.6f}, // Refreshment Table
          {1282.6584f, 1737.77f, 31.603804f, 4.94f},  // Soulwell
      },
      // TEAM_HORDE (green)
      {
          {1290.0726f, 1593.9926f, 31.614182f, 1.5f}, // Refreshment Table
          {1289.4697f, 1591.8739f, 31.614182f, 1.8f}, // Soulwell
      },
  };

  // Ashamane's Fall
  static constexpr ArenaSupplySpawn AshamanesFall[PVP_TEAMS_COUNT][ARENA_SUPPLY_COUNT] = {
      // TEAM_ALLIANCE (gold)
      {
          {3543.079f, 5470.468f, 325.415f, 1.6163493f},   // Refreshment Table
          {3544.503f, 5474.466f, 325.46588f, 1.6163493f}, // Soulwell
      },
      // TEAM_HORDE (green)
      {
          {3544.575f, 5604.0713f, 325.22186f, 4.8952317f}, // Refreshment Table
          {3547.4348f, 5604.551f, 325.2226f, 4.8952317f},  // Soulwell
      },
  };

  // Empyrean Domain: on the upper decks, three yards behind the ready crystals.
  static constexpr ArenaSupplySpawn EmpyreanDomain[PVP_TEAMS_COUNT][ARENA_SUPPLY_COUNT] = {
      // TEAM_ALLIANCE (gold)
      {
          {-1177.743f, 666.5179f, 7266.1215f, 2.262626f},  // Refreshment Table
          {-1179.8643f, 664.3966f, 7265.9689f, 2.262626f}, // Soulwell
      },
      // TEAM_HORDE (green)
      {
          {-1325.2523f, 797.1205f, 7266.0807f, 5.3413534f}, // Refreshment Table
          {-1323.131f, 799.2418f, 7266.0212f, 5.3413534f},  // Soulwell
      },
  };

  switch (bgTypeId)
  {
  case BATTLEGROUND_RL:
    return &RuinsOfLordaeron[teamId][supply];
  case BATTLEGROUND_AF:
    return &AshamanesFall[teamId][supply];
  case BATTLEGROUND_ED:
    return &EmpyreanDomain[teamId][supply];
  default:
    return nullptr;
  }
}

// Returns ARENA_SUPPLY_COUNT for classes that do not bring a supply.
uint8 ArenaSupplyForClass(uint8 playerClass)
{
  switch (playerClass)
  {
  case CLASS_MAGE:
    return ARENA_SUPPLY_REFRESHMENT_TABLE;
  case CLASS_WARLOCK:
    return ARENA_SUPPLY_SOULWELL;
  default:
    return ARENA_SUPPLY_COUNT;
  }
}

// Arenacraft: arena dampening. Five minutes after the gates open (which can be
// sooner if both teams click their ready crystals) every player (and their
// pets/guardians) gains a stack of the repurposed "Positive Charge" buff (29659, see
// SpellInfoCorrections) every two minutes, up to 2: +10% damage per stack,
// +20% at the cap, that nudges stalled matches to a close. The buff is
// permanent and undispellable, so it simply rides the match out.
constexpr uint32 ARENA_DAMPENING_SPELL    = 29659;
constexpr uint32 ARENA_DAMPENING_START_MS = 5 * MINUTE * IN_MILLISECONDS;
constexpr uint32 ARENA_DAMPENING_STEP_MS  = 2 * MINUTE * IN_MILLISECONDS;
constexpr uint32 ARENA_DAMPENING_MAX      = 2;

// Arenacraft: raid target icon ids, as the client numbers them.
enum ArenaMark : uint8
{
  MARK_STAR     = 0,
  MARK_CIRCLE   = 1,
  MARK_DIAMOND  = 2,
  MARK_TRIANGLE = 3,
  MARK_MOON     = 4,
  MARK_SQUARE   = 5,
  MARK_CROSS    = 6,
  MARK_SKULL    = 7,
};

// Best-effort class colour of each mark. Classes listed with several marks try
// them in order; a class whose marks are all taken gets any free one.
std::span<uint8 const> ArenaMarksForClass(uint8 playerClass)
{
  static constexpr uint8 Skull[]      = {MARK_SKULL};
  static constexpr uint8 SkullCross[] = {MARK_SKULL, MARK_CROSS};
  static constexpr uint8 Cross[]      = {MARK_CROSS};
  static constexpr uint8 Circle[]     = {MARK_CIRCLE};
  static constexpr uint8 Star[]       = {MARK_STAR};
  static constexpr uint8 Square[]     = {MARK_SQUARE};
  static constexpr uint8 Triangle[]   = {MARK_TRIANGLE};
  static constexpr uint8 Diamond[]    = {MARK_DIAMOND};
  static constexpr uint8 Moon[]       = {MARK_MOON};

  switch (playerClass)
  {
  case CLASS_PRIEST:
    return Skull;
  case CLASS_DEATH_KNIGHT:
    return SkullCross;
  case CLASS_WARRIOR:
    return Cross;
  case CLASS_PALADIN:
    return Circle;
  case CLASS_ROGUE:
    return Star;
  case CLASS_MAGE:
  case CLASS_SHAMAN:
    return Square;
  case CLASS_HUNTER:
    return Triangle;
  case CLASS_WARLOCK:
    return Diamond;
  case CLASS_DRUID:
    return Moon;
  default:
    return {};
  }
}

// Player pets (hunter, warlock, death knight ghoul, ...) go on the cross.
constexpr uint8 ArenaPetMarks[] = {MARK_CROSS};
} // namespace

void ArenaScore::AppendToPacket(WorldPacket& data)
{
  data << PlayerGuid;

  data << uint32(KillingBlows);
  data << uint8(PvPTeamId);
  data << uint32(DamageDone);
  data << uint32(HealingDone);

  BuildObjectivesBlock(data);
}

void ArenaScore::BuildObjectivesBlock(WorldPacket& data)
{
  data << uint32(0); // Objectives Count
}

void ArenaTeamScore::BuildRatingInfoBlock(WorldPacket& data)
{
  uint32 ratingLost = std::abs(std::min(RatingChange, 0));
  uint32 ratingWon  = std::max(RatingChange, 0);

  // should be old rating, new rating, and client will calculate rating change itself
  data << uint32(ratingLost);
  data << uint32(ratingWon);
  data << uint32(MatchmakerRating);
}

void ArenaTeamScore::BuildTeamInfoBlock(WorldPacket& data) { data << TeamName; }

Arena::Arena()
{
  StartDelayTimes[BG_STARTING_EVENT_FIRST]  = BG_START_DELAY_1M;
  StartDelayTimes[BG_STARTING_EVENT_SECOND] = BG_START_DELAY_30S;
  StartDelayTimes[BG_STARTING_EVENT_THIRD]  = BG_START_DELAY_15S;
  StartDelayTimes[BG_STARTING_EVENT_FOURTH] = BG_START_DELAY_NONE;

  StartMessageIds[BG_STARTING_EVENT_FIRST]  = ARENA_TEXT_START_ONE_MINUTE;
  StartMessageIds[BG_STARTING_EVENT_SECOND] = ARENA_TEXT_START_THIRTY_SECONDS;
  StartMessageIds[BG_STARTING_EVENT_THIRD]  = ARENA_TEXT_START_FIFTEEN_SECONDS;
  StartMessageIds[BG_STARTING_EVENT_FOURTH] = ARENA_TEXT_START_BATTLE_HAS_BEGUN;
}

void Arena::UpdatePerTick(uint32 diff)
{
  // Arenacraft: a replay stage dispatches its recorded packets on the world
  // tick, not the throttled battleground update, so movement arrives at ~100 Hz
  // instead of in BATTLEGROUND_UPDATE_INTERVAL bursts.
  if (!m_ReplayPlayback)
    return;

  // Once that is over, drop the invite that kept the empty arena alive so it
  // gets deleted.
  if (!m_ReplayPlayback->update(this, diff))
  {
    m_ReplayPlayback.reset();
    DecreaseInvitedCount(TEAM_ALLIANCE);
  }
}

bool Arena::PreUpdateImpl(uint32 diff)
{
  // Arenacraft: a replay stage only drives its playback (UpdatePerTick); the
  // live arena logic below must not run for it.
  if (m_ReplayPlayback)
    return true;

  if (!m_TeamsMarked)
  {
    uint32 const teamSize = GetArenaType();
    bool const   fullRoster =
        GetPlayersCountByTeam(TEAM_ALLIANCE) >= teamSize && GetPlayersCountByTeam(TEAM_HORDE) >= teamSize;

    // Arenacraft: tell each team what it is facing as soon as the whole roster
    // is in the starting rooms. This runs before _ProcessJoin() decrements the
    // start delay, so the notice always lands before the gates open (including
    // the 15 second early start from ready crystals).
    if (IsSoloq() && !m_SoloqCompositionAnnounced && GetStatus() == STATUS_WAIT_JOIN && fullRoster)
    {
      m_SoloqCompositionAnnounced = true;
      arenacraft::soloq::announceEnemyComposition(this);
    }

    if ((GetStatus() == STATUS_WAIT_JOIN && fullRoster) || GetStatus() == STATUS_IN_PROGRESS)
      MarkTeams();
  }

  // Dampening ticks against the in-progress clock only, so the countdown before
  // the gates open (and any early start from ready crystals) does not count.
  if (GetStatus() == STATUS_IN_PROGRESS)
  {
    m_DampeningElapsedMs += diff;

    uint32 desired = 0;
    if (m_DampeningElapsedMs >= ARENA_DAMPENING_START_MS)
    {
      desired = std::min<uint32>((m_DampeningElapsedMs - ARENA_DAMPENING_START_MS) / ARENA_DAMPENING_STEP_MS + 1,
                                 ARENA_DAMPENING_MAX);
    }

    if (desired)
    {
      auto applyDampening = [desired](Unit* unit)
      {
        Aura* aura = unit->GetAura(ARENA_DAMPENING_SPELL);
        if (!aura)
          aura = unit->AddAura(ARENA_DAMPENING_SPELL, unit);

        if (aura && aura->GetStackAmount() < desired)
          aura->SetStackAmount(desired);
      };

      for (auto const& [guid, player] : GetPlayers())
      {
        applyDampening(player);

        // pets and guardians (Shadowfiend, Gargoyle, Feral Spirits, ...) deal damage too
        for (Unit* controlled : player->m_Controlled)
          if (controlled->IsAlive())
            applyDampening(controlled);
      }
    }
  }

  return true;
}

void Arena::MarkTeams()
{
  m_TeamsMarked = true;

  for (TeamId teamId : {TEAM_ALLIANCE, TEAM_HORDE})
  {
    Group* group = GetBgRaid(teamId);
    if (!group)
      continue;

    std::vector<Player*> players;
    for (auto const& [guid, player] : GetPlayers())
      if (player->GetBgTeamId() == teamId && player->GetGroup() == group)
        players.push_back(player);

    // Classes with a single colour first, so a death knight does not take the
    // priest's skull when the cross is still free.
    std::stable_sort(players.begin(), players.end(), [](Player const* l, Player const* r)
                     { return ArenaMarksForClass(l->getClass()).size() < ArenaMarksForClass(r->getClass()).size(); });

    bool used[TARGETICONCOUNT]{};
    auto mark = [&](Unit* unit, std::span<uint8 const> preferred)
    {
      uint8 icon = TARGETICONCOUNT;
      for (uint8 wanted : preferred)
        if (!used[wanted])
        {
          icon = wanted;
          break;
        }
      for (uint8 i = 0; i < TARGETICONCOUNT && icon == TARGETICONCOUNT; ++i)
        if (!used[i])
          icon = i;
      if (icon == TARGETICONCOUNT)
        return;

      used[icon] = true;
      group->SetTargetIcon(icon, ObjectGuid::Empty, unit->GetGUID());
    };

    for (Player* player : players)
      mark(player, ArenaMarksForClass(player->getClass()));

    for (Player* player : players)
      if (Pet* pet = player->GetPet())
        mark(pet, ArenaPetMarks);
  }
}

void Arena::AddPlayer(Player* player)
{
  Battleground::AddPlayer(player);
  PlayerScores.emplace(player->GetGUID().GetCounter(), new ArenaScore(player->GetGUID(), player->GetBgTeamId()));

  UpdateArenaWorldState();

  Group* group = player->GetGroup();
  if (group)
  {
    // Hackfix for crossfaction arenas, recreate group when joining
    // Without this, players in a crossfaction arena group would not be able to cast beneficial spells on their
    // teammates

    std::vector<Player*> members;
    bool                 isCrossfaction = false;
    for (Group::member_citerator mitr = group->GetMemberSlots().begin(); mitr != group->GetMemberSlots().end(); ++mitr)
    {
      Player* member = ObjectAccessor::FindPlayer(mitr->guid);
      if (!member || member->GetGUID() == player->GetGUID())
      {
        continue;
      }
      members.push_back(member);
      if (member->GetTeamId(true) != player->GetTeamId(true))
      {
        isCrossfaction = true;
      }
    }

    if (isCrossfaction)
    {
      for (Player* member : members)
      {
        member->RemoveFromGroup();
      }
      group->Disband();

      group = new Group();
      SetBgRaid(player->GetBgTeamId(), group);
      group->Create(player);
      sGroupMgr->AddGroup(group);
      for (Player* member : members)
      {
        group->AddMember(member);
      }
    }
  }

  // Arenacraft: drop the team's conjured supply as soon as the class that
  // brings it is in. Owned by that player so only their own team can use it.
  if (uint8 supply = ArenaSupplyForClass(player->getClass()); supply < ARENA_SUPPLY_COUNT)
  {
    TeamId teamId = player->GetBgTeamId();
    if (!m_TeamSuppliesSpawned[teamId][supply])
    {
      m_TeamSuppliesSpawned[teamId][supply] = true;

      ArenaSupplySpawn spot{};
      if (ArenaSupplySpawn const* hardcoded = HardcodedArenaSupply(GetBgTypeID(), teamId, supply))
      {
        spot = *hardcoded;
      }
      else
      {
        Position const* start = GetTeamStartPosition(teamId);
        spot.o                = start->GetOrientation();
        spot.x                = start->GetPositionX() - std::sin(spot.o) * ArenaSupplySideOffset[supply];
        spot.y                = start->GetPositionY() + std::cos(spot.o) * ArenaSupplySideOffset[supply];
        spot.z                = start->GetPositionZ();
      }

      if (GameObject* go = GetBgMap()->SummonGameObject(ArenaSupplyEntries[supply], spot.x, spot.y, spot.z, spot.o,
                                                        0.0f, 0.0f, 0.0f, 0.0f, 0, true))
        go->SetOwnerGUID(player->GetGUID());
    }
  }
}

void Arena::RemovePlayer(Player* /*player*/)
{
  if (GetStatus() == STATUS_WAIT_LEAVE)
    return;

  UpdateArenaWorldState();
  CheckWinConditions();
}

void Arena::FillInitialWorldStates(WorldPacket& data)
{
  data << uint32(ARENA_WORLD_STATE_ALIVE_PLAYERS_GREEN) << uint32(GetAlivePlayersCountByTeam(TEAM_HORDE));
  data << uint32(ARENA_WORLD_STATE_ALIVE_PLAYERS_GOLD) << uint32(GetAlivePlayersCountByTeam(TEAM_ALLIANCE));
}

void Arena::UpdateArenaWorldState()
{
  UpdateWorldState(ARENA_WORLD_STATE_ALIVE_PLAYERS_GREEN, GetAlivePlayersCountByTeam(TEAM_HORDE));
  UpdateWorldState(ARENA_WORLD_STATE_ALIVE_PLAYERS_GOLD, GetAlivePlayersCountByTeam(TEAM_ALLIANCE));
}

void Arena::HandleKillPlayer(Player* player, Player* killer)
{
  if (GetStatus() != STATUS_IN_PROGRESS)
    return;

  Battleground::HandleKillPlayer(player, killer);

  UpdateArenaWorldState();
  CheckWinConditions();
}

void Arena::RemovePlayerAtLeave(Player* player)
{
  // Arenacraft: the dampening buff is applied raw (see PreUpdateImpl), so it
  // would otherwise ride out of the arena into the world / the next match.
  player->RemoveAura(ARENA_DAMPENING_SPELL);

  arenacraft::replay::ReplayRecorder::instance().onPlayerLeave(this, player);

  if (isRated() && GetStatus() == STATUS_IN_PROGRESS)
  {
    if (auto const& member = Acore::Containers::MapGetValuePtr(m_Players, player->GetGUID()))
    {
      // if the player was a match participant, calculate rating
      auto teamId = member->GetBgTeamId();

      ArenaTeam* winnerArenaTeam = sArenaTeamMgr->GetArenaTeamById(GetArenaTeamIdForTeam(GetOtherTeamId(teamId)));
      ArenaTeam* loserArenaTeam  = sArenaTeamMgr->GetArenaTeamById(GetArenaTeamIdForTeam(teamId));

      if (winnerArenaTeam && loserArenaTeam && winnerArenaTeam != loserArenaTeam)
      {
        // solo 2v2: the leaver's own team takes the loss, not the leader's
        if (GetArenaType() == ARENA_TYPE_2v2)
          if (ArenaTeam* own = arenacraft::solo2v2::FindTeam(player->GetGUID()))
            loserArenaTeam = own;

        loserArenaTeam->MemberLost(player, GetArenaMatchmakerRating(GetOtherTeamId(teamId)));
      }
    }
  }

  // remove player
  Battleground::RemovePlayerAtLeave(player);
}

void Arena::CheckWinConditions()
{
  if (!sScriptMgr->OnBeforeArenaCheckWinConditions(this))
    return;

  // Arenacraft: the first in-progress check runs right as the gates open.
  if (GetStatus() == STATUS_IN_PROGRESS && !m_StartRosterChecked)
  {
    m_StartRosterChecked = true;
    if (CancelIfIncompleteAtStart())
      return;
  }

  if (!GetAlivePlayersCountByTeam(TEAM_ALLIANCE) && GetPlayersCountByTeam(TEAM_HORDE))
    EndBattleground(TEAM_HORDE);
  else if (GetPlayersCountByTeam(TEAM_ALLIANCE) && !GetAlivePlayersCountByTeam(TEAM_HORDE))
    EndBattleground(TEAM_ALLIANCE);
}

bool Arena::CancelIfIncompleteAtStart()
{
  if (!isRated())
    return false;

  uint32 const teamSize = GetArenaType();
  if (GetPlayersCountByTeam(TEAM_ALLIANCE) >= teamSize && GetPlayersCountByTeam(TEAM_HORDE) >= teamSize)
    return false;

  constexpr uint32 SpellDeserter    = 26013;
  constexpr int32  DeserterDuration = 5 * MINUTE * IN_MILLISECONDS;

  // Everyone invited to a rated arena is in ArenaLogEntries; whoever is not in
  // the arena now either never entered or left during preparation.
  for (auto const& [guid, entry] : ArenaLogEntries)
  {
    if (GetPlayers().contains(guid))
      continue;

    Player* player = ObjectAccessor::FindConnectedPlayer(guid);
    if (!player)
      continue;

    Aura* aura = player->GetAura(SpellDeserter);
    if (aura && aura->GetDuration() >= DeserterDuration)
      continue;
    if (!aura)
      aura = player->AddAura(SpellDeserter, player);
    if (aura)
    {
      aura->SetMaxDuration(DeserterDuration);
      aura->SetDuration(DeserterDuration);
    }
  }

  LOG_DEBUG("bg.arena", "Arena {} opened with {}v{} of {}v{}, cancelled without rating changes", GetInstanceID(),
            GetPlayersCountByTeam(TEAM_ALLIANCE), GetPlayersCountByTeam(TEAM_HORDE), teamSize, teamSize);

  for (auto const& [guid, player] : GetPlayers())
    ChatHandler(player->GetSession())
        .SendSysMessage("Arena cancelled: not every player entered before the gates opened. No rating change.");

  m_CancelledAtStart = true;
  EndBattleground(TEAM_NEUTRAL);
  return true;
}

void Arena::ResolveSolo2v2(TeamId winnerTeamId, bool validArena, int32 (&ratingChange)[2], int32 (&mmrChange)[2])
{
  bool const draw = winnerTeamId == TEAM_NEUTRAL;

  int32       ratingSum[2] = {0, 0};
  int32       mmrSum[2]    = {0, 0};
  uint32      count[2]     = {0, 0};
  std::string names[2];

  std::vector<ArenaTeam*> touched;

  for (auto const& [playerGuid, player] : GetPlayers())
  {
    ArenaTeam* own = arenacraft::solo2v2::FindTeam(playerGuid);
    if (!own)
      continue;

    ArenaTeamMember* member = own->GetMember(playerGuid);
    if (!member)
      continue;

    TeamId const side   = player->GetBgTeamId();
    uint32 const oppMmr = GetArenaMatchmakerRating(GetOtherTeamId(side));
    int32        rating = 0;
    int32        mmr    = 0;

    if (draw)
    {
      rating = ARENA_TIMELIMIT_POINTS_LOSS;
      own->FinishGame(rating, GetBgMap());
    }
    else if (side == winnerTeamId)
    {
      if (validArena)
      {
        // update achievement BEFORE personal rating update
        uint32 personal = member->PersonalRating;
        player->UpdateAchievementCriteria(ACHIEVEMENT_CRITERIA_TYPE_WIN_RATED_ARENA, personal ? personal : 1);
        player->UpdateAchievementCriteria(ACHIEVEMENT_CRITERIA_TYPE_WIN_ARENA, GetMapId());

        mmr = own->WonAgainst(member->MatchMakerRating, oppMmr, rating, GetBgMap());
        own->MemberWon(player, oppMmr, mmr);
      }
    }
    else
    {
      mmr = own->LostAgainst(member->MatchMakerRating, oppMmr, rating, GetBgMap());
      own->MemberLost(player, oppMmr, mmr);

      // Arena lost => reset the win_rated_arena having the "no_lose" condition
      player->ResetAchievementCriteria(ACHIEVEMENT_CRITERIA_CONDITION_NO_LOSE, 0);
    }

    player->UpdateAchievementCriteria(ACHIEVEMENT_CRITERIA_TYPE_PLAY_ARENA, GetMapId());

    ratingSum[side] += rating;
    mmrSum[side] += mmr;
    ++count[side];
    names[side] += (names[side].empty() ? "" : " & ") + player->GetName();
    touched.push_back(own);
  }

  for (TeamId side : {TEAM_ALLIANCE, TEAM_HORDE})
  {
    ratingChange[side] = count[side] ? ratingSum[side] / static_cast<int32>(count[side]) : 0;
    mmrChange[side]    = count[side] ? mmrSum[side] / static_cast<int32>(count[side]) : 0;

    uint32 const partyMmr = GetArenaMatchmakerRating(side);
    if (!draw)
      SetArenaMatchmakerRating(side, partyMmr + mmrChange[side]);

    // bg team that the client expects is different to TeamId: alliance 1, horde 0
    _arenaTeamScores[side == TEAM_ALLIANCE ? PVP_TEAM_ALLIANCE : PVP_TEAM_HORDE].Assign(ratingChange[side], partyMmr,
                                                                                         names[side]);
  }

  for (ArenaTeam* team : touched)
  {
    team->SaveToDB();
    team->NotifyStatsChanged();
  }
}

void Arena::EndBattleground(TeamId winnerTeamId)
{
  // Arenacraft: cancelled at the gates - no rating, no logs, no draw penalty.
  if (m_CancelledAtStart)
  {
    Battleground::EndBattleground(TEAM_NEUTRAL);
    return;
  }

  if (isRated())
  {
    uint32 startDelay  = GetStartDelayTime();
    bool   bValidArena = GetStatus() == STATUS_IN_PROGRESS &&
                       GetStartTime() >= startDelay + 15000; // pussywizard: only if arena lasted at least 15 secs

    uint32 loserTeamRating        = 0;
    uint32 loserMatchmakerRating  = 0;
    int32  loserChange            = 0;
    int32  loserMatchmakerChange  = 0;
    uint32 winnerTeamRating       = 0;
    uint32 winnerMatchmakerRating = 0;
    int32  winnerChange           = 0;
    int32  winnerMatchmakerChange = 0;

    ArenaTeam* winnerArenaTeam = sArenaTeamMgr->GetArenaTeamById(
        GetArenaTeamIdForTeam(winnerTeamId == TEAM_NEUTRAL ? TEAM_HORDE : winnerTeamId));
    ArenaTeam* loserArenaTeam = sArenaTeamMgr->GetArenaTeamById(
        GetArenaTeamIdForTeam(winnerTeamId == TEAM_NEUTRAL ? TEAM_ALLIANCE : GetOtherTeamId(winnerTeamId)));

    // Arenacraft: solo-queue arenas are rated but not backed by an ArenaTeam.
    // Skip the arena-team rating/logging block instead of dereferencing null.
    if (!winnerArenaTeam || !loserArenaTeam)
    {
      Battleground::EndBattleground(winnerTeamId);
      return;
    }

    bool const solo2v2 = GetArenaType() == ARENA_TYPE_2v2;

    auto SaveArenaLogs = [&]()
    {
      // pussywizard: arena logs in database
      uint32 fightId    = sArenaTeamMgr->GetNextArenaLogId();
      uint32 currOnline = sWorld->GetActiveSessionCount();

      CharacterDatabaseTransaction        trans = CharacterDatabase.BeginTransaction();
      CharacterDatabasePreparedStatement* stmt2 = CharacterDatabase.GetPreparedStatement(CHAR_INS_ARENA_LOG_FIGHT);
      stmt2->SetData(0, fightId);
      stmt2->SetData(1, GetArenaType());
      stmt2->SetData(2, ((GetStartTime() <= startDelay ? 0 : GetStartTime() - startDelay) / 1000));
      stmt2->SetData(3, winnerArenaTeam->GetId());
      stmt2->SetData(4, loserArenaTeam->GetId());
      stmt2->SetData(5, (uint16)winnerTeamRating);
      stmt2->SetData(6, (uint16)winnerMatchmakerRating);
      stmt2->SetData(7, (int16)winnerChange);
      stmt2->SetData(8, (uint16)loserTeamRating);
      stmt2->SetData(9, (uint16)loserMatchmakerRating);
      stmt2->SetData(10, (int16)loserChange);
      stmt2->SetData(11, currOnline);
      trans->Append(stmt2);

      uint8 memberId = 0;
      for (auto const& [playerGuid, arenaLogEntryData] : ArenaLogEntries)
      {
        auto const& score = PlayerScores.find(playerGuid.GetCounter());
        stmt2             = CharacterDatabase.GetPreparedStatement(CHAR_INS_ARENA_LOG_MEMBERSTATS);
        stmt2->SetData(0, fightId);
        stmt2->SetData(1, ++memberId);
        stmt2->SetData(2, arenaLogEntryData.Name);
        stmt2->SetData(3, arenaLogEntryData.Guid);
        stmt2->SetData(4, arenaLogEntryData.ArenaTeamId);
        stmt2->SetData(5, arenaLogEntryData.Acc);
        stmt2->SetData(6, arenaLogEntryData.IP);
        if (score != PlayerScores.end())
        {
          stmt2->SetData(7, score->second->GetDamageDone());
          stmt2->SetData(8, score->second->GetHealingDone());
          stmt2->SetData(9, score->second->GetKillingBlows());
        }
        else
        {
          stmt2->SetData(7, 0);
          stmt2->SetData(8, 0);
          stmt2->SetData(9, 0);
        }
        trans->Append(stmt2);
      }

      CharacterDatabase.CommitTransaction(trans);
    };

    if (solo2v2)
    {
      // logs keep the leaders' team ids and ratings; the real rating work is done per player
      TeamId const winnerSide = winnerTeamId == TEAM_NEUTRAL ? TEAM_HORDE : winnerTeamId;
      TeamId const loserSide  = GetOtherTeamId(winnerSide);

      winnerTeamRating       = winnerArenaTeam->GetRating();
      winnerMatchmakerRating = GetArenaMatchmakerRating(winnerSide);
      loserTeamRating        = loserArenaTeam->GetRating();
      loserMatchmakerRating  = GetArenaMatchmakerRating(loserSide);

      int32 ratingChanges[2] = {0, 0};
      int32 mmrChanges[2]    = {0, 0};
      ResolveSolo2v2(winnerTeamId, bValidArena, ratingChanges, mmrChanges);

      winnerChange           = ratingChanges[winnerSide];
      loserChange            = ratingChanges[loserSide];
      winnerMatchmakerChange = mmrChanges[winnerSide];
      loserMatchmakerChange  = mmrChanges[loserSide];

      if (winnerTeamId != TEAM_NEUTRAL)
        sScriptMgr->OnAfterArenaRatingCalculation(this, winnerMatchmakerChange, loserMatchmakerChange, winnerChange,
                                                  loserChange);
    }
    else if (winnerArenaTeam && loserArenaTeam && winnerArenaTeam != loserArenaTeam)
    {
      loserTeamRating        = loserArenaTeam->GetRating();
      loserMatchmakerRating  = GetArenaMatchmakerRating(GetOtherTeamId(winnerTeamId));
      winnerTeamRating       = winnerArenaTeam->GetRating();
      winnerMatchmakerRating = GetArenaMatchmakerRating(winnerTeamId);

      if (winnerTeamId != TEAM_NEUTRAL)
      {
        winnerMatchmakerChange =
            bValidArena
                ? winnerArenaTeam->WonAgainst(winnerMatchmakerRating, loserMatchmakerRating, winnerChange, GetBgMap())
                : 0;
        loserMatchmakerChange =
            loserArenaTeam->LostAgainst(loserMatchmakerRating, winnerMatchmakerRating, loserChange, GetBgMap());

        sScriptMgr->OnAfterArenaRatingCalculation(this, winnerMatchmakerChange, loserMatchmakerChange, winnerChange,
                                                  loserChange);

        LOG_DEBUG("bg.arena",
                  "match Type: {} --- Winner: old rating: {}, rating gain: {}, old MMR: {}, MMR gain: {} --- Loser: "
                  "old rating: {}, rating loss: {}, old MMR: {}, MMR loss: {} ---",
                  GetArenaType(), winnerTeamRating, winnerChange, winnerMatchmakerRating, winnerMatchmakerChange,
                  loserTeamRating, loserChange, loserMatchmakerRating, loserMatchmakerChange);

        SetArenaMatchmakerRating(winnerTeamId, winnerMatchmakerRating + winnerMatchmakerChange);
        SetArenaMatchmakerRating(GetOtherTeamId(winnerTeamId), loserMatchmakerRating + loserMatchmakerChange);

        // bg team that the client expects is different to TeamId
        // alliance 1, horde 0
        uint8 winnerTeam = winnerTeamId == TEAM_ALLIANCE ? PVP_TEAM_ALLIANCE : PVP_TEAM_HORDE;
        uint8 loserTeam  = winnerTeamId == TEAM_ALLIANCE ? PVP_TEAM_HORDE : PVP_TEAM_ALLIANCE;

        _arenaTeamScores[winnerTeam].Assign(winnerChange, winnerMatchmakerRating, winnerArenaTeam->GetName());
        _arenaTeamScores[loserTeam].Assign(loserChange, loserMatchmakerRating, loserArenaTeam->GetName());

        LOG_DEBUG("bg.arena",
                  "Arena match Type: {} for Team1Id: {} - Team2Id: {} ended. WinnerTeamId: {}. Winner rating: +{}, "
                  "Loser rating: {}",
                  GetArenaType(), GetArenaTeamIdForTeam(TEAM_ALLIANCE), GetArenaTeamIdForTeam(TEAM_HORDE),
                  winnerArenaTeam->GetId(), winnerChange, loserChange);
      }
      else // Deduct 16 points from each teams arena-rating if there are no winners after 45+2 minutes
      {
        // pussywizard: in case of a draw, the following is always true:
        // winnerArenaTeam => TEAM_HORDE, loserArenaTeam => TEAM_ALLIANCE

        winnerTeamRating       = winnerArenaTeam->GetRating();
        winnerMatchmakerRating = GetArenaMatchmakerRating(TEAM_HORDE);
        loserTeamRating        = loserArenaTeam->GetRating();
        loserMatchmakerRating  = GetArenaMatchmakerRating(TEAM_ALLIANCE);
        winnerMatchmakerChange = 0;
        loserMatchmakerChange  = 0;
        winnerChange           = ARENA_TIMELIMIT_POINTS_LOSS;
        loserChange            = ARENA_TIMELIMIT_POINTS_LOSS;

        _arenaTeamScores[PVP_TEAM_ALLIANCE].Assign(ARENA_TIMELIMIT_POINTS_LOSS, winnerMatchmakerRating,
                                                   winnerArenaTeam->GetName());
        _arenaTeamScores[PVP_TEAM_HORDE].Assign(ARENA_TIMELIMIT_POINTS_LOSS, loserMatchmakerRating,
                                                loserArenaTeam->GetName());

        winnerArenaTeam->FinishGame(ARENA_TIMELIMIT_POINTS_LOSS, GetBgMap());
        loserArenaTeam->FinishGame(ARENA_TIMELIMIT_POINTS_LOSS, GetBgMap());
      }
    }

    SaveArenaLogs();

    uint8 aliveWinners = GetAlivePlayersCountByTeam(winnerTeamId);

    for (auto const& [playerGuid, player] : GetPlayers())
    {
      auto const& bgTeamId = player->GetBgTeamId();

      // per player calculation
      if (!solo2v2 && winnerArenaTeam && loserArenaTeam && winnerArenaTeam != loserArenaTeam)
      {
        if (bgTeamId == winnerTeamId)
        {
          if (bValidArena)
          {
            // update achievement BEFORE personal rating update
            uint32 rating = player->GetArenaPersonalRating(winnerArenaTeam->GetSlot());
            player->UpdateAchievementCriteria(ACHIEVEMENT_CRITERIA_TYPE_WIN_RATED_ARENA, rating ? rating : 1);
            player->UpdateAchievementCriteria(ACHIEVEMENT_CRITERIA_TYPE_WIN_ARENA, GetMapId());

            // Last standing - Rated 5v5 arena & be solely alive player
            if (GetArenaType() == ARENA_TYPE_5v5 && aliveWinners == 1 && player->IsAlive())
            {
              player->CastSpell(player, SPELL_LAST_MAN_STANDING, true);
            }

            winnerArenaTeam->MemberWon(player, loserMatchmakerRating, winnerMatchmakerChange);
          }
        }
        else
        {
          loserArenaTeam->MemberLost(player, winnerMatchmakerRating, loserMatchmakerChange);

          // Arena lost => reset the win_rated_arena having the "no_lose" condition
          player->ResetAchievementCriteria(ACHIEVEMENT_CRITERIA_CONDITION_NO_LOSE, 0);
        }

        player->UpdateAchievementCriteria(ACHIEVEMENT_CRITERIA_TYPE_PLAY_ARENA, GetMapId());
      }
    }

    // update previous opponents for arena queue
    winnerArenaTeam->SetPreviousOpponents(loserArenaTeam->GetId());
    loserArenaTeam->SetPreviousOpponents(winnerArenaTeam->GetId());

    // save the stat changes (solo 2v2 teams were saved per player)
    if (!solo2v2 && bValidArena)
    {
      winnerArenaTeam->SaveToDB();
      winnerArenaTeam->NotifyStatsChanged();
    }

    if (!solo2v2)
    {
      loserArenaTeam->SaveToDB();
      loserArenaTeam->NotifyStatsChanged();
    }
  }

  // end battleground
  Battleground::EndBattleground(winnerTeamId);
}
