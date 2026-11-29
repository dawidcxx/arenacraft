#pragma once

#include "WorldScript.h"

namespace arenacraft
{
// Work-in-progress realm switch. `AC_IS_DEV_REALM=1` marks the PTR worldserver
// (arenacraft-infra: world-ptr.nix); the production realm leaves it unset, which
// is the default. Experimental C++ content gates on isDevRealm() so it can never
// reach the live realm.
[[nodiscard]] bool isDevRealm();

// Reads `IsDevRealm` (AC_IS_DEV_REALM). Config reads are not thread safe, so
// this only runs on the world thread, from DevRealmWorldScript.
void loadDevRealmConfig();

// Re-reads the flag on startup and on `reload config`.
class DevRealmWorldScript : public WorldScript
{
public:
  DevRealmWorldScript() : WorldScript("arenacraft::DevRealmWorldScript", {WORLDHOOK_ON_AFTER_CONFIG_LOAD}) {}

  void OnAfterConfigLoad(bool /*reload*/) override;
};
} // namespace arenacraft
