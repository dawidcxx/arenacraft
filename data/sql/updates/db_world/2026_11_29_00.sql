-- DB update 2026_11_11_01 -> 2026_11_29_00
--
-- Embraced by the Flame (91004-91006): Holy Fire's damage-over-time effect also
-- applies the talent's armor-reduction debuff (91007-91009). The script only
-- acts when the caster has the talent; without the DBC rows it does nothing.

DELETE FROM `spell_script_names` WHERE `spell_id` = -14914 AND `ScriptName` = 'spell_pri_embraced_by_the_flame';
INSERT INTO `spell_script_names` (`spell_id`, `ScriptName`) VALUES
  (-14914, 'spell_pri_embraced_by_the_flame');
