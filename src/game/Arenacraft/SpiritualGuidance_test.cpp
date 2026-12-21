#include <doctest/doctest.h>

#include "SpiritualGuidance.hpp"

namespace
{
using arenacraft::spiritualGuidance::isRankSpell;
using arenacraft::spiritualGuidance::manaPerFive;
} // namespace

TEST_CASE("spiritual guidance rank spells")
{
  for (uint32_t spellId : {14901u, 15028u, 15029u, 15030u, 15031u})
    CHECK(isRankSpell(spellId));

  CHECK_FALSE(isRankSpell(0));
  CHECK_FALSE(isRankSpell(14901 + 1));
  CHECK_FALSE(isRankSpell(15031 + 1));
}

TEST_CASE("spiritual guidance converts spell crit into mana per 5 seconds")
{
  // Each rank grants 1 mp5 per 1% Holy crit, up to 5 at rank 5.
  for (int32_t rank = 1; rank <= 5; ++rank)
    CHECK(manaPerFive(20.0f, rank) == doctest::Approx(20.0f * rank));
  CHECK(manaPerFive(20.34f, 5) == doctest::Approx(101.7f));
  CHECK(manaPerFive(0.0f, 5) == doctest::Approx(0.0f));
  CHECK(manaPerFive(-1.0f, 5) == doctest::Approx(0.0f));
}
