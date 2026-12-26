#pragma once

#include "Define.h"

class Player;
class SpellInfo;

// Arenacraft custom mage glyphs tied to the baseline Combustion.
namespace arenacraft::mage
{
inline constexpr uint32 CombustionSpellId                  = 91430;
inline constexpr uint32 FlameAccelerantGlyphAuraId         = 91432;
inline constexpr uint32 BlastingGlyphAuraId                = 91434;
inline constexpr uint32 BlastingCooldownBuffSpellId        = 91435;
inline constexpr uint32 FlameAccelerantCooldownReductionMs = 5000;

[[nodiscard]] bool isFireball(SpellInfo const* spellInfo);

// Glyph of Fireball: successful Fireball impacts reduce the remaining
// Combustion cooldown by 5 sec.
void onFireballImpact(Player* caster, SpellInfo const* spellInfo);
} // namespace arenacraft::mage
