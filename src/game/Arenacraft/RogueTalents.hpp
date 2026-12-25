#pragma once

#include "Define.h"

class SpellInfo;
class Unit;

// Arenacraft Combat rogue talent changes. The tooltips live in
// `src/dbc-overlay/zon/Spell.zon`; the server-side behavior is in
// `Spell::EffectWeaponDmg`, `Spell::EffectSchoolDMG`, `Spell::EffectAddComboPoints`,
// `Spell::EffectApplyAura`, `Aura::_Remove`, `Unit::ModSpellDuration`,
// `Player::CastItemCombatSpell` and `spell_rog_tricks_of_the_trade::HandleProc`.
namespace arenacraft::rogue
{
// Improved Sinister Strike (Combat, tier 1) rank spells.
inline constexpr uint32 ImprovedSinisterStrikeRank1 = 13732;
inline constexpr uint32 ImprovedSinisterStrikeRank2 = 13863;

// Lightning Reflexes (Combat, tier 1) rank spells.
inline constexpr uint32 LightningReflexesRank1 = 13712;
inline constexpr uint32 LightningReflexesRank2 = 13788;
inline constexpr uint32 LightningReflexesRank3 = 13789;

// Armorbreaker (Combat, tier 1, formerly Deflection) rank spells. The ranks
// grant 2/4/6% armor penetration and add 1/2/3 sec per combo point to Expose
// Armor's duration.
inline constexpr uint32 ArmorbreakerRank1 = 13713;
inline constexpr uint32 ArmorbreakerRank2 = 13853;
inline constexpr uint32 ArmorbreakerRank3 = 13854;

// True for Expose Armor and its trainer/AI copies in the rogue family. They
// share the rogue family flag 0x80000, which keeps other classes' spells out.
[[nodiscard]] bool isExposeArmor(SpellInfo const* spellInfo);

// Extra Expose Armor duration in milliseconds from Armorbreaker: 1/2/3 sec per
// combo point at rank 1/2/3, 0 without the talent. `comboPoints` is the rogue's
// current combo points on the Expose Armor cast.
[[nodiscard]] int32 armorbreakerExposeArmorDurationBonusMs(bool hasRank1, bool hasRank2, bool hasRank3,
                                                           uint8 comboPoints);

// Feint rank 8: the rank whose self-buff carries the AoE-damage-avoidance aura.
inline constexpr uint32 FeintSpellId = 48659;

// Glyph of Sinister Strike (item 42972, aura 56821). Its stock trigger spell
// is 14189 (one combo point); SpellInfoCorrections raises ProcChance to 100 so
// every Sinister Strike critical awards the extra point.
inline constexpr uint32 GlyphOfSinisterStrikeSpellId = 56821;

// Fleshripper (Combat tier 5, Talent.dbc row 1703; formerly Smoke Bomb's slot).
inline constexpr uint32 FleshripperSpellId = 91311;

// Death Mark (Combat tier 6, Talent.dbc row 1707; replaces Nerves of Steel).
inline constexpr uint32 DeathMarkSpellId = 91312;

// The 8 sec vulnerability Death Mark leaves on its victim (Spell.zon 91320):
// aura 87, ALL school mask, +3% damage taken. If the victim dies while it is
// still active, Aura::_Remove clears Death Mark's cooldown.
inline constexpr uint32 DeathMarkDebuffSpellId = 91320;

// Fleshripper deals Eviscerate-style damage per combo point, but twice as
// strong. The DBC row doubles the flat/per-point damage; this is the doubled
// attack-power coefficient that Eviscerate adds in Spell::EffectSchoolDMG.
inline constexpr float FleshripperApScalePerCombo = 0.14f;

// The blood spray Fleshripper spawns from its primary victim: a separate
// shadow-damage cone (Spell.zon 91315) that hits every other enemy in front of
// the rogue. Its baseline is exactly half of Fleshripper's damage (Eviscerate
// rank 12 values: 126 base / 255 die sides / 370 per combo point).
inline constexpr uint32 FleshripperConeSpellId = 91315;

// Half of the main attack-power coefficient, added to the shadow cone in
// Spell::EffectSchoolDMG.
inline constexpr float FleshripperConeApScalePerCombo = 0.07f;

// Gameplay footprint of the spray from the primary victim.
inline constexpr float FleshripperConeAngle  = 1.3962634f; // 80 degrees
inline constexpr float FleshripperConeRadius = 8.0f;

// Smeared in Blood (Fleshripper splash debuff, 6 sec). Its dummy aura carries
// the combo points spent on Fleshripper and makes the rogue's Blind and Kidney
// Shot effects on the target last 0.5 sec longer per point. It is applied to
// every enemy the shadow cone actually lands on.
inline constexpr uint32 SmearedInBloodSpellId = 91314;

// Subterfuge (Combat tier 3; replaces Improved Kick in Talent.dbc row 206).
// The rank spells are passive markers; when Stealth is removed, the matching
// buff grants Sap's stealth requirement bypass for 2/4 sec.
inline constexpr uint32 SubterfugeRank1     = 91316;
inline constexpr uint32 SubterfugeRank2     = 91317;
inline constexpr uint32 SubterfugeBuffRank1 = 91318;
inline constexpr uint32 SubterfugeBuffRank2 = 91319;

// Surprise Attacks (Combat). Its IGNORE_COMBAT_RESULT dodge aura uses a
// SpellClassMask for finishing moves, but Fleshripper deliberately has no
// rogue family flags, so Unit::MeleeSpellHitResult matches it explicitly.
inline constexpr uint32 SurpriseAttacksSpellId = 32601;

// Adrenaline Rush (Combat). Its spell row is overlaid for 10 sec / 1 min
// cooldown / +30% Energy regeneration and it refills Energy on use; this id is
// also used to detect the active window for the poison proc bonus.
inline constexpr uint32 AdrenalineRushSpellId = 13750;

// Prey on the Weak (Combat, 5 ranks) rank spells; rank 1 is the chain head used
// to look up the rogue's current rank aura.
inline constexpr uint32 PreyOnTheWeakRank1 = 51685;

// Tricks of the Trade damage bonus added by Prey on the Weak: 3 percentage
// points per rank (3/6/9/12/15% at ranks 1-5, 0 without the talent).
[[nodiscard]] int32 preyOnTheWeakTricksOfTheTradeBonusPct(uint8 preyRank);

// True for Sinister Strike and its trainer/NPC duplicates. The rogue family
// flags are 0x800002 for Sinister Strike and 0x800004 for Backstab; checking
// both bits keeps Backstab and unrelated rogue strikes out.
[[nodiscard]] bool isSinisterStrike(SpellInfo const* spellInfo);

// True when the proc is a Sinister Strike critical, which is the only case
// Glyph of Sinister Strike awards its extra combo point.
[[nodiscard]] bool glyphOfSinisterStrikeAwardsComboPoint(SpellInfo const* procSpell);

// Critical-strike-chance bonus when the talent is learned and Sinister Strike
// hits from behind: 15% at rank 1, 30% at rank 2, 0 without the talent. Other
// directions are always unchanged.
[[nodiscard]] int32 improvedSinisterStrikeBehindBonusPct(bool hasRank1, bool hasRank2);

// General damage reduction granted while the Feint aura is active: 3% at rank
// 1, 6% at rank 2, 10% at rank 3, 0 without the talent.
[[nodiscard]] int32 lightningReflexesFeintDamageReductionPct(bool hasRank1, bool hasRank2, bool hasRank3);

// Persistent Pursuit rank spells (formerly Improved Sprint, Talent.dbc row
// 222: Combat tier 4).
inline constexpr uint32 PersistentPursuitRank1 = 13743;
inline constexpr uint32 PersistentPursuitRank2 = 13875;

// True for the rogue's Sprint ranks (2983/8696/11305/61922). They are matched
// by the rogue family flag 0x40, the same mask the talent's three spellmods
// use; other classes also use 0x40, so the family check matters.
[[nodiscard]] bool isSprint(SpellInfo const* spellInfo);

// Percent chance for a Sprint cast to break roots and slowing effects: 100 at
// rank 2, 50 at rank 1, 0 without the talent.
[[nodiscard]] uint32 persistentPursuitBreakChance(bool hasRank1, bool hasRank2);

// While Adrenaline Rush is active, rogue poison proc chances are doubled
// (capped at 100%, so a poison that is already guaranteed stays guaranteed).
[[nodiscard]] float adrenalineRushPoisonProcChance(float chance, bool hasAdrenalineRush);

// Plays Backstab's cast/impact visual on a behind hit. Damage and combo points
// stay those of Sinister Strike.
void playBackstabVisual(Unit* caster, Unit* target);

// Attack-power damage added by Fleshripper, exactly twice Eviscerate's
// per-combo-point coefficient.
[[nodiscard]] int32 fleshripperApBonus(uint8 comboPoints, float attackPower);

// Attack-power damage added by the Fleshripper shadow cone, exactly half of
// the main hit's coefficient (Eviscerate's own 0.07 per combo point).
[[nodiscard]] int32 fleshripperConeApBonus(uint8 comboPoints, float attackPower);

// Extra duration (milliseconds) Smeared in Blood grants to a Blind or Kidney
// Shot effect. `comboPoints` is the dummy aura's amount.
[[nodiscard]] int32 smearedInBloodDurationBonusMs(int32 comboPoints);

// True when the spell should have its Blind or Kidney Shot duration extended
// by Smeared in Blood. For Blinds only the rogue's own MECHANIC_DISORIENTED
// spells count, so unrelated disorients (Scatter Shot, Dragon's Breath, ...)
// are not extended. Kidney Shot is matched by its rogue family flag 0x200000
// and MECHANIC_STUN, so other stuns such as Cheap Shot are not extended.
[[nodiscard]] bool isBlindOrKidneyShotMechanicMask(SpellInfo const* spellInfo, uint32 mechanicMask);

// Puts Smeared in Blood on a Fleshripper shadow-cone victim. The spell's dummy
// aura amount is the combo points spent, so the duration bonus scales per
// point.
void applySmearedInBlood(Unit* caster, Unit* target, uint8 comboPoints);
} // namespace arenacraft::rogue
