#!/usr/bin/env bun
/**
 * m2_downport - rewrite a Cataclysm/MoP M2 (v265..v272) into a 3.3.5 M2 (v264).
 *
 * The WotLK and MoP M2 headers are byte-identical in layout: both carry
 * `M2Array<char> name` at 0x08 and `num_skin_profiles` at 0x44 (verified against
 * a model that ships unchanged in both clients, SPELLS\Kologarn_Arm_FadeIn.M2).
 * The vertex/bone/sequence/track blocks are also layout-identical; only these
 * things differ for the models we retroport:
 *
 *   1. `version` (272 -> 264) and the `global_flags` bits introduced after 3.3.5
 *      (v264 only defines bits 0..4; see V264_GLOBAL_FLAGS).
 *   2. Cata+ particle records are 492 bytes (M2Particle = M2ParticleOld + two
 *      multi-texture scroll arrays). 3.3.5 reads 476-byte records.
 *   3. The `.skin` header grows from 0x30 to 0x40 bytes (Cata+ shadow batches),
 *      and Cata+ batch shader ids are not WotLK shader ids: 3.3.5 stores 0 in
 *      the on-disk batch and computes the real one at runtime from the blend
 *      modes. Geometry skins are rebuilt and their batches rewritten; see
 *      convertSkin.
 *   4. `textureCoordCombos` (the skin batches' texture-unit lookup, M2 header
 *      0x88/0x8C) is generated from the skin batches. Without it every
 *      `textureCoordComboIndex` indexes an empty array and the client reads
 *      out of bounds - the reason a converted mesh used to crash the client.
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

/**
 * v264 only defines global_flags bits 0..4 (`tilt_x`, `tilt_y`, unused,
 * `use_texture_combiner_combos`, unused). Everything from 0x20 up is a later
 * expansion's bit; `0x80` in particular is MoP's "tattoo glow" flag
 * (wowdev M2 global_flags), which 3.3.5 must not see.
 */
const V264_GLOBAL_FLAGS = 0x1f;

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

function u16(buf: Bytes, offset: number): number {
  return new DataView(buf.buffer, buf.byteOffset, buf.byteLength).getUint16(offset, true);
}

function setU16(buf: Bytes, offset: number, value: number): void {
  new DataView(buf.buffer, buf.byteOffset, buf.byteLength).setUint16(offset, value & 0xffff, true);
}

function align16(value: number): number {
  return (value + 15) & ~15;
}

function appendU16s(buf: Bytes, values: number[]): { data: Bytes; offset: number } {
  const offset = buf.length;
  const out = new Uint8Array(buf.length + values.length * 2) as Bytes;
  out.set(buf, 0);
  const view = new DataView(out.buffer);
  for (let i = 0; i < values.length; ++i) view.setInt16(offset + i * 2, values[i]!, true);
  return { data: out, offset };
}

interface ConvertedSkin {
  data: Bytes;
  /** Entries of the M2's `textureCoordCombos` table that the batches reference. */
  textureUnits: number[];
}

/**
 * 3.3.5 skins use a 0x30-byte header; Cata+ skins use 0x40 (the extra M2Array is
 * the Cata+ shadow-batch list). The data blocks themselves are layout-identical:
 *
 *   0x04 vertices  (uint16, local -> global vertex lookup)
 *   0x0C indices   (uint16, triangle list into the local vertices)
 *   0x14 bones     (uint8[4] per vertex, bone-lookup indices)
 *   0x1C submeshes (0x30 bytes each)
 *   0x24 batches   (0x18 bytes each)
 *   0x2C boneCountMax
 *
 * So a geometry skin is converted by copying those five blocks into a new
 * 0x30-byte header, dropping the shadow batches, 16-byte aligning each block
 * (stock files do the same) and recomputing boneCountMax (stock values are
 * 21/53/64/256; the Cata+ source often stores 0).
 *
 * The batches themselves are rewritten the way MultiConverter's SkinFix does it
 * (see https://github.com/Tyrallis/MultiConverter):
 *
 *   - WotLK keeps 0 in the on-disk shader id and derives the real shader from
 *     the material + blend modes at runtime; the Cata+ shader id is not one.
 *   - `textureCoordComboIndex` must index the M2's `textureCoordCombos` table,
 *     so the batch rewrite collects the referenced texture units and the caller
 *     appends them to the M2. A zero-length table crashes the 3.3.5 client.
 *   - Cata+ submeshes with a non-zero `Level` are cascaded LODs WotLK cannot
 *     address and are zeroed out.
 *
 * Post-3.3.5 (>= 0x8000) shader ids need the multi-texture/combiner rewrite;
 * the tool refuses them rather than shipping an unreadable mesh.
 */
function convertSkin(buf: Bytes, m2Version: number): ConvertedSkin {
  if (buf.length < 0x30) fail("skin file is too small to be a SKIN file");
  if (String.fromCharCode(...buf.subarray(0, 4)) !== "SKIN") fail("not a SKIN file");

  // Already 3.3.5: no conversion needed.
  if (m2Version <= V264) return { data: buf, textureUnits: [] };

  const verticesCount = u32(buf, 0x04);
  const verticesOffset = u32(buf, 0x08);
  const indicesCount = u32(buf, 0x0c);
  const indicesOffset = u32(buf, 0x10);
  const bonesCount = u32(buf, 0x14);
  const bonesOffset = u32(buf, 0x18);
  const submeshCount = u32(buf, 0x1c);
  const submeshOffset = u32(buf, 0x20);
  const batchCount = u32(buf, 0x24);
  const batchOffset = u32(buf, 0x28);

  const empty =
    verticesCount === 0 && indicesCount === 0 && bonesCount === 0 && submeshCount === 0 && batchCount === 0;
  if (empty) {
    const out = new Uint8Array(0x30) as Bytes;
    out.set(buf.subarray(0, 4), 0); // "SKIN"
    setU32(out, 0x2c, 0x15); // 21, the stock empty-skin bone count
    return { data: out, textureUnits: [] };
  }

  const fits = (count: number, offset: number, elementSize: number): boolean =>
    count === 0 || (offset >= 0x30 && offset + count * elementSize <= buf.length);
  if (!fits(verticesCount, verticesOffset, 2)) fail("skin vertices/indices block runs past the end of the file");
  if (!fits(indicesCount, indicesOffset, 2)) fail("skin indices block runs past the end of the file");
  if (!fits(bonesCount, bonesOffset, 4)) fail("skin bones block runs past the end of the file");
  if (!fits(submeshCount, submeshOffset, 0x30)) fail("skin submesh block runs past the end of the file");
  if (!fits(batchCount, batchOffset, 0x18)) fail("skin batch block runs past the end of the file");
  if (bonesCount !== verticesCount) fail(`skin has ${bonesCount} bone entries for ${verticesCount} vertices`);

  let maxBoneCount = 0;
  for (let i = 0; i < submeshCount; ++i) {
    const at = submeshOffset + i * 0x30;
    const level = u16(buf, at + 0x02);
    const vertexStart = u16(buf, at + 0x04);
    const vertexCount = u16(buf, at + 0x06);
    const indexStart = u16(buf, at + 0x08) + (level << 16);
    const indexCount = u16(buf, at + 0x0a);
    const boneCount = u16(buf, at + 0x0c);
    if (vertexStart + vertexCount > verticesCount)
      fail(`skin submesh ${i} vertex range ${vertexStart}+${vertexCount} overruns ${verticesCount}`);
    if (indexStart + indexCount > indicesCount)
      fail(`skin submesh ${i} index range ${indexStart}+${indexCount} overruns ${indicesCount}`);
    if (indexCount % 3 !== 0) fail(`skin submesh ${i} index count ${indexCount} is not a multiple of 3`);
    if (boneCount > maxBoneCount) maxBoneCount = boneCount;
  }
  for (let i = 0; i < batchCount; ++i) {
    const at = batchOffset + i * 0x18;
    const shaderId = u16(buf, at + 0x02);
    if (shaderId >= 0x8000)
      fail(`skin batch ${i} uses post-3.3.5 shader id 0x${shaderId.toString(16)}; not convertible`);
    if (u16(buf, at + 0x04) >= submeshCount) fail(`skin batch ${i} references submesh ${u16(buf, at + 0x04)}`);
  }

  // WotLK stores maximum bones per draw call; values seen in stock skins are
  // 21/53/64/256. Pick the smallest that fits this skin.
  const fittingBoneCount = [21, 53, 64, 256].find((value) => value >= maxBoneCount);
  if (fittingBoneCount === undefined) fail(`skin needs ${maxBoneCount} bones per draw call (max 256)`);
  let boneCountMax = fittingBoneCount;
  const sourceBoneCountMax = u32(buf, 0x2c);
  if (sourceBoneCountMax >= maxBoneCount && sourceBoneCountMax !== 0) boneCountMax = sourceBoneCountMax;

  const outVertices = 0x30;
  const outIndices = align16(outVertices + verticesCount * 2);
  const outBones = align16(outIndices + indicesCount * 2);
  const outSubmeshes = align16(outBones + bonesCount * 4);
  const outBatches = align16(outSubmeshes + submeshCount * 0x30);
  const total = align16(outBatches + batchCount * 0x18);

  const out = new Uint8Array(total) as Bytes;
  out.set(buf.subarray(0, 4), 0); // "SKIN"
  const writeArray = (headerAt: number, count: number, offset: number): void => {
    setU32(out, headerAt, count);
    setU32(out, headerAt + 4, offset);
  };
  writeArray(0x04, verticesCount, outVertices);
  writeArray(0x0c, indicesCount, outIndices);
  writeArray(0x14, bonesCount, outBones);
  writeArray(0x1c, submeshCount, outSubmeshes);
  writeArray(0x24, batchCount, outBatches);
  setU32(out, 0x2c, boneCountMax);

  out.set(buf.subarray(verticesOffset, verticesOffset + verticesCount * 2), outVertices);
  out.set(buf.subarray(indicesOffset, indicesOffset + indicesCount * 2), outIndices);
  out.set(buf.subarray(bonesOffset, bonesOffset + bonesCount * 4), outBones);
  out.set(buf.subarray(submeshOffset, submeshOffset + submeshCount * 0x30), outSubmeshes);
  out.set(buf.subarray(batchOffset, batchOffset + batchCount * 0x18), outBatches);

  // MultiConverter SkinFix::FixSubmesh: a submesh with a non-zero `Level` is a
  // Cata+ cascaded LOD that 3.3.5 cannot address; zero its ranges so nothing is
  // drawn for it. boneInfluences must be at least 1.
  for (let i = 0; i < submeshCount; ++i) {
    const at = outSubmeshes + i * 0x30;
    if (u16(out, at + 0x02) > 0) {
      for (let k = at + 0x02; k < at + 0x14; ++k) out[k] = 0;
    } else if (u8(out, at + 0x10) === 0) {
      setU8(out, at + 0x10, 1);
    }
    setU8(out, at + 0x11, 0); // high byte of boneInfluences
  }

  // MultiConverter SkinFix::FixTexUnit, for Cata-style (< 0x8000) shader ids.
  const textureUnits: number[] = [];
  for (let i = 0; i < batchCount; ++i) {
    const at = outBatches + i * 0x18;
    const shaderId = u16(out, at + 0x02);
    const blend1 = (shaderId >> 4) & 0x07;
    const blend2 = shaderId & 0x07;
    const textureCount = u16(out, at + 0x0e);

    if (textureCount > 1 && (shaderId & 0x4000) !== 0 && blend1 !== 0 && blend2 !== 0)
      fail(
        `skin batch ${i} blends two textures through a second-texture-material override ` +
          `(shader id 0x${shaderId.toString(16)}); not convertible by this tool`,
      );

    setU16(out, at + 0x02, 0); // WotLK derives the shader at runtime
    setU8(out, at, u8(out, at) & 0x10); // only the "batch compatible" bit survives

    // Bit 0x80 in the source shader id selects the second UV set, stored as -1
    // in the lookup (WotLK keeps texture units in a signed short array).
    const unit = (shaderId & 0x80) !== 0 ? -1 : 0;
    let index = textureUnits.indexOf(unit);
    if (index < 0) {
      index = textureUnits.length;
      textureUnits.push(unit);
    }
    setU16(out, at + 0x12, index); // textureCoordComboIndex
    setU16(out, at + 0x0e, 1);
  }

  console.log(
    `  skin: ${verticesCount} vertices, ${indicesCount / 3} triangles, ${submeshCount} submeshes, ` +
      `${batchCount} batches, boneCountMax ${boneCountMax}, ${textureUnits.length} texture unit(s)`,
  );
  return { data: out, textureUnits };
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

  // The M2's texture-unit lookup is generated from the skin batches, so the
  // skin has to be converted before the M2 is written.
  const skin = inSkin !== undefined && outSkin !== undefined ? convertSkin(load(inSkin), version) : undefined;

  if (version > V264) {
    const particleCount = u32(m2, 0x128);
    const particleOffset = u32(m2, 0x12c);
    if (particleCount > 0) {
      const cataRecords = version > 271 || (u32(m2, 0x10) & 0x200) !== 0;
      const recordSize = cataRecords ? PARTICLE_SIZE_CATA : PARTICLE_SIZE_335;
      m2 = convertParticles(m2, particleCount, particleOffset, recordSize);
    }

    setU32(m2, 0x10, u32(m2, 0x10) & V264_GLOBAL_FLAGS);
    setU32(m2, 0x04, V264);

    if (skin !== undefined && skin.textureUnits.length > 0) {
      const appended = appendU16s(m2, skin.textureUnits);
      m2 = appended.data;
      setU32(m2, 0x88, skin.textureUnits.length);
      setU32(m2, 0x8c, appended.offset);
    }
  }

  writeFileSync(outM2, m2);
  const particles = u32(m2, 0x128);
  console.log(
    `${outM2}: v${version} -> v264, ${m2.length} bytes, ${particles} particle emitter(s)` +
      (version <= V264 ? " (already 3.3.5, copied)" : ""),
  );

  if (skin !== undefined && outSkin !== undefined) {
    writeFileSync(outSkin, skin.data);
    console.log(`${outSkin}: 0x30-byte skin, ${skin.data.length} bytes`);
  }
}

main();
