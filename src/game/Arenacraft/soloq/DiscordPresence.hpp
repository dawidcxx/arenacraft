#pragma once

#include <atomic>
#include <chrono>
#include <cstdint>
#include <memory>
#include <string>
#include <thread>
#include <unordered_map>

namespace arenacraft::soloq
{
struct DiscordPresenceSnapshot
{
  using Clock = std::chrono::steady_clock;
  std::unordered_map<uint32_t, int64_t> lastSeenMs;
  int64_t                               coverageStartMs = 0;
  int64_t                               sampleAtMs      = 0;
  Clock::time_point                     deadline{};

  [[nodiscard]] bool healthy(Clock::time_point now) const
  {
    return now < deadline && sampleAtMs - coverageStartMs >= 3000;
  }
};

// Only a healthy feed with a confirmed old/missing sighting may decline.
[[nodiscard]] bool shouldDeclineDiscord(bool required, DiscordPresenceSnapshot const* snapshot, uint32_t accountId,
                                        DiscordPresenceSnapshot::Clock::time_point now);

class DiscordPresence
{
public:
  using View = std::shared_ptr<DiscordPresenceSnapshot const>;

  static DiscordPresence& instance();
  void                    start();
  void                    stop();
  [[nodiscard]] View      read() const { return std::atomic_load_explicit(&_snapshot, std::memory_order_acquire); }

private:
  void run(std::stop_token stop);

  View         _snapshot;
  std::jthread _worker;
  std::string  _host, _password, _key;
  uint16_t     _port = 6379;
  int          _db   = 0;
};
} // namespace arenacraft::soloq
