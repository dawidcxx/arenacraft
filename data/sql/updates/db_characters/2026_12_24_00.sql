-- Refund both ranks of Improved Curse of Weakness in every spec.
DELETE FROM `character_talent` WHERE `spell` IN (18179, 18180);

-- Remove old learned ranks and permanent GM preview grants. The active spec's
-- Soul Swap talent now teaches both abilities as temporary spells.
DELETE FROM `character_spell` WHERE `spell` IN (18179, 18180, 91401, 91402);
