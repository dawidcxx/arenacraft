#pragma once

#include "Define.h"

class SpellInfo;
class Unit;

// Arenacraft Enhancement shaman Lava Lash off-hand imbue effects. The helper
// spells and tooltips live in `src/dbc-overlay/zon/Spell.zon`; the on-hit
// dispatch runs from the `spell_sha_lava_lash` SpellScript, while the Earth
// Shock, Wind Shear and diminishing-return hooks live in the core paths
// documented in `ai-doc/server_side_balance.md`.
namespace arenacraft::shaman
{
inline constexpr uint32 LavaLashSpellId            = 60103;
inline constexpr uint32 FlametongueLashSpellId     = 91420;
inline constexpr uint32 FrostbrandRootSpellId      = 91421;
inline constexpr uint32 RockbiterFocusSpellId      = 91422;
inline constexpr uint32 GustyWindSpellId           = 91423;
inline constexpr uint32 WindShearSpellId           = 57994;
inline constexpr uint32 RockbiterFocusBuffDuration = 8000;
inline constexpr uint32 GustyWindDuration          = 4000;
inline constexpr uint32 FrostbrandRootDuration     = 2000;

enum class WeaponImbue : uint8
{
  None = 0,
  Flametongue,
  Frostbrand,
  Rockbiter,
  Windfury,
};

// Maps a temporary off-hand weapon enchantment ID to its shaman imbue.
[[nodiscard]] WeaponImbue imbueFromEnchantId(uint32 enchantId);

// The imbue currently applied to `caster`'s off-hand weapon, or None.
[[nodiscard]] WeaponImbue offhandImbue(Unit const* caster);

// Shock and Wind Shear matching by shaman family flags / spell ID.
[[nodiscard]] bool isFlameShock(SpellInfo const* spellInfo);
[[nodiscard]] bool isFrostShock(SpellInfo const* spellInfo);
[[nodiscard]] bool isEarthShock(SpellInfo const* spellInfo);
[[nodiscard]] bool isWindShear(SpellInfo const* spellInfo);

// Remaining periodic damage from `tickAmount` per tick when `totalTicks`
// ticks exist and `tickNumber` have already fired.
[[nodiscard]] int32 remainingPeriodicDamage(int32 tickAmount, int32 totalTicks, uint32 tickNumber);

// Remaining Fire damage of the caster's Flame Shock aura on `target`.
[[nodiscard]] int32 flameShockRemainingDamage(Unit const* caster, Unit const* target);

// Wind Shear's school lockout duration, doubled while the victim has Gusty
// Wind.
[[nodiscard]] int32 windShearLockoutDurationMs(int32 baseDurationMs, bool hasGustyWind);

// Current Rockbiter Focus bonus percentage on `caster` (20 while the buff is
// active, 0 otherwise).
[[nodiscard]] int32 rockbiterBonusPct(Unit const* caster);

// Applies Lava Lash's off-hand imbue effect after a successful hit.
void applyLavaLashImbue(Unit* caster, Unit* target);
} // namespace arenacraft::shaman
