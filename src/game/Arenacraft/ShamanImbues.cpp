#include "ShamanImbues.hpp"

#include <algorithm>
#include <limits>

#include "Item.h"
#include "Player.h"
#include "SharedDefines.h"
#include "SpellAuraEffects.h"
#include "SpellInfo.h"
#include "Unit.h"

namespace arenacraft::shaman
{
namespace
{
template <std::size_t N> bool contains(uint32 const (&list)[N], uint32 value)
{
  for (uint32 entry : list)
    if (entry == value)
      return true;

  return false;
}

constexpr uint32 FlametongueEnchantIds[] = {
    3, 4, 5, 523, 1665, 1666, 2634, 3779, 3780, 3781,
};

constexpr uint32 FrostbrandEnchantIds[] = {
    2, 12, 524, 1667, 1668, 2635, 3782, 3783, 3784,
};

constexpr uint32 WindfuryEnchantIds[] = {
    283, 284, 525, 1669, 2636, 3014, 3785, 3786, 3787,
};

// Rockbiter Weapon applies its temporary enchant through hidden rank/channel
// spells (EffectEnchantItemTmp picks the right one from weapon DPS).
constexpr uint32 RockbiterEnchantIds[] = {
    1, 6, 29, 503, 3021, 3022, 3023, 3024, 3025, 3026, 3027, 3028, 3029, 3030, 3031, 3032,
};

constexpr uint32 FlameShockFamilyFlag = 0x10000000;
constexpr uint32 FrostShockFamilyFlag = 0x80000000;
constexpr uint32 EarthShockFamilyFlag = 0x00100000;
} // namespace

WeaponImbue imbueFromEnchantId(uint32 enchantId)
{
  if (contains(FlametongueEnchantIds, enchantId))
    return WeaponImbue::Flametongue;

  if (contains(FrostbrandEnchantIds, enchantId))
    return WeaponImbue::Frostbrand;

  if (contains(RockbiterEnchantIds, enchantId))
    return WeaponImbue::Rockbiter;

  if (contains(WindfuryEnchantIds, enchantId))
    return WeaponImbue::Windfury;

  return WeaponImbue::None;
}

WeaponImbue offhandImbue(Unit const* caster)
{
  if (!caster || !caster->IsPlayer())
    return WeaponImbue::None;

  Player const* player = caster->ToPlayer();
  Item* const   item   = player->GetWeaponForAttack(OFF_ATTACK, true);
  if (!item)
    return WeaponImbue::None;

  return imbueFromEnchantId(item->GetEnchantmentId(TEMP_ENCHANTMENT_SLOT));
}

bool isFlameShock(SpellInfo const* spellInfo)
{
  return spellInfo && spellInfo->SpellFamilyName == SPELLFAMILY_SHAMAN &&
         (spellInfo->SpellFamilyFlags[0] & FlameShockFamilyFlag) != 0;
}

bool isFrostShock(SpellInfo const* spellInfo)
{
  return spellInfo && spellInfo->SpellFamilyName == SPELLFAMILY_SHAMAN &&
         (spellInfo->SpellFamilyFlags[0] & FrostShockFamilyFlag) != 0;
}

bool isEarthShock(SpellInfo const* spellInfo)
{
  return spellInfo && spellInfo->SpellFamilyName == SPELLFAMILY_SHAMAN &&
         (spellInfo->SpellFamilyFlags[0] & EarthShockFamilyFlag) != 0;
}

bool isWindShear(SpellInfo const* spellInfo) { return spellInfo && spellInfo->Id == WindShearSpellId; }

int32 remainingPeriodicDamage(int32 tickAmount, int32 totalTicks, uint32 tickNumber)
{
  int32 const remainingTicks = std::max<int32>(0, totalTicks) - int32(tickNumber);
  if (tickAmount <= 0 || remainingTicks <= 0)
    return 0;

  int64 const total = int64(tickAmount) * int64(remainingTicks);
  return int32(std::min<int64>(total, std::numeric_limits<int32>::max()));
}

int32 flameShockRemainingDamage(Unit const* caster, Unit const* target)
{
  if (!caster || !target)
    return 0;

  AuraEffect const* flameShock = target->GetAuraEffect(SPELL_AURA_PERIODIC_DAMAGE, SPELLFAMILY_SHAMAN,
                                                       FlameShockFamilyFlag, 0, 0, caster->GetGUID());
  if (!flameShock)
    return 0;

  return remainingPeriodicDamage(flameShock->GetAmount(), flameShock->GetTotalTicks(), flameShock->GetTickNumber());
}

int32 windShearLockoutDurationMs(int32 baseDurationMs, bool hasGustyWind)
{
  if (baseDurationMs <= 0 || !hasGustyWind)
    return baseDurationMs;

  return baseDurationMs * 2;
}

int32 rockbiterBonusPct(Unit const* caster)
{
  if (!caster)
    return 0;

  if (AuraEffect const* focus = caster->GetAuraEffect(RockbiterFocusSpellId, EFFECT_0))
    return focus->GetAmount();

  return 0;
}

void applyLavaLashImbue(Unit* caster, Unit* target)
{
  if (!caster || !target || !target->IsAlive())
    return;

  switch (offhandImbue(caster))
  {
  case WeaponImbue::Flametongue:
  {
    int32 const remainingDamage = flameShockRemainingDamage(caster, target);
    if (remainingDamage > 0)
      caster->CastCustomSpell(FlametongueLashSpellId, SPELLVALUE_BASE_POINT0, remainingDamage, target, true);
    break;
  }
  case WeaponImbue::Frostbrand:
    if (target->GetAuraEffect(SPELL_AURA_MOD_DECREASE_SPEED, SPELLFAMILY_SHAMAN, FrostShockFamilyFlag, 0, 0,
                              caster->GetGUID()))
      caster->CastSpell(target, FrostbrandRootSpellId, true);
    break;
  case WeaponImbue::Rockbiter:
    caster->CastSpell(caster, RockbiterFocusSpellId, true);
    break;
  case WeaponImbue::Windfury:
    caster->CastSpell(target, GustyWindSpellId, true);
    break;
  default:
    break;
  }
}
} // namespace arenacraft::shaman
