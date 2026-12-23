//! Minimal WDBC (3.3.5 client database) reader/writer for `ac dbc-overlay`.
//!
//! A WDBC file is a 20 byte header followed by a fixed-size record table and a
//! NUL-terminated string block. Most cells are little-endian `uint32`s, with
//! string cells holding offsets into the string block. CharBaseInfo stores
//! each race and class as a byte. Both layouts keep cells in memory as `u32`s.

const std = @import("std");

pub const magic = "WDBC";
pub const header_size = 20;

/// One overlay cell. DBC fields are positional, so a row is just a slice of
/// these in field order. The literal type in the `.zon` file picks the variant:
/// integer literals are written as-is, floats become `f32` bits and strings are
/// interned into the string block.
pub const Value = union(enum) {
    int: i64,
    float: f64,
    string: []const u8,
};

pub const Outcome = enum { inserted, updated };

pub const Layout = enum {
    indexed,
    race_class,

    fn cellSize(self: Layout) usize {
        return switch (self) {
            .indexed => 4,
            .race_class => 1,
        };
    }
};

pub const Dbc = struct {
    field_count: usize,
    layout: Layout = .indexed,
    /// Flattened record table: `record_count * field_count` cells.
    fields: std.ArrayList(u32) = .empty,
    strings: std.ArrayList(u8) = .empty,

    pub fn deinit(self: *Dbc, allocator: std.mem.Allocator) void {
        self.fields.deinit(allocator);
        self.strings.deinit(allocator);
        self.* = undefined;
    }

    pub fn recordCount(self: *const Dbc) usize {
        if (self.field_count == 0) return 0;
        return self.fields.items.len / self.field_count;
    }

    pub fn parse(allocator: std.mem.Allocator, bytes: []const u8, layout: Layout) !Dbc {
        if (bytes.len < header_size) return error.TruncatedHeader;
        if (!std.mem.eql(u8, bytes[0..4], magic)) return error.BadMagic;

        const record_count: u64 = readU32(bytes, 4);
        const field_count: u64 = readU32(bytes, 8);
        const record_size: u64 = readU32(bytes, 12);
        const string_size: u64 = readU32(bytes, 16);

        if (field_count == 0) return error.NoFields;
        if (layout == .race_class and field_count != 2) return error.UnexpectedFieldCount;
        const cell_size = layout.cellSize();
        if (field_count * cell_size != record_size) return error.UnexpectedRecordSize;

        const records_offset: u64 = header_size;
        const records_bytes = std.math.mul(u64, record_count, record_size) catch
            return error.TruncatedRecords;
        const strings_offset = std.math.add(u64, records_offset, records_bytes) catch
            return error.TruncatedRecords;
        const end = std.math.add(u64, strings_offset, string_size) catch
            return error.TruncatedRecords;
        if (end > bytes.len) return error.TruncatedRecords;

        const cell_count = std.math.cast(usize, record_count * field_count) orelse
            return error.TooLarge;

        var result: Dbc = .{ .field_count = @intCast(field_count), .layout = layout };
        errdefer result.deinit(allocator);

        try result.fields.ensureTotalCapacity(allocator, cell_count);
        var index: usize = 0;
        while (index < cell_count) : (index += 1) {
            const offset = header_size + index * cell_size;
            result.fields.appendAssumeCapacity(switch (layout) {
                .indexed => readU32(bytes, offset),
                .race_class => bytes[offset],
            });
        }

        try result.strings.appendSlice(
            allocator,
            bytes[@intCast(strings_offset)..@intCast(end)],
        );
        return result;
    }

    pub fn serialize(self: *const Dbc, allocator: std.mem.Allocator) ![]u8 {
        if (self.field_count == 0 or self.fields.items.len % self.field_count != 0)
            return error.CorruptRecords;

        const record_count = self.recordCount();
        const cell_size = self.layout.cellSize();
        const fields_size = self.fields.items.len * cell_size;
        const size = header_size + fields_size + self.strings.items.len;

        if (record_count > std.math.maxInt(u32) or
            self.field_count > std.math.maxInt(u32) / cell_size or
            self.strings.items.len > std.math.maxInt(u32))
        {
            return error.TooLarge;
        }

        const out = try allocator.alloc(u8, size);
        errdefer allocator.free(out);

        @memcpy(out[0..4], magic);
        writeU32(out, 4, @intCast(record_count));
        writeU32(out, 8, @intCast(self.field_count));
        writeU32(out, 12, @intCast(self.field_count * cell_size));
        writeU32(out, 16, @intCast(self.strings.items.len));

        for (self.fields.items, 0..) |value, index| {
            const offset = header_size + index * cell_size;
            switch (self.layout) {
                .indexed => writeU32(out, offset, value),
                .race_class => out[offset] = std.math.cast(u8, value) orelse return error.IntegerOutOfRange,
            }
        }
        @memcpy(out[header_size + fields_size ..], self.strings.items);
        return out;
    }

    /// Upserts one positional row. For indexed tables, field 0 is the key: an existing
    /// record with the same value is updated, otherwise a zero-filled record is
    /// appended. Only the cells present in `row` are written, so callers can
    /// override the leading columns of a wide DBC without listing every field.
    pub fn upsert(self: *Dbc, allocator: std.mem.Allocator, row: []const Value) !Outcome {
        if (self.layout == .race_class) return self.insertRaceClass(allocator, row);
        if (row.len == 0) return error.EmptyRow;
        if (row.len > self.field_count) return error.TooManyFields;

        const key = switch (row[0]) {
            .int => |value| try intToU32(value),
            else => return error.KeyMustBeInteger,
        };

        const existing = self.recordCount();
        var index: usize = existing;
        for (0..existing) |candidate| {
            if (self.fields.items[candidate * self.field_count] == key) {
                index = candidate;
                break;
            }
        }

        const outcome: Outcome = if (index == existing) .inserted else .updated;
        if (outcome == .inserted) {
            try self.fields.appendNTimes(allocator, 0, self.field_count);
        }

        const base = index * self.field_count;
        for (row, 0..) |cell, offset| {
            self.fields.items[base + offset] = try self.encodeCell(allocator, cell);
        }
        return outcome;
    }

    fn insertRaceClass(self: *Dbc, allocator: std.mem.Allocator, row: []const Value) !Outcome {
        var pair: [2]u32 = undefined;
        if (row.len != pair.len) return error.ExpectedRaceClassPair;
        for (row, &pair) |cell, *id| {
            id.* = switch (cell) {
                .int => |value| std.math.cast(u8, value) orelse return error.IntegerOutOfRange,
                else => return error.RaceClassIdMustBeInteger,
            };
        }

        for (0..self.recordCount()) |index| {
            const offset = index * pair.len;
            if (std.mem.eql(u32, self.fields.items[offset..][0..pair.len], &pair)) return .updated;
        }
        try self.fields.appendSlice(allocator, &pair);
        return .inserted;
    }

    pub fn stringAt(self: *const Dbc, offset: u32) []const u8 {
        const start: usize = offset;
        if (start >= self.strings.items.len) return "";
        const end = std.mem.indexOfScalarPos(u8, self.strings.items, start, 0) orelse
            self.strings.items.len;
        return self.strings.items[start..end];
    }

    /// Returns the offset of `value` in the string block, appending it if it is
    /// not there yet. Reusing existing entries keeps repeated runs idempotent.
    pub fn internString(self: *Dbc, allocator: std.mem.Allocator, value: []const u8) !u32 {
        if (value.len == 0) return 0;

        var offset: usize = 0;
        while (offset < self.strings.items.len) {
            const end = std.mem.indexOfScalarPos(u8, self.strings.items, offset, 0) orelse
                break;
            if (std.mem.eql(u8, self.strings.items[offset..end], value)) {
                return std.math.cast(u32, offset) orelse return error.StringBlockTooLarge;
            }
            offset = end + 1;
        }

        const at = self.strings.items.len;
        try self.strings.appendSlice(allocator, value);
        try self.strings.append(allocator, 0);
        return std.math.cast(u32, at) orelse return error.StringBlockTooLarge;
    }

    fn encodeCell(self: *Dbc, allocator: std.mem.Allocator, cell: Value) !u32 {
        return switch (cell) {
            .int => |value| intToU32(value),
            .float => |value| @bitCast(@as(f32, @floatCast(value))),
            .string => |value| try self.internString(allocator, value),
        };
    }
};

/// Integer literals are written into the 4-byte cell as-is. Negative values use
/// their `i32` two's complement, so they also read back correctly as `int8`/
/// `int16` through the low bytes.
fn intToU32(value: i64) !u32 {
    if (value < std.math.minInt(i32) or value > std.math.maxInt(u32))
        return error.IntegerOutOfRange;
    if (value < 0) return @bitCast(@as(i32, @intCast(value)));
    return @intCast(value);
}

fn readU32(bytes: []const u8, offset: usize) u32 {
    return std.mem.readInt(u32, bytes[offset..][0..4], .little);
}

fn writeU32(bytes: []u8, offset: usize, value: u32) void {
    std.mem.writeInt(u32, bytes[offset..][0..4], value, .little);
}

test "parse and serialize round-trip" {
    const allocator = std.testing.allocator;

    var original: Dbc = .{ .field_count = 2 };
    defer original.deinit(allocator);
    try original.fields.appendSlice(allocator, &.{ 7, 1 });
    try original.strings.appendSlice(allocator, "\x00hello\x00");

    const bytes = try original.serialize(allocator);
    defer allocator.free(bytes);

    var parsed = try Dbc.parse(allocator, bytes, .indexed);
    defer parsed.deinit(allocator);

    try std.testing.expectEqual(@as(usize, 1), parsed.recordCount());
    try std.testing.expectEqualSlices(u32, &.{ 7, 1 }, parsed.fields.items);
    try std.testing.expectEqualStrings("\x00hello\x00", parsed.strings.items);
}

test "upsert updates existing records and inserts new ones" {
    const allocator = std.testing.allocator;

    var data: Dbc = .{ .field_count = 2 };
    defer data.deinit(allocator);
    try data.fields.appendSlice(allocator, &.{ 1, 0 });
    try data.strings.appendSlice(allocator, "\x00foo\x00");

    try std.testing.expectEqual(
        Outcome.updated,
        try data.upsert(allocator, &.{ .{ .int = 1 }, .{ .string = "foo" } }),
    );
    try std.testing.expectEqual(
        Outcome.inserted,
        try data.upsert(allocator, &.{ .{ .int = 123 }, .{ .string = "assets/foo/bar" } }),
    );
    try std.testing.expectEqual(@as(usize, 2), data.recordCount());
    try std.testing.expectEqual(@as(u32, 1), data.fields.items[0]);
    try std.testing.expectEqual(@as(u32, 1), data.fields.items[1]);
    try std.testing.expectEqual(@as(u32, 123), data.fields.items[2]);
    try std.testing.expectEqual(@as(u32, 5), data.fields.items[3]);
    try std.testing.expectEqualStrings("\x00foo\x00assets/foo/bar\x00", data.strings.items);
}

test "upsert preserves trailing fields of existing records" {
    const allocator = std.testing.allocator;

    var data: Dbc = .{ .field_count = 3 };
    defer data.deinit(allocator);
    try data.fields.appendSlice(allocator, &.{ 9, 111, 222 });

    _ = try data.upsert(allocator, &.{ .{ .int = 9 }, .{ .int = 333 } });
    try std.testing.expectEqualSlices(u32, &.{ 9, 333, 222 }, data.fields.items);
}

test "upsert writes floats and negative integers" {
    const allocator = std.testing.allocator;

    var data: Dbc = .{ .field_count = 2 };
    defer data.deinit(allocator);

    _ = try data.upsert(allocator, &.{ .{ .int = 1 }, .{ .float = 1.5 } });
    try std.testing.expectEqual(@as(u32, @bitCast(@as(f32, 1.5))), data.fields.items[1]);

    _ = try data.upsert(allocator, &.{ .{ .int = 2 }, .{ .int = -1 } });
    try std.testing.expectEqual(@as(u32, 0xFFFF_FFFF), data.fields.items[3]);
}

test "upsert rejects rows that do not fit the file" {
    const allocator = std.testing.allocator;

    var data: Dbc = .{ .field_count = 1 };
    defer data.deinit(allocator);

    try std.testing.expectError(
        error.TooManyFields,
        data.upsert(allocator, &.{ .{ .int = 1 }, .{ .int = 2 } }),
    );
    try std.testing.expectError(error.EmptyRow, data.upsert(allocator, &.{}));
    try std.testing.expectError(
        error.KeyMustBeInteger,
        data.upsert(allocator, &.{.{ .string = "not-an-id" }}),
    );
}

test "parse rejects malformed input" {
    const allocator = std.testing.allocator;

    try std.testing.expectError(error.TruncatedHeader, Dbc.parse(allocator, "nope", .indexed));

    var bad_magic: [20]u8 = @splat(0);
    @memcpy(bad_magic[0..4], "XXXX");
    try std.testing.expectError(error.BadMagic, Dbc.parse(allocator, &bad_magic, .indexed));

    // valid header, but the record table points past the end of the buffer
    var header: [20]u8 = @splat(0);
    @memcpy(header[0..4], magic);
    writeU32(&header, 4, 1);
    writeU32(&header, 8, 1);
    writeU32(&header, 12, 4);
    try std.testing.expectError(error.TruncatedRecords, Dbc.parse(allocator, &header, .indexed));
}
