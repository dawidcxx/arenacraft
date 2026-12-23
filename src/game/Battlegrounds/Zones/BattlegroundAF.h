#ifndef __BATTLEGROUNDAF_H
#define __BATTLEGROUNDAF_H

#include "Arena.h"

enum BattlegroundAFObjectTypes
{
  BG_AF_OBJECT_DOOR_1         = 0,
  BG_AF_OBJECT_DOOR_2         = 1,
  BG_AF_OBJECT_READY_MARKER_1 = 2,
  BG_AF_OBJECT_READY_MARKER_2 = 3,
  BG_AF_OBJECT_SHADOW_SIGHT_1 = 4,
  BG_AF_OBJECT_SHADOW_SIGHT_2 = 5,
  BG_AF_OBJECT_MAX            = 6
};

enum BattlegroundAFGameObjects
{
  BG_AF_OBJECT_TYPE_DOOR_1         = 250430,
  BG_AF_OBJECT_TYPE_DOOR_2         = 250431,
  BG_AF_OBJECT_TYPE_SHADOW_SIGHT_1 = 184663,
  BG_AF_OBJECT_TYPE_SHADOW_SIGHT_2 = 184664
};

class AC_GAME_API BattlegroundAF : public Arena
{
public:
  BattlegroundAF();

  void StartingEventCloseDoors() override;
  void StartingEventOpenDoors() override;
  void FillInitialWorldStates(WorldPacket& d) override;

  bool SetupBattleground() override;
  bool HandlePlayerUnderMap(Player* player) override;

private:
  void PostUpdateImpl(uint32 diff) override;

  Milliseconds _gateDespawnTimer{0};
};

#endif
