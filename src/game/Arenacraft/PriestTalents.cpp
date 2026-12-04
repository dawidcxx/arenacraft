#include "PriestTalents.hpp"

#include <cstddef>

#include "DevRealm.hpp"
#include "SharedDefines.h"
#include "SpellAuraEffects.h"
#include "SpellInfo.h"
#include "Unit.h"

namespace arenacraft::priest
{
namespace
{
// Player-castable ranks only (SkillLineAbility rows with skill 56, class 16).
constexpr uint32_t PrayerOfHealingSpells[] = {
    596,   // rank 1
    996,   // rank 2
    10960, // rank 3
    10961, // rank 4
    25316, // rank 5
    25308, // rank 6
    48072, // rank 7
};

constexpr uint32_t EmpoweredHealingHealSpells[] = {
    // Greater Heal
    2060,
    10963,
    10964,
    10965,
    25314,
    25210,
    25213,
    48062,
    48063,
    // Flash Heal
    2061,
    9472,
    9473,
    9474,
    10915,
    10916,
    10917,
    25233,
    25235,
    48070,
    48071,
    // Binding Heal
    32546,
    48119,
    48120,
};

constexpr uint32_t EmpoweredHealingRankSpells[] = {33158, 33159, 33160, 33161, 33162};

// Player-castable ranks. Surge of Light reacts only to these two spells, so
// the lists stay explicit: the 0x800 family flag also covers Greater Heal.
constexpr uint32_t FlashHealSpells[] = {
    2061, 9472, 9473, 9474, 10915, 10916, 10917, 25233, 25235, 48070, 48071,
};

constexpr uint32_t SmiteSpells[] = {
    585, 591, 598, 984, 1004, 6060, 10933, 10934, 25363, 25364, 48122, 48123,
};

// Surge of Light rank 1/2 (Talent.dbc); the proc conditions live in
// `spell_proc_event` row -33150 (crit only).
constexpr uint32_t SurgeOfLightTalentSpells[] = {33150, 33154};

template <std::size_t N> bool contains(uint32_t const (&list)[N], uint32_t value)
{
  for (uint32_t entry : list)
    if (entry == value)
      return true;

  return false;
}
} // namespace

bool isPrayerOfHealing(uint32_t spellId) { return contains(PrayerOfHealingSpells, spellId); }

bool isEmpoweredHealingHeal(uint32_t spellId) { return contains(EmpoweredHealingHealSpells, spellId); }

bool isEmpoweredHealingHeal(SpellInfo const* spellInfo)
{
  if (!spellInfo)
    return false;

  if (isEmpoweredHealingHeal(spellInfo->Id))
    return true;

  // Family flags cover every rank and the duplicate trainer spells:
  // Greater Heal 0x1000, Flash Heal 0x0800, Binding Heal flags[1] 0x0004.
  return spellInfo->SpellFamilyName == SPELLFAMILY_PRIEST && spellInfo->HasEffect(SPELL_EFFECT_HEAL) &&
         ((spellInfo->SpellFamilyFlags[0] & 0x1000) || (spellInfo->SpellFamilyFlags[0] & 0x800) ||
          (spellInfo->SpellFamilyFlags[1] & 0x4));
}

bool isFlashHeal(uint32_t spellId) { return contains(FlashHealSpells, spellId); }

bool isSmite(uint32_t spellId) { return contains(SmiteSpells, spellId); }

int32_t holyAffinityFearReductionMs(Unit const* caster)
{
  if (!isDevRealm() || !caster)
    return 0;

  // The dummy effect carries the flat reduction (2 sec) so the tooltip and the
  // server stay in sync through the DBC overlay.
  if (AuraEffect const* marker = caster->GetAuraEffect(HolyAffinitySpellId, EFFECT_1))
    if (marker->GetAmount() > 0)
      return marker->GetAmount() * 1000;

  // Fallback for an aura created from an older DBC split.
  if (caster->HasAura(HolyAffinitySpellId))
    return 2000;

  return 0;
}

int32_t holyAffinityFearCooldownIncreaseMs(Unit const* caster)
{
  if (!isDevRealm() || !caster)
    return 0;

  // The dummy effect carries the flat increase (3 sec) so the tooltip and the
  // server stay in sync through the DBC overlay.
  if (AuraEffect const* marker = caster->GetAuraEffect(HolyAffinitySpellId, EFFECT_2))
    if (marker->GetAmount() > 0)
      return marker->GetAmount() * 1000;

  // Fallback for an aura created from an older DBC split.
  if (caster->HasAura(HolyAffinitySpellId))
    return 3000;

  return 0;
}

bool prayerOfHealingAppliesArchangel(uint32_t spellId, Unit const* caster)
{
  return isDevRealm() && caster && isPrayerOfHealing(spellId) && caster->HasAura(ArchangelsPrayerSpellId);
}

int32_t empoweredHealingManaRefundPct(Unit const* caster, SpellInfo const* spellInfo)
{
  if (!isDevRealm() || !caster || !isEmpoweredHealingHeal(spellInfo))
    return 0;

  for (uint32_t rankSpell : EmpoweredHealingRankSpells)
  {
    // The third (dummy) effect on Empowered Healing ranks carries 10..50.
    if (AuraEffect const* marker = caster->GetAuraEffect(rankSpell, EFFECT_2))
      if (marker->GetAmount() > 0)
        return marker->GetAmount();

    // Fallback for an aura created from an older DBC split (only effects 0/1):
    // derive the percentage from the rank, 10/20/30/40/50.
    if (caster->HasAura(rankSpell))
      return int32_t(10 * (rankSpell - EmpoweredHealingRankSpells[0]) + 10);
  }

  return 0;
}

void applyHealingRemnant(Unit* caster, Unit* target, SpellInfo const* spellInfo, int32_t effectiveHeal)
{
  if (!isDevRealm() || !caster || !target || !spellInfo || effectiveHeal <= 0)
    return;

  if (caster->GetTypeId() != TYPEID_PLAYER || !target->IsAlive())
    return;

  // Flash Heal 0x800, Greater Heal 0x1000. Binding Heal (flags[1] 0x4) is
  // deliberately excluded: the talent only names Flash Heal and Greater Heal.
  if (spellInfo->SpellFamilyName != SPELLFAMILY_PRIEST || !spellInfo->HasEffect(SPELL_EFFECT_HEAL) ||
      !(spellInfo->SpellFamilyFlags[0] & (0x800 | 0x1000)))
    return;

  // The dummy effect carries the remnant percentage (10/20/30/40/50) so the
  // tooltip and the server stay in sync through the DBC overlay. Stock Divine
  // Providence uses effect 1 for SPELLMOD_DOT, so only accept the dummy marker.
  AuraEffect const* marker     = caster->GetAuraEffectOfRankedSpell(DivineProvidenceTalentSpellId, EFFECT_1);
  int32_t           remnantPct = (marker && marker->GetAuraType() == SPELL_AURA_DUMMY) ? marker->GetAmount() : 0;
  if (remnantPct <= 0)
  {
    // Fallback for a stock-layout aura: effect 0 is the 2/4/6/8/10% healing
    // increase, so the remnant is 10/20/30/40/50%.
    if (AuraEffect const* healBonus = caster->GetAuraEffectOfRankedSpell(DivineProvidenceTalentSpellId, EFFECT_0))
      remnantPct = healBonus->GetAmount() * 5;
  }
  if (remnantPct <= 0)
    return;

  int32_t total   = int32_t(int64_t(effectiveHeal) * remnantPct / 100);
  int32_t perTick = total / HealingRemnantTicks;
  if (perTick <= 0)
    return;

  target->CastRolledPeriodicSpell(caster, HealingRemnantSpellId, SPELL_AURA_PERIODIC_HEAL, perTick, EFFECT_0);
}

bool isSurgeOfLightTalent(uint32_t spellId) { return isDevRealm() && contains(SurgeOfLightTalentSpells, spellId); }

uint32_t surgeOfLightBuff(uint32_t procSpellId)
{
  if (isFlashHeal(procSpellId))
    return SurgeOfLightSmiteBuffId;

  if (isSmite(procSpellId))
    return SurgeOfLightFlashHealBuffId;

  return 0;
}

uint32_t surgeOfLightBuff(SpellInfo const* procSpell) { return procSpell ? surgeOfLightBuff(procSpell->Id) : 0; }

uint32_t surgeOfLightMaxCharges(uint32_t spellId, uint8_t currentCharges)
{
  if (spellId != SurgeOfLightFlashHealBuffId && spellId != SurgeOfLightSmiteBuffId)
    return 0;

  return currentCharges < SurgeOfLightMaxCharges ? uint32_t(currentCharges) + 1 : SurgeOfLightMaxCharges;
}
} // namespace arenacraft::priest
