-- Empyrean Domain: start on the two elevated platforms facing the arena.
UPDATE `game_graveyard` SET `x`=-1168.999, `y`=648.6336, `z`=7266.0215 WHERE `ID`=1902 AND `Map`=2373;
UPDATE `game_graveyard` SET `x`=-1331.7806, `y`=811.9841, `z`=7266.021 WHERE `ID`=1903 AND `Map`=2373;
UPDATE `battleground_template` SET `AllianceStartO`=2.262626, `HordeStartO`=5.3413534
WHERE `ID`=33 AND `AllianceStartLoc`=1902 AND `HordeStartLoc`=1903;
