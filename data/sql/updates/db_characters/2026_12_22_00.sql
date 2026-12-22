-- Grant all existing humans the replacement, including those who had already
-- learned it during testing or did not have the old racial saved.
INSERT INTO `character_spell` (`guid`, `spell`, `specMask`)
SELECT `guid`, 91015, 255 FROM `characters` WHERE `race` = 1
ON DUPLICATE KEY UPDATE `specMask` = 255;

DELETE cs FROM `character_spell` cs
JOIN `characters` c ON c.`guid` = cs.`guid`
WHERE (c.`race` = 1 AND cs.`spell` = 59752)
   OR (c.`race` <> 1 AND cs.`spell` = 91015);

-- Preserve existing human action-bar placements in every spec.
UPDATE `character_action` a
JOIN `characters` c ON c.`guid` = a.`guid`
SET a.`action` = 91015
WHERE c.`race` = 1 AND a.`type` = 0 AND a.`action` = 59752;
