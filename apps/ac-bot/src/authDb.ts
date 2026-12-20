import mysql from "mysql2/promise";
import type { Pool, ResultSetHeader, RowDataPacket } from "mysql2/promise";

import { makeRegistrationData } from "./srp6";

const EXPANSION_WOTLK = 2;

export interface AccountRef {
  id: number;
  username: string;
}

export interface AccountSummary {
  id: number;
  username: string;
  discordId: string | null;
  gmLevel: number;
}

export interface AccountBan {
  bandate: number;
  unbandate: number;
  bannedBy: string;
  reason: string;
  active: boolean;
}

export type SeatTier = "None" | "Gold" | "Diamond";
export type StoredSeatTier = Exclude<SeatTier, "None">;

export interface SeatRow {
  accountId: number;
  username: string;
  discordId: string | null;
  tier: StoredSeatTier;
  updatedAt: Date;
}

/** A limited slice of one tier's seats plus that tier's full row count. */
export interface SeatPage {
  rows: SeatRow[];
  total: number;
}

function mapSeatRow(row: RowDataPacket): SeatRow {
  return {
    accountId: Number(row.accountId),
    username: String(row.username),
    discordId: row.discordId === null ? null : String(row.discordId),
    tier: String(row.tier) as StoredSeatTier,
    updatedAt: row.updatedAt instanceof Date ? row.updatedAt : new Date(String(row.updatedAt)),
  };
}

export class AuthDb {
  private readonly pool: Pool;

  constructor(url: string) {
    this.pool = mysql.createPool(url);
  }

  async close(): Promise<void> {
    await this.pool.end();
  }

  async assertSchema(): Promise<void> {
    for (const table of ["account_discord", "account_seat", "account_overlay"]) {
      try {
        await this.pool.query(`SELECT 1 FROM ${table} LIMIT 1`);
      } catch (error) {
        if ((error as { code?: string }).code === "ER_NO_SUCH_TABLE") {
          throw new Error(`${table} table is missing; run \`ac db-update\` to apply data/sql updates`);
        }
        throw error;
      }
    }
  }

  /** Resolves account ids to usernames. Missing ids are simply absent from the map. */
  async accountNames(ids: number[]): Promise<Map<number, string>> {
    const unique = [...new Set(ids)];
    if (unique.length === 0) return new Map();

    const placeholders = unique.map(() => "?").join(", ");
    const [rows] = await this.pool.execute<RowDataPacket[]>(
      `SELECT id, username FROM account WHERE id IN (${placeholders})`,
      unique,
    );
    return new Map(rows.map((row) => [Number(row.id), String(row.username)]));
  }

  /** All account ids owned by a Discord user, ordered by account id. */
  async accountIdsByDiscordId(discordId: string): Promise<number[]> {
    const [rows] = await this.pool.execute<RowDataPacket[]>(
      `SELECT account_id AS accountId
       FROM account_discord
       WHERE discord_id = ?
       ORDER BY account_id ASC`,
      [discordId],
    );
    return rows.map((row) => Number(row.accountId));
  }

  /** One bulk read for the voice presence publisher; includes every linked account. */
  async voiceAccountLinks(): Promise<Map<string, number[]>> {
    const [rows] = await this.pool.execute<RowDataPacket[]>(
      "SELECT discord_id AS discordId, account_id AS accountId FROM account_discord",
    );
    const links = new Map<string, number[]>();
    for (const row of rows) {
      const id = String(row.discordId);
      const accounts = links.get(id) ?? [];
      accounts.push(Number(row.accountId));
      links.set(id, accounts);
    }
    return links;
  }

  async accountByDiscordId(discordId: string): Promise<AccountRef | null> {
    const [rows] = await this.pool.execute<RowDataPacket[]>(
      `SELECT a.id, a.username
       FROM account a
       JOIN account_discord d ON d.account_id = a.id
       WHERE d.discord_id = ?
       LIMIT 1`,
      [discordId],
    );
    const row = rows[0];
    return row ? { id: Number(row.id), username: String(row.username) } : null;
  }

  async discordIdsByAccountIds(ids: number[]): Promise<Map<number, string>> {
    const unique = [...new Set(ids)];
    if (unique.length === 0) return new Map();

    const placeholders = unique.map(() => "?").join(", ");
    const [rows] = await this.pool.execute<RowDataPacket[]>(
      `SELECT account_id AS accountId, discord_id AS discordId
       FROM account_discord
       WHERE account_id IN (${placeholders})`,
      unique,
    );
    return new Map(rows.map((row) => [Number(row.accountId), String(row.discordId)]));
  }

  /**
   * Creates a fresh account owned by a Discord user. The caller must have
   * verified the account name and Discord ID are not already used.
   */
  async createAccount(discordId: string, username: string, password: string): Promise<void> {
    const { salt, verifier } = makeRegistrationData(username, password);

    const connection = await this.pool.getConnection();
    try {
      await connection.beginTransaction();
      const [inserted] = await connection.execute<ResultSetHeader>(
        "INSERT INTO account (username, salt, verifier, expansion, joindate) VALUES (?, ?, ?, ?, NOW())",
        [username, salt, verifier, EXPANSION_WOTLK],
      );
      const accountId = inserted.insertId;

      await connection.execute("INSERT INTO account_discord (account_id, discord_id) VALUES (?, ?)", [
        accountId,
        discordId,
      ]);

      // Mirror the core's LOGIN_INS_REALM_CHARACTERS_INIT: one zero-count row
      // per realm so the realm list shows the account.
      await connection.execute(
        `INSERT INTO realmcharacters (realmid, acctid, numchars)
         SELECT r.id, ?, 0
         FROM realmlist r
         LEFT JOIN realmcharacters rc ON rc.realmid = r.id AND rc.acctid = ?
         WHERE rc.acctid IS NULL`,
        [accountId, accountId],
      );
      await connection.commit();
    } catch (error) {
      await connection.rollback();
      throw error;
    } finally {
      connection.release();
    }
  }

  /**
   * Replaces an existing account's credentials.
   */
  async resetPasswordForAccount(accountId: number, password: string): Promise<void> {
    const [rows] = await this.pool.execute<RowDataPacket[]>(
      "SELECT username FROM account WHERE id = ? LIMIT 1",
      [accountId],
    );
    const row = rows[0];
    if (!row) throw new Error(`Account ${accountId} does not exist`);

    const { salt, verifier } = makeRegistrationData(String(row.username), password);
    await this.pool.execute("UPDATE account SET salt = ?, verifier = ? WHERE id = ?", [
      salt,
      verifier,
      accountId,
    ]);
  }

  /**
   * Permanently bans an account, mirroring BanMgr::BanAccount. The core treats
   * a ban as permanent when unbandate equals bandate.
   */
  async banAccount(accountId: number, reason: string, bannedBy: string): Promise<void> {
    const connection = await this.pool.getConnection();
    try {
      await connection.beginTransaction();
      // Keep only one active ban, as the core does before inserting a new one.
      await connection.execute("UPDATE account_banned SET active = 0 WHERE id = ? AND active != 0", [accountId]);
      await connection.execute(
        `INSERT INTO account_banned (id, bandate, unbandate, bannedby, banreason, active)
         VALUES (?, UNIX_TIMESTAMP(), UNIX_TIMESTAMP(), ?, ?, 1)
         ON DUPLICATE KEY UPDATE unbandate = VALUES(unbandate), bannedby = VALUES(bannedby),
                                 banreason = VALUES(banreason), active = 1`,
        [accountId, bannedBy, reason],
      );
      await connection.commit();
    } catch (error) {
      await connection.rollback();
      throw error;
    } finally {
      connection.release();
    }
  }

  /** All ban records for an account, newest first. */
  async accountBans(accountId: number): Promise<AccountBan[]> {
    const [rows] = await this.pool.execute<RowDataPacket[]>(
      `SELECT bandate, unbandate, bannedby AS bannedBy, banreason AS reason, active
       FROM account_banned
       WHERE id = ?
       ORDER BY bandate DESC`,
      [accountId],
    );
    return rows.map((row) => ({
      bandate: Number(row.bandate),
      unbandate: Number(row.unbandate),
      bannedBy: String(row.bannedBy),
      reason: String(row.reason),
      active: Number(row.active) === 1,
    }));
  }

  async listAccounts(): Promise<AccountSummary[]> {
    const [rows] = await this.pool.execute<RowDataPacket[]>(
      `SELECT a.id, a.username, d.discord_id AS discordId,
              COALESCE((SELECT MAX(aa.gmlevel) FROM account_access aa WHERE aa.id = a.id), 0) AS gmLevel
       FROM account a
       LEFT JOIN account_discord d ON d.account_id = a.id
       ORDER BY a.id ASC`,
    );
    return rows.map((row) => ({
      id: Number(row.id),
      username: String(row.username),
      discordId: row.discordId === null ? null : String(row.discordId),
      gmLevel: Number(row.gmLevel),
    }));
  }

  /** Every stored tournament seat, newest assignment first. */
  async listSeats(): Promise<SeatRow[]> {
    const [rows] = await this.pool.execute<RowDataPacket[]>(
      `SELECT s.account_id AS accountId, a.username, d.discord_id AS discordId,
              s.tier, s.updated_at AS updatedAt
       FROM account_seat s
       JOIN account a ON a.id = s.account_id
       LEFT JOIN account_discord d ON d.account_id = s.account_id
       ORDER BY s.updated_at DESC, a.username ASC`,
    );
    return rows.map(mapSeatRow);
  }

  /**
   * The newest `limit` seats of one tier plus the tier's total count, so callers
   * can page the display without losing the overall size.
   */
  async listSeatPage(tier: StoredSeatTier, limit: number): Promise<SeatPage> {
    const [countRows] = await this.pool.execute<RowDataPacket[]>(
      "SELECT COUNT(*) AS total FROM account_seat WHERE tier = ?",
      [tier],
    );
    const [rows] = await this.pool.execute<RowDataPacket[]>(
      `SELECT s.account_id AS accountId, a.username, d.discord_id AS discordId,
              s.tier, s.updated_at AS updatedAt
       FROM account_seat s
       JOIN account a ON a.id = s.account_id
       LEFT JOIN account_discord d ON d.account_id = s.account_id
       WHERE s.tier = ?
       ORDER BY s.updated_at DESC, a.username ASC
       LIMIT ?`,
      [tier, limit],
    );
    return { rows: rows.map(mapSeatRow), total: Number(countRows[0]?.total ?? 0) };
  }

  /** Sets an elevated seat, or removes the row when the tier is None. */
  async setSeat(accountId: number, tier: SeatTier): Promise<void> {
    if (tier === "None") {
      await this.pool.execute("DELETE FROM account_seat WHERE account_id = ?", [accountId]);
      return;
    }

    await this.pool.execute(
      `INSERT INTO account_seat (account_id, tier, updated_at) VALUES (?, ?, CURRENT_TIMESTAMP)
       ON DUPLICATE KEY UPDATE tier = VALUES(tier), updated_at = CURRENT_TIMESTAMP`,
      [accountId, tier],
    );
  }

  /** The account's overlay token, or null when `/overlay` was never used. */
  async overlayToken(accountId: number): Promise<string | null> {
    const [rows] = await this.pool.execute<RowDataPacket[]>(
      "SELECT token FROM account_overlay WHERE account_id = ? LIMIT 1",
      [accountId],
    );
    const row = rows[0];
    return row ? String(row.token) : null;
  }

  /** Points the account's overlay at a character, storing `token` as its link. */
  async setOverlay(accountId: number, guid: number, token: string): Promise<void> {
    await this.pool.execute(
      `INSERT INTO account_overlay (account_id, token, guid) VALUES (?, ?, ?)
       ON DUPLICATE KEY UPDATE token = VALUES(token), guid = VALUES(guid)`,
      [accountId, token, guid],
    );
  }

  /** Inserts or replaces the account's display alias. */
  async setAlias(accountId: number, alias: string): Promise<void> {
    await this.pool.execute(
      "INSERT INTO account_alias (account_id, alias) VALUES (?, ?) ON DUPLICATE KEY UPDATE alias = ?",
      [accountId, alias, alias],
    );
  }

  /** Deletes the account's alias. Returns false when there was nothing to delete. */
  async resetAlias(accountId: number): Promise<boolean> {
    const [result] = await this.pool.execute<ResultSetHeader>("DELETE FROM account_alias WHERE account_id = ?", [
      accountId,
    ]);
    return result.affectedRows > 0;
  }
}
