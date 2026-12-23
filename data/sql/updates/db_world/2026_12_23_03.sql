-- Align Ashamane's Fall starts with the corrected root gates.
UPDATE `game_graveyard`
SET `x` = 3539.4526, `y` = 5475.986, `z` = 325.48502
WHERE `ID` = 1900 AND `Map` = 1552;

UPDATE `game_graveyard`
SET `x` = 3548.1653, `y` = 5601.01, `z` = 325.22617
WHERE `ID` = 1901 AND `Map` = 1552;

UPDATE `battleground_template`
SET `AllianceStartO` = 1.16071, `HordeStartO` = 4.75812
WHERE `ID` = 31;
