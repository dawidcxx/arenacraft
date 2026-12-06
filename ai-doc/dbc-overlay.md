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
`SpellVisualKitModelAttach.zon`, `SkillLineAbility.zon`, `Talent.zon`,
`Item.zon` and `GlyphProperties.zon` exist
(the visual ones add Smoke Bomb's friendly/hostile cloud and projectile models,
Stampeding Roar's roar burst/Sprint trail, Leap of Faith's downported wings and
Archangel's back-attached wings; `SkillLineAbility.zon` puts both Stampeding Roar variants in the Druid
Feral tab, Leap of Faith and Holy Ward in the Priest Holy tab, and Archangel in
the Priest Discipline tab; `Talent.zon` replaces the Empowered Renew talent with
Embraced by the Flame, three priest Holy talents with Holy Affinity / Leap of
Faith / Archangel's Prayer, and Guardian Spirit with Holy Ward; `Item.zon` and
`GlyphProperties.zon` carry the PTR custom glyph item "Glyph of Powershot", see
[custom-items](custom-items.md)); all ten DBCs
are also whitelisted for `patch-D.mpq` (`dbc_files` in
`src/launcher-server/patches.zig`).

For example, `src/dbc-overlay/zon/SpellIcon.zon` (`ID: uint32`,
`TextureFilename: string`) currently adds icon IDs 4400-4402 and 4404-4406:

```zig
.{
    .{ 4400, "Interface\\Icons\\priest_spell_leapoffaith_a" },
    .{ 4401, "Interface\\Icons\\ability_rogue_smoke" },
    .{ 4402, "Interface\\Icons\\Spell_Druid_stampedingroar_cat" },
    .{ 4404, "Interface\\Icons\\Ability_Priest_Archangel" },
    .{ 4405, "Interface\\Icons\\ability_priest_soulwarding" },
    .{ 4406, "Interface\\Icons\\ability_ironmaidens_swirlingvortex" },
}
```

`src/dbc-overlay/zon/Spell.zon` overrides record 63848 ("Hunger For Blood"):
`EffectBasePoints[0]` (field 80) changes from 4 to 9. Percent effects encode
as base points + 1, so the buff goes from 5% to 10% damage. Because only a
leading prefix is written, changing field 80 means reproducing fields 0-79;
fields 81+ keep the base DBC values.

The same file rewrites the five Spiritual Guidance rank spells
(14901/15028/15029/15030/15031) for the PTR rework: `EffectBasePoints` go
4/9/14/19/24 -> 1/3/5/7/9 and `Description[0]` (field 170) becomes "Increases
spell power by $s1 for every 1% of your total spell critical strike chance."
`$s1` renders as `EffectBasePoints + 1`, so each rank's tooltip states its exact
rate (2/4/6/8/10 spell power per 1% crit). Because the description is field
170, each row reproduces fields 0-170.
The server-side conversion lives in
`src/game/Arenacraft/SpiritualGuidance.cpp` and is gated on
`AC_IS_DEV_REALM` (see [server_side_balance](server_side_balance.md)).

The PTR priest rework adds Holy Affinity (`91100`, a learn-spell wrapper that
grants two passive buffs: `91131` and `91132`), Archangel's Prayer (`91110`),
adds a third dummy effect
to Empowered Healing (`33158-33162`) carrying the 10/20/30/40/50% mana refund,
and mirrors effect 2 to effect 1 so Greater Heal, Flash Heal and Binding Heal
all gain the same bonus healing percentage from a single tooltip value. It also
rewrites the seven player Prayer of Healing ranks (`596`, `996`, `10960`,
`10961`, `25316`, `25308`, `48072`) to a 1.5 sec cast (`CastingTimeIndex` 16),
a 1 min cooldown (`RecoveryTime` 60000) and one third of the stock mana cost
(`ManaCostPercentage` 48 -> 16; that field is 204, so those rows reproduce
fields 0-204). Archangel (`91010`) is now 12 sec.
The server-side behavior lives in `src/game/Arenacraft/PriestTalents.cpp` plus
the heal hit path in `Spell::DoAllEffectOnTarget`.

It also rewrites the two Healing Prayers ranks (`14911`/`15018`): instead of
stock `SPELLMOD_COST` (misc 14), effect 0 is `SPELLMOD_CASTING_TIME` (misc 10)
and effect 1 is `SPELLMOD_COOLDOWN` (misc 11), both at `-11`/`-21` base points
(10/20%). Both class masks keep only the Prayer of Healing family flag
(`SpellFamilyFlags[0]` bit 9, `512`) and drop the Prayer of Mending flag
(`SpellFamilyFlags[1]` bit 5, `32`), so the talent no longer touches Prayer of
Mending. The description becomes "Reduces the cast time and cooldown of your
Prayer of Healing by $s1%." Because the description is field 170, each row
reproduces fields 0-170.

It also rewrites the three Blessed Resilience ranks (`33142`/`33145`/`33146`)
into a single healing-taken buff. The stock crit-prevention proc (effect 0,
aura 42 -> `33143`) is removed, and the remaining effect changes from
`SPELL_AURA_MOD_HEALING_DONE_PERCENT` (136) to `SPELL_AURA_MOD_HEALING_PCT`
(118), the same aura Quick Recovery (`31244`) uses for "all healing effects on
you". `EffectBasePoints` go 0/1/2 -> 2/5/9, so the tooltip reads "All healing
effects on you are increased by 3/6/10%." Because the description is field
170, each row reproduces fields 0-170.

It also updates Holy Concentration (`34753`/`34859`/`34860`) and the three
buffs they apply (`34754`/`63724`/`63725`). The description now reads "Your
mana regeneration from spirit is increased by ... after you critically heal
with Flash Heal, Greater Heal, Binding Heal or Prayer of Mending." Empowered
Renew is no longer in the PTR tree, so it is dropped from the text and replaced
by Prayer of Mending. To make that proc work without C++, Prayer of Mending's
heal helper (`33110`) gets the `SpellFamilyFlags[2]` bit `0x1000` that the stock
`spell_proc_event` row `-34753` already tests for, so a critical Prayer of
Mending heal matches the talent's family mask directly. The special case that
used to live in `SpellMgr.cpp` is gone. Because `SpellFamilyFlags[2]` is field
211, the `33110` row reproduces fields 0-211.

The file also replaces Guardian Spirit in the Holy tree with **Holy Ward**
(`91130`). `Talent.zon` row `1911` (the stock Guardian Spirit slot, tier 10 col
1) now grants Holy Ward; the Guardian Spirit spell `47788` and its script are
left untouched, so this only stops the tree from granting it. Holy Ward is
instant, has a 30 sec cooldown, and no global cooldown (`StartRecoveryCategory`
0, `StartRecoveryTime` 0; not the standard 133 category). Its 1.1 sec aura
(`DurationIndex` 507, the stock unused 1100 ms `SpellDuration` row) grants the
Medallion-style loss-of-control immunity plus silence immunity, removes existing
CC on use (`SPELL_ATTR1_IMMUNITY_PURGES_EFFECT`), and is usable during a cast
(`SPELL_ATTR4_ALLOW_CAST_WHILE_CASTING`) while remaining uncastable when
silenced (`PreventionType` silence). The tooltip reads "Provides immunity to
loss of control effects and spell interrupts for a brief period. Usable while
casting." The core special-cases `91130` in
`AuraEffect::HandleModMechanicImmunity` to apply the full immunity mask; the
DBC effect itself is a `SPELL_AURA_MECHANIC_IMMUNITY` aura.
`Spell::EffectInterruptCast` (`src/game/Spells/SpellEffects.cpp`) skips a target
that has the aura, so its casts cannot be interrupted either. Its
`SpellVisual[0]` is `7977` (Aegis of Dalaran, the Sindragosa's
Flawless Fang on-use animation), and the icon is
`ability_priest_soulwarding` (the icon Legion's Holy Ward uses, shipped in
`resources/Interface/Icons` via SpellIcon `4405`). `SkillLineAbility.zon` row
`90003` places it in the Priest Holy spellbook tab (SkillLine `56`, ClassMask
`16`), mirroring Flash Heal.

The same file splits Surge of Light. Rows `33150`/`33154` keep their stock
crit-only proc (`spell_proc_event` row `-33150`, `procEx` = crit) but double
`ProcChance` to 50/100 (was 25/50) and get a new two-sided description. Two
replacement buffs are added: `91120` (Flash Heal criticals -> next Smite
instant and free, using the stock Smite icon) and `91121` (Smite criticals ->
next Flash Heal instant and free, using the stock Flash Heal icon). Both are
`SPELL_AURA_ADD_PCT_MODIFIER` cost + cast-time buffs that last 12 sec and bank
one charge per proc, up to two (`Aura::CalcMaxCharges` +
`arenacraft::priest::surgeOfLightMaxCharges`); neither carries the stock `33151`
no-crit modifier. `Unit::HandleProcTriggerSpell` only accepts those two proc
spells, so Holy Nova and other criticals grant nothing; stock `33151` is no
longer triggered on the PTR.

It also redesigns Divine Providence (`47562`/`47564`/`47565`/`47566`/`47567`).
Effect 0 stays `SPELL_AURA_ADD_PCT_MODIFIER` but its class mask is now only
Flash Heal (`0x800`) and Greater Heal (`0x1000`) for 3/6/9/12/15% healing;
effect 1 becomes a `SPELL_AURA_DUMMY` marker carrying 10/20/30/40/50 for
`$s2`, and effect 2 (Prayer of Mending cooldown) is removed. The new
**Healing Remnant** (`91142`) is an 8 sec `SPELL_AURA_PERIODIC_HEAL` with the
same icon (`spell_holy_divineprovidence`, SpellIcon `2845`) and a plain
"Healing" hover text. The server applies it from `Spell::DoAllEffectOnTarget`
through
`arenacraft::priest::applyHealingRemnant`: only the effective heal counts
(overhealing is excluded) and `CastRolledPeriodicSpell` rolls the remaining
ticks of the previous remnant into the new one, exactly like Deep Wounds. The
remnant is a snapshot of that effective heal, so `SpellAuraEffects.cpp` skips
the healing-done and healing-taken modifiers for `91142`; otherwise arena
dampening and Mortal Strike would be applied a second time on every tick.

Body and Soul (`64127`/`64128`/`64129`/`65081`) gets its movement-speed
component lowered from 30/60% to 20/40%: both the talent rank (tooltip `$s1`)
and the buff it triggers carry the new `EffectBasePoints[0]` (29/59 -> 19/39).
Those rows reproduce fields 0-80, so the Abolish Disease chance in field 81
stays stock.

DBC fields are positional, so cell `N` maps to field `N`. Cell types are
inferred from the literal:

| literal        | written as                                      |
|----------------|-------------------------------------------------|
| integer        | raw `uint32` field (negative values as `i32`)   |
| float (`1.0`)  | IEEE754 `f32` bits                              |
| string         | interned into the DBC string block              |

Strings are Zig string literals, so a DBC line break is written as the escape
`\r\n` (the stock spell descriptions use CRLF). For example:

```zig
"...Archangel.\r\n\r\nDamage dealt by each affected ally..."
```

Field 0 is the record key. An existing record with the same value in field 0 is
updated; otherwise a zero-filled record is appended. Only the leading cells
listed in a row are written, so a wide DBC such as `Spell.dbc` (234 fields) can
override a few columns without listing every field — the remaining fields keep
their existing values (and stay zero for a new record).

### Allocating new IDs

New rows must not collide with a stock row.

Round up to a large block **only when choosing the starting id for a new custom
range above Blizzard's own ids** (the first id in a `.zon` block). For example,
if the highest stock id across the related visual tables is 16679, start the
new block at `17000` rather than `16680`, so the range is easy to recognize and
the whole block can be checked for collisions.

Once that custom range exists, **pack ids tightly**. Do not round up or leave
gaps between related rows: use the next free id after the highest id already in
the overlay, and verify it is not a stock row. This applies to spells too: the
PTR spell block starts at `91000`, and new spells take the next free id after
the highest custom spell (e.g. `91141` -> `91142`), not the next thousand.

1. **Opening a new range:** read the highest stock id
   (`resources-tool dbc-dump /path/to/<Table>.dbc --max-id`, and
   `--overlay --max-id` when an overlay exists), round up to the next
   thousand/10000, and check the whole block is free. If the rounded value
   still hits a stock row, move to the next major boundary.
2. **Adding to an existing range:** take the next id after the highest id in
   that range. Check it against both the overlay and the real DBC; if it is
   taken, try the next one.
3. Reuse the same id across related tables (`SpellVisual`,
   `SpellVisualKit`, `SpellVisualEffectName`, ...) when practical, so a chain
   reads consistently.

Example: the Legion Smoke Bomb hostile/projectile rows use `17000`-`17002`.
The highest stock id across `SpellVisualEffectName` (7087), `SpellVisualKit`
(15542) and `SpellVisual` (16679) is 16679, so that new block starts at 17000.
`6371`-`6373` look free in `SpellVisual` but are stock rows in the other two
tables.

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
`Spell.zon`, use the stock `SpellIconID` 292 (`Spell_Holy_Exorcism_02`), and
implement the talent as a passive `SPELL_AURA_ADD_PCT_MODIFIER` (SPELLMOD_DOT)
for +50/100/150% periodic damage plus a dummy marker. The target-side 10/20/30%
armor reduction is not a separate debuff: `SpellMgr::LoadSpellInfoCorrections`
adds it as a hidden third effect (`SPELL_AURA_MOD_RESISTANCE_PCT`, armor) to
Holy Fire's own DoT aura on every rank, and `spell_pri_embraced_by_the_flame`
(bound to Holy Fire in `spell_script_names`) copies the talent rank's percentage
into that effect. The client DBC only knows the damage effect, so the reduction
is implicit: there is no second aura icon and no DoT tooltip change.

The same overlay updates Serendipity (`63730`/`63733`/`63737`). Each rank's
stock buff (`63731`/`63735`/`63734`) keeps its `SPELLMOD_CASTING_TIME` effect
and gets a second `SPELL_AURA_ADD_PCT_MODIFIER` with `SPELLMOD_DAMAGE` on the
same `0x1200` class mask, so the next Greater Heal or Prayer of Healing also
gains 4/8/12% healing per stack (12/24/36% at rank 3 with 3 stacks). The rank
and buff tooltips mention the healing increase.

The same file also rewrites three Priest Holy rows for the PTR talent rework:

| Row | Tier/Col | Stock talent | Replacement |
|-----|----------|--------------|-------------|
| 1561 | 4 / 1 | Spirit of Redemption (20711) | Holy Affinity (91100) |
| 1637 | 6 / 1 | Lightwell (724) | Leap of Faith (91003) |
| 1815 | 8 / 1 | Circle of Healing (34861) | Archangel's Prayer (91110) |

`Talent.zon` also replaces Shaman Restoration Improved Chain Heal (row 1697,
tier 7 column 1, ranks 30872/30873) with a one-point Ancestral Winds talent
(91200). Its active ability is added to the spellbook by talent flag 1 and
placed in the Restoration tab by `SkillLineAbility.zon` row 90004; the old
rank rows are removed from `character_talent` by
`data/sql/updates/db_characters/2026_12_05_00.sql`.

`Talent.zon` also replaces Paladin Holy Sacred Cleansing (row 2190, tier 7
column 0, ranks 53551/53552/53553) with the one-point Sacred Cleansing passive
(91202). The talent is passive, so flag 0 keeps it out of the spellbook;
`SkillLineAbility.zon` row 90005 still ties it to Holy (Paladin). The old rank
rows are removed from `character_talent` by
`data/sql/updates/db_characters/2026_12_05_01.sql`.

The same file rewrites Tidal Force (`55198` and its buff `55166`). The buff is
still 20% crit per stack, but `StackAmount` goes 3 -> 4 so the cooldown starts
at 80% instead of 60%, and its `EffectSpellClassMask` is widened to all bits.
`55198`'s `EffectBasePoints` goes 59 -> 79 so its `$s1` tooltip macro reports
80%, and both descriptions now say "all your spells" instead of naming the
three heals. On the server side, `SpellInfo::IsAffectedBySpellMod`
(`src/game/Spells/SpellInfo.cpp`) bypasses the family/mask check for aura
`55166`, so the bonus reaches every spell, including shaman spells that have no
`SpellFamilyFlags` at all. `SpellInfoCorrections.cpp` also pins the server
stack count to 4, so the mechanic does not depend on the overlay being applied.
`SpellMgr::LoadSpellProcEvents` widens `55198`'s proc to all shaman spell
damage classes and periodic ticks, so any critical spell, heal or damage,
consumes one 20% stack.

The same file adds **Sacred Cleansing** (`91202`) and its stacking buff
(`91203`). `91202` is a hidden paladin passive (`SPELL_AURA_DUMMY`) that reuses
the stock Sacred Cleansing icon (`SpellIcon 3019`); `91203` is a 30 sec,
dispellable magic buff (also spellstealable) with
`SPELL_AURA_MOD_DAMAGE_PERCENT_TAKEN` over all schools worth 1% per stack
(`EffectBasePoints` -2, `StackAmount` 5). The buff's aura tooltip uses `$s1`,
so hovering it shows the current total (1/2/3/4/5%) rather than a static
per-stack value. The trigger lives in
`Spell::EffectDispel`: when the caster has `91202` and removes at least one
magic, disease or poison effect, every removed effect adds one stack to the
dispelled target and refreshes the buff. It replaces the Holy paladin Sacred
Cleansing talent (row 2190) as a one-point passive; a friendly Holy Shock
spends up to one Cleanse pass per stack (`spell_pal_holy_shock` ->
`consumeForHolyShock`), but only consumes stacks for effects that actually come
off, so leftover stacks stay on the target. The mechanic is in
`src/game/Arenacraft/SacredCleansing.cpp`.

The same file also makes **Divine Illumination** (`31842`) party-wide: effect 0
changes from `APPLY_AURA` (6) to `APPLY_AREA_AURA_PARTY` (35) with
`EffectRadiusIndex` 23 (40 yd). The cost reduction is lowered from 50% mana to
**30% power cost** (`EffectBasePoints` -51 -> -31, `EffectMiscValue` 126 -> 127
so physical schools, and therefore rage/energy/runic power abilities, are
included). Duration (15 sec) and cooldown (3 min) are unchanged.
`Aura::HandleAuraSpecificMods` now gates the T10 2P `71166` healing bonus on
`target == caster`, so only the paladin gets that bonus instead of the whole
party.

Holy Affinity is a talent spell that learns two passive buffs because the
effects do not fit in one spell: `91131` grants +7% Holy crit plus two
`SPELL_AURA_ADD_FLAT_MODIFIER` effects for the priest's own Fear and Psychic
Scream spells (`SPELLMOD_DURATION` -2000 ms, `SPELLMOD_COOLDOWN` +3000 ms,
class mask `0x10400` = Fear `0x400` | Psychic Scream `0x10000`). Using real
spellmods instead of dummy markers means the client applies them to the Fear
and Psychic Scream tooltips too (same mechanism as Glyph of Psychic Scream),
and the core applies them through the normal spellmod path. `91132` is a
`SPELLMOD_DURATION` buff that makes Shadow
Word: Pain and Devouring Plague last 50% less time. Shortening a DoT aura halves
its tick count, so its total damage falls with it; the per-tick amount is not
increased to compensate. Archangel's Prayer uses the Archangel icon (4404) and
makes Prayer of Healing hand Archangel (91010, now 12 sec) to every ally it
heals.

Archangel (`91010`) also carries a `SPELL_AURA_SCHOOL_ABSORB` effect handled by
`spell_pri_archangel` (bound to `91010` in `spell_script_names`). A killing blow
is absorbed completely and the target is healed by `Archangel's Grace` (`91140`)
for 20% of maximum health. `Archangel's Grace` is linked to `Archangel's
Resolve` (`91141`) through `spell_linked_spell` (the same `91140 -> 91141` link
Ardent Defender uses for `66235 -> 66233`), so the resolve is applied after the
heal lands, blocks another save for 2 min, and plays the pillar of light via
stock `SpellVisual` 41 (ImpactKit 70, Resurrection Low Base). The talent and
buff descriptions use `\r\n` line breaks. The server-side behavior
is in `src/game/Arenacraft/PriestTalents.cpp` (the Fear duration and cooldown
penalties are pure DBC spellmods and need no core hook); the Archangel
AuraScript is in `src/game/Scripts/Spells/spell_priest.cpp`; the new spell
records are in `Spell.zon`. `data/sql/updates/db_characters/2026_11_29_01.sql` removes the old
rank spells from `character_talent`.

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
priest talents. Add a matching cleanup when replacing another talent.

## Custom items

Custom items combine an `Item.dbc` row with an `item_template` migration:
`ObjectMgr::LoadItemTemplates` skips any entry missing from `Item.dbc`, and the
client uses that DBC for class/subclass and display. The PTR demo item is the
hunter glyph **Glyph of Powershot** (item `57000`):

- `Item.zon` row `57000` (class 16, subclass 3, display `58829`, inventory type
  0) and the `item_template` row in
  `data/sql/updates/db_world/2026_12_05_00.sql`.
- `Spell.zon` rows `91143` (the item's `APPLY_GLYPH` spell) and `91144` (the
  passive aura it inscribes).
- `GlyphProperties.zon` row `1000` (`SpellId` `91144`, major glyph, icon
  `3125`).

`91144` carries two spellmods on the Aimed Shot family flag (`0x20000`):
`SPELLMOD_DAMAGE` at +300% and `SPELLMOD_CASTING_TIME` at +5000 ms. Aimed Shot
is instant through the negative `SpellCastTimes` sentinel, so
`Unit::ModSpellCastTime` now treats a negative cast time as a zero base before
applying flat cast-time spellmods. `Item.dbc` and `GlyphProperties.dbc` are in
the `patch-D.mpq` whitelist. See [custom-items](custom-items.md) for the full
workflow and id-allocation rules.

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
