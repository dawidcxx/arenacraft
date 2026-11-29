//! Turns the build-generated `overlay_data` module (one entry per `*.zon` file
//! under `zon/`) into typed rows.
//!
//! A `.zon` file is just a ZON array of positional rows, e.g.
//!
//!     .{
//!         .{ 123, "assets/foo/bar" },
//!     }
//!
//! The build step pastes the file verbatim into the generated module, so the
//! Zig compiler checks the syntax and we only have to classify the cells here:
//! integers are written as their raw 32-bit cell, floats become `f32` bits and
//! strings are interned into the string block. The file name selects the target
//! DBC exactly (`SpellIcon.zon` -> `SpellIcon.dbc`).

const std = @import("std");

const dbc = @import("dbc.zig");
const generated = @import("overlay_data");

pub const Value = dbc.Value;

pub const Overlay = struct {
    /// DBC base name, e.g. `SpellIcon`; the target is exactly `<name>.dbc`.
    name: []const u8,
    rows: []const []const Value,
};

pub const all = build();

fn build() [generated.files.len]Overlay {
    var out: [generated.files.len]Overlay = undefined;
    for (generated.files, 0..) |entry, index| {
        out[index] = .{ .name = entry.name, .rows = rowsOf(entry.raw) };
    }
    return out;
}

fn rowsOf(comptime rows: anytype) []const []const Value {
    const count = @typeInfo(@TypeOf(rows)).@"struct".field_names.len;
    const out = comptime blk: {
        // Wide DBCs (Spell.dbc rows carry 200+ cells) exceed the default
        // 1000-branch evaluation quota while unrolling these loops.
        @setEvalBranchQuota(100_000);
        var result: [count][]const Value = undefined;
        for (rows, 0..) |row, index| result[index] = rowOf(row);
        break :blk result;
    };
    return &out;
}

fn rowOf(comptime row: anytype) []const Value {
    const count = @typeInfo(@TypeOf(row)).@"struct".field_names.len;
    const cells = comptime blk: {
        @setEvalBranchQuota(100_000);
        var result: [count]Value = undefined;
        for (row, 0..) |cell, index| result[index] = valueOf(cell);
        break :blk result;
    };
    return &cells;
}

fn valueOf(comptime value: anytype) Value {
    return switch (@typeInfo(@TypeOf(value))) {
        .int, .comptime_int => .{ .int = @intCast(value) },
        .float, .comptime_float => .{ .float = @floatCast(value) },
        .pointer => .{ .string = value },
        else => @compileError("overlay rows may only contain ints, floats and strings"),
    };
}

test "zon literals become typed positional cells" {
    const rows = rowsOf(.{
        .{ 123, "assets/foo/bar" },
        .{ 5, 1.5 },
    });

    try std.testing.expectEqual(@as(usize, 2), rows.len);
    try std.testing.expectEqual(@as(usize, 2), rows[0].len);
    try std.testing.expectEqual(@as(i64, 123), rows[0][0].int);
    try std.testing.expectEqualStrings("assets/foo/bar", rows[0][1].string);
    try std.testing.expectEqual(@as(i64, 5), rows[1][0].int);
    try std.testing.expectEqual(@as(f64, 1.5), rows[1][1].float);

    const empty = rowsOf(.{});
    try std.testing.expectEqual(@as(usize, 0), empty.len);
}
