-- Combat rogue talent slot swap: Fleshripper (91311) moves from the 51-point
-- Killing Spree slot (Talent.dbc row 2076) to the Blade Flurry slot (row 1703),
-- and Smoke Bomb (91000) moves up to row 2076. Characters that spent points in
-- either old slot keep the spells in `character_talent`; delete them so the
-- points are refunded and the talents can be re-picked in their new positions.
DELETE FROM `character_talent` WHERE `spell` IN (91311, 91000);
