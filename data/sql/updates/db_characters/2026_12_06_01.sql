-- Combat rogue talent row 206: Improved Kick (13754/13867) is replaced with
-- Improved Sap (91316/91317). Characters that spent points in Improved Kick
-- keep the old rank spell in `character_talent`; the loader drops the stale
-- row on login and refunds the point, and this removes it up front as well.
DELETE FROM `character_talent` WHERE `spell` IN (13754, 13867);
