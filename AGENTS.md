# AGENTS.md

Arenacraft: invite-only WoW 3.3.5 arena private server. C++23 core forked from
AzerothCore, now fully ours — we do NOT rebase against Trinity/AzerothCore
anymore. Modify the core directly; don't build plugin/module abstractions or
preserve upstream compatibility.

Gameplay loop: player logs in at level 80, gears up via vendors (gear templates
planned), plays arena. Custom gameplay is plain core code in `src/game/`, not a
script/plugin layer.

**Strong preference: patch the core directly.** Do NOT put custom behavior in a
plugin/module layer, a separate patch file, or a "wrapper" namespace built to
keep our code out of the core. When a core function needs to behave differently
for us, edit that core function in place (inline the arenacraft-specific bit,
guarded as needed). Reach for the script registry only when the core already
exposes the right hook; otherwise change the core. This fork is ours — there is
no upstream to protect.

**Static C++ over SQL/DB data.** Server behavior the user dictates (arena
rotation, disabled features, balance tweaks, ...) belongs in C++ as a static
change — hardcode or inline it in the core, even if it feels crude. Do NOT
implement such rules as SQL migrations, `disables`/`battleground_template` rows,
or other DB/config content. `data/sql` is for schema and upstream content
parity only; new migrations are for real content fixes, not gameplay rules.
If a DB table mechanism exists for something (e.g. `DisableMgr`), ignore it and
patch the code path instead when the rule is ours.

## Build & run

- `nix develop` (or direnv) for the toolchain: zig 0.17.1, clang-tools, bun,
  mysql84, ... (`build.zig.zon` requires it; keep `flake.nix` and the
  `Dockerfile` `ZIG_VERSION` in sync when bumping).
- `zig build ac` — debug. `-Doptimize=ReleaseFast ac` for actual play.
- The source revision is generated into `revision.h` at configure time from git
  or, outside a checkout (Docker), from `-Dgit-commit`/`-Dgit-branch`/
  `-Dgit-date`. Prefer the `-D` options over `GIT_COMMIT`/`GIT_BRANCH`/
  `GIT_DATE`: `-D` is part of zig's configure cache key, env is not. It is
  exposed via `GitRevision`, `--version`, the startup banner and `.server info`.
- `zig build` re-runs the configure script on every invocation (it scans `src/`
  and reads the revision, which zig's configure cache cannot see).
  `-Dpure-configure` opts into the cache by registering those inputs as
  dependencies; builds outside git then have to use the `-Dgit-*` options
  above, because env-provided revisions cannot be tracked by the cache.
- `zig build run-ac [-- <args>]` — build + run `ac`, forwarding args.
- `zig build run-release-ac [-- <args>]` — build + run `ac` in ReleaseFast,
  regardless of `-Doptimize`. This invokes a separate build with default build
  options and installs `zig-out/bin/ac`. Use it for mmap generation and asset
  extraction: debug builds make these take much longer.
- `zig build test-build` — dep/link smoke test.
- CI: `.github/workflows/image.yml` builds the image on pull requests (cache
  warm-up, no push) and publishes `ghcr.io/dawidcxx/arenacraft:local` on pushes
  to `local`, pruning older GHCR versions;
  `.github/workflows/launcher-ci.yml` builds `apps/launcher` (Windows PE; cross
  compiled on Linux, native on Windows) and runs its host-native test suites on
  PRs touching it;
  `.github/workflows/api-image.yml` publishes `ghcr.io/dawidcxx/arenacraft-api:latest`;
  `.github/workflows/ac-bot-image.yml` publishes `ghcr.io/dawidcxx/arenacraft-bot:latest`;
  `.github/workflows/ac-bot-deploy.yml` is the manual (local-only) deployment hook for it.
- `compile_commands.json` is opt-in: `zig build compile-commands -Dclangd`
  (clangd/IDE only; it walks the whole build graph during configure, ~1.5s per
  build). It is not part of the default build. **Never read/parse it**: to check
  a change compiles, just run `zig build ac`. Include dirs that only exist in
  the cache (the generated `revision.h`) are skipped — clangd may flag that one
  header.
- Single unified binary `ac`; subcommands: `ac worldserver`, `ac authserver`,
  `ac launcher-server` (Zig TCP RPC server, `--port`/`--root`, default port
  5815; builds `patch-D.mpq` from `AC_DATA_DIR`/dbc and `patch-R.mpq` from
  `AC_RESOURCES_DIR`; see `ai-doc/launcher-server.md`), `ac dbc-overlay`
  (upserts `src/dbc-overlay/zon/*.zon` overrides into a DBC directory; see
  `ai-doc/dbc-overlay.md`), `ac db-update`, `ac map_extractor`,
  `ac vmap4_extractor`, `ac vmap4_assembler`, `ac mmaps_generator`.
- Services: `podman compose up -d db valkey` (mysql 8.0 + valkey).
- Config is env-only, no .conf files: `./.env` auto-loaded (template
  `.env.example`); `AC_DATA_DIR` resolves relative to the binary.
- Keep the local `authserver`, `worldserver`, and `launcher-server` ports free
  by default. Stop temporary instances you started once verification is done;
  leave a managed stack up when the user asks for an in-game test handoff.
  Leave existing processes alone unless you are asked to manage them. Use the
  [local-realm skill](.opencode/skills/local-realm/SKILL.md) for startup,
  selective restarts, and shutdown.

## Tests

- Unit tests use doctest (nix package, header-only). Needs `nix develop`; not
  available in the Docker/CI builder image.
- Convention over configuration (`zig-build/TestHarness.zig`): a module opts in
  by providing `src/<module>/Tests.cpp`, the only TU with
  `DOCTEST_CONFIG_IMPLEMENT_WITH_MAIN`. Test cases live in co-located
  `*_test.cpp` files next to the code they cover and are picked up
  automatically — no source lists. `Tests.cpp` and `*_test.cpp` are excluded
  from the normal module libraries by `Src.queryModuleSources`.
- Currently enabled: `common`, `database`, `game`.
- `zig build test` — build + run every enabled module's tests.
- Per module: `zig build <module>-test-build` (build + install the executable)
  and `zig build run-<module>-test [-- <doctest args>]` (build + run).
- The launcher server is Zig, not doctest: `zig build launcher-server-test`
  runs its protocol/path/session tests (also included in `zig build test`).
  `zig build launcher-server-test -Doptimize=ReleaseSafe --fuzz=<n>` runs Zig's
  built-in coverage-guided fuzzer (ReleaseSafe: Debug emits no coverage in
  0.17.1).
- The DBC overlay tool is Zig too: `zig build dbc-overlay-test` runs its DBC
  round-trip/upsert and apply-pipeline tests (also in `zig build test`).
  Overlays are opt-in per DBC (`src/dbc-overlay/zon/`); having a DBC in the
  `patch-D.mpq` whitelist does not mean it has an overlay.
- To enable a new module: add a `Tests.cpp` entrypoint, register it in the
  `Target` enum (`TestHarness.zig`) and in `AcGraph.buildUnitTests`.


## Database

- First-time base seed: `./scripts/seed_db mysql://root:acore@localhost:3306`
  (or `host;port;user;password`). Creates the databases/user and applies
  `data/sql/base/*`. One-time development operation; never shipped in images.
- Pending updates: `ac db-update` (or `zig build run-ac -- db-update`). Reads the
  normal `AC_*_DATABASE_INFO` config and applies `data/sql/updates/*`
  forward-only. The runtime image carries only `data/sql/updates` under
  `/app/sql/updates` (`AC_SQL_DIR=/app/sql`).
- `AC_DB_UPDATE_ON_STARTUP=1` makes `worldserver` apply pending updates before
  opening its DB pools (opt-in; the DB user needs DDL privileges).
- An empty `updates` table is refused instead of replaying the full migration
  history. Restoring a schema-only database must restore its update tracking too.
- No rollbacks; the AC in-core updater was replaced by our native
  `src/database/Updater` implementation.
- Schema = squashed base in `data/sql/base/db_{auth,characters,world}`.
- New migration: add `data/sql/updates/db_<name>/YYYY_MM_DD_NN.sql`. Never edit
  an applied file — sha1-tracked, modified files get skipped.
- Idempotent SQL (REPLACE INTO etc.) may go in `data/sql/custom/` (gitignored).
- `data/dbc|maps|vmaps[,mmaps]` come from `scripts/extract_assets` — generated,
  never commit or hand-edit.
- Query DBCs and tracked overlays with `resources-tool dbc-dump` in `nix develop`. Use `--id` or
  `--search` and `-f` to return only relevant rows/fields; add `--overlay` to
  query `.zon` without extracted assets. Don't dump whole tables or write
  throwaway parsers. Use `--cursor` to resume paged results. See
  `apps/resources-tool/README.md#querying-dbcs` for examples.

## Where gameplay code goes

- Write custom systems directly in the core (`src/game/`). For event hooks use
  the script registries in `src/game/Scripting/ScriptDefines/` (PlayerScript,
  AllCreatureScript, ArenaScript, ...).
- PTR follows the `local` branch; live is manually promoted. Both builds use
  the same gameplay code paths. The shared launcher serves one client patch,
  so coordinate incompatible asset changes with a live promotion.
- Custom player lifecycle (login/level-80 flow): write plain core code in
  `src/game/`.
- Spell fixes, new spells, and backports: start with
  `ai-doc/spell-backport-playbook.md`. Read only the relevant reference section;
  prefer stock icons/visuals and don't convert models unless needed.
  - runtime DBC-level corrections → `src/game/Spells/SpellInfoCorrections.cpp`
    (`ApplySpellFix(...)`); our server-side balance one-liners there are tracked
    in `ai-doc/server_side_balance.md`
  - client-visible DBC overrides → `src/dbc-overlay/zon/<DbcName>.zon`, applied
    with `ac dbc-overlay <dbc dir>` (see `ai-doc/dbc-overlay.md`)
  - scripted behavior → `src/game/Scripts/Spells/spell_<class>.cpp` with
    `RegisterSpellScript`, bound via `spell_script_names` DB table
- Vendor items: `npc_vendor` rows or code-driven stock (see `ai-doc/vendor.md`).
- Scripts are plain game code, compiled into the `game` library (no separate
  module, no dynamic loading). The registry is hand-maintained — edit directly,
  no globs: `src/game/Scripts/ScriptLoader.cpp`.

## Conventions & traps

- clang-format touched files (LLVM base, Allman braces, 120 cols, 2-space —
  see `.clang-format`).
- Commits: lowercase, `arenacraft(scope): summary` / `feat:` / `fix:`.
- Repo was restructured from upstream: `src/server/game/...` → `src/game/...`.
  AC wiki docs and old diffs reference stale paths.
- `.env` holds secrets; never commit it.
- **Do NOT update the website or armory for PTR content.** `apps/site/**`,
  including the generated
  `apps/site/packages/backend/src/features/armory/generated/armoryData.ts`, is
  out of scope for PTR/gameplay work and will be synced much later. Do not
  regenerate or hand-edit it when adding custom spells/talents.
- `ai-doc/` holds living reference notes (e.g. `ai-doc/vendor.md`). If a doc is
  outdated or wrong when you touch the area it describes, update/reify it in the
  same change — don't leave it stale.
