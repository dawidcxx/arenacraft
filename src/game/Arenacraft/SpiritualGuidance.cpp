#include "SpiritualGuidance.hpp"

#include "Unit.h"

namespace arenacraft::spiritualGuidance
{
namespace
{
constexpr uint32_t RankSpells[] = {14901, 15028, 15029, 15030, 15031};
}

bool isRankSpell(uint32_t spellId)
{
  for (uint32_t rankSpell : RankSpells)
    if (spellId == rankSpell)
      return true;

  return false;
}

float manaPerFive(float spellCritPercent, int32_t effectAmount)
{
  // EffectBasePoints are 0/1/2/3/4; 20% crit at 5/5 gives 100 mp5.
  return (spellCritPercent > 0.0f ? spellCritPercent : 0.0f) * float(effectAmount);
}

bool isReworked(Unit const* unit)
{
  if (!unit)
    return false;

  for (uint32_t rankSpell : RankSpells)
    if (unit->HasAura(rankSpell))
      return true;

  return false;
}
} // namespace arenacraft::spiritualGuidance
