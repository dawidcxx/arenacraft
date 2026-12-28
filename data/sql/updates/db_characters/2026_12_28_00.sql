-- Refund both ranks of Persistent Pursuit and Blade Twisting in all specs:
-- Persistent Pursuit becomes Burst of Speed and the two talents swap slots.
DELETE FROM `character_talent` WHERE `spell` IN (13743, 13875, 31124, 31126);
