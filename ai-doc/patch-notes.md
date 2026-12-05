# Patch notes

The public `/patch-notes` page on the site lists the player-facing Arenacraft
spell customizations: changed and added spells, reworked talents, custom glyphs
and custom items. The page is split into three sections:

- **Class changes** — `kind: "ability"` and `kind: "talent"` entries, grouped by
  `wowClass` (only classes with changes appear).
- **Glyph changes** — `kind: "glyph"` entries.
- **Item changes** — `kind: "item"` entries. The section shows an empty state
  while there are no custom items.

The page is intentionally **static**. `apps/site` must not read the core repo,
`src/dbc-overlay/zon/*.zon`, `data/sql`, or the generated armory data at build or
run time. The site carries a hand-authored copy in:

- data: `apps/site/packages/web/src/lib/patchNotes.ts`
- page: `apps/site/packages/web/src/pages/PatchNotesPage.tsx`
- route/nav: `apps/site/packages/web/src/App.tsx`,
  `apps/site/packages/web/src/lib/site.ts`

An LLM updates the page by reading the overlays in this repo and editing the
static entries. Never add a generator, a sync script, or a workspace dependency
on the core.

## Sources, in reading order

Read the comments, not just the record keys. The `.zon` files document the intent
behind each row; the comments are the source of truth for what the change does.

1. `src/dbc-overlay/zon/Spell.zon` — every spell-level change and every custom
   spell. This is the main file.
   - Find record starts: `grep -n '// 0 Id' src/dbc-overlay/zon/Spell.zon`
   - Read the section comments: `grep -n '^\s*//' src/dbc-overlay/zon/Spell.zon`
   - Then read the surrounding block for each entry. Comments name the spell,
     ids, old/new values and often the core file that implements the behavior.
2. `src/dbc-overlay/zon/Talent.zon` — talent-slot replacements and repointed
   rank lists. A talent may also change a spell in `Spell.zon`; report it as the
   talent the player sees, not only as a raw spell row.
3. `src/dbc-overlay/zon/Item.zon`,
   `src/dbc-overlay/zon/GlyphProperties.zon` and
   `src/dbc-overlay/zon/SkillLineAbility.zon` — custom items, glyphs, and the
   spellbook tab for added class abilities.
4. `src/dbc-overlay/zon/SpellIcon.zon` and the `SpellVisual*` files — visual
   support. Do not create separate patch-note entries for icons or visuals;
   fold them into the spell/glyph entry if they matter to the player.
5. Cross-check intent and availability:
   - `ai-doc/dbc-overlay.md` — the full overlay reference, talent replacement
     workflow, id allocation.
   - `ai-doc/custom-items.md` — items and glyph chains.
   - `ai-doc/server_side_balance.md` — server-side tweaks and the PTR/dev-realm
     notes. If a change is documented as PTR-only there, keep `ptr: true` in
     the entry (metadata only; the page does not render a PTR badge).
   - `src/game/Arenacraft/DevRealm.hpp`, `StartingSpells.cpp` and
     `Arenacraft/npcs/ItemVendor.cpp` — the actual `isDevRealm()` gates.
6. `ai-doc/spell-backport-playbook.md` and `ai-doc/client-spell-porting.md` —
   background only. Do not copy their internal ids into the page.

## What belongs on the page

Include, once per player-facing change:

- **Added spells** — a new custom spell such as Stampeding Roar, Leap of Faith,
  Holy Ward or Smoke Bomb.
- **Changed spells** — an existing stock spell whose values, effects or tooltip
  changed, such as Hunger For Blood, Prayer of Healing or Tidal Force.
- **Talents** — a talent whose slot now grants a different spell, or whose
  existing ranks were reworked, such as Holy Affinity replacing Spirit of
  Redemption or Divine Providence.
- **Items** — a custom item, usually as part of its glyph entry.
- **Glyphs** — the glyph item plus its `GlyphProperties` row and effect spell,
  as one entry.

Keep internal rows out of the page as separate entries. Fold them into the
feature they support:

| Internal rows | Belongs to |
|---------------|------------|
| `91001`, `91011`, `91012` | Smoke Bomb visuals / range rings |
| `91120`, `91121` | Surge of Light |
| `91131`, `91132` | Holy Affinity |
| `91140`, `91141` | Archangel's Prayer / Archangel |
| `91142` | Divine Providence (Healing Remnant) |
| `91143`, `91144`, `1000`, `57000` | Glyph of Powershot (one entry) |
| `91200`, `91201` | Ancestral Winds (one entry) |
| `19434`, `20900`-`20904`, `27065`, `49049`, `49050` | Aimed Shot cast-bar fix supporting Glyph of Powershot |

Do not list `SpellVisual`, `SpellVisualKit`, `SpellVisualEffectName`,
`SpellVisualKitModelAttach` or `SpellIcon` rows as their own notes. They are
plumbing.

Do not turn the page into a `server_side_balance.md` dump. That doc is the
internal tuning registry. If a server-side change has a player-visible spell
effect (for example Tidal Force), add a short entry for that spell; leave pure
core mechanics out unless they are already part of a spell entry.

## Entry schema

`PATCH_NOTES` is a flat array. The page derives the class sections from the data,
so adding a new class does not require a page change.

```ts
{
  id: "holy-ward",                  // stable slug, React key only
  name: "Holy Ward",                // player-facing name
  kind: "talent",                   // "ability" | "talent" | "item" | "glyph"
  status: "reworked",               // "new" | "changed" | "reworked"
  wowClass: "Priest",               // exact ClassIcon key
  spec: "Holy",                     // or null when not spec-specific
  ptr: true,                        // optional metadata; not rendered
  ids: [91130],                     // every id this entry covers, ascending
  idLabel: "Spell IDs",             // optional caption; use for mixed item/glyph ids
  summary: "One sentence a player can skim.",
  changes: [
    "Instant, 30 sec cooldown, no global cooldown.",
    "Grants loss-of-control and silence immunity for 1 sec.",
  ],
}
```

Rules:

- `kind`: use `talent` when the entry is about a talent-slot change, even if it
  introduces a new spell. Use `ability` for a custom/standalone spell. Use
  `glyph` for a glyph (and its item) and `item` for a plain custom item.
- `status`: `new` for an added spell/item/glyph, `changed` for a value/text
  tweak to something that already existed, `reworked` for a redesign or a
  talent-slot replacement.
- `ptr`: set only when the content is limited to the PTR/dev realm, either
  because it is gated on `arenacraft::isDevRealm()` or because the docs call it
  PTR-only. The page keeps this as metadata and does not render a badge; remove
  the flag when the change reaches production. Do not guess: check the code
  paths named above.
- `ids`: sort ascending, deduplicate, and include every id a reader would need
  to find the change in the DBC overlay. For a glyph include the item id, the
  `GlyphProperties` id and the effect/on-use spell ids.
- `summary` and `changes`: player-facing language. State the actual numbers and
  duration/cooldown changes. Avoid C++ class names, file paths, enum names and
  internal DBC field numbers; those belong in `ai-doc/`.
- Keep entries in the array grouped by class, in the order Druid, Hunter,
  Mage, Paladin, Priest, Rogue, Shaman, Warlock, Warrior, Death Knight (only
  classes with changes appear). Within a class, put the headline talent
  reworks first and value tweaks last.

## Workflow

1. Read the overlays and the cross-check docs above.
2. Diff the current data against the overlays:
   `bun --filter @arenacraft/web typecheck` from `apps/site` only checks types;
   compare the entries and ids by hand.
3. Edit `apps/site/packages/web/src/lib/patchNotes.ts`.
4. If the change introduces a new class section, nothing else is needed — the
   page derives classes from the array.
5. Run from `apps/site`:

   ```sh
   bun --filter @arenacraft/web typecheck
   ```

6. If a dev server is running, open `http://localhost:5173/patch-notes` and
   check the new card, the class filter and the counts.

## Worked example: a new custom spell

Suppose `Spell.zon` gains a new Shaman ability `91202` with a buff `91203`, is
added to the Restoration tab by `SkillLineAbility.zon`, and is gated on the dev
realm.

1. Add one `ability` entry, not two: the buff is part of the same feature.
2. Set `ids: [91202, 91203]`, `wowClass: "Shaman"`, `spec: "Restoration"`.
3. Set `ptr: true` if the `isDevRealm()` gate is real; it is metadata only,
   `status: "new"`.
4. Write the summary from the block comment in `Spell.zon`, with the cast time,
   cooldown, duration and any percentages.
5. Fold the `SkillLineAbility` row and any icon/visual row into the same entry;
   do not create notes for them.
