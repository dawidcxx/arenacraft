-- Physical preparation barriers replace the distance leash on Empyrean Domain.
UPDATE `battleground_template` SET `StartMaxDist`=0 WHERE `ID`=33;

INSERT INTO `gameobject_template` (`entry`, `type`, `displayId`, `name`, `IconName`, `castBarCaption`, `unk1`, `size`, `AIName`, `ScriptName`, `VerifiedBuild`)
VALUES (250432, 0, 19001, 'Empyrean Wind Gate', '', '', '', 1, '', '', 12340);
INSERT INTO `gameobject_template_addon` (`entry`, `faction`, `flags`, `mingold`, `maxgold`, `artkit0`, `artkit1`, `artkit2`, `artkit3`)
VALUES (250432, 1375, 32, 0, 0, 0, 0, 0, 0);
