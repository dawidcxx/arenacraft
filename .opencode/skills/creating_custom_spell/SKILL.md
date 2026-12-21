---
name: creating_custom_spell
description: Create or backport Arenacraft 3.3.5 spells and talents, including gameplay, DBC overlays, and spellbook grants.
---

# Creating a custom spell

Run commands from the repo root in `nix develop`. Start with
`ai-doc/spell-backport-playbook.md` and the relevant sections of
`ai-doc/client-spell-porting.md`. Use `custom_spell_animation` only when the
spell needs original animated assets.

## Plan the cast and find a stock template

1. Establish how players learn it, who and what it can target, duration,
   cooldown/GCD, and what ends or cleans up the effect. Identify the spells
   that own the cast, aura, and any triggered effects before making changes.
2. Query a **clean** 3.3.5 DBC for the closest effect and targeting shape.
   Check every new ID against both the clean table and its `.zon`; check
   `SkillLineAbility` row IDs separately from the spell IDs in field 2.
   Use `resources-tool dbc-dump` with exact IDs and projected fields. Use
   `--new-id` together with `--zon-through` to seed a new `Spell` row, then
   review inherited flags, family masks, targets, triggers, and locale strings.
   For an existing ID, edit its owning overlay row rather than cloning it.
3. Keep client-visible values and tooltip text in DBC overlays; reuse stock
   icons, visuals, forms, and mechanics where possible. Follow any stock
   form's apply **and** remove hooks before reuse. An effect that looks right
   can still carry death, linked auras, class restrictions, or cleanup logic.
   Put gameplay that the DBC cannot express directly in the core. For an
   always-known class spell, use `CustomClassSpells` in
   `src/game/Arenacraft/StartingSpells.cpp` so new and existing level-80
   characters get it. For a test-only spell, use `.learn <id>` on the test
   character. Give the spell a matching `SkillLineAbility.zon` row
   if it belongs in a class tab. For talents, follow the talent replacement
   procedure in `ai-doc/dbc-overlay.md`.

## Verify the spell

Build once with `zig build ac dbc-overlay-test`. For client-visible changes,
apply `./zig-out/bin/ac dbc-overlay "$stage/dbc"` to a clean staged copy.
Query the merged spell, spellbook or talent mapping, and linked rows by ID.
Check the actual duration in `SpellDuration.dbc` when a spell uses a duration
index.

For in-client testing, use the normal grant path on a new character and an
existing character after relog, then check the spellbook, tooltip, cast,
invalid targets, cooldown, and cleanup. For Spirit of Redemption, use an
injured priest with a friendly target and a hostile player: confirm rooting,
ally Holy healing, frozen HP despite damage and healing, and a living priest
who can move again after 8 seconds. Verify that entering the form does not
count as an arena death. Report what you verified and what still needs an
in-client test.
