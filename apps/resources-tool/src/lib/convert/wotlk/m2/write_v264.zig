const std = @import("std");
const bin = @import("../../../assets/m2/binary.zig");
const skin_format = @import("../../../assets/m2/skin.zig");
const Block = skin_format.Block;
const Skin = skin_format.Skin;
const asset = @import("../../../assets/m2/asset.zig");

pub const version: u32 = 264;
pub const skin_header_size = 0x30;
pub const particle_stride = 476;

pub fn copyModel(_: std.mem.Allocator, model: asset.Model, _: ?Skin) ![]const u8 {
    _ = try model.particles();
    return model.data;
}

pub fn copySkin(_: std.mem.Allocator, skin: Skin) ![]const u8 {
    return skin.data;
}

pub fn writeSkin(arena: std.mem.Allocator, source: Skin, max_bones: u32) !struct {
    data: []u8,
    blocks: std.EnumArray(Block, []u8),
} {
    var offsets: std.EnumArray(Block, usize) = undefined;
    var end: u64 = skin_header_size;
    for (std.enums.values(Block)) |block| {
        offsets.set(block, @intCast(end));
        end = std.mem.alignForward(u64, end + source.blocks.get(block).len, 16);
        if (end > std.math.maxInt(u32)) return error.AssetTooLarge;
    }
    const data = try arena.alloc(u8, @intCast(end));
    @memset(data, 0);
    @memcpy(data[0..4], "SKIN");
    bin.write(u32, data, 0x2c, max_bones);
    var blocks: std.EnumArray(Block, []u8) = undefined;
    for (std.enums.values(Block)) |block| {
        const offset = offsets.get(block);
        const bytes = source.blocks.get(block);
        const dest = data[offset..][0..bytes.len];
        @memcpy(dest, bytes);
        blocks.set(block, dest);
        if (data.len != skin_header_size) {
            bin.write(u32, data, block.header(), @intCast(source.count(block)));
            bin.write(u32, data, block.header() + 4, @intCast(offset));
        }
    }
    return .{ .data = data, .blocks = blocks };
}

pub fn writeModel(arena: std.mem.Allocator, source: []const u8, units: []const i16) ![]u8 {
    const length = @as(u64, source.len) + units.len * 2;
    if (length > std.math.maxInt(u32)) return error.AssetTooLarge;
    const data = try arena.alloc(u8, @intCast(length));
    @memcpy(data[0..source.len], source);
    bin.write(u32, data, 4, version);
    if (units.len != 0) {
        bin.write(u32, data, 0x88, @intCast(units.len));
        bin.write(u32, data, 0x8c, @intCast(source.len));
        for (units, 0..) |unit, i| bin.write(i16, data, source.len + i * 2, unit);
    }
    return data;
}
