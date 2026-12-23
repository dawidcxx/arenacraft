# Custom items

A custom item has two halves:

1. **Server row** in `item_template` (`data/sql/updates/db_world/`), holding
   stats, price, class/subclass, display id and the on-use spells.
2. **Client DBC row** in `Item.dbc` (`src/dbc-overlay/zon/Item.zon`), holding
   the same class/subclass plus the display and inventory type.

`Item.dbc` is not optional. `ObjectMgr::LoadItemTemplates` skips every
`item_template` entry that has no `sItemStore` row, so the server will silently
drop the item without it. The client also uses `Item.dbc` for the item's
class/subclass and display. `item_template` supplies the name, quality, stats
and tooltips over the item query packet.

## ID allocation

Follow the DBC overlay rule (`ai-doc/dbc-overlay.md#allocating-new-ids`): round
up to the next block only when opening a new custom range, then pack ids
tightly.

- Items: stock `Item.dbc` ends at `56806`, so the custom item range starts at
  `57000`.
- Glyphs (`GlyphProperties.dbc`): stock ends at `911`, so the custom glyph
  properties range starts at `1000`.
- Spells: the shared PTR block starts at `91000`; use the next free id after
  the highest custom spell.

## Adding a normal item

1. **Item.dbc** – add a row to `src/dbc-overlay/zon/Item.zon`:

   ```zig
   .{ 57000, 16, 3, 0, 4, 58829, 0, 0 },
   // ID, ClassID, SubclassID, SoundOverrideSubclassID, Material,
   // DisplayInfoID, InventoryType, SheatheType
   ```

   Reuse a stock `DisplayInfoID` where possible; that avoids an
   `ItemDisplayInfo.dbc` overlay and the matching client patch entry. Only add
   an `ItemDisplayInfo.zon` when the item needs a new icon/model.

2. **item_template** – add a migration under
   `data/sql/updates/db_world/YYYY_MM_DD_NN.sql`. Copy a stock item of the same
   class/subclass and change `entry`, `name`, `displayid` and the spell columns.
   `class`, `subclass`, `displayid` and `Material` must agree with `Item.dbc`.

3. **Whitelist the DBC** – `Item.dbc` must be listed in `dbc_files`
   (`src/launcher-server/patches.zig`) so `patch-D.mpq` ships the new row to
   the client. Add any other new DBC the same way.

4. **Stock it** – add the item id to the code-defined vendor lists
    (`ItemVendorItems.cpp`, `GlyphVendorItems.cpp`, ...).

5. **Apply and test**:

   ```sh
   ./zig-out/bin/ac dbc-overlay data/dbc
   ./zig-out/bin/ac db-update
   ```

    `worldserver` applies the overlays before `LoadDBCStores` on both realms.

## Glyphs

Glyph items use the same item structure, plus a three-step chain:

```
item_template.spellid_1
  -> APPLY_GLYPH spell (effect 74, MiscValue = GlyphProperties ID)
       -> GlyphProperties.SpellId
            -> passive aura spell inscribed on the player
```

- Item: class `16` (Glyph), subclass by class (Hunter `3`), inventory type `0`,
  bag family `16` (inscription), material `4` (scroll). The hunter major-glyph
  scroll display is `58829` (`INV_Glyph_MajorHunter`).
- `GlyphProperties.dbc` is 4 fields: `ID, SpellId, TypeFlags, IconId`.
  `TypeFlags` `0` is a major glyph and `1` is a minor glyph. The icon is a
  `SpellIcon.dbc` id (the rune frame in the glyph UI), not the effect spell's
  icon.
- The passive effect spell is `Attributes = 192` (passive + hidden), instant,
  permanent (`DurationIndex = 0`), with `SpellFamilyName` set to the class and
  one `APPLY_AURA` per spellmod. Each spellmod carries the affected spell's
  family flag in its effect's `SpellClassMask`. In the DBC that is three
  consecutive `EffectSpellClassMask` cells per effect: effect 0 uses fields
  122-124, effect 1 uses 125-127, effect 2 uses 128-130. Put the first
  `SpellFamilyFlags` chunk in the first cell (for example
  `EffectSpellClassMask[3]` for effect 1).
- `SkillLineAbility.zon` is only needed for a spellbook tab; glyphs do not use
  it.

### Worked example: Glyph of Powershot

- Item `57000` (`item_template` in `2026_12_05_00.sql`, `Item.zon`).
- GlyphProperties `1000` -> spell `91144` (`GlyphProperties.zon`, major, icon
  `3125` / `UI-Glyph-Rune-5`).
- On-use spell `91143` (`Spell.zon`) applies glyph `1000`.
- Effect spell `91144` has two spellmods on the Aimed Shot flag (`0x20000`,
  Hunter family `9`):
  - `SPELL_AURA_ADD_PCT_MODIFIER` + `SPELLMOD_DAMAGE`, base points `299`
    (+300%).
  - `SPELL_AURA_ADD_FLAT_MODIFIER` + `SPELLMOD_CASTING_TIME`, base points
    `4999` (+5000 ms).
- Aimed Shot is instant through the negative `SpellCastTimes` sentinel
  (`-1000000`). `Unit::ModSpellCastTime` treats a negative cast time as a zero
  base so the flat spellmod can still add time; without the glyph the spell
  stays instant. Aimed Shot is `DmgClass RANGED`, so the resulting 5 sec base
  cast is scaled by ranged haste in the normal way.
- The player Aimed Shot ranks also get `AttributesEx4` bit `0x08000000`
  (`SPELL_ATTR4_FORCE_DISPLAY_CASTBAR`, client-only). The client otherwise
  treats the negative-`SpellCastTimes` spell as instant and does not start a
  cast bar even though the server-side timer is 5 sec. Without the glyph the
  packet timer is zero, so the forced bar is empty/instant.

Both realms stock the item in the Hunter glyph list and ship its DBC rows.

### Glyph of Leap of Faith

The priest glyph vendor stocks major glyph item `57001` (`Item.zon` and world
migration `2026_12_23_00.sql`). On-use spell `91321` applies GlyphProperties
`1001`, which grants the passive dummy aura `91322`. Leap of Faith checks for
that aura on the priest and uses the existing jump to move the priest toward
the ally while leaving the ally in place. The normal cast restrictions still
apply.
