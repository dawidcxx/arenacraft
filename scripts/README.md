# scripts

Development and operations helpers. Run them directly with Bun; each runnable name is a
symlink into `src/` and resolves its dependencies from `scripts/node_modules`.

```bash
cd scripts && bun install
```

## emit_fake_event

Publishes fake SoloQ events to Redis/Valkey so any listener (the Discord bot, custom tooling,
...) can be exercised without running the WoW core. It is standalone and does not import from
`apps/ac-bot`.

```bash
# full cycle (publish matchup, wait, publish ended)
bun run scripts/emit_fake_event --channel both --instance 42 \
  --team-a ALICE,BOB,CAROL --team-b DAVE,ERIN,FRANK

# move real Discord users into the rooms (IDs from Discord, no DB lookup)
bun run scripts/emit_fake_event --channel both --instance 42 \
  --team-a ALICE,BOB,CAROL --team-b DAVE,ERIN,FRANK \
  --team-a-ids 111111111111111111,222222222222222222,333333333333333333 \
  --team-b-ids 444444444444444444,555555555555555555,666666666666666666

# just a matchup
bun run scripts/emit_fake_event --channel matchup --instance 42

# just an end (test crash recovery / unknown instance)
bun run scripts/emit_fake_event --channel ended --instance 42
```

Options:

- `--channel matchup|ended|both` (default `both`)
- `--instance <id>` (default `9000`)
- `--delay <ms>` between the matchup and ended events (default `5000`)
- `--finished true|false`, `--winner teamA|teamB`
- `--team-a` / `--team-b` comma-separated account names
- `--team-a-ids` / `--team-b-ids` comma-separated Discord user IDs

Set `REDIS_URL` to target a non-default Redis/Valkey. Without `--team-a-ids` / `--team-b-ids`
a listener resolves the fake `accountId`s through `account_discord`; pass IDs for a purely fake
match with no DB accounts.

## gen_armory_data

Regenerates the client data the website armory needs
(`apps/site/packages/backend/src/features/armory/generated/armoryData.ts`): talent trees with talent
names and icons, socket enchantment -> gem item, and glyph ids -> glyph spells. It reads
`Talent`, `TalentTab`, `GemProperties`, `GlyphProperties`, `Spell` and `SpellIcon` from `data/dbc`
(`scripts/extract_assets`) and gem items from `data/sql/base/db_world/item_template.sql`.

```bash
bun scripts/gen_armory_data
```

Without extracted DBCs, `--wago <build>` reads the same tables from wago.tools (a Wrath Classic
build, same ids as 3.3.5) and spell names/icons from Wowhead's tooltip API:

```bash
bun scripts/gen_armory_data --wago 3.4.3.54261
```

## DBC queries

Use [`resources-tool dbc-dump`](../apps/resources-tool/README.md#querying-dbcs)
in `nix develop` for WDBC and ZON queries.

## sync_resources

Publishes the local `resources/` working tree to the PTR host (or pulls it back
down) and, when pushing, restarts the launcher container. The PTR launcher
mounts that tree read-only (`~/ptr/resources` -> `AC_RESOURCES_DIR`), and
`ac launcher-server` packs `patch-R` once at startup, so the restart is what
makes a model/texture/icon change reach clients.

```bash
# push local resources/ to the PTR host and restart the launcher
./scripts/sync_resources

# pull ~/ptr/resources from the PTR host into the local resources/
./scripts/sync_resources --pull

# list what a push/pull would move, without transferring anything
./scripts/sync_resources --diff

# preview the exact mirror, then push and remove PTR-only entries
./scripts/sync_resources --delete --diff
./scripts/sync_resources --delete
```

Push (the default) always does the same two things:

1. rsyncs `resources/` to `~/ptr/resources` on
   `arenacraft@logon.arenacraft.fun`;
2. restarts `podman-arenacraft-launcher` via `sudo`.

Pull (`--pull`) rsyncs `~/ptr/resources/` back into the local `resources/`
(creating it if needed) and restarts nothing — use it to recover files that
only exist on the server.

Diff (`--diff`) runs a checksumming dry run in both directions and prints three
sorted lists, without touching either side:

- `added` — on the PTR but not local;
- `changed` — present on both sides with different content;
- `missing` — local but not on the PTR.

`--pull` cannot be combined with `--diff` or `--delete`. Pushes and pulls are
additive by default. Only use `--delete` with a complete local resource tree:
it removes **all** PTR-only entries after transfers. Review `*deleting` lines
in `--delete --diff` first. The script refuses to mirror an empty checkout.

Neither direction touches `data/` or runs `ac dbc-overlay`; DBCs, maps and the
rest of the base data are deployed separately. rsync runs with `--checksum`, so
unchanged files are not rewritten under the running launcher. The restart needs the `NOPASSWD` rule for that
unit in `arenacraft-infra` (`hosts/netcupbox/arenacraft/default.nix`).

## restore_local_backup

Loads a production volume bundle (the `.tar` written by the server-side
`arenacraft-backup`) into the local `docker compose` stack. The bundle holds a `manifest.txt`
and one `<volume>.tar.zst` per volume; this script maps those names onto the compose project's
volumes (`mysql-data`, `valkey_data`, `redis-insight`), stops the project's containers, replaces
the volume contents and starts the containers again.

```bash
# see what would happen
./scripts/restore_local_backup /tmp/arenacraft-volumes-20261115-101500.tar --dry-run

# restore the production DB/Valkey data into the local docker compose stack
./scripts/restore_local_backup /tmp/arenacraft-volumes-20261115-101500.tar
```

Mapping:

- volume names are matched against the `volumes:` block of `docker-compose.yml` by suffix, so
  `arenacraft_mysql-data` maps to `<project>_mysql-data`;
- volumes with no local counterpart (the server backup dumps *every* volume of the deploy user)
  are skipped with a notice; `--strict` makes that an error and `--volume <from>=<to>` maps one
  explicitly;
- ownership is inherited from the local volume before it is replaced, so restoring a prod
  backup into a local volume owned by uid 999 keeps it readable by the mysql/valkey images.
  `--owner <uid:gid>` overrides that.

Options: `--compose <file>`, `--project <name>`, `--only <volume>`, `--skip <volume>`,
`--no-stop`, `--no-restart`, `--strict`, `-n/--dry-run`, `-y/--yes`.

Only containers of the target compose project are stopped (all of them: the world/auth/api
services talk to the same database), and only the ones that were running are started again.
The script refuses to touch a volume that is also mounted by a container outside the project.

Requires `tar` and `zstd` (both in `nix develop`) plus a working `docker` CLI - real docker or
the podman `docker` shim both work. Volumes are unpacked through a throwaway container running
the helper image (`docker.io/library/mysql:8.0` by default, `--helper-image` to change). Each
archive is integrity-checked before any container is stopped or volume touched.

## m2_downport

Converts a Cataclysm/MoP M2 model (v265..v272, MD20) into a 3.3.5 one (v264) so a
backported spell visual can ship in `patch-R`. It rewrites the version, masks
`global_flags` down to the bits v264 defines (0x1f), drops the 16-byte
multi-texture tail from the Cata+ 492-byte particle records (padding the array so
no other offset moves), clamps unknown emitter types, and rebuilds the `.skin` in
the 3.3.5 0x30-byte layout.

```bash
bun scripts/m2_downport "$HOME/Games/mop/.../Rogue_Smokebomb_01.M2" \
  resources/Spells/Rogue_Smokebomb_01.m2 \
  "$HOME/Games/mop/.../Rogue_Smokebomb_0100.skin" \
  resources/Spells/Rogue_Smokebomb_0100.skin
```

Skins with real geometry are supported: the five data blocks (vertex lookup,
indices, per-vertex bones, 0x30-byte submeshes, 0x18-byte batches) are
layout-identical between v264 and Cata+/MoP; only the header grows to 0x40 for
the optional shadow-batch array, so the tool drops that array, 16-byte-aligns
the blocks and recomputes `boneCountMax` (21/53/64/256). It also rewrites the
batches like MultiConverter's `SkinFix` does: v264 stores shader id 0 on disk
(the real shader is derived at runtime), and the batch's
`textureCoordComboIndex` must point into the M2's `textureCoordCombos` table -
the tool generates that table from the converted skin and appends it to the M2.
Shipping a geometry skin without it makes 3.3.5 read past the empty table and
crash. The tool refuses chunked Legion+ (`MD21`) models and Cata+ batch shader
ids >= 0x8000 (multi-texture/combiner rewrite), which need M2Mod/MultiConverter.
Output is validated against `SPELLS\Kologarn_Arm_FadeIn.M2` (ships in both
clients) and against MultiConverter on the Leap of Faith model. See
[ai-doc/client-spell-porting](../ai-doc/client-spell-porting.md#custom-spell-models-backported-visuals)
for the DBC side of the chain.
