#pragma once

#include <cstdint>

#include "ObjectGuid.h"

class Creature;
class Player;

// Ancestral Winds (spell 91200) is a Restoration shaman talent ability
// (Talent.dbc row 1697) that empowers the shaman's live Windfury Totem.
// Party/raid members already affected by that totem's Windfury aura receive
// Ancestral Winds (91201), an undispellable visible buff that gives each melee
// hit a 20% chance to trigger a stock Windfury Attack (25504). Both Ancestral
// Winds spells use the custom swirling-vortex icon (SpellIcon 4406). The buff
// is applied with the totem as its caster, so Totem::UnSummon can remove
// exactly the buffs that totem granted when it is destroyed or recalled.
namespace arenacraft::ancestralWinds
{
inline constexpr uint32_t SpellId                      = 91200;
inline constexpr uint32_t BuffSpellId                  = 91201;
inline constexpr uint32_t WindfuryTotemAuraSpellId     = 8515;
inline constexpr uint32_t WindfuryAttackSpellId        = 25504;
inline constexpr uint32_t WindfuryOffhandAttackSpellId = 33750;

// The owner's live Windfury Totem, or null when no Windfury Totem is down.
[[nodiscard]] Creature* findTotem(Player* owner);

// Gives Ancestral Winds to every living group/raid member that is currently
// affected by `totem`'s Windfury aura. The totem is the aura caster.
void applyToParty(Player* owner, Creature* totem);

// Removes the buffs granted by one totem, on the owner and every group/raid
// member. Called from Totem::UnSummon for Windfury Totems.
void removeFromParty(Player* owner, ObjectGuid totemGuid);
} // namespace arenacraft::ancestralWinds
