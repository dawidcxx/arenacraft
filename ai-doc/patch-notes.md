# Patch notes

The public `/patch-notes` page is a hand-authored changelog. General comes first,
followed by Trinkets, Racials, and the class and specialization sections. The site reads the static entries in
`apps/site/packages/web/src/lib/patchNotes.ts` and renders them in
`apps/site/packages/web/src/pages/PatchNotesPage.tsx`. Keep the site independent
of core data at build and run time.

## Updating the page

1. Read the relevant `src/dbc-overlay/zon/Spell.zon` and `Talent.zon` records
   together. Use the spell for effects and values, and the talent row for
   placement, replacements and prerequisites. Check `GlyphProperties.zon`,
   `Item.zon` and `SkillLineAbility.zon` if relevant.
2. Cross-check `ai-doc/server_side_balance.md` and the referenced core code
   for mechanics the client records do not encode. When an overlay comment
   or tooltip disagrees with behavior, describe what players experience.
3. Update the relevant section or add a new one with a stable anchor
   (for example `combat-rogue`). The table of contents is built from the
   sections. Keep spell names and concrete changes up front; use nested
   bullets for conditions that matter in play. Fold supporting spell rows
   into the main ability and leave internal IDs out of the copy.
4. Put the rationale in the section’s optional `designNote`. Use the
   designers’ wording or review an inferred draft with them. Keep it about
   how players use or play against the changes.
5. From `apps/site`, run `bun --filter @arenacraft/web typecheck`. With the dev
   server running, check the page and the direct link to the section.
