#include "ClientPatchCheck.h"
#include "Warden.h"
#include <doctest/doctest.h>
#include <vector>

using namespace arenacraft;

TEST_CASE("Client patch: missing files consume only a status byte")
{
  for (bool d : {false, true})
    for (bool r : {false, true})
    {
      std::vector<uint8> data;
      data.push_back(d ? 0 : 1);
      if (d)
        data.insert(data.end(), 20, 0x12);
      data.push_back(r ? 0 : 1);
      if (r)
        data.insert(data.end(), 20, 0x34);
      auto parsed = parseManifestResults(data);
      REQUIRE(parsed.has_value());
      CHECK((*parsed)[0] == d);
      CHECK((*parsed)[1] == r);
      for (size_t size = 0; size < data.size(); ++size)
        CHECK_FALSE(parseManifestResults({data.data(), size}).has_value());
      data.push_back(1);
      CHECK_FALSE(parseManifestResults(data).has_value());
    }
}

TEST_CASE("Client patch: module transfer is optional and early replies cannot grant access")
{
  for (bool cached : {false, true})
  {
    ClientPatchCheck check;
    CHECK_FALSE(check.AcceptOpcode(WARDEN_CMSG_HASH_RESULT));
    if (!cached)
    {
      CHECK(check.AcceptOpcode(WARDEN_CMSG_MODULE_MISSING));
      CHECK_FALSE(check.AcceptOpcode(WARDEN_CMSG_MODULE_MISSING));
    }
    CHECK(check.AcceptOpcode(WARDEN_CMSG_MODULE_OK));
    CHECK_FALSE(check.AcceptOpcode(WARDEN_CMSG_CHEAT_CHECKS_RESULT));
    CHECK(check.AcceptOpcode(WARDEN_CMSG_HASH_RESULT));
    CHECK_FALSE(check.AcceptOpcode(WARDEN_CMSG_HASH_RESULT));
    CHECK_FALSE(check.CanQueue());
  }
}
