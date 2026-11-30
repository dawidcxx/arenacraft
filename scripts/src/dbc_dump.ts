#!/usr/bin/env bun
import { Command } from "commander";
import { readFileSync } from "node:fs";
import { basename, join } from "node:path";
import { ZON } from "zzon";
import { openDbc, resolveDbcPath } from "./lib/dbc.ts";
import { repoRoot } from "./lib/repo.ts";

type Cell = number | string | null;
type Encoding = "u32" | "i32" | "f32" | "str";
type Field = { index: number; encoding?: Encoding };

interface Options {
  overlay?: boolean;
  id?: string;
  idField: string;
  nameField?: string;
  fields?: string;
  hasFlag: string[];
  search?: string;
  limit: string;
  json?: boolean;
  diff?: string;
  zonThrough?: string;
  newId?: string;
}

const program = new Command()
  .name("dbc_dump")
  .argument("<table-or-path>", "table under data/dbc, or an explicit .dbc/.zon path")
  .option("--overlay", "query tracked overlay rows (bare table names use src/dbc-overlay/zon)")
  .option("--id <list>", "match exact IDs (comma-separated)")
  .option("-i, --id-field <n>", "field index to match/print as the ID", "0")
  .option("-n, --name-field <n>", "include this string field as the name")
  .option("-f, --fields <list>", "project fields/ranges, e.g. 71-73,80:i32,170:str,216:f32")
  .option("--has-flag <field:mask>", "match DBC rows with every bit set in the mask (repeatable)",
    (spec: string, specs: string[]) => [...specs, spec], [])
  .option("-s, --search <text>", "case-insensitive substring in the name (Spell defaults to field 136)")
  .option("-l, --limit <n>", "maximum matching rows", "10")
  .option("--json", "emit compact JSON instead of TSV")
  .option("--diff <dbc>", "show changed fields for one --id against another DBC")
  .option("--zon-through <n>", "emit one Spell.dbc ZON row through field n, inclusive (requires one --id)")
  .option("--new-id <n>", "replace the generated ZON row's ID")
  .parse();

const names = new Map([
  ["Spell", 136], ["SpellIcon", 1], ["SpellVisualEffectName", 1], ["Faction", 23],
]);
const spellWidth = 234;
const spellString = (index: number) =>
  (index >= 136 && index <= 151) || (index >= 153 && index <= 168) ||
  (index >= 170 && index <= 185) || (index >= 187 && index <= 202);

function uint(text: string, label: string): number {
  const value = Number(text);
  if (!/^(?:\d+|0x[\da-f]+)$/i.test(text) || !Number.isInteger(value) || value > 0xffffffff)
    throw new Error(`invalid ${label}: '${text}' (expected a uint32)`);
  return value;
}

function fieldIndex(index: number, width: number): number {
  if (index >= width) throw new Error(`field ${index} is outside this table's ${width} fields`);
  return index;
}

function flagFilter(spec: string, width: number): { index: number; mask: number } {
  const parts = spec.split(":");
  if (parts.length !== 2) throw new Error(`expected --has-flag <field:mask>, got '${spec}'`);
  const index = fieldIndex(uint(parts[0]!, "flag field"), width);
  const mask = uint(parts[1]!, "flag mask");
  if (mask === 0) throw new Error("flag mask must be nonzero");
  return { index, mask };
}

function projection(text: string | undefined, width: number): Field[] {
  if (text === undefined) return [];
  return text.split(",").flatMap((part) => {
    const match = /^(\d+)(?:-(\d+))?(?::(u32|i32|f32|str))?$/.exec(part.trim());
    if (!match) throw new Error(`invalid field selector '${part}'`);
    const start = fieldIndex(Number(match[1]), width);
    const end = match[2] === undefined ? start : fieldIndex(Number(match[2]), width);
    if (end < start) throw new Error(`invalid descending field range '${part}'`);
    return Array.from({ length: end - start + 1 }, (_, i) =>
      ({ index: start + i, encoding: match[3] as Encoding | undefined }));
  });
}

const floatBits = new DataView(new ArrayBuffer(4));

function decodeDbc(dbc: ReturnType<typeof openDbc>, row: number, index: number, encoding: Encoding): Cell {
  const bits = dbc.field(row, index);
  switch (encoding) {
    case "str": return dbc.string(bits);
    case "i32": return bits | 0;
    case "f32": {
      floatBits.setUint32(0, bits);
      const value = floatBits.getFloat32(0);
      return Number.isFinite(value) ? value : String(value);
    }
    case "u32": return bits;
  }
}

// zzon parses quoted strings but leaves Zig escape sequences intact.
function decodeZonString(text: string): string {
  return text.replace(/(?:\\x[\da-fA-F]{2})+|\\u\{[\da-fA-F]+\}|\\.?/g, (escape) => {
    if (escape.startsWith("\\x") && escape.length >= 4)
      return Buffer.from(escape.replaceAll("\\x", ""), "hex").toString("utf8");
    if (escape.startsWith("\\u{")) return String.fromCodePoint(parseInt(escape.slice(3, -1), 16));
    switch (escape) {
      case "\\n": return "\n";
      case "\\r": return "\r";
      case "\\t": return "\t";
      case "\\\\": case "\\\"": case "\\'": return escape[1]!;
      default: throw new Error(`unsupported Zig string escape '${escape}'`);
    }
  });
}

function openOverlay(path: string) {
  const data: unknown = ZON.parse(readFileSync(path, "utf8"));
  if (!Array.isArray(data)) throw new Error(`${path}: expected an array of overlay rows`);
  const rows = data.map((row: unknown, index: number): (string | number)[] => {
    if (!Array.isArray(row) || !Number.isInteger(row[0]))
      throw new Error(`${path}: expected an integer key in overlay row ${index + 1}`);
    return row.map((cell: unknown) => {
      if (typeof cell === "string" || typeof cell === "number") return cell;
      throw new Error(`${path}: unsupported cell in overlay row ${index + 1}`);
    });
  });
  return {
    recordCount: rows.length,
    fieldCount: rows.reduce((width, row) => Math.max(width, row.length), 0),
    field(row: number, index: number): Cell {
      const cell = rows[row]![index];
      return typeof cell === "string" ? decodeZonString(cell) : cell ?? null;
    },
  };
}

function zonString(text: string): string {
  return `"${text.replace(/["\\\x00-\x1f\x7f]/g, (char) =>
    char === '"' || char === "\\" ? `\\${char}` : `\\x${char.charCodeAt(0).toString(16).padStart(2, "0")}`)}"`;
}

function exactRow(dbc: ReturnType<typeof openDbc>, idField: number, id: number, path: string): number {
  for (let row = 0; row < dbc.recordCount; row++)
    if (dbc.field(row, idField) === id) return row;
  throw new Error(`${path}: no row with ID ${id} in field ${idField}`);
}

function emit(value: unknown, tsv: (string | number | null)[][], json: boolean | undefined): void {
  if (json) console.log(JSON.stringify(value));
  else for (const cols of tsv) {
    console.log(cols.map((item) => typeof item === "string" && /[\r\n\t]/.test(item)
      ? JSON.stringify(item) : item).join("\t"));
  }
}

function run(table: string, opts: Options): void {
  const overlay = opts.overlay || table.endsWith(".zon");
  if (opts.hasFlag.length > 0 && (overlay || opts.diff !== undefined || opts.zonThrough !== undefined))
    throw new Error("--has-flag applies only to DBC row queries");
  const path = overlay
    ? table.endsWith(".zon") ? table : join(repoRoot, "src/dbc-overlay/zon", `${table}.zon`)
    : resolveDbcPath(table);
  const name = basename(path).replace(/\.(dbc|zon)$/i, "");
  const ids = new Set(opts.id?.split(",").map((id) => uint(id.trim(), "ID")));
  const limit = uint(opts.limit, "limit");
  if (limit === 0) throw new Error("limit must be at least 1");
  if (opts.newId !== undefined && opts.zonThrough === undefined)
    throw new Error("--new-id requires --zon-through");

  const dbc = overlay ? null : openDbc(path);
  const source = dbc ?? openOverlay(path);
  if (source.recordCount === 0) throw new Error(`${path}: no rows`);
  const width = overlay && name === "Spell" ? Math.max(spellWidth, source.fieldCount) : source.fieldCount;
  const idField = fieldIndex(uint(opts.idField, "ID field"), width);
  const fields = projection(opts.fields, width);
  const flags = opts.hasFlag.map((spec) => flagFilter(spec, width));
  const isSpell335 = name === "Spell" && width === spellWidth;

  if (opts.diff !== undefined || opts.zonThrough !== undefined) {
    const id = ids.values().next().value;
    if (!dbc || id === undefined || ids.size !== 1 || opts.search !== undefined || opts.nameField !== undefined ||
        (opts.diff !== undefined && opts.zonThrough !== undefined))
      throw new Error("--diff and --zon-through are separate DBC modes requiring one exact --id");
    const row = exactRow(dbc, idField, id, path);

    if (opts.zonThrough !== undefined) {
      if (!isSpell335 || idField !== 0 || opts.fields !== undefined || opts.json)
        throw new Error("--zon-through requires a 234-field Spell.dbc with standard IDs and no --fields or --json");
      const last = fieldIndex(uint(opts.zonThrough, "last ZON field"), width);
      const newId = opts.newId === undefined ? id : uint(opts.newId, "new ID");
      const cells = Array.from({ length: last + 1 }, (_, index) => {
        const bits = dbc.field(row, index);
        const value = index === 0 ? newId : spellString(index) ? zonString(dbc.string(bits)) : bits;
        return `    ${value}, // ${index}`;
      });
      console.log(`.{\n${cells.join("\n")}\n},`);
      return;
    }

    const otherPath = resolveDbcPath(opts.diff!);
    const other = openDbc(otherPath);
    if (other.fieldCount !== width) throw new Error("cannot diff DBCs with different field counts");
    const otherRow = exactRow(other, idField, id, otherPath);
    const selected: Field[] = opts.fields === undefined
      ? Array.from({ length: width }, (_, index) => ({ index })) : fields;
    const changes = selected.flatMap(({ index, encoding }) => {
      const kind = encoding ?? (isSpell335 && spellString(index) ? "str" : "u32");
      const before = decodeDbc(dbc, row, index, kind);
      const after = decodeDbc(other, otherRow, index, kind);
      const equal = kind === "str" ? before === after : dbc.field(row, index) === other.field(otherRow, index);
      return equal ? [] : [{ field: index, before, after }];
    });
    if (changes.length === 0 && !opts.json) console.log("No changed fields.");
    else emit(changes, changes.map(({ field, before, after }) => [field, before, after]), opts.json);
    return;
  }

  if (overlay && fields.some(({ encoding }) => encoding !== undefined))
    throw new Error("field encodings apply only to DBCs; overlays report literal values");
  const defaultName = name === "Spell" && !isSpell335 ? undefined : names.get(name);
  const nameIndex = opts.nameField !== undefined ? uint(opts.nameField, "name field")
    : opts.search !== undefined ? defaultName : undefined;
  const search = opts.search?.toLowerCase();
  if (search !== undefined && nameIndex === undefined)
    throw new Error("--search requires --name-field for this table");
  if (nameIndex !== undefined) fieldIndex(nameIndex, width);

  const rows: { id: Cell; name?: string; values: Cell[] }[] = [];
  for (let row = 0; row < source.recordCount && rows.length < limit; row++) {
    const id = source.field(row, idField);
    if (ids.size > 0 && (typeof id !== "number" || !ids.has(id))) continue;
    if (dbc && !flags.every(({ index, mask }) => ((dbc.field(row, index) & mask) >>> 0) === mask)) continue;
    let name: string | undefined;
    if (nameIndex !== undefined) {
      const cell = dbc ? decodeDbc(dbc, row, nameIndex, "str") : source.field(row, nameIndex);
      name = typeof cell === "string" ? cell : "";
    }
    if (search !== undefined && !name?.toLowerCase().includes(search)) continue;
    const values = fields.map(({ index, encoding }) =>
      dbc ? decodeDbc(dbc, row, index, encoding ?? "u32") : source.field(row, index));
    rows.push({ id, name, values });
  }
  if (rows.length === 0 && !opts.json) throw new Error(`${path}: no matching rows`);
  emit(rows, rows.map(({ id, name, values }) => name === undefined ? [id, ...values] : [id, name, ...values]), opts.json);
}

try {
  run(program.args[0]!, program.opts<Options>());
} catch (error) {
  program.error(error instanceof Error ? error.message : String(error));
}
