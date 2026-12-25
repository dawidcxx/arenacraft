-- Empyrean Domain: opposing starts on the central platform for local challenge testing.
INSERT INTO `game_graveyard` (`ID`, `Map`, `x`, `y`, `z`, `Comment`) VALUES
(1902, 2373, -1275, 705, 7249.1, 'Empyrean Domain - Gold start'),
(1903, 2373, -1225, 755, 7249.1, 'Empyrean Domain - Green start');

INSERT INTO `battleground_template` (`ID`, `MinPlayersPerTeam`, `MaxPlayersPerTeam`, `MinLvl`, `MaxLvl`, `AllianceStartLoc`, `AllianceStartO`, `HordeStartLoc`, `HordeStartO`, `StartMaxDist`, `Weight`, `ScriptName`, `Comment`) VALUES
(33, 0, 5, 10, 80, 1902, 0.785398, 1903, 3.926991, 8, 1, '', 'Empyrean Domain (arena)');
