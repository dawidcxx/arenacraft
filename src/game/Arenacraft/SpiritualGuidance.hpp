#pragma once

#include <cstdint>

class Unit;

// PTR rework of Spiritual Guidance (priest Holy talent 402). Stock 3.3.5
// turns 5/10/15/20/25% of the player's Spirit into spell power; the PTR version
// instead turns Holy spell critical strike chance into 1/2/3/4/5 mana per
// five seconds per 1% crit, including while casting.
namespace arenacraft::spiritualGuidance
{
// The five rank spells of the talent.
[[nodiscard]] bool isRankSpell(uint32_t spellId);

// Mana per five seconds granted by one rank effect.
[[nodiscard]] float manaPerFive(float spellCritPercent, int32_t effectAmount);

// True when the unit carries a Spiritual Guidance rank aura.
[[nodiscard]] bool isReworked(Unit const* unit);
} // namespace arenacraft::spiritualGuidance
