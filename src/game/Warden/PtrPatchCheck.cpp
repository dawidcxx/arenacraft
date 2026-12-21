#include "PtrPatchCheck.h"
#include "Chat.h"
#include "CryptoConstants.h"
#include "DevRealm.hpp"
#include "Log.h"
#include "Opcodes.h"
#include "Player.h"
#include "Warden.h"
#include "WorldPacket.h"
#include "WorldSession.h"

namespace arenacraft
{
std::optional<ClientManifests> parseManifestResults(std::span<uint8 const> bytes)
{
  ClientManifests result{};
  for (bool& readable : result)
  {
    if (bytes.empty())
      return {};
    readable = bytes.front() == 0;
    bytes    = bytes.subspan(1);
    // MPQ_CHECK includes a digest only on success. Any release is allowed.
    if (readable)
    {
      constexpr size_t digestSize = Acore::Crypto::Constants::SHA1_DIGEST_LENGTH_BYTES;
      if (bytes.size() < digestSize)
        return {};
      bytes = bytes.subspan(digestSize);
    }
  }
  if (!bytes.empty())
    return {};
  return result;
}

bool PtrPatchCheck::AcceptOpcode(uint8 opcode)
{
  if (stage == Stage::Module && opcode == WARDEN_CMSG_MODULE_MISSING)
    stage = Stage::Transfer;
  else if ((stage == Stage::Module || stage == Stage::Transfer) && opcode == WARDEN_CMSG_MODULE_OK)
    stage = Stage::Hash;
  else if (stage == Stage::Hash && opcode == WARDEN_CMSG_HASH_RESULT)
    stage = Stage::Ready;
  else if (stage == Stage::Requested && opcode == WARDEN_CMSG_CHEAT_CHECKS_RESULT)
    return true;
  else
  {
    if (opcode == WARDEN_CMSG_MODULE_FAILED && (stage == Stage::Module || stage == Stage::Transfer))
      Fail("Windows verification module could not load");
    return false;
  }
  return true;
}

void PtrPatchCheck::Fail(std::string reason)
{
  error = std::move(reason);
  stage = Stage::Failed;
}

void PtrPatchCheck::HandleData(ByteBuffer& packet)
{
  if (packet.size() - packet.rpos() >= 6)
  {
    uint16 length;
    uint32 checksum;
    packet >> length >> checksum;
    if (length == packet.size() - packet.rpos() && length >= 2 &&
        length <= 2 * (1 + Acore::Crypto::Constants::SHA1_DIGEST_LENGTH_BYTES) &&
        Warden::IsValidCheckSum(checksum, packet.contents() + packet.rpos(), length))
      if (auto result = parseManifestResults({packet.contents() + packet.rpos(), length}))
      {
        client = *result;
        stage  = Stage::Received;
        packet.rfinish();
        return;
      }
  }
  packet.rfinish();
  Fail("Invalid patch verification reply");
}

bool PtrPatchCheck::CanQueue() const { return stage == Stage::Passed; }

void PtrPatchCheck::Update(Warden& warden, uint32 diff)
{
  auto session = warden._session;
  if (stage == Stage::Passed || stage == Stage::Done || !isDevRealm() || !session->GetPlayer() ||
      !session->GetPlayer()->IsInWorld())
    return;

  if (stage == Stage::Warned)
  {
    if (remaining > diff)
      remaining -= diff;
    else
    {
      stage = Stage::Done;
      session->KickPlayer("PTR patch verification failed");
    }
    return;
  }
  if (stage == Stage::Ready)
  {
    WorldPacket request(SMSG_WARDEN_DATA);
    request << uint8(WARDEN_SMSG_CHEAT_CHECKS_REQUEST);
    for (std::string_view path : {"patch-D.sum.txt", "patch-R.sum.txt"})
    {
      request << uint8(path.size());
      request.append(path.data(), path.size());
    }
    uint8 const key = warden._inputKey[0];
    request << uint8(0) << uint8(MPQ_CHECK ^ key) << uint8(1) << uint8(MPQ_CHECK ^ key) << uint8(2) << key;
    warden.EncryptData(request.contents(), request.size());
    session->SendPacket(&request);
    stage     = Stage::Requested;
    remaining = 30000;
    return;
  }
  if (stage == Stage::Received)
  {
    if (client[0] && client[1])
    {
      LOG_INFO("server", "PTR patch: account {} verified D and R", session->GetAccountId());
      stage = Stage::Passed;
      return;
    }
    if (!client[0] && !client[1])
      Fail("WoW couldn't load patch-D.mpq or patch-R.mpq.");
    else
      Fail(client[0] ? "WoW couldn't load patch-R.mpq." : "WoW couldn't load patch-D.mpq.");
  }
  if (stage != Stage::Failed)
  {
    if (remaining > diff)
    {
      remaining -= diff;
      return;
    }
    Fail(stage == Stage::Requested ? "Patch verification timed out" : "Windows verification handshake timed out");
  }
  LOG_INFO("server", "PTR patch: account {} {} (disconnect in 20s)", session->GetAccountId(), error);
  ChatHandler chat(session);
  chat.SendNotification("Arenacraft PTR: patch check failed. See chat for help. Disconnecting in 20 seconds.");
  chat.PSendSysMessage("|cffffcc00Arenacraft PTR|r  |cffff6666{}|r", error);
  chat.SendSysMessage(
      "Close WoW and start the game through the |cffffcc00Arenacraft Launcher|r to install both patches.");
  chat.SendSysMessage("Need the launcher? Ask in our Discord: |cff66ccffdiscord.gg/tj2DVNQmj2|r");
  chat.SendSysMessage("You will be disconnected in 20 seconds.");
  remaining = 20000;
  stage     = Stage::Warned;
}
} // namespace arenacraft
