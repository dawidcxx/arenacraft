#pragma once

#include "AllBattlegroundScript.h"
#include "AllCreatureScript.h"
#include "Creature.h"
#include "GossipDef.h"
#include "Player.h"
#include "ScriptedGossip.h"
#include "WorldScript.h"

namespace arenacraft::soloq
{
// Temporary front-end for the soloq queue: entry 20810 ("Mehrdad") is hijacked
// with a gossip menu that drives SoloqService. No arena is created yet; a found
// match is logged and the players are notified (see SoloqDriver).
class SoloqNpc : public AllCreatureScript
{
public:
  static constexpr uint32 Entry        = 20810;
  static constexpr uint32 GossipMenuId = 9100001;
  // Runtime npc_text id for the queue stats shown as the gossip page text
  // (see CanCreatureGossipHello). Never persisted to the DB.
  static constexpr uint32 StatsTextId = 9100002;

  static constexpr uint32 ActionJoin   = 9100010;
  static constexpr uint32 ActionLeave  = 9100011;
  static constexpr uint32 ActionCreate = 9100012;
  static constexpr uint32 ActionReset  = 9100013;

  // Avoid list (#77)
  static constexpr uint32 AvoidTextId           = 9100003; // runtime npc_text of the avoid page, never persisted
  static constexpr uint32 ActionAvoidMenu       = 9100014;
  static constexpr uint32 ActionAvoidByName     = 9100015; // coded: the name comes from the gossip text box
  static constexpr uint32 ActionAvoidBack       = 9100016;
  static constexpr uint32 ActionAvoidRemoveBase = 9100020; // + slot
  static constexpr uint32 ActionAvoidRecentBase = 9100030; // + index in the recent teammates list

  SoloqNpc() : AllCreatureScript("arenacraft::soloq::SoloqNpc") {}

  void OnCreatureAddWorld(Creature* creature) override;

  bool CanCreatureGossipHello(Player* player, Creature* creature) override;

  bool CanCreatureGossipSelect(Player* player, Creature* creature, uint32 sender, uint32 action) override;

  bool CanCreatureGossipSelectCode(Player* player, Creature* creature, uint32 sender, uint32 action,
                                   char const* code) override;
};

// Sets up the SoloQ NPC's shared creature template at startup and applies the
// configured default matchmaker mode.
class SoloqNpcSetup : public WorldScript
{
public:
  SoloqNpcSetup()
      : WorldScript("arenacraft::soloq::SoloqNpcSetup", {WORLDHOOK_ON_AFTER_CONFIG_LOAD, WORLDHOOK_ON_STARTUP})
  {
  }

  void OnAfterConfigLoad(bool reload) override;
  void OnStartup() override;
};

// Drives SoloqService::tick from the world update loop, keeps the real 5v5
// battleground queue in sync, drains any matches and refreshes the weekend
// tourney flag.
class SoloqDriver : public WorldScript
{
public:
  SoloqDriver() : WorldScript("arenacraft::soloq::SoloqDriver", {WORLDHOOK_ON_UPDATE}) {}

  void OnUpdate(uint32 diff) override;

private:
  // The calendar lookup is throttled: a 10 minute granularity is plenty for a
  // weekend window, and it keeps localtime_r out of the per-tick path.
  static constexpr uint32 TourneyCheckIntervalMs = 10 * 60 * 1000;

  uint32 _tourneyCheckElapsed = 0;
};

// Stops the core from ever matching our 5v5 rated queue entries. Soloq does its
// own matchmaking, so the arena battleground must never be created by the core.
class SoloqBattlegroundScript : public AllBattlegroundScript
{
public:
  SoloqBattlegroundScript() : AllBattlegroundScript("arenacraft::soloq::SoloqBattlegroundScript") {}

  bool OnQueueUpdateValidity(BattlegroundQueue* queue, uint32 diff, BattlegroundTypeId bgTypeId,
                             BattlegroundBracketId bracket_id, uint8 arenaType, bool isRated,
                             uint32 arenaRating) override;

  void OnBattlegroundEnd(Battleground* bg, TeamId winner) override;
  void OnBattlegroundDestroy(Battleground* bg) override;
  void OnBattlegroundRemovePlayerAtLeave(Battleground* bg, Player* player) override;
};
} // namespace arenacraft::soloq
