# Empyrean Domain — Midnight compatibility check

Prototype downport from local enUS build `12.1.7.71586`. The 3.3.5 extractors
accept the staged version. The first client recording showed an empty platform
and a dark horizon. The second recording confirmed daylight and the additional
walls and platforms, but the standalone statues and bell were invisible. See the
[Legion port lessons](../lessons_learned_when_map_porting_legion_map.md).

## What was verified

The public [Map](https://wago.tools/db2/Map), [AreaTable](https://wago.tools/db2/AreaTable)
and [LoadingScreens](https://wago.tools/db2/LoadingScreens) tables identify map
`2373` (directory `2373`), area `13428` (`BastionPVPArena`) and loading screen
`583`. The local CASC returned error 2 for `world/maps/2373/2373.wdt` by name
but opened WDT FileDataID `3534288`. The repository's pinned CascLib could
read all 168 sets of root, obj0, obj1 and tex0 data by ID.

The WDT has 168 active tiles (X 23–34, Y 27–40). **Only nine tiles carry
area 13428: X 29–31, Y 33–35**, using X = index % 64 and Y = index / 64.
All 256 root MCNKs on each of those tiles carry that area. The remaining
40,704 chunks have area zero. This identifies a candidate test region;
area IDs alone cannot establish which surrounding tiles contribute scenery
or collision.

## Differences from Ashamane's Fall

- The WDT contains `MAID`. The object tiles have `MDDF` and `MODF` without
  legacy name tables. The texture tiles contain `MDID` and `MHID` without
  `MTEX`. The Legion workflow assumes named dependencies at this stage.
- Across the full grid, direct references include 17 nonzero diffuse texture
  IDs, 78 M2s (all `MD21`) and 49 WMO roots (all version 17). These counts
  exclude transitive dependencies such as embedded doodads, skins and groups.
- Deduplicating obj0 by placement type and unique ID gives 1,641 M2 and
  7,114 WMO placements. Of those WMOs, 5,760 have a scale field other than
  1024. The previous port's unit-scale collision issue merits particular
  attention here. A single model can occur at several scales.
- The main loading image (`3622958`) is locally readable BLP2, 2992 × 1684
  with mip flag zero. Retail separately references a logo.

## Staged prototype

The local workspace is `/tmp/opencode/empyrean-domain/`:

- `EmpyreanDomain-preview.mpq` contains the nine arena tiles, five WMO models,
  19 static M2 models with skins,
  terrain diffuse and specular textures, the loading artwork resized and
  re-encoded to a 1024 × 512 BLP, and test-only Map, AreaTable and
  LoadingScreens DBC rows.
- `convert.py` uses the local archive reader (`../ed_casc.py` and
  `../ed-casc.so`). It rebuilds WotLK ADT reference tables and merges root,
  obj0 and tex0 data. Terrain `MDID` entries mostly resolved to `_s.blp`
  sources; one resolved to an `_h.blp`. The preview uses the corresponding
  original diffuse and specular pairs from the local client.
- The initial WMO subset was `3284404` (Bastion arena platform, two placements),
  `3556604` (central Ascension Coliseum platform) and `3535868` (the central
  collision shell). All four placements use unit scale. `GFID` resolves each
  base group and material FileDataIDs resolve to BLP paths; the preview uses
  single-texture materials. The second pass adds `3054407` (floating platforms)
  and `3284406` (walls).
- `server/` contains the original nine `2373*.map` files, a VMap tree with
  three spawn tiles and three model files, and five navigation tiles. Map
  extraction reported client build `12340`. A downward probe against the
  exported central collision mesh hits the floor near `(-1260, 730, 7249.02)`
   and at several neighboring points.

## Scenery revision

`scenery/` contains the updated VMap tree, four spawn tiles, 15 model files
and six navigation tiles. `convert.py` rebuilds MDDF and the doodad portion
of each MCRF for 146 placements near the arena. It uses bind-pose geometry,
the first skin and simplified material batches. Animated effects, distant
scenery and WMO doodads remain incomplete.

The four statues (`3605396`) have no collision of their own. Keep `3535868`:
it supplies their collision. `check_geometry.py` probes the exported mesh
at Z 7250.5 in both horizontal directions. The walls lie 4.35–4.42 yards
from each statue center and the middle of the arena is clear. Verify actual
spell LoS in a match.

## Pillar revision

The converter now removes the four statue MDDF placements and bakes the first
skin of each statue into `3535868_000.wmo` as 16 render batches (40,864
triangles). It uses the original placement rotations and scale in shell-local
coordinates. These detail faces are excluded from collision; `pillars/vmaps`
is byte-identical to `scenery/vmaps`. The probe now derives the statue centers
from the final indexed WMO vertices. The client recording confirmed that
the baked statues render.

## Decoration revision

After `convert.py`, run `python scripts/empyrean_detail.py /tmp/opencode/empyrean-domain/assets`
from the repository root. It also accepts `resources` for regenerating the
decorations from the installed converted models. The static trial appends
the main rails, posts, eight bowls, bell and blue glow to group 000 after
the sixteen statue batches. The Dec 25 12:16 recording confirmed the fences
and bowls render, but the additive cards appeared solid black. The next
trial used curved flame meshes with the statue material and an opaque blue
DXT1 ramp. These rendered successfully but looked like crystals.
`static/Buildings/3535868.wmo` retains the exact
`INDX` and `VERT` records of `rounded/Buildings/3535868.wmo`. The group bounds
changed to include the new geometry. Keep the existing server collision and
navigation for this visual pass.

The previous `ornaments` build crashed both clients on entry at 007CA936
(Dec 25, 12:11). It added three exterior groups without BSPs, including one
with animated `edfire` doodads. The reports did not identify a specific asset.
Do not ship that build. The static trial has no new groups or embedded doodads.

## Cooler daylight and crystal trial

LightIntBand rows 16507–16514 reduce direct and ambient light and deepen
the sky and fog. `empyrean_detail.py` replaces each flame with a faceted
hexagonal crystal flanked by two smaller angled shards. Group 000 has
64,856 triangles; stay below 65,536. Vertex colors (MOCV) provide local
cyan highlights on the bowls and crystals. The corresponding light pools
and center medallion falloff use the existing MOCV of `3556604_000.wmo`.
These are static and do not light characters. `twilight/Buildings` retains
the original collision vertices and indices.

The follow-up contrast pass lowers only ambient band 16508 from `0x7993bd`
to `0x5b7195`, retaining the same direct light, sky, fog and baked highlights.
`/tmp/opencode/empyrean-approved.H1sQOf/` contains the verified pre-pass
`resources/` snapshot and `LightIntBand.zon`. To undo just the contrast pass,
restore that overlay, rebuild `ac`, and restart world and launcher.

Local rollback: `/tmp/opencode/empyrean-domain/daylight/` holds the previous
LightIntBand.zon, detail script, verification script and assets. Restore
`3535868.wmo`, `3535868_000.wmo`, `3556604_000.wmo` and `edglow.blp` from
that snapshot in both the staging assets and resources, restore the scripts
and overlay, rebuild `ac`, then restart world and launcher in that order.

Light 2539 selects LightParams 918 on map 2373. Its 18 color bands and six
float bands have one key each to hold daylight through the night. This is
a Wrath gradient and fog approximation of the reference.

## Sky ribbons and horizon

Run `python -B scripts/empyrean_swirl.py <asset root>` after the detail
bake, starting from the original converted ADT. The first attempt used
standalone animated M2 doodads; the 12:42 playtest showed no visible
ribbons. The next playtest confirmed the baked bell spiral and crown tint.
The perimeter now uses two low, nearly horizontal arcs with finer
companion wisps and gaps toward both starts. They sit below the main
floor so they read best from above. The shell has 65,224 triangles; the
bell effect and the collision BSP are unchanged.

The same pass places two copies each of the existing floating platform
and arch on the sparse horizon, with staggered height, yaw and tilt. The
nearest two copied structures are now 111 yards apart horizontally, with
about 21 yards between their bounding footprints. Tile `2373_30_34`
reuses both model paths.

To roll back, restore `2373_30_34.adt`, `3535868.wmo` and `3535868_000.wmo`
from the approved resource snapshot above, then restart the launcher.

`server/vmaps/GameObjectModels.dtree` is the empty map-only extraction index.
Keep the realm's existing full index: the release index must include both
Ashamane's gate display `19000` and Empyrean's gate display `19001`.
The standalone preview MPQ contains whole DBC tables and is only for
extraction and inspection.

## Arena pool

The world uses the staged geometry under `resources/` and the matching map,
VMap, and MMap files under `data/`. The launcher serves the map and textures
through `patch-R`; the arena, lighting and gate display overlays travel in
`patch-D`.

The worldserver registers arena type `33` in `2026_12_24_05.sql`. The next
migration, `2026_12_24_06.sql`, moves the starts to the upper platforms.
`BattlemasterList.zon` row 6 (All Arenas) lists map `2373` alongside the
other arenas, so normal arena matchmaking, SoloQ and `.challenge` roll map
`2373` from the same weighted pool. `.challenge <player> domain` forces it.
Each team's refreshment table and soulwell spawn on the upper prep platform,
three yards behind its ready crystal and three yards apart.

The arena uses the usual countdown, ready crystals, wind gates and Shadow Sight.

## Elevated starts

The two `3054407` placements at Z 7262.3 move ten yards toward center.
`open_starts` replaces both waiting room perimeters in `3535868` with
continuous strips anchored at the two platform origins. Three-yard corner
radii ease the front walls into a 12-yard opening. The walls end 0.45 yards
past the gate, leaving the stone tip clear for diagonal jumps. There are no added
decks. `rounded/vmaps` contains the prototype collision for the revised shell.

`2026_12_24_07.sql` disables the countdown distance check and defines gate
250432. Run `python scripts/empyrean_wind_gate.py` to generate display 19001's
M2, skin and texture. Extract with the updated `GameObjectDisplayInfo.dbc`,
install `Edwindgate.m2.vmo` and append only record 19001 to the complete
`GameObjectModels.dtree`. Both temporary gates are deleted at match start.
Gate centers in shell coordinates are (-83.92, -0.375) and (85.05, 0),
20 yards toward the arena from each platform origin. The 14-yard collision
box overlaps each end of the opening by one yard.

Gold starts at `(-1168.999, 648.6336, 7266.0215)` facing `2.262626` and
lands near `(-1206.8999, 686.6078)`. Green starts at
`(-1331.7806, 811.9841, 7266.021)` facing `5.3413534` and lands near
`(-1290.6146, 770.6652)`. From 20 seconds after combat starts, players still
on their upper deck are sent to their side's landing at Z 7251.123 with
up to 0.75 yard of jitter per axis. In-combat fall recovery uses the same
landings. GM mode bypasses these teleports, the battleground countdown
position check and the battleground/arena void handler.

## Final collision, navigation and client maps

The local final build is staged in `/tmp/opencode/empyrean-final.38t0Nb/`.
Pack the approved client assets and the staged extractor DBCs into
`Data/patch-5.MPQ`, then run `ac map_extractor -i <staging root> -e 1`,
`ac vmap4_extractor -l -d <staging root>/Data`, and
`ac vmap4_assembler Buildings vmaps`. The nine extracted terrain maps are
byte-identical to the existing `data/maps/2373*.map`. Run
`ac mmaps_generator --threads 3 2373` with those maps and the new VMaps in
the working directory.

The installed VMaps contain four spawn tiles and their collision models.
The installed MMaps contain six tiles. Extracted collision probes hit all
four statue pillars at spell height, pass through the center, and hit
the expected floor at the center, both starts, both exits and both
landings. Detour finds paths from each spawn to its exit and between both
landings through the main arena. The upper decks are separate walkable
islands: the jump down is gameplay movement, with no synthetic nav link.
After the detail and swirl passes, run `python3 scripts/empyrean_landings.py resources`.
The lower landing rims now have invisible barriers from shell Z 41 to 48.75
(about 3.6 yards above the main deck). Both overlap the original side walls
and leave the approach from above clear. Keep the original upper start strips.
The Dec 26 landing adjustment was extracted in `/tmp/opencode/ed-landings.FinMEg0f/`.
Deploy `3535868_000.wmo` with `vmaps/3535868.wmo.vmo` and `mmaps/23733430.mmtile`.
All other map tiles and the full game object index stay unchanged.
The full `GameObjectModels.dtree` remains byte-identical and loads 2,325
entries, including gate display 19001.

The in-game minimap uses the last FileDataID in each of the nine Midnight
WDT `MAID` records. Convert those overhead images to 256 × 256 DXT1 BLP2,
and append the `2373` directory to the complete Wrath
`textures/minimap/md5translate.trs` from `patch-3.MPQ`. The table retains
the stock entries. The artwork reflects the retail layout, so the two
elevated starts are drawn slightly farther out than in the port.

The loading screen uses a 16:10 crop of the original artwork for the
`Wide.blp` variant and a separate 4:3 crop for the fallback. Both crops are
packed into the native 1024 × 1024 DXT1 texture layout. Row 583 enables
Wrath's `Wide` suffix. Both screens, the minimap table and all nine BLPs
were verified in the served patches; check rendering on the client in the
next playtest.

For rollback, the staging directory's `rollback/` holds the previous
server map files and loading texture. Restore those files, remove the
nine new minimap textures, their translation table, and the wide loading
texture from both resource trees, and restore row 583's previous wide flag
before rebuilding and restarting world and launcher.

## Netherstorm skybox trial

LightParams 918 selects the Empyrean-only LightSkybox row 1918. The
existing color bands still light the arena and supply its fog. The cloned
Wrath Netherstorm model keeps the cloud bands, faint stars and nebula,
with blue textures and without the planets, lightning or bright streams.
Its lower cloud deck covers all headings down to directly beneath the
arena. It fades into the horizon about 10 degrees below eye level.

The second sky pass fills the flat blue midsection seen at normal game
camera height. It adds a 360-degree bank of distant blue clouds, with a
varying crest and soft fades into the upper sky and lower cloud deck.
`empyrean_sky.py` bakes the seamless `cloudhorizon.blp` with the same
palette/alpha format as `cloudunder.blp`. The inward-facing horizon mesh
reuses the discarded stream section, retaining the stock array offsets.
The upper and lower layers use the same assets as the first pass.
The first-pass client assets are preserved in
`/tmp/opencode/empyrean-horizon.nWGPW6/rollback/`. To revert just the
midsection, restore those assets, remove `cloudhorizon.blp` from both
resource trees, and restart the launcher.

The local source textures, underside cloud bake, original model and final
assets are in `/tmp/opencode/empyrean-sky.AJWJU1/`. Rebuild the clone with
`python -B scripts/empyrean_sky.py <staging>/original <asset root>`. The
underside texture (`CLOUDUNDER.BLP`) is a blue-toned copy of
`NETHERSTORMCLOUDS03` with a radial opacity fade. Keep all sky assets under
`environments/stars/empyreandomain/`; stock Netherstorm uses its original
model and textures.

To roll back the trial, restore `LightParams.zon` from the staging
directory's `rollback/`, remove row 1918 and its asset directory, then
rebuild and restart the launcher.

## Client crash on entry (Dec 26)

After generating the scenery and wind gate, run
`python3 scripts/empyrean_opacity.py resources` before packing patch-R.
Use `--check` to detect the original broken export without writing.
The 19 static M2s and `edwindgate.m2` each had a textured SKIN batch using
weight combo 0, a lookup value of `0xffff` and no texture weight tracks.
Build 12340 reads the weight at `base + 12 * index + 8` at `00821EE9`.
With a null base that gives `000BFFFC`, matching all five green-start
crashes. The reports don't identify the individual model. Use a constant
weight track at index 0, leaving the separate UV transform lookup
alone. The same script removes the draw batch for section 0 of
`ed325641800.skin`: a 24-vertex, 12-triangle opaque box visible just below
the bell once the weight track is valid. Keep the five blended batches at
25% opacity. Run this pass **after** baking the bell: `ed283946500.skin`
loses the duplicate opaque batch already in WMO batch 16 and retains its
additive pass at 50% opacity. All 392 additive triangles originally shared
the baked surface, causing dark stripes inside the bell as the camera moved.
The opacity pass offsets the 234 independent glow vertices of `ed2839465.m2`
along their normals by 0.045 model units (about 0.06 yards in the arena).
`ed299477100.skin` omits section 1, the flat
additive flare through the crystal bowls. The baked crystals and light
pools remain unchanged. The other models use full opacity.

## Landing planters and perimeter crystal lighting

After the opacity pass, run `python3 scripts/empyrean_planters.py resources`.
The four tall posts flanking the lower landings had loose hanging vines and
no vase. The script copies the six-piece arrangement from outer rail vase
`30036244` to each stone cap (Z 7253.6895). It replaces 11 loose placements
in `world/maps/2373/2373_30_34.adt` and rebuilds the affected cell references.
Ship that tile with `world/2373/edplanter.m2` and `world/2373/edplanter00.skin`.
This copy of `ed3073165` omits collision; the eight existing rail vases keep
their original model. No server collision or navigation changes are needed.

The same pass also requires `world/2373/edbowlcol.m2` and `edbowlcol00.skin`
in the client patch. On the main deck, all 3,024 bowl vertices coincide
with the lit WMO surfaces to within 0.000003 yards. The two surfaces had
different lighting and competed for depth as the camera turned. The new
skin collapses the duplicate render triangles, keeping the M2 collision
and the WMO's cyan highlights and light pools. The four upper bowls still
use `ed2994771`. Check the main deck in game by orbiting a bowl near the
stairs. This is a baked-lighting test; no dynamic lights were added.

## Hanging banners

After the opacity pass run `python3 scripts/empyrean_banners.py resources`
with `resources-tool` and `ffmpeg` on PATH. The static export drew the pale
cloth again as an additive layer with the same UVs, losing the pattern in
the second UV set. The test version combines the silk, gold edges and two
pattern masks from `2906080.blp` into `world/wmo/2373/textures/edcloth.blp`.
Ship it with both M2 and `00.skin` files for `ed2844695` (eight short banners
under the deck) and `ed2974128` (two long banners on the outer arches).
Each uses one opaque fabric pass and a static curve pinned to the bracket.
Only the long version needs two-sided rendering. Collision remains unchanged.
These opacity changes affect client rendering only. Retest entry and reconnect
with the updated patch, including while both gates are up.

## Release deployment

The gitignored client tree is published to the shared launcher host with
`./scripts/sync_resources`. The server files are installed under both world
data destinations from `~/code/arenacraft-infra`: the live world reads
`~/arenacraft/data` and PTR reads `~/ptr/data` relative to the deploy user's
home. Copy the nine `data/maps/2373*.map` files, the four VMap tiles plus
`2373.vmtree`, the referenced collision `.vmo` files (including
`Edwindgate.m2.vmo`), and the seven `data/mmaps/2373*` files. Merge gate
display `19001` into the existing server `GameObjectModels.dtree` without
replacing display `19000` or any other entry. Do not regenerate the full
VMap/MMap set: only these Empyrean files are new.

Then build and deploy the image, restart PTR first (which also rebuilds the
shared launcher patches), and restart live. Both world migrations apply from
the image on startup.
