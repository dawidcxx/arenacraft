#include <doctest/doctest.h>

#include "PriestTalents.hpp"

namespace
{
using arenacraft::priest::isEmpoweredHealingHeal;
using arenacraft::priest::isPrayerOfHealing;
} // namespace

TEST_CASE("priest prayer of healing ranks")
{
  for (uint32_t spellId : {596u, 996u, 10960u, 10961u, 25316u, 25308u, 48072u})
    CHECK(isPrayerOfHealing(spellId));

  CHECK_FALSE(isPrayerOfHealing(0));
  CHECK_FALSE(isPrayerOfHealing(48071)); // Flash Heal rank 11
  CHECK_FALSE(isPrayerOfHealing(91010)); // Archangel
}

TEST_CASE("priest empowered healing heal ranks")
{
  // Greater Heal
  for (uint32_t spellId : {2060u, 10963u, 10964u, 10965u, 25314u, 25210u, 25213u, 48062u, 48063u})
    CHECK(isEmpoweredHealingHeal(spellId));
  // Flash Heal
  for (uint32_t spellId : {2061u, 9472u, 9473u, 9474u, 10915u, 10916u, 10917u, 25233u, 25235u, 48070u, 48071u})
    CHECK(isEmpoweredHealingHeal(spellId));
  // Binding Heal
  for (uint32_t spellId : {32546u, 48119u, 48120u})
    CHECK(isEmpoweredHealingHeal(spellId));

  CHECK_FALSE(isEmpoweredHealingHeal(596));   // Prayer of Healing
  CHECK_FALSE(isEmpoweredHealingHeal(91010)); // Archangel
}

TEST_CASE("priest surge of light split buffs")
{
  using arenacraft::priest::surgeOfLightBuff;
  using arenacraft::priest::SurgeOfLightFlashHealBuffId;
  using arenacraft::priest::SurgeOfLightSmiteBuffId;

  // Offensive (non-positive) crits grant the Flash Heal buff; healing
  // (positive) crits grant the Smite buff.
  CHECK(surgeOfLightBuff(false) == SurgeOfLightFlashHealBuffId);
  CHECK(surgeOfLightBuff(true) == SurgeOfLightSmiteBuffId);
  CHECK(SurgeOfLightFlashHealBuffId != SurgeOfLightSmiteBuffId);
}

TEST_CASE("priest surge of light charge cap")
{
  using arenacraft::priest::SurgeOfLightFlashHealBuffId;
  using arenacraft::priest::SurgeOfLightMaxCharges;
  using arenacraft::priest::SurgeOfLightSmiteBuffId;
  using arenacraft::priest::surgeOfLightMaxCharges;

  // Fresh aura (0 charges) starts with 1; every proc while active adds one,
  // capped at two.
  CHECK(surgeOfLightMaxCharges(SurgeOfLightFlashHealBuffId, 0) == 1);
  CHECK(surgeOfLightMaxCharges(SurgeOfLightFlashHealBuffId, 1) == SurgeOfLightMaxCharges);
  CHECK(surgeOfLightMaxCharges(SurgeOfLightFlashHealBuffId, 2) == SurgeOfLightMaxCharges);
  CHECK(surgeOfLightMaxCharges(SurgeOfLightSmiteBuffId, 1) == SurgeOfLightMaxCharges);

  // Unrelated spells keep their DBC charge count.
  CHECK(surgeOfLightMaxCharges(33151, 1) == 0);
  CHECK(surgeOfLightMaxCharges(596, 0) == 0);
}
