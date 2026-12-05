-- Combat talent swap: Smoke Bomb (91000) moved from the Riposte slot to the
-- Weapon Expertise slot, and Weapon Expertise (30919/30920) moved to the
-- Riposte slot. Characters that spent points in either old slot keep the rank
-- spells in `character_talent`; delete them so the points are refunded and the
-- talents can be re-picked in their new positions. Riposte itself (14251) is
-- removed by 2026_12_04_01.sql.
DELETE FROM `character_talent` WHERE `spell` IN (91000, 30919, 30920);
