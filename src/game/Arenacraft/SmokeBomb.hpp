#pragma once

#include <cstdint>

#include "ObjectGuid.h"

class Unit;

// Smoke Bomb (spell 91000) is ordinary area data: an APPLY_AREA_AURA_ENEMY that
// hands a debuff to the enemies standing in it, plus a caster-only buff (91001)
// that carries the cloud model and is what makes the rogue untargetable from
// outside. Nothing needs to remember where the cloud is - carrying the aura *is*
// being inside it - so the only thing the core adds is the targeting rule: a unit
// inside a cloud cannot target units outside it, and outsiders cannot target it.
// The caster's own team sees through the smoke.
namespace arenacraft::smokeBomb
{
// Debuff applied to enemies standing in the cloud. Its aura is the marker.
inline constexpr uint32_t DebuffSpellId = 91000;
// Aura the caster carries while the cloud lasts (also the SpellVisual carrier).
inline constexpr uint32_t AnchorSpellId = 91001;

// Units interact only when they share a cloud (two empty ids mean both are
// outside). `cloudOf` in the implementation supplies the ids.
[[nodiscard]] bool sameSide(ObjectGuid cloudA, ObjectGuid cloudB);

// True when `a` and `b` must not target each other (see the rule above).
[[nodiscard]] bool separates(Unit const* a, Unit const* b);

// The cloud's own target scan is what hands the marker out, so the rule has to
// stand down for exactly that scan: the scan asks Unit::_IsValidAttackTarget,
// which asks this rule, which asks whether the target already carries the
// marker - nobody ever would. Scans run on the map update threads, hence
// thread_local.
class MembershipScan
{
public:
  explicit MembershipScan(bool active);
  ~MembershipScan();
  MembershipScan(MembershipScan const&)            = delete;
  MembershipScan& operator=(MembershipScan const&) = delete;

private:
  bool _active;
};

// Drags a unit the cloud caught out of stealth.
void breakStealth(Unit* unit);
} // namespace arenacraft::smokeBomb
