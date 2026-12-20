#include "DiscordPresence.hpp"

#include <doctest/doctest.h>

using namespace arenacraft::soloq;

TEST_CASE("Discord SoloQ admission is best effort")
{
  using Clock                 = DiscordPresenceSnapshot::Clock;
  auto const              now = Clock::time_point(std::chrono::seconds(100));
  DiscordPresenceSnapshot snapshot;
  snapshot.coverageStartMs = 10000;
  snapshot.sampleAtMs      = 14000;
  snapshot.deadline        = now + std::chrono::seconds(1);
  snapshot.lastSeenMs.emplace(11, 11000); // exactly three seconds old
  snapshot.lastSeenMs.emplace(12, 10999);
  snapshot.lastSeenMs.emplace(13, 14000);

  CHECK_FALSE(shouldDeclineDiscord(false, &snapshot, 99, now));
  CHECK_FALSE(shouldDeclineDiscord(true, nullptr, 99, now));
  CHECK_FALSE(shouldDeclineDiscord(true, &snapshot, 11, now));
  CHECK_FALSE(shouldDeclineDiscord(true, &snapshot, 13, now));
  CHECK(shouldDeclineDiscord(true, &snapshot, 12, now));
  CHECK(shouldDeclineDiscord(true, &snapshot, 99, now));
  CHECK_FALSE(shouldDeclineDiscord(true, &snapshot, 99, now + std::chrono::seconds(1)));
}

TEST_CASE("Discord reader must have uninterrupted coverage before declining")
{
  using Clock                 = DiscordPresenceSnapshot::Clock;
  auto const              now = Clock::time_point(std::chrono::seconds(100));
  DiscordPresenceSnapshot snapshot;
  snapshot.coverageStartMs = 10000;
  snapshot.sampleAtMs      = 12999;
  snapshot.deadline        = now + std::chrono::seconds(1);
  CHECK_FALSE(shouldDeclineDiscord(true, &snapshot, 99, now));
  snapshot.sampleAtMs = 13000;
  CHECK(shouldDeclineDiscord(true, &snapshot, 99, now));
}
