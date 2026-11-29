#!/usr/bin/env bun
/**
 * sync_data_and_resources - publish the local `data/` and `resources/` trees to
 * the PTR host and restart the launcher so it rebuilds the patch archives.
 *
 * The PTR containers mount their data read-only from the deploy user's home:
 *
 *   ~/ptr/data       -> AC_DATA_DIR      (world-ptr and launcher-server)
 *   ~/ptr/resources  -> AC_RESOURCES_DIR (launcher-server, patch-R)
 *
 * `ac launcher-server` packs patch-D/patch-R once at startup, so the restart at
 * the end is what makes a DBC/resource change reach clients; without it the new
 * files sit on disk unused.
 *
 * Steps:
 *   1. apply `src/dbc-overlay/zon/*.zon` to `data/dbc` with `ac dbc-overlay`
 *      (idempotent, so it is always safe to run first);
 *   2. rsync `data/` and `resources/` (without `sql/`: the server uses the
 *      image's migrations) into `~/ptr/` on the host;
 *   3. restart `podman-arenacraft-launcher` through the sudo rule in
 *      arenacraft-infra.
 */
import { $ } from "bun";
import { existsSync } from "node:fs";
import { join } from "node:path";
import { repoRoot } from "./lib/repo.ts";

const host = "arenacraft@logon.arenacraft.fun";
const remoteRoot = "ptr";
const service = "podman-arenacraft-launcher";

const dataDir = join(repoRoot, "data");
const resourcesDir = join(repoRoot, "resources");
const dbcDir = join(dataDir, "dbc");
const ac = join(repoRoot, "zig-out", "bin", "ac");

// `-c` (checksum) instead of rsync's size+mtime quick check: the PTR serves
// these trees read-only, so identical files must not be rewritten, and size is
// not a usable proxy for fixed-width DBCs (an overlay changes bytes, not size).
// `/sql/` is excluded because the PTR data mount has no sql tree and the image
// carries its own migrations.
const rsyncFlags = [
  "-a",
  "-c",
  "-z",
  "--human-readable",
  "--info=progress2",
  "--partial",
  "--exclude=/sql/",
];

function fail(message: string): never {
  console.error(message);
  process.exit(1);
}

/** Run one step, streaming its output and surfacing the exit code on failure. */
async function step(label: string, run: () => Promise<unknown>): Promise<void> {
  console.log(`\n== ${label}`);
  const started = performance.now();
  try {
    await run();
  } catch (err) {
    const code = (err as { exitCode?: number }).exitCode ?? 1;
    console.error(`\n${label} failed (exit ${code})`);
    process.exit(code);
  }
  console.log(`   done in ${Math.round((performance.now() - started) / 1000)}s`);
}

for (const dir of [dataDir, resourcesDir]) {
  if (!existsSync(dir)) fail(`missing local directory: ${dir}`);
}
if (!existsSync(ac)) fail(`ac binary not found: ${ac} (run 'zig build ac' first)`);
if (!Bun.which("rsync")) fail("rsync not found in PATH");
if (!Bun.which("ssh")) fail("ssh not found in PATH");

console.log(`repo: ${repoRoot}`);
console.log(`host: ${host}:~/${remoteRoot}`);

await step(`create ~/${remoteRoot} on ${host}`, () =>
  $`ssh ${host} mkdir -p ${remoteRoot}/data ${remoteRoot}/resources`,
);

await step(`apply DBC overlays to ${dbcDir}`, () => $`${ac} dbc-overlay ${dbcDir}`);

const sizes = await $`du -sh ${join(dataDir, "dbc")} ${join(dataDir, "maps")} ${join(dataDir, "vmaps")} ${join(dataDir, "mmaps")} ${resourcesDir}`.text();
console.log("\nlocal: ", sizes.trim().split("\n").join("\n        "));

await step(`rsync data/ -> ${host}:~/${remoteRoot}/data/`, () =>
  $`rsync ${rsyncFlags} ${dataDir}/ ${host}:${remoteRoot}/data/`,
);

await step(`rsync resources/ -> ${host}:~/${remoteRoot}/resources/`, () =>
  $`rsync ${rsyncFlags} ${resourcesDir}/ ${host}:${remoteRoot}/resources/`,
);

const remote = await $`ssh ${host} du -sh ${remoteRoot}/data ${remoteRoot}/resources`.text();
console.log(`\nremote: ${remote.trim().split("\n").join("\n        ")}`);

await step(`restart ${service} (rebuilds patch-D/patch-R)`, () =>
  $`ssh ${host} sudo systemctl restart ${service}`,
);

const state = (await $`ssh ${host} systemctl is-active ${service}`.text()).trim();
console.log(`\n${service}: ${state}`);
if (state !== "active") fail(`service is ${state}`);

console.log("\ndone");
