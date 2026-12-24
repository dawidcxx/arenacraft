-- Glyph of Impending Doom: item 57002 -> spell 91325 -> glyph 1002 -> aura 91326.
DELETE FROM `item_template` WHERE `entry` = 57002;
INSERT INTO `item_template`
    (`entry`, `class`, `subclass`, `SoundOverrideSubclass`, `name`, `displayid`,
     `Quality`, `Flags`, `BuyPrice`, `SellPrice`, `AllowableClass`, `AllowableRace`,
     `ItemLevel`, `RequiredLevel`, `stackable`, `delay`, `spellid_1`, `spellcharges_1`,
     `spellcooldown_1`, `spellcategorycooldown_1`, `Material`, `BagFamily`, `VerifiedBuild`)
VALUES
    (57002, 16, 9, 0, 'Glyph of Impending Doom', 58841,
     1, 64, 400, 100, 256, 2147483647,
     13, 15, 20, 0, 91325, -1,
     0, 0, 4, 16, 12340);
