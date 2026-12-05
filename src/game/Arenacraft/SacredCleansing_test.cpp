#include <doctest/doctest.h>

#include "SacredCleansing.hpp"
#include "SharedDefines.h"

namespace
{
using arenacraft::sacredCleansing::isCleansingDispelType;
using arenacraft::sacredCleansing::nextStackCount;
using arenacraft::sacredCleansing::remainingStackCount;
} // namespace

TEST_CASE("sacred cleansing reacts to magic, disease and poison")
{
  CHECK(isCleansingDispelType(DISPEL_MAGIC));
  CHECK(isCleansingDispelType(DISPEL_DISEASE));
  CHECK(isCleansingDispelType(DISPEL_POISON));

  CHECK_FALSE(isCleansingDispelType(DISPEL_CURSE));
  CHECK_FALSE(isCleansingDispelType(DISPEL_NONE));
  CHECK_FALSE(isCleansingDispelType(DISPEL_ENRAGE));
}

TEST_CASE("sacred cleansing stacks one per dispelled effect up to five")
{
  // A fresh target gains one stack per removed effect.
  CHECK(nextStackCount(0, 1) == 1);
  CHECK(nextStackCount(0, 3) == 3);
  // Existing stacks add to the removed effects and cap at five.
  CHECK(nextStackCount(2, 1) == 3);
  CHECK(nextStackCount(4, 2) == 5);
  CHECK(nextStackCount(5, 1) == 5);
  CHECK(nextStackCount(1, 100) == 5);
  // Nothing removed keeps the current stack count.
  CHECK(nextStackCount(3, 0) == 3);
}

TEST_CASE("sacred cleansing holy shock only spends used stacks")
{
  // Five stacks, two debuffs cleansed -> three stacks left.
  CHECK(remainingStackCount(5, 2) == 3);
  // Spending all stacks removes the buff.
  CHECK(remainingStackCount(5, 5) == 0);
  CHECK(remainingStackCount(5, 6) == 0);
  // A failed/no-op consume leaves the stacks alone.
  CHECK(remainingStackCount(5, 0) == 5);
  // More cleansed effects than stacks never goes negative.
  CHECK(remainingStackCount(1, 3) == 0);
}
