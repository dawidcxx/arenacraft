#pragma once

#include <cstdint>

class SpellInfo;
class Unit;

// PTR priest talent rework (Holy tree). Talent.dbc rows 1561/1637/1815 are
// repointed by `src/dbc-overlay/zon/Talent.zon` to these custom spells, and the
// matching Spell.dbc rows live in `src/dbc-overlay/zon/Spell.zon`.
namespace arenacraft::priest
{
// Replaces Spirit of Redemption (row 1561): +20% Holy crit, -2 sec Fear.
inline constexpr uint32_t HolyMasterySpellId = 91100;
// Replaces Lightwell (row 1637). The spell itself is the existing custom
// Leap of Faith.
inline constexpr uint32_t LeapOfFaithSpellId = 91003;
// Replaces Circle of Healing (row 1815): Prayer of Healing applies Archangel.
inline constexpr uint32_t ArchangelsPrayerSpellId = 91110;
// Stock custom Archangel buff, now 12 sec and handed out by the talent.
inline constexpr uint32_t ArchangelSpellId = 91010;

// The seven player-castable Prayer of Healing ranks.
[[nodiscard]] bool isPrayerOfHealing(uint32_t spellId);

// Player Greater Heal / Flash Heal / Binding Heal ranks.
[[nodiscard]] bool isEmpoweredHealingHeal(uint32_t spellId);
[[nodiscard]] bool isEmpoweredHealingHeal(SpellInfo const* spellInfo);

// PTR Holy Mastery: how much shorter this caster's Fear spells should last.
// Reads the marker amount from the rank spell (2 sec), 0 when not talented.
[[nodiscard]] int32_t holyMasteryFearReductionMs(Unit const* caster);

// PTR Archangel's Prayer: true when `caster`'s Prayer of Healing should hand
// Archangel to everyone it heals.
[[nodiscard]] bool prayerOfHealingAppliesArchangel(uint32_t spellId, Unit const* caster);

// PTR Empowered Healing: mana refund percentage (10/20/30/40/50) for a critical
// Greater Heal / Flash Heal / Binding Heal, or 0 when the talent is not learned.
[[nodiscard]] int32_t empoweredHealingManaRefundPct(Unit const* caster, SpellInfo const* spellInfo);
} // namespace arenacraft::priest
