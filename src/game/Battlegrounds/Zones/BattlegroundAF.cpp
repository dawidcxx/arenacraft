#include "BattlegroundAF.h"
#include "Player.h"
#include "WorldPacket.h"

BattlegroundAF::BattlegroundAF() { BgObjects.resize(BG_AF_OBJECT_MAX); }

void BattlegroundAF::StartingEventCloseDoors()
{
  for (uint32 i = BG_AF_OBJECT_DOOR_1; i <= BG_AF_OBJECT_DOOR_2; ++i)
    SpawnBGObject(i, RESPAWN_IMMEDIATELY);

  for (uint32 i = BG_AF_OBJECT_SHADOW_SIGHT_1; i <= BG_AF_OBJECT_SHADOW_SIGHT_2; ++i)
    SpawnBGObject(i, RESPAWN_ONE_DAY);
}

void BattlegroundAF::StartingEventOpenDoors()
{
  for (uint32 i = BG_AF_OBJECT_DOOR_1; i <= BG_AF_OBJECT_DOOR_2; ++i)
    DoorOpen(i);

  for (uint32 i = BG_AF_OBJECT_SHADOW_SIGHT_1; i <= BG_AF_OBJECT_SHADOW_SIGHT_2; ++i)
    SpawnBGObject(i, 90);

  // Retail removes the root gates shortly after the match starts.
  _gateDespawnTimer = 5s;
}

void BattlegroundAF::PostUpdateImpl(uint32 diff)
{
  if (_gateDespawnTimer == 0s)
    return;

  if (_gateDespawnTimer > Milliseconds(diff))
  {
    _gateDespawnTimer -= Milliseconds(diff);
    return;
  }

  _gateDespawnTimer = 0s;
  for (uint32 i = BG_AF_OBJECT_DOOR_1; i <= BG_AF_OBJECT_DOOR_2; ++i)
    DelObject(i);
}

void BattlegroundAF::FillInitialWorldStates(WorldPacket& data)
{
  data << uint32(0x9f3) << uint32(1);
  Arena::FillInitialWorldStates(data);
}

bool BattlegroundAF::HandlePlayerUnderMap(Player* player)
{
  Position const* start = GetTeamStartPosition(player->GetBgTeamId());
  player->NearTeleportTo(start->GetPositionX(), start->GetPositionY(), start->GetPositionZ(), start->GetOrientation());
  return true;
}

bool BattlegroundAF::SetupBattleground()
{
  // Ready crystals sit halfway from each start to its gate.
  return AddObject(BG_AF_OBJECT_DOOR_1, BG_AF_OBJECT_TYPE_DOOR_1, 3539.518f, 5487.8564f, 323.6642f, 1.5521742f, 0, 0, 0,
                   0, RESPAWN_IMMEDIATELY) &&
         AddObject(BG_AF_OBJECT_DOOR_2, BG_AF_OBJECT_TYPE_DOOR_2, 3548.475f, 5585.277f, 323.59314f, 4.6410975f, 0, 0, 0,
                   0, RESPAWN_IMMEDIATELY) &&
         AddObject(BG_AF_OBJECT_READY_MARKER_1, ARENA_READY_MARKER_ENTRY, 3539.4853f, 5481.9214f, 325.0746f, 0, 0, 0, 0,
                   0, RESPAWN_IMMEDIATELY) &&
         AddObject(BG_AF_OBJECT_READY_MARKER_2, ARENA_READY_MARKER_ENTRY, 3548.3202f, 5593.1435f, 324.9097f, 0, 0, 0, 0,
                   0, RESPAWN_IMMEDIATELY) &&
         AddObject(BG_AF_OBJECT_SHADOW_SIGHT_1, BG_AF_OBJECT_TYPE_SHADOW_SIGHT_1, 3494.75f, 5539.8164f, 323.02695f, 0,
                   0, 0, 0, 0, RESPAWN_ONE_DAY) &&
         AddObject(BG_AF_OBJECT_SHADOW_SIGHT_2, BG_AF_OBJECT_TYPE_SHADOW_SIGHT_2, 3571.734f, 5571.152f, 326.6392f, 0, 0,
                   0, 0, 0, RESPAWN_ONE_DAY);
}
