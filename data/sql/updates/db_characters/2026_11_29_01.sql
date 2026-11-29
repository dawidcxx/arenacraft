-- Priest Holy talent rework (PTR): three Talent.dbc rows now point at custom
-- spells. Characters that spent the old ranks keep them in `character_talent`;
-- the loader drops stale rows, and this removes them up front so the points are
-- refunded immediately.
--   row 1561: Spirit of Redemption (20711) -> Holy Mastery (91100)
--   row 1637: Lightwell (724) -> Leap of Faith (91003)
--   row 1815: Circle of Healing (34861) -> Archangel's Prayer (91110)
DELETE FROM `character_talent` WHERE `spell` IN (20711, 724, 34861);
