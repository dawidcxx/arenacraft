# ArenaCraft Site

Read-only SoloQ ladder and landing site for the ArenaCraft website. Bun + Hono backend, Vite +
React frontend, and a MySQL ladder repository.

```
GET /api/ladder/soloq -> [{ "name", "class", "role", "rating", "wins", "losses" }, ...]
GET /api/streamers    -> [{ "login", "name", "avatarUrl", "live": { ... } | null }, ...]
GET /api/armory/characters       -> [{ "name", "class", "race", "level", "rating", "wins", "losses" }, ...]
GET /api/armory/characters/:name -> { "name", "equipment", "talentGroups", "matches", ... }
GET /api/health       -> { "ok": true }
```

The backend is a read-only proxy: it exposes the ladder as a plain array and rejects writes.
The frontend sorts nothing — the server returns the best rating first.

## Pages

| Route          | Content                                                                            |
| -------------- | ---------------------------------------------------------------------------------- |
| `/`            | Hero, next tourney, stats, community/Discord info, how to play, features, commands |
| `/tournaments` | Upcoming tourneys with prizes, rules, and the hall of fame at the bottom           |
| `/ladder`      | Live SoloQ ladder, filterable by role; refreshes every 60 seconds                  |
| `/streamers`   | Twitch streamer zone: live channels first, affiliated offline channels below      |
| `/armory`      | Every character, searchable and filterable by class; SoloQ players first          |
| `/armory/:name`| One character: gear, talents and glyphs, SoloQ standing, recent matches           |
| `/patch-notes` | Custom spells, talents, glyphs and items by change type                        |
| `/addons`      | Downloadable Arenacraft addons, their commands and install steps                  |
| `/hall-of-fame`| Past tournament champions                                                         |
| `/live-ladder` | Unlisted OBS widget: live top 5 over WebSocket                                     |
| `/live-ladder-tourney` | Same OBS widget plus a clock-bound tourney reminder                        |
| `/tourney-banner` | Unlisted 16:9 OBS cover: event clock, agenda, previous winners              |

The header shows Home and Ladder; every other page sits in its "More" dropdown
(`NAV_LINKS` / `NAV_MORE_LINKS` in `packages/web/src/lib/site.ts`).

Tournaments (`lib/tournaments.json`), champions (`lib/hallOfFame.ts`) and addons (`lib/addons.ts`)
are static data in the frontend. A tourney carries its window (`startsAt`/`endsAt`), prizes and
optional `payout`/`notes`; status, date labels and the next/latest tourney are derived on read, so
an expired tourney drops out of "Upcoming" automatically. Add its winner (and runner-up) to
`HALL_OF_FAME`.

Addon zips are served from `packages/web/public/addons/`. To add or update one, drop the zip as
received into `apps/site/addons/` (git-ignored), run `scripts/pack-addons` from `apps/site`, commit
the result and list it in `lib/addons.ts`. The script strips `.git` and OS junk (which would publish
the author's local history) and moves addon folders nested inside another addon to the top level,
where WoW can load them.

`/patch-notes` lists the core's spell, talent, glyph and item customizations. Its data is the
hand-maintained copy in `lib/patchNotes.ts`; it is not generated from the core repository and the
site has no build-time dependency on `src/dbc-overlay/`. Update it by reading the core's `.zon`
overlays as described in the core repo's `ai-doc/patch-notes.md`, then edit the static entries and
run `bun --filter @arenacraft/web typecheck` from `apps/site`.

Routing is client-side (React Router). The backend serves `index.html` for unknown non-asset
paths, so deep links and refreshes work in production.

## Live ladder OBS widget

`/live-ladder` is an unlisted, chrome-less page meant to be added as an OBS browser source. It is
not linked from the site and uses its own layout (~380px wide): the page background stays
transparent so only the widget shows, but the panel itself is a solid, alpha-free `bg-surface` —
a translucent background (`/95` etc.) reads as see-through on stream in OBS.

- Data arrives over `ws(s)://<host>/api/live-ladder/ws`.
- The server polls the top 5 once per second; every connected widget shares that one poller and
  polling stops when the last socket disconnects.
- Incremental `update` messages carry only changed ranks; a full `snapshot` is sent on connect and
  every 10 seconds.
- Player names use the account alias from the auth database (`account_alias`, set by the bot via
  `/alias set`), cached for 1 minute; characters without one fall back to the character name.
- At most 100 concurrent WebSockets; excess upgrades are rejected with `503` before the upgrade.
- `DATA_SOURCE=dummy` serves a drifting fixture ladder (`MockLadderTopService`) that simulates a
  rated game every 5-20 seconds, rotating forced rank swaps, top-5 knockouts and regular games.

`/live-ladder-tourney` is the same unlisted widget with a compact accent strip along the bottom
bound to the next scheduled tourney (`nextTournament()` from `lib/tournaments.json`, with its derived
`windowLabel`): it counts down to the start, shows the remaining time while live, and reads
"finished" afterwards. Without a scheduled tourney the strip is hidden.
Both pages share `components/LiveLadderTable.tsx`.

### Reverse proxy

The widget needs a real WebSocket upgrade. nginx (and nginx-based edges) strip hop-by-hop headers by
default, so the location that reaches the backend must forward them:

```nginx
proxy_http_version 1.1;
proxy_set_header Upgrade $http_upgrade;
proxy_set_header Connection $connection_upgrade;
```

A global `proxy_set_header Connection "";` (part of NixOS `recommendedProxySettings`) has to be
overridden per location; NixOS does that with `proxyWebsockets = true;`. Without these headers the
backend receives a plain GET and answers `426 Upgrade Required`, and the widget retries every 2
seconds. In the backend log that shows up as a warning mentioning the missing `Upgrade` header.

`AUTH_DB_URL` also has to reach the container (for example `podman --env=AUTH_DB_URL`); without it
the live ladder works but shows character names instead of aliases.

## Tourney banner OBS cover

`/tourney-banner` is an unlisted, full-frame 16:9 cover for the stream start, breaks and after-show:
event clock (CET), the tourney-day agenda with the running segment highlighted, and the previous
champions. It never shows the tourney name — only its number, day, window and format.

- Agenda and phase logic live in `lib/tourneyAgenda.ts`: 17:45 stream start, 17:59 bracket reset,
  18:00 tourney start, 18:00–20:15 gameplay stream, 20:15–21:00 spectator commentary, then a
  post-show state.
- Previous winners come from `lib/hallOfFame.ts`; the featured tourney is the next scheduled one
  from `lib/tournaments.json`, falling back to the latest finished one after the event. Everything
  is static code — no API calls, no database.
- The stage is a fixed 1920×1080 composition scaled to the browser source size and letterboxed by
  the solid `#0c0b0b` page background (no alpha, same trap as the live ladder widget).
- `?at=19:30` previews another phase of the day; the clock keeps ticking from there.

## Streamer zone

`/streamers` lists the affiliated Twitch channels from
`packages/backend/src/features/streamers/whitelist.ts`. The whitelist is static code, not a database
table. Live channels come first — promoted further when their stream title mentions "arenacraft"
(case-insensitive) — and offline channels follow at the bottom.

Status comes through one `StreamerStatusSource` interface with two implementations:

| Source                      | Selected by                | Behaviour                                                         |
| --------------------------- | -------------------------- | ----------------------------------------------------------------- |
| `DummyStreamerStatusSource` | `DATA_SOURCE=dummy`        | Fixtures covering featured, live and offline channels             |
| `TwitchStreamerStatusSource`| `DATA_SOURCE=mysql`        | Helix `GET /streams` + `GET /users`, app access token             |

`GET /api/streamers` keeps a one-minute snapshot; a page load reads through it, and the browser may
reuse the response for half a minute. There is no polling. Only the backend talks to Twitch, so the
client secret never reaches the browser.

For real status, register an app at <https://dev.twitch.tv/console/apps> and pass its credentials as
`TWITCH_CLIENT_ID` / `TWITCH_CLIENT_SECRET`. They are free and only need the client-credentials
grant. Without them production still renders the whitelist, but reports every channel offline
rather than inventing liveness.

## Armory

`/armory` lists every live (not deleted) character; `/armory/:name` is one character's page. Ladder
names, match participants and the index all link there. The name in the URL is case-insensitive
(normalized like the core: `kALVAX` -> `Kalvax`).

A character page shows:

- **Header**: level, race, class, active spec and guild; SoloQ rating, ladder rank, season record,
  average item level (the in-game formula over 17 slots) and the talent point split.
- **Equipment**: the in-game paperdoll. Hovering an item shows Wowhead's tooltip with the real
  enchant, gems, extra socket and active set bonuses.
- **Talents**: both specs on dual-spec characters, full trees with ranks, glyphs, and a link to
  Wowhead's talent calculator with the same build.
- **Recent SoloQ matches**: the last 20 decided matches from the arena replays (`arena_replay`),
  with both teams, arena, length and the `.replay <id>` command to watch them in game.

Data sources:

- Everything about the character comes from the characters database (`characters`,
  `character_inventory`, `item_instance`, `character_talent`, `character_glyphs`, `guild*`,
  `arena_team*`, `arena_replay*`).
- The site has no world database, so item names, quality, icons and item levels come from
  Wowhead's WotLK tooltip API (`WowheadItemInfoSource`). Each item is requested once and cached for
  the life of the process; failures render the item as `Item #id` and are retried after 10 minutes.
  `DATA_SOURCE=dummy` uses fixture item data instead and makes no requests.
- Talent trees, talent names and icons, gem enchantment -> gem item and glyph ids come from client
  data, baked into `packages/backend/src/features/armory/generated/armoryData.ts` by
  `bun scripts/gen_armory_data` (repo root). Regenerate it from `data/dbc` when the client data or
  `item_template` changes.
- In the browser, icons load from Wowhead's CDN (`wow.zamimg.com`) and the armory page loads
  Wowhead's tooltip script for hover tooltips.

Profiles and the index are cached for 30 seconds.

## Assets

- Hero art, the Archivo subset and class icons live in `packages/web/src/assets/`.
- Class icons come from `brutaliccus/ClassicWoWClassIcons_Circle_HighRes`, resized to 96px WebP.
  That set has no Death Knight, so `death-knight.svg` is a VTracer vectorization of the WotLK
  class icon, clipped to the same circular frame.

## Development

```bash
bun install
bun run dev
```

- Web: http://localhost:5173
- Backend: http://localhost:8080
- Vite proxies `/api` to the backend.

Local development defaults to `DATA_SOURCE=dummy`, an in-memory fixture ladder. No database is
required: having Bun installed is enough.

## Data sources

The data source is chosen once at startup and injected through the `LadderRepository` interface.

| `DATA_SOURCE`     | Behaviour                                                                             |
| ----------------- | ------------------------------------------------------------------------------------- |
| `dummy` (default) | In-memory fixtures in `packages/backend/src/features/ladder/DummyLadderRepository.ts` |
| `mysql`           | Read-only MySQL query via `CHARACTER_DB_URL`                                          |

```bash
DATA_SOURCE=mysql \
CHARACTER_DB_URL=mysql://ladder:password@localhost:3306/acore_characters \
bun run dev:backend
```

Use a SELECT-only database account. The ladder reads `characters`, `arena_team`,
`arena_team_member`, and `character_soloq_role`; the armory also reads `character_inventory`,
`item_instance`, `character_talent`, `character_glyphs`, `guild`, `guild_member`, `arena_replay` and
`arena_replay_player`. Set `AUTH_DB_URL` as well to read the bot-managed
`account_alias` table for the live ladder widget (character names are used without it).

## Configuration

| Variable            | Default            |                                                |
| ------------------- | ------------------ | ---------------------------------------------- |
| `DATA_SOURCE`       | `dummy`            | `dummy` or `mysql`                             |
| `CHARACTER_DB_URL`  | required for mysql | `mysql://user:pass@host:3306/acore_characters` |
| `AUTH_DB_URL`       | unset              | optional auth DB URL for `account_alias`       |
| `HOST` / `PORT`     | `0.0.0.0` / `8080` |                                                |
| `LADDER_SIZE`       | `200`              | 1-200 rows                                     |
| `CACHE_TTL_SECONDS` | `30`               | snapshot cache TTL                             |
| `DB_TIMEOUT_MS`     | `3000`             | per-query timeout                              |
| `CORS_ORIGINS`      | unset              | comma-separated allowed origins                |
| `TWITCH_CLIENT_ID`  | unset              | Twitch app client ID (see "Streamer zone")     |
| `TWITCH_CLIENT_SECRET` | unset           | Twitch app client secret, set together with the ID |

The production image sets `DATA_SOURCE=mysql`; supply `CHARACTER_DB_URL` at deploy time.

## Build

```bash
bun run build:common
bun run build:web
bun run build:backend
```

`packages/backend/build.ts` copies the web build into `dist/public`, so the backend serves the
SPA and the API from one process.

## Project structure

- `packages/common`: shared domain types, valibot contracts, and the fetch client.
- `packages/backend`: Hono API, DI container, ladder repository implementations.
- `packages/web`: single Vite SPA entrypoint (`src/main.tsx`).