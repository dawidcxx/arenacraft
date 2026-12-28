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
  and permanent (`DurationIndex = 0`). For a spellmod glyph, set
  `SpellFamilyName` to the class and use one `APPLY_AURA` per spellmod.
  Each spellmod carries the affected spell's
  family flag in its effect's `SpellClassMask`. In the DBC that is three
  consecutive `EffectSpellClassMask` cells per effect: effect 0 uses fields
  122-124, effect 1 uses 125-127, effect 2 uses 128-130. Put the first
  `SpellFamilyFlags` chunk in the first cell (for example
  `EffectSpellClassMask[3]` for effect 1).
- `SkillLineAbility.zon` is only needed for a spellbook tab; glyphs do not use
  it.

### Glyph of Powershot

- Item `57000` (`item_template` in `2026_12_05_00.sql`, `Item.zon`).
- GlyphProperties `1000` -> spell `91144` (`GlyphProperties.zon`, major, icon
  `3125` / `UI-Glyph-Rune-5`).
- On-use spell `91143` (`Spell.zon`) applies glyph `1000`.
- Aura `91144` is a passive dummy aura. Its apply/remove handler grants or
  removes the temporary Powershot spell (`91323`). Existing glyphs grant the
  spell on login, and only the active spec's glyphs grant it. Casting it
  requires Aimed Shot (`19434`) in the active spec's talents.
- Powershot uses Steady Shot's visual and ranged casting rules, deals
  `(ranged weapon damage + 456–457) × 3`, and suppresses Auto Shot during its cast.
  The base cast is 6.5 sec (cast-time row `171` plus the standard ranged 500 ms); ranged
  haste applies normally. Its 10 sec base category cooldown (`85`) is shared
  with Aimed Shot and Multi-Shot. Glyph of Aimed Shot (`56824`) matches both
  Aimed Shot and Powershot through its spell modifier mask, reducing the
  category cooldown to 8 sec when either shot is fired. Barrage also matches
  Powershot and increases its damage by 4/8/12%.
- The hit reduces healing received by 50% for 10 sec. World migration
  `2026_12_23_01.sql` adds the debuff to Aimed Shot's non-stacking group
  (`1016`). Spell icon `4410` uses the red-tinted Aimed Shot texture
  `resources/Interface/Icons/ac_hunter_powershot.blp`.

Both realms stock the item in the Hunter glyph list and ship its DBC rows.

### Glyph of Leap of Faith

The priest glyph vendor stocks major glyph item `57001` (`Item.zon` and world
migration `2026_12_23_00.sql`). On-use spell `91321` applies GlyphProperties
`1001`, which grants the passive dummy aura `91322`. Leap of Faith checks for
that aura on the priest and uses the existing jump to move the priest toward
the ally while leaving the ally in place. The normal cast restrictions still
apply.

### Glyph of Necroticism

The Death Knight glyph vendor stocks major glyph item `57003` (`Item.zon` and
world migration `2026_12_24_03.sql`). On-use spell `91406` applies
GlyphProperties `1003`, which grants passive aura `91407`. A successful
Scourge Strike during Lichborne (`49039`) applies Necroticism (`91408`) for
4 sec. It absorbs healing from any school, up to the Death Knight's Strength
at the time of the hit. Another hit from the same Death Knight refreshes the
duration and replaces the remaining absorb.

### Glyph of Fireball

The Mage glyph vendor stocks major glyph item `57004` (`Item.zon` and world
migration `2026_12_26_00.sql`). This is a new custom item; stock Glyph of
Fireball (`42739`) is left untouched in the DBC/DB, just removed from the
vendor. On-use spell `91431` applies GlyphProperties `1004`, which grants
passive aura `91432`. Successful Fireball impacts reduce the remaining
cooldown of Combustion (`91430`) by 5 sec. The core hook runs in
`Spell::DoAllEffectOnTarget` after Fireball damage lands and calls
`arenacraft::mage::onFireballImpact` (`src/game/Arenacraft/MageGlyphs.cpp`).

### Glyph of Combustion

The Mage glyph vendor stocks major glyph item `57005` (`Item.zon` and world
migration `2026_12_26_00.sql`). On-use spell `91433` applies GlyphProperties
`1005`, which grants passive aura `91434`. While Combustion (`91430`) is
active, the mage also carries hidden buff `91435`: a `SPELL_AURA_ADD_FLAT_MODIFIER`
with `SPELLMOD_COOLDOWN -2000` scoped to Fire Blast's mage family flag `0x2`.
`spell_mage_combustion_aura` applies it when Combustion starts (if the glyph
aura is present), removes it when Combustion ends, and
`AuraEffect::HandleAuraDummy` handles inscribing/removing the glyph while
Combustion is already active. Because it is a real spellmod buff, both the
server and client apply the 2 sec Fire Blast cooldown reduction.
