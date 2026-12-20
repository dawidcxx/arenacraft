#pragma once

#include <cstddef>
#include <cstdint>
#include <optional>

class ArenaTeam;
class Player;

namespace arenacraft::soloq
{
struct SoloqTeamInfo
{
  uint32_t rating;
  uint32_t mmr;
};

// The solo-queue "team" is a real 5v5 ArenaTeam captained by the player, so it
// shows up in the client's PvP pane and persists in the characters DB.
ArenaTeam* FindSoloqTeam(Player* player);

// Creates the player's 5v5 team at the starting rating/MMR. Fails when the
// player is already in a 5v5 team.
bool CreateSoloqTeam(Player* player);

// Resets the player's solo-queue team back to the starting rating and clears
// its games/wins, keeping the member's MMR (MatchMakerRating/MaxMMR) intact.
bool ResetSoloqTeam(Player* player);

struct SoloqResetResult
{
  std::size_t teams   = 0;
  std::size_t members = 0;
};

// Resets the persisted ladder before updating live teams and notifying clients.
// Returns nullopt if the reset could not be saved or requested seats could not be read.
std::optional<SoloqResetResult> ResetSoloqLadder(bool seedSeats);

std::optional<SoloqTeamInfo> GetSoloqTeamInfo(Player* player);

// Records a finished soloq match on the player's 5v5 soloq team: writes the new
// rating/MMR, bumps the team's and member's games/wins counters, refreshes the
// client's arena-team info fields (personal rating, games, season wins) and
// persists the team. This is what makes the PvP pane show soloq results.
// Returns false when the player has no soloq team (e.g. it was deleted while the
// match was running), in which case nothing is written.
bool ApplySoloqResult(Player* player, uint32_t rating, uint32_t mmr, bool won);
} // namespace arenacraft::soloq
