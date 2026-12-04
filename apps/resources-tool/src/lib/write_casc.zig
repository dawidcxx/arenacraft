const std = @import("std");
const Io = std.Io;
const Md5 = std.crypto.hash.Md5;
const Key = [Md5.digest_length]u8;

extern fn hashlittle(bytes: [*]const u8, len: usize, seed: u32) u32;

const span_header_size = 30;
const offset_bits = 30;
const segment_size = 1 << offset_bits;
const segment_count = 1 << (40 - offset_bits); // The index stores 40-bit offsets.
const frame_size = 1024 * 1024;
const frame_entry_size = 24;
const max_name_bytes = 259; // Leave room for the NUL in Windows CascLib's MAX_PATH field.
const page_size = 4096;
const encoding_entry_size = 38;
const page_entries = (page_size - 2) / encoding_entry_size; // Leave a zero count terminator.
const index_entry_size = 18;
const index_header_size = 40;
const index_max_entries = (32 * 1024 * 1024 - index_header_size) / index_entry_size;

// An unresolved first row selects the text ROOT handler even for an empty archive.
// It also prevents CascLib from treating a leading '#' in a real path as a header.
const root_first_row = "!local-casc|00000000000000000000000000000000\n";
const download_data: [16]u8 = blk: {
    var header: [16]u8 = @splat(0);
    header[0..4].* = "DL\x03\x10".*; // No CDN entries or tags.
    break :blk header;
};

const Input = struct {
    path: []const u8,
    key: Key = undefined,
};

const Entry = struct {
    ekey: Key,
    position: u40,
    encoded_size: u32,
    content_size: u32,
};

const Entries = std.array_hash_map.Auto(Key, Entry);

/// Write a local-only CascLib 3.0 storage into a new, empty destination.
/// Names must be unique under ASCII case folding (including file/folder
/// conflicts), relative, slash-normalized ASCII paths of at most 259 bytes.
/// Each BLTE record must fit within one of up to 1,024 1 GiB segments.
/// The single local index can describe up to 1,864,132 unique records,
/// including the three manifests.
/// The caller owns cleanup if creation fails.
pub fn create(io: Io, allocator: std.mem.Allocator, dest: Io.Dir, source: Io.Dir, files: []const []const u8) !void {
    const inputs = try allocator.alloc(Input, files.len);
    defer allocator.free(inputs);

    var root_size: u64 = root_first_row.len;
    for (inputs, files) |*input, path| {
        try validatePath(path);
        input.* = .{ .path = path };
        root_size += path.len + 34; // Pipe, 32 hex digits and newline.
        if (root_size > segment_size) return error.CascRecordTooLarge;
    }
    std.mem.sortUnstable(Input, inputs, {}, pathLessThan);
    for (inputs, 0..) |input, i| {
        if (i == 0) continue;
        const prev = inputs[i - 1].path;
        if (std.ascii.startsWithIgnoreCase(input.path, prev) and
            (input.path.len == prev.len or input.path[prev.len] == '/'))
            return error.CascPathConflict;
    }

    const data = try dest.createDirPathOpen(io, "Data/data", .{});
    defer data.close(io);
    var segments: Segments = .{ .io = io, .dir = data, .file = try openSegment(io, data, 0) };
    defer segments.file.close(io);

    var entries: Entries = .empty;
    defer entries.deinit(allocator);
    var out_buffer: [64 * 1024]u8 = undefined;
    for (inputs) |*input| {
        const file = try source.openFile(io, input.path, .{ .follow_symlinks = false, .resolve_beneath = true });
        defer file.close(io);
        const stat = try file.stat(io);
        if (stat.kind != .file) return error.CascSourceNotRegularFile;
        var record = try segments.begin(stat.size, &out_buffer);
        var read_buffer: [64 * 1024]u8 = undefined;
        while (record.remaining != 0) {
            const chunk = read_buffer[0..@min(record.remaining, read_buffer.len)];
            if (try file.readPositionalAll(io, chunk, stat.size - record.remaining) != chunk.len)
                return error.CascSourceChanged;
            try record.write(chunk);
        }
        if (try file.length(io) != stat.size) return error.CascSourceChanged;
        input.key = try record.finish(allocator, &entries);
    }

    var root = try segments.begin(root_size, &out_buffer);
    try root.write(root_first_row);
    for (inputs) |input| {
        var row_buf: [max_name_bytes + 34]u8 = undefined;
        const row = std.fmt.bufPrint(&row_buf, "{s}|{s}\n", .{ input.path, hex(input.key) }) catch unreachable;
        try root.write(row);
    }
    const root_key = try root.finish(allocator, &entries);

    var download = try segments.begin(download_data.len, &out_buffer);
    try download.write(&download_data);
    const download_key = try download.finish(allocator, &entries);

    entries.sortUnstable(ByContentKey{ .keys = entries.keys() });
    const encoding_key = try writeEncoding(&segments, allocator, &entries, &out_buffer);

    entries.sortUnstable(ByEncodedKey{ .values = entries.values() });
    try writeIndex(io, data, entries.values(), &out_buffer);
    try writeBuildInfo(io, dest, root_key, entries.get(download_key).?, download_key, entries.get(encoding_key).?, encoding_key);
}

fn validatePath(path: []const u8) !void {
    if (path.len == 0 or path.len > max_name_bytes) return error.InvalidCascPath;
    // CascLib 3.0 indexes its filename tables with char (which can be signed),
    // treats colons as mount points, and splits ROOT rows at pipes and line breaks.
    for (path) |c| {
        if (c >= 0x80 or c == 0 or c == '|' or c == '\r' or c == '\n' or c == '\\' or c == ':')
            return error.InvalidCascPath;
    }
    var parts = std.mem.splitScalar(u8, path, '/');
    while (parts.next()) |part| {
        if (part.len == 0 or std.mem.eql(u8, part, ".") or std.mem.eql(u8, part, ".."))
            return error.InvalidCascPath;
    }
}

fn pathLessThan(_: void, a: Input, b: Input) bool {
    const shared = @min(a.path.len, b.path.len);
    for (a.path[0..shared], b.path[0..shared]) |ac, bc| {
        const x = std.ascii.toLower(ac);
        const y = std.ascii.toLower(bc);
        // Slashes sort first so file/folder conflicts are adjacent.
        if (x != y) return x == '/' or (y != '/' and x < y);
    }
    return a.path.len < b.path.len;
}

fn openSegment(io: Io, dir: Io.Dir, segment: u16) !Io.File {
    var buf: [9]u8 = undefined;
    const name = std.fmt.bufPrint(&buf, "data.{d:0>3}", .{segment}) catch unreachable;
    return dir.createFile(io, name, .{ .exclusive = true });
}

const Segments = struct {
    io: Io,
    dir: Io.Dir,
    file: Io.File,
    number: u16 = 0,
    offset: u32 = 0,

    fn begin(segments: *Segments, size: u64, buf: []u8) !Record {
        if (size > segment_size) return error.CascRecordTooLarge;
        const frames: u32 = if (size > frame_size) @intCast(std.math.divCeil(u64, size, frame_size) catch unreachable) else 0;
        const header_size: u32 = if (frames == 0) 8 else 12 + frames * frame_entry_size;
        const encoded_size = span_header_size + header_size + @max(frames, 1) + size;
        if (encoded_size > segment_size) return error.CascRecordTooLarge;
        if (segments.offset + encoded_size > segment_size) {
            if (segments.number + 1 == segment_count) return error.CascStorageTooLarge;
            const next = try openSegment(segments.io, segments.dir, segments.number + 1);
            segments.file.close(segments.io);
            segments.file = next;
            segments.number += 1;
            segments.offset = 0;
        }

        var record: Record = .{
            .segments = segments,
            .writer = segments.file.writer(segments.io, buf),
            .content_size = @intCast(size),
            .encoded_size = @intCast(encoded_size),
            .remaining = @intCast(size),
            .framed = frames != 0,
            .next_frame = segments.offset + span_header_size + 12,
        };
        var header = "BLTE\x00\x00\x00\x00\x0f\x00\x00\x00".*;
        if (record.framed) {
            std.mem.writeInt(u32, header[4..8], header_size, .big);
            std.mem.writeInt(u24, header[9..12], @intCast(frames), .big);
        }
        const blte = header[0..if (record.framed) @as(usize, 12) else 8];
        record.encoded_hash.update(blte);
        try segments.file.writePositionalAll(segments.io, blte, segments.offset + span_header_size);
        try record.writer.seekTo(segments.offset + span_header_size + header_size);
        if (!record.framed) {
            record.encoded_hash.update("N");
            try record.writer.interface.writeByte('N');
        }
        return record;
    }
};

const Record = struct {
    segments: *Segments,
    writer: Io.File.Writer,
    content_size: u32,
    encoded_size: u32,
    remaining: u32,
    framed: bool,
    next_frame: u32,
    frame_bytes: u32 = 0,
    content_hash: Md5 = Md5.init(.{}),
    encoded_hash: Md5 = Md5.init(.{}),
    frame_hash: Md5 = Md5.init(.{}),

    fn write(record: *Record, bytes: []const u8) !void {
        std.debug.assert(bytes.len <= record.remaining);
        record.content_hash.update(bytes);
        if (!record.framed) {
            record.encoded_hash.update(bytes);
            try record.writer.interface.writeAll(bytes);
            record.remaining -= @intCast(bytes.len);
            return;
        }

        var pending = bytes;
        while (pending.len != 0) {
            if (record.frame_bytes == 0) {
                record.frame_hash.update("N");
                try record.writer.interface.writeByte('N');
            }
            const chunk = pending[0..@min(frame_size - record.frame_bytes, pending.len)];
            record.frame_hash.update(chunk);
            try record.writer.interface.writeAll(chunk);
            record.frame_bytes += @intCast(chunk.len);
            record.remaining -= @intCast(chunk.len);
            pending = pending[chunk.len..];
            if (record.frame_bytes == frame_size or record.remaining == 0) {
                var frame: [frame_entry_size]u8 = undefined;
                std.mem.writeInt(u32, frame[0..4], record.frame_bytes + 1, .big);
                std.mem.writeInt(u32, frame[4..8], record.frame_bytes, .big);
                record.frame_hash.final(frame[8..24]);
                record.encoded_hash.update(&frame);
                try record.segments.file.writePositionalAll(record.segments.io, &frame, record.next_frame);
                record.next_frame += frame.len;
                record.frame_bytes = 0;
                record.frame_hash = Md5.init(.{});
            }
        }
    }

    fn finish(record: *Record, allocator: std.mem.Allocator, entries: *Entries) !Key {
        std.debug.assert(record.remaining == 0);
        const segments = record.segments;
        const ckey = record.content_hash.finalResult();
        const ekey = record.encoded_hash.finalResult();
        if (std.mem.allEqual(u8, &ckey, 0) or std.mem.allEqual(u8, &ekey, 0))
            return error.CascKeyCollision;
        const result = try entries.getOrPut(allocator, ckey);
        if (result.found_existing) {
            // Different paths can share a CKey; CascLib creates a node per path.
            if (!std.mem.eql(u8, &result.value_ptr.ekey, &ekey) or result.value_ptr.content_size != record.content_size)
                return error.CascKeyCollision;
            try segments.file.setLength(segments.io, segments.offset);
        } else {
            if (entries.count() > index_max_entries) return error.CascIndexTooLarge;
            try record.writer.interface.flush();
            var header: [span_header_size]u8 = @splat(0);
            for (ekey, 0..) |byte, i| header[ekey.len - 1 - i] = byte;
            std.mem.writeInt(u32, header[16..20], record.encoded_size, .little);
            try segments.file.writePositionalAll(segments.io, &header, segments.offset);
            result.value_ptr.* = .{
                .ekey = ekey,
                .position = (@as(u40, segments.number) << offset_bits) | segments.offset,
                .encoded_size = record.encoded_size,
                .content_size = record.content_size,
            };
            segments.offset += record.encoded_size;
        }
        return ckey;
    }
};

const ByContentKey = struct {
    keys: []const Key,
    pub fn lessThan(ctx: ByContentKey, a: usize, b: usize) bool {
        return std.mem.order(u8, &ctx.keys[a], &ctx.keys[b]) == .lt;
    }
};

const ByEncodedKey = struct {
    values: []const Entry,
    pub fn lessThan(ctx: ByEncodedKey, a: usize, b: usize) bool {
        return std.mem.order(u8, &ctx.values[a].ekey, &ctx.values[b].ekey) == .lt;
    }
};

fn fillEncodingPage(page: *[page_size]u8, keys: []const Key, values: []const Entry) void {
    @memset(page, 0);
    for (keys, values, 0..) |ckey, entry, i| {
        const row = page[i * encoding_entry_size ..][0..encoding_entry_size];
        std.mem.writeInt(u16, row[0..2], 1, .little);
        std.mem.writeInt(u32, row[2..6], entry.content_size, .big);
        row[6..22].* = ckey;
        row[22..38].* = entry.ekey;
    }
}

fn writeEncoding(segments: *Segments, allocator: std.mem.Allocator, entries: *Entries, buf: []u8) !Key {
    const pages = std.math.divCeil(usize, entries.count(), page_entries) catch unreachable;
    var header: [22]u8 = @splat(0);
    header[0..9].* = "EN\x01\x10\x10\x00\x04\x00\x04".*;
    std.mem.writeInt(u32, header[9..13], @intCast(pages), .big);
    var record = try segments.begin(header.len + @as(u64, pages) * (32 + page_size), buf);
    try record.write(&header);

    // Generate pages twice instead of holding a copy of the ENCODING manifest:
    // the table of first keys and page hashes goes before the pages themselves.
    var page: [page_size]u8 = undefined;
    const keys = entries.keys();
    const values = entries.values();
    for (0..pages) |i| {
        const first = i * page_entries;
        const end = @min(first + page_entries, keys.len);
        fillEncodingPage(&page, keys[first..end], values[first..end]);
        var page_header: [32]u8 = undefined;
        page_header[0..16].* = keys[first];
        Md5.hash(&page, page_header[16..32], .{});
        try record.write(&page_header);
    }
    for (0..pages) |i| {
        const first = i * page_entries;
        const end = @min(first + page_entries, keys.len);
        fillEncodingPage(&page, keys[first..end], values[first..end]);
        try record.write(&page);
    }
    return record.finish(allocator, entries);
}

fn hex(key: Key) [32]u8 {
    return std.fmt.bytesToHex(key, .lower);
}

fn writeBuildInfo(io: Io, dir: Io.Dir, root: Key, download: Entry, download_key: Key, encoding: Entry, encoding_key: Key) !void {
    var build_buf: [512]u8 = undefined;
    const build = std.fmt.bufPrint(&build_buf,
        \\build-uid = s1
        \\build-name = local-1
        \\root = {s}
        \\download = {s} {s}
        \\download-size = {d} {d}
        \\encoding = {s} {s}
        \\encoding-size = {d} {d}
        \\
    , .{ hex(root), hex(download_key), hex(download.ekey), download.content_size, download.encoded_size, hex(encoding_key), hex(encoding.ekey), encoding.content_size, encoding.encoded_size }) catch unreachable;

    var build_key: Key = undefined;
    Md5.hash(build, &build_key, .{});
    const key_hex = hex(build_key);
    var path_buf: [64]u8 = undefined;
    const config_path = std.fmt.bufPrint(&path_buf, "Data/config/{s}/{s}/{s}", .{ key_hex[0..2], key_hex[2..4], key_hex }) catch unreachable;
    try dir.createDirPath(io, std.fs.path.dirname(config_path).?);
    try dir.writeFile(io, .{ .sub_path = config_path, .data = build });

    var info_buf: [256]u8 = undefined;
    const info = std.fmt.bufPrint(&info_buf,
        \\Active!DEC:1|Build Key!HEX:16|CDN Key!HEX:16|Version!STRING:0|Product!STRING:0
        \\1|{s}|00000000000000000000000000000000|1.0.0.1|s1
        \\
    , .{key_hex}) catch unreachable;
    try dir.writeFile(io, .{ .sub_path = ".build.info", .data = info });
}

fn writeIndex(io: Io, dir: Io.Dir, entries: []const Entry, buf: []u8) !void {
    const file = try dir.createFile(io, "0000000001.idx", .{ .exclusive = true });
    defer file.close(io);
    var head: [index_header_size]u8 = @splat(0);
    // Guarded version-7 header, eight bytes of padding, then the entry guard.
    head[8..16].* = .{ 7, 0, 0, 0, 4, 5, 9, offset_bits };
    std.mem.writeInt(u64, head[16..24], segment_size, .little);
    std.mem.writeInt(u32, head[0..4], 16, .little);
    std.mem.writeInt(u32, head[4..8], hashlittle(head[8..24], 16, 0), .little);
    std.mem.writeInt(u32, head[32..36], @intCast(entries.len * index_entry_size), .little);
    var writer = file.writer(io, buf);
    try writer.seekTo(head.len);

    var hash: u32 = 0;
    for (entries, 0..) |entry, i| {
        const prefix = entry.ekey[0..9];
        if (i != 0 and std.mem.eql(u8, prefix, entries[i - 1].ekey[0..9]))
            return error.CascIndexKeyCollision;
        var row: [index_entry_size]u8 = undefined;
        row[0..9].* = prefix.*;
        std.mem.writeInt(u40, row[9..14], entry.position, .big);
        std.mem.writeInt(u32, row[14..18], entry.encoded_size, .little);
        hash = hashlittle(&row, row.len, hash);
        try writer.interface.writeAll(&row);
    }
    try writer.interface.flush();
    std.mem.writeInt(u32, head[36..40], hash, .little);
    try file.writePositionalAll(io, &head, 0);
}
