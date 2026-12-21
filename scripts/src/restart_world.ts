#!/usr/bin/env bun
/**
 * restart_world - restart the selected world service on the server.
 *
 * ssh into the target, restart the systemd-managed world container so it picks
 * up the image ./scripts/deploy loaded. Keep previous images available for rollback.
 *
 * The single launcher serves both realms and uses the PTR image to build the
 * client patch. Restarting PTR also refreshes the launcher; restarting live
 * leaves the shared patch in place.
 *
 *   ./scripts/restart_world          # prod world (arenacraft:prod)
 *   ./scripts/restart_world --ptr    # PTR world + launcher (arenacraft:ptr)
 *
 * ARENACRAFT_HOST overrides the ssh target (default arenacraft@netcupbox).
 */
import { $ } from "bun";
import { Command } from "commander";

const program = new Command();
program
  .name("restart_world")
  .description("Restart the selected world service on the server.")
  .option("--ptr", "restart the PTR world service instead of prod")
  .parse(process.argv);

const { ptr } = program.opts<{ ptr: boolean }>();

const target = process.env.ARENACRAFT_HOST ?? "arenacraft@netcupbox";
const service = ptr ? "podman-arenacraft-world-ptr" : "podman-arenacraft-world";
const launcher = "podman-arenacraft-launcher";
const services = ptr ? [service, launcher] : [service];

for (const unit of services) {
  console.log(`restarting ${unit} on ${target}`);
  try {
    await $`ssh ${target} sudo systemctl restart ${unit}`;
  } catch (err) {
    const code = (err as { exitCode?: number }).exitCode ?? 1;
    console.error(`\nrestart of ${unit} failed (exit ${code})`);
    process.exit(code);
  }
}
