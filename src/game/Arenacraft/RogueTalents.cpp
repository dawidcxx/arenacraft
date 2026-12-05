#include "RogueTalents.hpp"

#include <algorithm>

#include "SharedDefines.h"
#include "SpellInfo.h"
#include "Unit.h"

namespace arenacraft::rogue
{
namespace
{
// SpellVisual.dbc row 155 (Backstab): CastingKit 253, ImpactKit 410. The
// client plays SMSG_PLAY_SPELL_VISUAL / SMSG_PLAY_SPELL_IMPACT kits, not the
// SpellVisual row itself. Sinister Strike's own visual is SpellVisual 253.
constexpr uint32_t BackstabCastKitId   = 253;
constexpr uint32_t BackstabImpactKitId = 410;
} // namespace

bool isSinisterStrike(SpellInfo const* spellInfo)
{
  if (!spellInfo || spellInfo->SpellFamilyName != SPELLFAMILY_ROGUE)
    return false;

  return (spellInfo->SpellFamilyFlags[0] & 0x800002) == 0x800002;
}

bool glyphOfSinisterStrikeAwardsComboPoint(SpellInfo const* procSpell, bool targetInFront)
{
  return !targetInFront && isSinisterStrike(procSpell);
}

int32_t improvedSinisterStrikeBehindBonusPct(bool hasRank1, bool hasRank2)
{
  if (hasRank2)
    return 20;

  return hasRank1 ? 10 : 0;
}

float adrenalineRushPoisonProcChance(float chance, bool hasAdrenalineRush)
{
  if (!hasAdrenalineRush || chance <= 0.0f)
    return chance;

  return std::min(chance * 2.0f, 100.0f);
}

void playBackstabVisual(Unit* caster, Unit* target)
{
  if (!caster || !target)
    return;

  caster->SendPlaySpellVisual(BackstabCastKitId);
  caster->SendPlaySpellImpact(target->GetGUID(), BackstabImpactKitId);
}

int32_t fleshripperApBonus(uint8_t comboPoints, float attackPower)
{
  return int32_t(attackPower * comboPoints * FleshripperApScalePerCombo);
}

int32_t smearedInBloodDurationBonusMs(int32_t comboPoints)
{
  return comboPoints > 0 ? comboPoints * int32_t(IN_MILLISECONDS) : 0;
}

bool isBlindOrFearMechanicMask(uint32_t mechanicMask)
{
  return (mechanicMask & ((uint32_t(1) << MECHANIC_DISORIENTED) | (uint32_t(1) << MECHANIC_FEAR))) != 0;
}

void applySmearedInBlood(Unit* caster, Unit* target, uint8_t comboPoints)
{
  if (!caster || !target || !comboPoints)
    return;

  // The spell uses fixed die sides, so the base points are the aura amount:
  // the number of combo points spent on Fleshripper.
  int32_t basePoints = int32_t(comboPoints);
  caster->CastCustomSpell(target, SmearedInBloodSpellId, &basePoints, nullptr, nullptr, true);
}

int32_t preyOnTheWeakTricksOfTheTradeBonusPct(uint8_t preyRank) { return 3 * int32_t(preyRank); }
} // namespace arenacraft::rogue
