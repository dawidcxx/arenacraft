#include "Challenge.hpp"
#include "CosmeticVendor.hpp"
#include "DevRealm.hpp"
#include "Doomclaw.hpp"
#include "GeneralGoodsVendor.hpp"
#include "ItemVendor.hpp"
#include "PetAutocast.hpp"
#include "PreBuffs.hpp"
#include "SpecialityItemsVendor.hpp"
#include "fingerprint/FingerprintScripts.hpp"
#include "replay/ReplayScripts.hpp"
#include "soloq/SoloqNpc.hpp"
#include "transmog/Transmogrification.hpp"
#include "vip/Vip.hpp"

void AddArenacraftScripts()
{
  new arenacraft::DevRealmWorldScript();
  new arenacraft::ItemVendor();
  new arenacraft::ItemVendorStock();
  new arenacraft::GeneralGoodsVendor();
  new arenacraft::GeneralGoodsVendorStock();
  new arenacraft::CosmeticVendor();
  new arenacraft::CosmeticVendorStock();
  new arenacraft::SpecialityItemsVendor();
  new arenacraft::SpecialityItemsVendorStock();
  new arenacraft::Doomclaw();
  new arenacraft::DoomclawSetup();
  new arenacraft::DoomclawSpellTweaks();
  new arenacraft::DoomclawLoot();
  new arenacraft::ArenaPreBuffs();
  new arenacraft::transmog::TransmogPlayerScript();
  new arenacraft::soloq::SoloqNpc();
  new arenacraft::soloq::SoloqNpcSetup();
  new arenacraft::soloq::SoloqDriver();
  new arenacraft::soloq::SoloqBattlegroundScript();
  arenacraft::AddChallengeCommand();
  arenacraft::replay::AddReplayScripts();
  arenacraft::vip::AddVipScripts();
  arenacraft::fingerprint::AddFingerprintScripts();
  arenacraft::petautocast::AddPetAutocastScripts();
}
