#include "BattlegroundED.h"
#include "Player.h"
#include "Random.h"
#include "WorldPacket.h"

BattlegroundED::BattlegroundED() { BgObjects.resize(BG_ED_OBJECT_MAX); }

bool BattlegroundED::SetupBattleground()
{
  return AddObject(BG_ED_OBJECT_READY_MARKER_1, ARENA_READY_MARKER_ENTRY, -1180.925f, 667.5786f, 7265.9688f, 0, 0, 0, 0,
                   0, RESPAWN_IMMEDIATELY) &&
         AddObject(BG_ED_OBJECT_READY_MARKER_2, ARENA_READY_MARKER_ENTRY, -1322.0703f, 796.0598f, 7266.074f, 0, 0, 0, 0,
                   0, RESPAWN_IMMEDIATELY) &&
         AddObject(BG_ED_OBJECT_SHADOW_SIGHT_1, 184663, -1214.2826f, 766.4534f, 7249.2026f, 0, 0, 0, 0, 0,
                   RESPAWN_ONE_DAY) &&
         AddObject(BG_ED_OBJECT_SHADOW_SIGHT_2, 184664, -1286.7087f, 693.9074f, 7249.2046f, 0, 0, 0, 0, 0,
                   RESPAWN_ONE_DAY) &&
         // Center each gate 20 yards toward the arena from its platform's WMO origin.
         AddObject(BG_ED_OBJECT_WIND_GATE_1, 250432, -1190.4465f, 670.6305f, 7266.1f, 2.3561945f, 0, 0, 0.9238795f,
                   0.3826834f, RESPAWN_IMMEDIATELY) &&
         AddObject(BG_ED_OBJECT_WIND_GATE_2, 250432, -1310.1915f, 789.8452f, 7266.1f, 5.4977871f, 0, 0, 0.3826834f,
                   -0.9238795f, RESPAWN_IMMEDIATELY);
}

void BattlegroundED::StartingEventCloseDoors()
{
  SpawnBGObject(BG_ED_OBJECT_WIND_GATE_1, RESPAWN_IMMEDIATELY);
  SpawnBGObject(BG_ED_OBJECT_WIND_GATE_2, RESPAWN_IMMEDIATELY);
  SpawnBGObject(BG_ED_OBJECT_SHADOW_SIGHT_1, RESPAWN_ONE_DAY);
  SpawnBGObject(BG_ED_OBJECT_SHADOW_SIGHT_2, RESPAWN_ONE_DAY);
}

void BattlegroundED::StartingEventOpenDoors()
{
  DelObject(BG_ED_OBJECT_WIND_GATE_1);
  DelObject(BG_ED_OBJECT_WIND_GATE_2);
  _platformDeadline = GetStartTime() + 20 * IN_MILLISECONDS;
  SpawnBGObject(BG_ED_OBJECT_SHADOW_SIGHT_1, 90);
  SpawnBGObject(BG_ED_OBJECT_SHADOW_SIGHT_2, 90);
}

void BattlegroundED::SendToLanding(Player* player) const
{
  bool const  gold = player->GetBgTeamId() == TEAM_ALLIANCE;
  float const x    = gold ? -1206.8999f : -1290.6146f;
  float const y    = gold ? 686.6078f : 770.6652f;
  player->NearTeleportTo(x + frand(-0.75f, 0.75f), y + frand(-0.75f, 0.75f), 7251.123f,
                         GetTeamStartPosition(player->GetBgTeamId())->GetOrientation());
}

bool BattlegroundED::HandlePlayerUnderMap(Player* player)
{
  if (GetStatus() == STATUS_IN_PROGRESS)
  {
    SendToLanding(player);
    return true;
  }
  Position const* start = GetTeamStartPosition(player->GetBgTeamId());
  player->NearTeleportTo(start->GetPositionX(), start->GetPositionY(), start->GetPositionZ(), start->GetOrientation());
  return true;
}

void BattlegroundED::PostUpdateImpl(uint32 /*diff*/)
{
  bool const clearPlatforms =
      GetStatus() == STATUS_IN_PROGRESS && _platformDeadline && GetStartTime() >= _platformDeadline;
  for (auto const& [guid, player] : GetPlayers())
  {
    if (!player->IsAlive() || player->IsBeingTeleported() || player->IsGameMaster())
      continue;

    // Keep the timeout on the upper platforms, clear of the landing area.
    if (clearPlatforms && player->GetPositionZ() >= 7265.0f &&
        player->GetExactDist2d(GetTeamStartPosition(player->GetBgTeamId())) < 41.0f)
      SendToLanding(player);
    else if (player->GetPositionZ() < 7230.0f)
      HandlePlayerUnderMap(player);
  }
}

void BattlegroundED::FillInitialWorldStates(WorldPacket& data)
{
  data << uint32(0x9f3) << uint32(1);
  Arena::FillInitialWorldStates(data);
}
