const std = @import("std");
const archives = @import("archives");
const dbc = @import("dbc");
const exe = @import("test_options").exe;
const io = std.testing.io;

test {
    _ = @import("m2_conversion.zig");
    _ = @import("images.zig");
}

const CascHandle = ?*anyopaque;
extern fn CascOpenStorage([*:0]const u8, u32, *CascHandle) bool;
extern fn CascOpenFile(CascHandle, [*:0]const u8, u32, u32, *CascHandle) bool;
extern fn CascReadFile(CascHandle, [*]u8, u32, *u32) bool;
extern fn CascCloseFile(CascHandle) bool;
extern fn CascCloseStorage(CascHandle) bool;

test "create MPQ and CASC from disk, then list a single merged tree" {
    var temp = std.testing.tmpDir(.{});
    defer temp.cleanup();
    var scratch = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer scratch.deinit();
    const arena = scratch.allocator();

    try temp.dir.createDirPath(io, "mpq/Shared/nested");
    try temp.dir.createDirPath(io, "casc/shared");
    try temp.dir.writeFile(io, .{ .sub_path = "mpq/Shared/MPQ.txt", .data = "MPQ payload" });
    try temp.dir.writeFile(io, .{ .sub_path = "mpq/Shared/common.txt", .data = "MPQ version" });
    const payload: [128 * 1024]u8 = @splat(71);
    try temp.dir.writeFile(io, .{ .sub_path = "mpq/Shared/nested/hidden.bin", .data = &payload });
    try temp.dir.writeFile(io, .{ .sub_path = "casc/shared/CASC.txt", .data = "CASC version" });
    try temp.dir.writeFile(io, .{ .sub_path = "casc/shared/COMMON.txt", .data = "CASC version" });
    try temp.dir.writeFile(io, .{ .sub_path = "casc/shared/empty.txt", .data = "" });
    try temp.dir.createDirPath(io, "casc/many");
    for (0..110) |i| {
        var path: [32]u8 = undefined;
        const name = try std.fmt.bufPrint(&path, "casc/many/{d}.txt", .{i});
        try temp.dir.writeFile(io, .{ .sub_path = name, .data = name });
    }
    const large_payload = try arena.alloc(u8, 1024 * 1024 + 19);
    io.random(large_payload);
    try temp.dir.writeFile(io, .{ .sub_path = "casc/large.bin", .data = large_payload });

    const base = try temp.dir.realPathFileAlloc(io, ".", arena);
    const mpq_source = try arena.print("{s}/mpq", .{base});
    const casc_source = try arena.print("{s}/casc", .{base});
    const mpq = try arena.printSentinel("{s}/bundle.mpq", .{base}, 0);
    const casc = try arena.printSentinel("{s}/storage", .{base}, 0);
    try archives.create(io, arena, .mpq, mpq, mpq_source);
    try archives.create(io, arena, .casc, casc, casc_source);

    var tree: archives.Tree = .{ .arena = arena, .depth = 2 };
    try archives.addToTree(io, mpq, null, &tree);
    try archives.addToTree(io, casc, null, &tree);
    var out: std.Io.Writer.Allocating = .init(arena);
    try tree.render(&out.writer, true);
    const parsed = try std.json.parseFromSlice(std.json.Value, arena, out.written(), .{});
    const root = parsed.value.array.items;
    const children = try childrenOf(root, "Shared");
    const expected = [_][]const u8{ "CASC.txt", "common.txt", "empty.txt", "MPQ.txt", "nested" };
    try std.testing.expectEqual(expected.len, children.len);
    for (expected, children) |name, child| {
        try std.testing.expectEqualStrings(name, child.object.get("name").?.string);
    }
    try std.testing.expectEqual(@as(usize, 0), (try childrenOf(children, "nested")).len);
    try std.testing.expectEqual(@as(usize, 110), (try childrenOf(root, "many")).len);
    try expectCascPayload(arena, casc, large_payload);

    try std.testing.expectError(error.PathAlreadyExists, archives.create(io, arena, .mpq, mpq, casc_source));
    try std.testing.expectError(error.PathAlreadyExists, archives.create(io, arena, .casc, casc, mpq_source));
}

test "extract named files from MPQ and CASC archives" {
    var temp = std.testing.tmpDir(.{});
    defer temp.cleanup();
    var scratch = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer scratch.deinit();
    const arena = scratch.allocator();

    try temp.dir.createDirPath(io, "mpq/Shared");
    try temp.dir.createDirPath(io, "casc/shared");
    try temp.dir.writeFile(io, .{ .sub_path = "mpq/Shared/MPQ.txt", .data = "MPQ payload" });
    try temp.dir.writeFile(io, .{ .sub_path = "casc/shared/CASC.txt", .data = "CASC payload" });

    const base = try temp.dir.realPathFileAlloc(io, ".", arena);
    const mpq_source = try arena.print("{s}/mpq", .{base});
    const casc_source = try arena.print("{s}/casc", .{base});
    const mpq = try arena.printSentinel("{s}/bundle.mpq", .{base}, 0);
    const casc = try arena.printSentinel("{s}/storage", .{base}, 0);
    try archives.create(io, arena, .mpq, mpq, mpq_source);
    try archives.create(io, arena, .casc, casc, casc_source);

    const mpq_out = try arena.printSentinel("{s}/mpq.txt", .{base}, 0);
    try archives.extract(io, mpq, "Shared/MPQ.txt", mpq_out);
    try std.testing.expectEqualStrings("MPQ payload", try temp.dir.readFileAlloc(io, "mpq.txt", arena, .limited(64)));
    try std.testing.expectError(error.PathAlreadyExists, archives.extract(io, mpq, "Shared/MPQ.txt", mpq_out));

    const casc_out = try arena.printSentinel("{s}/casc.txt", .{base}, 0);
    try archives.extract(io, casc, "shared\\CASC.txt", casc_out);
    try std.testing.expectEqualStrings("CASC payload", try temp.dir.readFileAlloc(io, "casc.txt", arena, .limited(64)));
}

test "create and list through the CLI with stdout reserved for results" {
    var temp = std.testing.tmpDir(.{});
    defer temp.cleanup();
    var scratch = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer scratch.deinit();
    const arena = scratch.allocator();
    try temp.dir.createDirPath(io, "assets/sub");
    try temp.dir.writeFile(io, .{ .sub_path = "assets/sub/hello.txt", .data = "hello" });

    const base = try temp.dir.realPathFileAlloc(io, ".", arena);
    const source = try arena.print("{s}/assets", .{base});
    const storage = try arena.print("{s}/storage", .{base});
    const metadata = try arena.print("{s}/.build.info", .{storage});
    const created = try run(arena, &.{ exe, "create", "--format=casc", storage, source });
    try std.testing.expectEqualStrings("", created);

    const listed = try run(arena, &.{ exe, "list-files", "--depth=1", metadata });
    try std.testing.expect(std.mem.find(u8, listed, "\n  sub/\n") != null);
    try std.testing.expect(std.mem.find(u8, listed, "hello.txt") == null);
    try std.testing.expectEqualStrings("[]\n", try run(arena, &.{ exe, "list-files", "--json", "--depth=0", storage }));
}

test "WDBC pages resume across filtered gaps and return only selected cells" {
    var temp = std.testing.tmpDir(.{});
    defer temp.cleanup();
    var scratch = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer scratch.deinit();
    const a = scratch.allocator();
    const base = try temp.dir.realPathFileAlloc(io, ".", a);
    try temp.dir.createDirPath(io, "data/dbc");
    try writeSpell(temp.dir, "data/dbc/Spell.dbc", "\x00Tiny \"Roar\"\\Kit\x00", 1, 0xfffffffe);
    const file = try a.print("{s}/data/dbc/Spell.dbc", .{base});

    var page: std.Io.Writer.Allocating = .init(a);
    try dbc.run(io, a, &page.writer, base, .{ .table = "Spell", .search = "ROAR", .json = true });
    const default_page = (try std.json.parseFromSlice(struct {
        rows: []const struct { id: u32, name: []const u8, values: []const u32 },
        next_cursor: ?u32,
    }, a, page.written(), .{})).value;
    try std.testing.expectEqual(10, default_page.rows.len);
    try std.testing.expectEqual(10, default_page.next_cursor);
    try std.testing.expectEqualStrings("Tiny \"Roar\"\\Kit", default_page.rows[0].name);
    try std.testing.expectEqual(0, default_page.rows[0].values.len);
    try std.testing.expectEqualStrings(
        "{\"rows\":[{\"id\":100,\"name\":\"Tiny \\\"Roar\\\"\\\\Kit\",\"values\":[]}],\"next_cursor\":1}\n",
        try run(a, &.{ exe, "dbc-dump", file, "--regex", "^tiny .*roar.*kit$", "--limit=1", "--json" }),
    );

    const first = try run(a, &.{ exe, "dbc-dump", file, "--has-flag", "5:0x80080000", "--has-flag=12:16", "--limit=1", "--json" });
    try std.testing.expectEqualStrings("{\"rows\":[{\"id\":100,\"values\":[]}],\"next_cursor\":17}\n", first);
    try std.testing.expectEqualStrings("100\t6\n# next_cursor: 17\n", try run(a, &.{
        exe, "dbc-dump", file, "--has-flag=5:0x80080000", "--has-flag=12:16", "--limit=1", "-f", "71",
    }));
    const second = try run(a, &.{
        exe,  "dbc-dump",                     file,       "--has-flag=5:0x80080000", "--has-flag=12:16", "--limit=1",
        "-f", "71-72,80:i32,136:str,216:f32", "--cursor", "17",                      "--json",
    });
    const second_page = (try std.json.parseFromSlice(struct {
        rows: []const struct { id: u32, values: []std.json.Value },
        next_cursor: ?u32,
    }, a, second, .{})).value;
    try std.testing.expectEqual(null, second_page.next_cursor);
    try std.testing.expectEqual(1, second_page.rows.len);
    const row = second_page.rows[0];
    try std.testing.expectEqual(117, row.id);
    try std.testing.expectEqual(6, row.values[0].integer);
    try std.testing.expectEqual(0, row.values[1].integer);
    try std.testing.expectEqual(-2, row.values[2].integer);
    try std.testing.expectEqualStrings("Tiny \"Roar\"\\Kit", row.values[3].string);
    try std.testing.expectEqual(1.5, row.values[4].float);
    try std.testing.expectEqualStrings("{\"rows\":[],\"next_cursor\":null}\n", try run(a, &.{ exe, "dbc-dump", file, "--id=999", "--json" }));
    try expectCommandError(a, .{ exe, "dbc-dump", file, "--cursor=22" }, "CursorOutsideTable");
    try expectCommandError(a, .{ exe, "dbc-dump", file, "--has-flag=5:0" }, "ZeroFlagMask");
    try expectCommandError(a, .{ exe, "dbc-dump", file, "-f", "234" }, "FieldOutsideTable");
}

test "WDBC diff compares string contents and generated ZON can be queried without a binary" {
    var temp = std.testing.tmpDir(.{});
    defer temp.cleanup();
    var scratch = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer scratch.deinit();
    const a = scratch.allocator();
    const base = try temp.dir.realPathFileAlloc(io, ".", a);
    try writeSpell(temp.dir, "Spell.dbc", "\x00Tiny \"Roar\"\\Kit\x00", 1, 0xfffffffe);
    try writeSpell(temp.dir, "patched.dbc", "\x00extra\x00Tiny \"Roar\"\\Kit\x00", 7, 9);
    const file = try a.print("{s}/Spell.dbc", .{base});
    const patch = try a.print("{s}/patched.dbc", .{base});
    const overlay = try a.print("{s}/Spell.zon", .{base});
    const diff = try run(a, &.{ exe, "dbc-dump", file, "--id=100", "--diff", patch, "--json" });
    try std.testing.expectEqualStrings("[{\"field\":80,\"before\":4294967294,\"after\":9}]\n", diff);

    const zon = try run(a, &.{ exe, "dbc-dump", file, "--id=100", "--new-id=91999", "--zon-through=136" });
    try temp.dir.writeFile(io, .{ .sub_path = "Spell.zon", .data = try a.print(".{{\n{s}    .{{92000, \"other\"}},\n}}\n", .{zon}) });
    try std.testing.expectEqualStrings(
        "{\"rows\":[{\"id\":91999,\"values\":[4294967294,\"Tiny \\\"Roar\\\"\\\\Kit\",null]}],\"next_cursor\":1}\n",
        try run(a, &.{ exe, "dbc-dump", overlay, "--limit=1", "-f", "80,136,170", "--json" }),
    );
    try std.testing.expectEqualStrings(
        "{\"rows\":[{\"id\":92000,\"values\":[\"other\",null]}],\"next_cursor\":null}\n",
        try run(a, &.{ exe, "dbc-dump", overlay, "--cursor=1", "-f", "1,170", "--json" }),
    );
    try expectCommandError(a, .{ exe, "dbc-dump", file, "--id=999", "--zon-through=80" }, "NoMatchingId");
}

test "regex searches names without changing literal search or cursor behavior" {
    var temp = std.testing.tmpDir(.{});
    defer temp.cleanup();
    var scratch = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer scratch.deinit();
    const a = scratch.allocator();
    const base = try temp.dir.realPathFileAlloc(io, ".", a);
    try temp.dir.writeFile(io, .{ .sub_path = "Names.zon", .data =
        \\.{ .{10, "ROAR Rank 1"}, .{11, "Greater Roar 1"}, .{12, "Roar 2"}, .{13, "Roar 3"} }
    });
    const path = try a.print("{s}/Names.zon", .{base});
    const pattern = "^roar (rank )?[12]$";
    try std.testing.expectEqualStrings(
        "{\"rows\":[{\"id\":10,\"name\":\"ROAR Rank 1\",\"values\":[]}],\"next_cursor\":2}\n",
        try run(a, &.{ exe, "dbc-dump", path, "-n", "1", "--regex", pattern, "--limit=1", "--json" }),
    );
    try std.testing.expectEqualStrings(
        "{\"rows\":[{\"id\":12,\"name\":\"Roar 2\",\"values\":[]}],\"next_cursor\":null}\n",
        try run(a, &.{ exe, "dbc-dump", path, "-n", "1", "--regex", pattern, "--limit=1", "--cursor=2", "--json" }),
    );
    try std.testing.expectEqualStrings(
        "{\"rows\":[],\"next_cursor\":null}\n",
        try run(a, &.{ exe, "dbc-dump", path, "-n", "1", "--search", pattern, "--json" }),
    );
    try expectCommandError(a, .{ exe, "dbc-dump", path, "-n", "1", "--regex=[" }, "InvalidSearchRegex");
    try expectCommandError(a, .{ exe, "dbc-dump", path, "--regex", pattern }, "SearchRequiresNameField");
    try expectCommandError(a, .{ exe, "dbc-dump", path, "-n", "1", "--search=roar", "--regex", pattern }, "ConflictingSearchOptions");
}

fn writeSpell(dir: std.Io.Dir, path: []const u8, strings: []const u8, name_offset: u32, base_points: u32) !void {
    const width = 234;
    const count = 21;
    var bytes: [20 + count * width * 4]u8 = @splat(0);
    @memcpy(bytes[0..4], "WDBC");
    std.mem.writeInt(u32, bytes[4..8], count, .little);
    std.mem.writeInt(u32, bytes[8..12], width, .little);
    std.mem.writeInt(u32, bytes[12..16], width * 4, .little);
    std.mem.writeInt(u32, bytes[16..20], @intCast(strings.len), .little);
    for (0..count) |r| {
        const row = bytes[20 + r * width * 4 ..][0 .. width * 4];
        std.mem.writeInt(u32, row[0..4], @intCast(100 + r), .little);
        std.mem.writeInt(u32, row[5 * 4 ..][0..4], if (r == 0 or r >= 17) 0x80080004 else 0x80000000, .little);
        std.mem.writeInt(u32, row[12 * 4 ..][0..4], if (r == 0 or r == 17) 16 else 0, .little);
        std.mem.writeInt(u32, row[71 * 4 ..][0..4], 6, .little);
        std.mem.writeInt(u32, row[80 * 4 ..][0..4], base_points, .little);
        std.mem.writeInt(u32, row[136 * 4 ..][0..4], name_offset, .little);
        std.mem.writeInt(u32, row[216 * 4 ..][0..4], @bitCast(@as(f32, 1.5)), .little);
    }
    const file = try dir.createFile(io, path, .{});
    defer file.close(io);
    try file.writeStreamingAll(io, &bytes);
    try file.writeStreamingAll(io, strings);
}

fn expectCommandError(a: std.mem.Allocator, argv: anytype, message: []const u8) !void {
    const result = try std.process.run(a, io, .{ .argv = &argv });
    try std.testing.expect(result.term == .exited and result.term.exited != 0);
    try std.testing.expect(std.mem.find(u8, result.stderr, message) != null);
}

fn expectCascPayload(arena: std.mem.Allocator, path: [:0]const u8, payload: []const u8) !void {
    var storage: CascHandle = null;
    try std.testing.expect(CascOpenStorage(path, 0, &storage));
    defer _ = CascCloseStorage(storage);
    var file: CascHandle = null;
    const strict_data_check = 0x10;
    try std.testing.expect(CascOpenFile(storage, "large.bin", 0, strict_data_check, &file));
    defer _ = CascCloseFile(file);
    const bytes = try arena.alloc(u8, payload.len);
    var count: u32 = 0;
    try std.testing.expect(CascReadFile(file, bytes.ptr, @intCast(bytes.len), &count));
    try std.testing.expectEqual(payload.len, count);
    try std.testing.expectEqualSlices(u8, payload, bytes);
}

fn childrenOf(nodes: []const std.json.Value, name: []const u8) ![]const std.json.Value {
    for (nodes) |node| {
        if (std.mem.eql(u8, node.object.get("name").?.string, name)) {
            return (node.object.get("children") orelse return error.NotADirectory).array.items;
        }
    }
    return error.MissingDirectory;
}

fn run(arena: std.mem.Allocator, argv: []const []const u8) ![]const u8 {
    const result = try std.process.run(arena, io, .{ .argv = argv, .stdout_limit = .limited(64 * 1024) });
    if (result.term != .exited or result.term.exited != 0 or result.stderr.len != 0) {
        std.debug.print("{s} failed: {any}\n{s}\n", .{ argv[1], result.term, result.stderr });
        return error.CommandFailed;
    }
    return result.stdout;
}
