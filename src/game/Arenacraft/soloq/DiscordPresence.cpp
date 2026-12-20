#include "DiscordPresence.hpp"

#include "Config.h"
#include "Log.h"

#include <hiredis/hiredis.h>

#include <algorithm>
#include <charconv>
#include <limits>
#include <string_view>

namespace arenacraft::soloq
{
namespace
{
constexpr int64_t RedisTtlMs = 5000;
constexpr int64_t FreshMs    = 2500;
constexpr int64_t SeenMs     = 3000;
timeval const     Timeout{1, 0};

// GET and PTTL are one atomic operation. Redis's cjson is used to decode the
// versioned JSON on the Redis worker, avoiding an extra JSON dependency in the
// core. Any invalid field fails the whole read (and therefore fails open).
char const* ReadScript = R"lua(
local value = redis.call('GET', KEYS[1])
if not value then return nil end
local ttl = redis.call('PTTL', KEYS[1])
if ttl <= 0 or ttl > 5000 or string.len(value) > 131072 then return nil end
local ok, data = pcall(cjson.decode, value)
if not ok or type(data) ~= 'table' or data.version ~= 1
  or type(data.coverageStartMs) ~= 'number' or type(data.sampleAtMs) ~= 'number'
  or type(data.lastSeenMs) ~= 'table' then return nil end
local start, sample = data.coverageStartMs, data.sampleAtMs
if start <= 0 or start % 1 ~= 0 or sample % 1 ~= 0 or sample < start
  or sample - start > 86400000 then return nil end
local result = {ttl, start, sample}
local count = 0
for id, seen in pairs(data.lastSeenMs) do
  local account = tonumber(id)
  if not account or account < 1 or account > 4294967295 or account % 1 ~= 0
    or type(seen) ~= 'number' or seen % 1 ~= 0 or seen > sample
    or seen < start - 30000 then return nil end
  count = count + 1
  if count > 10000 then return nil end
  result[#result + 1] = account
  result[#result + 1] = seen
end
return result
)lua";

bool validScope(std::string const& scope)
{
  return !scope.empty() && std::all_of(scope.begin(), scope.end(),
                                       [](unsigned char ch)
                                       {
                                         return (ch >= 'a' && ch <= 'z') || (ch >= 'A' && ch <= 'Z') ||
                                                (ch >= '0' && ch <= '9') || ch == '_' || ch == '-';
                                       });
}

bool number(redisReply const* reply, int64_t& value)
{
  if (!reply || reply->type != REDIS_REPLY_INTEGER)
    return false;
  value = reply->integer;
  return true;
}

std::shared_ptr<DiscordPresenceSnapshot const> decode(redisReply const*                          reply,
                                                      DiscordPresenceSnapshot::Clock::time_point requestStart)
{
  if (!reply || reply->type != REDIS_REPLY_ARRAY || reply->elements < 3 || (reply->elements - 3) % 2)
    return {};
  int64_t ttl, start, sample;
  if (!number(reply->element[0], ttl) || !number(reply->element[1], start) || !number(reply->element[2], sample) ||
      ttl <= 0 || ttl > RedisTtlMs || start <= 0 || sample < start || sample - start > 86400000)
    return {};

  auto next             = std::make_shared<DiscordPresenceSnapshot>();
  next->coverageStartMs = start;
  next->sampleAtMs      = sample;
  // Re-reading the same key cannot extend freshness.
  next->deadline = requestStart + std::chrono::milliseconds(FreshMs - (RedisTtlMs - ttl));
  for (std::size_t i = 3; i < reply->elements; i += 2)
  {
    int64_t id, seen;
    if (!number(reply->element[i], id) || !number(reply->element[i + 1], seen) || id <= 0 ||
        id > std::numeric_limits<uint32_t>::max() || seen > sample || seen < start - 30000 ||
        !next->lastSeenMs.emplace(uint32_t(id), seen).second)
      return {};
  }
  return next;
}
} // namespace

bool shouldDeclineDiscord(bool required, DiscordPresenceSnapshot const* snapshot, uint32_t accountId,
                          DiscordPresenceSnapshot::Clock::time_point now)
{
  if (!required || !snapshot || !snapshot->healthy(now))
    return false;
  auto const it = snapshot->lastSeenMs.find(accountId);
  return it == snapshot->lastSeenMs.end() || snapshot->sampleAtMs - it->second > SeenMs;
}

DiscordPresence& DiscordPresence::instance()
{
  static DiscordPresence instance;
  return instance;
}

void DiscordPresence::start()
{
  if (_worker.joinable() || !sConfigMgr->GetOption<bool>("Redis.Enabled", true))
    return;
  _host                   = sConfigMgr->GetOption<std::string>("Redis.Host", "127.0.0.1");
  _port                   = static_cast<uint16_t>(sConfigMgr->GetOption<int32_t>("Redis.Port", 6379));
  _password               = sConfigMgr->GetOption<std::string>("Redis.Password", "");
  _db                     = sConfigMgr->GetOption<int32_t>("Redis.Db", 0);
  std::string const scope = sConfigMgr->GetOption<std::string>("SoloqVoice.Scope", "live");
  if (!validScope(scope))
  {
    LOG_ERROR("server", "SoloQ voice: invalid scope; presence reader disabled.");
    return;
  }
  _key = "arenacraft:soloq:voice:v1:" + scope;
  LOG_INFO("server", "SoloQ voice: reading presence from Redis key '{}'.", _key);
  _worker = std::jthread([this](std::stop_token stop) { run(stop); });
}

void DiscordPresence::stop()
{
  if (_worker.joinable())
  {
    _worker.request_stop();
    _worker.join();
  }
  std::atomic_store_explicit(&_snapshot, View{}, std::memory_order_release);
}

void DiscordPresence::run(std::stop_token stop)
{
  redisContext* context    = nullptr;
  bool          wasHealthy = false;
  while (!stop.stop_requested())
  {
    if (!context)
    {
      context = redisConnectWithTimeout(_host.c_str(), _port, Timeout);
      if (!context || context->err || redisSetTimeout(context, Timeout) != REDIS_OK)
      {
        if (context)
          redisFree(context);
        context = nullptr;
      }
      if (context && !_password.empty())
      {
        redisReply* auth = static_cast<redisReply*>(redisCommand(context, "AUTH %s", _password.c_str()));
        bool const  ok   = auth && auth->type != REDIS_REPLY_ERROR;
        if (auth)
          freeReplyObject(auth);
        if (!ok)
        {
          redisFree(context);
          context = nullptr;
        }
      }
      if (context && _db)
      {
        redisReply* selected = static_cast<redisReply*>(redisCommand(context, "SELECT %d", _db));
        bool const  ok       = selected && selected->type != REDIS_REPLY_ERROR;
        if (selected)
          freeReplyObject(selected);
        if (!ok)
        {
          redisFree(context);
          context = nullptr;
        }
      }
    }

    if (context)
    {
      auto const  requested = DiscordPresenceSnapshot::Clock::now();
      redisReply* reply     = static_cast<redisReply*>(redisCommand(context, "EVAL %s 1 %s", ReadScript, _key.c_str()));
      auto        next      = decode(reply, requested);
      bool const  healthy   = next && next->healthy(DiscordPresenceSnapshot::Clock::now());
      if (healthy && !wasHealthy)
        LOG_INFO("server", "SoloQ voice: healthy Redis presence feed.");
      else if (!healthy && wasHealthy)
        LOG_WARN("server", "SoloQ voice: presence feed unavailable; admissions fail open.");
      wasHealthy = healthy;
      if (!reply || reply->type == REDIS_REPLY_ERROR)
      {
        redisFree(context);
        context = nullptr;
      }
      if (reply)
        freeReplyObject(reply);
      std::atomic_store_explicit(&_snapshot, std::move(next), std::memory_order_release);
    }
    else
    {
      if (wasHealthy)
        LOG_WARN("server", "SoloQ voice: Redis disconnected; admissions fail open.");
      wasHealthy = false;
      std::atomic_store_explicit(&_snapshot, View{}, std::memory_order_release);
    }

    // Interruptible without waiting for the reconnect interval at shutdown.
    for (int i = 0; i < (context ? 5 : 10) && !stop.stop_requested(); ++i)
      std::this_thread::sleep_for(std::chrono::milliseconds(100));
  }
  if (context)
    redisFree(context);
}
} // namespace arenacraft::soloq
