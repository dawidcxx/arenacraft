#pragma once

#include <cstdint>

#include "ObjectGuid.h"

class Unit;

// Smoke Bomb (spell 91000) is a self-centred persistent area aura, like Flare's
// ground effect: the cast creates a DynamicObject at the caster's feet, and the
// cloud stays there (it does not follow him). Enemies inside get a dummy debuff
// (the marker); the caster is inside while he is within his own DynamicObject's
// radius. The only thing the core adds is the targeting rule: a unit inside a
// cloud cannot target units outside it, and outsiders cannot target it. The
// caster's own team sees through the smoke.
namespace arenacraft::smokeBomb
{
// Debuff applied to enemies standing in the cloud. Its aura is the marker.
inline constexpr uint32_t DebuffSpellId = 91000;
// Visual-only spell injected into the DynamicObject update fields for hostile
// viewers (see DynamicObject::GetUInt32ValueForUpdate). It points at the hostile
// SpellVisual 17000. The server's aura logic always uses DebuffSpellId.
inline constexpr uint32_t HostileVisualSpellId = 91001;
// Visual-only spells for the persistent range-indicator DynamicObject. The core
// creates a second dynobj (no aura) at the same position/duration as the cloud;
// 91011 draws the friendly ring, 91012 the hostile one.
inline constexpr uint32_t RingSpellId         = 91011;
inline constexpr uint32_t HostileRingSpellId  = 91012;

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
