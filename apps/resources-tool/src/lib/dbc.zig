const std = @import("std");
const source = @import("dbc_source.zig");
const Io = std.Io;
const Allocator = std.mem.Allocator;
const Cell = source.Cell;

pub const Encoding = source.Encoding;
pub const Fields = struct { first: u32, last: u32, encoding: ?Encoding = null };
pub const Flag = struct { field: u32, mask: u32 };
pub const Query = struct {
    table: []const u8,
    overlay: bool = false,
    ids: []const u32 = &.{},
    id_field: u32 = 0,
    name_field: ?u32 = null,
    fields: []const Fields = &.{},
    flags: []const Flag = &.{},
    search: ?[]const u8 = null,
    regex: ?[]const u8 = null,
    limit: u32 = 10,
    cursor: u32 = 0,
    json: bool = false,
    max_id: bool = false,
    mode: union(enum) {
        rows,
        diff: []const u8,
        zon: struct { last: u32, new_id: ?u32 },
    } = .rows,
};

extern fn dbc_regex_compile([*]const u8, usize) ?*anyopaque;
extern fn dbc_regex_free(*anyopaque) void;
extern fn dbc_regex_match_data() ?*anyopaque;
extern fn dbc_regex_free_match_data(*anyopaque) void;
extern fn dbc_regex_matches(*const anyopaque, *anyopaque, [*]const u8, usize) c_int;

const Regex = struct {
    code: *anyopaque,
    data: *anyopaque,

    fn compile(pattern: []const u8) !Regex {
        const code = dbc_regex_compile(pattern.ptr, pattern.len) orelse return error.InvalidSearchRegex;
        errdefer dbc_regex_free(code);
        return .{ .code = code, .data = dbc_regex_match_data() orelse return error.OutOfMemory };
    }

    fn deinit(self: Regex) void {
        dbc_regex_free_match_data(self.data);
        dbc_regex_free(self.code);
    }

    fn matches(self: Regex, name: []const u8) !bool {
        return switch (dbc_regex_matches(self.code, self.data, name.ptr, name.len)) {
            0 => false,
            1 => true,
            else => error.RegexMatchFailed,
        };
    }
};

const Table = union(enum) {
    binary: source.Binary,
    overlay: source.Overlay,

    fn cell(self: *Table, a: Allocator, row: u32, field: u32, encoding: Encoding) !Cell {
        return switch (self.*) {
            .binary => |*b| b.decode(a, try b.bits(row, field), encoding),
            .overlay => |*o| o.cell(row, field),
        };
    }

    fn close(self: *const Table) void {
        if (self.* == .binary) self.binary.close();
    }
};

pub fn run(io: Io, gpa: Allocator, out: *Io.Writer, repo: []const u8, q: Query) !void {
    var scratch = std.heap.ArenaAllocator.init(gpa);
    defer scratch.deinit();
    const a = scratch.allocator();
    const ext = std.fs.path.extension(q.table);
    const overlay = q.overlay or std.ascii.eqlIgnoreCase(ext, ".zon");
    const path = if (overlay and !std.ascii.eqlIgnoreCase(ext, ".zon"))
        try defaultPath(a, repo, "src/dbc-overlay/zon", q.table, ".zon")
    else
        q.table;
    var table: Table = if (overlay)
        .{ .overlay = try source.Overlay.open(io, a, path) }
    else
        .{ .binary = try openBinary(io, a, repo, path) };
    defer table.close();
    const base = std.fs.path.stem(q.table);
    const spell = std.mem.eql(u8, base, "Spell");
    const width = switch (table) {
        .binary => |*b| b.width,
        .overlay => |*o| if (spell) @max(234, o.width) else o.width,
    };
    const rows = switch (table) {
        .binary => |*b| b.rows,
        .overlay => |*o| o.rows.len,
    };
    const spell335 = spell and width == 234;
    if (q.search != null and q.regex != null) return error.ConflictingSearchOptions;
    const searching = q.search != null or q.regex != null;
    const name_field = q.name_field orelse if (searching) defaultName(base, spell335) else null;
    if (searching and name_field == null) return error.SearchRequiresNameField;
    if (q.limit == 0) return error.InvalidLimit;
    if (q.cursor > rows) return error.CursorOutsideTable;
    if ((width != 0 and q.id_field >= width) or (name_field != null and name_field.? >= width))
        return error.FieldOutsideTable;
    for (q.fields) |spec| {
        if (spec.first > spec.last or spec.last >= width) return error.FieldOutsideTable;
        if (overlay and spec.encoding != null) return error.OverlayUsesLiteralValues;
    }
    for (q.flags) |flag| {
        if (flag.field >= width) return error.FieldOutsideTable;
        if (flag.mask == 0) return error.ZeroFlagMask;
    }
    if (q.flags.len != 0 and (overlay or q.mode != .rows)) return error.FlagsRequireBinaryRowQuery;

    if (q.max_id) {
        if (q.ids.len != 0 or searching or q.fields.len != 0 or q.flags.len != 0 or
            q.cursor != 0 or q.mode != .rows) return error.MaxIdExcludesFilters;
        const max = try maxId(&table, a, rows, q.id_field);
        if (q.json) {
            try out.print("{{\"max_id\":{d}}}\n", .{max});
        } else {
            try out.print("{d}\n", .{max});
        }
        return;
    }

    if (q.mode == .rows) return renderPage(gpa, out, &table, q, rows, name_field);
    if (overlay or q.ids.len != 1 or searching or q.name_field != null or q.cursor != 0)
        return error.ExactBinaryIdRequired;
    const binary = &table.binary;
    const row = try exactRow(binary, q.id_field, q.ids[0]);
    switch (q.mode) {
        .rows => unreachable,
        .diff => |other_path| {
            var other = try openBinary(io, a, repo, other_path);
            defer other.close();
            if (other.width != width) return error.DifferentFieldCounts;
            const other_row = try exactRow(&other, q.id_field, q.ids[0]);
            try renderDiff(gpa, out, binary, row, &other, other_row, q, spell335);
        },
        .zon => |zon| {
            if (!spell335 or q.id_field != 0 or q.fields.len != 0 or q.json) return error.ExpectedSpellZonQuery;
            if (zon.last >= width) return error.FieldOutsideTable;
            try out.writeAll(".{\n");
            for (0..@as(usize, zon.last) + 1) |i| {
                const index: u32 = @intCast(i);
                const raw = try binary.bits(row, index);
                if (spellString(index)) {
                    const string = (try binary.decode(a, raw, .str)).string;
                    try out.print("    \"{f}\", // {d}\n", .{ std.zig.fmtString(string), index });
                } else {
                    try out.print("    {d}, // {d}\n", .{ if (index == 0) zon.new_id orelse raw else raw, index });
                }
            }
            try out.writeAll("},\n");
        },
    }
}

fn maxId(table: *Table, a: Allocator, rows: u32, id_field: u32) !u32 {
    if (rows == 0) return error.EmptyTable;
    var max: u32 = 0;
    for (0..rows) |i| {
        const cell = try table.cell(a, @intCast(i), id_field, .u32);
        const value = switch (cell) {
            .integer => |n| n,
            else => return error.ExpectedOverlayId,
        };
        if (value < 0 or value > std.math.maxInt(u32)) return error.OverlayIntegerOutOfRange;
        max = @max(max, @as(u32, @intCast(value)));
    }
    return max;
}

fn defaultPath(a: Allocator, repo: []const u8, dir: []const u8, name: []const u8, ext: []const u8) ![]const u8 {
    const filename = try a.print("{s}{s}", .{ name, ext });
    return std.fs.path.join(a, &.{ repo, dir, filename });
}

fn openBinary(io: Io, a: Allocator, repo: []const u8, path: []const u8) !source.Binary {
    return source.Binary.open(io, path) catch |err| switch (err) {
        error.FileNotFound => if (std.mem.eql(u8, path, std.fs.path.basename(path)))
            source.Binary.open(io, try defaultPath(a, repo, "data/dbc", path, if (std.fs.path.extension(path).len == 0) ".dbc" else ""))
        else
            err,
        else => err,
    };
}

fn defaultName(base: []const u8, spell335: bool) ?u32 {
    if (spell335) return 136;
    if (std.mem.eql(u8, base, "SpellIcon") or std.mem.eql(u8, base, "SpellVisualEffectName")) return 1;
    if (std.mem.eql(u8, base, "Faction")) return 23;
    return null;
}

fn spellString(index: u32) bool {
    return index >= 136 and index < 204 and (index - 136) % 17 != 16;
}

fn exactRow(b: *source.Binary, field: u32, id: u32) !u32 {
    for (0..b.rows) |i| {
        const row: u32 = @intCast(i);
        if (try b.bits(row, field) == id) return row;
    }
    return error.NoMatchingId;
}

fn renderPage(gpa: Allocator, out: *Io.Writer, table: *Table, q: Query, rows: u32, name_field: ?u32) !void {
    const regex = if (q.regex) |pattern| try Regex.compile(pattern) else null;
    defer if (regex) |compiled| compiled.deinit();
    var scratch = std.heap.ArenaAllocator.init(gpa);
    defer scratch.deinit();
    const a = scratch.allocator();
    var json: std.json.Stringify = .{ .writer = out };
    if (q.json) {
        try json.beginObject();
        try json.objectField("rows");
        try json.beginArray();
    }
    var count: u32 = 0;
    var next: ?u32 = null;
    scan: for (q.cursor..rows) |i| {
        defer _ = scratch.reset(.retain_capacity);
        const row: u32 = @intCast(i);
        const id = try table.cell(a, row, q.id_field, .u32);
        if (q.ids.len > 0 and (id != .integer or !matchesId(q.ids, id.integer))) continue;
        for (q.flags) |flag| {
            if ((try table.binary.bits(row, flag.field)) & flag.mask != flag.mask) continue :scan;
        }
        const name: ?[]const u8 = if (name_field) |field| blk: {
            const value = try table.cell(a, row, field, .str);
            break :blk if (value == .string) value.string else "";
        } else null;
        if (q.search) |needle| if (std.ascii.findIgnoreCase(name.?, needle) == null) continue;
        if (regex) |compiled| if (!try compiled.matches(name.?)) continue;

        if (count == q.limit) {
            next = row;
            break;
        }
        count += 1;
        if (q.json) {
            try json.beginObject();
            try json.objectField("id");
            try jsonCell(&json, id);
            if (name) |s| {
                try json.objectField("name");
                try jsonCell(&json, .{ .string = s });
            }
            try json.objectField("values");
            try json.beginArray();
        } else {
            try textCell(out, id);
            if (name) |s| {
                try out.writeByte('\t');
                try textCell(out, .{ .string = s });
            }
        }
        for (q.fields) |spec| {
            for (spec.first..@as(usize, spec.last) + 1) |field| {
                const cell = try table.cell(a, row, @intCast(field), spec.encoding orelse .u32);
                if (q.json) try jsonCell(&json, cell) else {
                    try out.writeByte('\t');
                    try textCell(out, cell);
                }
            }
        }
        if (q.json) {
            try json.endArray();
            try json.endObject();
        } else try out.writeByte('\n');
    }
    if (q.json) {
        try json.endArray();
        try json.objectField("next_cursor");
        try json.write(next);
        try json.endObject();
        try out.writeByte('\n');
    } else if (next) |cursor| {
        try out.print("# next_cursor: {d}\n", .{cursor});
    } else if (count == 0) {
        try out.writeAll("No matching rows.\n");
    }
}

fn matchesId(ids: []const u32, id: i64) bool {
    const bits = std.math.cast(u32, id) orelse return false;
    return std.mem.findScalar(u32, ids, bits) != null;
}

fn renderDiff(gpa: Allocator, out: *Io.Writer, before: *source.Binary, row: u32, after: *source.Binary, other_row: u32, q: Query, spell: bool) !void {
    var scratch = std.heap.ArenaAllocator.init(gpa);
    defer scratch.deinit();
    const a = scratch.allocator();
    const fields = if (q.fields.len == 0) &[_]Fields{.{ .first = 0, .last = before.width - 1 }} else q.fields;
    var json: std.json.Stringify = .{ .writer = out };
    if (q.json) try json.beginArray();
    var changed = false;
    for (fields) |spec| {
        for (spec.first..@as(usize, spec.last) + 1) |i| {
            defer _ = scratch.reset(.retain_capacity);
            const index: u32 = @intCast(i);
            const encoding = spec.encoding orelse if (spell and spellString(index)) Encoding.str else .u32;
            const old_raw = try before.bits(row, index);
            const new_raw = try after.bits(other_row, index);
            if (encoding != .str and old_raw == new_raw) continue;
            const old = try before.decode(a, old_raw, encoding);
            const new = try after.decode(a, new_raw, encoding);
            if (encoding == .str and std.mem.eql(u8, old.string, new.string)) continue;
            changed = true;
            if (q.json) {
                try json.beginObject();
                try json.objectField("field");
                try json.write(index);
                try json.objectField("before");
                try jsonCell(&json, old);
                try json.objectField("after");
                try jsonCell(&json, new);
                try json.endObject();
            } else {
                try out.print("{d}\t", .{index});
                try textCell(out, old);
                try out.writeByte('\t');
                try textCell(out, new);
                try out.writeByte('\n');
            }
        }
    }
    if (q.json) {
        try json.endArray();
        try out.writeByte('\n');
    } else if (!changed) try out.writeAll("No changed fields.\n");
}

fn jsonCell(json: *std.json.Stringify, value: Cell) !void {
    if (value == .string) return json.write(value.string);
    try json.write(value);
}

fn textCell(out: *Io.Writer, value: Cell) !void {
    switch (value) {
        .null => {},
        .integer => |n| try out.print("{d}", .{n}),
        .float => |n| try out.print("{d}", .{n}),
        .string => |s| if (std.mem.findAny(u8, s, "\r\n\t") != null or !std.unicode.utf8ValidateSlice(s))
            try out.print("\"{f}\"", .{std.zig.fmtString(s)})
        else
            try out.writeAll(s),
        else => unreachable,
    }
}
