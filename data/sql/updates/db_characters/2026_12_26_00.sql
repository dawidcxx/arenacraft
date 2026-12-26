-- Combustion (Talent.dbc row 36) now grants 91430 instead of stock 11129.
-- Refund the old talent point, remove old/preview spellbook entries, and keep
-- action-bar buttons working on the new spell.
DELETE FROM `character_talent` WHERE `spell` = 11129;
DELETE FROM `character_spell` WHERE `spell` IN (11129, 28682, 91430);
UPDATE `character_action` SET `action` = 91430 WHERE `type` = 0 AND `action` = 11129;
