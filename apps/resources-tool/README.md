# resources-tool

A standalone CLI for inspecting and creating game resource archives and querying
WoW 3.3.5 client databases. In the interactive `nix develop` shell, run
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

## Code layout

`src/cli/` contains the parser and dispatch. `src/lib/` contains archive
creation, enumeration, and DBC queries, including the native archive adapters. `src/util/tree.zig`
collects distinct visible path components and renders them, and `src/test/`
exercises archive and DBC flows with fixtures on disk.

Listing opens one input at a time and visits one borrowed filename at a time.
Depth limits retained metadata, not the native libraries' flat index scans.
The tool never extracts or buffers archive payloads; the libraries still read
the indices, manifests and listfiles they need for enumeration.
