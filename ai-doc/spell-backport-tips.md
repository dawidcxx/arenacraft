# Spell backport tips and tricks

Practical notes from backporting a custom spell plus a modern-expansion visual
(Combustion, spell `91430`, visual `17013`, state model
`ac_combustion_state`). Read this with
[spell-backport-playbook.md](spell-backport-playbook.md) and
[client-spell-porting.md](client-spell-porting.md).

## 1. Build the gameplay first, with a stock visual

Keep the first working version boring:

1. Add the spell row in `src/dbc-overlay/zon/Spell.zon` with a stock visual and
   icon so it can be tested immediately.
2. For a test spell, do **not** add `StartingSpells.cpp` or a
   `SkillLineAbility.zon` tab entry. Grant it with `.learn <id>`.
3. Put exact player-facing wording in the spell description and aura tooltip.
   Use literal numbers when stacks make `$s1` ambiguous; the client does not
   multiply tooltip values by stack count.
4. When promoting a tested spell into a talent, repoint the existing
   `Talent.zon` row's `SpellRank[0]` (keep its tab/tier/column/prereq/flags).
   Also replace the Stock `SkillLineAbility.zon` row for the old spell (or add a
   new one) so the active ability lands in the right spellbook tab instead of
   General. Add a matching `db_characters` migration to delete old rank spells
   from `character_talent`, clean old/preview `character_spell` grants, and remap
   `character_action` buttons if the ability id changed.

This separates gameplay bugs from visual bugs. The stock visual is not throwaway
work either: the final visual can reuse its on-use precast/cast/impact kits and
only replace `StateKit`.

### Effect/attribute traps

- **`StackAmount` is the cap, not the initial stack.** A new aura starts at 1
  stack. To start at max stacks, bind a small `SpellScript` and set the aura's
  stack count after cast (`AfterCast` -> `GetAura(id)->SetStackAmount(n)`).
  Bind it with a `spell_script_names` row in a new
  `data/sql/updates/db_world/*.sql` migration.
- **Aura values scale with stack count automatically.** Set `EffectBasePoints`
  to the per-stack value (`base + 1` encoding, so `9` = 10% per stack). Do not
  pre-multiply by the stack cap.
- **Stacked buffs are naturally dispel-friendly.** The core dispels one stack
  per dispel for stackable auras unless `SPELL_ATTR7_DISPEL_REMOVES_CHARGES` is
  set. `Dispel = 1` (Magic) makes it dispellable.
- **Do not copy attributes blindly from a different spell shape.** Stock
  Combustion `11129` is a trigger aura and has two attributes that break a
  castable buff:
  - `SPELL_ATTR1_NO_AURA_ICON` (`AttributesEx` bit `0x10000000`) hides the buff
    from the aura bar, so it looks like the spell did nothing.
  - `SPELL_ATTR0_COOLDOWN_ON_EVENT` (`Attributes` bit `0x02000000`) starts the
    cooldown when the aura expires instead of when cast.
- **No GCD + castable while casting** (Holy Ward pattern):
  - `AttributesEx4` (`field 8`) `128` =
    `SPELL_ATTR4_ALLOW_CAST_WHILE_CASTING`.
  - `StartRecoveryCategory` (`field 205`) = `0` and
    `StartRecoveryTime` (`field 206`) = `0`.
  - Keep `PreventionType = 1` (silence) if it should still be blocked while
    silenced.
- **Duration index is not seconds.** Query `SpellDuration.dbc` for the exact row:
  e.g. index `31` is 8000 ms (8 sec), index `21` is permanent.
- **Worked mapping** for `91430`:
  - `SPELL_AURA_MOD_CRIT_DAMAGE_BONUS` (`163`) + `MiscValue 4` (Fire), base `9`.
  - `SPELL_AURA_MOD_SPELL_CRIT_CHANCE_SCHOOL` (`71`) + `MiscValue 4`, base
    `19`.
  - Both on the same aura with `StackAmount = 5`; script sets initial stack 5.

## 2. Trace a retail visual from the local CASC, minimally

Use the local retail build and query its tables through wago.tools/DB2 CSV for
that exact build. Pull **only** referenced FileDataIDs from CASC; never unpack
the whole CASC tree (the client is ~190 GB).

Chain for a modern self-buff:

```text
Spell ID
  -> SpellXSpellVisual.SpellVisualID
  -> SpellVisual row (StateKit + fields)
  -> SpellVisualEvent rows (event window -> SpellVisualKitID)
  -> SpellVisualKitEffect rows (EffectType 2 = model attach, 5 = sound, ...)
  -> SpellVisualKitModelAttach (EffectNameID + AttachmentID)
  -> SpellVisualEffectName (ModelFileDataID, Scale)
  -> CASC FileDataID -> M2 + SFID skin + TXID textures
```

Practical tips:

- Dump only target rows while chasing IDs; full retail CSVs are tens of MB.
- `SpellVisualEffectName` models can reference textures only through the M2
  `TXID` chunk; extract each referenced texture ID or the effect renders white.
- Compare with WotLK stock models of the same shape (e.g. `Fire_DOT_State_Chest`,
  `Fire_Cast_Hand`) to see which modern features have no 3.3.5 equivalent.
- The retail state model may be much simpler than expected. Combustion's state
  was already a 4-vertex cylindrical billboard plus two emitters, so downporting
  the real model was safer and faster than drawing a replacement.
- Save the raw retail model/skin/textures in a small scratch directory and write
  a deterministic converter/generator script. Generated `resources/` files are
  gitignored, so keep the recipe if the effect may need retuning.

## 3. Modern M2 -> WotLK v264 downport checklist

WotLK uses `MD20` v264 with 476-byte particle records and a 0x30-byte SKIN
header. Retail 12.x spell models here were `MD21` wrapping `MD20` v274/v272 with
492-byte particle records and a 0x40 SKIN header.

- Unwrap `MD21` to its raw `MD20` body, then rewrite version to `264` and mask
  `global_flags` to the v264 bits (`0x1f`).
- Use the **insert-padding trick** for particles: insert `16 * count` bytes after
  the 492-byte array then remove the trailing 16 bytes of each record. Every
  later absolute offset stays valid.
- Fold packed 5/5/5 multi-texture IDs to layer 0; WotLK only has single-texture
  particles. Pick the emissive/flame layer, not the white overlay layer.
- Rewrite Cata+ `multiTextureParamX` bytes at `0x2c/0x2d` back to WotLK
  `particleType` / `headOrTail` (usually `0` / `0`).
- Map Cata blend type `7` (multi-texture additive) to WotLK blend `4`
  (additive alpha); keep emitter type `1` (plane) or `2` (sphere).
- Reset `zSource` placeholders. Retail stored `255.0` in-file and overrode it
  with an `EXP2` chunk to `0`; WotLK has no `EXP2`, so write `0.0`.
- Rewrite `TXID` FileDataIDs to `Spells\name.blp` paths, mask `global_flags`,
  zero retail-only collision/events if unsupported (e.g. `$DSL` map sound).
- Convert SKIN 0x40 -> 0x30, zero on-disk batch shader ids, append
  `textureCoordCombos` to the M2, and set `boneCountMax` to a stock value
  (`21`).
- Verify with `resources-tool inspect <file>.m2` and `resources-tool deps`
  before touching DBCs. `deps` should resolve the `.skin` and every `.blp`.
- Expect reinterpretation, not pixel parity: no multi-texture particle layers,
  modern blend modes, ribbons, or >22 player attachment IDs on WotLK.

## 4. Wire the visual without breaking the cast

Keep the stock on-use cast/impact kits and add a dedicated state kit:

1. Add `SpellVisualEffectName.zon` row -> `spells\ac_*.mdx` (client appends
   `.m2`), with `Scale` as the tuning knob rather than baking scale into the M2.
2. Add `SpellVisualKit.zon` row with the model in `BaseEffect` (full-body card)
   or `ChestEffect`; use `SpellVisualKitModelAttach.zon` only for extra
   body-attached copies.
3. Add `SpellVisual.zon` row copying the stock precast/cast/impact kit IDs, with
   `StateKit` pointing at the new kit.
4. Point the spell's `SpellVisual[0]` (field `131`) at the new visual.
5. Copy the M2, `.skin`, and every referenced `.blp` into `resources/Spells/`.
   `patch-R` packs all of `resources/`; DBC tables must be in `dbc_files`
   (`src/launcher-server/patches.zig`, already true for the spell visual tables).

Because `StateKit` renders on every aura carrier, it must live on a self-only
buff; do not use it for an area effect cast on many allies.

## 5. Local test loop and verification

```sh
zig build ac
# Verify overlay on a clean staged DBC copy
stage=$(mktemp -d)
cp -R /home/dawid/Games/wotlk-dev/dbc "$stage/dbc"
./zig-out/bin/ac dbc-overlay "$stage/dbc"
resources-tool dbc-dump "$stage/dbc/Spell.dbc" --id 91430 -f 40,49,131,136:str --json
resources-tool dbc-dump "$stage/dbc/SpellVisual.dbc" --id 17013 -f 0-16 --json
resources-tool dbc-dump "$stage/dbc/Talent.dbc" --id 36 -f 0-22 --json
```

Then restart the local realm in order:

1. Apply amended migration SQL to the local DB ad hoc if the existing migration
   file changed after it was tracked (the updater skips sha1-changed files).
2. `systemctl --user restart arenacraft-local-world.service` (applies embedded
   DBC overlays and pending SQL migrations).
3. `systemctl --user restart arenacraft-local-launcher.service` (rebuilds
   `patch-D` from `data/dbc` and `patch-R` from `resources`; wait for port 5815).
4. In game: close WoW, restart the local launcher, launch, and pick Combustion
   in the Fire tree (or use `.learn 91430` as GM).

Check the launcher journal after restart: `patch-R` input count should increase
by the number of copied asset files. `patch-D` is built from `data/dbc`, so
worldserver must restart before launcher-server.

## 6. Fast symptom table

| Symptom | Likely cause |
|---|---|
| Spell casts/cools down but no buff icon | `SPELL_ATTR1_NO_AURA_ICON` in `AttributesEx` |
| Buff appears but only 1 stack | `StackAmount` is only the cap; script must set initial stack |
| Cooldown starts when buff expires | `SPELL_ATTR0_COOLDOWN_ON_EVENT` copied from a trigger aura |
| Can't use during another cast | Missing `SPELL_ATTR4_ALLOW_CAST_WHILE_CASTING` (`AttributesEx4` 128) |
| GCD still blocks | `StartRecoveryCategory/Time` not zero (`fields 205/206`) |
| Custom visual invisible | Spell still points at old `SpellVisual`; or kit/effect row missing |
| Model white/untextured | Missing `.blp` in `resources/Spells` or `TXID` not rewritten |
| Client still shows old animation | Launcher not restarted after `patch-D`/`patch-R` rebuild |
| Client crashes/loads nothing | Left Cata+ SKIN header, bad offsets after hex edit, or missing `textureCoordCombos` |

## 7. Combustion reference map

- Talent: `Talent.zon` row `36` (Fire tier 6 col 1, prereq Improved Scorch
  row `33` rank 2) grants `91430` instead of stock `11129`.
- Spellbook tab: `SkillLineAbility.zon` row `6561` (Fire 8, Mage ClassMask 128)
  puts `91430` in the Mage Fire tab instead of General.
- Spell: `91430` `Combustion` in `Spell.zon`; 3 min cooldown, 8 sec, 5
  magic-dispellable stacks, no GCD, usable while casting.
- Script: `spell_mage_combustion` in `src/game/Scripts/Spells/spell_mage.cpp`,
  bound by `data/sql/updates/db_world/2026_12_26_00.sql`.
- Character migration: `data/sql/updates/db_characters/2026_12_26_00.sql`
  refunds old `11129` talent ranks, removes old/preview spellbook entries and
  remaps `character_action` buttons to `91430`.
- Visual chain: spell field `131` -> `SpellVisual 17013` (stock kits
  `60/61/448`, state kit `19992`) -> `SpellVisualKit 19992`
  (`BaseEffect 19991`) -> `SpellVisualEffectName 19991`
  (`spells\ac_combustion_state.mdx`).
- Assets: `resources/Spells/ac_combustion_state.m2`, `...00.skin`,
  `..._{0..4}.blp`, downported from retail `CFX_Mage_Combustion_State`
  (`SpellVisualEffectName 35086` / FileDataID `3016075`).
