#!/usr/bin/env bun
/**
 * sync_resources - publish the local `resources/` tree to the PTR host and
 * restart the launcher so it rebuilds `patch-R.mpq`.
 *
 * The PTR launcher container mounts the deploy user's home read-only:
 *
 *   ~/ptr/resources -> AC_RESOURCES_DIR (launcher-server, patch-R)
 *
 * `ac launcher-server` packs patch-R once at startup, so the restart at the end
 * is what makes a new model/texture/icon reach clients; without it the new
 * files sit on disk unused. `data/` (DBCs, maps, vmaps, mmaps) is not touched
 * by this script.
 *
 * Steps:
 *   1. rsync `resources/` into `~/ptr/resources` on the host;
 *   2. restart `podman-arenacraft-launcher` through the sudo rule in
 *      arenacraft-infra.
 */
import { $ } from "bun";
import { existsSync } from "node:fs";
import { join } from "node:path";
import { repoRoot } from "./lib/repo.ts";

const host = "arenacraft@logon.arenacraft.fun";
const remoteRoot = "ptr";
const service = "podman-arenacraft-launcher";

const resourcesDir = join(repoRoot, "resources");

// `-c` (checksum) instead of rsync's size+mtime quick check: the PTR serves
// this tree read-only, so identical files must not be rewritten. The sync is
// additive (nothing is deleted).
const rsyncFlags = [
  "-a",
  "-c",
  "-z",
  "--human-readable",
  "--info=progress2",
  "--partial",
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

if (!existsSync(resourcesDir)) fail(`missing local directory: ${resourcesDir}`);
if (!Bun.which("rsync")) fail("rsync not found in PATH");
if (!Bun.which("ssh")) fail("ssh not found in PATH");

console.log(`repo: ${repoRoot}`);
console.log(`host: ${host}:~/${remoteRoot}`);

await step(`create ~/${remoteRoot}/resources on ${host}`, () =>
  $`ssh ${host} mkdir -p ${remoteRoot}/resources`,
);

const sizes = await $`du -sh ${resourcesDir}`.text();
console.log("\nlocal: ", sizes.trim());

await step(`rsync resources/ -> ${host}:~/${remoteRoot}/resources/`, () =>
  $`rsync ${rsyncFlags} ${resourcesDir}/ ${host}:${remoteRoot}/resources/`,
);

const remote = await $`ssh ${host} du -sh ${remoteRoot}/resources`.text();
console.log(`\nremote: ${remote.trim()}`);

await step(`restart ${service} (rebuilds patch-R)`, () =>
  $`ssh ${host} sudo systemctl restart ${service}`,
);

const state = (await $`ssh ${host} systemctl is-active ${service}`.text()).trim();
console.log(`\n${service}: ${state}`);
if (state !== "active") fail(`service is ${state}`);

console.log("\ndone");
