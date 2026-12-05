-- Combat rogue Riposte talent (Talent.dbc row 301) was replaced with Smoke
-- Bomb (91000). Characters that spent the point before the swap still have
-- 14251 in `character_talent`; the core drops the stale row on login and
-- refunds the point, and this removes it up front as well.
DELETE FROM `character_talent` WHERE `spell` = 14251;
