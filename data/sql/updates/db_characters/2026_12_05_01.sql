-- Sacred Cleansing (Talent.dbc row 2190) replaces the stock Holy paladin
-- Sacred Cleansing. Characters that spent points in the old ranks keep
-- 53551/53552/53553 in `character_talent`; the loader drops stale rows, and
-- this removes them up front so the points are refunded immediately.
DELETE FROM `character_talent` WHERE `spell` IN (53551, 53552, 53553);
