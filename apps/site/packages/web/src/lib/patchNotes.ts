type PatchNoteSection = {
  id: string;
  title: string;
  wowClass?: string;
  designNote?: string;
  redesign?: boolean;
  groups: readonly {
    title: string;
    changes: readonly {
      name: string;
      text: string;
      details?: readonly string[];
    }[];
  }[];
};

// Hand-authored changelog. See ai-doc/patch-notes.md.
// Write for players: say what changed in-game, using short, concrete sentences.
// Skip filler, repeated tooltip text, and migration or implementation details.
export const PATCH_NOTES: readonly PatchNoteSection[] = [
  {
    id: "general",
    title: "General",
    groups: [
      {
        title: "Arena maps",
        changes: [
          {
            name: "Ashamane’s Fall",
            text: "Backported the arena map from Legion to Wrath of the Lich King.",
          },
          {
            name: "Empyrean Domain",
            text: "Backported the arena map from Midnight to Wrath of the Lich King.",
          },
        ],
      },
    ],
  },
  {
    id: "trinkets",
    title: "Trinkets",
    groups: [
      {
        title: "Upscaled to item level 264",
        changes: [
          {
            name: "Bandit’s Insignia",
            text: "307 attack power; proc deals 2,426–3,639 Arcane damage.",
          },
          {
            name: "Comet’s Trail",
            text: "304 attack power; proc grants 917 haste rating.",
          },
          {
            name: "Dark Matter",
            text: "317 attack power; proc grants 875 critical strike rating.",
          },
          {
            name: "Flare of the Heavens",
            text: "152 critical strike rating; proc grants 1,074 spell power.",
          },
          {
            name: "Mjolnir Runestone",
            text: "145 critical strike rating; proc grants 949 armor penetration rating.",
          },
          {
            name: "Scale of Fates",
            text: "178 spell power; on use, grants 617 haste rating.",
          },
          {
            name: "Titan-Forged Rune of Accuracy",
            text: "153 hit rating.",
          },
          {
            name: "Titan-Forged Rune of Alacrity",
            text: "153 haste rating.",
          },
          {
            name: "Titan-Forged Rune of Audacity",
            text: "175 spell power.",
          },
          {
            name: "Titan-Forged Rune of Cruelty",
            text: "153 critical strike rating.",
          },
          {
            name: "Titan-Forged Rune of Determination",
            text: "312 attack power.",
          },
        ],
      },
    ],
  },
  {
    id: "racials",
    title: "Racials",
    groups: [
      {
        title: "Human",
        changes: [
          {
            name: "Human Resolve",
            text: "Replaces Every Man for Himself. Grants immunity to stuns for 2 sec. It’s instant, doesn’t trigger the global cooldown, and has a 3 min cooldown. It doesn’t remove stuns already on you.",
          },
        ],
      },
      {
        title: "Orc",
        changes: [
          {
            name: "Blood Fury",
            text: "At level 80, the attack power bonus increases from 322 to 587 and the spell power bonus from 163 to 297, depending on your class. The 15 sec duration and 2 min cooldown are unchanged.",
          },
        ],
      },
    ],
  },
  {
    id: "discipline-priest",
    title: "Discipline Priest",
    wowClass: "Priest",
    groups: [
      {
        title: "Talent changes",
        changes: [
          {
            name: "Power Infusion",
            text: "Now increases melee attack speed as well as spell casting speed by 20% for 15 sec. The 20% mana cost reduction is unchanged.",
          },
          {
            name: "Inner Focus",
            text: "Adds 40 percentage points of crit chance to your next spell that can crit, up from 25.",
          },
        ],
      },
    ],
  },
  {
    id: "holy-priest",
    title: "Holy Priest",
    wowClass: "Priest",
    redesign: true,
    designNote:
      "Holy Priest leans on cast-time spells and gets more out of investing in spell crit. Interrupts are its biggest weakness. Let a Holy Priest cast freely and they’ll win on numbers: more healing for their team and more damage coming your way.",
    groups: [
      {
        title: "New and replaced talents",
        changes: [
          {
            name: "Archangel’s Prayer",
            text: "Replaces Circle of Healing. Prayer of Healing now grants Archangel to every ally it heals and to you, increasing damage dealt by 12% for 12 sec.",
            details: [
              "Archangel also absorbs a killing blow and heals the target for up to 20% of their maximum health. Each target can be saved this way once every 2 min.",
            ],
          },
          {
            name: "Holy Ward",
            text: "Replaces Guardian Spirit as Holy’s 51-point talent. Protects you or an ally within 40 yards from loss-of-control effects, silences, and interrupts for 1.1 sec.",
            details: [
              "Instant, off the global cooldown, and usable while casting. Has a 30 sec cooldown and can’t be cast while silenced.",
            ],
          },
          {
            name: "Holy Affinity",
            text: "Replaces the passive Spirit of Redemption talent. It grants an active Spirit of Redemption and two passives:",
            details: [
              "Spirit of Redemption: Enter spirit form for 8 sec. You’re rooted and invulnerable, your health can’t change, and Holy spells you cast on allies cost no mana. You stay alive when the form ends. 5 min cooldown.",
              "Inner Light: Adds 5 percentage points to your Holy spell critical strike chance.",
              "Dwindling Shadow: Your Fear effects last 2 sec less and have a 3 sec longer cooldown. Shadow Word: Pain and Devouring Plague last half as long.",
            ],
          },
          {
            name: "Leap of Faith",
            text: "New Priest ability that also replaces Lightwell in the Holy tree. Pulls a party or raid member within 40 yards to you. Can’t target a stunned ally. 45 sec cooldown.",
            details: [
              "Glyph of Leap of Faith reverses the pull: you move to the ally instead.",
            ],
          },
          {
            name: "Embraced by the Flame",
            text: "Replaces Empowered Renew. Holy Fire deals 50/100/150% more periodic damage and reduces the target’s armor by 10/20/30% while the damage over time effect lasts.",
          },
        ],
      },
      {
        title: "Healing and spell critical strikes",
        changes: [
          {
            name: "Prayer of Healing",
            text: "Cast time reduced from 3 to 1.5 sec and mana cost reduced from 48% to 16% of base mana. Now has a 1 min cooldown.",
          },
          {
            name: "Healing Prayers",
            text: "Now reduces Prayer of Healing’s cast time and cooldown by 10/20%. No longer reduces the mana cost of Prayer of Healing or Prayer of Mending.",
          },
          {
            name: "Serendipity",
            text: "Each stack now also increases the healing of your next Greater Heal or Prayer of Healing by 4/8/12%, matching the cast time reduction. Still stacks up to 3 times.",
          },
          {
            name: "Empowered Healing",
            text: "Greater Heal, Flash Heal, and Binding Heal now all gain an additional 8/16/24/32/40% of your bonus healing. Critical heals with those spells refund 10/20/30/40/50% of their mana cost, once per cast.",
          },
          {
            name: "Divine Providence",
            text: "Now increases only Flash Heal and Greater Heal healing by 3/6/9/12/15%. They also leave a Healing Remnant that restores 10/20/30/40/50% of the health actually healed over 8 sec.",
            details: [
              "Overhealing doesn’t count. Refreshing Healing Remnant carries the remaining healing into the new effect.",
              "No longer reduces Prayer of Mending’s cooldown.",
            ],
          },
          {
            name: "Surge of Light",
            text: "Flash Heal crits have a 50/100% chance to make your next Smite instant and free. Smite crits have the same chance to make your next Flash Heal instant and free. Other spells no longer trigger Surge of Light.",
            details: [
              "Each effect lasts 12 sec and can store up to two charges. Both instant spells can still crit.",
            ],
          },
          {
            name: "Spiritual Guidance",
            text: "For every percentage point of Holy spell critical strike chance, you gain 1/2/3/4/5 mana per 5 sec, even while casting. No longer grants spell power.",
          },
          {
            name: "Holy Concentration",
            text: "Critical heals from Prayer of Mending now also trigger the Spirit-based mana regeneration bonus.",
          },
        ],
      },
      {
        title: "Survivability and movement",
        changes: [
          {
            name: "Blessed Resilience",
            text: "Increases healing received by 3/6/10%. Taking a critical hit no longer has a chance to protect you from further critical hits.",
          },
          {
            name: "Body and Soul",
            text: "The movement speed bonus from Power Word: Shield is reduced from 30/60% to 20/40%.",
          },
        ],
      },
    ],
  },
  {
    id: "shadow-priest",
    title: "Shadow Priest",
    wowClass: "Priest",
    designNote:
      "We’re balancing around Melee Ranged Healer Matchups, where we felt Shadow Priest would fall behind. We’ve given the spec a few buffs to help it keep up. By strengthening Shadow Priest dispel protection, we also hope to make healers without a dispel relatively more useful.",
    groups: [
      {
        title: "Spell changes",
        changes: [
          {
            name: "Vampiric Touch",
            text: "Dispel damage always crits and scales with 170% of spell power, up from 120%. Its base damage is 10 times the base tick damage, up from 8 times.",
          },
        ],
      },
      {
        title: "Talent changes",
        changes: [
          {
            name: "Veiled Shadows",
            text: "Now also reduces Inner Focus’s cooldown by 60/120 sec, bringing it down from 3 min to 2/1 min.",
          },
        ],
      },
    ],
  },
  {
    id: "holy-paladin",
    title: "Holy Paladin",
    wowClass: "Paladin",
    designNote:
      "Our goal was to remove the RNG from Sacred Cleansing and give Holy Paladins something just as powerful in return.",
    groups: [
      {
        title: "Talent changes",
        changes: [
          {
            name: "Sacred Cleansing",
            text: "Reworked into a one-point talent. Each poison, disease, or magic effect you dispel gives the target a stack of Sacred Cleansing for 30 sec, reducing all damage taken by 1% per stack, up to 5%. This replaces the old chance to grant resistance to those effects.",
            details: [
              "On a friendly target, Holy Shock attempts one Cleanse per stack and spends one stack for each effect it actually removes. Stacks that aren’t spent keep reducing damage.",
            ],
          },
          {
            name: "Divine Illumination",
            text: "Now reduces mana, rage, Energy, and runic power costs by 30% for you and party members within 40 yards, replacing the 50% self-only mana cost reduction. Lasts 15 sec and still has a 3 min cooldown.",
            details: [
              "The Tier 10 two-piece healing bonus still applies only to the Paladin.",
            ],
          },
        ],
      },
    ],
  },
  {
    id: "protection-paladin",
    title: "Protection Paladin",
    wowClass: "Paladin",
    designNote: "We want to make Preg less appealing by rewarding deeper talent builds.",
    groups: [
      {
        title: "Spell changes",
        changes: [
          {
            name: "Hammer of the Righteous",
            text: "Deals 5 times your main-hand damage per second as Holy damage, up from 4 times.",
          },
        ],
      },
    ],
  },
  {
    id: "retribution-paladin",
    title: "Retribution Paladin",
    wowClass: "Paladin",
    groups: [
      {
        title: "Spell changes",
        changes: [
          {
            name: "Divine Storm",
            text: "Deals 130% weapon damage, up from 110%.",
          },
        ],
      },
    ],
  },
  {
    id: "hunter",
    title: "Hunter",
    wowClass: "Hunter",
    groups: [
      {
        title: "General changes",
        changes: [
          {
            name: "Disengage",
            text: "Can now be used outside combat.",
          },
        ],
      },
    ],
  },
  {
    id: "marksmanship-hunter",
    title: "Marksmanship Hunter",
    wowClass: "Hunter",
    groups: [
      {
        title: "Shots and glyphs",
        changes: [
          {
            name: "Glyph of Powershot",
            text: "New major glyph that grants Powershot as a separate ability. Requires the Aimed Shot talent. Powershot adds 456–457 to your ranged weapon damage, then triples the total. Reduces healing received by 50% for 10 sec.",
            details: [
              "Has a 6.5 sec base cast time, shortened by ranged haste. Auto Shot pauses while you cast.",
              "Shares a 10 sec cooldown with Aimed Shot and Multi-Shot. Its healing reduction doesn’t stack with Aimed Shot’s.",
            ],
          },
        ],
      },
    ],
  },
  {
    id: "affliction-warlock",
    title: "Affliction Warlock",
    wowClass: "Warlock",
    groups: [
      {
        title: "Talent changes",
        changes: [
          {
            name: "Soul Swap",
            text: "Replaces Improved Curse of Weakness. Copies your Shadow damage-over-time effects without removing them, preserving their damage and remaining duration.",
            details: [
              "Start casting Exhale on a different enemy within 3 sec. The copied effects apply when the bolt hits. Exhale has a 1.5 sec base cast and a 30 sec cooldown.",
            ],
          },
        ],
      },
    ],
  },
  {
    id: "warlock",
    title: "Warlock",
    wowClass: "Warlock",
    groups: [
      {
        title: "Glyphs",
        changes: [
          {
            name: "Glyph of Impending Doom",
            text: "New major glyph. Each Curse of Agony tick grants one stack of Impending Doom (max 100). Each stack adds 1% damage and 1 percentage point of crit chance to your next Soul Fire, which spends all stacks when launched.",
          },
        ],
      },
    ],
  },
  {
    id: "death-knight",
    title: "Death Knight",
    wowClass: "Death Knight",
    groups: [
      {
        title: "New major glyph",
        changes: [
          {
            name: "Glyph of Necroticism",
            text: "While Lichborne is active, Scourge Strike applies a 4 sec healing absorb equal to your Strength.",
          },
        ],
      },
    ],
  },
  {
    id: "arms-warrior",
    title: "Arms Warrior",
    wowClass: "Warrior",
    groups: [
      {
        title: "Talent changes",
        changes: [
          {
            name: "Improved Mortal Strike",
            text: "Increases Mortal Strike damage by 5/10/15%, up from 3/6/10%. The cooldown reduction is unchanged.",
          },
        ],
      },
    ],
  },
  {
    id: "restoration-shaman",
    title: "Restoration Shaman",
    wowClass: "Shaman",
    groups: [
      {
        title: "Talent changes",
        changes: [
          {
            name: "Ancestral Winds",
            text: "Replaces Improved Chain Heal with a one-point talent. Empowers your active Windfury Totem for 12 sec. You and group members already benefiting from that totem gain a 20% chance to make an extra attack on each melee hit.",
            details: [
              "Instant, with a 90 sec cooldown. The buff ends early if the totem is destroyed, replaced, or recalled.",
            ],
          },
          {
            name: "Tidal Force",
            text: "Now starts with 4 stacks, granting 80% bonus spell crit. It also works on offensive spells, and each spell crit consumes one stack.",
          },
        ],
      },
    ],
  },
  {
    id: "enhancement-shaman",
    title: "Enhancement Shaman",
    wowClass: "Shaman",
    designNote:
      "We wanted to turn Lava Lash into a viable ability in its own right and improve Enhancement’s performance in 3v3 matchups against melee, ranged, and healer compositions.",
    groups: [
      {
        title: "Ability changes",
        changes: [
          {
            name: "Lava Lash",
            text: "Cooldown increased from 6 to 18 sec, off-hand damage increased from 100% to 140%, and the Flametongue damage bonus is removed.",
            details: [
              "Lava Lash now triggers an additional effect based on your off-hand imbue:",
              "Flametongue Weapon: deals additional Fire damage equal to the remaining damage of your Flame Shock.",
              "Frostbrand Weapon: roots a target affected by your Frost Shock for 2 sec.",
              "Rockbiter Weapon: grants a buff for 8 sec that makes your next Earth Shock deal 20% more damage and have 20% increased critical strike chance.",
              "Windfury Weapon: applies Gusty Wind to the target for 4 sec. Your Wind Shear interrupts against that target last twice as long.",
            ],
          },
        ],
      },
    ],
  },
  {
    id: "druid",
    title: "Druid",
    wowClass: "Druid",
    groups: [
      {
        title: "New ability",
        changes: [
          {
            name: "Stampeding Roar",
            text: "Breaks roots and slows and grants 30% increased movement speed for 8 sec to you and party or raid members within 10 yards.",
            details: [
              "Costs 20 Energy in Cat Form or 10 Rage in Bear or Dire Bear Form. Both versions share a 3 min cooldown.",
            ],
          },
        ],
      },
    ],
  },
  {
    id: "balance-druid",
    title: "Balance Druid",
    wowClass: "Druid",
    designNote:
      "We’re balancing around Melee Ranged Healer Matchups, where Balance Druid is expected to be weaker. We’ve given the spec a few buffs to make up for it.",
    groups: [
      {
        title: "Talent changes",
        changes: [
          {
            name: "Earth and Moon",
            text: "Wrath and Starfire now also reduce the target’s armor by 4/9/13% for 12 sec through Earth and Moon.",
          },
          {
            name: "Dreamstate",
            text: "Mana regeneration increased from 4/7/10% to 5/10/15% of your Intellect every 5 sec.",
          },
        ],
      },
    ],
  },
  {
    id: "rogue",
    title: "Rogue",
    wowClass: "Rogue",
    groups: [
      {
        title: "General changes",
        changes: [
          {
            name: "Cloak of Shadows",
            text: "Now gives a 100% chance to resist spells while active, up from 90%.",
          },
        ],
      },
    ],
  },
  {
    id: "combat-rogue",
    title: "Combat Rogue",
    wowClass: "Rogue",
    redesign: true,
    designNote:
      "Combat is now a bruiser, with hard-hitting melee attacks and more utility from Smoke Bomb. With both ranks of Burst of Speed, Sprint is ready every 30 sec but lasts only 3 sec. That gives Combat more chances to close the gap in short bursts.",
    groups: [
      {
        title: "New and replaced talents",
        changes: [
          {
            name: "Smoke Bomb",
            text: "Replaces Killing Spree as Combat’s 51-point talent. Creates an 8-yard cloud at your feet for 6 sec. 3 min cooldown.",
            details: [
              "Enemies outside the cloud can’t target you inside it. You can still target out, and teammates can still target each other across the edge.",
              "Breaks Stealth on enemies caught in the cloud.",
            ],
          },
          {
            name: "Fleshripper",
            text: "New finisher that requires Blade Flurry. Both you and your target must face each other. Costs 35 Energy and has a 30 sec cooldown.",
            details: [
              "Deals twice the base damage of a max-rank Eviscerate and scales twice as much with attack power. The blood spray hits other enemies in an 8-yard cone for half that damage as Shadow, before armor and resists.",
              "Enemies hit by the spray are Smeared in Blood for 6 sec. Your Blind and Kidney Shot on those enemies last 0.5 sec longer per combo point spent, after diminishing returns.",
              "Surprise Attacks prevents Fleshripper from being dodged.",
            ],
          },
          {
            name: "Death Mark",
            text: "Replaces Nerves of Steel. Instantly grants 5 combo points on the target and makes it take 3% more damage from all sources for 8 sec.",
            details: [
              "Costs no Energy and has a 1 min cooldown. The cooldown resets if the target dies while marked.",
            ],
          },
          {
            name: "Subterfuge",
            text: "Replaces Improved Kick. You can use Sap for 2/4 sec after leaving Stealth. Sap still requires an out-of-combat target.",
          },
          {
            name: "Armorbreaker",
            text: "Replaces Deflection in the same slot. Grants 2/4/6% armor penetration and makes your Expose Armor last 1/2/3 sec longer per combo point.",
          },
          {
            name: "Execution Mastery",
            text: "Weapon Expertise moves to Riposte’s slot and is renamed. It still grants expertise and now also reduces Eviscerate’s Energy cost by 10/20. Requires 3 points in Armorbreaker.",
          },
        ],
      },
      {
        title: "Damage and cooldowns",
        changes: [
          {
            name: "Adrenaline Rush",
            text: "Now instantly refills your Energy and doubles your poison proc chance while active. Energy regeneration bonus reduced from 100% to 30%, duration from 15 to 10 sec, and cooldown from 3 min to 1 min.",
          },
          {
            name: "Blade Flurry",
            text: "Now increases all damage dealt by 20%. No longer grants melee haste or hits a second target.",
          },
          {
            name: "Improved Sinister Strike",
            text: "Sinister Strike gains 15/30 percentage points of critical strike chance when it hits from behind. The Energy cost reduction is unchanged.",
          },
          {
            name: "Glyph of Sinister Strike",
            text: "Sinister Strike critical strikes now always grant an extra combo point, up from a 50% chance. This works from any direction.",
          },
          {
            name: "Prey on the Weak",
            text: "Increases the Tricks of the Trade damage bonus on your teammate from 15% to 18/21/24/27/30%. The talent’s existing critical damage bonus is unchanged.",
          },
        ],
      },
      {
        title: "Movement and defense",
        changes: [
          {
            name: "Burst of Speed",
            text: "Replaces Persistent Pursuit and swaps slots with Blade Twisting. Reduces Sprint’s cooldown by 75/150 sec and its duration by 6/12 sec. Sprint retains its full speed bonus and no longer clears roots or slows.",
            details: ["Points spent in Persistent Pursuit or Blade Twisting are refunded."],
          },
          {
            name: "Endurance",
            text: "Stamina bonus increased from 2/4% to 4/8%. No longer reduces Sprint’s cooldown. Evasion’s cooldown reduction remains 30/60 sec.",
          },
          {
            name: "Lightning Reflexes",
            text: "Feint now also reduces all damage taken by 3/6/10%, on top of its existing area damage reduction. Dodge and melee haste bonuses are unchanged.",
          },
        ],
      },
    ],
  },
  {
    id: "subtlety-rogue",
    title: "Subtlety Rogue",
    wowClass: "Rogue",
    groups: [
      {
        title: "Talent changes",
        changes: [
          {
            name: "Ghostly Strike",
            text: "On hit, applies a Magic debuff that increases the target’s Shadow damage taken by 5% for 4 sec.",
          },
        ],
      },
    ],
  },
  {
    id: "fire-mage",
    title: "Fire Mage",
    wowClass: "Mage",
    designNote:
      "To make Fire more interesting, we backported Retail’s Combustion and split it across 5 stacks to give it some dispel protection. We also added two optional glyphs. Let us know how it plays!",
    groups: [
      {
        title: "Talent changes",
        changes: [
          {
            name: "Combustion",
            text: "For 8 sec, you gain 5 stacks. Each stack increases Fire spell critical strike chance by 20% and Fire spell critical strike damage bonus by 10%. Dispelling removes one stack at a time",
            details: [
              "Instant, off the global cooldown, usable while casting, and has a 3 min cooldown.",
              "Uses a new animation kit backported from Retail, including a flame state effect while Combustion is active.",
            ],
          },
        ],
      },
      {
        title: "New major glyphs",
        changes: [
          {
            name: "Glyph of Fireball",
            text: "Successful Fireball impacts reduce the remaining cooldown of your Combustion by 5 sec.",
          },
          {
            name: "Glyph of Combustion",
            text: "While Combustion is active, your Fire Blast cooldown is reduced by 2 sec.",
          },
        ],
      },
    ],
  },
];
