/*
 * Player and admin command for the solo-queue subsystem.
 *
 *   .soloq join     join the queue from anywhere (players; creates a team if needed)
 *   .soloq status   role breakdown of the shared queue and whether a match can form
 *   .soloq details  per-player class/role/MMR/effective MMR range (console/admin debug view)
 *   .soloq list     every queued player with role/class/spec/rating/MMR/wait
 *   .soloq pending  arenas waiting for a result
 *   .soloq clear    dequeue everyone (clears badges too)
 *   .soloq reset yes [seats]  reset the SoloQ ladder and clear the queue
 *   .soloq debug    toggle bypass of the character readiness checks
 *   .soloq mode     show or switch the runtime matchmaker (flex | mch)
 */

#include "CharacterCache.h"
#include "Chat.h"
#include "CommandScript.h"
#include "DBCStores.h"
#include "DiscordPresence.hpp"
#include "ObjectAccessor.h"
#include "ObjectGuid.h"
#include "Player.h"
#include "SoloqArenaQueue.hpp"
#include "SoloqQueue.hpp"
#include "SoloqService.hpp"
#include "SoloqTeam.hpp"
#include "Tokenize.h"
#include "World.h"

#include <array>
#include <optional>
#include <string>
#include <vector>

using namespace Acore::ChatCommands;
using namespace arenacraft::soloq;

namespace
{
char const* RoleName(Role role)
{
  switch (role)
  {
  case Role::Melee:
    return "Melee";
  case Role::Caster:
    return "Caster";
  case Role::Healer:
    return "Healer";
  }
  return "?";
}

std::string ClassName(Classes classId)
{
  if (ChrClassesEntry const* entry = sChrClassesStore.LookupEntry(classId))
    return entry->name[sWorld->GetDefaultDbcLocale()];
  return "Unknown";
}

std::size_t ClearWaitingQueue()
{
  SoloqService&               service = SoloqService::instance();
  std::vector<PlayerId> const waiting = service.waitingPlayers();
  for (PlayerId const id : waiting)
  {
    if (Player* player = ObjectAccessor::FindConnectedPlayer(ObjectGuid{id}))
      LeaveArenaQueue(player);
    service.leave(id);
  }
  return waiting.size();
}
} // namespace

class soloq_commandscript : public CommandScript
{
public:
  soloq_commandscript() : CommandScript("soloq_commandscript") {}

  ChatCommandTable GetCommands() const override
  {
    static ChatCommandTable soloqTable = {
        {"join", HandleJoinCommand, SEC_PLAYER, Console::No},
        {"status", HandleStatusCommand, SEC_ADMINISTRATOR, Console::Yes},
        {"details", HandleDetailsCommand, SEC_CONSOLE, Console::Yes},
        {"list", HandleListCommand, SEC_ADMINISTRATOR, Console::Yes},
        {"pending", HandlePendingCommand, SEC_ADMINISTRATOR, Console::Yes},
        {"clear", HandleClearCommand, SEC_ADMINISTRATOR, Console::Yes},
        {"reset", HandleResetCommand, SEC_ADMINISTRATOR, Console::Yes},
        {"debug", HandleDebugCommand, SEC_ADMINISTRATOR, Console::Yes},
        {"mode", HandleModeCommand, SEC_ADMINISTRATOR, Console::Yes},
        {"discord", HandleDiscordCommand, SEC_ADMINISTRATOR, Console::Yes},
    };
    static ChatCommandTable commandTable = {{"soloq", soloqTable}};
    return commandTable;
  }

  static bool HandleJoinCommand(ChatHandler* handler)
  {
    Player* player = handler->GetPlayer();
    if (!player)
      return false;

    if (!GetSoloqTeamInfo(player))
      CreateSoloqTeam(player);

    JoinSoloqQueue(player);
    return true;
  }

  static bool HandleStatusCommand(ChatHandler* handler)
  {
    SoloqService&                                service = SoloqService::instance();
    std::vector<SoloqQueue::QueueSnapshot> const queue   = service.snapshot();

    std::array<uint32, 3> roles{};
    for (SoloqQueue::QueueSnapshot const& entry : queue)
      ++roles[static_cast<std::size_t>(entry.role)];

    handler->PSendSysMessage("SoloQ: {} players queued, {} pending arena(s).", queue.size(),
                             service.pendingArenas().size());
    handler->PSendSysMessage("Mode: {} - {}.", modeName(service.mode()), modeRequirement(service.mode()));
    handler->PSendSysMessage("Roles: melee {} | caster {} | healer {}", roles[0], roles[1], roles[2]);
    if (service.tourneyMode())
      handler->SendSysMessage("SoloQ: tourney mode is ON.");

    RoleCounts const& counts = service.roleCounts();
    // Admin-only: canFormMatch is a full matchmaker pass, the same cost as one
    // world tick; don't call it from a player-facing or hot path.
    if (service.canFormMatch())
      handler->SendSysMessage("SoloQ: requirements met, a match will form on the next world tick.");
    else if (service.requirementsMet(counts))
      handler->SendSysMessage(
          "SoloQ: enough players by role, but MMR spread, class stacking or the avoid list currently blocks every "
          "match.");
    else
      handler->PSendSysMessage("SoloQ: {}.", modeRequirement(service.mode()));
    return true;
  }

  static bool HandleDetailsCommand(ChatHandler* handler)
  {
    SoloqService&                                service = SoloqService::instance();
    std::vector<SoloqQueue::QueueSnapshot> const queue   = service.snapshot();

    handler->PSendSysMessage("SoloQ details: {} queued, {} pending arena(s), mode {}, tourney mode {}", queue.size(),
                             service.pendingArenas().size(), modeName(service.mode()),
                             service.tourneyMode() ? "ON" : "off");
    if (queue.empty())
      return true;

    std::array<uint32, 3> roles{};
    for (SoloqQueue::QueueSnapshot const& entry : queue)
      ++roles[static_cast<std::size_t>(entry.role)];

    handler->PSendSysMessage("Roles: melee {} | caster {} | healer {}", roles[0], roles[1], roles[2]);
    handler->SendSysMessage(
        "-------------------------------------------------------------------------------------------------");
    handler->SendSysMessage("  #  Player             Class        Spec  Role     Rating     MMR  MMR range      Wait");
    handler->SendSysMessage(
        "-------------------------------------------------------------------------------------------------");

    uint32 index = 0;
    for (SoloqQueue::QueueSnapshot const& entry : queue)
    {
      std::string name;
      if (!sCharacterCache->GetCharacterNameByGuid(ObjectGuid{entry.id}, name))
        name = "#" + std::to_string(entry.id);

      uint32 const low   = entry.mmr > entry.mmrWindow ? entry.mmr - entry.mmrWindow : 0;
      uint32 const high  = entry.mmr + entry.mmrWindow;
      std::string  range = std::to_string(low) + "-" + std::to_string(high);

      handler->PSendSysMessage("{:>3}  {:<18} {:<12} {:>4}  {:<7} {:>7} {:>7}  {:<13} {:>7}s", ++index, name,
                               ClassName(entry.classId), entry.specIndex, RoleName(entry.role), entry.rating, entry.mmr,
                               range, entry.waited.count() / 1000);
    }

    handler->SendSysMessage(
        "-------------------------------------------------------------------------------------------------");
    return true;
  }

  static bool HandleListCommand(ChatHandler* handler)
  {
    std::vector<SoloqQueue::QueueSnapshot> const queue = SoloqService::instance().snapshot();
    if (queue.empty())
    {
      handler->SendSysMessage("SoloQ queue is empty.");
      return true;
    }

    handler->PSendSysMessage("SoloQ queue ({}):", queue.size());
    for (SoloqQueue::QueueSnapshot const& entry : queue)
      handler->PSendSysMessage(" - {} {} spec{} {} rating {} mmr {} waited {}s", entry.id,
                               ClassName(entry.classId).c_str(), entry.specIndex, RoleName(entry.role), entry.rating,
                               entry.mmr, entry.waited.count() / 1000);
    return true;
  }

  static bool HandlePendingCommand(ChatHandler* handler)
  {
    std::vector<SoloqService::PendingArena> const pending = SoloqService::instance().pendingArenas();
    if (pending.empty())
    {
      handler->SendSysMessage("SoloQ: no pending arenas.");
      return true;
    }

    for (SoloqService::PendingArena const& arena : pending)
    {
      handler->PSendSysMessage("SoloQ arena instance {}:", arena.bgInstanceId);
      handler->PSendSysMessage("  A: {} {} {}", arena.match.a.melee.id, arena.match.a.caster.id,
                               arena.match.a.healer.id);
      handler->PSendSysMessage("  B: {} {} {}", arena.match.b.melee.id, arena.match.b.caster.id,
                               arena.match.b.healer.id);
    }
    return true;
  }

  static bool HandleClearCommand(ChatHandler* handler)
  {
    handler->PSendSysMessage("SoloQ: cleared {} queued players.", ClearWaitingQueue());
    return true;
  }

  static bool HandleResetCommand(ChatHandler* handler, Tail args)
  {
    auto const tokens = Acore::Tokenize(args, ' ', false);
    if (tokens.empty() || tokens[0] != "yes" || tokens.size() > 2 || (tokens.size() == 2 && tokens[1] != "seats"))
    {
      handler->SendSysMessage("Usage: .soloq reset yes [seats]");
      handler->SetSentErrorMessage(true);
      return false;
    }

    if (!SoloqService::instance().pendingArenas().empty())
    {
      handler->SendSysMessage("SoloQ: wait for all pending arenas to finish before resetting the ladder.");
      handler->SetSentErrorMessage(true);
      return false;
    }

    bool const                            seedSeats = tokens.size() == 2;
    std::optional<SoloqResetResult> const reset     = ResetSoloqLadder(seedSeats);
    if (!reset)
    {
      handler->SendSysMessage("SoloQ: ladder reset failed; see the database logs.");
      handler->SetSentErrorMessage(true);
      return false;
    }

    std::size_t const cleared = ClearWaitingQueue();
    handler->PSendSysMessage("SoloQ: reset {} team(s) and {} member(s); cleared {} queued player(s). Seats: {}.",
                             reset->teams, reset->members, cleared, seedSeats ? "on" : "off");
    return true;
  }

  static bool HandleDebugCommand(ChatHandler* handler, bool enable)
  {
    SoloqService::instance().setSkipCharacterChecks(enable);
    if (enable)
      handler->SendSysMessage(
          "SoloQ: debug enabled - readiness checks (gear/enchants/gems/talents/glyphs) are skipped when queueing.");
    else
      handler->SendSysMessage("SoloQ: debug disabled - readiness checks are enforced again.");
    return true;
  }

  static bool HandleModeCommand(ChatHandler* handler, Optional<std::string> modeArg)
  {
    SoloqService& service = SoloqService::instance();

    if (!modeArg)
    {
      handler->PSendSysMessage("SoloQ: matchmaker mode is {}, {}. Available modes: flex, mch.",
                               modeName(service.mode()), modeRequirement(service.mode()));
      return true;
    }

    std::optional<SoloqMode> const mode = parseMode(*modeArg);
    if (!mode)
    {
      handler->PSendSysMessage("SoloQ: unknown mode '{}' - use 'flex' or 'mch'.", *modeArg);
      handler->SetSentErrorMessage(true);
      return false;
    }

    if (service.mode() == *mode)
    {
      handler->PSendSysMessage("SoloQ: matchmaker is already {}.", modeName(*mode));
      return true;
    }

    // The waiting pool is kept: role, wait time and MMR do not depend on the
    // composition rule, so players simply become eligible under the new one.
    // Running arenas are untouched and settle normally.
    service.setMode(*mode);

    handler->PSendSysMessage(
        "SoloQ: matchmaker is now {}, {}. {} player(s) are still queued; running matches continue.", modeName(*mode),
        modeRequirement(*mode), service.queueSize());
    return true;
  }

  static bool HandleDiscordCommand(ChatHandler* handler, Optional<std::string> action)
  {
    SoloqService& service = SoloqService::instance();
    if (action && *action != "status" && *action != "on" && *action != "off")
    {
      handler->SendSysMessage("Usage: .soloq discord on|off|status");
      handler->SetSentErrorMessage(true);
      return false;
    }
    if (action && *action == "on")
      service.setDiscordRequired(true);
    if (action && *action == "off")
      service.setDiscordRequired(false);

    auto const  view  = DiscordPresence::instance().read();
    auto const  now   = DiscordPresenceSnapshot::Clock::now();
    char const* state = !view || now >= view->deadline ? "unavailable (fail open)"
                        : view->healthy(now)           ? "healthy"
                                                       : "warming (fail open)";
    auto const  remaining =
        view ? std::chrono::duration_cast<std::chrono::milliseconds>(view->deadline - now).count() : 0;
    handler->PSendSysMessage("SoloQ Discord-only: {}, feed {}, {} account sightings, freshness remaining {}ms. "
                             "Existing queues are unaffected.",
                             service.discordRequired() ? "ON" : "off", state, view ? view->lastSeenMs.size() : 0,
                             remaining);
    return true;
  }
};

void AddSC_soloq_commandscript() { new soloq_commandscript(); }
