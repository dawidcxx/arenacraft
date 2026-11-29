#include "SpiritualGuidance.hpp"

#include "DevRealm.hpp"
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

bool isReworkedSpell(uint32_t spellId) { return isDevRealm() && isRankSpell(spellId); }

float spellPower(float spellCritPercent, int32_t effectAmount)
{
  // EffectBasePoints are 1/3/5/7/9, so the DBC effect value already is the
  // spell power per 1% crit (2/4/6/8/10). 20% crit at 5/5 -> 10 * 20 = 200.
  return (spellCritPercent > 0.0f ? spellCritPercent : 0.0f) * float(effectAmount);
}

bool isReworked(Unit const* unit)
{
  if (!isDevRealm() || !unit)
    return false;

  for (uint32_t rankSpell : RankSpells)
    if (unit->HasAura(rankSpell))
      return true;

  return false;
}
} // namespace arenacraft::spiritualGuidance
