---
name: log-donation
description: Record a donation/pledge in Arenacraft's website fundraiser log (tournaments.json) and verify it renders.
---

# Log a donation

Use this when someone reports a donation that should appear on the site's
`/donate` pledge log (and the `/donate-obs` widget, which shares the data).

## Where the data lives

Public pledges are static data in:

`apps/site/packages/web/src/lib/tournaments.json`

Find the currently open fundraiser under the tournament's `funding` record
(the tournament whose `funding.pledges` is active; normally the featured
upcoming tourney). `funding.pledges` is a list of `Pledge` objects defined in
`apps/site/packages/web/src/lib/tournaments.ts`:

```ts
export type Pledge = {
  id: string;
  amount: number;
  pledgedAt: string;
} & ({ name: string; wowClass: string } | { name: null });
```

- `id`: lowercase unique slug, e.g. `<name>-1`, `<name>-2` for repeat donors,
  or `anonymous-N` for anonymous pledges. Keep it stable; it is the React key.
- `amount`: whole euros as a JSON number (no currency string).
- `pledgedAt`: ISO 8601 timestamp **with a UTC offset**, e.g.
  `2026-12-27T15:54:13+01:00`. Use the actual local time
  (`TZ=Europe/Warsaw date -Iseconds`) at the moment the donation is logged.
- Named donor: set `name` to the donor's display name and include
  `wowClass` using the exact class name (e.g. `"Mage"`, `"Shaman"`). If the
  class is unknown, ask; don't guess.
- Anonymous donor: set `"name": null` and **omit `wowClass`** entirely. The
  site renders "Anonymous" with an undisclosed-class badge.

Do not edit `PAST_PRIZES` or any other generated/derived file; the donate page
computes totals from `funding.pledges` automatically.

## Steps

1. Confirm the target fundraiser in `apps/site/packages/web/src/lib/tournaments.json`.
2. Append the pledge object to its `funding.pledges` array (preserve the
   existing JSON formatting; newest entries belong at the end — the page sorts
   by `pledgedAt`).
3. Run the web typecheck to catch schema mistakes:

   ```sh
   cd apps/site && bun run typecheck
   ```

4. Optionally verify in the running dev server at `http://localhost:5173/donate`
   (or `/donate-obs`): the pledge total should increase and the entry should
   appear in the pledge log.

## Notes

- Check the commit history / existing entries for naming style before adding a
  new slug; never reuse an `id` already in the list.
- Only touch the site data for the donation; unrelated PTR/gameplay changes
  are out of scope.
