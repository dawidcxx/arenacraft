-- Glyph of Leap of Faith: item 57001 -> spell 91321 -> glyph 1001 -> aura 91322.
DELETE FROM `item_template` WHERE `entry` = 57001;
INSERT INTO `item_template`
    (`entry`, `class`, `subclass`, `SoundOverrideSubclass`, `name`, `displayid`,
     `Quality`, `Flags`, `BuyPrice`, `SellPrice`, `AllowableClass`, `AllowableRace`,
     `ItemLevel`, `RequiredLevel`, `stackable`, `delay`, `spellid_1`, `spellcharges_1`,
     `spellcooldown_1`, `spellcategorycooldown_1`, `Material`, `BagFamily`, `VerifiedBuild`)
VALUES
    (57001, 16, 5, 0, 'Glyph of Leap of Faith', 58834,
     1, 64, 400, 100, 16, 2147483647,
     45, 40, 20, 0, 91321, -1,
     0, 0, 4, 16, 12340);
