#!/usr/bin/env bun
/**
 * m2_downport - rewrite a Cataclysm/MoP M2 (v265..v272) into a 3.3.5 M2 (v264).
 *
 * The WotLK and MoP M2 headers are byte-identical in layout: both carry
 * `M2Array<char> name` at 0x08 and `num_skin_profiles` at 0x44 (verified against
 * a model that ships unchanged in both clients, SPELLS\Kologarn_Arm_FadeIn.M2).
 * Only two things differ for the models we retroport:
 *
 *   1. `version` (272 -> 264) and the `global_flags` bits introduced after 3.3.5.
 *   2. Cata+ particle records are 492 bytes (M2Particle = M2ParticleOld + two
 *      multi-texture scroll arrays). 3.3.5 reads 476-byte records.
 *
 * Multi-texture data (the trailing 16 bytes) has no WotLK equivalent, so it is
 * dropped: the same trade-off MultiConverter makes, and the reason a downported
 * effect can look flatter than the original.
 *
 * Layout trick (from MultiConverter, ModelConverter.cs::Fix): the records are
 * shrunk by inserting 16 * count zero bytes at the end of the particle array and
 * then removing 16 bytes from the tail of each record. Every block that follows
 * the particle array therefore keeps its original file offset, so no other
 * offsets in the file have to be rewritten.
 *
 * Usage:
 *   bun scripts/m2_downport <in.m2> <out.m2> [<in.skin> <out.skin>]
 */
import { readFileSync, writeFileSync } from "node:fs";

type Bytes = Uint8Array<ArrayBuffer>;

const V264 = 264;
const PARTICLE_SIZE_335 = 476;
const PARTICLE_SIZE_CATA = 492;

/** global_flags bits that only exist after 3.3.5 (see wowdev M2 header table). */
const CATA_ONLY_FLAGS =
  (1 << 3) | // use_texture_combiner_combos
  (1 << 5) | // load_phys_data
  (1 << 7) | // set on every model since 4.0.1
  (1 << 8) | // camera related
  (1 << 9) | // new particle record
  (1 << 10) | // unknown 0x400
  (1 << 11) | // texture transforms use bone sequences
  (1 << 12) | // unknown 0x1000
  (1 << 13) | // chunked .anim files
  (1 << 14) | // unknown 0x4000
  (1 << 15); // unknown 0x8000

function fail(message: string): never {
  console.error(`m2_downport: ${message}`);
  process.exit(1);
}

function load(path: string): Bytes {
  return new Uint8Array(readFileSync(path)) as Bytes;
}

function u32(buf: Bytes, offset: number): number {
  return new DataView(buf.buffer, buf.byteOffset, buf.byteLength).getUint32(offset, true);
}

function setU32(buf: Bytes, offset: number, value: number): void {
  new DataView(buf.buffer, buf.byteOffset, buf.byteLength).setUint32(offset, value >>> 0, true);
}

function u8(buf: Bytes, offset: number): number {
  return new DataView(buf.buffer, buf.byteOffset, buf.byteLength).getUint8(offset);
}

function setU8(buf: Bytes, offset: number, value: number): void {
  new DataView(buf.buffer, buf.byteOffset, buf.byteLength).setUint8(offset, value);
}

function insertBytes(buf: Bytes, offset: number, count: number): Bytes {
  const out = new Uint8Array(buf.length + count);
  out.set(buf.subarray(0, offset), 0);
  out.set(buf.subarray(offset), offset + count);
  return out;
}

function removeBytes(buf: Bytes, offset: number, count: number): Bytes {
  const out = new Uint8Array(buf.length - count);
  out.set(buf.subarray(0, offset), 0);
  out.set(buf.subarray(offset + count), offset);
  return out;
}

/**
 * Shrink the particle array from 492- to 476-byte records without moving any
 * other data in the file.
 */
function convertParticles(buf: Bytes, count: number, offset: number, recordSize: number): Bytes {
  const end = offset + count * recordSize;
  if (end > buf.length) fail(`particle array (${count} @ ${offset}) runs past the end of the file`);

  // Grow the array by the bytes we are about to remove, so the tail stays put.
  let out = insertBytes(buf, end, (recordSize - PARTICLE_SIZE_335) * count);
  for (let i = count - 1; i >= 0; --i) {
    const tail = offset + i * recordSize + PARTICLE_SIZE_335;
    out = removeBytes(out, tail, recordSize - PARTICLE_SIZE_335);
  }

  // Per-record fixups that the client needs to render anything at all.
  for (let i = 0; i < count; ++i) {
    const rec = offset + i * PARTICLE_SIZE_335;
    const flags = u32(out, rec + 0x04);

    // 3.3.5 knows emitter types 1..4; Cata+ stores 5 (and more) at the same byte.
    if (u8(out, rec + 0x28) > 4) setU8(out, rec + 0x28, 4);

    // Multi-textured particles pack three 5-bit texture ids; keep the first.
    if (flags & 0x10000000) {
      const packed = u8(out, rec + 0x16) | (u8(out, rec + 0x17) << 8);
      setU8(out, rec + 0x16, packed & 0x1f);
      setU8(out, rec + 0x17, 0);
    }
  }
  return out;
}

/**
 * 3.3.5 skins are a 0x30-byte header, Cata+ ones 0x40. Only empty skins (pure
 * particle emitters, which is what spell visuals usually are) can be converted
 * by truncation - a real .skin carries index/submesh/batch data that also has to
 * be translated, which this tool deliberately does not do.
 *
 * Every stock 3.3.5 skin, empty or not, carries 0x15 in its last header word
 * (0x2C), so the output mirrors that instead of being all zeros.
 */
function convertSkin(buf: Bytes): Bytes {
  if (buf.length < 0x30) fail("skin file is too small to be a SKIN file");
  if (String.fromCharCode(...buf.subarray(0, 4)) !== "SKIN") fail("not a SKIN file");

  // indices, triangles, submeshes, batches: each is a (count, offset) pair at
  // 0x04, 0x0C, 0x14, 0x1C.
  for (const at of [0x04, 0x0c, 0x14, 0x1c]) {
    if (u32(buf, at) !== 0)
      fail("skin has geometry (non-empty indices/submeshes/batches); only empty particle-emitter skins are supported");
  }
  const out = new Uint8Array(0x30);
  out.set(buf.subarray(0, 4), 0); // "SKIN"
  setU32(out, 0x2c, 0x15);
  return out;
}

function main(): void {
  const args = process.argv.slice(2);
  const [inM2, outM2, inSkin, outSkin] = args;
  if (args.length !== 2 && args.length !== 4) {
    fail("usage: bun scripts/m2_downport <in.m2> <out.m2> [<in.skin> <out.skin>]");
  }
  if (inM2 === undefined || outM2 === undefined) fail("missing input or output path");

  let m2 = load(inM2);
  if (m2.length < 0x130) fail(`${inM2}: too small to be an M2`);

  const magic = String.fromCharCode(...m2.subarray(0, 4));
  if (magic === "MD21")
    fail(`${inM2}: chunked (Legion+) M2 - unwrap MD21 and merge .skel/.bone first (M2Mod + MultiConverter)`);
  if (magic !== "MD20") fail(`${inM2}: not an M2 (magic ${JSON.stringify(magic)})`);

  const version = u32(m2, 0x04);
  if (version > 272) fail(`${inM2}: version ${version} is not a Cata/MoP model (expected 265..272)`);

  if (version > V264) {
    const particleCount = u32(m2, 0x128);
    const particleOffset = u32(m2, 0x12c);
    if (particleCount > 0) {
      const cataRecords = version > 271 || (u32(m2, 0x10) & 0x200) !== 0;
      const recordSize = cataRecords ? PARTICLE_SIZE_CATA : PARTICLE_SIZE_335;
      m2 = convertParticles(m2, particleCount, particleOffset, recordSize);
    }

    setU32(m2, 0x10, u32(m2, 0x10) & ~CATA_ONLY_FLAGS);
    setU32(m2, 0x04, V264);
  }

  writeFileSync(outM2, m2);
  const particles = u32(m2, 0x128);
  console.log(
    `${outM2}: v${version} -> v264, ${m2.length} bytes, ${particles} particle emitter(s)` +
      (version <= V264 ? " (already 3.3.5, copied)" : ""),
  );

  if (inSkin !== undefined && outSkin !== undefined) {
    writeFileSync(outSkin, convertSkin(load(inSkin)));
    console.log(`${outSkin}: 0x30-byte empty skin`);
  }
}

main();
