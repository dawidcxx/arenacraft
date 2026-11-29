-- Archangel (91010) is no longer a PTR starting spell. The Archangel's Prayer
-- talent applies the buff through Prayer of Healing without teaching the spell,
-- so characters that were granted it at creation should lose the active ability.
DELETE FROM `character_spell` WHERE `spell` = 91010;
