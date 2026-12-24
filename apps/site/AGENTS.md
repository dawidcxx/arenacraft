# AGENTS.md

## Dev server

Assume a dev server is already running at `http://localhost:5173` (Vite HMR) and the backend at
`http://localhost:8080`. Prompt the user to run `bun run dev` if not.

`bun run dev` starts:

- `bun run dev:backend` — Hono API server on `:8080`
- `bun run dev:web` — Vite dev server (TSX served directly, HMR)
- `bun run dev:common` — watch-mode rebuild of `packages/common`

The Vite dev server proxies `/api` to the backend.

## Data source

`DATA_SOURCE=dummy` (the default in `packages/backend/.env.local`) serves an in-memory fixture
ladder, so frontend work needs no database. `DATA_SOURCE=mysql` selects the read-only MySQL
repository and requires `CHARACTER_DB_URL`.

Repository selection happens in `packages/backend/src/container.ts`. Both implementations satisfy
`LadderRepository` in `packages/backend/src/features/ladder/LadderRepository.ts`.

The streamer zone (`/streamers`) follows the same split through `StreamerStatusSource`:
`DATA_SOURCE=dummy` serves fixtures (`DummyStreamerStatusSource`), while `mysql` uses Twitch Helix
(`TwitchStreamerStatusSource`) and lists the static whitelist as offline when
`TWITCH_CLIENT_ID`/`TWITCH_CLIENT_SECRET` are absent. The whitelist lives in code
(`features/streamers/whitelist.ts`), not in the database.

## Adding a feature

Follow `docs/domain-modeling-playbook.md` first, then `docs/backend-feature-playbook.md`.

- Shared contract and domain types: `packages/common/src/api` and `packages/common/src/domain`.
- Backend feature: `packages/backend/src/features/{domain}`; bind the API class in
  `packages/backend/src/container.ts` and mount it in `HttpServer.buildRoutes()`.
- Frontend: single entrypoint at `packages/web/src/main.tsx`; API clients live in
  `packages/web/src/lib/apis.ts`.

## Routing

The frontend is one SPA served from `index.html`; client-side routes are `/`, `/tournaments`, `/donate`,
`/ladder`, `/streamers`, `/armory`, `/armory/:name`, `/patch-notes`, `/addons` and `/hall-of-fame`
(React Router in `packages/web/src/App.tsx`). Unknown non-asset paths
fall back to `index.html` in `packages/backend/src/lib/serveStaticAssets.ts`, so deep links work.
Pages live in `packages/web/src/pages/`, shared UI in `packages/web/src/components/`, and design
tokens (Archivo font, colors) in `packages/web/src/global.css`.

The `/donate` fundraiser and public pledge log are maintained in the relevant tournament's
`funding` record in `packages/web/src/lib/tournaments.json`. Record `pledgedAt` as an ISO timestamp
with a UTC offset. Set a pledge's `name` to `null` to list it anonymously; omit `wowClass` for those
entries.

`/donate-obs` is the transparent fundraiser browser source linked from the bottom of `/donate`.
It renders outside `SiteLayout` and shares the public page's fundraiser data and progress bar.

`/patch-notes` is static data in `packages/web/src/lib/patchNotes.ts`, rendered by
`pages/PatchNotesPage.tsx`. It is a hand-maintained copy of the core's spell/talent/glyph/item
customizations: do not generate it from the core repo or add a build-time dependency on
`src/dbc-overlay/`. Follow the core repo's `ai-doc/patch-notes.md` when updating it.

`/live-ladder` is an unlisted OBS widget rendered outside `SiteLayout`. It talks to
`/api/live-ladder/ws` (`packages/backend/src/features/liveLadder/`), is not linked from the site,
and must stay that way. `/live-ladder-tourney` is its unlisted sibling: same table
(`components/LiveLadderTable.tsx`) plus a compact tourney reminder strip at the bottom, clocked by
`nextTournament()` from `lib/tournaments.json` (hidden when nothing is scheduled).

`/tourney-banner` is the unlisted full-frame 16:9 OBS cover (event clock, tourney-day agenda,
previous winners) for stream start/breaks/after-show. It renders outside `SiteLayout`, is never
linked, shows the tourney number but not the name, and is static data only (`lib/tourneyAgenda.ts`,
`lib/hallOfFame.ts`, `lib/tournaments.json`). `?at=HH:MM` previews a phase.

`/overlay/:token` is the personal OBS overlay of one streamer, also outside `SiteLayout` and
unlinked. The token comes from the Discord bot's `/overlay` command (auth DB `account_overlay`);
the page polls `/api/overlay/:token` (`packages/backend/src/features/playerOverlay/`), which reads
the character's SoloQ history from the core's arena replays (`arena_replay`). With
`DATA_SOURCE=dummy`, open `/overlay/dummyoverlaytoken000000000000000`.

## Armory

`/armory` and `/armory/:name` (`packages/backend/src/features/armory/`). Character data comes from
the characters DB through `ArmoryRepository` (`DummyArmoryRepository` reuses the ladder fixtures, so
every dummy ladder name has a page, e.g. `/armory/Kalvax`). Item names/icons come from
`ItemInfoSource`: Wowhead's tooltip API in production, fixtures with `DATA_SOURCE=dummy`. Talent
trees, gems and glyphs are a generated table (`generated/armoryData.ts`, `bun scripts/gen_armory_data`
from the repo root): never edit it by hand.

## Frontend config

The frontend has no runtime config. Configuration is backend-only (`DATA_SOURCE`,
`CHARACTER_DB_URL`, `HOST`, `PORT`, etc.); the browser talks to the same-origin `/api` proxy.
