/** Minimal reader for WoW 3.3.5 client database (WDBC) files. */
import { existsSync, readFileSync } from "node:fs";
import { join } from "node:path";
import { repoRoot } from "./repo.ts";

export interface DbcFile {
  fieldCount: number;
  recordSize: number;
  /** raw uint32 fields per record */
  records: Uint32Array[];
  /** NUL-terminated string block */
  stringBlock: Buffer;
  /** decode a value from a record's string field */
  string(fieldValue: number): string;
}

/** Open a DBC for field-at-a-time queries without materializing every record. */
export function openDbc(path: string) {
  const buf = readFileSync(path);

  if (buf.length < 20 || buf.toString("ascii", 0, 4) !== "WDBC")
    throw new Error(`${path}: not a WDBC file`);

  const recordCount = buf.readUInt32LE(4);
  const fieldCount = buf.readUInt32LE(8);
  const recordSize = buf.readUInt32LE(12);
  const stringBlockSize = buf.readUInt32LE(16);

  const recordsOffset = 20;
  const stringOffset = recordsOffset + recordCount * recordSize;
  const endOffset = stringOffset + stringBlockSize;
  if (recordSize !== fieldCount * 4 || endOffset > buf.length)
    throw new Error(`${path}: invalid WDBC record or string block size`);
  const stringBlock = buf.subarray(stringOffset, endOffset);
  const field = (row: number, index: number) =>
    buf.readUInt32LE(recordsOffset + row * recordSize + index * 4);

  const string = (fieldValue: number): string => {
    if (fieldValue <= 0 || fieldValue >= stringBlock.length) return "";
    const end = stringBlock.indexOf(0, fieldValue);
    return stringBlock.toString("utf8", fieldValue, end === -1 ? stringBlock.length : end);
  };

  return { fieldCount, recordCount, recordSize, field, stringBlock, string };
}

/** Parse a .dbc file and materialize its records for bulk consumers. */
export function readDbc(path: string): DbcFile {
  const { fieldCount, recordCount, recordSize, field, stringBlock, string } = openDbc(path);
  const records: Uint32Array[] = [];
  for (let row = 0; row < recordCount; row++) {
    const record = new Uint32Array(fieldCount);
    for (let index = 0; index < fieldCount; index++) record[index] = field(row, index);
    records.push(record);
  }
  return { fieldCount, recordSize, records, stringBlock, string };
}

/**
 * Resolve a DBC argument the way the server resolves AC_DATA_DIR: a bare name
 * (e.g. `Faction`) or nothing at all looks under `<repo>/data/dbc`.
 */
export function resolveDbcPath(arg: string): string {
  const candidates = [arg, join(repoRoot, "data", "dbc", arg), join(repoRoot, "data", "dbc", `${arg}.dbc`)];
  for (const c of candidates) if (existsSync(c)) return c;
  throw new Error(`cannot find DBC file '${arg}' (try a path or a name under data/dbc)`);
}
