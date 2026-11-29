# Spell backport playbook (LLM-first)

Status: practical guide (2026-11-29). Read this **before** exploring MPQs,
writing a DBC parser, or converting a model. The deep asset-conversion details
live in [research/spell-visual-retroporting.md](research/spell-visual-retroporting.md);
the field-by-field reference is in [client-spell-porting.md](client-spell-porting.md).

## The one rule

**Most backports are an icon plus a `Spell.dbc` row.** Convert an M2/model only
after proving that no stock 3.3.5 visual already plays the right animation and
sound.

Four real backports from this repo:

| Backport | New assets | Actual work |
|---|---|---|
| **Stampeding Roar** (MoP 106898 -> 91002) | none; stock Challenging Roar cast kit, Savage Roar impact, Dash/Sprint trail | icon + `Spell` row + `SkillLineAbility` row (Feral tab) + `SpellVisual` chain + one `case` for the snare break |
| **Leap of Faith** (MoP 73325 -> 91003) | new M2 + 2 LOD skins + 2 textures + MoP icon | geometry-skin M2 downport + `SpellVisual` chain + `Spell`/`SkillLineAbility` rows + `CheckCast`/`EffectScriptEffect` cases for the pull and the no-grip-on-stunned rule |
| **Archangel** (MoP 81700 -> 91010) | new M2 + geometry skin + 1 missing texture + MoP icon | geometry-skin M2 downport + `SpellVisualKitModelAttach` back-attach chain + `Spell`/`SkillLineAbility` rows (buff is just a test vehicle for the wings) |
| **Smoke Bomb** (MoP) | new M2 + skin + texture + icon | M2 downport + `SpellVisual` chain + two `Spell` rows + core aura rule |

Default to the first row. Shipping a model (rows 2/3) is the exception, not the
template; `scripts/m2_downport` now handles the common Cata/MoP geometry skin.

## 0. First 10 minutes (do these in order)

1. Read this file and the "Spell.dbc field map" section of
   [client-spell-porting.md](client-spell-porting.md#spelldbc-field-map).
2. Find a **stock 3.3.5 spell with the same shape** (same form restriction,
   cooldown, radius, animation). Copy its row; change only what differs.
3. Decide whether the visual already exists:
   - stock spell -> `SpellVisual` -> `SpellVisualKit` -> `AnimID`/`SoundID`
   - if that gives you the animation/sound, you are done with assets.
4. Only then touch the source expansion's MPQs, and only for the icon (and for
   the model if step 3 failed).
5. Write the gameplay rule in core code, not in a script/SQL layer, and gate
   PTR-only content behind `isDevRealm()`.

If you are about to write a throwaway MPQ/DBC parser, stop. Use the helpers in
`scripts/` or the `readDbc` helper in `scripts/src/lib/dbc.ts`.

## 1. Source data: where the later-expansion spell actually lives

For **MoP 5.4.8**, `Data/enUS/locale-enUS.MPQ`'s `DBFilesClient\Spell.dbc` is
**not** the full spell table. It is a 25-field localized-strings file (ID + 8
names + 16 descriptions). Do not try to read effect fields from it.

The real values are split:

| Table | Location | Notes |
|---|---|---|
| `SpellMisc.dbc` | `Data/misc.MPQ` (and update patches) | field 1 is `SpellID`; contains attributes, cast/duration/range, `SpellVisualID`, `SpellIconID` |
| `SpellEffect_internal.dbc` | `Data/misc.MPQ` | effect/aura/target/radius columns |
| `SpellIcon.dbc` | `Data/misc.MPQ` | icon id -> texture path |
| locale `Spell.dbc` | `Data/enUS/locale-enUS.MPQ` | names/descriptions only |

Useful example (MoP 106898): `SpellMisc` row `82110,106898,...` gives
`DurationIndex 31` (8 s), `SpellVisualID 19288`, `SpellIconID 5265`
(`spell_druid_stampedingroar_cat`).

MPQ tooling used here:

```sh
# exact path; list does not need a listfile, but may need a patch chain
/tmp/opencode/mpqx get <archive.MPQ> 'DBFilesClient\SpellMisc.dbc' out.dbc
/tmp/opencode/mpqx get <base.MPQ> 'DBFilesClient\X.dbc' out.dbc --patch <patch1.MPQ> --patch <patch2.MPQ>
/tmp/opencode/mpqx list <archive.MPQ> '*Spell*'
```

- MoP source tree: `~/Games/mop/World of Warcraft 5.4.8/Data/`.
- `interface.MPQ` holds icons under `Interface\ICONS\*.blp`.
- A StormLib read failure `1002` usually means the entry is a patch delta; open
  the base archive with the right `--patch` chain.
- Big base archives may have no listfile, so `list` can fail while `get` by
  exact path still works. Do not conclude the file is absent from a failed
  `list`.

For 3.3.5 values always use **our** `data/dbc/Spell.dbc`
(234 fields, 936-byte records). It is the source of truth the server reads.

## 2. Choosing ids and writing the overlay

- Custom spell ids: **91000+** (Smoke Bomb 91000/91001, Stampeding Roar 91002,
  Leap of Faith 91003, Embraced by the Flame 91004/91005/91006 +
  91007/91008/91009 armor debuffs, Archangel 91010).
- Custom icon ids: **4400+** (4400 leap of faith, 4401 smoke bomb, 4402 stampeding
  roar, 4404 archangel; Embraced by the Flame uses stock icon 292).
- Add rows to `src/dbc-overlay/zon/<DbcName>.zon`; the file name is the target
  DBC name exactly (`Spell.zon` -> `Spell.dbc`).
- Overlay rows are positional and may be **partial**: only the leading cells
  listed are written. New records are zero-filled; existing records keep their
  trailing values. If you need a nonzero field, include every cell up to it.
- Field 0 is the record key. New records are appended; order does not matter.
- Apply with `ac dbc-overlay data/dbc`. On the dev realm (`AC_IS_DEV_REALM=1`)
  `worldserver` does this automatically before `LoadDBCStores`.

## 3. `Spell.dbc` fields that actually matter

| Field | Index | Notes |
|---|---|---|
| `Id` | 0 | record key |
| `Stances` | 12 | form mask: cat `1`, bear `16`, dire bear `128`, bear+ dire `144`, moonkin `0x40000000` |
| `RecoveryTime` | 29 | cooldown in ms (`180000` = 3 min) |
| `DurationIndex` | 40 | `SpellDuration`: `28` = 5 s, `31` = 8 s |
| `PowerType` / `ManaCost` | 41 / 42 | `0/0` = free |
| `RangeIndex` | 46 | `1` is the usual self/0 yd |
| `Effect[0..2]` | 71-73 | `65` area raid, `128` area friend, `129` area enemy, `77` script effect, `6` apply aura |
| `EffectBasePoints[0..2]` | 80-82 | percent effects are `value - 1` (30% -> `29`) |
| `EffectImplicitTargetA[0..2]` | 86-88 | `1` caster, `56` caster area raid |
| `EffectRadiusIndex[0..2]` | 92-94 | `13` = 10 yd, `14` = 8 yd, `23` = 40 yd |
| `EffectApplyAuraName[0..2]` | 95-97 | `31` increase speed, `33` decrease speed (snare), `26` root |
| `EffectMiscValue[0..2]` | 110-112 | mechanic/effect data |
| `EffectTriggerSpell[0..2]` | 116-118 | triggered spell id |
| `SpellVisual[0]` | 131 | stock visual id |
| `SpellIconID` | 133 | `SpellIcon` row |
| `SpellName[0]` | 136 | player-facing name |
| `Description[0]` | 170 | spell tooltip |
| `ToolTip[0]` | 187 | aura tooltip |
| `StartRecoveryCategory` / `StartRecoveryTime` | 205 / 206 | `133` / `1500` for a normal GCD |
| `SpellFamilyName` | 208 | `0` = generic; needed only if you key core code by family |

Other traps:

- Copy a stock row from `data/dbc/Spell.dbc`, not from the overlay text. The
  overlay only stores the cells that were explicitly overridden.
- If a new row leaves `SpellFamilyName` at zero, it is `SPELLFAMILY_GENERIC`.
  Put a custom `Spell::EffectScriptEffect` case under that switch.
- `EffectValueMultiplier` is often `0` in stock auras and does not affect speed
  auras; do not "fix" it to `1` without a reason.
- `Attributes` `0x40010` = ability + don't sheathe; `0x04000000` is
  `AURA_IS_DEBUFF` (red), so leave it off for buffs.
- The spellbook tab is **not** a `Spell.dbc` field. The client files a spell
  under the `SkillLine` of its `SkillLineAbility.dbc` rows; with no row it lands
  in General. Add a `SkillLineAbility.zon` row (and whitelist that DBC in
  `patches.zig`) — Stampeding Roar 91002 uses Feral Combat `134`, ClassMask
  `1024`, mirroring Challenging Roar 5209.

## 4. Reusing stock visuals (the big time saver)

Check the stock chain first:

```sh
bun scripts/dbc_dump Spell -n 136 --search "Challenging Roar"
```

Then inspect the ids in `SpellVisual.dbc`, `SpellVisualKit.dbc`, and
`SpellVisualEffectName.dbc` (field maps are in
[client-spell-porting.md](client-spell-porting.md#spelldbc-field-map) and the
zon comments).

Concrete win: **Stampeding Roar** uses `SpellVisual 748` from
**Challenging Roar** (`5209`). Its `CastKit 812` is `SpellVisualKit 812`:
`AnimID 55` (bear roar), `SoundID 3326`. No model, no anim file, no converter.

Stock `SpellVisual` semantics in 3.3.5:

- `CastKit` (field 2) plays the cast animation/sound.
- `StateKit` (field 4) is a **persistent model on every unit carrying the
  spell's aura**. That is why the Smoke Bomb model lives on a caster-only buff
  (`91001`), never on the enemy marker (`91000`).
- `ImpactKit` (field 3) / `PrecastKit` (field 1) are for other stages.

Only if no stock visual matches:

1. Downport the M2 (`scripts/m2_downport`), add the skin/texture to
   `resources/Spells/...`.
2. Add `SpellVisualEffectName` (model path) -> `SpellVisualKit` (`BaseEffect`)
   -> `SpellVisual` (`StateKit` or `CastKit`) -> `Spell.dbc` `SpellVisual[0]`.
3. Whitelist the DBCs in `src/launcher-server/patches.zig`.
4. Read [research/spell-visual-retroporting.md](research/spell-visual-retroporting.md)
   for the M2 v272 -> v264 details and particle caveats.

### Icons (always needed)

- BLP2 64x64, no conversion from MoP.
- Extract e.g. `Interface\ICONS\Spell_Druid_stampedingroar_cat.blp` from
  `interface.MPQ` into `resources/Interface/Icons/`.
- Add `SpellIcon.zon`:
  `.{ 4402, "Interface\\Icons\\Spell_Druid_stampedingroar_cat" }`.
- Set `Spell.dbc` `SpellIconID` to the same id.
- `resources/` is gitignored: the launcher-server packs `patch-R` from
  `AC_RESOURCES_DIR`, so the file must be rsynced to the PTR/deploy host.

## 5. Behaviour patterns

### Area buff (raid/party)

`Effect[0] = 65` (`APPLY_AREA_AURA_RAID`), `ImplicitTargetA[0] = 1` (caster is
the anchor), `Aura[0] = 31` (`MOD_INCREASE_SPEED`), `BasePoints = 29` for 30%,
`RadiusIndex = 13` for 10 yd. The aura scans the caster's group and applies
itself to members in range; the caster is included.

### Area debuff / marker

`Effect[0] = 129` (`APPLY_AREA_AURA_ENEMY`), `Aura[0] = 4` (`DUMMY`). The core
can identify the cloud by `aura->GetCasterGUID()`; this is how Smoke Bomb does
it without tracking positions.

### One-shot effect on the same area

Use `Effect[1] = 77` (`SCRIPT_EFFECT`) with
`ImplicitTargetA[1] = 56` (`TARGET_UNIT_CASTER_AREA_RAID`) and the same radius.
The core handler runs once per target at cast time; it does not re-run when a
unit joins later. This is how Stampeding Roar strips roots/snares once.

Do **not** implement "strip once" as an 8-second `MOD_MECHANIC_IMMUNITY` aura:
that is continuous immunity, not a one-time break.

### Snare break gotcha

`Unit::RemoveMovementImpairingAuras()` only checks `SpellInfo::Mechanic` /
`EffectMechanic`. In 3.3.5 many roots/snares have `Mechanic = 0` (Hamstring,
Frost Nova). For a complete break use:

```cpp
unit->RemoveAurasByType(SPELL_AURA_MOD_ROOT);
unit->RemoveAurasByType(SPELL_AURA_MOD_DECREASE_SPEED);
```

### Form restriction

`Stances = 144` is Bear + Dire Bear. `Stances = 1` is Cat. The server rejects
the cast outside the listed forms; no core code is needed.

### GM testing trap

`.gm on` sets the player's faction to `FACTION_FRIENDLY`
(`Player::SetGameMaster`). `APPLY_AREA_AURA_ENEMY` then marks nobody. Always
test area-enemy spells with `.gm off`.

## 6. Core wiring

- Keep the rule in `src/game/`; do not add a script/plugin layer for gameplay
  rules.
- A tiny one-shot behaviour can be a `case <id>` in
  `Spell::EffectScriptEffect` (`src/game/Spells/SpellEffects.cpp`) under
  `SPELLFAMILY_GENERIC`. That avoids a `spell_script_names` SQL row.
- Starting spells:
  - `src/game/Arenacraft/StartingSpells.cpp` -> `ClassSpells` for normal spells.
  - `DevClassSpells` for PTR-only spells, gated by `arenacraft::isDevRealm()`
    (`AC_IS_DEV_REALM`).
- If a game `.cpp` references a Zig C ABI:
  - add the header directory in `zig-build/Src.zig` `buildGame`;
  - link the Zig library in `zig-build/TestHarness.zig` for the game test
    target, or `zig build test` fails at link time.
- Dev realm startup re-applies `src/dbc-overlay/zon/*.zon` to `<DataDir>/dbc`
  before `LoadDBCStores`; see [dbc-overlay.md](dbc-overlay.md).

## 7. Verify

```sh
zig build ac
zig build run-game-test          # game suite
zig build test                   # everything (common/database/game + Zig tests)
ac dbc-overlay data/dbc          # optional on dev realm; worldserver does it
```

- clang-format touched C++ files.
- Restart **worldserver** (new code + DBC patch) and **launcher-server**
  (rebuilds `patch-D` and `patch-R`). Start worldserver first so `patch-D` sees
  the patched `data/dbc`.
- `.gm off` on both testers.
- Test: form restriction, buff/debuff on the right units, radius, one-shot
  break, cooldown, icon, animation/sound.

## 8. Token-saving rules for the next LLM

- **Read this file and `client-spell-porting.md` before exploring.** Do not
  rediscover the pipeline.
- Search the stock 3.3.5 DBC for a spell with the same visual/shape first. One
  `bun` scan is much cheaper than an MPQ/model expedition.
- Do not parse `compile_commands.json`; run `zig build ac`.
- Do not write throwaway DBC parsers. Use
  `bun scripts/dbc_dump <Dbc> -n <nameField>` or `readDbc` from
  `scripts/src/lib/dbc.ts`.
- Do not treat MoP's locale `Spell.dbc` as the full table; use `SpellMisc` /
  `SpellEffect_internal`.
- Do not convert an M2 when a stock animation/sound already exists.
- Do not implement "strip once" as an aura; use a one-shot script effect.
- Do not use `RemoveMovementImpairingAuras` for a complete root/snare break in
  this core; it misses `Mechanic = 0` spells.
- Do not manually run `ac dbc-overlay` on the dev realm; the worldserver does
  it. For prod/launcher use the sync script.
- Confirm the gameplay knobs (cooldown, %, form, radius, target) before coding;
  they are cheap DBC edits but expensive to rediscover.
- One build + one test run at the end is enough. Do not rebuild for every
  exploratory question.

## 9. Minimal checklist

- [ ] Source spell id, expansion, exact tooltip text.
- [ ] Stock visual match? (spell -> `SpellVisual` -> `SpellVisualKit` ->
      `AnimID`/`SoundID`).
- [ ] Icon path from `interface.MPQ` + `SpellIcon` row.
- [ ] Base stock spell with the same form/cooldown/radius.
- [ ] `Spell` overlay row: effects, auras, base points, duration, stances,
      visual, icon, name, description.
- [ ] One-shot/core hook if the DBC cannot express it.
- [ ] Dev gate / `DevClassSpells` entry if PTR-only.
- [ ] `ac dbc-overlay`, `zig build ac`, `zig build test`, clang-format.
- [ ] `resources/` rsynced; restart worldserver then launcher-server.
- [ ] `.gm off` in-game verification.
