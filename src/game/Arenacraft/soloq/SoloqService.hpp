#pragma once

#include "AvoidList.hpp"
#include "CharacterCheck.hpp"
#include "SoloqQueue.hpp"
#include "Types.hpp"

#include <chrono>
#include <cstddef>
#include <optional>
#include <string>
#include <string_view>
#include <unordered_map>
#include <unordered_set>
#include <vector>

namespace arenacraft::soloq
{
// Pure: renders the shared queue block shown in the NPC gossip page.
std::string formatQueueStats(RoleCounts const& counts, std::string_view mode);

// Owns the queue and the arenas waiting for a result. Player rating/MMR lives in
// the player's 5v5 ArenaTeam (see SoloqTeam.hpp), not here.
class SoloqService
{
public:
  static SoloqService& instance();

  bool join(PlayerId id, uint32_t accountId, Classes classId, uint8_t specIndex, TeamId teamId, uint32_t rating,
            uint32_t mmr);
  bool leave(PlayerId id);

  // Runs the character readiness check at most once per character per process:
  // a character that passes is remembered in _validatedCharacters. Returns the
  // reason the character cannot queue, or nullopt when it is ready. Always
  // reports ready while skipCharacterChecks is set (debug bypass).
  [[nodiscard]] std::optional<CharacterProblem> characterProblem(Player* player);

  std::vector<Match> tick(std::chrono::milliseconds elapsed);

  struct PendingArena
  {
    uint32   bgInstanceId;
    Match    match;
    uint64_t startedAtMs;
  };

  // Soloq arenas are keyed by battleground instance id until they end, so the
  // result can be fed back through resolveMatch. startedAtMs is the pop time
  // carried through so the end event can report a duration without keeping
  // state in the process.
  void                        registerMatch(uint32 bgInstanceId, Match const& match, uint64_t startedAtMs);
  std::optional<PendingArena> takeMatch(uint32 bgInstanceId);

  // Read-only lookup for match-start notices: unlike takeMatch, this keeps the
  // pending entry so the result can still be applied at battleground end.
  [[nodiscard]] std::optional<PendingArena> pendingArena(uint32 bgInstanceId) const;

  [[nodiscard]] std::size_t                            queueSize() const;
  [[nodiscard]] bool                                   inQueue(PlayerId id) const;
  [[nodiscard]] std::vector<PlayerId>                  waitingPlayers() const;
  [[nodiscard]] std::vector<SoloqQueue::QueueSnapshot> snapshot() const;
  [[nodiscard]] std::vector<PendingArena>              pendingArenas() const;

  // Total role counts cached from the last queue mutation; see refreshRoleCounts.
  // Cheap to read from the gossip handler.
  [[nodiscard]] RoleCounts const& roleCounts() const { return _roleCounts; }

  // Debug bypass for the item/enchant/talent/glyph readiness gate; see
  // characterProblem. Does not clear _validatedCharacters.
  void               setSkipCharacterChecks(bool value);
  [[nodiscard]] bool skipCharacterChecks() const { return _skipCharacterChecks; }

  void               setDiscordRequired(bool value) { _discordRequired = value; }
  [[nodiscard]] bool discordRequired() const { return _discordRequired; }

  // Weekend tourney flag (see SoloqQueue). SoloqDriver refreshes it from the
  // server calendar at startup and every 10 minutes.
  void               setTourneyMode(bool value) { _queue.setTourneyMode(value); }
  [[nodiscard]] bool tourneyMode() const { return _queue.tourneyMode(); }

  // Runtime matchmaker selection (see SoloqMatchmaker.hpp). The waiting pool is
  // kept across the switch: role, wait time and MMR do not depend on the mode, so
  // nobody has to requeue. Arenas already running stay in _pendingMatches and
  // settle normally.
  void                    setMode(SoloqMode mode);
  [[nodiscard]] SoloqMode mode() const { return _queue.mode(); }
  [[nodiscard]] bool      requirementsMet(RoleCounts const& counts) const { return _queue.requirementsMet(counts); }
  // Dry-runs the current matchmaker against the live queue; see SoloqQueue::canFormMatch.
  [[nodiscard]] bool canFormMatch() const { return _queue.canFormMatch(); }

  // Avoid list (#77): the matchmaker never puts two players on the same team when one avoids the other. The list is
  // keyed by account id, so every character on an avoided account is avoided too. It lives in memory only; a
  // worldserver restart clears it (see SoloqNpc.cpp).
  [[nodiscard]] AvoidList&       avoidList() { return _avoid; }
  [[nodiscard]] RecentTeammates& recentTeammates() { return _recent; }

private:
  SoloqService()
  {
    _queue.setAvoidCheck([this](uint32_t x, uint32_t y) { return _avoid.avoids(x, y); });
  }

  void refreshRoleCounts();

  SoloqQueue                               _queue;
  std::unordered_map<uint32, PendingArena> _pendingMatches;
  std::unordered_set<PlayerId>             _validatedCharacters;
  RoleCounts                               _roleCounts{};
  bool                                     _skipCharacterChecks = false;
  bool                                     _discordRequired     = false;
  AvoidList                                _avoid;
  RecentTeammates                          _recent;
};
} // namespace arenacraft::soloq
