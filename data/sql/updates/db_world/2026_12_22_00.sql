-- The human racial is taught by SkillLineAbility.dbc row 20205. Update
-- starting action bars to point at the replacement spell as well.
UPDATE `playercreateinfo_action`
SET `action` = 91015
WHERE `race` = 1 AND `action` = 59752 AND `type` = 0;
