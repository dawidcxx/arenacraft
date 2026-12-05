#include "AncestralWinds.hpp"

#include "Creature.h"
#include "Group.h"
#include "Player.h"
#include "Totem.h"
#include "Unit.h"

namespace arenacraft::ancestralWinds
{
namespace
{
template <typename Handler> void forEachGroupMember(Player* owner, Handler&& handler)
{
  if (!owner)
    return;

  handler(owner);

  if (Group* group = owner->GetGroup())
  {
    for (GroupReference* itr = group->GetFirstMember(); itr; itr = itr->next())
    {
      Player* member = itr->GetSource();
      if (member && member != owner)
        handler(member);
    }
  }
}
} // namespace

Creature* findTotem(Player* owner)
{
  if (!owner)
    return nullptr;

  for (uint8 slot = SUMMON_SLOT_TOTEM; slot < MAX_TOTEM_SLOT; ++slot)
  {
    if (!owner->m_SummonSlot[slot])
      continue;

    Creature* totem = owner->GetMap()->GetCreature(owner->m_SummonSlot[slot]);
    if (totem && totem->IsTotem() && totem->IsAlive() && totem->GetEntry() == WINDFURY_TOTEM)
      return totem;
  }

  return nullptr;
}

void applyToParty(Player* owner, Creature* totem)
{
  if (!owner || !totem)
    return;

  forEachGroupMember(owner,
                     [totem](Player* member)
                     {
                       if (!member->IsAlive() || !member->GetAura(WindfuryTotemAuraSpellId, totem->GetGUID()))
                         return;

                       totem->AddAura(BuffSpellId, member);
                     });
}

void removeFromParty(Player* owner, ObjectGuid totemGuid)
{
  if (!owner)
    return;

  forEachGroupMember(owner, [totemGuid](Player* member) { member->RemoveAurasDueToSpell(BuffSpellId, totemGuid); });
}
} // namespace arenacraft::ancestralWinds
