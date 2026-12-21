#!/usr/bin/env bun
/**
 * sync_resources - sync the local `resources/` tree with the PTR host.
 *
 * Push (default) publishes `resources/` to the PTR host and restarts the
 * launcher so it rebuilds `patch-R.mpq`:
 *
 *   1. rsync `resources/` into `~/ptr/resources` on the host;
 *   2. restart `podman-arenacraft-launcher` through the sudo rule in
 *      arenacraft-infra.
 *
 * The PTR launcher container mounts the deploy user's home read-only:
 *
 *   ~/ptr/resources -> AC_RESOURCES_DIR (launcher-server, patch-R)
 *
 * `ac launcher-server` packs patch-R once at startup, so the restart at the end
 * is what makes a new model/texture/icon reach clients; without it the new
 * files sit on disk unused.
 *
 * Pull (`--pull`) copies the host tree back down into `resources/`, e.g. to
 * recover files that only exist on the server:
 *
 *   ./scripts/sync_resources --pull
 *
 * Diff (`--diff`) lists what the sync directions would move, without
 * transferring anything:
 *
 *   ./scripts/sync_resources --diff
 *
 * Pushes are additive unless --delete is requested. Preview the exact mirror
 * with --delete --diff. Pulls never delete or restart. All modes use
 * `--checksum` and leave `data/` alone.
 */
import { $ } from "bun";
import { existsSync, mkdirSync, readdirSync } from "node:fs";
import { join } from "node:path";
import { Command } from "commander";
import { repoRoot } from "./lib/repo.ts";

const program = new Command();
program
  .name("sync_resources")
  .description("Publish resources/ to the PTR host, pull it back down, or diff the two trees.")
  .option("--pull", "copy ~/ptr/resources down into the local resources/ tree instead of pushing")
  .option("--delete", "mirror local resources/ to PTR, deleting remote-only entries (preview with --diff)")
  .option("--diff", "list changed/added/missing files against the PTR host without transferring anything")
  .parse(process.argv);

const { pull, diff, delete: mirror } = program.opts<{ pull: boolean; diff: boolean; delete: boolean }>();
if (pull && diff) fail("--pull and --diff are mutually exclusive");
if (pull && mirror) fail("--delete is only available for pushes");

const host = "arenacraft@logon.arenacraft.fun";
const remoteRoot = "ptr";
const remoteResources = `${remoteRoot}/resources`;
const service = "podman-arenacraft-launcher";

const resourcesDir = join(repoRoot, "resources");
const remoteUrl = `${host}:${remoteResources}/`;

// `-c` (checksum) instead of rsync's size+mtime quick check: the PTR serves
// this tree read-only, so identical files must not be rewritten.
const rsyncFlags = [
  "-a",
  "-c",
  "-z",
  "--human-readable",
  "--info=progress2",
  "--partial",
];

// --diff is a dry run, so no compression/progress/partial; `-i` itemizes every
// transfer as `%i %n%L`.
const diffFlags = ["-a", "-c", "-n", "-i", "--no-motd"];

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

/** Fail unless the remote resources tree exists (a wrong host would look empty). */
async function requireRemote(): Promise<void> {
  const res = await $`ssh ${host} test -d ${remoteResources}`.nothrow().quiet();
  if (res.exitCode !== 0) fail(`missing remote directory: ${host}:~/${remoteResources}`);
}

interface Transfer {
  path: string;
  /** file does not exist on the receiving side yet */
  created: boolean;
}

/**
 * Dry-run one direction of the sync and return the files rsync would transfer.
 * Directories and attribute-only differences are ignored; exit code 24 means
 * "source files vanished mid-scan", which is fine for a listing.
 */
async function scan(from: string, to: string): Promise<Transfer[]> {
  const res = await $`rsync ${diffFlags} ${from} ${to}`.nothrow().quiet();
  if (res.exitCode !== 0 && res.exitCode !== 24) {
    fail(`rsync scan failed (exit ${res.exitCode}): ${res.stderr.toString().trim()}`);
  }

  const transfers: Transfer[] = [];
  for (const line of res.stdout.toString().split("\n")) {
    // `%i` is always 11 chars, then a space, then the name (`%L` appends
    // " -> target" for symlinks, which `resources/` does not use today).
    const item = line.slice(0, 11);
    if (item.length < 11) continue;
    if (item[1] === "d") continue; // directory
    if (item[0] !== ">" && item[0] !== "<") continue; // not an actual transfer
    transfers.push({ path: line.slice(12).replace(/ -> .*$/, ""), created: item.includes("+++++++++") });
  }
  return transfers.sort((a, b) => a.path.localeCompare(b.path));
}

function printList(label: string, paths: string[]): void {
  console.log(`\n${label} (${paths.length})`);
  if (paths.length === 0) console.log("  (none)");
  for (const path of paths) console.log(`  ${path}`);
}

if (!Bun.which("rsync")) fail("rsync not found in PATH");
if (!Bun.which("ssh")) fail("ssh not found in PATH");

console.log(`repo: ${repoRoot}`);
console.log(`host: ${host}:~/${remoteRoot}`);

if (mirror) {
  // A fresh checkout contains only .gitkeep. Never mirror that over PTR.
  if (!existsSync(resourcesDir)) fail(`missing local directory: ${resourcesDir}`);
  const entries = readdirSync(resourcesDir, { recursive: true, withFileTypes: true });
  if (!entries.some((entry) => entry.isFile() && entry.name !== ".gitkeep")) {
    fail("refusing --delete: local resources/ contains no assets");
  }
  await requireRemote();
  rsyncFlags.push("--delete-delay", "--itemize-changes");
}

if (diff && mirror) {
  await step("preview PTR mirror (dry run)", () =>
    $`rsync ${diffFlags} --delete-delay ${resourcesDir}/ ${remoteUrl}`);
} else if (diff) {
  await requireRemote();
  mkdirSync(resourcesDir, { recursive: true });

  // remote -> local: newly created files are on the PTR only, the rest differ.
  const down = await scan(remoteUrl, `${resourcesDir}/`);
  // local -> remote: newly created files exist locally only (missing on PTR).
  const up = await scan(`${resourcesDir}/`, remoteUrl);

  printList("added (on PTR, not local)", down.filter((t) => t.created).map((t) => t.path));
  printList("changed (different content)", down.filter((t) => !t.created).map((t) => t.path));
  printList("missing (local, not on PTR)", up.filter((t) => t.created).map((t) => t.path));
} else if (pull) {
  await requireRemote();

  const remote = await $`ssh ${host} du -sh ${remoteResources}`.text();
  console.log("\nremote: ", remote.trim());

  mkdirSync(resourcesDir, { recursive: true });

  await step(`rsync ${remoteUrl} -> resources/`, () => $`rsync ${rsyncFlags} ${remoteUrl} ${resourcesDir}/`);

  const size = await $`du -sh ${resourcesDir}`.text();
  console.log(`\nlocal:  ${size.trim()}`);
} else {
  if (!existsSync(resourcesDir)) fail(`missing local directory: ${resourcesDir}`);

  if (!mirror) {
    await step(`create ~/${remoteResources} on ${host}`, () => $`ssh ${host} mkdir -p ${remoteResources}`);
  }

  const sizes = await $`du -sh ${resourcesDir}`.text();
  console.log("\nlocal: ", sizes.trim());

  await step(`rsync resources/ -> ${remoteUrl}`, () => $`rsync ${rsyncFlags} ${resourcesDir}/ ${remoteUrl}`);

  const remote = await $`ssh ${host} du -sh ${remoteResources}`.text();
  console.log(`\nremote: ${remote.trim()}`);

  await step(`restart ${service} (rebuilds patch-R)`, () => $`ssh ${host} sudo systemctl restart ${service}`);

  const state = (await $`ssh ${host} systemctl is-active ${service}`).text().trim();
  console.log(`\n${service}: ${state}`);
  if (state !== "active") fail(`service is ${state}`);
}

console.log("\ndone");
