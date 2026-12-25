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
constexpr uint32 BackstabCastKitId   = 253;
constexpr uint32 BackstabImpactKitId = 410;
} // namespace

bool isSinisterStrike(SpellInfo const* spellInfo)
{
  if (!spellInfo || spellInfo->SpellFamilyName != SPELLFAMILY_ROGUE)
    return false;

  return (spellInfo->SpellFamilyFlags[0] & 0x800002) == 0x800002;
}

bool glyphOfSinisterStrikeAwardsComboPoint(SpellInfo const* procSpell) { return isSinisterStrike(procSpell); }

int32 improvedSinisterStrikeBehindBonusPct(bool hasRank1, bool hasRank2)
{
  if (hasRank2)
    return 30;

  return hasRank1 ? 15 : 0;
}

int32 lightningReflexesFeintDamageReductionPct(bool hasRank1, bool hasRank2, bool hasRank3)
{
  if (hasRank3)
    return 10;

  if (hasRank2)
    return 6;

  return hasRank1 ? 3 : 0;
}

bool isExposeArmor(SpellInfo const* spellInfo)
{
  if (!spellInfo || spellInfo->SpellFamilyName != SPELLFAMILY_ROGUE)
    return false;

  return (spellInfo->SpellFamilyFlags[0] & 0x80000) != 0;
}

int32 armorbreakerExposeArmorDurationBonusMs(bool hasRank1, bool hasRank2, bool hasRank3, uint8 comboPoints)
{
  int32 rank = hasRank3 ? 3 : (hasRank2 ? 2 : (hasRank1 ? 1 : 0));
  return int32(comboPoints) * int32(IN_MILLISECONDS) * rank;
}

bool isSprint(SpellInfo const* spellInfo)
{
  if (!spellInfo || spellInfo->SpellFamilyName != SPELLFAMILY_ROGUE)
    return false;

  return (spellInfo->SpellFamilyFlags[0] & 0x40) != 0;
}

uint32 persistentPursuitBreakChance(bool hasRank1, bool hasRank2)
{
  if (hasRank2)
    return 100;

  return hasRank1 ? 50 : 0;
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

int32 fleshripperApBonus(uint8 comboPoints, float attackPower)
{
  return int32(attackPower * comboPoints * FleshripperApScalePerCombo);
}

int32 fleshripperConeApBonus(uint8 comboPoints, float attackPower)
{
  return int32(attackPower * comboPoints * FleshripperConeApScalePerCombo);
}

int32 smearedInBloodDurationBonusMs(int32 comboPoints)
{
  return comboPoints > 0 ? comboPoints * (int32(IN_MILLISECONDS) / 2) : 0;
}

bool isBlindOrKidneyShotMechanicMask(SpellInfo const* spellInfo, uint32 mechanicMask)
{
  if (!spellInfo || spellInfo->SpellFamilyName != SPELLFAMILY_ROGUE)
    return false;

  // Kidney Shot is a rogue stun with family flag 0x200000. Do not extend other
  // rogue stuns such as Cheap Shot.
  if ((mechanicMask & (uint32(1) << MECHANIC_STUN)) && (spellInfo->SpellFamilyFlags[0] & 0x200000))
    return true;

  // MECHANIC_DISORIENTED is also used by Scatter Shot and similar effects, so
  // only treat the rogue's own Blind spells as Blind.
  return (mechanicMask & (uint32(1) << MECHANIC_DISORIENTED)) != 0;
}

void applySmearedInBlood(Unit* caster, Unit* target, uint8 comboPoints)
{
  if (!caster || !target || !comboPoints)
    return;

  // The spell uses fixed die sides, so the base points are the aura amount:
  // the number of combo points spent on Fleshripper.
  int32 basePoints = int32(comboPoints);
  caster->CastCustomSpell(target, SmearedInBloodSpellId, &basePoints, nullptr, nullptr, true);
}

int32 preyOnTheWeakTricksOfTheTradeBonusPct(uint8 preyRank) { return 3 * int32(preyRank); }
} // namespace arenacraft::rogue
