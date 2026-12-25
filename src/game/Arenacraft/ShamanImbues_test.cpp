#include <doctest/doctest.h>

#include "ShamanImbues.hpp"
#include "SharedDefines.h"
#include "SpellInfo.h"

#include <memory>

namespace
{
std::unique_ptr<SpellInfo> makeShamanSpell(uint32 flags0)
{
  SpellEntry entry{};
  entry.EquippedItemClass   = -1;
  entry.SpellFamilyName     = SPELLFAMILY_SHAMAN;
  entry.SpellFamilyFlags[0] = flags0;
  return std::make_unique<SpellInfo>(&entry);
}
} // namespace

TEST_CASE("lava lash identifies off-hand weapon imbues by enchant id")
{
  using arenacraft::shaman::imbueFromEnchantId;
  using arenacraft::shaman::WeaponImbue;

  CHECK(imbueFromEnchantId(0) == WeaponImbue::None);
  CHECK(imbueFromEnchantId(999999) == WeaponImbue::None);

  // Every rank shares its imbue family; check rank 1 and the final WotLK rank.
  CHECK(imbueFromEnchantId(5) == WeaponImbue::Flametongue);
  CHECK(imbueFromEnchantId(3781) == WeaponImbue::Flametongue);
  CHECK(imbueFromEnchantId(2) == WeaponImbue::Frostbrand);
  CHECK(imbueFromEnchantId(3784) == WeaponImbue::Frostbrand);
  CHECK(imbueFromEnchantId(29) == WeaponImbue::Rockbiter);
  CHECK(imbueFromEnchantId(3032) == WeaponImbue::Rockbiter);
  CHECK(imbueFromEnchantId(283) == WeaponImbue::Windfury);
  CHECK(imbueFromEnchantId(3787) == WeaponImbue::Windfury);
}

TEST_CASE("lava lash only matches shaman shocks and wind shear")
{
  using namespace arenacraft::shaman;

  auto flameShock = makeShamanSpell(0x10000000);
  auto frostShock = makeShamanSpell(0x80000000);
  auto earthShock = makeShamanSpell(0x00100000);
  auto otherClass = makeShamanSpell(0x00000010);

  CHECK(isFlameShock(flameShock.get()));
  CHECK_FALSE(isFlameShock(frostShock.get()));
  CHECK(isFrostShock(frostShock.get()));
  CHECK_FALSE(isFrostShock(earthShock.get()));
  CHECK(isEarthShock(earthShock.get()));
  CHECK_FALSE(isEarthShock(flameShock.get()));
  CHECK_FALSE(isFlameShock(otherClass.get()));
  CHECK_FALSE(isFrostShock(otherClass.get()));
  CHECK_FALSE(isEarthShock(otherClass.get()));
  CHECK_FALSE(isFlameShock(nullptr));
  CHECK_FALSE(isFrostShock(nullptr));
  CHECK_FALSE(isEarthShock(nullptr));

  SpellEntry windShearEntry{};
  windShearEntry.Id                = WindShearSpellId;
  windShearEntry.EquippedItemClass = -1;
  SpellInfo windShear(&windShearEntry);
  CHECK(isWindShear(&windShear));
  CHECK_FALSE(isWindShear(nullptr));
  CHECK_FALSE(isWindShear(earthShock.get()));
}

TEST_CASE("lava lash flame shock remaining damage counts unexpired ticks")
{
  using arenacraft::shaman::remainingPeriodicDamage;

  CHECK(remainingPeriodicDamage(0, 6, 0) == 0);
  CHECK(remainingPeriodicDamage(250, 6, 0) == 1500);
  CHECK(remainingPeriodicDamage(250, 6, 3) == 750);
  CHECK(remainingPeriodicDamage(250, 6, 5) == 250);
  CHECK(remainingPeriodicDamage(250, 6, 6) == 0);
  CHECK(remainingPeriodicDamage(250, 6, 7) == 0);
  CHECK(remainingPeriodicDamage(-100, 6, 0) == 0);
}

TEST_CASE("gusty wind doubles wind shear lockout")
{
  using arenacraft::shaman::windShearLockoutDurationMs;

  CHECK(windShearLockoutDurationMs(2000, false) == 2000);
  CHECK(windShearLockoutDurationMs(2000, true) == 4000);
  CHECK(windShearLockoutDurationMs(0, true) == 0);
}
