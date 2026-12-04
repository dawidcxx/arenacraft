const std = @import("std");
const Image = @import("image.zig").Image;
const validateSize = @import("image.zig").validateSize;

const signature = [8]u8{ 0x89, 'P', 'N', 'G', '\r', '\n', 0x1a, '\n' };

const ColorType = enum(u8) {
    grayscale = 0,
    rgb = 2,
    palette = 3,
    grayscale_alpha = 4,
    rgba = 6,
};

const Header = struct {
    width: u32,
    height: u32,
    bit_depth: u8,
    color_type: ColorType,
    interlace: u8,
};

const Transparency = union(enum) {
    none,
    palette: []const u8,
    grayscale: u16,
    rgb: [3]u16,
};

pub fn decode(allocator: std.mem.Allocator, data: []const u8) !Image {
    if (data.len < signature.len or !std.mem.eql(u8, data[0..signature.len], &signature))
        return error.NotPng;

    var header: ?Header = null;
    var palette: [256][3]u8 = undefined;
    var palette_len: usize = 0;
    var transparency: Transparency = .none;
    var idat: std.ArrayList(u8) = .empty;
    var saw_idat = false;
    var saw_end = false;
    var offset: usize = signature.len;

    while (offset < data.len) {
        if (data.len - offset < 12) return error.TruncatedPng;
        const length: usize = std.mem.readInt(u32, data[offset..][0..4], .big);
        const chunk_end = std.math.add(usize, offset + 8, length) catch return error.TruncatedPng;
        if (chunk_end + 4 > data.len) return error.TruncatedPng;
        const kind = data[offset + 4 ..][0..4];
        const payload = data[offset + 8 ..][0..length];

        if (std.mem.eql(u8, kind, "IHDR")) {
            if (header != null or length != 13) return error.InvalidPngHeader;
            header = .{
                .width = std.mem.readInt(u32, payload[0..4], .big),
                .height = std.mem.readInt(u32, payload[4..8], .big),
                .bit_depth = payload[8],
                .color_type = std.enums.fromInt(ColorType, payload[9]) orelse return error.InvalidPngHeader,
                .interlace = payload[12],
            };
            if (payload[10] != 0 or payload[11] != 0) return error.UnsupportedPng;
            if (header.?.interlace != 0) return error.UnsupportedPngInterlace;
            try validateHeader(header.?);
            try validateSize(header.?.width, header.?.height);
        } else if (std.mem.eql(u8, kind, "PLTE")) {
            if (header == null or length == 0 or length % 3 != 0 or length > 768)
                return error.InvalidPngPalette;
            palette_len = length / 3;
            for (0..palette_len) |i| {
                palette[i] = .{ payload[i * 3], payload[i * 3 + 1], payload[i * 3 + 2] };
            }
        } else if (std.mem.eql(u8, kind, "tRNS")) {
            if (header == null) return error.InvalidPngHeader;
            transparency = switch (header.?.color_type) {
                .palette => .{ .palette = payload },
                .grayscale => blk: {
                    if (payload.len < 2) return error.InvalidPngHeader;
                    break :blk .{ .grayscale = std.mem.readInt(u16, payload[0..2], .big) };
                },
                .rgb => blk: {
                    if (payload.len < 6) return error.InvalidPngHeader;
                    break :blk .{ .rgb = .{
                        std.mem.readInt(u16, payload[0..2], .big),
                        std.mem.readInt(u16, payload[2..4], .big),
                        std.mem.readInt(u16, payload[4..6], .big),
                    } };
                },
                .grayscale_alpha, .rgba => .none,
            };
        } else if (std.mem.eql(u8, kind, "IDAT")) {
            saw_idat = true;
            try idat.appendSlice(allocator, payload);
        } else if (std.mem.eql(u8, kind, "IEND")) {
            saw_end = true;
        }

        offset = chunk_end + 4;
        if (saw_end) break;
    }

    const h = header orelse return error.InvalidPngHeader;
    if (!saw_idat or !saw_end) return error.TruncatedPng;
    if (h.color_type == .palette) {
        if (palette_len == 0) return error.MissingPngPalette;
        switch (transparency) {
            .palette => |entries| if (entries.len > palette_len) return error.InvalidPngPalette,
            else => {},
        }
    }

    const channels: u8 = switch (h.color_type) {
        .grayscale, .palette => 1,
        .grayscale_alpha => 2,
        .rgb => 3,
        .rgba => 4,
    };
    const bits_per_pixel = @as(usize, channels) * @as(usize, h.bit_depth);
    const stride = (@as(usize, h.width) * bits_per_pixel + 7) / 8;
    const raw_size = @as(usize, h.height) * (stride + 1);
    const raw = try decompress(allocator, idat.items, raw_size);
    try unfilter(raw, stride, channels, h.bit_depth);

    const image = Image{
        .width = h.width,
        .height = h.height,
        .rgba = try allocator.alloc(u8, @as(usize, h.width) * h.height * 4),
    };

    for (0..h.height) |y| {
        const row = raw[y * (stride + 1) + 1 ..][0..stride];
        for (0..h.width) |x| {
            const dst = (y * @as(usize, h.width) + x) * 4;
            const sample_base = x * @as(usize, channels);
            switch (h.color_type) {
                .grayscale => {
                    const value = rawSample(row, sample_base, h.bit_depth);
                    const gray = to8(value, h.bit_depth);
                    const alpha: u8 = switch (transparency) {
                        .grayscale => |key| if (value == key) 0 else 255,
                        else => 255,
                    };
                    image.rgba[dst] = gray;
                    image.rgba[dst + 1] = gray;
                    image.rgba[dst + 2] = gray;
                    image.rgba[dst + 3] = alpha;
                },
                .rgb => {
                    const r = rawSample(row, sample_base, h.bit_depth);
                    const g = rawSample(row, sample_base + 1, h.bit_depth);
                    const b = rawSample(row, sample_base + 2, h.bit_depth);
                    const alpha: u8 = switch (transparency) {
                        .rgb => |key| if (r == key[0] and g == key[1] and b == key[2]) 0 else 255,
                        else => 255,
                    };
                    image.rgba[dst] = to8(r, h.bit_depth);
                    image.rgba[dst + 1] = to8(g, h.bit_depth);
                    image.rgba[dst + 2] = to8(b, h.bit_depth);
                    image.rgba[dst + 3] = alpha;
                },
                .palette => {
                    const index = rawSample(row, sample_base, h.bit_depth);
                    if (index >= palette_len) return error.BadPngData;
                    const color = palette[index];
                    const alpha: u8 = switch (transparency) {
                        .palette => |entries| if (index < entries.len) entries[index] else 255,
                        else => 255,
                    };
                    image.rgba[dst] = color[0];
                    image.rgba[dst + 1] = color[1];
                    image.rgba[dst + 2] = color[2];
                    image.rgba[dst + 3] = alpha;
                },
                .grayscale_alpha => {
                    const gray = rawSample(row, sample_base, h.bit_depth);
                    const alpha = rawSample(row, sample_base + 1, h.bit_depth);
                    image.rgba[dst] = to8(gray, h.bit_depth);
                    image.rgba[dst + 1] = to8(gray, h.bit_depth);
                    image.rgba[dst + 2] = to8(gray, h.bit_depth);
                    image.rgba[dst + 3] = to8(alpha, h.bit_depth);
                },
                .rgba => {
                    image.rgba[dst] = to8(rawSample(row, sample_base, h.bit_depth), h.bit_depth);
                    image.rgba[dst + 1] = to8(rawSample(row, sample_base + 1, h.bit_depth), h.bit_depth);
                    image.rgba[dst + 2] = to8(rawSample(row, sample_base + 2, h.bit_depth), h.bit_depth);
                    image.rgba[dst + 3] = to8(rawSample(row, sample_base + 3, h.bit_depth), h.bit_depth);
                },
            }
        }
    }

    return image;
}

fn validateHeader(header: Header) !void {
    const supported_depth = switch (header.color_type) {
        .grayscale => header.bit_depth == 1 or header.bit_depth == 2 or header.bit_depth == 4 or
            header.bit_depth == 8 or header.bit_depth == 16,
        .rgb => header.bit_depth == 8 or header.bit_depth == 16,
        .palette => header.bit_depth == 1 or header.bit_depth == 2 or header.bit_depth == 4 or header.bit_depth == 8,
        .grayscale_alpha, .rgba => header.bit_depth == 8 or header.bit_depth == 16,
    };
    if (!supported_depth) return error.UnsupportedPng;
}

fn decompress(allocator: std.mem.Allocator, compressed: []const u8, expected: usize) ![]u8 {
    const result = try allocator.alloc(u8, expected);
    var input = std.Io.Reader.fixed(compressed);
    var inflate: std.compress.flate.Decompress = .init(&input, .zlib, &.{});
    var output: std.Io.Writer = .fixed(result);
    const written = inflate.reader.streamRemaining(&output) catch |err| switch (err) {
        error.WriteFailed, error.ReadFailed => return error.BadPngData,
    };
    if (written != expected) return error.BadPngData;
    return result;
}

fn unfilter(raw: []u8, stride: usize, channels: u8, bit_depth: u8) !void {
    const bpp = @max(@as(usize, 1), (@as(usize, channels) * @as(usize, bit_depth) + 7) / 8);
    var y: usize = 0;
    while (y * (stride + 1) < raw.len) : (y += 1) {
        const start = y * (stride + 1);
        const filter = raw[start];
        const row = raw[start + 1 ..][0..stride];
        const prev: []const u8 = if (y == 0) &[_]u8{} else raw[(y - 1) * (stride + 1) + 1 ..][0..stride];
        for (0..stride) |x| {
            const a: u8 = if (x >= bpp) row[x - bpp] else 0;
            const b: u8 = if (y == 0) 0 else prev[x];
            const c: u8 = if (y == 0 or x < bpp) 0 else prev[x - bpp];
            row[x] = switch (filter) {
                0 => row[x],
                1 => row[x] +% a,
                2 => row[x] +% b,
                3 => row[x] +% @as(u8, @truncate((@as(u16, a) + b) / 2)),
                4 => row[x] +% paeth(a, b, c),
                else => return error.BadPngData,
            };
        }
    }
}

fn paeth(a: u8, b: u8, c: u8) u8 {
    const p = @as(i16, a) + @as(i16, b) - @as(i16, c);
    const pa = @abs(p - @as(i16, a));
    const pb = @abs(p - @as(i16, b));
    const pc = @abs(p - @as(i16, c));
    if (pa <= pb and pa <= pc) return a;
    if (pb <= pc) return b;
    return c;
}

fn rawSample(row: []const u8, index: usize, bit_depth: u8) u16 {
    return switch (bit_depth) {
        8 => row[index],
        16 => std.mem.readInt(u16, row[index * 2 ..][0..2], .big),
        else => blk: {
            const bit = index * @as(usize, bit_depth);
            const within: u8 = @intCast(bit % 8);
            const shift: u3 = @intCast(8 - @as(u8, bit_depth) - within);
            const mask: u8 = (@as(u8, 1) << @intCast(bit_depth)) - 1;
            break :blk @intCast((row[bit / 8] >> shift) & mask);
        },
    };
}

fn to8(value: u16, bit_depth: u8) u8 {
    return switch (bit_depth) {
        8 => @intCast(value),
        16 => @intCast(value >> 8),
        else => @intCast((@as(u32, value) * 255) / ((@as(u32, 1) << @intCast(bit_depth)) - 1)),
    };
}

/// Write an RGBA8 PNG. The result is a single IDAT chunk, which keeps the
/// encoder simple and is still readable by every PNG decoder.
pub fn encode(allocator: std.mem.Allocator, image: Image) ![]u8 {
    if (image.width == 0 or image.height == 0) return error.InvalidImageSize;
    if (image.rgba.len != @as(usize, image.width) * image.height * 4) return error.InvalidImageSize;

    const stride = @as(usize, image.width) * 4;
    const raw_size = @as(usize, image.height) * (stride + 1);
    const raw = try allocator.alloc(u8, raw_size);
    for (0..image.height) |y| {
        raw[y * (stride + 1)] = 0;
        @memcpy(raw[y * (stride + 1) + 1 ..][0..stride], image.rgba[y * stride ..][0..stride]);
    }

    var compressed: std.Io.Writer.Allocating = try .initCapacity(allocator, 64 * 1024);
    var window: [std.compress.flate.max_window_len * 2]u8 = undefined;
    var deflate = try std.compress.flate.Compress.init(&compressed.writer, &window, .zlib, .default);
    try deflate.writer.writeAll(raw);
    try deflate.finish();
    const idat = try compressed.toOwnedSlice();

    var png: std.ArrayList(u8) = .empty;
    try png.appendSlice(allocator, &signature);

    var ihdr: [13]u8 = undefined;
    std.mem.writeInt(u32, ihdr[0..4], image.width, .big);
    std.mem.writeInt(u32, ihdr[4..8], image.height, .big);
    ihdr[8] = 8; // bit depth
    ihdr[9] = @backingInt(ColorType.rgba);
    ihdr[10] = 0; // compression
    ihdr[11] = 0; // filter
    ihdr[12] = 0; // interlace
    try writeChunk(allocator, &png, "IHDR", &ihdr);
    try writeChunk(allocator, &png, "IDAT", idat);
    try writeChunk(allocator, &png, "IEND", &.{});

    return png.toOwnedSlice(allocator);
}

fn writeChunk(allocator: std.mem.Allocator, out: *std.ArrayList(u8), kind: *const [4]u8, payload: []const u8) !void {
    var header: [8]u8 = undefined;
    std.mem.writeInt(u32, header[0..4], @intCast(payload.len), .big);
    @memcpy(header[4..8], kind);
    try out.appendSlice(allocator, &header);
    try out.appendSlice(allocator, payload);
    var crc = std.hash.Crc32.init();
    crc.update(kind);
    crc.update(payload);
    var footer: [4]u8 = undefined;
    std.mem.writeInt(u32, &footer, crc.final(), .big);
    try out.appendSlice(allocator, &footer);
}
