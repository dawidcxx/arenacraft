# dbc-overlay

`ac dbc-overlay <target_directory>` upserts the repository's server-hosted DBC
overrides into the `.dbc` files under `target_directory`. It is the tool behind
"hostable DBC edits": patch the DBCs, then let `ac launcher-server` pack them
into `patch-D.mpq` (see [launcher-server](launcher-server.md#patch-archives)).
For the end-to-end spell workflow, start at
[spell-backport-playbook](spell-backport-playbook.md).

Source: `src/dbc-overlay/`. The Zig side (`dbc.zig`, `overlays.zig`,
`apply.zig`, `main.zig`) does the work; `Cli.cpp` only parses the target
directory and calls the C ABI in `DbcOverlay.h`.

## Overlay files

Overrides live under `src/dbc-overlay/zon/` as `src/dbc-overlay/zon/<Name>.zon`.
The file name selects the target DBC **exactly**: `SpellIcon.zon` patches
`SpellIcon.dbc`. There is no case-insensitive, prefix or alias matching — a name
that does not exist in the target directory fails with an error (a case-only
mismatch reports the real name, e.g. "target is `SpellIcon.dbc`, not
`spellicon.dbc`; rename the overlay to `SpellIcon.zon`"). Only the `.dbc` files
named by a non-empty overlay are touched; other files in the target directory
are left alone. Today `Spell.zon`, `SpellIcon.zon`, `SpellVisual.zon`,
`SpellVisualKit.zon`, `SpellVisualEffectName.zon`,
`SpellVisualKitModelAttach.zon`, `SkillLineAbility.zon` and `Talent.zon` exist
(the visual ones add the Smoke Bomb model chain, Stampeding Roar's roar
burst/Sprint trail, Leap of Faith's downported wings, Archangel's
back-attached wings and Fleshripper's downported BFA blood cone;
`SkillLineAbility.zon` puts Stampeding Roar in the Druid
Feral tab and Leap of Faith/Archangel in the Priest Discipline tab;
`Talent.zon` replaces the Empowered Renew talent with Embraced by the Flame and
three priest Holy talents with Holy Mastery / Leap of Faith / Archangel's
Prayer); all eight DBCs are also whitelisted for `patch-D.mpq` (`dbc_files` in
`src/launcher-server/patches.zig`).

For example, `src/dbc-overlay/zon/SpellIcon.zon` (`ID: uint32`,
`TextureFilename: string`) currently adds icon IDs 4400-4402 and 4404:

```zig
.{
    .{ 4400, "Interface\\Icons\\priest_spell_leapoffaith_a" },
    .{ 4401, "Interface\\Icons\\ability_rogue_smoke" },
    .{ 4402, "Interface\\Icons\\Spell_Druid_stampedingroar_cat" },
    .{ 4404, "Interface\\Icons\\Ability_Priest_Archangel" },
}
```

`src/dbc-overlay/zon/Spell.zon` overrides record 63848 ("Hunger For Blood"):
`EffectBasePoints[0]` (field 80) changes from 4 to 9. Percent effects encode
as base points + 1, so the buff goes from 5% to 10% damage. Because only a
leading prefix is written, changing field 80 means reproducing fields 0-79;
fields 81+ keep the base DBC values.

The same file rewrites the five Spiritual Guidance rank spells
(14901/15028/15029/15030/15031) for the PTR rework: `EffectBasePoints` go
4/9/14/19/24 -> 1/3/5/7/9 and `Description[0]` (field 170) becomes the
value-free "Converts a portion of your total spell critical strike chance into
spell power." (the client already renders the rank and "more powerful than rank
N"). Because the description is field 170, each row reproduces fields 0-170.
The server-side conversion lives in
`src/game/Arenacraft/SpiritualGuidance.cpp` and is gated on
`AC_IS_DEV_REALM` (see [server_side_balance](server_side_balance.md)).

The same file rewrites the two Improved Sinister Strike ranks
(13732/13863, fields 0-170) so the Combat talent tooltip describes the live
behind bonus: Sinister Strike deals 10%/20% more damage from behind and plays
Backstab's visual. Only `Description[0]` changes; the Energy-cost effect cells
stay stock. The behavior lives in `Spell::EffectWeaponDmg` via
`src/game/Arenacraft/RogueTalents.cpp` (see
[server_side_balance](server_side_balance.md)).

The same file rewrites the Glyph of Sinister Strike rows 56821 (the aura) and
57302 (the glyph item's tooltip spell, fields 0-170). The stock glyph is a 50%
chance on any Sinister Strike critical; the overlay raises 56821's `ProcChance`
to 100 and changes both descriptions to "critical strikes from behind grant an
additional combo point." The behind check is in
`Unit::HandleProcTriggerSpell`, so the server also works without the overlay via
`SpellInfoCorrections.cpp` (see [server_side_balance](server_side_balance.md)).

It also replaces Blade Flurry (13877) with a +20% damage-done buff: effect 0's
aura changes from 138 (melee haste) to 79 (`SPELL_AURA_MOD_DAMAGE_PERCENT_DONE`)
with `MiscValue` 127 (all schools), and both `Description[0]` and `ToolTip[0]`
are rewritten. The stock extra-target cleave script is no longer registered, so
the ability is damage-only; the NPC copies (33735/51211/65956) get the same
aura server-side via `SpellInfoCorrections.cpp` (see
[server_side_balance](server_side_balance.md)).

Adrenaline Rush (13750) becomes a 10 sec / 1 min cooldown / +30% Energy-regen
buff that also refills Energy on use: the row changes `RecoveryTime`
(180000 -> 60000), `DurationIndex` (8 -> 1, 10 sec) and `EffectBasePoints[0]`
(99 -> 29, i.e. 30%), plus both tooltip strings. `Player::CastItemCombatSpell`
doubles rogue poison proc chance while the aura is active, and
`Spell::EffectApplyAura` refills the caster's Energy (see
[server_side_balance](server_side_balance.md)).

Endurance (13742/13872) drops Sprint from its cooldown reduction (the spell
class mask goes from `0x60` to Evasion's `0x20`, keeping -30/-60 sec) and raises
Stamina from 2%/4% to 4%/8% by changing effect 1's base points from 1/3 to 3/7.
Both rank tooltips are rewritten; the server applies the same fix via
`SpellInfoCorrections.cpp` (see [server_side_balance](server_side_balance.md)).

The same file also rewrites the two Improved Sprint ranks (13743/13875, fields
0-170) for the live rework: the Sprint movement speed bonus drops by 25%/50% and
its duration by 3/6 sec, while its cooldown drops by 60/120 sec. The rank spells
become three passive flat spellmods on Sprint (`SPELLMOD_COOLDOWN` +
`SPELLMOD_EFFECT1` + `SPELLMOD_DURATION`, rogue family flag `0x40`), and the
description spells it out. This overlay is the only definition of the rework;
there is no `SpellInfoCorrections.cpp` fallback for these ranks (see
[server_side_balance](server_side_balance.md)).

The same file extends the five Prey on the Weak ranks (51685-51689, fields
0-170) so each tooltip also explains the Tricks of the Trade synergy:
+3/6/9/12/15% additional damage to the teammate. Only `Description[0]` changes;
the talent's critical-damage effect cells stay stock. The cast lives in
`spell_rog_tricks_of_the_trade::HandleProc`
(`src/game/Scripts/Spells/spell_rogue.cpp`) via
`arenacraft::rogue::preyOnTheWeakTricksOfTheTradeBonusPct`
(`src/game/Arenacraft/RogueTalents.cpp`).

The same file adds Death Mark (91012), replacing Nerves of Steel in `Talent.zon`
row 1707: a single-rank active Combat ability that is target-only, costs no
energy and instantly grants 5 combo points through the stock
`SPELL_EFFECT_ADD_COMBO_POINTS` effect. It uses the stock
`inv_jewelry_talisman_01` icon (SpellIcon 315) and has no cooldown.
`SkillLineAbility.zon` row 90004 puts it in the Combat spellbook tab;
`data/sql/updates/db_characters/2026_12_04_03.sql` removes the old Nerves of
Steel talent rows (31130/31131) so the points are refunded.

The PTR priest rework adds two passive marker spells to `Spell.zon`
(`91100` Holy Mastery, `91110` Archangel's Prayer), adds a third dummy effect
to Empowered Healing (`33158-33162`) carrying the 10/20/30/40/50% mana refund,
and mirrors effect 2 to effect 1 so Greater Heal, Flash Heal and Binding Heal
all gain the same bonus healing percentage from a single tooltip value. It also
rewrites the seven player Prayer of Healing ranks (`596`, `996`, `10960`,
`10961`, `25316`, `25308`, `48072`) to a 1.5 sec cast (`CastingTimeIndex` 16)
and a 1 min cooldown (`RecoveryTime` 60000). Archangel (`91010`) is now 12 sec.
The server-side behavior lives in `src/game/Arenacraft/PriestTalents.cpp` plus
the heal hit path in `Spell::DoAllEffectOnTarget`.

The same file splits Surge of Light. Rows `33150`/`33154` keep their stock
crit-only proc (`spell_proc_event` row `-33150`, `procEx` = crit) but double
`ProcChance` to 50/100 (was 25/50) and get a new two-sided description. Two
replacement buffs are added: `91120` (offensive criticals -> next Flash Heal
instant and free) and `91121` (healing criticals -> next Smite instant and
free). Both are `SPELL_AURA_ADD_PCT_MODIFIER` cost + cast-time buffs that bank
one charge per proc, up to two
(`Aura::CalcMaxCharges` + `arenacraft::priest::surgeOfLightMaxCharges`); neither
carries the stock `33151` no-crit modifier. `Unit::HandleProcTriggerSpell`
chooses the buff from the crit's spell (positivity); stock `33151` is no longer
triggered on the PTR.

DBC fields are positional, so cell `N` maps to field `N`. Cell types are
inferred from the literal:

| literal        | written as                                      |
|----------------|-------------------------------------------------|
| integer        | raw `uint32` field (negative values as `i32`)   |
| float (`1.0`)  | IEEE754 `f32` bits                              |
| string         | interned into the DBC string block              |

Field 0 is the record key. An existing record with the same value in field 0 is
updated; otherwise a zero-filled record is appended. Only the leading cells
listed in a row are written, so a wide DBC such as `Spell.dbc` (234 fields) can
override a few columns without listing every field — the remaining fields keep
their existing values (and stay zero for a new record).

Strings are reused if an identical entry already exists in the string block, and
files are only rewritten when their bytes actually change, so running the tool
repeatedly is idempotent. Writes go through a temporary file and an atomic
replace.

## Replacing a talent (Talent.dbc)

`Talent.dbc` is 23 positional fields. A talent's **rank spells** are the
`Spell.dbc` rows the client learns per point spent; the tree icon and tooltip
come from the first non-empty rank's spell, not from `Talent.dbc`. Replacing a
talent therefore keeps the row id, tab, tier and column and only repoints the
`SpellRank` list:

| Field | Meaning |
|-------|---------|
| `0` | ID |
| `1` | `TabID` (`TalentTab.dbc`) |
| `2` | `TierID` |
| `3` | `ColumnIndex` |
| `4-12` | `SpellRank[0..8]` (`Spell.dbc`) |
| `13-15` | `PrereqTalent[0..2]` (`Talent.dbc`) |
| `16-18` | `PrereqRank[0..2]` |
| `19` | Flags |
| `20` | `RequiredSpellID` (`Spell.dbc`) |
| `21-22` | `CategoryMask[0..1]` (`CreatureFamily.dbc`) |

`src/dbc-overlay/zon/Talent.zon` replaces Empowered Renew in row 1902
(Holy, tier 8, column 0) with Embraced by the Flame (91004-91006). The old
Empowered Renew spells 63534/63542/63543 stay untouched in `Spell.dbc`; they
simply stop being granted by the tree. The replacement spells live in
`Spell.zon`, use the stock `SpellIconID` 292 (`Spell_Holy_Excorcism_02`), and
implement the talent as a passive `SPELL_AURA_ADD_PCT_MODIFIER` (SPELLMOD_DOT)
for +100/150/200% periodic damage plus a dummy marker; the target-side armor
debuff is applied by
`spell_pri_embraced_by_the_flame` (bound to Holy Fire in
`spell_script_names`).

The same file also rewrites the following talent rows (Priest Holy PTR rework
and the Combat rogue Killing Spree replacement):

| Row | Tier/Col | Stock talent | Replacement |
|-----|----------|--------------|-------------|
| 1561 | 4 / 1 | Spirit of Redemption (20711) | Holy Mastery (91100) |
| 1637 | 6 / 1 | Lightwell (724) | Leap of Faith (91003) |
| 1815 | 8 / 1 | Circle of Healing (34861) | Archangel's Prayer (91110) |
| 301 | 2 / 1 | Riposte (14251) | Weapon Expertise (30919/30920) |
| 1703 | 5 / 1 | Weapon Expertise (30919/30920) | Smoke Bomb (91000) |
| 1707 | 6 / 2 | Nerves of Steel (31130/31131) | Death Mark (91012) |
| 2076 | 10 / 1 | Killing Spree (51690) | Fleshripper (91011) |

Holy Mastery is a passive +20% Holy crit marker that also makes the priest's
own Fear spells last 2 sec less (tooltip: "...but the duration of your Fear spells
is reduced by $s2 sec"); Archangel's Prayer uses the Archangel icon
(4404) and makes Prayer of Healing hand Archangel (91010, now 12 sec) to every
ally it heals. The server-side behavior is in
`src/game/Arenacraft/PriestTalents.cpp`; the new spell records are in
`Spell.zon`. `data/sql/updates/db_characters/2026_11_29_01.sql` removes the old
rank spells from `character_talent`.

Fleshripper is a Combat rogue finisher with Shockwave's 10 yd frontal cone,
30 sec cooldown and 35 energy cost. Its damage is Eviscerate rank 12 exactly
doubled (253 base / 509 die sides / 740 per combo point), and the attack-power
coefficient is doubled from 0.07 to 0.14 per combo point in
`Spell::EffectSchoolDMG` via `arenacraft::rogue::fleshripperApBonus`. It uses
`SpellVisual` 6368 (Mutilate animation, whip sound, blood cone) and the
stock `inv_misc_head_tuskarr` icon through `SpellIcon` 4403. The backported BFA
Nazmir blood-troll cone (`SpellVisualEffectName` 6371 ->
`spells\8fx_nazmir_bloodtroll_basickit_cone.mdx`) is drawn **on each victim, not
on the caster**: kit 6363 carries it as a `ChestEffect` (the same kit-slot
mechanism stock unit-attached spell models use) and a
`SpellVisualKitModelAttach` row also puts a copy on attachment 16
(`ChestBloodBack`). Kit 6363 is both `SpellVisual` 6368's `TargetImpactKit` and
the `StateKit` of the hidden 2 sec marker aura (`91013`) that Fleshripper's
second effect triggers on every cone target. The cast kit has no `WorldEffect`
and the visual has no `ImpactKit`/`InstantAreaKit`, so nothing renders on the
player. The model is drawn at quarter scale. It was converted from MD21 v274 to
MD20 v264 with a separate 3.3.5 skin; its particle emitters are stripped because
the air particles render as green artifacts in 3.3.5, leaving only the cone
mesh. The cast kit plays SoundEntries 3338
(`Sound\Item\Weapons\Whip\BullWhipHit1.wav`) instead of Shockwave's 12981, and
no Shockwave kit or model is referenced any more.
`data/sql/updates/db_characters/2026_12_04_00.sql` removes old 51690 talent rows.

Death Mark (91012) replaces Nerves of Steel in row 1707. It is a single-rank
active ability: target-only, no energy cost, and it instantly grants 5 combo
points through the stock `SPELL_EFFECT_ADD_COMBO_POINTS` effect (80). It uses
the stock `inv_jewelry_talisman_01` icon (SpellIcon 315), has a 1 min
cooldown, and is placed in the Combat spellbook tab by `SkillLineAbility.zon`
row 90004. Its `Stances` mask (field 12) is 0, so the Premeditation clone does
not inherit the stealth-form requirement.
`data/sql/updates/db_characters/2026_12_04_03.sql` removes old 31130/31131
talent rows.

Riposte's Combat tier 2 row 301 is repointed at Weapon Expertise
(30919/30920, passive) and keeps its Deflection rank-2 prerequisite. Weapon
Expertise's old tier 5 row 1703 is repointed at the existing custom Smoke Bomb
(91000, with 91001 as the triggered caster aura) and keeps its Blade Flurry
prerequisite; that row also gets `addToSpellBook` because Smoke Bomb is active.
Existing 14251 talent rows are removed by `2026_12_04_01.sql`, and the swapped
talents are refunded by `2026_12_04_02.sql`.

Check the patched row before shipping:

```sh
resources-tool dbc-dump /tmp/stage/dbc/Talent.dbc --id 1902 -f 1-12
# 1902  202 8 0 91004 91005 91006 0 0 0 0 0 0
```

Replacing a talent leaves its old rank spell behind in `character_talent`.
`Player::_LoadTalents` used to assert when the spell no longer resolved to a
`Talent.dbc` row, so one stale character crashed the whole worldserver on
login. The loader now logs and deletes the stale row instead;
`data/sql/updates/db_characters/2026_11_29_00.sql` also removes the Empowered
Renew rows up front and `2026_11_29_01.sql` does the same for the three replaced
priest talents; `2026_12_04_00.sql` removes the old Killing Spree rows. Add a
matching cleanup when replacing another talent.

## Build integration

`.zon` files are compiled into the binary at configure time:
`zig-build/Src.zig` scans `src/dbc-overlay/zon/*.zon`, pastes each one verbatim into
a generated `overlay_data` module (`.{ .name = <file base name>, .raw = <zon> }`),
and `overlays.zig` materializes the typed cells at comptime. There is no runtime
dependency on the source tree. Because the default build re-runs configure on
every invocation, adding or editing an overlay is picked up by the next
`zig build`; `-Dpure-configure` tracks the directory and file contents so the
cached configuration is invalidated too.

The file base name is restricted to ASCII letters, digits, `_`, `-` and `.`
because it is embedded in generated code.

## Tests

`zig build dbc-overlay-test` runs the DBC round-trip/upsert tests and the
`apply` pipeline tests (temporary directories, idempotence, missing-DBC
handling). `zig build test` includes them.

## Typical workflow

```sh
# Patch a staging copy of the server DBCs, then build patch-D from it.
mkdir -p /tmp/stage
cp -r data/dbc /tmp/stage/dbc
./zig-out/bin/ac dbc-overlay /tmp/stage/dbc
AC_DATA_DIR=/tmp/stage ./zig-out/bin/ac launcher-server
```

Pointing the tool directly at `data/dbc` also works, but leaves the working tree
modified; prefer a staging copy when the server reads the same directory.

On the dev realm (`AC_IS_DEV_REALM=1`) a manual run is not required: `worldserver`
calls the same pipeline on `<DataDir>/dbc` just before `LoadDBCStores`, so a
forgotten overlay cannot leave the server on stale rows (and it aborts startup
if the overlay cannot be applied). Start `worldserver` before `launcher-server`
if the latter packs `patch-D` from the same directory, so it sees the patched
files.
