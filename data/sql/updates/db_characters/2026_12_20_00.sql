-- AT_LOGIN_RESET_ALL_TALENT_SPECS: queue a free reset of both player specs
-- on the live realm. Preserve other login flags, including pet talent flags.
UPDATE `characters`
SET `at_login` = `at_login` | 0x1000
WHERE DATABASE() = 'acore_characters';
