#include "DevRealm.hpp"

#include "Config.h"
#include "Log.h"
#include <atomic>

namespace arenacraft
{
namespace
{
std::atomic_bool gIsDevRealm = false;
} // namespace

bool isDevRealm() { return gIsDevRealm; }

void loadDevRealmConfig()
{
  gIsDevRealm = sConfigMgr->GetOption<bool>("IsDevRealm", false);
  LOG_INFO("server.loading", "Dev realm (WIP PTR-only content): {} (AC_IS_DEV_REALM)",
           gIsDevRealm ? "enabled" : "disabled");
}

void DevRealmWorldScript::OnAfterConfigLoad(bool /*reload*/) { loadDevRealmConfig(); }
} // namespace arenacraft
