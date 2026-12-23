-- Ashamane's Fall local prototype (map 1552, arena type 31).
DELETE FROM `gameobject_template_addon` WHERE `entry` IN (250430, 250431);
INSERT INTO `gameobject_template_addon` (`entry`, `faction`, `flags`, `mingold`, `maxgold`, `artkit0`, `artkit1`, `artkit2`, `artkit3`) VALUES
(250430, 1375, 32, 0, 0, 0, 0, 0, 0),
(250431, 1375, 32, 0, 0, 0, 0, 0, 0);

DELETE FROM `gameobject_template` WHERE `entry` IN (250430, 250431);
INSERT INTO `gameobject_template` (`entry`, `type`, `displayId`, `name`, `IconName`, `castBarCaption`, `unk1`, `size`, `Data0`, `Data1`, `Data2`, `Data3`, `Data4`, `Data5`, `Data6`, `Data7`, `Data8`, `Data9`, `Data10`, `Data11`, `Data12`, `Data13`, `Data14`, `Data15`, `Data16`, `Data17`, `Data18`, `Data19`, `Data20`, `Data21`, `Data22`, `Data23`, `AIName`, `ScriptName`, `VerifiedBuild`) VALUES
(250430, 0, 19000, 'Ashamane Root Gate 1', '', '', '', 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, '', '', 12340),
(250431, 0, 19000, 'Ashamane Root Gate 2', '', '', '', 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, '', '', 12340);

DELETE FROM `game_graveyard` WHERE `ID` IN (1900, 1901);
INSERT INTO `game_graveyard` (`ID`, `Map`, `x`, `y`, `z`, `Comment`) VALUES
(1900, 1552, 3539.7861, 5488.558, 323.61755, 'Ashamane\'s Fall - Gold start'),
(1901, 1552, 3548.5562, 5584.648, 323.60336, 'Ashamane\'s Fall - Green start');

DELETE FROM `battleground_template` WHERE `ID` = 31;
INSERT INTO `battleground_template` (`ID`, `MinPlayersPerTeam`, `MaxPlayersPerTeam`, `MinLvl`, `MaxLvl`, `AllianceStartLoc`, `AllianceStartO`, `HordeStartLoc`, `HordeStartO`, `StartMaxDist`, `Weight`, `ScriptName`, `Comment`) VALUES
(31, 0, 5, 10, 80, 1900, 1.6163493, 1901, 4.7186794, 0, 1, '', 'Ashamane\'s Fall (arena)');
