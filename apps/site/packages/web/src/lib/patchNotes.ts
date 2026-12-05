// Hand-maintained patch notes for `/patch-notes`.
//
// The site is deliberately not wired to the core repository at build time. This
// file is the site's copy of the Arenacraft spell customizations, authored by
// reading `src/dbc-overlay/zon/*.zon` and the notes in `ai-doc/`. Keep it in sync
// by following `ai-doc/patch-notes.md` in the core repo; never generate it from
// the overlays or add a build-time dependency on them.

export type PatchNoteKind = "ability" | "talent" | "item" | "glyph";
export type PatchNoteStatus = "new" | "changed" | "reworked";

export const PATCH_NOTE_KIND_LABELS: Record<PatchNoteKind, string> = {
  ability: "Spell",
  talent: "Talent",
  item: "Item",
  glyph: "Glyph",
};

export const PATCH_NOTE_STATUS_LABELS: Record<PatchNoteStatus, string> = {
  new: "New",
  changed: "Changed",
  reworked: "Reworked",
};

export type PatchNote = {
  /** Stable slug, only used as the React key. */
  id: string;
  name: string;
  kind: PatchNoteKind;
  status: PatchNoteStatus;
  /** WoW class name, spelled like `ClassIcon` expects. */
  wowClass: string;
  spec: string | null;
  /** True while the change is limited to the PTR / dev realm. */
  ptr?: boolean;
  /** Spell, item and glyph ids this entry covers. */
  ids: readonly number[];
  /** Optional override for the id caption. */
  idLabel?: string;
  summary: string;
  /** Player-facing details, one bullet each. */
  changes?: readonly string[];
};

export const PATCH_NOTES: readonly PatchNote[] = [
  {
    id: "stampeding-roar",
    name: "Stampeding Roar",
    kind: "ability",
    status: "new",
    wowClass: "Druid",
    spec: "Feral",
    ptr: true,
    ids: [91002],
    summary:
      "A new Feral cooldown that grants the party and raid 30% movement speed and breaks roots and snares once.",
    changes: [
      "Bear and Dire Bear only; instant, 3 min cooldown, 8 sec duration, 10 yd radius.",
      "Applies a +30% movement speed aura to the caster's party and raid.",
      "Strips roots and snares from everyone in range when cast, once.",
    ],
  },
  {
    id: "glyph-of-powershot",
    name: "Glyph of Powershot",
    kind: "glyph",
    status: "new",
    wowClass: "Hunter",
    spec: "Marksmanship",
    ptr: true,
    ids: [
      57000, 1000, 91143, 91144, 19434, 20900, 20901, 20902, 20903, 20904, 27065, 49049, 49050,
    ],
    idLabel: "Item / glyph / spell IDs",
    summary: "A custom major glyph that turns Aimed Shot into a slow, +300% damage nuke.",
    changes: [
      "Aimed Shot deals 300% more damage but gains a 5 sec cast time.",
      "The Aimed Shot ranks force a client cast bar so the glyph's cast is visible.",
      "Sold by the Hunter glyph vendor on the PTR only.",
    ],
  },
  {
    id: "holy-affinity",
    name: "Holy Affinity",
    kind: "talent",
    status: "reworked",
    wowClass: "Priest",
    spec: "Holy",
    ptr: true,
    ids: [91100, 91131, 91132],
    summary:
      "Replaces Spirit of Redemption with +7% Holy crit, a shorter and later Fear, and half-length Shadow DoTs.",
    changes: [
      "Holy Affinity (91131): +7% Holy spell crit; your Fear lasts 2 sec less and has a 3 sec longer cooldown.",
      "Shadow Weakness (91132): Shadow Word: Pain and Devouring Plague last 50% less time.",
      "The shortened DoTs keep their per-tick damage, so their total damage falls.",
    ],
  },
  {
    id: "leap-of-faith",
    name: "Leap of Faith",
    kind: "talent",
    status: "reworked",
    wowClass: "Priest",
    spec: "Holy",
    ptr: true,
    ids: [91003],
    summary: "Replaces Lightwell with a party/raid pull that yanks an ally to your side.",
    changes: [
      "40 yd range, instant, 45 sec cooldown, 3% base mana, on the 1.5 sec global cooldown.",
      "Party and raid members only; cannot be cast on yourself or a stunned target.",
      "The target is moved 2 yd in front of the caster.",
    ],
  },
  {
    id: "embraced-by-the-flame",
    name: "Embraced by the Flame",
    kind: "talent",
    status: "reworked",
    wowClass: "Priest",
    spec: "Holy",
    ptr: true,
    ids: [91004, 91005, 91006],
    summary:
      "Replaces Empowered Renew with a Holy Fire talent that boosts its DoT and shreds the target's armor.",
    changes: [
      "Holy Fire periodic damage +50/100/150%.",
      "Holy Fire's DoT also reduces the target's armor by 10/20/30%.",
      "The armor reduction rides on Holy Fire's own DoT, so it does not add a second debuff.",
    ],
  },
  {
    id: "archangels-prayer",
    name: "Archangel's Prayer",
    kind: "talent",
    status: "reworked",
    wowClass: "Priest",
    spec: "Holy",
    ptr: true,
    ids: [91110, 91010, 91140, 91141],
    summary:
      "Replaces Circle of Healing: Prayer of Healing now grants Archangel to every ally it heals.",
    changes: [
      "Archangel: +12% damage dealt for 12 sec.",
      "While Archangel is up, a killing blow is absorbed and the ally is healed for 20% of maximum health.",
      "The save then applies Archangel's Resolve for 2 min so it cannot repeat.",
    ],
  },
  {
    id: "holy-ward",
    name: "Holy Ward",
    kind: "talent",
    status: "reworked",
    wowClass: "Priest",
    spec: "Holy",
    ptr: true,
    ids: [91130],
    summary:
      "Replaces Guardian Spirit with a short immunity to loss-of-control effects and interrupts.",
    changes: [
      "1 sec immunity to loss-of-control and silence, 30 sec cooldown, no global cooldown.",
      "Usable while casting; the warded target's casts cannot be interrupted.",
      "Removes existing crowd control on use.",
      "Guardian Spirit still exists in the core; the tree just no longer grants it.",
    ],
  },
  {
    id: "prayer-of-healing",
    name: "Prayer of Healing",
    kind: "ability",
    status: "reworked",
    wowClass: "Priest",
    spec: "Holy",
    ptr: true,
    ids: [596, 996, 10960, 10961, 25316, 25308, 48072],
    summary: "All seven player ranks cast in 1.5 sec and now have a 1 min cooldown.",
    changes: ["Cast time 3.0 sec -> 1.5 sec.", "Recovery time 0 -> 60 sec."],
  },
  {
    id: "spiritual-guidance",
    name: "Spiritual Guidance",
    kind: "talent",
    status: "reworked",
    wowClass: "Priest",
    spec: "Holy",
    ptr: true,
    ids: [14901, 15028, 15029, 15030, 15031],
    summary: "Scales with spell critical strike chance instead of Spirit.",
    changes: [
      "Ranks 1-5 give 2/4/6/8/10 spell power per 1% spell crit.",
      "At 5/5 and 20% crit this is +200 spell power.",
      "Only active on the PTR; the live realm keeps the Spirit conversion.",
    ],
  },
  {
    id: "surge-of-light",
    name: "Surge of Light",
    kind: "talent",
    status: "reworked",
    wowClass: "Priest",
    spec: "Holy",
    ptr: true,
    ids: [33150, 33154, 91120, 91121],
    summary:
      "Flash Heal and Smite crits now chain into each other, can bank two charges and proc twice as often.",
    changes: [
      "Crit-only proc chance 25/50% -> 50/100%.",
      "Flash Heal crits make the next Smite instant and free; Smite crits do the same for Flash Heal.",
      "Each buff lasts 12 sec, starts with one charge and stacks up to two.",
      "Holy Nova, Greater Heal and other criticals no longer proc it; the new buffs can critically hit.",
    ],
  },
  {
    id: "empowered-healing",
    name: "Empowered Healing",
    kind: "talent",
    status: "reworked",
    wowClass: "Priest",
    spec: "Discipline",
    ptr: true,
    ids: [33158, 33159, 33160, 33161, 33162],
    summary: "Boosts Greater Heal, Flash Heal and Binding Heal equally and refunds mana when they crit.",
    changes: [
      "Bonus healing 8/16/24/32/40% for all three heals.",
      "Critical heals refund 10/20/30/40/50% of the spell's mana, once per cast.",
    ],
  },
  {
    id: "healing-prayers",
    name: "Healing Prayers",
    kind: "talent",
    status: "reworked",
    wowClass: "Priest",
    spec: "Holy",
    ptr: true,
    ids: [14911, 15018],
    summary: "Cuts Prayer of Healing's cast time and cooldown instead of its mana cost.",
    changes: [
      "Reduces Prayer of Healing's cast time and cooldown by 10/20%.",
      "No longer affects Prayer of Mending at all.",
    ],
  },
  {
    id: "blessed-resilience",
    name: "Blessed Resilience",
    kind: "talent",
    status: "reworked",
    wowClass: "Priest",
    spec: "Holy",
    ptr: true,
    ids: [33142, 33145, 33146],
    summary: "Turns into a flat increase to all healing the priest receives.",
    changes: [
      "Increases all healing effects on you by 3/6/10%.",
      "The old crit-prevention proc is removed.",
    ],
  },
  {
    id: "holy-concentration",
    name: "Holy Concentration",
    kind: "talent",
    status: "changed",
    wowClass: "Priest",
    spec: "Holy",
    ptr: true,
    ids: [34753, 34859, 34860, 34754, 63724, 63725, 33110],
    summary:
      "Critical Prayer of Mending heals now proc the talent, and its text names Prayer of Mending.",
    changes: [
      "A critical Prayer of Mending heal counts for the mana-regeneration proc.",
      "Descriptions now name Flash Heal, Greater Heal, Binding Heal and Prayer of Mending.",
      "The behavior lives in the DBC data, not a core special case.",
    ],
  },
  {
    id: "serendipity",
    name: "Serendipity",
    kind: "talent",
    status: "changed",
    wowClass: "Priest",
    spec: "Holy",
    ptr: true,
    ids: [63730, 63733, 63737, 63731, 63735, 63734],
    summary:
      "The next Greater Heal or Prayer of Healing also gains the cast-speed bonus as extra healing.",
    changes: [
      "Adds 4/8/12% healing per stack to the next Greater Heal or Prayer of Healing.",
      "Stacks up to three times, for 12/24/36% at rank 3.",
    ],
  },
  {
    id: "divine-providence",
    name: "Divine Providence",
    kind: "talent",
    status: "reworked",
    wowClass: "Priest",
    spec: "Discipline",
    ptr: true,
    ids: [47562, 47564, 47565, 47566, 47567, 91142],
    summary:
      "Now only boosts Flash Heal and Greater Heal, and leaves a Healing Remnant HoT on the target.",
    changes: [
      "Flash Heal and Greater Heal healing +2/4/6/8/10%.",
      "The heal leaves an 8 sec HoT for 10/20/30/40/50% of the health actually restored.",
      "Overhealing is ignored; a new remnant rolls the old one's remaining ticks into it.",
      "Circle of Healing, Binding Heal, Holy Nova, Prayer of Healing, Divine Hymn and the Prayer of Mending cooldown are no longer affected.",
    ],
  },
  {
    id: "hunger-for-blood",
    name: "Hunger For Blood",
    kind: "ability",
    status: "changed",
    wowClass: "Rogue",
    spec: "Assassination",
    ids: [63848],
    summary: "The damage bonus from Hunger For Blood is doubled.",
    changes: ["Damage bonus 5% -> 10%."],
  },
  {
    id: "smoke-bomb",
    name: "Smoke Bomb",
    kind: "ability",
    status: "new",
    wowClass: "Rogue",
    spec: null,
    ptr: true,
    ids: [91000, 91001, 91011, 91012],
    summary:
      "A custom area-denial cooldown: a cloud that breaks stealth and blocks targeting across its edge.",
    changes: [
      "Instant, 5 sec duration, 8 yd radius, centred on the rogue.",
      "Enemies in the cloud can target each other, but not units outside their cloud.",
      "Breaks stealth when applied; cannot be clicked off.",
      "Uses custom spell visuals for the friendly/hostile cloud and range rings.",
      "Currently a GM/PTR test spell, not part of the starting kit.",
    ],
  },
  {
    id: "ancestral-winds",
    name: "Ancestral Winds",
    kind: "talent",
    status: "reworked",
    wowClass: "Shaman",
    spec: "Restoration",
    ids: [91200, 91201],
    summary: "A one-point Restoration talent that empowers your live Windfury Totem.",
    changes: [
      "Replaces Improved Chain Heal; the slot no longer has a second rank.",
      "For 12 sec, party and raid members already carrying the totem's Windfury aura gain Ancestral Winds.",
      "The buff gives a 20% chance on a melee hit to trigger Windfury Attack.",
      "It disappears when the totem is killed, replaced or recalled.",
    ],
  },
  {
    id: "tidal-force",
    name: "Tidal Force",
    kind: "talent",
    status: "changed",
    wowClass: "Shaman",
    spec: "Restoration",
    ids: [55166, 55198],
    summary: "Applies to every shaman spell and starts at 80% crit across four stacks.",
    changes: [
      "The crit buff is no longer limited to Healing Wave, Lesser Healing Wave and Chain Heal.",
      "Each stack is 20% crit, now up to four stacks for 80%.",
      "Every critical heal consumes one stack, as before.",
    ],
  },
];
