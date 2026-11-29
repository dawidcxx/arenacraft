#include "DevRealm.hpp"

#include "Config.h"
#include "Log.h"

namespace arenacraft
{
namespace
{
bool gIsDevRealm = false;
}

bool isDevRealm() { return gIsDevRealm; }

void loadDevRealmConfig()
{
  gIsDevRealm = sConfigMgr->GetOption<bool>("IsDevRealm", false);
  LOG_INFO("server.loading", "Dev realm (WIP PTR-only content): {} (AC_IS_DEV_REALM)",
           gIsDevRealm ? "enabled" : "disabled");
}

void DevRealmWorldScript::OnAfterConfigLoad(bool /*reload*/) { loadDevRealmConfig(); }
} // namespace arenacraft
