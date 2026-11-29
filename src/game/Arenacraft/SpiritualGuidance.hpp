#pragma once

#include <cstdint>

class Unit;

// PTR rework of Spiritual Guidance (priest Holy talent 402). Stock 3.3.5
// turns 5/10/15/20/25% of the player's Spirit into spell power; the PTR version
// instead turns spell critical strike chance into spell power: 2/4/6/8/10 spell
// power per 1% crit, so 5/5 at 20% crit is +200 spell power. The client-side
// tooltip comes from the Spell.dbc overlay (`src/dbc-overlay/zon/Spell.zon`);
// the server computes the same value in Unit::SpellBaseDamageBonusDone /
// SpellBaseHealingBonusDone.
namespace arenacraft::spiritualGuidance
{
// The five rank spells of the talent, regardless of realm.
[[nodiscard]] bool isRankSpell(uint32_t spellId);

// True on the PTR realm (AC_IS_DEV_REALM=1) for the rank spells: the server
// then uses the crit conversion above instead of the DBC Spirit behaviour.
[[nodiscard]] bool isReworkedSpell(uint32_t spellId);

// Spell power granted by one rank effect. `effectAmount` is the DBC effect
// value (2/4/6/8/10 for ranks 1-5), i.e. spell power per 1% crit.
[[nodiscard]] float spellPower(float spellCritPercent, int32_t effectAmount);

// True when the unit carries a Spiritual Guidance rank aura on the PTR realm.
[[nodiscard]] bool isReworked(Unit const* unit);
} // namespace arenacraft::spiritualGuidance
