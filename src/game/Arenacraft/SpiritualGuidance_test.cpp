#include <doctest/doctest.h>

#include "SpiritualGuidance.hpp"

namespace
{
using arenacraft::spiritualGuidance::isRankSpell;
using arenacraft::spiritualGuidance::spellPower;
} // namespace

TEST_CASE("spiritual guidance rank spells")
{
  for (uint32_t spellId : {14901u, 15028u, 15029u, 15030u, 15031u})
    CHECK(isRankSpell(spellId));

  CHECK_FALSE(isRankSpell(0));
  CHECK_FALSE(isRankSpell(14901 + 1));
  CHECK_FALSE(isRankSpell(15031 + 1));
}

TEST_CASE("spiritual guidance converts spell crit into spell power")
{
  // 5/5 advertises 10 spell power per 1% crit: 20% crit -> +200 spell power.
  CHECK(spellPower(20.0f, 10) == doctest::Approx(200.0f));
  // Each rank is a fifth of that, so rank 1 is +40 at the same crit chance.
  CHECK(spellPower(20.0f, 2) == doctest::Approx(40.0f));
  CHECK(spellPower(20.0f, 4) == doctest::Approx(80.0f));
  CHECK(spellPower(20.0f, 6) == doctest::Approx(120.0f));
  CHECK(spellPower(20.0f, 8) == doctest::Approx(160.0f));
  // Fractional crit chance is kept; the call site truncates to an int.
  CHECK(spellPower(20.34f, 10) == doctest::Approx(203.4f));
  // No crit, no bonus.
  CHECK(spellPower(0.0f, 10) == doctest::Approx(0.0f));
}
