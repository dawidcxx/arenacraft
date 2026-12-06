#include "SmokeBomb.hpp"

#include "DynamicObject.h"
#include "ObjectAccessor.h"
#include "SpellAuras.h"
#include "Unit.h"

namespace arenacraft::smokeBomb
{
namespace
{
// Counted rather than a plain flag so nesting can never leave it stuck.
thread_local uint32_t membershipScans = 0;

// The cloud a unit stands in, identified by the caster of the aura marking it -
// or empty when the unit is outside every cloud. Two rogues' bombs therefore stay
// distinct instead of opening a corridor between them.
ObjectGuid cloudOf(Unit const* unit)
{
  if (!unit)
    return ObjectGuid::Empty;

  // Enemy marker first: a unit standing in somebody else's cloud belongs to that
  // cloud even if it is also inside his own.
  if (Aura const* aura = unit->GetAura(DebuffSpellId))
    return aura->GetCasterGUID();

  // The caster never gets the marker (the dynamic object's aura only targets
  // hostiles), so he is "inside" exactly while he stands in his own cloud.
  // `GetDynObject` is a non-const lookup but does not modify the unit.
  if (DynamicObject* dyn = const_cast<Unit*>(unit)->GetDynObject(DebuffSpellId))
  {
    if (dyn->IsWithinDistInMap(unit, dyn->GetRadius(), true, false))
      return unit->GetGUID();
  }

  return ObjectGuid::Empty;
}
} // namespace

bool sameSide(ObjectGuid cloudA, ObjectGuid cloudB) { return cloudA == cloudB; }

bool separates(Unit const* a, Unit const* b)
{
  if (membershipScans)
    return false;

  // The cloud only splits enemies. Friendly units are never separated, so a
  // teammate standing in a cloud stays targetable from outside it and can target
  // units outside it.
  if (a && b && a->IsFriendlyTo(b))
    return false;

  ObjectGuid const cloudA = cloudOf(a);
  ObjectGuid const cloudB = cloudOf(b);
  if (sameSide(cloudA, cloudB))
    return false;

  // Directional: a cloud only blocks targeting *into* it. Targeting out is never
  // blocked, so units caught inside somebody else's smoke (and the caster's own
  // team) can still cast outside it.
  if (cloudB.IsEmpty())
    return false;

  Unit* cloudOwner = ObjectAccessor::GetUnit(*b, cloudB);
  return !cloudOwner || !a->IsFriendlyTo(cloudOwner);
}

MembershipScan::MembershipScan(bool active) : _active(active)
{
  if (_active)
    ++membershipScans;
}

MembershipScan::~MembershipScan()
{
  if (_active)
    --membershipScans;
}

void breakStealth(Unit* unit)
{
  if (unit)
    unit->RemoveAurasByType(SPELL_AURA_MOD_STEALTH);
}
} // namespace arenacraft::smokeBomb
