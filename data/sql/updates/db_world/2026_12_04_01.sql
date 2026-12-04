-- DB update 2026_12_04_00 -> 2026_12_04_01
--
-- Archangel's Resolve (91141) is applied by Archangel's Grace (91140) after the
-- heal lands, exactly like Ardent Defender's 66235 -> 66233 link. That is the
-- path that sends SpellVisual 41 and plays the pillar of light.

DELETE FROM `spell_linked_spell` WHERE `spell_trigger` = 91140 AND `spell_effect` = 91141;
INSERT INTO `spell_linked_spell` (`spell_trigger`, `spell_effect`, `type`, `comment`) VALUES
  (91140, 91141, 0, 'Archangel''s Resolve');
