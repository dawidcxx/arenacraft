-- Combat rogue 51-point talent (Talent.dbc row 2076) was replaced with
-- Fleshripper (91311) instead of Killing Spree (51690). Characters that spent
-- the point before the swap still have 51690 in `character_talent`; the core
-- drops the stale row on login and refunds the point, and this removes it up
-- front as well.
DELETE FROM `character_talent` WHERE `spell` = 51690;
