const std = @import("std");
const bin = @import("binary.zig");

pub const header_size = 0x130;
pub const Layout = enum { v264, cata_mop };

pub const Model = struct {
    data: []const u8,
    version: u32,
    flags: u32,
    layout: Layout,

    pub fn parse(data: []const u8) !Model {
        const version = try readVersion(data);
        return .{
            .data = data,
            .version = version,
            .flags = bin.read(u32, data, 0x10),
            .layout = switch (version) {
                264 => .v264,
                265...272 => .cata_mop,
                else => return error.UnsupportedM2Version,
            },
        };
    }

    pub fn array(self: Model, at: usize) bin.Array {
        return .readAt(self.data, at);
    }

    pub fn skinCount(self: Model) u32 {
        return bin.read(u32, self.data, 0x44);
    }

    pub fn particleStride(self: Model) usize {
        return particleStrideFor(self.version, self.flags);
    }

    pub fn particles(self: Model) ![]const u8 {
        return self.array(0x128).bytes(self.data, self.particleStride(), header_size);
    }
};

pub fn particleStrideFor(version: u32, flags: u32) usize {
    return if (version > 271 or (version > 264 and flags & 0x200 != 0)) 492 else 476;
}

pub fn readVersion(data: []const u8) !u32 {
    if (data.len < 4) return error.TruncatedM2;
    if (std.mem.eql(u8, data[0..4], "MD21")) return error.UnsupportedChunkedM2;
    if (!std.mem.eql(u8, data[0..4], "MD20")) return error.InvalidM2Magic;
    if (data.len < header_size) return error.TruncatedM2;
    return bin.read(u32, data, 4);
}

pub fn readPath(data: []const u8, record: []const u8, at: usize) ![]const u8 {
    const raw = try bin.Array.readAt(record, at).bytes(data, 1, header_size);
    return raw[0 .. std.mem.findScalar(u8, raw, 0) orelse raw.len];
}
