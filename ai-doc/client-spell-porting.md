# Spell DBC and asset reference

Start with the [spell change playbook](spell-backport-playbook.md). Read only
the section you need here. For worked pitfalls (hidden aura icons, initial
stacks, modern particle downports, state-kit wiring), see
[spell backport tips](spell-backport-tips.md).

## Spell.dbc field map

These are **zero-based** 3.3.5 fields. For other tables, use the field comments
at the top of the matching `src/dbc-overlay/zon/<Table>.zon`. The server's
layout is in `src/shared/DataStores/DBCfmt.h` and `DBCStructure.h`; it skips
some client-only fields.

| Fields | Meaning |
|---|---|
| `4–11` | `Attributes`, `AttributesEx`, `AttributesEx2` through `AttributesEx7` |
| `0`, `12`, `28`, `29` | ID, stance mask, `CastingTimeIndex`, cooldown in ms |
| `40`, `41–42`, `46` | `DurationIndex`, power type/base cost, `RangeIndex` |
| `71–73`, `74–76`, `80–82` | Effect, die sides, signed base points (`value + 1` for the usual fixed percent effect) |
| `86–88`, `89–91`, `92–94` | Implicit target A, target B, radius index |
| `95–97`, `110–112`, `116–118` | Aura type, signed misc value, triggered spell |
| `131–132`, `133` | Visual IDs, icon ID |
| `136–151`, `153–168` | Name and rank strings, 16 locales each |
| `170–185`, `187–202` | Spell description and aura tooltip, 16 locales each |
| `205–206`, `208` | GCD category/time (normally `133/1500`), family name |
| `216–218`, `229–231` | Damage and bonus multipliers (f32) |

### Compact queries

```sh
resources-tool dbc-dump Spell --id 63848 -f 71,80:i32,95,170:str,216:f32
resources-tool dbc-dump Spell --overlay --id 91014 -f 40,80,95,116,133,136 --json
# Reverse lookup: match SkillLineAbility by SpellID (field 2), not its row ID.
resources-tool dbc-dump SkillLineAbility -i 2 --id 5209 -f 0,1,3-6
# Find stock spells with SPELL_ATTR1_EXCLUDE_CASTER (AttributesEx, field 5).
resources-tool dbc-dump Spell --has-flag 5:0x00080000 -n 136 -f 71-73,86-91 --limit 5
```

Use `--id` (comma-separated for several IDs) or `--search`, and project only
the fields you need. Queries return at most ten rows by default. `--search`
knows the name field for 3.3.5 `Spell`, `SpellIcon`, `SpellVisualEffectName`
and `Faction`; use `-n <index>` for another layout or to print a name on an ID
query. Fields are raw `u32` by default; `:i32`, `:f32`, and `:str` decode DBC
cells. Overlays already contain numeric/string literals, so don't add encoding
suffixes there. `--json` emits a compact array; `values` follow the requested
field order. No matches produce `[]` in JSON and an error in TSV.

For mechanics discovery, find the flag's mask in
`src/shared/SharedDefines.h` and use `--has-flag FIELD:MASK`. Every bit in the
mask must be set; other bits may also be set. Repeat the option to require
flags in multiple fields. This tests the raw DBC, not runtime corrections;
compare effect and target fields before choosing a template.

### Overlay editing

- The `.zon` filename must match its DBC exactly. Field `0` is the record
  key. An overlay writes the entire **leading prefix** you specify; missing
  trailing cells keep their existing values, or are zero for a new record.
- `--zon-through N` prints one pasteable 3.3.5 `Spell` row through field `N`.
  It emits strings as Zig literals (not DBC string offsets), and copies the
  exact raw bits of numeric cells. When changing a float, use a float literal
  such as `1.0`, not `1`. Annotate the changed fields with names/rationale.
- `Description` is spellbook/action-bar text; `ToolTip` is the aura text.
  `$s1` references a value on the current record; `$63848s1` references
  another record. Check trigger spells, `SpellInfoCorrections.cpp`, hardcoded
  spell IDs and `spell_dbc` only when relevant to the behavior being changed.
- A new `Talent` rank spell alone doesn't add it to the tree. Repoint the
  rank list while preserving layout and prerequisites, and handle stale learned
  ranks. See [Replacing a talent](dbc-overlay.md#replacing-a-talent-talentdbc).
- Example shapes to query: `91014` for a raid speed aura plus one-shot root/snare
  break (cast by the `91002` bear and `91013` cat variants), `91003` for a
  targeted ally pull, and `91000` for a self-centred
  persistent area aura (`PERSISTENT_AREA_AURA` at `TARGET_DEST_CASTER`, Flare's
  ground-effect mechanism) that marks enemies inside. `TARGET_DEST_DEST` (28)
  would spawn it at a clicked location instead; `TARGET_DEST_CASTER` (18) spawns
  it at the caster and leaves it there. `SpellVisual[1]` is *not* a hostile-viewer
  slot in 3.3.5 (it is the green-blood/creature-type alternate); a per-faction
  dynobj visual needs the `DYNAMICOBJECT_SPELLID` update-field override described
  in [spell-visual-retroporting](research/spell-visual-retroporting.md). A
  one-shot dispel is not a continuous immunity aura;
  `RemoveMovementImpairingAuras` misses some `Mechanic = 0` roots and snares.

## Reuse stock visuals

Follow `Spell` fields `131–132` → `SpellVisual` → `SpellVisualKit`. Stock
Challenging Roar (`5209`, visual `748`) supplies cast kit `812` used by
Stampeding Roar. Inspect only the needed chain:

```sh
resources-tool dbc-dump SpellVisual --id 748 -f 1-4
resources-tool dbc-dump SpellVisualKit --id 812 -f 2,15
# If a kit uses a model slot, check the exact effect name/path.
resources-tool dbc-dump SpellVisualEffectName --id 1184 -f 1-2:str
```

`SpellVisual` fields `1/2/3/4` are precast/cast/impact/state. `SpellVisualKit`
fields `2` and `15` are animation and sound. `StateKit` renders on **every**
aura carrier; use a separate self-only aura for a caster-only model. A
`SpellIcon` row points to an extensionless client path. Reuse a stock icon
when possible; otherwise ship its BLP under `resources/Interface/Icons/`
at the matching archive path.

## MoP source data

For MoP 5.4.8, the locale MPQ's `Spell.dbc` holds localized strings, not
effects. Extract just the needed `DBFilesClient` tables from `misc.MPQ` and
its patches: `SpellMisc` (field `1` joins the spell ID), `SpellEffect_internal`,
or `SpellIcon`. Icons live in `interface.MPQ`. Extract a named file with the
repository tool, e.g.
`resources-tool extract .../Data/interface.MPQ 'Interface\Icons\Icon.blp' out.blp`;
check the `wow-update-base-*.MPQ` patches when the base archive has an older
copy. `resources-tool dbc-dump` reads WDBC only; use a reader for the source
format if it differs.
Use 3.3.5 IDs/fields for the actual overlay, not MoP IDs/fields.

## Custom spell models (backported visuals)

1. **Convert the model and its base skin**: the established command is
   `bun scripts/m2_downport <in.m2> <out.m2> <in.skin> <out.skin>`.
   For the Zig port, list dependencies with `resources-tool deps <in.m2>`.
   Convert each file separately, passing the original skin only for the model:
   `resources-tool convert --from mop --to wotlk <in.m2> --skin <in.skin> --output <out.m2>`
   and `resources-tool convert --from mop --to wotlk <in.skin> -o <out.skin>`.
   The Zig downport refuses models that declare multiple skin profiles; see
   [asset conversion](../apps/resources-tool/README.md#inspecting-and-converting-assets).
   Keep the required LOD skins (`<model>00.skin`, `01.skin`, …) and only
   textures that aren't already provided by 3.3.5. Overwriting a shared texture
   can change unrelated stock effects. See the [tool reference](../scripts/README.md#m2_downport)
   and [visual research](research/spell-visual-retroporting.md) for unsupported
   models, LODs, and particle limits. BFA v274 `MD21` files are outside those
   routes: the retired Fleshripper cone used a one-off `wowlib-py`
   script that reads the `MD21` body plus the `SFID` skin, writes
   `M2RootWotlk`/`SkinWotlk`, patches `num_skin_profiles` at `0x44`, resolves
   the `TXID` file IDs to texture paths, and applies the same particle/skin
   fixes as the Cata/MoP route. Fetch missing skins/textures by file data ID
   from wago.tools for the source build. For an original effect like the current
   Fleshripper splash, follow the [custom spell animation skill](../.opencode/skills/custom_spell_animation/SKILL.md).
2. **Wire the chain:** `SpellVisualEffectName` stores the model path, a
   `SpellVisualKit` slot references the effect, `SpellVisual` picks the kit's
   stage, and the spell references the visual. A back attachment needs a
   `SpellVisualKitModelAttach` row (kit + effect + attachment), not a kit slot
   containing the attachment row ID. E.g. inspect Archangel's attachment with
   `resources-tool dbc-dump SpellVisualKitModelAttach --overlay --id 6366 -f 1-3`.
   For `Spells\Example.mdx` in the DBC, ship `resources/Spells/Example.m2`.

## Verification and delivery

```sh
# Use the built binary and a clean, complete DBC input, not a previously patched tree.
stage=$(mktemp -d)
cp -R data/dbc "$stage/dbc"   # only if data/dbc is pristine
./zig-out/bin/ac dbc-overlay "$stage/dbc"
resources-tool dbc-dump Spell --id 63848 --diff "$stage/dbc/Spell.dbc"
resources-tool dbc-dump "$stage/dbc/Spell.dbc" --id 91014 -f 40,80:i32,95,116,133,136:str
```

`--diff` compares one existing ID and prints only changed fields. For a
new ID, query the staged file directly. Spell diffs compare localized strings
by their text, not their offsets; other tables need an explicit `:str` for
string columns.

Worldservers apply overlays before loading DBCs. The launcher server applies
its compiled-in overlays in memory when it packs `patch-D` from the files
listed in `src/launcher-server/patches.zig`. For display-only tests, point
launcher-server at `$stage` via `AC_DATA_DIR` and at the resource tree via
`AC_RESOURCES_DIR`, then launch with Arenacraft selected.

`patch-R` mirrors the gitignored resource tree. `./scripts/sync_resources`
copies assets to the shared launcher and restarts it. It leaves DBCs and stale
remote assets alone by default. To remove remote-only assets, review
`./scripts/sync_resources --delete --diff` before pushing with `--delete`
from a complete local tree. Reverting a `.zon` change doesn't undo
an in-place upsert: restore clean DBCs before reapplying the desired overlays.
