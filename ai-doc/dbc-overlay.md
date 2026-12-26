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
are left alone. Today `Spell.zon`, `SpellIcon.zon`, `SoundEntries.zon`,
`SpellVisual.zon`, `SpellVisualKit.zon`, `SpellVisualEffectName.zon`,
`SpellVisualKitModelAttach.zon`, `SkillLineAbility.zon`, `Talent.zon`,
`Item.zon`, `GlyphProperties.zon` and `CreatureDisplayInfo.zon` exist
(the visual ones add Smoke Bomb's friendly/hostile cloud, its launch sound and projectile models,
Stampeding Roar's roar burst/Sprint trail, Leap of Faith's downported wings,
Archangel's back-attached wings, and Fleshripper's generated splash;
`SoundEntries.zon` adds the MoP Smoke Bomb impact sound and the Fleshripper
impact take;
`SkillLineAbility.zon` puts both Stampeding Roar variants in the Druid Feral
tab, Leap of Faith and Holy Ward in the Priest Holy tab, Archangel in the Priest
Discipline tab, Combustion in the Mage Fire tab, and Smoke Bomb/Fleshripper/Death Mark in the Rogue Combat tab; `Talent.zon`
replaces the Empowered Renew talent with Embraced by the Flame, three priest
Holy talents with Holy Affinity / Leap of Faith / Archangel's Prayer, Guardian
Spirit with Holy Ward, repoints Combustion to the Arenacraft 5-stack version
(`91430`), and repoints the Combat rogue talents (Killing Spree -> Fleshripper,
Nerves of Steel -> Death Mark, Riposte/Execution Mastery -> Smoke Bomb); `Item.zon` and `GlyphProperties.zon` carry the custom glyphs
Powershot, Leap of Faith, Impending Doom, Necroticism, Fireball, and Combustion;
see [custom-items](custom-items.md);
`CreatureDisplayInfo.zon` adds the smaller display for Holy Affinity's active
Spirit of Redemption). All these DBCs
are also whitelisted for `patch-D.mpq` (`dbc_files` in
`src/launcher-server/patches.zig`).

`CharBaseInfo.zon` controls which race/class pairs the client offers at
character creation. Add rows as `.{ raceId, classId },`. `CharBaseInfo.dbc`
stores these as two unsigned bytes with no separate ID, so the pair itself
is the key. The overlay starts empty, keeps the stock pairs, and appends any
new pairs to the DBC shipped in `patch-D.mpq`. For a new pair to work, also
configure the matching `playercreateinfo` row and starting data on the
worldserver.

For example, `src/dbc-overlay/zon/SpellIcon.zon` (`ID: uint32`,
`TextureFilename: string`) currently adds icon IDs 4400-4409:

```zig
.{
    .{ 4400, "Interface\\Icons\\priest_spell_leapoffaith_a" },
    .{ 4401, "Interface\\Icons\\ability_rogue_smoke" },
    .{ 4402, "Interface\\Icons\\Spell_Druid_stampedingroar_cat" },
    .{ 4403, "Interface\\Icons\\inv_misc_head_tuskarr" },
    .{ 4404, "Interface\\Icons\\Ability_Priest_Archangel" },
    .{ 4405, "Interface\\Icons\\ability_priest_soulwarding" },
    .{ 4406, "Interface\\Icons\\ability_ironmaidens_swirlingvortex" },
    .{ 4407, "Interface\\Icons\\spell_deathknight_bloodboil" },
    .{ 4408, "Interface\\Icons\\INV_Sword_35" },
    .{ 4409, "Interface\\Icons\\Achievement_BG_killingblow_berserker" },
}
```

`4409` is the MoP 5.4.8 `achievement_bg_killingblow_berserker` icon extracted
from `interface.MPQ` and shipped in `resources/Interface/Icons`. It is used by
Death Mark (91312); `Achievement.dbc`'s icon field also indexes `SpellIcon.dbc`,
so custom achievements could point at this row too.

Improved Mortal Strike (`35446`/`35448`/`35449`) uses `EffectBasePoints[0]`
values 4/9/14 for a 5/10/15% damage bonus in gameplay and tooltips. The
cooldown reduction in `EffectBasePoints[1]` stays stock.

`src/dbc-overlay/zon/Spell.zon` overrides record 63848 ("Hunger For Blood"):
`EffectBasePoints[0]` (field 80) changes from 4 to 9. Percent effects encode
as base points + 1, so the buff goes from 5% to 10% damage. Because only a
leading prefix is written, changing field 80 means reproducing fields 0-79;
fields 81+ keep the base DBC values.

Divine Storm (`53385`) keeps its 130% weapon damage bonus in `Spell.zon`.
Field 80 feeds the tooltip, and field 82 sets the damage; both use 129 base
points. Hammer of the Righteous (`53595`) changes field 82 from 3 to 4, so
both its Holy damage and tooltip use 5 times main-hand DPS.

Cloak of Shadows (`31224`) changes only `EffectBasePoints[0]` from `-91` to
`-101`, giving a `-100` spell hit modifier. The spell and buff tooltips both
read `$s1` from this effect and display a 100% resist chance. Only `31224` is
granted to rogues; the duplicate records `39666` and `65961` keep their stock
values.

Orc Blood Fury (`20572`, `33697`, `33702`) scales its base bonuses and
per-level coefficients by `587 / 322` to model the ilvl 200 → 264 stat
budget. At level 80, the AP effects grant 587 (was 322) and the spell
power effects grant 297 (was 163). The existing tooltips read the scaled
effects. The 15-second duration and 2-minute cooldown are unchanged.

The same file rewrites the five Spiritual Guidance rank spells
(14901/15028/15029/15030/15031) for the PTR rework: `EffectBasePoints` go
4/9/14/19/24 -> 0/1/2/3/4 and `Description[0]` (field 170) describes
mana per 5 seconds for each 1% Holy spell critical strike chance, including while casting.
`$s1` renders as `EffectBasePoints + 1`, so each rank's tooltip states its exact
rate (1/2/3/4/5 mp5 per 1% Holy crit). Because the description is field
170, each row reproduces fields 0-170.
The server-side conversion lives in
`src/game/Arenacraft/SpiritualGuidance.cpp` (see [server_side_balance](server_side_balance.md)).

The same file rewrites the two Improved Sinister Strike ranks
(13732/13863, fields 0-170) so the Combat talent tooltip describes the live
behind bonus: Sinister Strike has 15%/30% additional critical strike chance
from behind. Only `Description[0]` changes; the Energy-cost effect cells stay
stock. The visual still plays but is not mentioned in the tooltip. The behavior
lives in `Spell::DoAllEffectOnLaunchTarget` and the visual in
`Spell::EffectWeaponDmg` via `src/game/Arenacraft/RogueTalents.cpp` (see
[server_side_balance](server_side_balance.md)).

The same file rewrites the Glyph of Sinister Strike rows 56821 (the aura) and
57302 (the glyph item's tooltip spell, fields 0-170). The stock glyph is a 50%
chance on any Sinister Strike critical; the overlay raises 56821's `ProcChance`
to 100 and changes both descriptions to "critical strikes grant an additional
combo point." The Sinister Strike check is in `Unit::HandleProcTriggerSpell`, so
the server also works without the overlay via `SpellInfoCorrections.cpp` (see
[server_side_balance](server_side_balance.md)).

The same file rewrites the three Lightning Reflexes ranks (13712/13788/13789,
fields 0-170) so the tooltips state the Feint synergy. While Feint's aura is
active the talent also reduces all damage taken by 3%/6%/10%. The extra aura
effect is added server-side to Feint rank 8 (`48659`) in
`SpellInfoCorrections.cpp`, and its amount is set per cast in
`Spell::DoAllEffectOnTarget` from the rogue's Lightning Reflexes rank (see
[server_side_balance](server_side_balance.md)).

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
0-170) for the live rework and renames the talent to **Persistent Pursuit**: the
Sprint movement speed bonus drops by 25%/50% and its duration by 3/6 sec, while
its cooldown drops by 60/120 sec. The rank spells become two passive flat
spellmods on Sprint (`SPELLMOD_COOLDOWN` + `SPELLMOD_DURATION`) plus a percent
spellmod on Sprint's speed (`SPELLMOD_EFFECT1`, rogue family flag `0x40`), and
the description spells it out. Sprint also has a 50%/100% chance to break
harmful roots and slowing effects without removing Stealth. All three 3.3.5
effect slots are already spent on the spellmods, so the roll lives in
`Spell::EffectApplyAura` (see [server_side_balance](server_side_balance.md)).
The overlay is still the only definition of the spellmod part of the rework;
there is no `SpellInfoCorrections.cpp` fallback for these ranks.

The same file extends the five Prey on the Weak ranks (51685-51689, fields
0-170) so each tooltip also explains the Tricks of the Trade synergy:
+3/6/9/12/15% additional damage to the teammate. Only `Description[0]` changes;
the talent's critical-damage effect cells stay stock. The cast lives in
`spell_rog_tricks_of_the_trade::HandleProc`
(`src/game/Scripts/Spells/spell_rogue.cpp`) via
`arenacraft::rogue::preyOnTheWeakTricksOfTheTradeBonusPct`
(`src/game/Arenacraft/RogueTalents.cpp`).

The same file adds Death Mark (91312), replacing Nerves of Steel in `Talent.zon`
row 1707: a single-rank active Combat ability that is target-only, costs no
energy and instantly grants 5 combo points through the stock
`SPELL_EFFECT_ADD_COMBO_POINTS` effect. It also applies the 8 sec Death Mark
debuff (91320, aura 87 with the all-school mask, +3% damage taken), and the
rogue's cooldown is cleared if the victim dies while it is active. It uses the
MoP `achievement_bg_killingblow_berserker` icon (SpellIcon 4409) and has a 1 min
cooldown; SpellVisual 17005 plays Cold Blood's on-use sound.
`SkillLineAbility.zon` row 90008 puts it in the Combat spellbook tab;
`data/sql/updates/db_characters/2026_12_04_03.sql` removes the old Nerves of
Steel talent rows (31130/31131) so the points are refunded.

The PTR priest rework adds Holy Affinity (`91100`, which teaches active Spirit
of Redemption `91145` and passive buffs `91131` and `91132`), Archangel's Prayer (`91110`),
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
`SpellVisual[0]` is `17008`, which keeps the activation from Aegis of Dalaran
(`7977`, Sindragosa's Flawless Fang) and uses the stock Holy Ward chest glow
(`StateKit` `13221`) for the aura. The icon is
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

The same file also rewrites the following talent rows (Priest Holy PTR rework
and the Combat rogue talent rework):

| Row | Tier/Col | Stock talent | Replacement |
|-----|----------|--------------|-------------|
| 1561 | 8 / 1 | Spirit of Redemption (20711) | Holy Affinity (91100) |
| 1637 | 6 / 1 | Lightwell (724) | Leap of Faith (91003) |
| 1815 | 4 / 1 | Circle of Healing (34861) | Archangel's Prayer (91110) |
| 301 | 2 / 1 | Riposte (14251) | Execution Mastery (30919/30920) |
| 206 | 3 / 0 | Improved Kick (13754/13867) | Subterfuge (91316/91317) |
| 1703 | 5 / 1 | Weapon Expertise (30919/30920) | Fleshripper (91311) |
| 1707 | 6 / 2 | Nerves of Steel (31130/31131) | Death Mark (91312) |
| 2076 | 10 / 1 | Killing Spree (51690) | Smoke Bomb (91000) |

Warlock Affliction row `1006` (tier 1, column 0) replaces Improved Curse of
Weakness (`18179`/`18180`) with the one-point Soul Swap talent (`91405`). Its
two learn effects grant Soul Swap (`91401`) and Soul Swap: Exhale (`91402`)
in the active spec. Exhale has a 1.5 sec base cast and 30 sec cooldown; the
three-second Soul Swap window limits when that cast can start.
`data/sql/updates/db_characters/2026_12_24_00.sql` refunds the old talent in
both specs and removes permanent preview grants of the two buttons.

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

Holy Affinity teaches active Spirit of Redemption (`91145`) in the Holy
spellbook tab and grants two passive buffs. Inner Light (`91131`) grants +5%
Holy crit. Dwindling Shadow (`91132`) applies two
`SPELL_AURA_ADD_FLAT_MODIFIER` effects for the priest's own Fear and Psychic
Scream spells (`SPELLMOD_DURATION` -2000 ms, `SPELLMOD_COOLDOWN` +3000 ms,
class mask `0x10400` = Fear `0x400` | Psychic Scream `0x10000`). Using real
spellmods instead of dummy markers means the client applies them to the Fear
and Psychic Scream tooltips too (same mechanism as Glyph of Psychic Scream),
and the core applies them through the normal spellmod path. Dwindling Shadow
also has a percentage `SPELLMOD_DURATION` effect that makes Shadow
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

Fleshripper is a Combat rogue finisher: a 30 sec cooldown / 35 energy
physical hit on the primary target. It replaces Smoke Bomb in the tier 5 Blade
Flurry slot (row 1703); Smoke Bomb moved up to the 51-point row 2076. Its
damage is Eviscerate rank 12 exactly
doubled (253 base / 509 die sides / 740 per combo point), and the attack-power
coefficient is doubled from 0.07 to 0.14 per combo point in
`Spell::EffectSchoolDMG` via `arenacraft::rogue::fleshripperApBonus`. Like
Gouge, it also requires the target to be facing the rogue
(`SPELL_ATTR0_CU_REQ_TARGET_FACING_CASTER` is added for spell 91311 in
`SpellMgr::LoadSpellInfoCustomAttributes`). Because it is a finishing move,
Surprise Attacks (`32601`) also prevents Fleshripper from being dodged:
`Unit::MeleeSpellHitResult` matches Fleshripper to the Surprise Attacks
dodge-ignore aura explicitly, since the spell deliberately has no rogue family
flags. It uses
`SpellVisual` 6368 (Mutilate animation, RendTarget cast sound, Fleshripper
impact sound) and the stock `inv_misc_head_tuskarr` icon through
`SpellIcon` 4403.

Fleshripper's damage handler casts a spawned shadow cone (`Spell.zon` 91315)
on the primary victim. That spell deals half of Fleshripper's damage
(Eviscerate rank 12 values: 126 base / 255 die sides / 370 per combo point,
plus 0.07 attack power per point) as Shadow damage. It is a normal magic spell:
`DmgClass` is magic and `SchoolMask` is Shadow, so a fully resisted cast never
runs the hit effect. Its cone is 8 yd / 80 degrees; `Spell::SelectImplicitConeTargets` uses `FleshripperConeAngle` /
`FleshripperConeRadius` for spell 91315 and removes the primary victim from the
target list. Every enemy the cone lands on gets Smeared in Blood (91314).

The finisher triggers hidden marker 91313 only on the primary victim.
`SpellVisual` 6369 plays `TargetImpactKit` 19991 once. Its `BaseEffect`
19990 (`spells\ac_fleshripper_splash_low.mdx`) launches the spray 1.08 yd
above the victim's base and keeps it level during upper-body recoil. There
is no looping `StateKit` or extra chest attachment. The independent damage
cone 91315 has no visual, so secondary targets never repeat the splash.

Run `python3 .opencode/skills/custom_spell_animation/scripts/fleshripper_splash.py` to regenerate the world-scale
M2, skin and texture under `resources/Spells/` for patch-R. The generator
uses only Python's standard library. See the
[custom spell animation skill](../.opencode/skills/custom_spell_animation/SKILL.md).
Build patch-D from a clean extraction: an in-place upsert retains old PTR
spells, the retired attachment and the old override of stock effect 6371
(Soul missile). Resource sync is additive; remove retired files separately.

The cast itself also plays the downported BFA `BackStab_Cast_Base` crescent
slashes (`SpellVisualEffectName` 6376 ->
`spells\backstab_cast_base.mdx`, texture `spells\gradientcrescent.blp`) from
cast kit 6368's `BaseEffect`, so two white arcs appear in front of the rogue
during the Mutilate animation. That model was converted from MD21 v272 to MD20
v264 with its own `.skin` and draws at 4x scale.

The cast kit plays SoundEntries 3134 (`RendTarget.wav`) instead of
Shockwave's 12981, and
no Shockwave kit or model is referenced any more.
`data/sql/updates/db_characters/2026_12_04_00.sql` removes old 51690 talent rows.

The finisher's hit sound is the downported `RunThrough` cast take
`SPELL_RO_Fleshripper_Impact_01.mp3` (shipped under
`resources/Sound/Spells`, packed by `patch-R`, so `resources/` stays
gitignored). `SoundEntries.zon` adds row 19001 and the new sound-only kit 6377
carries it as `SoundID`; `SpellVisual` 6368 uses that kit as its `ImpactKit`.
`TargetImpactKit` stays empty, so the impact plays once on the rogue when the
finisher lands instead of on every shadow-cone target, and victim kit 19991
stays silent. The mp3 was transcoded from `Spell_RO_RunThrough_Cast_04.ogg` with
`ffmpeg` (`-codec:a libmp3lame -b:a 128k -ac 1 -ar 44100`), the same
single-take layout as the Smoke Bomb takes.

Smeared in Blood (91314) is Fleshripper's shadow-spray debuff: a 6 sec debuff
applied to every enemy the spawned shadow cone actually lands on. The primary
victim is excluded from its own spray: `Spell::InitExplicitTargets` keeps the
explicit primary target for spell 91315, `Spell::SelectImplicitConeTargets`
removes it from the cone list, and `Spell::EffectSchoolDMG` skips it as a
safety net. Its dummy aura (`SPELL_AURA_DUMMY`)
amount is the combo points spent on Fleshripper, and while it is active the
rogue's Blind and Kidney Shot effects on the target last 0.5 sec longer per
point, applied after diminishing returns. Kidney Shot is matched by its rogue
family flag `0x200000` + `MECHANIC_STUN`, so other rogue stuns such as Cheap
Shot are not extended; Fears no longer count. The spell is cast from
`Spell::EffectSchoolDMG` via `arenacraft::rogue::applySmearedInBlood`, and the
duration bonus is applied in `Unit::ModSpellDuration` through the
`smearedInBloodDurationBonusMs`/`isBlindOrKidneyShotMechanicMask` helpers. It
uses
the stock WotLK Death Knight `spell_deathknight_bloodboil` icon through
`SpellIcon` 4407 (shipped with the base client, not in resources/).

Death Mark (91312) replaces Nerves of Steel in row 1707. It is a single-rank
active ability: target-only, no energy cost, and it instantly grants 5 combo
points through the stock `SPELL_EFFECT_ADD_COMBO_POINTS` effect (80). It also
casts the 8 sec Death Mark debuff (91320, aura 87, all-school mask, +3% damage
taken); if the victim dies while the debuff is still active, the rogue's Death
Mark cooldown is cleared. It uses the MoP
`achievement_bg_killingblow_berserker` icon (SpellIcon 4409, shipped in
`resources/Interface/Icons`), has a 1 min cooldown, and is placed in the Combat
spellbook tab by `SkillLineAbility.zon`
row 90008. Its `Stances` mask (field 12) is 0, so the Premeditation clone does
not inherit the stealth-form requirement. SpellVisual 17005 plays Cold Blood's
on-use sound through SpellVisualKit 17005.
`data/sql/updates/db_characters/2026_12_04_03.sql` removes old 31130/31131
talent rows.

Smoke Bomb (`Spell.zon` 91000/91001, rings 91011/91012) lasts 6 sec: the
`DurationIndex` (field 40) moves from 28 (5 sec) to 32 (6 sec) on all four
rows, and the 91000 description says 6 sec. Its launch sound is the MoP Smoke
Bomb impact: `SoundEntries.zon` adds row 19000 carrying the six
`SPELL_RO_Smokebomb_Persistant_*` takes (shipped as mp3 files under
`resources/Sound/Spells`, packed by `patch-R`), and SpellVisualKit 17006's
`SoundID` points at 19000. `SoundEntries.dbc` is in the `patch-D` whitelist so
the client receives the new row. The mp3 files are local resource assets
(`resources/` is gitignored): extract the six
`Sound\Spells\SPELL_RO_Smokebomb_Persistant_0*.ogg` files from the 5.4.8
`sound.MPQ` with `resources-tool extract`, transcode them with `ffmpeg`, and
run `./scripts/sync_resources` to publish the tree to the PTR host.

Subterfuge (91316/91317) replaces Improved Kick in Combat row 206 (tier 3,
column 0). The two rank spells are passive markers; when the Stealth aura is
removed, `Aura::HandleAuraSpecificMods` casts the matching buff
(91318/91319). The buff applies `SPELL_AURA_MOD_IGNORE_SHAPESHIFT` (275) with
the rogue Sap class mask (`0x80`), the same mechanism Shadow Dance uses, so Sap
can be cast without being stealthed for 2 sec (rank 1) or 4 sec (rank 2). It is
marked `AURA_IS_BUFF` and has no Dispel type, so it is a non-dispellable buff
(the player may still cancel it manually). Both the rank spells and the buffs
use the stock Sap icon (`SpellIcon` 249). Old
Improved Kick ranks 13754/13867 are removed from `character_talent` by
`data/sql/updates/db_characters/2026_12_06_01.sql`.

Riposte's Combat tier 2 row 301 is repointed at Execution Mastery
(30919/30920, passive; renamed from Weapon Expertise) and keeps its
Armorbreaker (row 187, formerly Deflection) rank-3 prerequisite. Execution
Mastery also gets a second passive effect that reduces Eviscerate's energy cost
by 10 per rank (10/20): `Spell.zon` rows
30919/30920 add a flat `SPELLMOD_COST` modifier (aura 107, misc 14) scoped to
the rogue Eviscerate flag `0x20000`, and set the spell family to rogue (8) so
`Player::ApplySpellMod` matches. Both ranks use the stock `INV_Sword_41` icon
(`SpellIcon` `1572`). Fleshripper has no family flags, so it is unaffected. The
old tier 5 Weapon Expertise row 1703 is
repointed at Fleshripper (91311) and keeps its Blade Flurry prerequisite; that
row also gets `addToSpellBook` because Fleshripper is active. Smoke Bomb (91000,
with 91001 as the triggered caster aura) moved up to the 51-point Killing Spree
slot (row 2076); `SkillLineAbility.zon` rows 90007/90009 keep Fleshripper and
Smoke Bomb in the Rogue Combat spellbook tab.
Existing 14251 talent rows are removed by `2026_12_04_01.sql`, the earlier
swapped talents are refunded by `2026_12_04_02.sql`, and both sides of the
Fleshripper/Smoke Bomb slot swap are refunded by `2026_12_06_00.sql`.

The Combat rogue Deflection talent (row 187, tier 1 column 1) is renamed
**Armorbreaker**, and its three ranks (13713/13853/13854) replace the parry aura
(47, `SPELL_AURA_MOD_PARRY_PERCENT`) with armor penetration (280,
`SPELL_AURA_MOD_ARMOR_PENETRATION_PCT`) on effect 0. Base points stay 1/3/5, so
the ranks grant 2/4/6% armor penetration (2% per point), stacking with the
character's armor penetration rating. Effect 1 is a passive `SPELL_AURA_DUMMY`
marker (aura 4) with base points 0/1/2, encoding an additional 1/2/3 sec per
combo point of Expose Armor duration (rank 1/2/3). The server applies that bonus
in `Unit::ModSpellDuration` through `arenacraft::rogue::isExposeArmor` and
`armorbreakerExposeArmorDurationBonusMs`, matching the rogue Expose Armor
family flag `0x80000`. The rank tooltips use `$s1` for armor penetration and
`$s2` for the duration value; all three ranks keep the stock `INV_Sword_35`
icon (`SpellIcon` `4408`), and the talent slot and its prerequisites are
unchanged.

Lava Lash (`60103`) starts the Enhancement shaman redesign: `RecoveryTime`
(field 29) becomes 18000 (18 sec), effect 0's `EffectBasePoints` (field 80)
becomes 139 (140% off-hand weapon damage), and effect 1 (the 25% Flametongue
dummy) is cleared. Its description lists the four off-hand imbue effects,
backed by helper rows 91420 (Flametongue bonus Fire damage, fixed at runtime
from the remaining Flame Shock ticks), 91421 (2 sec Frostbrand root, Frost
Shock icon, magic-dispellable), 91422 (8 sec Rockbiter Focus buff, Earth Shock
icon, non-dispellable) and 91423 (4 sec Gusty Wind magic debuff, Wind Shear
icon, doubles Wind Shear lockout). The `spell_sha_lava_lash` `AfterHit` script
applies them through `arenacraft::shaman::applyLavaLashImbue`
(`src/game/Arenacraft/ShamanImbues.cpp`); the server hooks are listed in
[server_side_balance](server_side_balance.md).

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

The passive dummy aura grants Powershot (`91323`), placed in the Hunter
Marksmanship tab by `SkillLineAbility.zon` row `90013`. The Aimed Shot rows
explicitly restore stock cast-bar flags in already-overlaid DBCs.
`Item.dbc` and `GlyphProperties.dbc` are in the `patch-D.mpq` whitelist. See
[custom-items](custom-items.md) for the full workflow and id-allocation rules.

## Build integration

`zig-build/Src.zig` discovers `src/dbc-overlay/zon/*.zon` during configure.
At build time, `OverlayGen.zig` pastes those inputs verbatim into the generated
`overlay_data` module (`.{ .name = <file base name>, .raw = <zon> }`), and
`overlays.zig` materializes the typed cells at comptime. There is no runtime
dependency on the source tree. Adding or removing a file invalidates the
`-Dpure-configure` cache; editing its contents reruns only the generator and
its consumers. An overlay-only commit also rebuilds the isolated revision
library and relinks `ac`, but does not require recompiling the C++ core.

Docker copies the overlays separately from the core sources. Its Zig target
uses the builder image's glibc version and a fixed Linux version range so the
saved compilation cache can be reused by runners with different kernels.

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

On both realms, a manual run is unnecessary: `worldserver`
calls the same pipeline on `<DataDir>/dbc` just before `LoadDBCStores`, so a
forgotten overlay cannot leave the server on stale rows (and it aborts startup
if the overlay cannot be applied). The deployed launcher applies the overlays
to its own copy of the DBCs before packing `patch-D`.
