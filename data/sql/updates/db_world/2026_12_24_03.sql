-- Glyph of Necroticism: item 57003 -> spell 91406 -> glyph 1003 -> aura 91407.
DELETE FROM `item_template` WHERE `entry` = 57003;
INSERT INTO `item_template`
    (`entry`, `class`, `subclass`, `SoundOverrideSubclass`, `name`, `displayid`,
     `Quality`, `Flags`, `BuyPrice`, `SellPrice`, `AllowableClass`, `AllowableRace`,
     `ItemLevel`, `RequiredLevel`, `stackable`, `delay`, `spellid_1`, `spellcharges_1`,
     `spellcooldown_1`, `spellcategorycooldown_1`, `Material`, `BagFamily`, `VerifiedBuild`)
VALUES
    (57003, 16, 6, 0, 'Glyph of Necroticism', 58825,
     1, 64, 400, 100, 32, 2147483647,
     55, 55, 20, 0, 91406, -1,
     0, 0, 4, 16, 12340);
