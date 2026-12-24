-- Vampiric Touch dispel backlash: 170% direct spell-power scaling.
UPDATE `spell_bonus_data` SET `direct_bonus` = 1.7 WHERE `entry` = 64085;
