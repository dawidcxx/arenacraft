#pragma once

#include "Define.h"
#include <array>
#include <optional>
#include <span>
#include <string>

class Warden;
class ByteBuffer;

namespace arenacraft
{
using ClientManifests = std::array<bool, 2>;
std::optional<ClientManifests> parseManifestResults(std::span<uint8 const> bytes);

class ClientPatchCheck
{
public:
  bool AcceptOpcode(uint8 opcode);
  void Update(Warden& warden, uint32 diff);
  void HandleData(ByteBuffer& packet);
  void Fail(std::string reason);
  bool CanQueue() const;

private:
  enum class Stage
  {
    Module,
    Transfer,
    Hash,
    Ready,
    Requested,
    Received,
    Failed,
    Passed,
    Warned,
    Done
  };
  Stage           stage     = Stage::Module;
  uint32          remaining = 30000;
  ClientManifests client;
  std::string     error;
};
} // namespace arenacraft
