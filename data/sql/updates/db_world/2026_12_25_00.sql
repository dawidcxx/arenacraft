-- DB update 2026_12_24_07 -> 2026_12_25_00
--
-- `.challenge` help entry (src/game/Arenacraft/Challenge.cpp), including the optional arena aliases.

DELETE FROM `command` WHERE `name` = 'challenge';
INSERT INTO `command` (`name`, `security`, `help`) VALUES
  ('challenge', 0, 'Syntax: .challenge <player> [arena]\nChallenge an online player to an unrated arena match (with your parties, up to 2v2).\nOptional arena: nagrand, edge, ruins, domain, ashamane. Omit it for a random arena.');
