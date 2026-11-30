import { afterAll, expect, test } from "bun:test";
import { mkdirSync, mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { ZON } from "zzon";
import { repoRoot } from "./lib/repo.ts";

const tmp = mkdtempSync(join(tmpdir(), "dbc-dump-"));
afterAll(() => rmSync(tmp, { recursive: true }));

function spellFile(dir: string, strings: Buffer, name: number, basePoints: number): string {
  const width = 234;
  const data = Buffer.alloc(20 + 12 * width * 4);
  data.write("WDBC");
  [12, width, width * 4, strings.length].forEach((value, i) => data.writeUInt32LE(value, 4 + i * 4));
  for (let row = 0; row < 12; row++) {
    const put = (field: number, value: number) => data.writeUInt32LE(value, 20 + (row * width + field) * 4);
    put(0, 100 + row);
    put(5, [0x80000000, 0x00080000, 0x80080004, 0x80080000][row] ?? 0);
    put(12, row === 2 ? 16 : 0);
    put(71, 6);
    put(80, basePoints);
    put(136, name);
    put(216, 0x3fc00000); // 1.5 as f32
  }
  mkdirSync(join(tmp, dir));
  const path = join(tmp, dir, "Spell.dbc");
  writeFileSync(path, Buffer.concat([data, strings]));
  return path;
}

const base = spellFile("base", Buffer.from('\0Tiny "Roar"\\Kit\0'), 1, 0xfffffffe);
const patched = spellFile("patched", Buffer.from('\0extra\0Tiny "Roar"\\Kit\0'), 7, 9);

function query(...args: string[]) {
  const { stdout, stderr, exitCode } = Bun.spawnSync(
    [process.execPath, join(repoRoot, "scripts", "dbc_dump"), ...args],
    { cwd: repoRoot },
  );
  return { stdout: stdout.toString(), stderr: stderr.toString(), exitCode };
}

test("WDBC queries default to ten rows and project only requested typed fields", () => {
  const limited = query(base, "--search", "ROAR", "--json");
  expect(limited.exitCode).toBe(0);
  expect(JSON.parse(limited.stdout)).toHaveLength(10);

  const exact = query(base, "--id", "111", "-f", "71-72,80:i32,136:str,216:f32", "--json");
  expect(exact.exitCode).toBe(0);
  expect(JSON.parse(exact.stdout)).toEqual([{ id: 111, values: [6, 0, -2, 'Tiny "Roar"\\Kit', 1.5] }]);
});

test("overlay queries read tracked ZON without DBC files and distinguish unset cells", () => {
  const icon = query("SpellIcon", "--overlay", "--id", "4400", "-f", "1", "--json");
  expect(icon.exitCode).toBe(0);
  expect(JSON.parse(icon.stdout)).toEqual([
    { id: 4400, values: ["Interface\\Icons\\priest_spell_leapoffaith_a"] },
  ]);
  const partial = query("Spell", "--overlay", "--id", "63848", "-f", "80,170", "--json");
  expect(partial.exitCode).toBe(0);
  expect(JSON.parse(partial.stdout)).toEqual([{ id: 63848, values: [9, null] }]);
});

test("flag queries require all bits, allow extra bits, and combine across fields", () => {
  const matches = query(base, "--has-flag", "5:0x80080000", "--json");
  expect(matches.exitCode).toBe(0);
  expect(JSON.parse(matches.stdout)).toEqual([{ id: 102, values: [] }, { id: 103, values: [] }]);

  const narrowed = query(base, "--has-flag", "5:0x80080000", "--has-flag", "12:16", "-f", "12", "--json");
  expect(narrowed.exitCode).toBe(0);
  expect(JSON.parse(narrowed.stdout)).toEqual([{ id: 102, values: [16] }]);
});

test("flag queries reject zero and out-of-range masks", () => {
  expect(query(base, "--has-flag", "5:0").stderr).toContain("flag mask must be nonzero");
  expect(query(base, "--has-flag", "5:0x100000000").stderr).toContain("invalid flag mask");
});

test("diff reports changed cells rather than relocated string offsets", () => {
  const result = query(base, "--id", "100", "--diff", patched, "--json");
  expect(result.exitCode).toBe(0);
  expect(JSON.parse(result.stdout)).toEqual([{ field: 80, before: 0xfffffffe, after: 9 }]);
});

test("generated spell prefixes preserve raw bits and round-trip escaped text as ZON", () => {
  const result = query(base, "--id", "100", "--new-id", "91999", "--zon-through", "136");
  expect(result.exitCode).toBe(0);
  const rows = ZON.parse(`.{\n${result.stdout}}`);
  expect(rows[0]).toHaveLength(137);
  expect(rows[0][0]).toBe(91999);
  expect(rows[0][80]).toBe(0xfffffffe);
  const path = join(tmp, "Spell.zon");
  writeFileSync(path, `.{\n${result.stdout}}`);
  const projected = query(path, "--id", "91999", "-f", "136", "--json");
  expect(projected.exitCode).toBe(0);
  expect(JSON.parse(projected.stdout)).toEqual([{ id: 91999, values: ['Tiny "Roar"\\Kit'] }]);
});

test("invalid fields and missing exact records fail with diagnostics", () => {
  expect(query(base, "-f", "234").stderr).toContain("outside this table");
  const missing = query(base, "--id", "999", "--zon-through", "80");
  expect(missing.exitCode).not.toBe(0);
  expect(missing.stderr).toContain("no row with ID 999");
});
