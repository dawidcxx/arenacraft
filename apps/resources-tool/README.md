# resources-tool

A standalone CLI for inspecting and creating game resource archives, querying
WoW 3.3.5 client databases, and inspecting or downporting client models. In the interactive `nix develop` shell, run
`resources-tool --help` from anywhere in the checkout. The shell function runs
Zig from `apps/resources-tool` without changing your shell's directory. File
arguments are relative to `apps/resources-tool`; use absolute paths for files
elsewhere. You can also invoke the build directly:

```sh
cd apps/resources-tool
zig build run-resources-tool -- --help
zig build run-resources-tool -- list-files --depth=2 patch-A.mpq patch-B.mpq
zig build run-resources-tool -- list-files --json patch-A.mpq '/games/World of Warcraft'
zig build run-resources-tool -- create --format=mpq bundle.mpq ./assets
zig build run-resources-tool -- create --format=casc local-storage ./assets
```

`zig build` installs `zig-out/bin/resources-tool`. The build always uses
`ReleaseSafe` and fetches the pinned StormLib and CascLib sources on the first
build. The root Nix shell provides zlib and PCRE2. `zig build test` runs the tests.

## What `list-files` shows

Pass MPQs as individual files. For CASC, pass the local installation directory
containing `.build.info` (or `.build.db` for older games), or pass that metadata
file itself, not an individual `data.000` segment. A single invocation can mix
formats. Both libraries report the names they know; archives without full
filename metadata can have synthetic names instead of their original paths.

The root is level zero: `--depth=0` shows only the root (`[]` in JSON),
`--depth=1` shows its immediate children, and omitting the option shows all
levels. Paths merge case-insensitively for ASCII letters, treating `/` and `\`
as separators. The first spelling wins. This is a union of names, **not** a
simulation of MPQ patch priority or deletions.

JSON is a sorted array of nodes. Files carry `"file":true`; directories carry
`"children":[...]`, empty at the depth limit. A path that is a file in one input
and a directory in another carries both. Names are strings, or byte arrays for
legacy names that aren't valid UTF-8.

## Extracting files

`extract` copies one named file out of an MPQ or a CASC local storage directory,
which is enough to pull a client asset out before converting or shipping it:

```sh
resources-tool extract /games/World\ of\ Warcraft/Data/interface.MPQ \
  'Interface\Icons\Achievement_BG_killingblow_berserker.blp' /tmp/icon.blp
```

The path inside the archive is resolved by name; forward slashes are also
accepted as separators. `OUTPUT` must not exist. Use `list-files` to find the
archive that contains a path.

## Creating archives

`create --format=mpq|casc OUTPUT SOURCE_DIR` recursively archives regular files
with paths relative to `SOURCE_DIR`. Symlinks and empty directories are skipped.
The output's parent must exist, and `create` never overwrites an existing output.
Both writers stream file contents. MPQ uses StormLib's MPQ v2 format, which
supports archives larger than 4 GiB but limits individual files to less than
4 GiB. The CASC writer creates a self-contained local storage readable by
CascLib, not a Blizzard CDN or client installation. CASC paths must be ASCII
and at most 259 bytes, without `|`, `:` or line breaks. Each CASC file must fit
with its headers in a 1 GiB segment.

## Querying DBCs

```sh
resources-tool dbc-dump Spell --id 5209 -f 71-73,80-82:i32,136:str
resources-tool dbc-dump Spell --search "Roar" -f 131,133 --limit 3 --json
resources-tool dbc-dump Spell --regex '^(Roar|Growl)' -f 131,133 --limit 3 --json
resources-tool dbc-dump Spell --has-flag 5:0x00080000 -n 136 -f 71-73 --limit 5
resources-tool dbc-dump Spell --overlay --id 63848 -f 80,170 --json
resources-tool dbc-dump Spell --id 63848 --diff /tmp/stage/dbc/Spell.dbc
resources-tool dbc-dump Spell --id 5209 --new-id 91999 --zon-through 170
resources-tool dbc-dump SpellVisualEffectName --overlay --max-id
resources-tool dbc-dump /tmp/stage/dbc/SpellVisualEffectName.dbc --max-id
```

`dbc-dump` is read-only. Bare names resolve under `data/dbc`, or under
`src/dbc-overlay/zon` with `--overlay`; explicit WDBC and `.zon` paths also work.
Overlays show authored values without applying them to a base file; missing
cells are `null` in JSON. The WDBC reader has no named schema: supply zero-based
field indices and optional `u32`, `i32`, `f32`, or `str` types. Unqualified
binary fields are `u32`. `--id` accepts comma-separated IDs, `-i` changes the
lookup field, and repeated `--has-flag` filters must all match.

Use `--search` for a literal substring or `--regex` for a PCRE2 pattern, not
both. Regex search is ASCII case-insensitive by default and matches anywhere
unless anchored with `^` or `$`. Both options search the name field; use
`--name-field N` if the table has no known name column.

Row queries emit at most ten matches by default, with only the ID and any
requested fields or name. For JSON, read `rows` and `next_cursor`; in text
mode, a continuation appears as `# next_cursor: N`. Pass `--cursor N` with
the same file and filters to resume. The cursor is a zero-based physical row
index, not an ID; discard it if the file changes. `next_cursor: null` (or no
text continuation) means there are no more matches. WDBC scans seek to the
cursor and read records in blocks and strings on demand. A sparse filter can
still scan to the end of the file to find the next match. ZON overlays are
parsed in memory.

`--diff` and `--zon-through` are separate single-ID modes, not paged queries.
The Spell compatibility helpers recognize the 234-field 3.3.5 layout to find
localized strings when diffing or generating a ZON prefix. `--zon-through`
writes only to stdout; see the [spell playbook](../../ai-doc/spell-backport-playbook.md)
for how to apply the result.

## Inspecting and converting assets

```sh
resources-tool formats --type m2 --to wotlk
resources-tool deps /tmp/assets/Example.m2 --json
resources-tool deps --expansion legion /tmp/assets/Chunked.m2
resources-tool inspect /tmp/assets/Example.m2
resources-tool inspect /tmp/assets/Example.m2 --section particles --limit 5 --json
resources-tool convert --from mop --to wotlk /tmp/assets/Example.m2 \
  --skin /tmp/assets/Example00.skin --output /tmp/converted/Example.m2
resources-tool convert --from mop --to wotlk /tmp/assets/Example00.skin \
  -o /tmp/converted/Example00.skin
resources-tool blp-to-png /tmp/assets/Icon.blp -o /tmp/converted/Icon.png
resources-tool blp-to-png /tmp/assets/Icon.blp --mip 2 -o /tmp/converted/Icon-mip2.png
resources-tool png-to-blp /tmp/converted/Icon.png -o /tmp/assets/Icon.blp
resources-tool png-to-blp /tmp/converted/Icon.png --format=blp1 --no-mips \
  -o /tmp/assets/Icon-b1.blp
```

`deps` reads only the named M2, not its companions. It lists direct references
as `stored_path`, `inferred_path`, or `file_id`. Inferred paths are filenames
relative to the source model, not claims that those files exist. The parser
recognizes legacy skin, texture, animation, physics, and particle-model
references, and known file-ID chunks in chunked models. It does not resolve
IDs through a listfile, follow references recursively, or interpret unknown chunks.

Use `-e` / `--expansion` to force `wotlk`, `cata`, `mop`, or `legion`. By
default `deps` selects the parser from the header (`MD20` v264 is Wrath,
v265-271 is Cata, and v272 defaults to MoP) and otherwise tries the Legion
parser. That parser accepts `MD20` or `MD21`-wrapped model data v272-274.
An incompatible or malformed file returns a nonzero exit status. The selected
parser is not proof of the asset's exact source build.

`convert` writes one file per invocation. The M2 route takes Cata/MoP `MD20` v265-272
to Wrath `MD20` v264 (`wotlk` means 3.3.5a build 12340). It can also copy an
already-v264 asset. `--from` checks compatibility with what the header says;
omit it to select by file layout. Cata and MoP share supported layouts, so
the tool does not infer a precise source client build from the file. The
supported exact builds are `4.3.4.15595`, `5.4.8.18414`, and `3.3.5a.12340`.

Conversion never discovers companions. For a downport with one declared skin,
pass the original skin with `--skin` to convert the model. To convert a skin,
select its layout with `--from`, or pass `--model` to infer the layout from the
original model. Both conversions use the same texture-coordinate lookup order.
A model without a skin can be converted by itself. The downport
rejects multiple declared skin profiles, chunked Legion+ M2s, and unsupported
skin shaders. It does not copy textures or external animations. The parent of
`-o` / `--output` must already exist, and files are never overwritten. `--dry-run`
validates inputs and checks the destination without writing. The conversion
can be lossy; the Bun `scripts/m2_downport` command remains available.

`blp-to-png` decodes BLP1 and BLP2 textures and writes RGBA8 PNG. It supports
palettized content with 0/1/4/8-bit alpha, DXT1/DXT3/DXT5, and uncompressed
BGRA. Mip 0 is written by default; `--mip N` selects another stored level.
JPEG-content BLPs are rejected because 3.3.5 textures do not use them.

`png-to-blp` writes a palettized BLP2 by default, or BLP1 with `--format=blp1`.
The encoder quantises to a 256-entry palette and writes 8-bit alpha when any
pixel is transparent. It generates a full mip chain unless `--no-mips` is
given. PNG input can be grayscale, palette, RGB, or RGBA at 1-16 bits per
sample; interlaced PNG is not supported. Output is written whole and never
overwrites an existing file, matching `convert`; the parent of `-o` must exist.

`inspect` defaults to a summary of the original layout and counts, including
the number of declared skins. Select `bones`, `animations`, `particles`, or `textures` with
`--section` to see parsed fields. Pages default to ten records (maximum 1000).
Pass `--cursor N` with the same model and section to continue.
`inspect --json` returns either the summary or `{section, rows, next_cursor}`;
`convert --json` reports the selected route, input, any context, output, and limitations;
`formats --json` lists the available routes. JSON command failures return an
error object and a nonzero exit status; argument errors print usage to stderr.

## Code layout

`src/cli/` contains the parser and dispatch. `src/lib/` contains archive
creation, enumeration, and DBC queries, including the native archive adapters.
Asset readers live in `src/lib/assets/<type>/`; conversion rules live in
`src/lib/convert/<target expansion>/<type>/`. Image (PNG/BLP) codec and
conversion code lives in `src/lib/images/`. The route table also backs
`formats`. `src/util/tree.zig` renders archive paths, and `src/test/` exercises
archive, DBC, model, and image flows with generated fixtures on disk.

Listing opens one input at a time and visits one borrowed filename at a time.
Depth limits retained metadata, not the native libraries' flat index scans.
Listing never extracts or buffers archive payloads; the libraries still read
the indices, manifests and listfiles they need for enumeration. Model commands
read the loose file and any explicitly supplied conversion context into memory.
