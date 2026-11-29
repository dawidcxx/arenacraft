#include <doctest/doctest.h>

#include "ObjectGuid.h"
#include "SmokeBomb.hpp"

using arenacraft::smokeBomb::sameSide;

// The rule the core enforces: units may only target each other when they share
// a cloud (or when both are outside every cloud).
TEST_CASE("smoke bomb only lets units in the same cloud interact")
{
  ObjectGuid const cloudA = ObjectGuid::Create<HighGuid::Player>(1);
  ObjectGuid const cloudB = ObjectGuid::Create<HighGuid::Player>(2);

  CHECK(sameSide(ObjectGuid::Empty, ObjectGuid::Empty)); // both outside
  CHECK(sameSide(cloudA, cloudA));                       // both in the same cloud
  CHECK_FALSE(sameSide(cloudA, ObjectGuid::Empty));      // inside vs outside
  CHECK_FALSE(sameSide(ObjectGuid::Empty, cloudA));      // and the other way round
  CHECK_FALSE(sameSide(cloudA, cloudB));                 // two different clouds
}
