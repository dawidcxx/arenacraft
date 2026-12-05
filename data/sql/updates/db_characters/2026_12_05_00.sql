-- Ancestral Winds (Talent.dbc row 1697) replaces Restoration Improved Chain
-- Heal. Characters that spent points in the old ranks keep 30872/30873 in
-- `character_talent`; the loader drops stale rows, and this removes them up
-- front so the points are refunded immediately.
DELETE FROM `character_talent` WHERE `spell` IN (30872, 30873);
