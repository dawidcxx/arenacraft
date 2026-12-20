# SoloQ Discord-only mode — implementation handoff

Implement an optional, **best-effort admission check** for SoloQ. The bot reports when it last saw each linked game account in Discord voice. The C++ core decides whether that observation is recent enough to queue. Prefer a false admission over locking players out because Discord, the bot, Redis, or the worldserver reader is behind.

**V1 ends at admission.** Once admitted, a player stays queued under the existing rules. Do not monitor departures, remove players, suspend matchmaking, or recheck at invite or arena entry. This deliberately accepts someone joining voice, queueing, then leaving. It also makes bot-driven moves into and out of matches harmless.

## What the player should experience

| At the moment of joining SoloQ | Discord check |
| --- | --- |
| Mode off | Pass |
| Seen in voice recently, even if missing from the last one or two samples | Pass |
| No usable feed, warming up, stale data, or known synchronization failure | Pass |
| Healthy, warmed-up feed; account never seen or last seen outside the grace window | Decline this attempt with an actionable message |
| Already queued, invited, or playing when the mode changes or voice disappears | No action |

Passing this check still requires all normal SoloQ checks. A decline should say something like: “SoloQ: Join Discord voice in the Arenacraft server. If you just joined, try again in a second.” No automatic pending join or retry queue.

Count a linked human in a regular voice channel in the configured Arenacraft guild. Ignore mute, deafen, streaming, online status, and which team the player was on. Exclude the guild AFK channel. Treat moves between regular channels as continuous presence. The existing waiting/return room list in `apps/ac-bot/src/voiceRooms.ts` controls where the bot sends people after games; don't turn it into a second queue restriction. Verify the bot can observe the relevant channels during rollout.

## Architecture

```text
Discord guild voice cache + account_discord links
    → ac-bot: sample every second, retain positive lastSeen observations
    → Valkey: one atomic expiring snapshot per environment/guild
    → worldserver: dedicated reader thread, one immutable local snapshot
    → JoinSoloqQueue: read once, compare timestamps, continue or notify
```

No request/reply, per-player Redis calls, Pub/Sub dependency, SQL on the admission path, or synchronization between game ticks and the bot. Each full snapshot repairs missed updates. Keep the existing outbound `soloq-matchup` and `soloq-matchup-ended` events independent.

### Starting constants

| Constant | Initial value | Owner |
| --- | ---: | --- |
| Full voice sample / heartbeat | 1 s | Bot |
| Retain last sightings after departure | 30 s | Bot |
| Redis key TTL | 5 s | Bot/protocol |
| Redis poll interval | 500 ms | C++ worker |
| Maximum usable heartbeat age | 2.5 s | C++ |
| Recent sighting window, inclusive | 3 s | C++ |
| Continuous healthy history required before declining | 3 s | C++ |

These are starting values, not new gameplay configuration knobs. Keep the sighting window comfortably longer than two sampling intervals and shorter than retention. The Redis TTL is cleanup; the earlier freshness cutoff controls fail-open behavior.

## 1. Bot: publish facts, not permission

Read `apps/ac-bot/src/{index,voiceRooms,authDb,redisEvents}.ts` first. The client already requests `GuildVoiceStates`. Add `voicePresence.ts` and focused tests. Reuse guild selection, Redis settings, and auth DB access. Use a separate ioredis command connection from the existing subscriber.

1. Load a bulk `discord_id → account_id[]` mapping from `account_discord`. Keep Discord snowflakes as strings. Support all linked accounts, not just the first. Refresh periodically (e.g. every 30 s) and after bot-managed link changes. Resolve unknown connected IDs in a batch rather than doing SQL per heartbeat per player. A successful lookup with no link is different from a failed lookup.
2. Every second, enumerate current voice states from the ready guild's cache. Take one timestamp for the sample. Set `lastSeenMs[accountId] = sampleAtMs` for every observed linked account. **Never delete or zero a sighting on a leave or move event.** Only prune old entries after retention. A successful scan with nobody in voice is valid.
3. Optionally coalesce channel joins/moves into an earlier scan (~100–150 ms) to reduce first-join latency. Keep the periodic full scan regardless. Don't count event callbacks or Redis polls as elapsed heartbeats.
4. Publish one full snapshot with `SET <key> <json> PX 5000`. Serialize writes, bound timeouts, disable offline buffering/replay, and rebuild from current state on reconnect. Do not let a delayed old write overwrite a newer sample. Assume one active publisher per scope; verify deployment matches this.
5. Only advance observations while the gateway session and guild cache are ready and link resolution is trustworthy. On disconnect, guild unavailability, failed required mapping refresh, or a gap longer than the freshness limit, stop advertising continuous coverage. Invalidate the key if practical, otherwise let it age out. Start a new coverage interval on the first good scan after recovery. Never convert an upstream failure into a healthy empty roster.

Use the same scoped key on both sides, e.g. `arenacraft:soloq:voice:v1:<scope>`. Agree on the scope with deployment before enabling; isolate PTR and production if they share Redis. Example payload, times in milliseconds:

```json
{
  "version": 1,
  "coverageStartMs": 1797763190000,
  "sampleAtMs": 1797763200000,
  "lastSeenMs": {
    "12": 1797763200000,
    "17": 1797763198000,
    "41": 1797763191000
  }
}
```

`coverageStartMs` is the first good sample in the current uninterrupted run, not process startup. Reset it on bot restart or loss of trustworthy coverage. Use one bot clock for all three fields; reset coverage on clock discontinuities. No `canJoin`, negative presence events, player names, or Discord IDs on the wire.

## 2. Core: asynchronous snapshot reader

Read `src/common/Redis/RedisConn.{h,cpp}` and `src/worldserver/Main.cpp`. The existing worker publishes outbound events. Reuse the connection settings and hiredis conventions, but give the reader its own connection and bounded, stoppable worker. Put the feature directly in `src/game/Arenacraft/soloq/DiscordPresence.{hpp,cpp}`. Follow current startup/shutdown ordering; stop and join before dependencies disappear. A disabled or unreachable Redis must not prevent startup.

- Fetch `GET` and `PTTL` together atomically (e.g. `MULTI/EXEC`) every 500 ms. Bound connection and command timeouts, back off on failure, and rate-limit errors. No retries on a game thread.
- Parse, validate, and build the entire snapshot on the worker. Check size, schema version, positive in-range account IDs, timestamp ordering, and TTL. Reject malformed or partial payloads as a whole. A missing key, invalid data, or read failure makes the feed unavailable, never a valid empty map.
- Derive a local `steady_clock` deadline from remaining TTL. For the proposed timings: `deadline = requestStart + 2500ms - (5000ms - pttl)`. Reject nonpositive or excessive TTL and expired replies. **Reading the same key again must not renew its age.** The bot must publish promptly after sampling and discard delayed work; TTL measures time since publication, not time spent waiting to publish.
- Use one writer and immutable views for readers, e.g. `std::atomic<std::shared_ptr<Snapshot const>>` with release store/acquire load. Publish an unavailable view on known failure. Check the deadline on every admission even if the worker has stalled. A read does not wait for a refresh. Atomic shared pointers are not guaranteed lock-free; keep publication infrequent and snapshots small. No mutable shared account map, worker-held game locks, or `Player*` on the worker.
- Keep the reader warm on every realm even when enforcement is off so GMs can inspect readiness before enabling. Do not start/stop or join a thread from a GM command.

## 3. Core: one admission decision

Keep the policy pure and testable with an explicit `now`. Compare sightings **against the latest trustworthy sample**, not against the worldserver wall clock. This gives slack for missing observations without turning transport latency into evidence of absence. Use monotonic local time separately for feed freshness.

```cpp
// Pseudocode. All bot timestamps below have already been validated.
bool shouldDecline(bool required, Snapshot const* view, uint32_t accountId, TimePoint now)
{
  if (!required || !view || now >= view->deadline)
    return false;

  if (view->sampleAtMs - view->coverageStartMs < 3000)
    return false;

  auto const it = view->lastSeenMs.find(accountId);
  return it == view->lastSeenMs.end() || view->sampleAtMs - it->second > 3000;
}
```

Example: account 17 above was last seen two seconds ago, so it passes. Account 41 was last seen nine seconds ago, so it is declined. If that same snapshot expires, both pass. A player joining voice for the very first time just after a scan may need to retry once; the next positive sample admits them immediately. Don't add a per-player state machine to handle that race.

Integration points (re-read the current tree; other work may have moved them):

- `SoloqArenaQueue.cpp` → `JoinSoloqQueue(Player*)`: apply before `service.join` or any queue mutation, using `player->GetAccountId()`. Check for alternate SoloQ admission paths and share the same decision. Do not cache it as a character readiness result.
- `SoloqService.hpp` and `src/game/Scripts/Commands/cs_soloq.cpp`: add an independent runtime flag, default off on every realm, following existing GM permission conventions. Support `.soloq discord on|off|status`. Status should show mode, feed health (warming/healthy/unavailable), age, and recent account count. Make fail-open visible to GMs without spamming players.
- No changes needed to `SoloqDriver::OnUpdate`, candidate selection, role counts, queue entries, matchmaker modes, or arena lifecycle. Don't add a departure sweep in v1.

## 4. Verification and rollout

1. **Bot tests:** linked and multi-account users, eligible room moves, transient absence, mute-only changes, retained and pruned sightings, healthy empty scan, gateway loss/resume, mapping failure, restart warm-up, and delayed Redis writes. Run `bun test` and `bun run typecheck` in `apps/ac-bot`.
2. **Core doctests:** disabled mode; missing, malformed, expired, and warming feeds; healthy empty map; recent, missing, and old IDs; exact 3 s boundary; repeated Redis reads without renewal; stalled worker; recovery. Use synthetic times, not sleeps. Share a representative JSON fixture or equivalent contract example across both suites. Run `zig build run-game-test` and `zig build ac` in the development environment. Format touched C++.
3. **Rollout:** deploy bot first, inspect `.soloq discord status` with enforcement off, then enable. Move between channels, miss two samples, reconnect, queue, and leave voice. Confirm no queue loss. Stop the bot, stop Redis, and restart each side separately. Verify joins fail open when the feed is unavailable, the world keeps ticking, and normal declines resume only with healthy coverage. Check that regular SoloQ restrictions still apply. Use distinct `SOLOQ_VOICE_SCOPE` / `AC_SOLOQ_VOICE_SCOPE` values for realms sharing Redis.
4. Update `apps/ac-bot/README.md` and `ai-doc/soloq.md` with the final command, key scope, timings, and outage semantics. Coordinate with concurrent edits. No SQL migration or website work.

**Done when:** a healthy feed filters new SoloQ admissions by recent voice sightings, short channel transitions are invisible, outages cannot lock the queue, and the world update thread performs no external I/O for Discord.
