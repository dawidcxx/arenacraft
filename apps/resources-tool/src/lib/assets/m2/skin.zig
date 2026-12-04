const std = @import("std");
const bin = @import("binary.zig");

pub const Block = enum {
    vertices,
    indices,
    bones,
    submeshes,
    batches,

    pub fn header(self: Block) usize {
        return 4 + 8 * @as(usize, @backingInt(self));
    }

    pub fn stride(self: Block) usize {
        return switch (self) {
            .vertices, .indices => 2,
            .bones => 4,
            .submeshes => 0x30,
            .batches => 0x18,
        };
    }
};

pub const Skin = struct {
    data: []const u8,
    blocks: std.EnumArray(Block, []const u8),

    pub fn parse(data: []const u8, header_size: usize) !Skin {
        if (data.len < header_size) return error.TruncatedSkin;
        if (!std.mem.eql(u8, data[0..4], "SKIN")) return error.InvalidSkinMagic;
        var blocks: std.EnumArray(Block, []const u8) = undefined;
        for (std.enums.values(Block)) |block| {
            blocks.set(block, try bin.Array.readAt(data, block.header()).bytes(data, block.stride(), header_size));
        }
        return .{ .data = data, .blocks = blocks };
    }

    pub fn count(self: Skin, block: Block) usize {
        return self.blocks.get(block).len / block.stride();
    }
};
