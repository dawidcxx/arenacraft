//! Minimal reader for the MPQ v1 archives `ac launcher-server` builds.
//!
//! The launcher only needs one embedded file from a local patch archive: the
//! `patch-X.sum.txt` manifest. Reading it lets the update check compare content
//! versions without hashing the (potentially huge) archive itself.
//!
//! This is deliberately not a general MPQ library. It understands the subset
//! the server writes: v1 header, sector-based files, zlib or raw payloads. The
//! lookup walks the encrypted hash table and reads only the tables plus the one
//! payload it was asked for.

const std = @import("std");
const builtin = @import("builtin");

const header_size = 32;
const table_entry_size = 16;
/// `512 << 3`, matching the sector-size shift in the archives we read.
const sector_size: usize = 4096;

const hash_free = 0xFFFF_FFFF;
const flag_exists: u32 = 0x8000_0000;
const flag_encrypted: u32 = 0x0001_0000;
const flag_compress: u32 = 0x0000_0200;
const compression_zlib: u8 = 0x02;

/// Guard against a corrupt header asking for a gigantic table allocation.
const max_table_entries: u32 = 1 << 20;
/// The only file read through this path is a text manifest. Keep a corrupt
/// header from causing a giant allocation even if the archive claims otherwise.
const max_extracted_size: u32 = 16 << 20;

/// Read one file embedded in the archive at `archive_path`. `name` is the MPQ
/// path (backslash separated and case-insensitive, e.g. `patch-R.sum.txt`).
///
/// The returned bytes are owned by `allocator`. A missing/corrupt archive or
/// missing entry is reported as an error; callers treat that as "needs update".
pub fn readEmbeddedFile(
    allocator: std.mem.Allocator,
    io: std.Io,
    dir: std.Io.Dir,
    archive_path: []const u8,
    name: []const u8,
) ![]u8 {
    const file = try dir.openFile(io, archive_path, .{});
    defer file.close(io);
    return readEmbeddedFileFrom(allocator, io, file, name);
}

pub fn readEmbeddedFileFrom(
    allocator: std.mem.Allocator,
    io: std.Io,
    file: std.Io.File,
    name: []const u8,
) ![]u8 {
    const stat = try file.stat(io);
    if (stat.size < 4) return error.NotAnArchive;

    var magic: [4]u8 = undefined;
    try readAt(io, file, &magic, 0);
    if (!std.mem.eql(u8, &magic, "MPQ\x1a")) return error.NotAnArchive;
    if (stat.size < header_size) return error.Truncated;

    var header: [header_size]u8 = undefined;
    try readAt(io, file, &header, 0);
    if (readU16(&header, 12) != 0) return error.UnsupportedVersion;

    const archive_size: u64 = readU32(&header, 8);
    if (archive_size > stat.size) return error.Truncated;

    const hash_offset: u64 = readU32(&header, 16);
    const block_offset: u64 = readU32(&header, 20);
    const hash_count = readU32(&header, 24);
    const block_count = readU32(&header, 28);

    if (hash_count == 0 or block_count == 0) return error.InvalidTables;
    if (hash_count > max_table_entries or block_count > max_table_entries)
        return error.InvalidTables;

    std.log.debug("mpq: {d} bytes on disk, {d} bytes declared, {d} hash / {d} block entries", .{
        stat.size,
        archive_size,
        hash_count,
        block_count,
    });

    const hash_bytes = std.math.mul(u64, hash_count, table_entry_size) catch
        return error.InvalidTables;
    const block_bytes = std.math.mul(u64, block_count, table_entry_size) catch
        return error.InvalidTables;

    const hash_end = std.math.add(u64, hash_offset, hash_bytes) catch
        return error.InvalidTables;
    const block_end = std.math.add(u64, block_offset, block_bytes) catch
        return error.InvalidTables;
    if (hash_end > archive_size or block_end > archive_size) return error.Truncated;

    const hashes = try allocator.alloc(u8, @intCast(hash_bytes));
    defer allocator.free(hashes);
    try readAt(io, file, hashes, hash_offset);
    decryptBlock(hashString("(hash table)", 0x300), hashes);

    const blocks = try allocator.alloc(u8, @intCast(block_bytes));
    defer allocator.free(blocks);
    try readAt(io, file, blocks, block_offset);
    decryptBlock(hashString("(block table)", 0x300), blocks);

    const block_index = findHashEntry(hashes, hash_count, name) orelse
        return error.FileNotFound;
    if (block_index >= block_count) return error.InvalidTables;

    const entry = blocks[@as(usize, block_index) * table_entry_size ..][0..table_entry_size];
    const offset: u64 = readU32(entry, 0);
    const packed_size = readU32(entry, 4);
    const unpacked_size = readU32(entry, 8);
    const flags = readU32(entry, 12);

    if (flags & flag_exists == 0) return error.FileNotFound;
    if (flags & flag_encrypted != 0) return error.EncryptedFile;
    if (unpacked_size > max_extracted_size) return error.ExtractedTooLarge;

    std.log.debug("mpq: {s} at {d}, {d} packed / {d} stored bytes, flags 0x{x}", .{
        name,
        offset,
        packed_size,
        unpacked_size,
        flags,
    });

    const payload_end = std.math.add(u64, offset, packed_size) catch
        return error.Truncated;
    if (payload_end > archive_size) return error.Truncated;

    if (flags & flag_compress != 0) return readSectors(
        allocator,
        io,
        file,
        offset,
        packed_size,
        unpacked_size,
    );

    if (packed_size != unpacked_size) return error.SizeMismatch;
    const out = try allocator.alloc(u8, unpacked_size);
    errdefer allocator.free(out);
    try readAt(io, file, out, offset);
    return out;
}

/// Reads a compressed sector-based file: `(sector_count + 1)` offsets relative
/// to `offset`, followed by the sector data. A sector whose stored size equals
/// its raw size is uncompressed; otherwise its first byte is the compression
/// method byte. This is what the 3.3.5 client requires (it does not read the
/// single-unit shortcut), and what `src/launcher-server/mpq.zig` writes.
fn readSectors(
    allocator: std.mem.Allocator,
    io: std.Io,
    file: std.Io.File,
    offset: u64,
    packed_size: u32,
    unpacked_size: u32,
) ![]u8 {
    const size: usize = unpacked_size;
    const out = try allocator.alloc(u8, size);
    errdefer allocator.free(out);
    if (size == 0) return out;

    const sector_count = std.math.divCeil(usize, size, sector_size) catch unreachable;
    const table_bytes = (sector_count + 1) * @sizeOf(u32);
    if (table_bytes > packed_size) return error.Truncated;

    const table = try allocator.alloc(u8, table_bytes);
    defer allocator.free(table);
    try readAt(io, file, table, offset);

    for (0..sector_count) |index| {
        const start: usize = readU32(table, index * 4);
        const end: usize = readU32(table, (index + 1) * 4);
        if (end < start or end > packed_size) return error.Truncated;

        const dest = index * sector_size;
        const expected = @min(sector_size, size - dest);
        if (end - start == expected) {
            try readAt(io, file, out[dest..][0..expected], offset + @as(u64, start));
            continue;
        }

        if (end - start < 1) return error.Truncated;
        const compressed = try allocator.alloc(u8, end - start);
        defer allocator.free(compressed);
        try readAt(io, file, compressed, offset + @as(u64, start));
        if (compressed[0] != compression_zlib) return error.UnsupportedCompression;

        var in = std.Io.Reader.fixed(compressed[1..]);
        var window: [std.compress.flate.max_window_len]u8 = undefined;
        var decompressor = std.compress.flate.Decompress.init(&in, .zlib, &window);
        try decompressor.reader.readSliceAll(out[dest..][0..expected]);
    }
    return out;
}

fn readAt(io: std.Io, file: std.Io.File, buffer: []u8, offset: u64) !void {
    const read = try file.readPositionalAll(io, buffer, offset);
    if (read != buffer.len) return error.Truncated;
}

fn readU16(bytes: []const u8, offset: usize) u16 {
    return std.mem.readInt(u16, bytes[offset..][0..2], .little);
}

fn readU32(bytes: []const u8, offset: usize) u32 {
    return std.mem.readInt(u32, bytes[offset..][0..4], .little);
}

fn findHashEntry(table: []const u8, hash_count: u32, path: []const u8) ?u32 {
    const mask = hash_count - 1;
    var slot = hashString(path, 0x000) & mask;
    var probes: u32 = 0;
    while (probes < hash_count) : (probes += 1) {
        const entry = table[@as(usize, slot) * table_entry_size ..][0..table_entry_size];
        const block_index = readU32(entry, 12);
        if (block_index == hash_free) return null;
        if (readU32(entry, 0) == hashString(path, 0x100) and
            readU32(entry, 4) == hashString(path, 0x200))
        {
            return block_index;
        }
        slot = (slot + 1) & mask;
    }
    return null;
}

fn hashString(path: []const u8, offset: usize) u32 {
    var seed1: u32 = 0x7FED_7FED;
    var seed2: u32 = 0xEEEE_EEEE;
    for (path) |byte| {
        const ch: u32 = std.ascii.toUpper(byte);
        seed1 = cryptTable[offset + @as(usize, ch)] ^ (seed1 +% seed2);
        seed2 = ch +% seed1 +% seed2 +% (seed2 << 5) +% 3;
    }
    return seed1;
}

fn decryptBlock(seed_start: u32, bytes: []u8) void {
    var seed = seed_start;
    var seed2: u32 = 0xEEEE_EEEE;
    var i: usize = 0;
    while (i < bytes.len) : (i += 4) {
        const value = std.mem.readInt(u32, bytes[i..][0..4], .little);
        seed2 +%= cryptTable[0x400 + (seed & 0xFF)];
        const decrypted = value ^ (seed +% seed2);
        seed = ((~seed << 21) +% 0x1111_1111) | (seed >> 11);
        seed2 = decrypted +% seed2 +% (seed2 << 5) +% 3;
        std.mem.writeInt(u32, bytes[i..][0..4], decrypted, .little);
    }
}

/// StormLib's crypt table, generated at comptime (1280 u32 entries), matching
/// the writer in `src/launcher-server/mpq.zig`.
const cryptTable: [0x500]u32 = blk: {
    @setEvalBranchQuota(10_000);
    var table: [0x500]u32 = undefined;
    var seed: u32 = 0x0010_0001;
    for (0..0x100) |i| {
        var index = i;
        for (0..5) |_| {
            seed = (seed *% 125 +% 3) % 0x2A_AAAB;
            const high: u32 = (seed & 0xFFFF) << 16;
            seed = (seed *% 125 +% 3) % 0x2A_AAAB;
            table[index] = high | (seed & 0xFFFF);
            index += 0x100;
        }
    }
    break :blk table;
};

// -- Tests -----------------------------------------------------------------

const TestFile = struct {
    path: []const u8,
    data: []const u8,
    compress: bool = false,
};

/// Test-only archive builder, shared with the patcher tests so they can
/// exercise the embedded-manifest comparison without a server binary.
pub const test_support = if (builtin.is_test) struct {
    pub const File = TestFile;
    pub const build = buildTestArchive;
} else struct {};

test "reads a raw embedded file" {
    const allocator = std.testing.allocator;
    const manifest = "d41d8cd98f00b204e9800998ecf8427e  Interface\\Icons\\foo.blp\n";

    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();

    const archive = try buildTestArchive(allocator, &.{
        .{ .path = "patch-R.sum.txt", .data = manifest },
    });
    defer allocator.free(archive);
    try tmp.dir.writeFile(std.testing.io, .{ .sub_path = "patch-R.mpq", .data = archive });

    const extracted = try readEmbeddedFile(
        allocator,
        std.testing.io,
        tmp.dir,
        "patch-R.mpq",
        "patch-R.sum.txt",
    );
    defer allocator.free(extracted);
    try std.testing.expectEqualStrings(manifest, extracted);
}

test "reads a zlib embedded file" {
    const allocator = std.testing.allocator;
    // Highly compressible, and larger than the zlib framing overhead.
    const manifest = "0123456789abcdef" ++ "0123456789abcdef" ++ "0123456789abcdef" ++ "0123456789abcdef" ++
        "0123456789abcdef" ++ "0123456789abcdef" ++ "0123456789abcdef" ++ "0123456789abcdef" ++
        "0123456789abcdef" ++ "0123456789abcdef" ++ "0123456789abcdef" ++ "0123456789abcdef" ++
        "0123456789abcdef" ++ "0123456789abcdef" ++ "0123456789abcdef" ++ "0123456789abcdef";

    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();

    const archive = try buildTestArchive(allocator, &.{
        .{ .path = "patch-D.sum.txt", .data = manifest, .compress = true },
    });
    defer allocator.free(archive);
    try tmp.dir.writeFile(std.testing.io, .{ .sub_path = "patch-D.mpq", .data = archive });

    const extracted = try readEmbeddedFile(
        allocator,
        std.testing.io,
        tmp.dir,
        "patch-D.mpq",
        "patch-D.sum.txt",
    );
    defer allocator.free(extracted);
    try std.testing.expectEqualStrings(manifest, extracted);
}

test "reads a multi-sector embedded file" {
    const allocator = std.testing.allocator;
    var data: [10_000]u8 = undefined;
    @memset(&data, 'x');

    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();

    const archive = try buildTestArchive(allocator, &.{
        .{ .path = "patch-D.sum.txt", .data = &data, .compress = true },
    });
    defer allocator.free(archive);
    try tmp.dir.writeFile(std.testing.io, .{ .sub_path = "patch-D.mpq", .data = archive });

    const extracted = try readEmbeddedFile(
        allocator,
        std.testing.io,
        tmp.dir,
        "patch-D.mpq",
        "patch-D.sum.txt",
    );
    defer allocator.free(extracted);
    try std.testing.expectEqualStrings(&data, extracted);
}

test "missing entries and non-archives are reported" {
    const allocator = std.testing.allocator;

    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();

    const archive = try buildTestArchive(allocator, &.{
        .{ .path = "patch-R.sum.txt", .data = "x\n" },
    });
    defer allocator.free(archive);
    try tmp.dir.writeFile(std.testing.io, .{ .sub_path = "patch-R.mpq", .data = archive });
    try tmp.dir.writeFile(std.testing.io, .{ .sub_path = "not-mpq", .data = "hello" });

    try std.testing.expectError(
        error.FileNotFound,
        readEmbeddedFile(allocator, std.testing.io, tmp.dir, "patch-R.mpq", "patch-D.sum.txt"),
    );
    try std.testing.expectError(
        error.NotAnArchive,
        readEmbeddedFile(allocator, std.testing.io, tmp.dir, "not-mpq", "patch-R.sum.txt"),
    );
}

const Packed = struct {
    payload: []u8,
    compressed: bool,
};

/// Mirrors the server's per-sector packing so fixtures have the same shape as
/// production archives.
fn packTestFile(allocator: std.mem.Allocator, data: []const u8, allow_compress: bool) !Packed {
    if (!allow_compress or data.len == 0) {
        return .{ .payload = try allocator.dupe(u8, data), .compressed = false };
    }

    const sector_count = std.math.divCeil(usize, data.len, sector_size) catch unreachable;
    var parts: std.ArrayListUnmanaged([]u8) = .empty;
    defer {
        for (parts.items) |part| allocator.free(part);
        parts.deinit(allocator);
    }

    var any_compressed = false;
    for (0..sector_count) |index| {
        const start = index * sector_size;
        const end = @min(start + sector_size, data.len);
        const raw = data[start..end];

        const zlib = try zlibCompress(allocator, raw);
        if (zlib.len + 1 < raw.len) {
            const part = try allocator.alloc(u8, zlib.len + 1);
            part[0] = compression_zlib;
            @memcpy(part[1..], zlib);
            allocator.free(zlib);
            try parts.append(allocator, part);
            any_compressed = true;
        } else {
            allocator.free(zlib);
            try parts.append(allocator, try allocator.dupe(u8, raw));
        }
    }

    if (!any_compressed) {
        return .{ .payload = try allocator.dupe(u8, data), .compressed = false };
    }

    var data_len: usize = 0;
    for (parts.items) |part| data_len += part.len;

    const table_len = (sector_count + 1) * @sizeOf(u32);
    const out = try allocator.alloc(u8, table_len + data_len);
    var cursor = table_len;
    for (parts.items, 0..) |part, index| {
        std.mem.writeInt(u32, out[index * 4 ..][0..4], @intCast(cursor), .little);
        @memcpy(out[cursor..][0..part.len], part);
        cursor += part.len;
    }
    std.mem.writeInt(u32, out[sector_count * 4 ..][0..4], @intCast(cursor), .little);
    return .{ .payload = out, .compressed = true };
}

const TestEntry = struct {
    path: []const u8,
    payload: []u8,
    unpacked_size: u32,
    compressed: bool,
    offset: u32 = 0,
};

/// Builds the same v1/sector-based archive shape the server writes. Test-only:
/// this keeps the reader tests independent of the server binary.
fn buildTestArchive(allocator: std.mem.Allocator, files: []const TestFile) ![]u8 {
    var entries: std.ArrayListUnmanaged(TestEntry) = .empty;
    defer {
        for (entries.items) |entry| allocator.free(entry.payload);
        entries.deinit(allocator);
    }

    for (files) |file| {
        const stored = try packTestFile(allocator, file.data, file.compress);
        try entries.append(allocator, .{
            .path = file.path,
            .payload = stored.payload,
            .unpacked_size = @intCast(file.data.len),
            .compressed = stored.compressed,
        });
    }

    const alignment = 512;
    var cursor: usize = alignment;
    for (entries.items) |*entry| {
        cursor = std.mem.alignForward(usize, cursor, alignment);
        entry.offset = @intCast(cursor);
        cursor += entry.payload.len;
    }

    const hash_count = std.math.ceilPowerOfTwoAssert(u32, @max(@as(u32, @intCast(entries.items.len)), 4));
    const hash_table_offset = std.mem.alignForward(usize, cursor, alignment);
    const block_table_offset = hash_table_offset + hash_count * table_entry_size;
    const archive_size = std.mem.alignForward(
        usize,
        block_table_offset + entries.items.len * table_entry_size,
        alignment,
    );

    const out = try allocator.alloc(u8, archive_size);
    errdefer allocator.free(out);
    @memset(out, 0);

    std.mem.writeInt(u32, out[0..4], 0x1A51_504D, .little);
    std.mem.writeInt(u32, out[4..8], header_size, .little);
    std.mem.writeInt(u32, out[8..12], @intCast(archive_size), .little);
    std.mem.writeInt(u16, out[12..14], 0, .little);
    std.mem.writeInt(u16, out[14..16], 3, .little);
    std.mem.writeInt(u32, out[16..20], @intCast(hash_table_offset), .little);
    std.mem.writeInt(u32, out[20..24], @intCast(block_table_offset), .little);
    std.mem.writeInt(u32, out[24..28], hash_count, .little);
    std.mem.writeInt(u32, out[28..32], @intCast(entries.items.len), .little);

    for (entries.items, 0..) |entry, i| {
        @memcpy(out[entry.offset..][0..entry.payload.len], entry.payload);

        const block = out[block_table_offset + i * table_entry_size ..][0..table_entry_size];
        std.mem.writeInt(u32, block[0..4], entry.offset, .little);
        std.mem.writeInt(u32, block[4..8], @intCast(entry.payload.len), .little);
        std.mem.writeInt(u32, block[8..12], entry.unpacked_size, .little);
        std.mem.writeInt(
            u32,
            block[12..16],
            flag_exists | (if (entry.compressed) flag_compress else 0),
            .little,
        );
    }
    encryptBlock(
        hashString("(block table)", 0x300),
        out[block_table_offset..][0 .. entries.items.len * table_entry_size],
    );

    const hash_entries = try allocator.alloc(u8, hash_count * table_entry_size);
    defer allocator.free(hash_entries);
    @memset(hash_entries, 0xFF);
    for (entries.items, 0..) |entry, i| {
        var slot = hashString(entry.path, 0x000) & (hash_count - 1);
        while (readU32(hash_entries, @as(usize, slot) * table_entry_size + 12) != hash_free) {
            slot = (slot + 1) & (hash_count - 1);
        }
        const hash = hash_entries[@as(usize, slot) * table_entry_size ..][0..table_entry_size];
        std.mem.writeInt(u32, hash[0..4], hashString(entry.path, 0x100), .little);
        std.mem.writeInt(u32, hash[4..8], hashString(entry.path, 0x200), .little);
        std.mem.writeInt(u32, hash[12..16], @intCast(i), .little);
    }
    encryptBlock(hashString("(hash table)", 0x300), hash_entries);
    @memcpy(out[hash_table_offset..][0 .. hash_count * table_entry_size], hash_entries);

    return out;
}

fn encryptBlock(seed_start: u32, bytes: []u8) void {
    var seed = seed_start;
    var seed2: u32 = 0xEEEE_EEEE;
    var i: usize = 0;
    while (i < bytes.len) : (i += 4) {
        const value = std.mem.readInt(u32, bytes[i..][0..4], .little);
        seed2 +%= cryptTable[0x400 + (seed & 0xFF)];
        const encrypted = value ^ (seed +% seed2);
        seed = ((~seed << 21) +% 0x1111_1111) | (seed >> 11);
        seed2 = value +% seed2 +% (seed2 << 5) +% 3;
        std.mem.writeInt(u32, bytes[i..][0..4], encrypted, .little);
    }
}

fn zlibCompress(allocator: std.mem.Allocator, data: []const u8) ![]u8 {
    var out: std.Io.Writer.Allocating = try .initCapacity(allocator, 4096);
    defer out.deinit();

    var buffer: [std.compress.flate.max_window_len]u8 = undefined;
    var compressor = try std.compress.flate.Compress.init(&out.writer, &buffer, .zlib, .default);
    try compressor.writer.writeAll(data);
    try compressor.finish();

    return allocator.dupe(u8, out.written());
}
