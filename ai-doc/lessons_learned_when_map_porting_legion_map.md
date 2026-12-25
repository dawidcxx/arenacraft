# Lessons learned porting a Legion map to WotLK

Reference port: **Ashamane's Fall** (Legion map `1552`, `valsharaharena`), source
client 7.3.5.26365. The map-specific record is
[research/ashamanes-fall.md](research/ashamanes-fall.md); this document is the
reusable process and the traps that cost the most time.

A map port is four independent pieces of data that must agree:

| Layer | Files / code | Needed for |
| --- | --- | --- |
| Client geometry and textures | `resources/` → launcher `patch-R.mpq` | What the player sees |
| Client/server lookup rows | `src/dbc-overlay/zon/*.zon` → launcher `patch-D.mpq` and worldserver | Map name, loading screen, queue, object display, brackets |
| Server collision and navigation | `data/maps/`, `data/vmaps/`, `data/mmaps/` | Height, movement, melee/spell line of sight |
| Gameplay integration | `src/game/`, SQL migrations | Entering, starting, gates, buffs, respawns |

If the client looks wrong, the server may still be perfectly healthy. If
collision looks wrong, the client files may be fine. Test each layer
independently before changing the next one.

## 1. Inventory the source map

- Use a listfile (for example the wowdev community listfile CSV) to resolve
  Legion CASC FileDataIDs to paths. `resources-tool extract` works with names;
  for some entries the local CASC refused the file even with an ID, so keep a
  fallback that downloads the raw file by FileDataID. The arena loading screen
  (`1472862`) needed that fallback; the local `LoadingScreens.db2` still told
  us the correct row (`417`) and filename.
- Find the WDT and read its tile table; do not assume all 64x64 tiles exist.
  Ashamane's Fall uses the `20..22 x 24..26` block (9 tiles).
- 7.3.5 ADTs are split into root + `_obj0` + `_tex0`. `_tex1` was absent from
  the local CASC and was not needed by the 7.3.5 → WotLK converter.
- Collect the direct dependencies of those tiles: WMO roots and groups, M2
  models and skins, textures, and terrain tileset textures. For this map that
  was 13 WMO roots, 14 extra group files, 125 tile M2s (216 including WMO
  doodads), 25 terrain textures, and 201 M2 textures. Keep the dependency list
  with the extraction so a later rebuild starts from the same inputs.
- Preserve the original Legion files before converting. The work tree should
  contain the converted client files, not be the only copy of the originals.

## 2. Convert the map files

The working converter was Tyrallis/MultiConverter's Legion 7.3.5 branch, driven
by a tiny `convcli` wrapper using .NET 8. Its modes were:

- `wdt`: `WDTConverter(path)`
- `adt`: `AdtConverter(path, true, true)`
- `wmo-root`: `WMORootConverter(path)`
- `wmo-group`: `WMOGroupConverter(path, false)`
- `m2`: `M2Converter(path, false)` (skip files where `NeedFix` is false)

Run on disposable copies. Converted M2s are WotLK MD20 v264. For ADTs, the
converter folds `_obj0` and `_tex0` into the root ADT; **delete the split
`_obj0` / `_tex0` files from the client resource tree after conversion**.
Leaving 7.3.5 split files alongside the merged ADT only confuses later
extraction and MPQ inventory checks.

After conversion, validate every file with `resources-tool inspect` and
`resources-tool deps`; a file that parses is not necessarily visually right.
Conversion is lossy in places, especially M2 skins, multi-texture batches, and
parts the WotLK parser does not understand.

## 3. Legacy textures: diffuse **and** specular

This was the final client-side rendering trap. All 25 terrain textures and
their mip chains were present, yet grass rendered as flat green when the user
had **Specular Lighting enabled**. The client requests a sibling `_s.blp` for
terrain textures in that mode; the port had the diffuse `.blp` only.

For every terrain texture referenced by `MTEX` in the converted ADTs:

1. Ship the diffuse texture (`foo.blp`).
2. Ship every optional companion that the client can request, especially
   **`foo_s.blp`** (specular). Find the Legion source by FileDataID from the
   listfile; do not synthesize an empty one unless no source exists.
3. Copy only header/mip-chain-compatible compressed data. Legion BLP2 terrain
   files had mipmap flag byte `0x0B = 2`; WotLK expects generated mipmaps
   normally flagged `1`. Normalize that one byte after checking every offset,
   size, and width/height/allocation, then preserve the compressed payload
   byte-for-byte (or re-encode it properly). Do not assume all BLP2 files are
   interchangeable just because they decode in a tool.
4. Confirm both the diffuse and `_s` files are in the launcher manifest and
   actually served. Test with Specular Lighting both on and off; a terrain bug
   that only appears with one client setting is usually an optional texture or
   shader path, not server/map geometry.

Test decoding with `resources-tool blp-to-png --mip 1 -o out.png file.blp`, and
inspect the BLP2 header directly when a client bug is suspected. Tool decode
success does not prove the 3.3.5 client accepts the header or that a companion
file is present.

## 4. Models that the converter damages

Most Legion M2s convert acceptably, but solid ornament models did not. Fix
them in place in `resources/`, with backups:

- **Skin header**: repack the `.skin` to the 3.3.5 `0x30` header layout and
  give it a valid `boneCountMax` (`21` here). Otherwise the client can render
  nothing or crash/ignore the model.
- **Global flags**: mask the MD20 `global_flags` to the bits understood by
  v264. The converted ornaments carried later-expansion bits.
- **Multi-texture batches**: MultiConverter collapsed a two-texture batch to
  one. The cat statue batch used shader `0x4006` with two textures; restore
  the second texture with WotLK combiner table `[0, 6]` and the T2 mapping so
  the `7an_rocks_02_base` layer draws.
- **Canonical names matter**: the extractor compares model names with exact
  `strcmp`, while MPQ/client lookup is case-insensitive. The cat model is
  `7Ne_Nightelf_Druidcat_Statue01_Nocollision.m2` (lowercase `c` in
  `Nocollision`), not `_NoCollision`. A wrong-case name silently misses any
  name-based extractor rule.

The general rule: check every model visually after conversion, especially
anything using multiple textures, unusual shaders, or `_NoCollision` variants.
Repair the converted M2/skin rather than adding runtime workarounds where
possible.

## 5. Collision is separate from the visible model

### M2 bounding geometry

VMaps only extract real collision triangles. The cat statue source was a
`_NoCollision` model with **zero bounding triangles**, so it existed visually
but not in VMaps at all. A ray through the cat hit only the WMO pedestal below
it.

For a solid model that must collide but has no source bounds:

- Append collision geometry derived from the visual vertices/indices to the
  M2's bounding vertex/triangle arrays (the cat needed
  `boundingVertices = 2480`, `boundingTriangles = 9189`).
- Update all M2 header offsets/sizes correctly and re-validate with
  `resources-tool inspect`.
- Regenerate VMaps; confirm the model gains a `.vmo` and appears in the
  relevant `.vmtile` spawn list with `MOD_HAS_BOUND`.
- Raycast with a small parser or test helper at multiple heights and compare
  against the visible mesh. The cat only had hits around `z 329..335` once
  fixed.

### WMO placement scale

Legion `MODF` placement records carried scale `1433/1024` on the brazier
pillars and `1546/1024` on the cat pillar. The 3.3.5 WMO extraction path used
unit scale, so the converted pillars were the wrong footprint; ornaments sat
wrong and server LoS did not match the visual pillars.

Before extracting VMaps for any map with WMOs, inspect the `MODF` scale field
(and bounds) of every placement. If the scale is not `1.0`, either:

- teach the extractor/client path the placement scale, or
- bake the uniform scale **once** into the converted WMO itself:
  - root `MOHD` bounds;
  - every group `MOGP` and `MOGI` bounds;
  - all vertices (`MOVT`);
  - batch bounds (`MOBA`) rounded outward;
  - BSP node split distances (`MOBN`);
  - embedded doodad (`MODD`) positions and scales.

Do not scale only the visible mesh and leave bounds/BSP/embedded doodads at the
old size. The Server-side collision mesh and the client's visuals must match.
For Ashamane's Fall, scaling the pillar WMOs made them 40%/51% wider and fixed
the remaining LoS complaint. Standalone ADT M2 braziers kept their original
MDDF placements; do not scale those again.

### Spell line-of-sight ignores ordinary M2s

Arena spell LoS defaults to `vmap.BlizzlikePvPLOS=true`, so callers pass
`ModelIgnoreFlags::M2` and M2 foliage/normal doodads do not block spells. That
is desirable for bushes and leaves, but wrong for large solid pillar-top
ornaments.

We added a new serialized VMap model flag, `MOD_LOS_BLOCKER = 1 << 3`:

- in `src/tools/vmap4_extractor/vmapexport.h` and
  `src/common/Collision/Models/ModelInstance.h`;
- extractor spawns for map `1552` set it for the four solid ornament models in
  `src/tools/vmap4_extractor/model.cpp`;
- `WorldModel::IntersectRay` in `src/common/Collision/Models/WorldModel.cpp`
  never ignores an `MOD_M2` model carrying `MOD_LOS_BLOCKER`.

**Both enum definitions must stay in sync**, the bit is serialized into the
`.vmtile`, and all VMaps must be regenerated after changing it. Guard the rule
by map ID so unrelated maps do not change behavior. Do not globally force all
M2s to block LoS; that makes trees/foliage cast spells incorrectly.

## 6. Generate maps, VMaps and MMaps in the right order

Finalize all client/collision model repairs **before** final extraction. Any
vertex, scale, bound, or texture-only model change that affects collision
requires rebuilding the downstream files.

1. Put the converted WDT/ADTs plus the full converted model/BLP dependency
   set into a staging MPQ or data directory. The extractor reads
   `DBFilesClient/Map.dbc` and `DBFilesClient/GameObjectDisplayInfo.dbc`, so
   the staged DBCs must contain the custom map row (`1552`) and gate display
   entry (`19000`). In practice we created a temporary `Data/patch-5.MPQ`
   with the converted assets and modified DBCs and supplied the client locale
   file. Keep existing WotLK data archives in the search path.
2. Run the map extractor/s to produce `data/maps/1552*.map`. (The repository's
   `scripts/extract_assets` wraps `map_extractor`, VMaps and MMaps; for a
   custom only-partially-converted tree we ran the `ac` subcommands directly.)
3. Extract VMaps:

   ```sh
   ac vmap4_extractor -l -d /path/to/staging/Data
   ac vmap4_assembler Buildings vmaps
   ```

   It scans all maps it knows about; the useful outputs for the port were
   `1552.vmtree`, `1552_<x>_<y>.vmtile`, and the converted model `.vmo`
   files. Copy **all** `.vmo` files referenced by those tiles, not just the
   map-name files. Tile filenames swap X/Y
   (`StaticMapTree::getTileFileName` uses `<tileY>_<tileX>`), and internal VMap
   coordinates are `(17066.6667 - worldX, 17066.6667 - worldY, z)`. Server
   conversion happens at load; do not pre-transform ADT placement coordinates.
4. Rebuild navigation meshes for the map after VMaps are final:

   ```sh
   mkdir -p work/maps work/vmaps work/mmaps
   cp data/maps/1552*.map work/maps/
   cp data/vmaps/* work/vmaps/
   ac mmaps_generator --threads 3 1552
   ```

   Copy `1552.mmap` and all nine `mmaps/1552*.mmtile` files back into
   `data/mmaps/`. MMaps are derived from maps + VMaps; rebuilding VMaps later
   without MMaps leaves movement and line-of-sight collision inconsistent.

### The full `GameObjectModels.dtree` trap

The VMap extractor also writes `vmaps/GameObjectModels.dtree`, the global
game-object display-ID → collision-index file. A map-only extraction generated
a **tiny** index containing only the map's objects (and previously forgotten
stock entries). Copying that over a live server's existing index breaks every
other game object's collision.

Always preserve the target's complete existing index and append the custom
display entry (`19000` → `7Vs_Arena_Rootgate_Pvp01.m2`) with its
`7Vs_Arena_Rootgate_Pvp01.m2.vmo` present. We validated the stock index had
2324 records before merging and kept the original file as a backup. This
matters for every deployment, including local, PTR and live.

## 7. Author DBC overlays and ship them to clients

Custom maps and arenas need client-visible DBC rows or the client will not
enter/name/render them. Add positional `.zon` overlays under
`src/dbc-overlay/zon/`:

- `Map.zon`: ID `1552`, directory `valsharaharena`, arena type, linked area
  `8008`, loading-screen ID `417`.
- `AreaTable.zon`: area `8008` → map `1552`.
- `LoadingScreens.zon`: row `417` → the backported loading-screen BLP path.
- `BattlemasterList.zon`: arena type `31` → map `1552`; also append `1552` to
  the existing all-arena list (ID `6`'s `mapid` array) so normal queues and
  `.challenge` can roll it.
- `MapDifficulty.zon`: bracket row cloned from an existing arena (map `559`
  row `754` here).
- `PvpDifficulty.zon`: arena bracket rows cloned from map `559` (`109..124`).
- `GameObjectDisplayInfo.zon`: display ID `19000` pointing to the converted
  root-gate model (`...7vs_arena_rootgate_pvp01.mdx`; the actual archive file is
  `.m2`, WotLK DBCs use `.mdx`).

Rules:

- Check IDs against both stock DBCs and current overlays before choosing them.
- Add every custom DBC to the launcher-server `dbc_files` whitelist in
  `src/launcher-server/patches.zig`; otherwise it is never sent in
  `patch-D.mpq`. In this port that meant adding `Map`, `LoadingScreens`,
  `AreaTable`, `BattlemasterList`, `MapDifficulty`, `PvpDifficulty`, and
  `GameObjectDisplayInfo`.
- Apply overlays to a **staged clean copy** of the whole DBC directory with
  `ac dbc-overlay <dir>` and query the result with
  `resources-tool dbc-dump --id ...`. Do not apply into a directory you are
  not willing to overwrite with backups.
- Worldserver also applies embedded overlays at startup before loading stores;
  the launcher-server applies them in memory while building `patch-D`. After
  changing overlays, restart worldserver and the launcher.

### Loading screen

The original Legion loading art is a 2:1 BLP tied to `LoadingScreens` row
`417` by the map's `LoadingScreens.db2`. Because the local CASC did not serve
the file, retrieve it by FileDataID (we used Wago's CASC endpoint), decode it,
and produce separate 16:10 and 4:3 crops. Pack each crop into Wrath's
1024×1024 DXT1 layout (`LoadingScreen_ArenaValsharahWide.blp` for wide and
`LoadingScreen_ArenaValsharah.blp` for 4:3). Reference the base path from
`LoadingScreens.zon` row `417` with wide flag `1`: Wrath appends `Wide` for
widescreen displays. Point `Map.zon` field 57 at row `417`.

Similarly, ship the map's `world/minimaps/<mapdir>/mapX_Y.blp` tiles (named by
the active WDT grid, not the newer blank grid sometimes present in the source
listfile) as 256×256 DXT1 BLP2 textures with full mip chains. Append their
`<mapdir>\mapX_Y.blp<TAB><md5>.blp` rows to the full stock
`textures/minimap/md5translate.trs`; never replace the stock table.

## 8. Server integration: make the map a real arena

A minimal port that only works through a debug command still needs a proper
arena class and startup lifecycle. For Ashamane's Fall:

- Add `BATTLEGROUND_AF = 31` in `src/shared/SharedDefines.h`.
- Add `src/game/Battlegrounds/Zones/BattlegroundAF.{h,cpp}` deriving from
  `Arena`, with `SetupBattleground`, `StartingEventCloseDoors`,
  `StartingEventOpenDoors`, `PostUpdateImpl`, `HandlePlayerUnderMap`,
  `FillInitialWorldStates`.
- Register it in `BattlegroundMgr`: `IsArenaType`, `bgToQueue`,
  `queueToBg`, `bgtypeToBattleground`, `bgTypeToTemplate`.
- Remove ready markers on join in `Battleground::_ProcessJoin` for the new
  type (the existing arena switch is exhaustive by convention).
- Add the zone's world-state handling in `Player::SendInitWorldStates`
  (area `8008`), both in a battleground and outside it.
- Add arena supply spawns (refreshment table/soulwell) in `Arena.cpp`'s
  hardcoded arena supply table, or rely on mapped generic spawns if the map
  has equivalents.
- Add SQL migrations under `data/sql/updates/db_world/`:
  - `gameobject_template` / `gameobject_template_addon` for the two root gates
    (`250430`/`250431`), display ID `19000`, trap/addon flags as needed;
  - `game_graveyard` rows for both team starts;
  - `battleground_template` row `31` with `AllianceStartLoc`,
    `HordeStartLoc`, start orientations and player limits.
  - A later migration updated start coordinates/headings once the exact
    in-game positions were known.
- The launcher's shared `patch-D` and both worlds' migration histories must be
  in sync with the image that knows the new battleground type.

### Coordinates and testing workaround

The port initially forced every `.challenge` to `BattlegroundAF` to get the
map into rotation before client/server fields were finished. That is useful
only during bring-up. Before release:

- restore `BattlegroundAA` in `Challenge.cpp` (and let `GetRandomBG` choose),
- add `1552` to `BattlemasterList.zon`'s ID-6 `mapid` list so normal arena
  rolls include it,
- keep the map out of `BattlegroundMgr::GetRandomBG` exclusions unless
  intentionally disabled.

Coordinates come from actual client testing, not guesses. The team on the
south/smaller gate is gate 1/Gold; the other is gate 2/Green. Place ready
crystals halfway along each start→gate segment; place Shadow Sight eyes at
exact tested coordinates. Spawn Shadow Sight at 90 seconds and remove root
gates a few seconds after opening (retail behavior). Use
`GetTeamStartPosition` in under-map recovery rather than duplicating constants.

Also ensure the realmlist/DB addresses are reachable by the test client (LAN
IP when testing from another machine), and restart auth/world/launcher in the
right order when changing each piece. The local stack can be managed with the
`local-realm` skill; remote live/PTR have independent world containers and a
shared launcher container.

## 9. Client patch and deployment sequence

`resources/` and `data/` are local/ignored; the repository commit carries the
converters' outputs only through source, overlays, SQL, and the launcher
whitelist. Actual assets are staged separately.

1. Put converted client files under `resources/` (`world/...`, `dungeons/...`,
   `tileset/...`, `item/...`, `Interface/Glues/LoadingScreens/...`). The
   launcher packs every regular file below `resources/` into `patch-R.mpq`,
   so exclude unrelated source leftovers and unneeded full-client trees.
2. Put server files under `data/{maps,vmaps,mmaps}/`. Put DBC inputs in
   `data/dbc/` (the launcher builds `patch-D` from `data/dbc` + in-memory
   overlays; PTR/live need the updated DBCs in their realm data directories).
3. Restart the launcher after resources change; it builds `patch-R.mpq` and
   `patch-D.mpq` once at startup and serves them from memory. Restarting the
   world alone does **not** rebuild client patches.
4. Verify the served patch by comparing MD5 lines from the launcher's
   `get_manifest` RPC with the staged files. Do not assume the client pulled
   it: close WoW and restart the launcher, which downloads changed patches
   before launching the game. Verify `patch-D` and `patch-R` separately.
5. Deploying to `netcupbox`:
   - commit/push source first if using the GitHub Actions image workflow;
     otherwise build the image on the target. The server's own `podman build`
     ran out of memory (`exit status 137`) with `-j4` on 7.7 GiB RAM, so use
     the CI-built `ghcr.io/dawidcxx/arenacraft:local` or restrict build jobs.
   - pull/tag the image (`arenacraft:prod` for live, `arenacraft:ptr` for PTR)
     and verify `/app/server-info` contains the exact commit.
   - copy `resources/` with `./scripts/sync_resources` (or
     `ARENACRAFT_HOST=arenacraft@netcupbox ./scripts/sync_resources`). It
     syncs resources and restarts the shared launcher, **not** server data.
   - sync `data/{maps,vmaps,mmaps}` to **both** `/home/arenacraft/arenacraft/data`
     (live) and `/home/arenacraft/ptr/data` (PTR), merge the gate into each
     existing `GameObjectModels.dtree`, and keep backups. The launcher mounts
     `/home/arenacraft/resources` and PTR's `data/dbc`.
   - restart PTR world first, wait for `World Initialized In` and confirm
     migrations applied; then live world, then the shared launcher and auth.
     Check both world ports with the WoW `SMSG_AUTH_CHALLENGE` handshake.
   - if an image needs rollback, retag the previous image; for assets, restore
     the backed-up files and `.dtree` together. Never mix a new WMO/VMap with
     old client resources or vice versa.

`patch-R` and `patch-D` are shared by live and PTR. Deploying client assets
that require a new core behavior means deploying the matching world image at
the same time; an old worldserver with new DBCs/assets can enter an unknown
map or ignore a new battleground type.

## 10. Failure signatures and what to check first

| Symptom | Most likely cause | Check |
| --- | --- | --- |
| Terrain is flat green only with Specular Lighting on | Missing `foo_s.blp` terrain companion | Check every `MTEX` texture has `_s` in manifest; inspect client setting |
| Everything terrain looks wrong | Missing diffuse BLP, bad BLP2 header, wrong path | Decode BLPs, compare manifest; verify BLP2 mip chain/header |
| Ornament/model invisible or mangled | Bad converted `.skin` header, `global_flags`, collapsed texture batch | Inspect M2/skin, screenshot; repair converted model in place |
| Pillar/hitbox too small; player shoots through visible pillar | WMO `MODF` scale not honored by 3.3.5 extractor | Inspect `MODF` scale, bake into WMO geometry/bounds/BSP/doodads, regenerate VMaps/MMaps |
| Solid M2 doesn't block spells | Arena `ModelIgnoreFlags::M2` skips M2s; or model had no bounds/VMap | Add/extend collision mesh, set `MOD_LOS_BLOCKER` per map, regenerate tiles |
| Gate/other GO collision disappeared elsewhere | Copied map-only `GameObjectModels.dtree` over full index | Restore full index and append custom display ID only |
| Client can't enter map or loading screen old/missing | `Map`/`LoadingScreens` not in `patch-D` whitelist, launcher stale, world schema old | Verify both manifests, launcher restart, world startup DBC overlay, SQL update tables |
| Normal arena queue never picks new map | Map omitted from `BattlemasterList` ID-6 `mapid` list or image/SQL mismatch | Check `.zon`, `battleground_template` row, `GetRandomBG` map list |
| PTR works, live doesn't | Separate data dirs / DBs/images; only one side synced | Compare container `/app/server-info`, mount paths, `acore_world` vs `acore_world_ptr` migrations |
| Visual works but spell LoS disagrees | Server VMaps stale/different collision mesh; map only rebuilt in one place | Restart/load server with regenerated `data/vmaps` and raycast same coordinates |

## 11. Reusable checklist for the next Legion map

1. [ ] Extract source WDT/ADTs + exact dependency list; keep originals.
2. [ ] Convert WDT, ADTs, WMO roots/groups, M2s/skins with disposable copies;
       remove split ADT files.
3. [ ] Inventory every terrain texture; ship diffuse **and** `_s` (and any
       other optional maps the client expects); normalize BLP2 headers/mips
       while preserving payloads.
4. [ ] Visually validate every unusual model/skin/batch; repair skins, flags,
       textures and missing bounds in the converted assets.
5. [ ] Inspect all WMO `MODF` scales; bake missing scales into geometry,
       bounds, BSP and embedded doodads.
6. [ ] Generate final maps, VMaps and MMaps; copy all referenced `.vmo` files;
       preserve and merge the full `GameObjectModels.dtree`.
7. [ ] Author/verify all DBC overlays and add every DBC to launcher `patch-D`
       whitelist; verify loading screen and optional `_s` assets.
8. [ ] Integrate gameplay in core (battleground/zone/brackets/supplies/SQL),
       remove temporary `.challenge` forcing only after regression testing.
9. [ ] Test on a real client with both Specular Lighting states, all gates,
       crystals, eyes, spawn facings, under-map recovery, and LoS at multiple
       heights/corners. Do not rely on an emulated/headless client for visual
       validation.
10. [ ] Stage matched `resources` + `data` + image + migrations; deploy PTR
        first, verify, then live and shared launcher; verify both manifests,
        both database migration logs, both world handshakes and rollback
        backups.
