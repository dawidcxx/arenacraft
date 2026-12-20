import { Client, Events, GatewayIntentBits, MessageFlags } from "discord.js";
import type { InteractionReplyOptions } from "discord.js";

import { ALIAS_COMMAND, handleAlias } from "./aliasCommand";
import { auditAccounts } from "./accountAudit";
import { AuditLog } from "./auditLog";
import { AuthDb } from "./authDb";
import type { SeatPage, StoredSeatTier } from "./authDb";
import { BANINFO_COMMAND, handleBanInfo } from "./baninfoCommand";
import { CharacterDb } from "./characterDb";
import { CHAR_LIST_COMMAND, handleCharList } from "./charlistCommand";
import { getConfig } from "./config";
import { logger } from "./logger";
import { handleLookup, LOOKUP_COMMAND } from "./lookupCommand";
import { handleOnlineList, loadOnlineList, ONLINE_LIST_COMMAND } from "./onlineListCommand";
import { handleOverlay, OVERLAY_COMMAND } from "./overlayCommand";
import {
  handlePermaBan,
  handlePermaBanConfirmation,
  PERMABAN_COMMAND,
  PERMABAN_MODAL_PREFIX,
} from "./permabanCommand";
import { PING_COMMAND, handlePing } from "./pingCommand";
import { startEventSubscriber } from "./redisEvents";
import { handleRegister, REGISTER_COMMAND } from "./registerCommand";
import {
  GET_SEAT_LIST_COMMAND,
  handleGetSeatList,
  handleMySeat,
  handleSetSeat,
  MY_SEAT_COMMAND,
  SEAT_LIST_LIMIT,
  SET_SEAT_COMMAND,
} from "./seatCommand";
import { handleSetPassword, SET_PASSWORD_COMMAND } from "./setPasswordCommand";
import { handleTopRankers, loadTopRankers, TOP_RANKERS_COMMAND } from "./topRankersCommand";
import { TtlCache } from "./ttlCache";
import { RoomManager } from "./voiceRooms";
import { VoicePresencePublisher } from "./voicePresence";

const config = getConfig();
const authDb = new AuthDb(config.AUTH_DB_URL);
const characterDb = new CharacterDb(config.CHARACTER_DB_URL);

try {
  await authDb.assertSchema();
} catch (error) {
  logger.error("Auth database schema check failed", error);
  process.exit(1);
}

// Soloq leaderboard queries join several tables; one 30s snapshot per window is
// plenty for a Discord leaderboard and keeps the DB load negligible.
const RANKERS_CACHE_TTL_MS = 30_000;
const rankersCache = new TtlCache(RANKERS_CACHE_TTL_MS, () => loadTopRankers({ authDb, characterDb }));

// Online status flips frequently; a 30s snapshot keeps repeated /onlinelist
// calls off the DB without being noticeably stale.
const ONLINE_LIST_CACHE_TTL_MS = 30_000;
const onlineListCache = new TtlCache(ONLINE_LIST_CACHE_TTL_MS, () => loadOnlineList(characterDb));

// Seats change only through /setseat, which clears these caches immediately.
const SEAT_CACHE_TTL_MS = 60_000;
const seatCache = new TtlCache(SEAT_CACHE_TTL_MS, () => authDb.listSeats());

// `/getseatlist` pages each tier separately; cache one page per requested tier.
const seatPageCaches = new Map<StoredSeatTier, TtlCache<SeatPage>>();

function loadSeatPage(tier: StoredSeatTier): Promise<SeatPage> {
  let cache = seatPageCaches.get(tier);
  if (!cache) {
    cache = new TtlCache(SEAT_CACHE_TTL_MS, () => authDb.listSeatPage(tier, SEAT_LIST_LIMIT));
    seatPageCaches.set(tier, cache);
  }
  return cache.get();
}

function clearSeatCaches(): void {
  seatCache.clear();
  for (const cache of seatPageCaches.values()) cache.clear();
}

const client = new Client({
  intents: [GatewayIntentBits.Guilds, GatewayIntentBits.GuildVoiceStates, GatewayIntentBits.GuildMembers],
});

client.once(Events.ClientReady, async (readyClient) => {
  logger.info(`Logged in as ${readyClient.user.tag}`);

  try {
    const guild = await readyClient.guilds.fetch(config.DISCORD_GUILD_ID);
    // Wipe leftover global commands so stale ones do not linger next to the
    // guild commands we actually implement.
    await readyClient.application.commands.set([]);
    await guild.commands.set([
      REGISTER_COMMAND,
      SET_PASSWORD_COMMAND,
      PING_COMMAND,
      TOP_RANKERS_COMMAND,
      ONLINE_LIST_COMMAND,
      LOOKUP_COMMAND,
      CHAR_LIST_COMMAND,
      ALIAS_COMMAND,
      PERMABAN_COMMAND,
      BANINFO_COMMAND,
      MY_SEAT_COMMAND,
      SET_SEAT_COMMAND,
      GET_SEAT_LIST_COMMAND,
      OVERLAY_COMMAND,
    ]);
    try {
      await guild.members.fetch();
    } catch (error) {
      logger.warn("Failed to fetch guild members; continuing with the existing cache", error);
    }

    const members = guild.members.cache
      .filter((member) => !member.user.bot)
      .map((member) => ({ id: member.id, username: member.user.username }));
    await auditAccounts(authDb, members);

    const rooms = new RoomManager(guild, config);
    await rooms.init();

    const auditLog = await AuditLog.create(guild, config.AUDIT_LOG_CHANNEL_NAME);

    const redis = await startEventSubscriber(config.REDIS_URL, rooms, authDb, auditLog);
    const voicePresence = new VoicePresencePublisher(
      readyClient, guild, authDb, config.REDIS_URL, config.SOLOQ_VOICE_SCOPE,
    );
    voicePresence.start();
    const sweep = setInterval(() => void rooms.sweepStale(), 60_000);

    const shutdown = async () => {
      clearInterval(sweep);
      await voicePresence.stop();
      await redis.quit();
      await authDb.close();
      await characterDb.close();
      await readyClient.destroy();
      process.exit(0);
    };
    process.once("SIGINT", () => void shutdown());
    process.once("SIGTERM", () => void shutdown());
  } catch (error) {
    logger.error("Startup failed", error);
    process.exit(1);
  }
});

client.on(Events.InteractionCreate, async (interaction) => {
  try {
    if (interaction.isChatInputCommand()) {
      if (interaction.commandName === "register") await handleRegister(interaction, authDb);
      else if (interaction.commandName === "setpassword") await handleSetPassword(interaction, authDb);
      else if (interaction.commandName === "toprankers") await handleTopRankers(interaction, () => rankersCache.get());
      else if (interaction.commandName === "onlinelist")
        await handleOnlineList(interaction, () => onlineListCache.get());
      else if (interaction.commandName === "lookup") await handleLookup(interaction, { authDb, characterDb });
      else if (interaction.commandName === "charlist")
        await handleCharList(interaction, { authDb, characterDb }, config.VIP_ROLE_NAME);
      else if (interaction.commandName === "ping") await handlePing(interaction);
      else if (interaction.commandName === "alias") await handleAlias(interaction, authDb, config.VIP_ROLE_NAME);
      else if (interaction.commandName === "permaban") await handlePermaBan(interaction, config.VIP_ROLE_NAME);
      else if (interaction.commandName === "baninfo")
        await handleBanInfo(interaction, authDb, config.VIP_ROLE_NAME);
      else if (interaction.commandName === "myseat")
        await handleMySeat(interaction, authDb, () => seatCache.get());
      else if (interaction.commandName === "setseat")
        await handleSetSeat(interaction, authDb, config.VIP_ROLE_NAME, clearSeatCaches);
      else if (interaction.commandName === "getseatlist") await handleGetSeatList(interaction, loadSeatPage);
      else if (interaction.commandName === "overlay")
        await handleOverlay(interaction, { authDb, characterDb, overlayBaseUrl: config.OVERLAY_BASE_URL });
      return;
    }

    if (interaction.isModalSubmit()) {
      if (interaction.customId.startsWith(`${PERMABAN_MODAL_PREFIX}:`)) {
        await handlePermaBanConfirmation(interaction, authDb, config.VIP_ROLE_NAME);
      } else {
        await interaction
          .reply({ content: "Unknown action.", flags: MessageFlags.Ephemeral })
          .catch(() => {});
      }
    }
  } catch (error) {
    const label = interaction.isChatInputCommand()
      ? `/${interaction.commandName}`
      : interaction.isModalSubmit()
        ? `modal ${interaction.customId}`
        : "interaction";
    logger.error(`Failed to handle ${label}`, error);
    if (!interaction.isRepliable()) return;

    const reply: InteractionReplyOptions = { content: "Something went wrong, try again later.", flags: MessageFlags.Ephemeral };
    if (interaction.replied || interaction.deferred) await interaction.followUp(reply).catch(() => {});
    else await interaction.reply(reply).catch(() => {});
  }
});

await client.login(config.DISCORD_TOKEN);
