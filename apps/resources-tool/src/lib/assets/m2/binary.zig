const std = @import("std");

pub fn read(comptime T: type, data: []const u8, at: usize) T {
    return std.mem.readInt(T, data[at..][0..@sizeOf(T)], .little);
}

pub fn write(comptime T: type, data: []u8, at: usize, value: T) void {
    std.mem.writeInt(T, data[at..][0..@sizeOf(T)], value, .little);
}

pub const Array = struct {
    count: u32,
    offset: u32,

    pub fn readAt(data: []const u8, at: usize) Array {
        return .{ .count = read(u32, data, at), .offset = read(u32, data, at + 4) };
    }

    pub fn bytes(self: Array, data: []const u8, stride: usize, minimum: usize) ![]const u8 {
        if (self.count == 0) return data[0..0];
        const offset: usize = self.offset;
        if (offset < minimum or offset > data.len or self.count > (data.len - offset) / stride)
            return error.ArrayOutOfBounds;
        return data[offset..][0 .. self.count * stride];
    }
};
