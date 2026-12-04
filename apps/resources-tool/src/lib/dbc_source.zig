const std = @import("std");
const Io = std.Io;
const Allocator = std.mem.Allocator;

pub const Cell = std.json.Value;
pub const Encoding = enum { u32, i32, f32, str };

pub const Binary = struct {
    io: Io,
    file: Io.File,
    rows: u32,
    width: u32,
    strings_at: u64,
    strings_len: u32,
    page: [16 * 1024]u8 = undefined,
    page_at: u64 = std.math.maxInt(u64),

    pub fn open(io: Io, path: []const u8) !Binary {
        const file = try Io.Dir.cwd().openFile(io, path, .{ .allow_directory = false });
        errdefer file.close(io);
        var header: [20]u8 = undefined;
        if (try file.readPositionalAll(io, &header, 0) != header.len or
            !std.mem.eql(u8, header[0..4], "WDBC")) return error.NotWdbc;
        const rows = std.mem.readInt(u32, header[4..8], .little);
        const width = std.mem.readInt(u32, header[8..12], .little);
        const stride = std.mem.readInt(u32, header[12..16], .little);
        const strings_len = std.mem.readInt(u32, header[16..20], .little);
        if (width == 0 or @as(u64, width) * 4 != stride) return error.InvalidWdbcRecordSize;
        const strings_at = @as(u64, rows) * stride + header.len;
        if (strings_at + strings_len > (try file.stat(io)).size) return error.TruncatedWdbc;
        return .{ .io = io, .file = file, .rows = rows, .width = width, .strings_at = strings_at, .strings_len = strings_len };
    }

    pub fn close(self: *const Binary) void {
        self.file.close(self.io);
    }

    pub fn bits(self: *Binary, row: u32, field: u32) !u32 {
        const offset = (@as(u64, row) * self.width + field) * 4 + 20;
        const page_at = offset - offset % self.page.len;
        if (page_at != self.page_at) {
            const buf = self.page[0..@min(self.page.len, self.strings_at - page_at)];
            if (try self.file.readPositionalAll(self.io, buf, page_at) != buf.len) return error.TruncatedWdbc;
            self.page_at = page_at;
        }
        return std.mem.readInt(u32, self.page[@intCast(offset - page_at)..][0..4], .little);
    }

    fn string(self: *const Binary, a: Allocator, offset: u32) ![]const u8 {
        if (offset == 0) return "";
        if (offset >= self.strings_len) return error.InvalidWdbcStringOffset;
        var result: std.ArrayList(u8) = .empty;
        var buf: [512]u8 = undefined;
        var pos = offset;
        while (pos < self.strings_len) {
            const chunk = buf[0..@min(buf.len, self.strings_len - pos)];
            if (try self.file.readPositionalAll(self.io, chunk, self.strings_at + pos) != chunk.len)
                return error.TruncatedWdbc;
            if (std.mem.findScalar(u8, chunk, 0)) |end| {
                try result.appendSlice(a, chunk[0..end]);
                return result.items;
            }
            try result.appendSlice(a, chunk);
            pos += @intCast(chunk.len);
        }
        return error.UnterminatedWdbcString;
    }

    pub fn decode(self: *const Binary, a: Allocator, raw: u32, encoding: Encoding) !Cell {
        return switch (encoding) {
            .u32 => .{ .integer = raw },
            .i32 => .{ .integer = @as(i32, @bitCast(raw)) },
            .f32 => floatCell(@as(f32, @bitCast(raw))),
            .str => .{ .string = try self.string(a, raw) },
        };
    }
};

pub const Overlay = struct {
    ir: std.zig.Zoir,
    rows: Range,
    width: u32,

    const Range = std.zig.Zoir.Node.Index.Range;

    fn array(node: std.zig.Zoir.Node) !Range {
        return switch (node) {
            .array_literal => |range| range,
            .empty_literal => .{ .start = .root, .len = 0 },
            else => error.ExpectedOverlayArray,
        };
    }

    pub fn open(io: Io, arena: Allocator, path: []const u8) !Overlay {
        var scratch = std.heap.ArenaAllocator.init(arena);
        defer scratch.deinit();
        const a = scratch.allocator();
        const bytes = try Io.Dir.cwd().readFileAllocOptions(io, path, a, .unlimited, .@"1", 0);
        const ast = try std.zig.Ast.parse(a, bytes, .{ .mode = .zon });
        const ir = try std.zig.ZonGen.generate(arena, ast, .{ .parse_str_lits = true });
        if (ir.hasCompileErrors()) return error.InvalidOverlayZon;
        const rows = try array(std.zig.Zoir.Node.Index.root.get(&ir));
        var result: Overlay = .{ .ir = ir, .rows = rows, .width = 0 };
        for (0..rows.len) |r| {
            const cells = try result.row(@intCast(r));
            if (cells.len == 0 or cells.at(0).get(&ir) != .int_literal) return error.ExpectedOverlayId;
            result.width = @max(result.width, cells.len);
        }
        return result;
    }

    fn row(self: *const Overlay, index: u32) !Range {
        return array(self.rows.at(index).get(&self.ir));
    }

    pub fn cell(self: *const Overlay, index: u32, field: u32) !Cell {
        const cells = try self.row(index);
        if (field >= cells.len) return .null;
        return switch (cells.at(field).get(&self.ir)) {
            .int_literal => |int| .{ .integer = switch (int) {
                .small => |n| n,
                .big => |n| n.toInt(i64) catch return error.OverlayIntegerOutOfRange,
            } },
            .float_literal => |n| floatCell(@floatCast(n)),
            .string_literal => |s| .{ .string = s },
            else => error.InvalidOverlayCell,
        };
    }
};

fn floatCell(n: f64) Cell {
    if (std.math.isNan(n)) return .{ .string = "NaN" };
    if (std.math.isInf(n)) return .{ .string = if (n < 0) "-Infinity" else "Infinity" };
    return .{ .float = n };
}
