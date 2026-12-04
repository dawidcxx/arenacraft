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
(the visual ones add Smoke Bomb's friendly/hostile cloud and projectile models,
Stampeding Roar's roar burst/Sprint trail, Leap of Faith's downported wings and
Archangel's back-attached wings; `SkillLineAbility.zon` puts Stampeding Roar in the Druid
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
4/9/14/19/24 -> 1/3/5/7/9 and `Description[0]` (field 170) becomes "Increases
spell power by $s1 for every 1% of your total spell critical strike chance."
`$s1` renders as `EffectBasePoints + 1`, so each rank's tooltip states its exact
rate (2/4/6/8/10 spell power per 1% crit). Because the description is field
170, each row reproduces fields 0-170.
The server-side conversion lives in
`src/game/Arenacraft/SpiritualGuidance.cpp` and is gated on
`AC_IS_DEV_REALM` (see [server_side_balance](server_side_balance.md)).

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

The file also adds a GM-only test spell, **Holy Ward** (`91130`). It is
deliberately not in a talent or starting spell list; GMs learn it with
`.learn 91130`, so it is not part of normal progression. It is instant, has a
30 sec cooldown, and no global cooldown (`StartRecoveryCategory` 0,
`StartRecoveryTime` 0; not the standard 133 category). Its 0.5 sec aura
(`DurationIndex` 327) grants the Medallion-style loss-of-control immunity plus
silence immunity, removes existing CC on use
(`SPELL_ATTR1_IMMUNITY_PURGES_EFFECT`), and is usable during a cast
(`SPELL_ATTR4_ALLOW_CAST_WHILE_CASTING`) while remaining uncastable when
silenced (`PreventionType` silence). The core special-cases `91130` in
`AuraEffect::HandleModMechanicImmunity` to apply the full immunity mask; the
DBC effect itself is a `SPELL_AURA_MECHANIC_IMMUNITY` aura. Its
`SpellVisual[0]` is `7977` (Aegis of Dalaran, the Sindragosa's Flawless Fang
on-use animation), and the icon is the Flash Heal icon as a temporary
placeholder.

The same file splits Surge of Light. Rows `33150`/`33154` keep their stock
crit-only proc (`spell_proc_event` row `-33150`, `procEx` = crit) but double
`ProcChance` to 50/100 (was 25/50) and get a new two-sided description. Two
replacement buffs are added: `91120` (Flash Heal criticals -> next Smite
instant and free, using the stock Smite icon) and `91121` (Smite criticals ->
next Flash Heal instant and free, using the stock Flash Heal icon). Both are
`SPELL_AURA_ADD_PCT_MODIFIER` cost + cast-time buffs that bank one charge per
proc, up to two (`Aura::CalcMaxCharges` +
`arenacraft::priest::surgeOfLightMaxCharges`); neither carries the stock `33151`
no-crit modifier. `Unit::HandleProcTriggerSpell` only accepts those two proc
spells, so Holy Nova and other criticals grant nothing; stock `33151` is no
longer triggered on the PTR.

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

### Allocating new IDs

New rows must not collide with a stock row. Do **not** hunt for the first gap in
the stock table: it is dense and the next free id is not obvious. Use the
highest id as the starting point and round up to a major block:

1. For a table that already has an overlay, read its highest id:
   `resources-tool dbc-dump <Table> --overlay --max-id`.
2. Measure the real target DBC as well (the overlay can be much lower):
   `resources-tool dbc-dump /path/to/<Table>.dbc --max-id`. With no overlay,
   this is the only source.
3. Take the higher value, add one, and round up to the next thousand (or a
   round 10000 block for a new feature). Check the whole block is free; if the
   rounded value still hits a stock row, move to the next major boundary.
4. Reuse the same id across related tables (`SpellVisual`,
   `SpellVisualKit`, `SpellVisualEffectName`, ...) when practical, so a chain
   reads consistently.

Example: the Legion Smoke Bomb hostile/projectile rows use `17000`-`17002`.
The highest stock id across `SpellVisualEffectName` (7087), `SpellVisualKit`
(15542) and `SpellVisual` (16679) is 16679, so the block starts at 17000.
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
`Spell.zon`, use the stock `SpellIconID` 292 (`Spell_Holy_Excorcism_02`), and
implement the talent as a passive `SPELL_AURA_ADD_PCT_MODIFIER` (SPELLMOD_DOT)
for +100/150/200% periodic damage plus a dummy marker; the target-side armor
debuff is applied by
`spell_pri_embraced_by_the_flame` (bound to Holy Fire in
`spell_script_names`).

The same file also rewrites three Priest Holy rows for the PTR talent rework:

| Row | Tier/Col | Stock talent | Replacement |
|-----|----------|--------------|-------------|
| 1561 | 4 / 1 | Spirit of Redemption (20711) | Holy Mastery (91100) |
| 1637 | 6 / 1 | Lightwell (724) | Leap of Faith (91003) |
| 1815 | 8 / 1 | Circle of Healing (34861) | Archangel's Prayer (91110) |

Holy Mastery is a passive +20% Holy crit marker that also makes the priest's
own Fear spells last 2 sec less (tooltip: "...but the duration of your Fear spells
is reduced by $s2 sec"); Archangel's Prayer uses the Archangel icon
(4404) and makes Prayer of Healing hand Archangel (91010, now 12 sec) to every
ally it heals. The server-side behavior is in
`src/game/Arenacraft/PriestTalents.cpp`; the new spell records are in
`Spell.zon`. `data/sql/updates/db_characters/2026_11_29_01.sql` removes the old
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
