#include "MageGlyphs.hpp"

#include "Player.h"
#include "SharedDefines.h"
#include "SpellInfo.h"

namespace arenacraft::mage
{
bool isFireball(SpellInfo const* spellInfo)
{
  return spellInfo && spellInfo->SpellFamilyName == SPELLFAMILY_MAGE && (spellInfo->SpellFamilyFlags[0] & 0x00000001) &&
         (spellInfo->SpellFamilyFlags[2] & 0x00000008);
}

void onFireballImpact(Player* caster, SpellInfo const* spellInfo)
{
  if (!caster || !isFireball(spellInfo) || !caster->HasAura(FlameAccelerantGlyphAuraId))
    return;

  uint32 remaining = caster->GetSpellCooldownDelay(CombustionSpellId);
  if (!remaining)
    return;

  if (remaining <= FlameAccelerantCooldownReductionMs)
    caster->RemoveSpellCooldown(CombustionSpellId, true);
  else
    caster->ModifySpellCooldown(CombustionSpellId, -int32(FlameAccelerantCooldownReductionMs));
}
} // namespace arenacraft::mage
