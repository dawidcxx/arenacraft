#include <doctest/doctest.h>

#include "RogueTalents.hpp"
#include "SharedDefines.h"
#include "SpellInfo.h"

#include <memory>

namespace
{
std::unique_ptr<SpellInfo> makeSpell(uint32 familyName, uint32 familyFlags0)
{
  SpellEntry entry{};
  entry.EquippedItemClass   = -1;
  entry.SpellFamilyName     = familyName;
  entry.SpellFamilyFlags[0] = familyFlags0;
  return std::make_unique<SpellInfo>(&entry);
}
} // namespace

TEST_CASE("improved sinister strike behind crit chance by rank")
{
  using arenacraft::rogue::improvedSinisterStrikeBehindBonusPct;

  CHECK(improvedSinisterStrikeBehindBonusPct(false, false) == 0);
  CHECK(improvedSinisterStrikeBehindBonusPct(true, false) == 15);
  CHECK(improvedSinisterStrikeBehindBonusPct(false, true) == 30);
  CHECK(improvedSinisterStrikeBehindBonusPct(true, true) == 30);
}

TEST_CASE("lightning reflexes feint damage reduction by rank")
{
  using arenacraft::rogue::lightningReflexesFeintDamageReductionPct;

  CHECK(lightningReflexesFeintDamageReductionPct(false, false, false) == 0);
  CHECK(lightningReflexesFeintDamageReductionPct(true, false, false) == 3);
  CHECK(lightningReflexesFeintDamageReductionPct(false, true, false) == 6);
  CHECK(lightningReflexesFeintDamageReductionPct(false, false, true) == 10);
  CHECK(lightningReflexesFeintDamageReductionPct(true, true, true) == 10);
}

TEST_CASE("armorbreaker extends expose armor per combo point by rank")
{
  using arenacraft::rogue::armorbreakerExposeArmorDurationBonusMs;

  CHECK(armorbreakerExposeArmorDurationBonusMs(false, false, false, 5) == 0);
  CHECK(armorbreakerExposeArmorDurationBonusMs(true, false, false, 0) == 0);
  CHECK(armorbreakerExposeArmorDurationBonusMs(true, false, false, 1) == 1000);
  CHECK(armorbreakerExposeArmorDurationBonusMs(true, false, false, 5) == 5000);
  CHECK(armorbreakerExposeArmorDurationBonusMs(false, true, false, 5) == 10000);
  CHECK(armorbreakerExposeArmorDurationBonusMs(false, false, true, 5) == 15000);
  CHECK(armorbreakerExposeArmorDurationBonusMs(true, true, true, 5) == 15000);
}

TEST_CASE("armorbreaker only matches rogue expose armor")
{
  using arenacraft::rogue::isExposeArmor;

  auto exposeArmor = makeSpell(SPELLFAMILY_ROGUE, 0x80000);
  auto eviscerate  = makeSpell(SPELLFAMILY_ROGUE, 0x20000);
  // Another class using the same flag bit is not Expose Armor.
  auto otherClass = makeSpell(SPELLFAMILY_HUNTER, 0x80000);

  CHECK(isExposeArmor(exposeArmor.get()));
  CHECK_FALSE(isExposeArmor(eviscerate.get()));
  CHECK_FALSE(isExposeArmor(otherClass.get()));
  CHECK_FALSE(isExposeArmor(nullptr));
}

TEST_CASE("persistent pursuit break chance by rank")
{
  using arenacraft::rogue::persistentPursuitBreakChance;

  CHECK(persistentPursuitBreakChance(false, false) == 0);
  CHECK(persistentPursuitBreakChance(true, false) == 50);
  CHECK(persistentPursuitBreakChance(false, true) == 100);
  CHECK(persistentPursuitBreakChance(true, true) == 100);
}

TEST_CASE("persistent pursuit only matches rogue sprint")
{
  using arenacraft::rogue::isSprint;

  auto sprint     = makeSpell(SPELLFAMILY_ROGUE, 0x40);
  auto eviscerate = makeSpell(SPELLFAMILY_ROGUE, 0x20);
  // Wing Clip also carries family flag 0x40, but in the hunter family.
  auto wingClip = makeSpell(SPELLFAMILY_HUNTER, 0x40);

  CHECK(isSprint(sprint.get()));
  CHECK_FALSE(isSprint(eviscerate.get()));
  CHECK_FALSE(isSprint(wingClip.get()));
  CHECK_FALSE(isSprint(nullptr));
}

TEST_CASE("adrenaline rush doubles poison proc chance")
{
  using arenacraft::rogue::adrenalineRushPoisonProcChance;

  CHECK(adrenalineRushPoisonProcChance(20.0f, false) == doctest::Approx(20.0f));
  CHECK(adrenalineRushPoisonProcChance(20.0f, true) == doctest::Approx(40.0f));
  CHECK(adrenalineRushPoisonProcChance(60.0f, true) == doctest::Approx(100.0f));
  CHECK(adrenalineRushPoisonProcChance(100.0f, true) == doctest::Approx(100.0f));
  CHECK(adrenalineRushPoisonProcChance(0.0f, true) == doctest::Approx(0.0f));
}

TEST_CASE("improved sinister strike only matches sinister strike")
{
  using arenacraft::rogue::isSinisterStrike;

  auto sinisterStrike = makeSpell(SPELLFAMILY_ROGUE, 0x800002);
  auto backstab       = makeSpell(SPELLFAMILY_ROGUE, 0x800004);
  auto mutilate       = makeSpell(SPELLFAMILY_ROGUE, 0x00000000);
  auto mageSpell      = makeSpell(SPELLFAMILY_MAGE, 0x800002);

  CHECK(isSinisterStrike(sinisterStrike.get()));
  CHECK_FALSE(isSinisterStrike(backstab.get()));
  CHECK_FALSE(isSinisterStrike(mutilate.get()));
  CHECK_FALSE(isSinisterStrike(mageSpell.get()));
  CHECK_FALSE(isSinisterStrike(nullptr));
}

TEST_CASE("glyph of sinister strike only awards combo point on sinister strike criticals")
{
  using arenacraft::rogue::glyphOfSinisterStrikeAwardsComboPoint;

  auto sinisterStrike = makeSpell(SPELLFAMILY_ROGUE, 0x800002);
  auto backstab       = makeSpell(SPELLFAMILY_ROGUE, 0x800004);

  CHECK(glyphOfSinisterStrikeAwardsComboPoint(sinisterStrike.get()));
  CHECK_FALSE(glyphOfSinisterStrikeAwardsComboPoint(backstab.get()));
  CHECK_FALSE(glyphOfSinisterStrikeAwardsComboPoint(nullptr));
}

TEST_CASE("prey on the weak adds tricks of the trade damage per rank")
{
  using arenacraft::rogue::preyOnTheWeakTricksOfTheTradeBonusPct;

  CHECK(preyOnTheWeakTricksOfTheTradeBonusPct(0) == 0);
  CHECK(preyOnTheWeakTricksOfTheTradeBonusPct(1) == 3);
  CHECK(preyOnTheWeakTricksOfTheTradeBonusPct(2) == 6);
  CHECK(preyOnTheWeakTricksOfTheTradeBonusPct(5) == 15);
}

TEST_CASE("fleshripper attack power scaling is twice eviscerate")
{
  using arenacraft::rogue::fleshripperApBonus;

  CHECK(fleshripperApBonus(0, 5000.0f) == 0);
  CHECK(fleshripperApBonus(1, 5000.0f) == 700);
  CHECK(fleshripperApBonus(5, 5000.0f) == 3500);
  CHECK(fleshripperApBonus(5, 100.0f) == 70);
}

TEST_CASE("fleshripper shadow cone attack power scaling is half the main hit")
{
  using arenacraft::rogue::fleshripperConeApBonus;

  CHECK(fleshripperConeApBonus(0, 5000.0f) == 0);
  CHECK(fleshripperConeApBonus(1, 5000.0f) == 350);
  CHECK(fleshripperConeApBonus(5, 5000.0f) == 1750);
  CHECK(fleshripperConeApBonus(5, 100.0f) == 35);
}

TEST_CASE("smeared in blood extends blind and kidney shot duration per combo point")
{
  using arenacraft::rogue::isBlindOrKidneyShotMechanicMask;
  using arenacraft::rogue::smearedInBloodDurationBonusMs;

  CHECK(smearedInBloodDurationBonusMs(0) == 0);
  CHECK(smearedInBloodDurationBonusMs(1) == 500);
  CHECK(smearedInBloodDurationBonusMs(5) == 2500);

  auto rogueBlind     = makeSpell(SPELLFAMILY_ROGUE, 0x1000000);
  auto rogueKidney    = makeSpell(SPELLFAMILY_ROGUE, 0x200000);
  auto rogueCheapShot = makeSpell(SPELLFAMILY_ROGUE, 0x400);
  auto hunter         = makeSpell(SPELLFAMILY_HUNTER, 0);
  auto warlock        = makeSpell(SPELLFAMILY_WARLOCK, 0);

  CHECK(isBlindOrKidneyShotMechanicMask(rogueBlind.get(), 1u << MECHANIC_DISORIENTED));
  CHECK_FALSE(isBlindOrKidneyShotMechanicMask(rogueBlind.get(), 1u << MECHANIC_STUN));
  CHECK(isBlindOrKidneyShotMechanicMask(rogueKidney.get(), 1u << MECHANIC_STUN));
  CHECK_FALSE(isBlindOrKidneyShotMechanicMask(rogueCheapShot.get(), 1u << MECHANIC_STUN));
  CHECK_FALSE(isBlindOrKidneyShotMechanicMask(hunter.get(), 1u << MECHANIC_DISORIENTED));
  CHECK_FALSE(isBlindOrKidneyShotMechanicMask(warlock.get(), 1u << MECHANIC_FEAR));
  CHECK_FALSE(isBlindOrKidneyShotMechanicMask(hunter.get(), (1u << MECHANIC_FEAR) | (1u << MECHANIC_STUN)));
  CHECK_FALSE(isBlindOrKidneyShotMechanicMask(nullptr, 1u << MECHANIC_DISORIENTED));
}
