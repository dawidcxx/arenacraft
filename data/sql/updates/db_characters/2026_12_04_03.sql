-- Combat rogue talent row 1707 (Talent.dbc) was replaced with Death Mark
-- (91012) instead of Nerves of Steel (31130/31131). Characters that spent
-- points before the swap still have those spells in `character_talent`; the
-- core drops the stale rows on login and refunds the points, and this removes
-- them up front as well.
DELETE FROM `character_talent` WHERE `spell` IN (31130, 31131);
