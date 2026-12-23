---
name: local-realm
description: Start, restart, verify, and stop Arenacraft's local authserver, worldserver, and launcher-server for in-game testing. Covers port ownership and DBC patch refresh order.
---

# Local Arenacraft realm

Run commands from the repository root with the usual `nix develop` toolchain.
Use the checkout's `.env`, extracted assets, and development database. This
workflow is for the local realm.

## Check what is already running

```sh
systemctl --user status arenacraft-local-{auth,world,launcher}.service
ss -ltnp '( sport = :3724 or sport = :8085 or sport = :5815 )'
```

These are the default auth, world, and launcher TCP ports. Check the actual
configuration if they differ. Reuse an existing healthy service. If a port is
already occupied, confirm the listener's process, working directory, and service
before restarting anything. Leave unrelated listeners alone.

## Fast path: restart a running local realm

For a routine gameplay change with known local units, build only if the
installed binary is stale. Use one bounded socket check per restarted service.
Worldserver opens its listener after applying the DBC overlays; launcher-server
opens its listener after building both patches. The worldserver readiness log
can be absent on a successful startup, so don't wait on it.

Run this in Bash for a client-visible spell change. For a server-only change,
skip the last two lines. Keep healthy auth, MySQL, and Valkey processes running.

```bash
set -e
wait_for_port() {
  timeout 30s bash -c '
    until (: </dev/tcp/127.0.0.1/"$1") 2>/dev/null; do sleep 0.25; done
  ' _ "$1"
}

systemctl --user restart arenacraft-local-world.service
wait_for_port 8085
systemctl --user restart arenacraft-local-launcher.service
wait_for_port 5815
```

If a check fails, inspect the affected unit's journal before retrying. Fetch
and inspect `patch-D` only when explicitly verifying its contents or diagnosing
a patch issue; see `ai-doc/launcher-server.md` for the RPC.

## Start in order

1. If needed, start the DB and Valkey with `podman compose up -d db valkey`.
   Build a fresh `zig-out/bin/ac` with `zig build ac` if code or overlays changed.
2. Start **authserver** if it isn't already running and verify it listens on
   `3724`. A healthy authserver can stay idle and managed across gameplay and
   DBC iterations. Restart it when auth code or config changes, or to recover an
   unhealthy instance.
3. Start or restart **worldserver** to pick up gameplay or DBC overlay changes.
   By default it applies pending auth, character, and world database updates
   before opening its database pools; use `ac db-update --dry-run` to review
   pending updates before starting. At startup it also applies its embedded
   overlays to `<AC_DATA_DIR>/dbc` before loading DBC stores, so a separate
   `ac dbc-overlay` run is unnecessary. Verify `8085` using the socket check above.
4. Start **launcher-server** last. If it's already running, restart it when
   client DBCs or resources change. Wait for the worldserver listener first.
   Launcher-server builds `patch-D.mpq` and `patch-R.mpq` once at startup and
   keeps them in memory. An early start can serve stale DBCs until the next
   restart. Verify `5815` using the socket check above.
   A server-only world restart normally doesn't require a launcher restart.

Use the existing user systemd units where available. To create a missing unit,
run the corresponding command below, in order, waiting for the checks above
between services:

```sh
systemd-run --user --unit=arenacraft-local-auth --working-directory="$PWD" --property=Restart=on-failure "$PWD/zig-out/bin/ac" authserver
systemd-run --user --unit=arenacraft-local-world --working-directory="$PWD" --property=Restart=on-failure "$PWD/zig-out/bin/ac" worldserver
systemd-run --user --unit=arenacraft-local-launcher --working-directory="$PWD" --property=Restart=on-failure "$PWD/zig-out/bin/ac" launcher-server
```

## Hand off or stop

After making changes and relaunching the needed services, verify they are ready
and explicitly tell the user that they can retest the change. Leave the managed
stack running for the handoff. For client-visible updates, tell them to close
WoW, restart the Arenacraft Launcher on the local realm (`127.0.0.1`), and
click **Launch Game**. This pulls the updated patches before the launcher
starts WoW. Include any in-game command or setup needed to retest the change.

For temporary checks, stop only the units you started, in reverse order
(launcher, world, auth), with `systemctl --user stop <unit>`. Check the ports
afterward. A transient unit may disappear after stopping; recreate it with
`systemd-run` the next time it is needed.
