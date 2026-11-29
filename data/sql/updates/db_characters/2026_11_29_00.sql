-- Empowered Renew (Talent.dbc row 1902) was replaced by Embraced by the Flame
-- (91004-91006). Characters that spent the point before the swap still have the
-- old rank spell (63534/63542/63543) in `character_talent`. Loading such a row
-- used to assert in Player::_LoadTalents and crash the worldserver; the core
-- now drops stale rows on login, and this cleans them up front as well.
DELETE FROM `character_talent` WHERE `spell` IN (63534, 63542, 63543);
