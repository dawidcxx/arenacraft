# Backporting future-expansion spell visuals to 3.3.5 — tools, pipeline, sources

Status: **research** (2026-11-29). For the short path, start with
[spell-backport-playbook.md](../spell-backport-playbook.md). This file is the
deep reference for the cases that actually need a new M2/model.

Goal: take a spell effect that only exists in Cata/MoP/WoD/Legion and make it play
on our 3.3.5 realm: (a) a client asset bundle the WotLK client can load,
(b) DBC rows wired so an ability actually uses it, shipped through
`src/dbc-overlay` + `patch-D` / `patch-R`.

---

## 0. Verdict

There is **no general-purpose end-to-end converter**, but this repo has a working
spell-visual pipeline: `scripts/m2_downport` for v264 models/skins plus the `.zon`
overlays and launcher for the DBC/client half. The wider ecosystem is:

| Stage | Tool | Quality |
|---|---|---|
| Get source assets | MPQ (MoP and older) / CASC (WoD+) extraction | mature |
| M2 layout downport | **`scripts/m2_downport`** (this repo) | v264 models + skins; lossy on multi-texture particles |
| M2 layout downport (fallback) | **MultiConverter** (Adspartan → callumhutchy/Tyrallis fork) | MD21 / `>= 0x8000` cases; lossy on particles |
| Particle / ribbon repair | **010 Editor** + templates, **Wallcraft M2 Workshop** | manual but capable |
| Texture paths | `TXID` → path fixer (needed for Legion+) | works |
| DBC wiring | **Stoneharry Spell Editor** / WDBX / our own `.zon` overlays | easy, no automation for *new* chains |
| Further converter work | **wowlib** (MIT) as the file layer | option for the unsupported cases |

The Java tool people remember is `jM2converter`/`jM2lib` (Koward, GPL-2). It is dead
(last working ~BfA 8.0), M2-layout only, and does not touch DBCs.

**The one real technical wall:** WotLK's particle record is 476 bytes with a single
texture id and 3 colour + 3 scale keys. Cata+ is 492 bytes with up to 3 texture
layers, per-particle colour/alpha/scale tracks and blend overrides. MultiConverter
*truncates* the 16-byte tail and keeps texture 0 only — this is why converted spell
effects look like "white clouds with wrong colours". Creature/doodad models survive
fine; spell effects are the worst case.

---

## 1. What the target actually is

### 1.1 Client files (WotLK M2 v264)

```
Spells\<Name>\<Name>.m2          v264 (MD20), skeleton inline
Spells\<Name>\<Name>00.skin      base render profile
Spells\<Name>\<Name>01.skin ...  LODs (modern _lod00_01.skin → rename to 01, 02, 03)
Spells\<Name>\*.blp              BLP2 textures
[optional] <Name>.anim           only long sequences; rare for spell effects
```

Notes:
- No `.skel` — the skeleton lives in the M2 root. Legion+ models must be merged back
  (MultiConverter does this automatically).
- `numSkinProfiles` at offset `0x8` must equal the number of skin files.
- Hard limit ~21845 vertices (16-bit index buffer); 4 submeshes per batch in WotLK skins.

### 1.2 DBC chain (verified against our `data/dbc`)

| Table | Fields | Purpose / key columns |
|---|---|---|
| `SpellVisualEffectName.dbc` | 7 | `0 ID, 1 Name, 2 FilePath ("Spells\\X.mdx"), 3 AreaSize, 4 Scale, ...` — the model path lives here |
| `SpellVisualKit.dbc` | 38 | effect slots: `3 Head, 4 Chest, 5 Base, 6 LeftHand, 7 RightHand, 8 Breath, 9/10 weapon, 11-13 Special, 14 World`, then Sound, Shake, CharProc[4], CharParamA-D[4], Flags |
| `SpellVisualKitModelAttach.dbc` | 10 | `0 ID, 1 KitID, 2 EffectNameID, 3 AttachmentID, 4-6 offset XYZ, 7-9 yaw/pitch/roll` |
| `SpellVisual.dbc` | 32 | precast/cast/impact/state/channel kits, missile model + path, area kits |
| `SpellVisualKitAreaModel.dbc` | 3 | rare; ground/AoE decal kits |
| `Spell.dbc` | — | fields **131–132** = `SpellVisual[0..1]` (`m_spellVisualID`) |

Real row for reference:
`SpellVisualEffectName 2 = "FireBolt Impact Chest" → Spells\FireBolt_ImpactDD_Med_Chest.mdx`

Flow for a new effect: new `SpellVisualEffectName` (path) → new `SpellVisualKit`
(pointing at that effect in some slot) → `SpellVisualKitModelAttach` (kit + effect +
attachment point + transform) → `SpellVisual` (kit in the right stage) → `Spell`
field 131/132.

**MoP and later DBC/DB2 rows cannot be copied over** — column layouts differ. Build
new rows by hand (that is what every guide does); only the *values* transfer.

---

## 2. Tool inventory

### 2.1 M2 model conversion

#### MultiConverter — **the main one**
- Fork history: Adspartan (original, 2017-2019) → MaxtorCoder (archived 2022-02-02)
  → **Tyrallis fork** with callumhutchy's work (last push 2022-03-14) — this is the
  one people actually use; `Skel.cs` (skel merge) is Callum Hutchinson's.
- Live: <https://github.com/Tyrallis/MultiConverter>
- Archived: <https://github.com/MaxtorCoder/MultiConverter>
- License: **none declared** (all rights reserved by default) — for internal use only.
- C# / .NET, **Windows GUI, drag & drop, no CLI**.
- Converts M2/WMO/ADT/WDT → 3.3.5. `ReadUInt(0x4) <= 264` → "already converted, skip".
- What it does for M2: strips `MD21` chunks back to a raw `MD20`, sets version 264,
  converts `TXID` FileDataIDs to real paths via `listfile.csv`, converts/renames
  `.skin`, merges `.skel` into the root, fixes attachments (drops ids ≥ 53),
  fixes camera + animations.
- **Source-level truth about particles** (`ModelConverter.cs`, class comment is
  literally `TODO : Take into account the ribbons, fix animation id, fix particles blend`):
  - Cata+ 492-byte particle record → truncated to 476 bytes (16-byte multitex tail
    removed),
  - `emitterType > 4` clamped to 4,
  - multi-texture packed id → **texture 0 only** (layers 2/3 dropped),
  - gravity flag 0x800000 → `FixGravity`,
  - ribbons: untouched.
- Pros: only maintained downporter; handles skel/inline pivot correctly; skin + LOD
  awareness; also does WMO/ADT.
- Cons: GUI-only (no scripting), unlicensed, no ribbon/blend work, particle colour
  and multi-texture degradation, requires `listfile.csv` next to the exe for TXID.
- Practical: treat output as a *starting point*, not a finished asset.

#### M2Mod 9.0.0
- <https://bitbucket.org/suncurio/m2mod/downloads/> (needs matching Blender plugin)
- M2 ⇄ M2i round-trip so you can edit mesh in Blender while keeping animations.
- Pros: the only sane way to reduce poly count / edit submeshes of animated models.
- Cons: **cannot edit animations**; a m2i→m2 pass can drop particle fidelity again;
  Legion `.skel` sometimes needs a rename to `<modelname>.skel` first.

#### Wallcraft M2 Workshop (010 Editor script)
- <https://github.com/Wall-core/M2Workshop> (2025)
- Parses *all* M2s, modifies any chunk/track: resize/rescale/rotate/retexture,
  opacity, **particles, ribbons, cameras**; `.anim` autoload; "basicScaling" mode
  rescales animations too.
- Supports vanilla/TBC/WotLK only (Cata+ offset tables stubbed).
- Pros: the best tool for fixing what MultiConverter broke.
- Cons: 010 Editor is paid, script is a compiled-ish 1sc blob, no CLI, no docs beyond README.

#### 010 Editor templates & scripts (free/community)
- Amaroth's pack, `relaxok/wow010` (`M2.bt`, full M2 struct incl. all eras),
  `CucFlavius/Zee-010-Templates` (`WorldOfWarcraft_M2_3.3.5.bt`).
- Inico's "Legion to Wotlk (or Wod) M2 Converter" and "WotLK to Cata/MoP/WoD Model
  Converter" — batch `.bat` wrappers around 010 scripts, `docs`/forum download only
  (wowmodding.net files 90 and 132), Windows only, need 010 in `%PATH%`.
- Pros: ground truth for field layouts; batchable.
- Cons: 010 required; the batch wrappers are legacy and Windows-bound.

#### jM2converter / jM2lib (the Java one)
- <https://github.com/WowDevs/jM2converter>, <https://github.com/Koward/jM2lib>
- GPL-2, Java CLI: `java -jar jm2converter.jar -in in.m2 -out out.m2 -cl`, `-f` for folders.
- Universal M2 version converter (vanilla↔LK↔Cata↔MoP↔Legion up to build 20810).
- Cons: abandoned (~2018, breaks on BfA 8.1 files), README admits "ribbons funky,
  colours may go weird", no `.skel` handling for Legion, no DBC work, GPL.

#### wowlib — best foundation for our own tool
- <https://github.com/skarndev/wowlib> · docs <https://skarndev.github.io/wowlib/>
- **MIT**, C++26 core with auto-generated **Python** (abi3, CPython ≥3.13) and C#
  bindings; `pip install wowlib-py`, `dotnet add package Wowlib`.
- Per-era M2/`.skin`/`.anim`/`.skel` read+write verified against real client corpora
  ("nightly exhaustive audit, ~3.4M files round-tripped"); M2 round-trip is *semantic*.
- Also does MPQ (StormLib) + CASC (CascLib) storage, BLP, ADT/WDT/WDL, ClientDB.
- ⚠️ `convert<to>()` exists but the header says only identity conversion is
  implemented ("convert_step … overloads go here as each adjacent-version pair's
  layout translation is implemented"). So: we get a bulletproof reader/writer and
  must write the era-translation ourselves (track timeline split/merge, skin
  embedding/extraction, particle record migration — exactly the comment).
- Requires gcc ≥16 for source builds (C++26 reflection); Python wheel avoids that.

#### pywowlib (older sibling of wowlib)
- <https://github.com/wowdev/pywowlib> · MIT
- M2/Skin/Anim/Skel WotLK…9.0 read/write; powers WoW Blender Studio.
- Useful but superseded; no conversion.

#### WoW Blender Studio
- <https://gitlab.com/skarnproject/blender-wow-studio>
- Blender addon for WMO/M2/ADT, targets 3.3.5 (7.3 unstable).
- README: "M2 exporting doesn't work for animated models and is also unstable for
  static models" — good for geometry authoring, not for retroports.

#### PyModelEditor
- Old (2011, Tigurius) WotLK M2 GUI editor: cameras, bones, particles, attachments,
  textures, UV/texture animations, resizer script. Download mirrored on wowmodding.net.
- Cons: 2011-era, editing models that have `.anim` can crash the client; needs Python 2.6.

#### wow.export
- <https://github.com/Kruithne/wow.export> · `kruithne.net/wow.export`
- Preview/export M2+WMO, glTF w/ armature, textures, and since 0.2.5 **legacy MPQ
  installations** (0.x–3.x) — so it can also read our 3.3.5 client for reference.
- Pros: cross-platform, best viewer, texture/manifest export.
- Cons: exports *modern* asset forms; no downport, no DBC.

### 2.2 DBC / DB2 authoring

| Tool | Use |
|---|---|
| **Stoneharry WoW-Spell-Editor** <https://github.com/stoneharry/WoW-Spell-Editor> | 3.3.5/2.4.3/1.12.1 spell DB editor; has a **Spell Visual tab** that copies a kit and creates new SpellVisual/Kit/EffectName rows automatically. Early-stage, some kit values not in the UI. |
| **WDBX Editor** | generic DBC editor for 3.3.5 — insert rows by hand. |
| **wago.tools** <https://wago.tools> | online DB2/DBC browser for *modern* builds → read MoP/Legion spell visual rows. Build list only goes back to ~2022. |
| **wow.tools.local** <https://github.com/Marlamin/wow.tools.local> | offline wow.tools; **needs a local client install**; older builds via wago.tools. |
| **our own** `src/dbc-overlay/zon/*.zon` + `ac dbc-overlay` | the shipping path (see §6). |

> ⚠️ The online **wow.tools was retired in May 2025**. Every 2021–2024 tutorial that
> says "open wow.tools, pick 9.1.5, export M2" is now stale.

### 2.3 Archives / textures

| Tool | Use |
|---|---|
| **MPQEditor / MPQKit** (Ladislav Zezula) | open/create MPQs; MoP and older; needed with the update chain (`wow-update-base-*.MPQ`, newest wins) |
| **CASCExplorer / CascView** (same author) | WoD+ local CASC stores |
| **listfile** `wowdev/wow-listfile` releases | FileDataID → path map; mandatory for Legion+ (`TXID`) |
| **BLPConverter / BLPLab / Photoshop BLP plugin** | PNG ⇄ BLP2 |
| **TXID fixer** (010 script, MultiConverter 3.6 built-in, various `.bat`s) | rewrite FileDataIDs to path strings for pre-8.1 consumers |

---

## 3. Source clients

| Build | Storage | Size | Link | Verified |
|---|---|---|---|---|
| **MoP 5.4.8 (18414)** | MPQ | **24.93 GB** (23.41 GB of MPQs) | torrent `https://devil.tauri.hu/~kimbatt/wow_548_full.torrent` · magnet `magnet:?xt=urn:btih:B960632C27D492BB3F6570849F6CD02493656C0C&dn=World%20of%20Warcraft%205.4.8` | 2026-11-29: HTTP 200, parsed — 160 files, `Data/` 24.86 GB, build 5.4.8, Tauri (EU MoP realm) |
| MoP 5.4.8 enUS | MPQ | 22.6 GB | wowdl.net → Mists of Pandaria | aggregator; fetch flaky |
| Cata 4.3.4 (15595) | MPQ | 16.2 GB | `https://ftp.rogwow.com/WoW_4.3.4/RoGWoW_Cata_4.3.4__FULL.tar` | open HTTP index, no torrent/login |
| **Legion 7.3.5 (26972)** | CASC | **73.97 GB** | `https://archive.org/details/lrdpsychochains-legion-7.3.5.26972-client` | 2026-11-29: read `.build.info` over HTTP — version `7.3.5.26972`, build key `3b0517b5…`, cdn key `da4896ce…`, EU+US; 3387 files, MD5s published |
| Legion 7.3.5 zip | CASC-in-zip | 47.60 GB | `https://www.dragonwar.fr/download/Legion7.3.5.zip.torrent` | 2026-11-29: HTTP 200, parsed — single `Legion7.3.5.zip`, build 26972, multilingual |

Facts that matter:

1. **MPQ ends at MoP.** WoD (6.0) switched to CASC. So MoP is the last client where you
   can grab just the archives that hold `Spells\` (`Data/model.MPQ`,
   `Data/expansion2.MPQ`, `Data/wow-update-base-*.MPQ`); everything from WoD on is one
   opaque hash-addressed store.
2. **Blizzard's CDN no longer serves 7.3.5.** Config fetch for cdn key
   `da4896ce…` returns 404 (akamai) / 403 (level3). So there is no "download only what
   you need from Blizzard" route for Legion anymore.
3. **Legion partial download trick (unverified):** the archive.org item exposes every
   file separately, and the index is tiny — `Data/indices/*` (1233 files, 0.74 GB) +
   `Data/data/*.idx` + root files (0.11 GB) ≈ **0.85 GB**. With the index, CascLib can
   resolve FileDataID → encoding → (archive, offset), after which you can pull only the
   `data.NNN` chunk(s) that hold your M2/skins/BLPs (or HTTP-Range just those blocks).
   Needs a client that tolerates a partial store — verify before relying on it.

MoP torrent file index map (for `aria2c --select-file`): MPQs are indices
`11-13` (`art/base-Win/alternate`) and `50-103` (locale + main + update chain).
Everything else is exes, dlls, addons and `Data/Interface/Cinematics/*.avi` (~1.4 GB).

---

## 4. Recommended pipelines

### 4.1 MVP on MoP (start here)

```
1. Extract from MPQ       MPQEditor (or StormLib + listfile) → Data/model.MPQ, expansion2.MPQ,
                          wow-update-base-*.MPQ; search for "spells\\<name>"
2. Structural downport    bun scripts/m2_downport <in.m2> <out.m2> <in.skin> <out.skin>
                          (once per LOD). Rewrites version/global_flags, particles,
                          skin layout, batches and textureCoordCombos. Fall back to
                          MultiConverter only for MD21 or post-3.3.5 batch shaders.
3. LOD fix                rename <name>_lod00_0N.skin → <name>0N.skin, set numSkinProfiles
4. Particle repair        010 + Wallcraft M2 Workshop: restore texture layers, blend,
                          colour/scale keys, emitter velocity; fix ribbons by hand
5. Textures               BLP2 as-is (MoP BLP2 loads in 3.3.5); else BLPLab re-encode
6. Wire DBC               new rows in our .zon overlays (see §6)
7. Ship                   resources/Spells/... → patch-R ; DBCs → patch-D
```

### 4.2 Legion later
Same, plus mandatory extras: community **listfile** for `TXID`, **M2Mod 9** round-trip
(`.skel` rename quirk), and expect more particle loss (multi-texture everywhere).

### 4.3 In-repo converter (`scripts/m2_downport`)

Implemented in TypeScript on plain `Uint8Array` (no wowlib dependency):

- v272→v264 `version` and `global_flags` (masked to v264's bits 0..4);
- 492→476 particle records with the insert-padding trick, emitter-type clamp and
  multi-texture id folding;
- skin rebuild (0x30 header, five data blocks, `boneCountMax`) and a
  MultiConverter-style batch rewrite (shader id 0, `textureCoordComboIndex`
  pointed at a `textureCoordCombos` table appended to the M2).

Validated byte-for-byte against MultiConverter on the Leap of Faith model and
against `SPELLS\Kologarn_Arm_FadeIn.M2` (ships in both clients). Still out of
scope: MD21 `.skel` merge, post-3.3.5 shader ids (`>= 0x8000`), texture-combiner
blend overrides, multi-texture particles/ribbons and geoset remapping.

---

## 5. Failure modes checklist

| Symptom in game | Cause |
|---|---|
| Effect is white / untextured | missing `.blp` in the patch, or `TXID` not converted |
| Effect invisible | particle `emitterType`/flags invalid after downport; or M2 version byte not 264 |
| Wrong colours | Cata+ per-particle colour tracks not folded into the 3 WotLK keys |
| Only one texture layer | expected — WotLK has no multi-texture particles (Word/Inico workaround: pre-composite in Photoshop + tiles) |
| Ribbons missing/exploding | never converted by MultiConverter — needs manual 010 work |
| Crash on load | `.skel` left in root, `numSkinProfiles` mismatch, >21845 verts, Cata+ skin header left in place, batches pointing at a missing `textureCoordCombos` entry, or a bad offset after manual hex edit |
| Spell casts but nothing shows | DBC chain incomplete (kit → effect name → attach) or `SpellVisualID` not set on the spell |
| Works on server, not client | DBC only applied to `data/dbc`, not shipped in `patch-D` |
| Fly/swim animations swapped | WotLK merged them; newer models split them — fix sequence ids by hand |

---

## 6. Integration with this repo

- **Models/textures** → `resources/Spells/...` (exact client path, `\` at pack time).
  Everything under `AC_RESOURCES_DIR` is packed into `patch-R` — **no whitelist**.
- **DBCs** → `src/dbc-overlay/zon/<Table>.zon` (one file per table, positional cells,
  new rows are appended zero-filled), applied by `ac dbc-overlay data/dbc`.
- **Client delivery** → add each DBC to `dbc_files` in `src/launcher-server/patches.zig`
  so it lands in `patch-D.mpq`; restart `ac worldserver` + `ac launcher-server`.
- `SpellVisual.dbc` is already partially read by the core (`SpellVisualEntry`,
  fields 131–132 only); the client needs `SpellVisual`, `SpellVisualKit`,
  `SpellVisualKitModelAttach`, `SpellVisualEffectName`.
- Cost note: `Spell.dbc` is ~47 MB uncompressed — only whitelist it when an overlay
  really changes it (e.g. setting `SpellVisual[0]` for a new spell). Setting the
  visual via `spell_dbc`/SQL is not an option — client must see the DBC.
- Test on PTR before promoting live. Client assets are shared by both realms.

---

## 7. Answers after the first end-to-end (2026-11-29)

Done, in-repo: Smoke Bomb (91000), Stampeding Roar (91002) and Leap of
Faith (91003) are wired end to end — see
[client-spell-porting](../client-spell-porting.md#custom-spell-models-backported-visuals)
and the tool `scripts/m2_downport`. Everything below is verified, not inferred:

1. **Smoke Bomb exists in MoP 5.4.8.** Spell 76577 "Smoke Bomb". The visual chain is
   `SpellVisualEffectName 7666/7671` ("Smoke Bomb (Rogue)" / "Smoke Bomb State") ->
   `spells\rogue_smokebomb_01.mdx`; kits 16849/16861 carry it in their **World** slot.
   Files live in `Data/model.MPQ`: `SPELLS\Rogue_Smokebomb_01.M2` (7312 B) plus a
   64-byte `...0100.skin`, and no `.anim` files.
2. **v264 and v272 headers are the same layout.** Both have `M2Array<char> name` at
   0x08 and `num_skin_profiles` at 0x44, and both are 0x130 bytes long. Only `version`
   (0x04) and a few `global_flags` bits (0x10; MoP sets 0x80 on everything) differ.
   The MoP re-ship of `SPELLS\Kologarn_Arm_FadeIn.M2` (same model as 3.3.5) proves it.
3. **Particle conversion is exact, and cheap.** Cata+ records are 492 bytes vs 476.
   MultiConverter's trick (from `ModelConverter.cs`): insert `16 * count` bytes after
   the particle array, then cut the 16-byte multi-texture tail off each record, so
   nothing else in the file moves and no other offsets need patching. Validated by
   downporting the MoP Kologarn model and diffing against Blizzard's 3.3.5 file: every
   u32 is identical or shifted by the inserted padding.
4. **Kit slots hold `SpellVisualEffectName` ids**, not attach ids (checked against
   3.3.5: 7176 slot values resolve as effect names, 1301 coincidentally collide with
   attach ids). Attach rows only supply transforms for unit-bound models.
5. **Spell visual stages that actually persist:** `StateKit` on a self-buff, with the
   model in the kit's `BaseEffect` slot (Ice Block / Divine Shield / Anti-Magic Shell
   pattern) follows the aura carrier. A ground-anchored AoE must instead use
   `SPELL_EFFECT_PERSISTENT_AREA_AURA` and put the model in the
   `SpellVisual.PersistentAreaKit`, with the model in the kit's `WorldEffect` slot —
   exactly Flare (visual 10387 -> kit 6489 -> effect 3021 "Flare Ground State").
   The effect's implicit target decides where the DynamicObject spawns:
   `TARGET_DEST_DEST` (28) is a clicked location, `TARGET_DEST_CASTER` (18) is the
   caster's feet at cast time. Smoke Bomb uses 18, so it spawns on the rogue and
   then stays fixed; the old caster-anchored 91001 anchor is dormant.
6. **Empty skins are normal for particle-only models.** Stock 3.3.5 particle-only
   models ship a 48-byte all-zero `SKIN` with `0x15` in the last header word; some
   are even 0 bytes. A downported emitter needs no skin translation; geometry
   skins are rebuilt (point 8).
7. **The MoP Stampeding Roar model is not particle-only.** `Druid_Stampeding_Roar_01.m2`
   has 4 emitters *and* a 33-vertex / 60-triangle / 6-submesh mesh (848-byte `SKIN`
   with 6 batches). This backport predates geometry-skin support, so 91002 uses
   stock 3.3.5 visuals instead: Challenging Roar's cast kit 812 (BattleRoar),
   Savage Roar's roar burst (`SpellVisualEffectName` 4729,
   `spells\endlessrage_impact_head.mdx`) as the impact kit, and Sprint/Dash's
   `Spells\Sprint_Impact_Chest.mdx` (effect 1184) as the buff `StateKit` trail.
8. **Geometry skins are convertible (Leap of Faith).** MoP 73325's
   visual 18409 uses `SpellVisualEffectName` 7903 ->
   `spells\priest_leapoffate_impact_02.mdx`: 307 vertices / 410 triangles / 31
   bones plus 6 particle emitters (the separate `priest_leapoffate_impact_01.mdx`
   is 94 vertices / 162 triangles and is not used by visual 18409). The v264 and
   v272 `.skin` blocks are identical except for the header size (0x40 Cata+ vs
   0x30 WotLK) and the Cata+ shadow-batch array; `scripts/m2_downport` drops the
   shadow batches, rebuilds the header, 16-byte-aligns the five data blocks and
   recomputes `boneCountMax` (21/53/64/256), so the real MoP wings/feathers model
   ships for 91003. The batches also need rewriting for 3.3.5: shader id 0 on
   disk (the runtime derives it), `textureCoordComboIndex` pointing into a
   `textureCoordCombos` table generated from the skin and appended to the M2 (an
   empty table is an out-of-bounds read), and `global_flags` masked to v264's
   bits 0..4. Post-3.3.5 batch shader ids (`>= 0x8000`) are still refused.
   Missing 3.3.5 textures `STARBURST_BLUE.BLP` and `FEATHER_04.BLP` ship in
   `patch-R`; `T_VFX_RING_AURA.BLP`, `VALKIERWINGWHITE.BLP` and
   `BLESSINGOFPROTECTION.BLP` are stock. MoP's 10724 cast sound is the same
   SoundEntries id in 3.3.5; its dedicated 22713 impact sound is not.
9. **Legion Smoke Bomb is particle-only; scale it in the DBC, not the M2.** Its
   M2 has no vertices (empty 48-byte skin); the cloud is nine emitters, the
   largest throwing particles 33.3 units/s for 1.8 s (~60 units). Native
   bounding radius is ~95, and the ground range ring
   (`Rogue_Smokebomb_Project.m2`) is a flat 44-unit quad with
   `WhiteRingNoise128.blp`. Both are meant to be shrunk by
   `SpellVisualEffectName.Scale`: Flare's ground state uses 1.5x on a ~10-unit
   model. Smoke Bomb now ships native with `Scale=0.15` (~14 radius, ~9-unit
   particle throw). The ring is not a missile (`HasMissile` stays 0): it gets
   its own visual-only DynamicObject (spells 91011/91012, `SpellVisual`
   17003/17004, kits 17003/17004, `WorldEffect=17001/17002` at `Scale=0.36`
   ~= 8 yd radius). `Spell::EffectPersistentAA` creates that ring dynobj at the
   same position and for the same duration as the cloud, with no aura, so the
   client keeps the ring for the whole 6 sec; the cloud kit itself has no ring.
   The cast kit is sound-only (kit 17006, SoundEntries 19000 — the six MoP
   `SPELL_RO_Smokebomb_Persistant_*` impact takes, shipped under
   `resources/Sound/Spells`); the cloud stays on kit 6360. Keep the models native
   and tune those
   fields — do not bake scale into the M2. The earlier "DBC scale does not work" conclusion was a stale `patch-D`
   during the test plus an unscaled 44-unit quad; that quad, not the cloud,
   was what covered the screen.

10. **WotLK has no hostile/friendly `SpellVisual` slot.** `SpellVisual[1]` is not
   "what enemies see". Scanning 3.3.5 `Spell.dbc`, only three spells differ between
   the two slots: Sire's Suicide (normal vs green-blood impact) and Underwater
   Blood (red vs green fog), plus our custom spell; all glyphs duplicate `[0]`
   into `[1]`. The second slot is the green-blood/creature-type alternate, so a
   player rogue always renders `[0]`. To show enemies a different Smoke Bomb
   cloud, the core substitutes `DYNAMICOBJECT_SPELLID` per viewer in
   `DynamicObject::GetUInt32ValueForUpdate`: hostile players receive visual-only
   spell 91001 (hostile `SpellVisual` 17000), while the server's aura and
   targeting logic keep the real spell 91000. The range-ring dynobj uses the
   same override (91011 -> 91012). This is a per-recipient update-block value,
   not duplicate cloud/aura objects.

11. **Back-attached models need `SpellVisualKitModelAttach` (Archangel).** MoP
   81700's visual 17270 keeps `priest_archangel_impact_01.mdx` (500 vertices /
   324 triangles / 8 bones + 4 emitters) on the back through attach row 7670
   (kit 18381 -> effect 8169, attachment 12), not a kit slot. 3.3.5 has no back
   slot, so the fix is the attach table: custom effect name 6370 (6366 is the
   stock "Impact Dark" effect), kit 6366, attach row 6366 (kit 6366, effect
   6370, attachment 12), state kit 6366,
   `SpellVisual` 6366, `Spell` 91010. `scripts/m2_downport` handles the
   geometry skin; only `SPELLS\GLOW_256.BLP` is missing from 3.3.5. The table
   must also be added to `dbc_files` in `patches.zig` or the client never sees
   the row.

Still open:

1. Which other spells to port (list first, then batch by shared model).
2. Verify the Legion index-only (0.85 GB) partial-CASC read before committing to 74 GB.
3. The in-repo tool does not cover: chunked Legion+ (`MD21`/`.skel`), post-3.3.5
   batch shader ids (`>= 0x8000`), texture-combiner blend overrides, geoset
   remapping, multi-texture particles (flags 0x10000000) or ribbons. Those still
   need MultiConverter/M2Mod/manual 010 work.
4. Smoke Bomb's final in-game `Scale` (0.15) is settled; the model ships native.
   Its emitters use `T_VFX_FLARE05_A`, `T_VFX_FREEZE_C`, `T_VFX_FLAR_BLUR_64`
   and `FIRE05`; only `FIRE05.BLP` is missing from 3.3.5 and is shipped in
   `patch-R`.

### Extraction tooling used

No MPQ tool was installed. `nixpkgs#stormlib` only ships the library, so the archives
were read with a ~90-line C CLI (`SFileOpenArchive` + `SFileFindFirstFile` +
`SFileReadFile`) linked against `/nix/store/...-stormlib-9.30/lib/libstorm.so`, built
with `nix shell nixpkgs#gcc`. Notes:

- MoP archives still answer hash lookups for names missing from `(listfile)` — e.g.
  `DBFilesClient\Spell.dbc` is in `Data/enUS/locale-enUS.MPQ`, not `misc.MPQ` where the
  other `DBFilesClient` tables live, and does not appear in any listfile dump.
- The 5.4.8 DBCs are still plain `WDBC`, but the 5.x split applies: `Spell.dbc` has 25
  fields (effects/aura live in `SpellEffect.dbc`), and `SpellVisual`/`SpellVisualKit`/
  `SpellVisualEffectName` gained one field (inserted at index 1 / 3 / 3), so 3.3.5
  column N maps to MoP column N+1 from that point on.
- `update-base` MPQs override `misc.MPQ` and ship `.db2` variants of the visual tables;
  read the `.dbc` in `misc.MPQ` only if you cannot parse WDB2.

### Retail 12.x CASC state-aura downport (Combustion, 2026-12-26)

The same MD21/chunked route works for modern retail spell models read by
FileDataID from the local CASC, without unpacking the full ~190 GB client:
`SpellXSpellVisual` -> `SpellVisual` -> `SpellVisualEvent`/kit ->
`SpellVisualKitEffect` -> `SpellVisualKitModelAttach` ->
`SpellVisualEffectName` -> model/skin/texture FileDataIDs. Retail Combustion's
state model (`CFX_Mage_Combustion_State`) was a simple 4-vertex cylindrical
billboard plus two emitters, so it downported directly: MD20 v274 -> v264,
492 -> 476 particle records with the insert-padding trick, packed multi-texture
ids folded to layer 0, Cata blend 7 -> WotLK blend 4, `multiTexScale` bytes at
`0x2c/0x2d` reset to `particleType`/`headOrTail`, `zSource` placeholder `255`
reset to `0`, SKIN 0x40 -> 0x30 with `textureCoordCombos`, and all five BLP2
textures kept. It now runs as `SpellVisual 17013`'s `StateKit` (`19992` ->
`19991` -> `spells\\ac_combustion_state.mdx`) while preserving stock on-use
kits `60/61/448`. See
[spell-backport-tips.md](../spell-backport-tips.md).

## 8. Link appendix

**Converters / editors**
- MultiConverter (live fork, skel + particles): https://github.com/Tyrallis/MultiConverter
- MultiConverter (archived upstream): https://github.com/MaxtorCoder/MultiConverter
- jM2converter (Java, GPL-2): https://github.com/WowDevs/jM2converter
- jM2lib: https://github.com/Koward/jM2lib
- wowlib (MIT, C++/Python/C#): https://github.com/skarndev/wowlib
- pywowlib (MIT): https://github.com/wowdev/pywowlib
- Wallcraft M2 Workshop (010): https://github.com/Wall-core/M2Workshop
- 010 M2 template (all eras): https://github.com/relaxok/wow010
- 010 M2 3.3.5 template: https://github.com/CucFlavius/Zee-010-Templates
- WoW Blender Studio: https://gitlab.com/skarnproject/blender-wow-studio
- M2Mod downloads: https://bitbucket.org/suncurio/m2mod/downloads/
- wow.export: https://github.com/Kruithne/wow.export

**DBC / data**
- Stoneharry Spell Editor: https://github.com/stoneharry/WoW-Spell-Editor
- wago.tools: https://wago.tools
- wow.tools.local: https://github.com/Marlamin/wow.tools.local
- listfile: https://github.com/wowdev/wow-listfile/releases
- wowdev M2 docs: https://wowdev.wiki/M2
- SpellVisualKit 3.3.5 fields: https://wotlkdev.github.io/wiki/dbc/SpellVisualKit

**Clients**
- MoP 5.4.8 torrent (Tauri): https://devil.tauri.hu/~kimbatt/wow_548_full.torrent
- MoP 5.4.8 mirror index: https://wowdl.net/wow/mists-of-pandaria
- Cata 4.3.4 (HTTP): https://ftp.rogwow.com/WoW_4.3.4/
- Legion 7.3.5 (archive.org): https://archive.org/details/lrdpsychochains-legion-7.3.5.26972-client
- Legion 7.3.5 (DragonWar torrent): https://www.dragonwar.fr/download/Legion7.3.5.zip.torrent

**Threads worth keeping**
- Shadowlands→WotLK incl. skels (callumhutchy): https://www.wowmodding.net/topic/1576-shadowlands-m2-to-wotlk-335-including-skels/
- Retroport spell visuals (why it is hand work): https://www.wowmodding.net/topic/1244-need-help-advice-retroporting-spell-visual-effects/
- Modern retroporting tools round-up (2025): https://www.wowmodding.net/topic/1629-modern-retroporting-tools/
- Wings walkthrough (full DBC + MPQ flow): https://www.wowmodding.net/topic/1572-retroport-to-wotlk-wings/
