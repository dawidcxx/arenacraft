-- Combustion (91430): start the 5-stack buff at full stacks.
DELETE FROM `spell_script_names` WHERE `spell_id` = 91430 AND `ScriptName` IN ('spell_mage_combustion', 'spell_mage_combustion_test');
INSERT INTO `spell_script_names` (`spell_id`, `ScriptName`) VALUES (91430, 'spell_mage_combustion');

-- Custom glyph items: Glyph of Fireball (57004) and Glyph of Combustion
-- (57005). Client Item.dbc rows live in Item.zon; the glyph chain uses
-- GlyphProperties 1004/1005 and passive auras 91432/91434. These use new
-- custom item ids; stock Glyph of Fireball (42739) is left untouched.
DELETE FROM `item_template` WHERE `entry` IN (57004, 57005);
INSERT INTO `item_template` VALUES
(57004, 16, 8, 0, 'Glyph of Fireball', 58830, 1, 64, 0, 1, 400, 100, 0, 128, 2147483647, 80, 80, 0, 0, 0, 0, 0, 0, 0, 0, 20, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 91431, 0, -1, 0, 0, 0, 0, 0, 0, 0, 0, -1, 0, -1, 0, 0, 0, 0, -1, 0, -1, 0, 0, 0, 0, -1, 0, -1, 0, 0, 0, 0, -1, 0, -1, 0, '', 0, 0, 0, 0, 0, 4, 0, 0, 0, 0, 0, 0, 0, 0, 16, 0, 0, 0, 0, 0, 0, 0, 0, 0, -1, 0, 0, 0, 0, '', 0, 0, 0, 0, 0, 12340),
(57005, 16, 8, 0, 'Glyph of Combustion', 58830, 1, 64, 0, 1, 400, 100, 0, 128, 2147483647, 80, 80, 0, 0, 0, 0, 0, 0, 0, 0, 20, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 91433, 0, -1, 0, 0, 0, 0, 0, 0, 0, 0, -1, 0, -1, 0, 0, 0, 0, -1, 0, -1, 0, 0, 0, 0, -1, 0, -1, 0, 0, 0, 0, -1, 0, -1, 0, '', 0, 0, 0, 0, 0, 4, 0, 0, 0, 0, 0, 0, 0, 0, 16, 0, 0, 0, 0, 0, 0, 0, 0, 0, -1, 0, 0, 0, 0, '', 0, 0, 0, 0, 0, 12340);
