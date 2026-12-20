import { Events } from "discord.js";
import type { Client, Guild } from "discord.js";
import Redis from "ioredis";

import type { AuthDb } from "./authDb";
import { logger } from "./logger";

export const SAMPLE_MS = 1000;
export const RETENTION_MS = 30_000;
export const REDIS_TTL_MS = 5000;
export const FRESH_MS = 2500;

export function voiceKey(scope: string): string {
  return `arenacraft:soloq:voice:v1:${scope}`;
}

export function observeVoice(
  lastSeen: Map<number, number>,
  connectedIds: Iterable<string>,
  links: Map<string, number[]>,
  at: number,
): void {
  for (const discordId of connectedIds)
    for (const accountId of links.get(discordId) ?? []) lastSeen.set(accountId, at);
  for (const [accountId, seen] of lastSeen)
    if (at - seen > RETENTION_MS) lastSeen.delete(accountId);
}

export function snapshotJson(lastSeen: Map<number, number>, coverageStartMs: number, sampleAtMs: number): string {
  return JSON.stringify({
    version: 1,
    coverageStartMs,
    sampleAtMs,
    lastSeenMs: Object.fromEntries(lastSeen),
  });
}

export class VoicePresencePublisher {
  private readonly redis: Redis;
  private readonly key: string;
  private readonly sightings = new Map<number, number>();
  private links = new Map<string, number[]>();
  private lastLinksAt = 0;
  private lastSampleAt = 0;
  private coverageStart = 0;
  private lastWarningAt = 0;
  private busy = false;
  private timer: ReturnType<typeof setInterval> | undefined;
  private pending: ReturnType<typeof setTimeout> | undefined;

  constructor(
    private readonly client: Client,
    private readonly guild: Guild,
    private readonly db: AuthDb,
    redisUrl: string,
    scope: string,
  ) {
    this.key = voiceKey(scope);
    this.redis = new Redis(redisUrl, {
      enableOfflineQueue: false,
      maxRetriesPerRequest: 1,
      connectTimeout: 1000,
      commandTimeout: 1000,
    });
    this.redis.on("error", (error) => this.warn("Voice presence Redis unavailable", error));
    client.on(Events.VoiceStateUpdate, (oldState, newState) => {
      if (newState.guild.id === guild.id && oldState.channelId !== newState.channelId) this.schedule();
    });
    client.on(Events.ShardDisconnect, () => this.invalidate());
    client.on(Events.ShardResume, () => this.invalidate());
    client.on(Events.ShardReady, () => this.invalidate());
    client.on(Events.GuildUnavailable, (unavailable) => {
      if (unavailable.id === guild.id) this.invalidate();
    });
  }

  start(): void {
    this.timer = setInterval(() => void this.sample(), SAMPLE_MS);
    void this.sample();
  }

  async stop(): Promise<void> {
    if (this.timer) clearInterval(this.timer);
    if (this.pending) clearTimeout(this.pending);
    this.invalidate();
    try {
      await this.redis.del(this.key);
    } catch {
      // TTL handles an unreachable Redis.
    }
    this.redis.disconnect();
  }

  private invalidate(): void {
    this.coverageStart = 0;
    this.lastSampleAt = 0;
  }

  private warn(message: string, error: unknown): void {
    const now = Date.now();
    if (now - this.lastWarningAt < 10_000) return;
    this.lastWarningAt = now;
    logger.warn(message, error);
  }

  private schedule(): void {
    if (this.pending) return;
    this.pending = setTimeout(() => {
      this.pending = undefined;
      void this.sample();
    }, 150);
  }

  private async sample(): Promise<void> {
    if (this.busy) return;
    this.busy = true;
    try {
      if (!this.client.isReady() || !this.guild.available) {
        this.invalidate();
        return;
      }
      const now = Date.now();
      if (this.lastSampleAt && (now < this.lastSampleAt || now - this.lastSampleAt > FRESH_MS))
        this.invalidate();
      const ids: string[] = [];
      for (const [id, voice] of this.guild.voiceStates.cache) {
        if (voice.channelId && voice.channelId !== this.guild.afkChannelId && !voice.member?.user.bot)
          ids.push(id);
      }
      const unknownConnected = ids.some((id) => !this.links.has(id));
      if (!this.lastLinksAt || now - this.lastLinksAt >= 30_000 ||
          (unknownConnected && now - this.lastLinksAt >= 3000)) {
        this.links = await this.db.voiceAccountLinks();
        this.lastLinksAt = now;
      }
      // Scan only after the mapping refresh succeeds. Never publish an empty
      // healthy roster as a substitute for a failed database read.
      const at = Date.now();
      if (at - now > FRESH_MS) {
        this.invalidate();
        return;
      }
      if (!this.coverageStart) this.coverageStart = at;
      observeVoice(this.sightings, ids, this.links, at);
      this.lastSampleAt = at;
      // A reconnect must write only the latest sample; never replay buffered writes.
      if (Date.now() - at > FRESH_MS) {
        this.invalidate();
        return;
      }
      await this.redis.set(this.key, snapshotJson(this.sightings, this.coverageStart, at), "PX", REDIS_TTL_MS);
    } catch (error) {
      this.invalidate();
      this.warn("Voice presence sample failed; admissions will fail open", error);
    } finally {
      this.busy = false;
    }
  }
}
