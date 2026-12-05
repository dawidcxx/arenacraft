#pragma once

#include <cstdint>

class Unit;

// Sacred Cleansing (91202) is a custom paladin passive: every poison, disease
// or magic effect the paladin dispels grants the dispelled target Sacred
// Cleansing (91203), a 30 sec buff that reduces all damage taken by 1% per
// stack, up to 5 stacks. The trigger is implemented in Spell::EffectDispel;
// every removed effect adds one stack and refreshes the buff. A friendly Holy
// Shock from a paladin with the talent spends one Cleanse pass per stack, but
// only consumes stacks for debuffs that actually come off, so leftover stacks
// stay on the target.
namespace arenacraft::sacredCleansing
{
inline constexpr uint32_t SpellId        = 91202;
inline constexpr uint32_t BuffSpellId    = 91203;
inline constexpr uint32_t CleanseSpellId = 4987;
inline constexpr uint8_t  MaxStacks      = 5;

// True for the three dispel types Sacred Cleansing reacts to: magic, disease
// and poison.
[[nodiscard]] bool isCleansingDispelType(uint32_t dispelType);

// Stack count after `removed` effects are dispelled on top of `current`.
[[nodiscard]] uint8_t nextStackCount(uint8_t current, uint32_t removed);

// Stack count left after `consumed` stacks are spent.
[[nodiscard]] uint8_t remainingStackCount(uint8_t current, uint32_t consumed);

// Applies one stack per removed poison/disease/magic effect to `target`,
// capped at MaxStacks and refreshing the duration. No-op when the caster does
// not have Sacred Cleansing.
void applyStacks(Unit* caster, Unit* target, uint32_t removed);

// Consumes every Sacred Cleansing stack on `target` and replays Cleanse once
// per stack, with `caster` (the Holy Shock caster) as the dispeller. Called
// only for a friendly Holy Shock target.
void consumeForHolyShock(Unit* caster, Unit* target);
} // namespace arenacraft::sacredCleansing
