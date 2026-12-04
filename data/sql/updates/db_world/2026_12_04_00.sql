-- DB update 2026_11_29_00 -> 2026_12_04_00
--
-- Archangel (91010, PTR Archangel's Prayer): the buff gains a school-absorb
-- effect that saves the target from a killing blow, healing them for 20% of
-- maximum health. spell_pri_archangel also applies Archangel's Resolve (91141)
-- for 2 min so the save cannot repeat, and that debuff carries Ardent
-- Defender's pillar-of-light visual (SpellVisual 41).

DELETE FROM `spell_script_names` WHERE `spell_id` = 91010 AND `ScriptName` = 'spell_pri_archangel';
INSERT INTO `spell_script_names` (`spell_id`, `ScriptName`) VALUES
  (91010, 'spell_pri_archangel');
