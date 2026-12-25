#ifndef BATTLEGROUND_ED_H
#define BATTLEGROUND_ED_H

#include "Arena.h"

enum BattlegroundEDObjectTypes
{
  BG_ED_OBJECT_READY_MARKER_1,
  BG_ED_OBJECT_READY_MARKER_2,
  BG_ED_OBJECT_SHADOW_SIGHT_1,
  BG_ED_OBJECT_SHADOW_SIGHT_2,
  BG_ED_OBJECT_WIND_GATE_1,
  BG_ED_OBJECT_WIND_GATE_2,
  BG_ED_OBJECT_MAX
};

class AC_GAME_API BattlegroundED final : public Arena
{
public:
  BattlegroundED();

  bool SetupBattleground() override;
  void StartingEventCloseDoors() override;
  void StartingEventOpenDoors() override;
  bool HandlePlayerUnderMap(Player* player) override;
  void FillInitialWorldStates(WorldPacket& data) override;

protected:
  void PostUpdateImpl(uint32 diff) override;

private:
  void   SendToLanding(Player* player) const;
  uint32 _platformDeadline = 0;
};

#endif
