# Spell changes and backports: start here

## Pick the smallest change

| Request | Change |
|---|---|
| Server-only balance | `ApplySpellFix(...)` in `src/game/Spells/SpellInfoCorrections.cpp`; document it in [server_side_balance.md](server_side_balance.md). No client patch. |
| Client-visible number, tooltip, or icon | Edit the owning row in `src/dbc-overlay/zon/`. Start with the exact ID, not the whole table. |
| New spell or backport | Clone a stock 3.3.5 spell with the same target/effect shape. Reuse its icon and visual or find closer stock ones. Add core behavior only for mechanics the DBC cannot express. |
| Exact later-expansion art is required | Extract just the missing assets. An icon does not need a model; only downport an M2 if stock visuals cannot meet the request. |

## Query before editing

Run from the repo root. If script dependencies are missing: `(cd scripts && bun install --frozen-lockfile)`.

```sh
# Inspect what the repo overrides; works without extracted DBCs.
resources-tool dbc-dump Spell --overlay --id 63848 -f 71,80,95
# Find a base spell; inspect related fields only.
resources-tool dbc-dump Spell --search "Challenging Roar" -f 29,71-73,131,133 --limit 3
resources-tool dbc-dump Spell --id 5209 -f 71-73,80-82:i32,116-118,131,133
# If you know a mechanic's attribute bit, look for templates by flag.
resources-tool dbc-dump Spell --has-flag 5:0x00080000 -n 136 -f 71-73,86-91 --limit 5
```

`--overlay` shows authored cells, not the final merged row. A missing cell is
blank (JSON `null`), not zero. Query a pristine DBC for the base row and a staged
DBC for the merged result. If local DBCs are unavailable, use an explicit path
to known 3.3.5 assets or run `scripts/extract_assets`; don't guess field values.
See [query and field reference](client-spell-porting.md#spelldbc-field-map).

## Edit only what is needed

1. **Existing row:** follow trigger IDs (`116–118`) and tooltip references to
   the owning spell. For example, Hunger For Blood `51662` triggers `63848`,
   which owns the damage bonus. If the owner already has an overlay, edit its
   existing row; don't append a duplicate or regenerate it from stock.
2. **New row:** check the proposed key in both the stock DBC and the overlay
   (`--id` on each). Arenacraft custom spell IDs start at `91000`; this is not
   a guarantee that a given ID is free. Generate the positional prefix from a
   compatible stock row, then review inherited targets, triggers, restrictions,
   family masks, and localized names/tooltips. Use `--new-id` only when adding
   a spell:

   ```sh
   resources-tool dbc-dump Spell --id 5209 --new-id 91999 --zon-through 170
   ```

   `91999` is an example, not a reservation. The generated row is a starting point,
   not a spell design; increase the last field only if later fields are needed.
3. If gameplay needs C++, change the core path in `src/game/` directly. Use
   `StartingSpells.cpp` for class abilities players should learn automatically,
   or `.learn <id>` for a quick test. For a class spellbook tab, mirror a
   relevant `SkillLineAbility` row.

## Verify and ship

Build `zig build ac`. Apply an overlay to a **clean staged copy of all DBCs**
and check the exact ID or [diff the changed row](client-spell-porting.md#verification-and-delivery).
For a client-visible edit, make sure the table is in `dbc_files`, then test the
tooltip/visual and actual server behavior on PTR. Test hostile area effects with
`.gm off`. Only sync `resources/` if assets changed. Coordinate client changes
that are incompatible with the deployed live build with a manual live promotion.

For original MoP values, see [MoP source data](client-spell-porting.md#mop-source-data).
For new M2s, see [Custom spell models](client-spell-porting.md#custom-spell-models-backported-visuals).
For hard-won attribute, stack, retail-M2 and local-test pitfalls, see
[Spell backport tips and tricks](spell-backport-tips.md).
