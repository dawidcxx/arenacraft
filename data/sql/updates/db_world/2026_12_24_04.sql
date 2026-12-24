-- Disengage no longer requires the Hunter to be in combat.
DELETE FROM `spell_script_names` WHERE `spell_id` = 781 AND `ScriptName` = 'spell_hun_disengage';
