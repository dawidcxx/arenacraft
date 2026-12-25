# Ashamane's Fall (Legion arena 1552)

Backport of Legion map 1552 (`ValsharahArena`) for 3.3.5. The reusable porting
process and pitfalls are in
[lessons_learned_when_map_porting_legion_map.md](../lessons_learned_when_map_porting_legion_map.md).

## Source

- Legion client 7.3.5.26365, CASC path `world/maps/valsharaharena/`.
- Active WDT grid: tiles `20..22 x 24..26` (9 tiles). `_tex1` files are not
  present in the local CASC and are not required by the 7.3.5 -> WotLK
  converter.
- Direct dependencies from those tiles: 13 WMO roots (14 extra group files),
  125 M2 models (plus WMO doodad models; 216 total), 25 terrain textures and
  201 M2 textures. The converted WDT/ADTs and exact model/skin/BLP tree are
  staged under `resources/world/`, `resources/tileset/`, `resources/dungeons/`
  and `resources/item/` for `patch-R.mpq`.
- The original Legion loading screen (FileDataID 1472862) is 2048×1024.
  `patch-R` ships a 16:10 wide crop and a separate 4:3 crop, each packed into
  Wrath's 1024×1024 DXT1 layout as `LoadingScreen_ArenaValsharahWide.blp`
  and `LoadingScreen_ArenaValsharah.blp`. `LoadingScreens.zon` row 417 uses
  the base path with the wide flag so Wrath selects `Wide` for widescreen
  displays. Row 417 is tied to the map in `Map.zon`.
- The nine overhead minimap tiles are the Legion `world/minimaps/valsharaharena`
  images for the active WDT grid (X 20–22, Y 24–26, FileDataIDs 1310365–1310373).
  `patch-R` stores them as 256×256 DXT1 BLP2 textures with full mip chains and
  appends a `dir: valsharaharena` section to `textures/minimap/md5translate.trs`.
  The separate 28–30 grid is blank in the Legion source and is not shipped.
- No WDL is shipped.

## Conversion

- `WDTConverter`, `AdtConverter`, `WMORootConverter`, `WMOGroupConverter` and
  `M2Converter` from Tyrallis/MultiConverter (Legion 7.3.5 branch) were compiled
  with .NET 8 and run on disposable copies. Converted M2s are MD20 v264; split
  ADTs are merged into WotLK root ADTs, and split `_obj0`/`_tex0` files are
  folded in and deleted from the client resource tree.
- Terrain textures referenced by the converted ADTs use BLP2 mipmap flag `1`
  in `patch-R`. The Legion originals use flag `2`; the compatibility change
  preserves every compressed mip level and changes only the header flag.
  Include the original `_s.blp` companion for each of the 25 terrain textures:
  the WotLK client requests these variants when Specular Lighting is enabled.
- Pillar-top ornament models were repaired after conversion:
  - `7Ne_Druid_WaterBrazier02`, `7Ne_Nightelf_Brazier04`,
    `7Ne_Nightelf_Brazier01_Wrecked` and
    `7Ne_Nightelf_Druidcat_Statue01_Nocollision` had their skins repacked to the
    3.3.5 `0x30` header layout with a valid `boneCountMax` and their M2
    `global_flags` masked to the v264 bits.
  - The cat statue's multi-texture batch (`shader 0x4006`, two textures) was
    restored with the WotLK texture-combiner table `[0, 6]` and T2 mapping so
    the `7an_rocks_02_base` layer renders; MultiConverter had collapsed it to a
    single texture.
  - The cat source model is `_NoCollision` and carries zero bounding triangles,
    so it was absent from VMaps. A collision mesh matching its visual vertex
    data was appended to the M2 (`boundingVertices`/`boundingTriangles`) so the
    VMap extractor picks it up.
- WoW ADT `MDDF`/`MODF` placement fields are already in ADT placement space
  (`x`, height, `y`); the client/server coordinate conversion happens when the
  WMO/M2 placement is loaded. No manual coordinate transform was applied.
- Pillar scale fix: the Legion `MODF` bounds include scales
  `1546/1024` for `Druidcat_Statue03` and `1433/1024` for both `Statue04`
  placements. The 3.3.5 extractor uses unit WMO scale. Bake these factors once
  into the converted WMO vertices, root/group bounds, batch bounds, BSP split
  distances and embedded doodad positions/scales before generating VMaps and
  MMaps. Standalone ADT braziers keep their original placements. The wider
  pillar LoS was confirmed in-game.
- Runtime DBCs are authored as overlays:
  - `Map.zon`: map 1552 -> `valsharaharena`, arena type, linked area 8008,
    loading screen 417.
  - `LoadingScreens.zon`: row 417 points to the backported Legion texture.
  - `AreaTable.zon`: area 8008 -> map 1552.
  - `BattlemasterList.zon`: arena type 31 (`BATTLEGROUND_AF`), map 1552.
  - `MapDifficulty.zon` row 754 and `PvpDifficulty.zon` rows 109-124
    (brackets cloned from map 559).
  - `GameObjectDisplayInfo.zon` row 19000 -> converted root gate M2
    `world/expansion06/doodads/valsharah/7vs_arena_rootgate_pvp01.mdx`.
  All of these DBCs are in the launcher `patch-D` whitelist.

## Server integration

- `BattlegroundAF` (`src/game/Battlegrounds/Zones/BattlegroundAF.{h,cpp}`):
  map 1552 start locations, root gates (`250430`/`250431`, despawn 5 seconds
  after opening), ready crystals halfway from start to gate, Shadow Sight
  at 90 seconds, and under-map recovery to team starts.
- `BATTLEGROUND_AF = 31` is registered in `BattlegroundMgr`; the arena queue
  entry is in `BattlemasterList.zon` and `data/sql/updates/db_world/2026_12_23_02.sql`
  adds `battleground_template` 31 and start graveyards 1900/1901.
  `2026_12_23_03.sql` updates the port-in coordinates and headings. Gate 1
  is the south Gold/Alliance start; gate 2 is the north Green/Horde start.
- Ashamane's Fall is in the regular arena pool. `.challenge` draws from that
  same pool unless an arena alias is given (`.challenge <player> ashamane`).
- The VMap extractor marks the four pillar-top ornament models with
  `MOD_LOS_BLOCKER` (spawn flag `1 << 3`). `WorldModel::IntersectRay` still
  ignores regular `MOD_M2` foliage when callers pass `ModelIgnoreFlags::M2`
  (the arena spell LoS default), but never ignores these solid ornaments.
- Server terrain/navigation files were generated from the converted WDT/ADTs:
  `data/maps/1552*.map`, `data/vmaps/1552*` (+ converted model VMaps and the
  fixed cat collision) and `data/mmaps/1552*`.

## Release staging

- Deploy the client resources and server map/VMaps/MMaps as a matched set.
  The gate additionally requires display ID `19000` in the server's
  `GameObjectModels.dtree`, with `7Vs_Arena_Rootgate_Pvp01.m2.vmo` alongside
  it. Preserve all existing display entries when adding the gate; the index
  from a map-only extraction is incomplete.
- Apply both world migrations and restart world before rebuilding the launcher
  patches. `patch-R` and `patch-D` are shared, so make both available with the
  compatible world build and asset set.
