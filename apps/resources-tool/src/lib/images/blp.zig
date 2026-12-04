const std = @import("std");
const Image = @import("image.zig").Image;
const validateSize = @import("image.zig").validateSize;

pub const Format = enum {
    blp1,
    blp2,

    pub fn parse(value: []const u8) !Format {
        if (std.ascii.eqlIgnoreCase(value, "blp1")) return .blp1;
        if (std.ascii.eqlIgnoreCase(value, "blp2")) return .blp2;
        return error.UnsupportedBlpFormat;
    }
};

pub const Encoding = enum {
    jpeg,
    palette,
    dxt1,
    dxt3,
    dxt5,
    bgra,
};

pub const DecodeInfo = struct {
    format: Format,
    encoding: Encoding,
    alpha_depth: u8,
    mip: usize,
    mip_count: usize,
    has_mips: bool,
    width: u32,
    height: u32,
};

pub const Decoded = struct {
    image: Image,
    info: DecodeInfo,
};

pub const EncodeOptions = struct {
    format: Format = .blp2,
    mips: bool = true,
};

pub const Encoded = struct {
    bytes: []u8,
    format: Format,
    mip_count: usize,
    alpha_depth: u8,
};

const header_size_blp1 = 156;
const header_size_blp2 = 148;
const palette_size = 256 * 4;
const max_mips = 16;

const Point = struct {
    r: u8,
    g: u8,
    b: u8,
    count: u32,
};

pub fn decode(allocator: std.mem.Allocator, data: []const u8, mip: usize) !Decoded {
    if (data.len < 4) return error.NotBlp;
    if (std.mem.eql(u8, data[0..4], "BLP2")) return decodeBlp2(allocator, data, mip);
    if (std.mem.eql(u8, data[0..4], "BLP1")) return decodeBlp1(allocator, data, mip);
    return error.NotBlp;
}

fn decodeBlp2(allocator: std.mem.Allocator, data: []const u8, mip: usize) !Decoded {
    if (data.len < header_size_blp2 + palette_size) return error.TruncatedBlp;
    const encoding_byte = data[8];
    const alpha_depth = data[9];
    const alpha_type = data[10];
    const has_mips = data[11] != 0;
    const width = read32(data, 12);
    const height = read32(data, 16);
    try validateSize(width, height);
    if (encoding_byte == 0) return error.UnsupportedBlpJpeg;
    if (encoding_byte > 3) return error.UnsupportedBlpEncoding;
    if (encoding_byte != 3 and alpha_depth != 0 and alpha_depth != 1 and alpha_depth != 4 and alpha_depth != 8)
        return error.UnsupportedBlpEncoding;
    if (mip >= max_mips) return error.InvalidBlpMip;

    const offset = read32(data, 20 + mip * 4);
    const size = read32(data, 84 + mip * 4);
    const mip_count = countMips(data, 84);
    if (offset == 0 or size == 0) return error.BlpMipUnavailable;
    if (@as(u64, offset) + @as(u64, size) > data.len) return error.TruncatedBlp;
    const level_width = mipDimension(width, mip);
    const level_height = mipDimension(height, mip);

    const image = switch (encoding_byte) {
        1 => try decodePalette(
            allocator,
            data[offset..][0..size],
            data[header_size_blp2..][0..palette_size],
            level_width,
            level_height,
            alpha_depth,
        ),
        2 => try decodeDxt(
            allocator,
            data[offset..],
            level_width,
            level_height,
            alpha_depth,
            alpha_type,
        ),
        3 => try decodeBgra(allocator, data[offset..][0..size], level_width, level_height),
        else => unreachable,
    };

    return .{
        .image = image,
        .info = .{
            .format = .blp2,
            .encoding = switch (encoding_byte) {
                1 => .palette,
                2 => switch (alpha_type) {
                    0 => .dxt1,
                    1 => .dxt3,
                    7 => .dxt5,
                    else => return error.UnsupportedBlpEncoding,
                },
                3 => .bgra,
                else => unreachable,
            },
            .alpha_depth = alpha_depth,
            .mip = mip,
            .mip_count = mip_count,
            .has_mips = has_mips,
            .width = level_width,
            .height = level_height,
        },
    };
}

fn decodeBlp1(allocator: std.mem.Allocator, data: []const u8, mip: usize) !Decoded {
    if (data.len < header_size_blp1 + palette_size) return error.TruncatedBlp;
    const content = read32(data, 4);
    if (content == 0) return error.UnsupportedBlpJpeg;
    if (content != 1) return error.UnsupportedBlpEncoding;
    const alpha_depth_raw = read32(data, 8);
    if (alpha_depth_raw > 8 or (alpha_depth_raw != 0 and alpha_depth_raw != 1 and alpha_depth_raw != 4 and alpha_depth_raw != 8))
        return error.UnsupportedBlpEncoding;
    const alpha_depth: u8 = @intCast(alpha_depth_raw);
    const width = read32(data, 12);
    const height = read32(data, 16);
    try validateSize(width, height);
    if (mip >= max_mips) return error.InvalidBlpMip;

    const offset = read32(data, 28 + mip * 4);
    const size = read32(data, 92 + mip * 4);
    const mip_count = countMips(data, 92);
    if (offset == 0 or size == 0) return error.BlpMipUnavailable;
    if (@as(u64, offset) + @as(u64, size) > data.len) return error.TruncatedBlp;
    const level_width = mipDimension(width, mip);
    const level_height = mipDimension(height, mip);

    return .{
        .image = try decodePalette(
            allocator,
            data[offset..][0..size],
            data[header_size_blp1..][0..palette_size],
            level_width,
            level_height,
            alpha_depth,
        ),
        .info = .{
            .format = .blp1,
            .encoding = .palette,
            .alpha_depth = alpha_depth,
            .mip = mip,
            .mip_count = mip_count,
            .has_mips = mip_count > 1,
            .width = level_width,
            .height = level_height,
        },
    };
}

fn decodePalette(
    allocator: std.mem.Allocator,
    src: []const u8,
    palette: []const u8,
    width: u32,
    height: u32,
    alpha_depth: u8,
) !Image {
    const pixels = @as(usize, width) * @as(usize, height);
    if (src.len < pixels) return error.TruncatedBlpMip;
    const image = Image{ .width = width, .height = height, .rgba = try allocator.alloc(u8, pixels * 4) };
    const alpha_bytes = packedAlphaBytes(pixels, alpha_depth);
    const alpha = if (pixels + alpha_bytes <= src.len) src[pixels..][0..alpha_bytes] else &[_]u8{};

    for (0..pixels) |i| {
        const index = src[i];
        const dst = i * 4;
        image.rgba[dst] = palette[@as(usize, index) * 4 + 2];
        image.rgba[dst + 1] = palette[@as(usize, index) * 4 + 1];
        image.rgba[dst + 2] = palette[@as(usize, index) * 4];
        image.rgba[dst + 3] = unpackAlpha(alpha, i, alpha_depth);
    }
    return image;
}

fn decodeBgra(allocator: std.mem.Allocator, src: []const u8, width: u32, height: u32) !Image {
    const pixels = @as(usize, width) * @as(usize, height);
    if (src.len < pixels * 4) return error.TruncatedBlpMip;
    const image = Image{ .width = width, .height = height, .rgba = try allocator.alloc(u8, pixels * 4) };
    for (0..pixels) |i| {
        image.rgba[i * 4] = src[i * 4 + 2];
        image.rgba[i * 4 + 1] = src[i * 4 + 1];
        image.rgba[i * 4 + 2] = src[i * 4];
        image.rgba[i * 4 + 3] = src[i * 4 + 3];
    }
    return image;
}

fn decodeDxt(
    allocator: std.mem.Allocator,
    src: []const u8,
    width: u32,
    height: u32,
    alpha_depth: u8,
    alpha_type: u8,
) !Image {
    const block_bytes: usize = switch (alpha_type) {
        0 => 8,
        1, 7 => 16,
        else => return error.UnsupportedBlpEncoding,
    };
    const blocks_x = (@as(usize, width) + 3) / 4;
    const blocks_y = (@as(usize, height) + 3) / 4;
    const expected = blocks_x * blocks_y * block_bytes;
    // Some files carry an incorrect mip size; trust the file bounds instead.
    if (src.len < expected) return error.TruncatedBlpMip;

    const image = Image{
        .width = width,
        .height = height,
        .rgba = try allocator.alloc(u8, @as(usize, width) * @as(usize, height) * 4),
    };
    var by: usize = 0;
    while (by < blocks_y) : (by += 1) {
        var bx: usize = 0;
        while (bx < blocks_x) : (bx += 1) {
            const block = src[(by * blocks_x + bx) * block_bytes ..][0..block_bytes];
            switch (alpha_type) {
                0 => decodeDxtBlock(image, bx, by, block[0..8], null, .none, alpha_depth == 1),
                1 => decodeDxtBlock(image, bx, by, block[8..16], block[0..8], .dxt3, false),
                7 => decodeDxtBlock(image, bx, by, block[8..16], block[0..8], .dxt5, false),
                else => unreachable,
            }
        }
    }
    return image;
}

const AlphaKind = enum { none, dxt3, dxt5 };

fn decodeDxtBlock(
    image: Image,
    block_x: usize,
    block_y: usize,
    color_block: []const u8,
    alpha_block: ?[]const u8,
    alpha_kind: AlphaKind,
    one_bit_alpha: bool,
) void {
    const c0 = read16(color_block, 0);
    const c1 = read16(color_block, 2);
    var colors: [4][4]u8 = undefined;
    colors[0] = expand565(c0);
    colors[1] = expand565(c1);
    if (alpha_kind != .none or c0 > c1) {
        for (0..3) |channel| {
            colors[2][channel] = @intCast((2 * @as(u16, colors[0][channel]) + @as(u16, colors[1][channel])) / 3);
            colors[3][channel] = @intCast((@as(u16, colors[0][channel]) + 2 * @as(u16, colors[1][channel])) / 3);
        }
    } else {
        for (0..3) |channel| {
            colors[2][channel] = @intCast((@as(u16, colors[0][channel]) + @as(u16, colors[1][channel])) / 2);
        }
        colors[3] = if (one_bit_alpha) .{ 0, 0, 0, 0 } else .{ 0, 0, 0, 255 };
    }
    colors[0][3] = 255;
    colors[1][3] = 255;
    colors[2][3] = 255;
    if (alpha_kind != .none or c0 > c1) {
        colors[3][3] = 255;
    }

    const indices = read32(color_block, 4);
    for (0..4) |py| {
        for (0..4) |px| {
            const x = block_x * 4 + px;
            const y = block_y * 4 + py;
            if (x >= image.width or y >= image.height) continue;
            const texel = py * 4 + px;
            const color = colors[(indices >> @intCast(texel * 2)) & 3];
            const dst = (y * @as(usize, image.width) + x) * 4;
            image.rgba[dst] = color[0];
            image.rgba[dst + 1] = color[1];
            image.rgba[dst + 2] = color[2];
            image.rgba[dst + 3] = switch (alpha_kind) {
                .none => color[3],
                .dxt3 => dxt3Alpha(alpha_block.?, texel),
                .dxt5 => dxt5Alpha(alpha_block.?, texel),
            };
        }
    }
}

fn dxt3Alpha(block: []const u8, texel: usize) u8 {
    const byte = block[texel / 2];
    const nibble = if (texel % 2 == 0) byte & 0x0f else byte >> 4;
    return nibble * 17;
}

fn dxt5Alpha(block: []const u8, texel: usize) u8 {
    const a0 = block[0];
    const a1 = block[1];
    var table: [8]u8 = undefined;
    table[0] = a0;
    table[1] = a1;
    if (a0 > a1) {
        table[2] = @intCast((6 * @as(u16, a0) + @as(u16, a1)) / 7);
        table[3] = @intCast((5 * @as(u16, a0) + 2 * @as(u16, a1)) / 7);
        table[4] = @intCast((4 * @as(u16, a0) + 3 * @as(u16, a1)) / 7);
        table[5] = @intCast((3 * @as(u16, a0) + 4 * @as(u16, a1)) / 7);
        table[6] = @intCast((2 * @as(u16, a0) + 5 * @as(u16, a1)) / 7);
        table[7] = @intCast((@as(u16, a0) + 6 * @as(u16, a1)) / 7);
    } else {
        table[2] = @intCast((4 * @as(u16, a0) + @as(u16, a1)) / 5);
        table[3] = @intCast((3 * @as(u16, a0) + 2 * @as(u16, a1)) / 5);
        table[4] = @intCast((2 * @as(u16, a0) + 3 * @as(u16, a1)) / 5);
        table[5] = @intCast((@as(u16, a0) + 4 * @as(u16, a1)) / 5);
        table[6] = 0;
        table[7] = 255;
    }
    const bit = texel * 3;
    const byte_index = 2 + bit / 8;
    var low: u16 = block[byte_index];
    if (byte_index + 1 < block.len) low |= @as(u16, block[byte_index + 1]) << 8;
    return table[(low >> @intCast(bit % 8)) & 7];
}

fn expand565(value: u16) [4]u8 {
    const r5: u8 = @intCast((value >> 11) & 0x1f);
    const g6: u8 = @intCast((value >> 5) & 0x3f);
    const b5: u8 = @intCast(value & 0x1f);
    return .{ expand5(r5), expand6(g6), expand5(b5), 255 };
}

fn expand5(value: u8) u8 {
    return (value << 3) | (value >> 2);
}

fn expand6(value: u8) u8 {
    return (value << 2) | (value >> 4);
}

fn packedAlphaBytes(pixels: usize, alpha_depth: u8) usize {
    return switch (alpha_depth) {
        0 => 0,
        1 => (pixels + 7) / 8,
        4 => (pixels + 1) / 2,
        8 => pixels,
        else => 0,
    };
}

fn unpackAlpha(plane: []const u8, index: usize, alpha_depth: u8) u8 {
    return switch (alpha_depth) {
        0 => 255,
        1 => blk: {
            if (index / 8 >= plane.len) break :blk 255;
            break :blk if ((plane[index / 8] >> @intCast(index % 8)) & 1 != 0) 255 else 0;
        },
        4 => blk: {
            if (index / 2 >= plane.len) break :blk 255;
            const byte = plane[index / 2];
            const nibble = if (index % 2 == 0) byte & 0x0f else byte >> 4;
            break :blk nibble * 17;
        },
        8 => if (index < plane.len) plane[index] else 255,
        else => 255,
    };
}

pub fn encode(allocator: std.mem.Allocator, image: Image, opts: EncodeOptions) !Encoded {
    try validateSize(image.width, image.height);
    const mip_count = if (opts.mips) mipCount(image.width, image.height) else 1;
    const alpha_depth: u8 = if (hasAlpha(image)) 8 else 0;

    var levels: [max_mips]Image = undefined;
    levels[0] = image;
    for (1..mip_count) |i| levels[i] = try downsample(allocator, levels[i - 1]);

    const palette = try buildPalette(allocator, image);
    var lookup: [65536]u8 = undefined;
    buildLookup(&lookup, palette.colors, palette.count);

    var blobs: [max_mips][]u8 = undefined;
    var total: usize = if (opts.format == .blp1) header_size_blp1 + palette_size else header_size_blp2 + palette_size;
    for (0..mip_count) |i| {
        const level = levels[i];
        const pixels = level.pixels();
        const blob = try allocator.alloc(u8, pixels + if (alpha_depth == 8) pixels else 0);
        for (0..pixels) |pixel| {
            blob[pixel] = lookup[
                colorBucket(
                    level.rgba[pixel * 4],
                    level.rgba[pixel * 4 + 1],
                    level.rgba[pixel * 4 + 2],
                )
            ];
        }
        if (alpha_depth == 8) {
            for (0..pixels) |pixel| blob[pixels + pixel] = level.rgba[pixel * 4 + 3];
        }
        blobs[i] = blob;
        total = std.math.add(usize, total, blob.len) catch return error.ImageTooLarge;
    }
    if (total > std.math.maxInt(u32)) return error.ImageTooLarge;

    const output = try allocator.alloc(u8, total);
    @memset(output, 0);
    const palette_offset: usize = if (opts.format == .blp1) header_size_blp1 else header_size_blp2;

    if (opts.format == .blp1) {
        @memcpy(output[0..4], "BLP1");
        write32(output, 4, 1); // paletted
        write32(output, 8, alpha_depth);
        write32(output, 12, image.width);
        write32(output, 16, image.height);
        write32(output, 20, if (alpha_depth == 8) 3 else 4); // picture type
        write32(output, 24, if (mip_count > 1) 1 else 0);
    } else {
        @memcpy(output[0..4], "BLP2");
        write32(output, 4, 1);
        output[8] = 1; // paletted
        output[9] = alpha_depth;
        output[10] = 8;
        output[11] = if (mip_count > 1) 1 else 0;
        write32(output, 12, image.width);
        write32(output, 16, image.height);
    }

    var position = palette_offset + palette_size;
    for (0..mip_count) |i| {
        const offset_field = if (opts.format == .blp1) 28 + i * 4 else 20 + i * 4;
        const size_field = if (opts.format == .blp1) 92 + i * 4 else 84 + i * 4;
        write32(output, offset_field, @intCast(position));
        write32(output, size_field, @intCast(blobs[i].len));
        @memcpy(output[position..][0..blobs[i].len], blobs[i]);
        position += blobs[i].len;
    }
    for (0..256) |i| {
        output[palette_offset + i * 4] = palette.colors[i][2];
        output[palette_offset + i * 4 + 1] = palette.colors[i][1];
        output[palette_offset + i * 4 + 2] = palette.colors[i][0];
        output[palette_offset + i * 4 + 3] = 255;
    }

    return .{
        .bytes = output,
        .format = opts.format,
        .mip_count = mip_count,
        .alpha_depth = alpha_depth,
    };
}

fn hasAlpha(image: Image) bool {
    var i: usize = 3;
    while (i < image.rgba.len) : (i += 4) {
        if (image.rgba[i] != 255) return true;
    }
    return false;
}

fn mipCount(width: u32, height: u32) usize {
    var w = width;
    var h = height;
    var count: usize = 1;
    while ((w > 1 or h > 1) and count < max_mips) : (count += 1) {
        w = @max(1, w / 2);
        h = @max(1, h / 2);
    }
    return count;
}

fn downsample(allocator: std.mem.Allocator, source: Image) !Image {
    const width = @max(1, source.width / 2);
    const height = @max(1, source.height / 2);
    const image = Image{
        .width = width,
        .height = height,
        .rgba = try allocator.alloc(u8, @as(usize, width) * @as(usize, height) * 4),
    };
    for (0..height) |y| {
        const y0 = y * @as(usize, source.height) / height;
        const y1 = @max(y0 + 1, (y + 1) * @as(usize, source.height) / height);
        for (0..width) |x| {
            const x0 = x * @as(usize, source.width) / width;
            const x1 = @max(x0 + 1, (x + 1) * @as(usize, source.width) / width);
            var sums: [4]u32 = .{ 0, 0, 0, 0 };
            var count: u32 = 0;
            for (y0..y1) |sy| {
                for (x0..x1) |sx| {
                    const src = (sy * @as(usize, source.width) + sx) * 4;
                    for (0..4) |channel| sums[channel] += source.rgba[src + channel];
                    count += 1;
                }
            }
            const dst = (y * @as(usize, width) + x) * 4;
            for (0..4) |channel| image.rgba[dst + channel] = @intCast(sums[channel] / count);
        }
    }
    return image;
}

const Palette = struct {
    colors: [256][3]u8,
    count: usize,
};

fn buildPalette(allocator: std.mem.Allocator, image: Image) !Palette {
    var palette: [256][3]u8 = @splat(.{ 0, 0, 0 });
    const histogram = try allocator.alloc(u32, 65536);
    defer allocator.free(histogram);
    @memset(histogram, 0);

    var opaque_pixels: usize = 0;
    var pixel: usize = 0;
    while (pixel < image.pixels()) : (pixel += 1) {
        const a = image.rgba[pixel * 4 + 3];
        if (a == 0) continue;
        opaque_pixels += 1;
        histogram[
            colorBucket(
                image.rgba[pixel * 4],
                image.rgba[pixel * 4 + 1],
                image.rgba[pixel * 4 + 2],
            )
        ] += 1;
    }
    if (opaque_pixels == 0) return .{ .colors = palette, .count = 1 };

    var points: std.ArrayList(Point) = .empty;
    for (0..65536) |key| {
        const count = histogram[key];
        if (count == 0) continue;
        try points.append(allocator, .{
            .r = center5(@intCast((key >> 11) & 0x1f)),
            .g = center6(@intCast((key >> 5) & 0x3f)),
            .b = center5(@intCast(key & 0x1f)),
            .count = count,
        });
    }

    const Box = struct { begin: usize, end: usize };
    var boxes: [256]Box = undefined;
    boxes[0] = .{ .begin = 0, .end = points.items.len };
    var box_count: usize = 1;
    const axes = [_]u8{ 0, 1, 2 };
    while (box_count < 256) {
        var best_box: ?usize = null;
        var best_axis: u8 = 0;
        var best_extent: u8 = 0;
        for (boxes[0..box_count], 0..) |box, box_index| {
            if (box.end - box.begin < 2) continue;
            for (axes) |axis| {
                var low: u8 = 255;
                var high: u8 = 0;
                for (points.items[box.begin..box.end]) |point| {
                    const value = switch (axis) {
                        0 => point.r,
                        1 => point.g,
                        else => point.b,
                    };
                    low = @min(low, value);
                    high = @max(high, value);
                }
                const extent = high - low;
                if (extent > best_extent) {
                    best_extent = extent;
                    best_box = box_index;
                    best_axis = axis;
                }
            }
        }
        const selected = best_box orelse break;
        if (best_extent == 0) break;
        const box = &boxes[selected];
        const slice = points.items[box.begin..box.end];
        std.mem.sort(Point, slice, best_axis, lessThanChannel);
        const middle = box.begin + (box.end - box.begin) / 2;
        const old_end = box.end;
        box.end = middle;
        boxes[box_count] = .{ .begin = middle, .end = old_end };
        box_count += 1;
    }

    for (boxes[0..box_count], 0..) |box, index| {
        var sums: [3]u64 = .{ 0, 0, 0 };
        var total: u64 = 0;
        for (points.items[box.begin..box.end]) |point| {
            const weight = @as(u64, point.count);
            sums[0] += @as(u64, point.r) * weight;
            sums[1] += @as(u64, point.g) * weight;
            sums[2] += @as(u64, point.b) * weight;
            total += weight;
        }
        if (total == 0) continue;
        palette[index] = .{
            @intCast(sums[0] / total),
            @intCast(sums[1] / total),
            @intCast(sums[2] / total),
        };
    }
    return .{ .colors = palette, .count = box_count };
}

fn lessThanChannel(axis: u8, a: Point, b: Point) bool {
    return switch (axis) {
        0 => a.r < b.r,
        1 => a.g < b.g,
        else => a.b < b.b,
    };
}

fn buildLookup(lookup: *[65536]u8, palette: [256][3]u8, count: usize) void {
    for (0..65536) |key| {
        const r = center5(@intCast((key >> 11) & 0x1f));
        const g = center6(@intCast((key >> 5) & 0x3f));
        const b = center5(@intCast(key & 0x1f));
        var best: u32 = std.math.maxInt(u32);
        var best_index: u8 = 0;
        for (palette[0..count], 0..) |color, index| {
            const dr = @as(i32, color[0]) - r;
            const dg = @as(i32, color[1]) - g;
            const db = @as(i32, color[2]) - b;
            const distance: u32 = @intCast(dr * dr + dg * dg + db * db);
            if (distance < best) {
                best = distance;
                best_index = @intCast(index);
            }
        }
        lookup[key] = best_index;
    }
}

fn colorBucket(r: u8, g: u8, b: u8) usize {
    return (@as(usize, r >> 3) << 11) | (@as(usize, g >> 2) << 5) | @as(usize, b >> 3);
}

fn center5(value: u8) u8 {
    return switch (value) {
        0 => 0,
        31 => 255,
        else => (value << 3) | 4,
    };
}

fn center6(value: u8) u8 {
    return switch (value) {
        0 => 0,
        63 => 255,
        else => (value << 2) | 2,
    };
}

fn countMips(data: []const u8, sizes: usize) usize {
    var count: usize = 0;
    for (0..max_mips) |i| {
        if (read32(data, sizes + i * 4) != 0) count = i + 1;
    }
    return @max(count, 1);
}

fn mipDimension(base: u32, level: usize) u32 {
    if (level >= 32) return 1;
    return @max(1, base >> @intCast(level));
}

fn read16(data: []const u8, at: usize) u16 {
    return std.mem.readInt(u16, data[at..][0..2], .little);
}

fn read32(data: []const u8, at: usize) u32 {
    return std.mem.readInt(u32, data[at..][0..4], .little);
}

fn write32(data: []u8, at: usize, value: u32) void {
    std.mem.writeInt(u32, data[at..][0..4], value, .little);
}

test "decode a DXT1 block" {
    var data: [header_size_blp2 + palette_size + 8]u8 = @splat(0);
    @memcpy(data[0..4], "BLP2");
    write32(&data, 4, 1);
    data[8] = 2;
    data[9] = 0;
    data[10] = 0;
    data[11] = 0;
    write32(&data, 12, 4);
    write32(&data, 16, 4);
    write32(&data, 20, header_size_blp2 + palette_size);
    write32(&data, 84, 8);
    std.mem.writeInt(u16, data[header_size_blp2 + palette_size ..][0..2], 0xf800, .little);
    std.mem.writeInt(u16, data[header_size_blp2 + palette_size + 2 ..][0..2], 0x001f, .little);
    write32(&data, header_size_blp2 + palette_size + 4, 0);
    const decoded = try decode(std.testing.allocator, &data, 0);
    defer std.testing.allocator.free(decoded.image.rgba);
    for (0..16) |i| try std.testing.expectEqualSlices(u8, &.{ 255, 0, 0, 255 }, decoded.image.rgba[i * 4 ..][0..4]);
}

test "decode DXT3 and DXT5 blocks" {
    const allocator = std.testing.allocator;

    var dxt3: [header_size_blp2 + palette_size + 16]u8 = @splat(0);
    @memcpy(dxt3[0..4], "BLP2");
    write32(&dxt3, 4, 1);
    dxt3[8] = 2;
    dxt3[10] = 1;
    write32(&dxt3, 12, 4);
    write32(&dxt3, 16, 4);
    write32(&dxt3, 20, header_size_blp2 + palette_size);
    write32(&dxt3, 84, 16);
    @memset(dxt3[header_size_blp2 + palette_size ..][0..8], 0xff);
    std.mem.writeInt(u16, dxt3[header_size_blp2 + palette_size + 8 ..][0..2], 0x07e0, .little);
    const dxt3_image = try decode(allocator, &dxt3, 0);
    defer allocator.free(dxt3_image.image.rgba);
    for (0..16) |i| try std.testing.expectEqualSlices(u8, &.{ 0, 255, 0, 255 }, dxt3_image.image.rgba[i * 4 ..][0..4]);

    var dxt5: [header_size_blp2 + palette_size + 16]u8 = @splat(0);
    @memcpy(dxt5[0..4], "BLP2");
    write32(&dxt5, 4, 1);
    dxt5[8] = 2;
    dxt5[10] = 7;
    write32(&dxt5, 12, 4);
    write32(&dxt5, 16, 4);
    write32(&dxt5, 20, header_size_blp2 + palette_size);
    write32(&dxt5, 84, 16);
    dxt5[header_size_blp2 + palette_size] = 255;
    dxt5[header_size_blp2 + palette_size + 1] = 0;
    std.mem.writeInt(u16, dxt5[header_size_blp2 + palette_size + 8 ..][0..2], 0x001f, .little);
    std.mem.writeInt(u16, dxt5[header_size_blp2 + palette_size + 10 ..][0..2], 0xf800, .little);
    const dxt5_image = try decode(allocator, &dxt5, 0);
    defer allocator.free(dxt5_image.image.rgba);
    for (0..16) |i| try std.testing.expectEqualSlices(u8, &.{ 0, 0, 255, 255 }, dxt5_image.image.rgba[i * 4 ..][0..4]);
}

test "encode and decode a palettized image with mips" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var pixels: [4 * 4 * 4]u8 = undefined;
    const colors = [_][4]u8{
        .{ 0, 0, 0, 255 },
        .{ 255, 255, 255, 255 },
        .{ 255, 0, 0, 255 },
        .{ 0, 0, 0, 0 },
    };
    for (0..16) |i| @memcpy(pixels[i * 4 ..][0..4], &colors[i % colors.len]);

    for ([_]Format{ .blp2, .blp1 }) |format| {
        const encoded = try encode(a, .{ .width = 4, .height = 4, .rgba = &pixels }, .{ .format = format });
        try std.testing.expectEqual(3, encoded.mip_count);
        try std.testing.expectEqual(8, encoded.alpha_depth);
        const decoded = try decode(a, encoded.bytes, 0);
        try std.testing.expectEqual(format, decoded.info.format);
        try std.testing.expectEqualSlices(u8, &pixels, decoded.image.rgba);
    }
}

test "decode a DXT1 3-color block with opaque black" {
    var data: [header_size_blp2 + palette_size + 8]u8 = @splat(0);
    @memcpy(data[0..4], "BLP2");
    write32(&data, 4, 1);
    data[8] = 2;
    write32(&data, 12, 4);
    write32(&data, 16, 4);
    write32(&data, 20, header_size_blp2 + palette_size);
    write32(&data, 84, 8);
    const block = header_size_blp2 + palette_size;
    std.mem.writeInt(u16, data[block..][0..2], 0x001f, .little); // blue
    std.mem.writeInt(u16, data[block + 2 ..][0..2], 0xf800, .little); // red
    write32(&data, block + 4, 0xaaaaaaaa); // every pixel uses palette index 2
    const decoded = try decode(std.testing.allocator, &data, 0);
    defer std.testing.allocator.free(decoded.image.rgba);
    for (0..16) |i| try std.testing.expectEqualSlices(u8, &.{ 127, 0, 127, 255 }, decoded.image.rgba[i * 4 ..][0..4]);
}

test "decode palettized 4-bit alpha and BGRA content" {
    const allocator = std.testing.allocator;

    var palette: [header_size_blp2 + palette_size + 6]u8 = @splat(0);
    @memcpy(palette[0..4], "BLP2");
    write32(&palette, 4, 1);
    palette[8] = 1;
    palette[9] = 4;
    write32(&palette, 12, 4);
    write32(&palette, 16, 1);
    write32(&palette, 20, header_size_blp2 + palette_size);
    write32(&palette, 84, 6);
    palette[header_size_blp2 + 2] = 255; // entry 0 red
    palette[header_size_blp2 + 5] = 255; // entry 1 green
    @memcpy(palette[header_size_blp2 + palette_size ..][0..4], &[_]u8{ 0, 1, 0, 1 });
    @memcpy(palette[header_size_blp2 + palette_size + 4 ..][0..2], &[_]u8{ 0xf0, 0xf8 });
    const decoded = try decode(allocator, &palette, 0);
    defer allocator.free(decoded.image.rgba);
    const expected = [_]u8{
        255, 0,   0, 0,
        0,   255, 0, 255,
        255, 0,   0, 136,
        0,   255, 0, 255,
    };
    try std.testing.expectEqualSlices(u8, &expected, decoded.image.rgba);

    var bgra: [header_size_blp2 + palette_size + 8]u8 = @splat(0);
    @memcpy(bgra[0..4], "BLP2");
    write32(&bgra, 4, 1);
    bgra[8] = 3;
    bgra[9] = 8;
    write32(&bgra, 12, 2);
    write32(&bgra, 16, 1);
    write32(&bgra, 20, header_size_blp2 + palette_size);
    write32(&bgra, 84, 8);
    @memcpy(bgra[header_size_blp2 + palette_size ..][0..8], &[_]u8{ 1, 2, 3, 4, 5, 6, 7, 8 });
    const bgra_image = try decode(allocator, &bgra, 0);
    defer allocator.free(bgra_image.image.rgba);
    try std.testing.expectEqualSlices(u8, &.{ 3, 2, 1, 4, 7, 6, 5, 8 }, bgra_image.image.rgba);
}
