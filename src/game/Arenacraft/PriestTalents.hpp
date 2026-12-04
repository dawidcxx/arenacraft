#pragma once

#include <cstdint>

class SpellInfo;
class Unit;

// PTR priest talent rework (Holy tree). Talent.dbc rows 1561/1637/1815 are
// repointed by `src/dbc-overlay/zon/Talent.zon` to these custom spells, and the
// matching Spell.dbc rows live in `src/dbc-overlay/zon/Spell.zon`.
namespace arenacraft::priest
{
// Replaces Spirit of Redemption (row 1561). The talent spell is a learn-spell
// wrapper that grants two passive buffs because the effects do not fit in one
// spell: 91131 (Holy crit + Fear penalties) and 91132 (Shadow DoT duration).
inline constexpr uint32_t HolyAffinityTalentSpellId = 91100;
inline constexpr uint32_t HolyAffinitySpellId       = 91131;
inline constexpr uint32_t ShadowWeaknessSpellId     = 91132;
// Replaces Lightwell (row 1637). The spell itself is the existing custom
// Leap of Faith.
inline constexpr uint32_t LeapOfFaithSpellId = 91003;
// Replaces Guardian Spirit (row 1911): an instant ward that clears and blocks
// loss of control and silence effects, and blocks cast interrupts, for a brief
// window. It is usable during a cast.
inline constexpr uint32_t HolyWardSpellId = 91130;
// Replaces Circle of Healing (row 1815): Prayer of Healing applies Archangel.
inline constexpr uint32_t ArchangelsPrayerSpellId = 91110;
// Stock custom Archangel buff, now 12 sec and handed out by the talent.
inline constexpr uint32_t ArchangelSpellId = 91010;
// Surge of Light is split into two independent procs on the PTR: a Smite
// critical grants the instant/free Flash Heal, a Flash Heal critical grants the
// instant/free Smite. These are the two replacement buffs.
inline constexpr uint32_t SurgeOfLightFlashHealBuffId = 91120;
inline constexpr uint32_t SurgeOfLightSmiteBuffId     = 91121;
// Each Surge of Light proc adds one charge, up to this cap.
inline constexpr uint8_t SurgeOfLightMaxCharges = 2;

// The seven player-castable Prayer of Healing ranks.
[[nodiscard]] bool isPrayerOfHealing(uint32_t spellId);

// Player Greater Heal / Flash Heal / Binding Heal ranks.
[[nodiscard]] bool isEmpoweredHealingHeal(uint32_t spellId);
[[nodiscard]] bool isEmpoweredHealingHeal(SpellInfo const* spellInfo);

// Player Flash Heal / Smite ranks. Surge of Light only reacts to these two
// spells; other criticals (Holy Nova, Greater Heal, ...) must not proc it.
[[nodiscard]] bool isFlashHeal(uint32_t spellId);
[[nodiscard]] bool isSmite(uint32_t spellId);

// PTR Holy Affinity: how much shorter this caster's Fear spells should last.
// Reads the marker amount from the Holy Affinity buff (2 sec), 0 when not
// talented.
[[nodiscard]] int32_t holyAffinityFearReductionMs(Unit const* caster);

// PTR Holy Affinity: how much longer this caster's Fear spells should be on
// cooldown. Reads the marker amount from the Holy Affinity buff (3 sec), 0
// when not talented.
[[nodiscard]] int32_t holyAffinityFearCooldownIncreaseMs(Unit const* caster);

// PTR Archangel's Prayer: true when `caster`'s Prayer of Healing should hand
// Archangel to everyone it heals.
[[nodiscard]] bool prayerOfHealingAppliesArchangel(uint32_t spellId, Unit const* caster);

// PTR Empowered Healing: mana refund percentage (10/20/30/40/50) for a critical
// Greater Heal / Flash Heal / Binding Heal, or 0 when the talent is not learned.
[[nodiscard]] int32_t empoweredHealingManaRefundPct(Unit const* caster, SpellInfo const* spellInfo);

// PTR Divine Providence: the Five rank talent spells, its Healing Remnant buff,
// and the number of periodic ticks that fit in the 8 sec remnant.
inline constexpr uint32_t DivineProvidenceTalentSpellId = 47562;
inline constexpr uint32_t HealingRemnantSpellId         = 91142;
inline constexpr uint8_t  HealingRemnantTicks           = 4;

// PTR Divine Providence: after a Flash Heal / Greater Heal actually restores
// health, leave a Healing Remnant on the target. The remnant heals for
// 10/20/30/40/50% of the effective heal over 8 sec and rolls any remaining
// ticks of an older remnant into the new one (Deep Wounds-style stacking).
void applyHealingRemnant(Unit* caster, Unit* target, SpellInfo const* spellInfo, int32_t effectiveHeal);

// PTR Surge of Light: the talent ranks (33150/33154) dispatch to one of the two
// replacement buffs from Unit::HandleProcTriggerSpell. Returns false outside
// the dev realm so production keeps the stock 33151 behavior.
[[nodiscard]] bool isSurgeOfLightTalent(uint32_t spellId);

// Buff granted by a Surge of Light critical: Flash Heal criticals grant the
// Smite buff, Smite criticals grant the Flash Heal buff. Returns 0 for any
// other spell so unrelated criticals do not proc the talent.
[[nodiscard]] uint32_t surgeOfLightBuff(uint32_t procSpellId);
[[nodiscard]] uint32_t surgeOfLightBuff(SpellInfo const* procSpell);

// PTR Surge of Light: charge cap for one of the two buffs, given the aura's
// current charges. Returns 0 for unrelated spells (callers keep the DBC value).
// A fresh aura (0 charges) has a cap of 1; every refresh adds one, capped at 2.
[[nodiscard]] uint32_t surgeOfLightMaxCharges(uint32_t spellId, uint8_t currentCharges);
} // namespace arenacraft::priest
