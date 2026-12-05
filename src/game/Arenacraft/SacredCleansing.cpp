#include "SacredCleansing.hpp"

#include <algorithm>
#include <iterator>

#include "Random.h"
#include "SharedDefines.h"
#include "SpellAuras.h"
#include "SpellInfo.h"
#include "SpellMgr.h"
#include "Unit.h"

namespace arenacraft::sacredCleansing
{
namespace
{
// Replays one Cleanse pass: up to one poison, one disease and one magic effect.
// Returns how many effects were actually removed. Uses the same dispellable
// aura list, dispel chance and RemoveAurasDueToSpellByDispel path as Cleanse,
// so resistances and aura scripts behave normally.
uint32_t dispelCleanseEffects(Unit* caster, Unit* target)
{
  SpellInfo const* cleanseInfo = sSpellMgr->GetSpellInfo(CleanseSpellId);
  if (!cleanseInfo)
    return 0;

  uint32_t removed = 0;
  for (uint32_t dispelType : {DISPEL_POISON, DISPEL_DISEASE, DISPEL_MAGIC})
  {
    uint32_t          dispelMask = SpellInfo::GetDispelMask(DispelType(dispelType));
    DispelChargesList dispelList;
    target->GetDispellableAuraList(caster, dispelMask, dispelList, cleanseInfo);

    while (!dispelList.empty())
    {
      DispelChargesList::iterator itr = dispelList.begin();
      std::advance(itr, urand(0, uint32_t(dispelList.size() - 1)));

      Aura* aura   = itr->first;
      int32 chance = aura->CalcDispelChance(target, !target->IsFriendlyTo(caster));
      if (!chance)
      {
        dispelList.erase(itr);
        continue;
      }

      if (!roll_chance_i(chance))
        break;

      target->RemoveAurasDueToSpellByDispel(aura->GetId(), CleanseSpellId, aura->GetCasterGUID(), caster, 1);
      ++removed;
      break;
    }
  }

  return removed;
}
} // namespace

bool isCleansingDispelType(uint32_t dispelType)
{
  return dispelType == DISPEL_MAGIC || dispelType == DISPEL_DISEASE || dispelType == DISPEL_POISON;
}

uint8_t nextStackCount(uint8_t current, uint32_t removed)
{
  if (!removed)
    return current;

  return uint8_t(std::min<uint32_t>(MaxStacks, uint32_t(current) + removed));
}

uint8_t remainingStackCount(uint8_t current, uint32_t consumed)
{
  if (consumed >= current)
    return 0;

  return uint8_t(current - consumed);
}

void applyStacks(Unit* caster, Unit* target, uint32_t removed)
{
  if (!caster || !target || !removed || !caster->HasAura(SpellId))
    return;

  Aura*   aura    = target->GetAura(BuffSpellId, caster->GetGUID());
  uint8_t current = aura ? aura->GetStackAmount() : 0;
  uint8_t next    = nextStackCount(current, removed);
  if (next == current)
  {
    if (aura)
      aura->RefreshDuration();
    return;
  }

  if (!aura)
    aura = caster->AddAura(BuffSpellId, target);

  if (!aura)
    return;

  aura->SetStackAmount(next);
  aura->RefreshDuration();
}

void consumeForHolyShock(Unit* caster, Unit* target)
{
  if (!caster || !target || !target->IsFriendlyTo(caster) || !caster->HasAura(SpellId))
    return;

  Aura* aura = target->GetAura(BuffSpellId);
  if (!aura)
    return;

  uint8_t stacks = aura->GetStackAmount();
  if (!stacks)
    return;

  // Each stack gives one Cleanse pass; only effects that actually come off
  // consume a stack, so a target with two debuffs keeps the rest.
  uint32_t consumed = 0;
  for (uint8_t i = 0; i < stacks; ++i)
    consumed += dispelCleanseEffects(caster, target);

  if (!consumed)
    return;

  uint8_t remaining = remainingStackCount(stacks, consumed);
  if (!remaining)
  {
    target->RemoveAurasDueToSpell(BuffSpellId);
    return;
  }

  if (Aura* aura = target->GetAura(BuffSpellId))
    aura->SetStackAmount(remaining);
}
} // namespace arenacraft::sacredCleansing
