const std = @import("std");
const exe = @import("test_options").exe;
const io = std.testing.io;

const header = 0x130;
const particle = 492;
const tail = "untouched data";
const texture_path = "Spells\\Fixture.blp";

test "inspect and convert a generated MoP model with particles and a geometry skin" {
    var temp = std.testing.tmpDir(.{});
    defer temp.cleanup();
    var scratch = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer scratch.deinit();
    const a = scratch.allocator();
    const base = try temp.dir.realPathFileAlloc(io, ".", a);
    const input = try std.fs.path.join(a, &.{ base, "Fixture.M2" });
    const skin_input = try std.fs.path.join(a, &.{ base, "fixture_lod00_00.SKIN" });
    const output = try std.fs.path.join(a, &.{ base, "out" });
    const model_output = try std.fs.path.join(a, &.{ output, "Fixture.M2" });
    const skin_output = try std.fs.path.join(a, &.{ output, "Fixture00.skin" });
    try temp.dir.createDir(io, "out", .default_dir);

    var model = geometryModel();
    var skin = geometrySkin();
    try temp.dir.writeFile(io, .{ .sub_path = "Fixture.M2", .data = &model });
    try temp.dir.writeFile(io, .{ .sub_path = "fixture_lod00_00.SKIN", .data = &skin });

    const summary = try run(a, &.{ exe, "inspect", input, "--json" }, 0);
    try std.testing.expectEqual(272, summary.object.get("version").?.integer);
    try std.testing.expectEqual(1, summary.object.get("skin_profiles").?.integer);
    const textures = try run(a, &.{ exe, "inspect", input, "--section=textures", "--json" }, 0);
    try std.testing.expectEqualStrings(texture_path, (try row(textures)).object.get("path").?.string);
    const page = try run(a, &.{ exe, "inspect", input, "--section", "particles", "--limit=1", "--json" }, 0);
    try std.testing.expectEqual(99, (try row(page)).object.get("id").?.integer);
    try std.testing.expectEqual(7, (try row(page)).object.get("emitter_type").?.integer);
    try std.testing.expectEqual(1, page.object.get("next_cursor").?.integer);
    const resumed = try run(a, &.{ exe, "inspect", input, "--section=particles", "--cursor", "1", "--json" }, 0);
    try std.testing.expectEqual(100, (try row(resumed)).object.get("id").?.integer);
    try std.testing.expect(resumed.object.get("next_cursor").? == .null);

    try expectFailure(a, &.{ exe, "convert", input, "--to=wotlk", "--output", model_output, "--json" }, "MissingSkinContext");
    const dry = try run(a, &.{ exe, "convert", input, "--skin", skin_input, "--from=mop", "--to=wotlk", "--output", model_output, "--dry-run", "--json" }, 0);
    try std.testing.expectEqualStrings(model_output, dry.object.get("output").?.string);
    try std.testing.expectError(error.FileNotFound, temp.dir.statFile(io, "out/Fixture.M2", .{}));
    try std.testing.expectError(error.FileNotFound, temp.dir.statFile(io, "out/Fixture00.skin", .{}));
    _ = try run(a, &.{ exe, "convert", input, "--skin", skin_input, "--from", "5.4.8.18414", "--to", "12340", "--output", model_output, "--json" }, 0);
    try std.testing.expectError(error.FileNotFound, temp.dir.statFile(io, "out/Fixture00.skin", .{}));
    try expectFailure(a, &.{ exe, "convert", skin_input, "--to=wotlk", "--output", skin_output, "--json" }, "MissingSkinSourceBuild");
    try temp.dir.deleteFile(io, "Fixture.M2");
    const standalone = try run(a, &.{ exe, "convert", "--from", "mop", "--to", "wotlk", skin_input, "-o", skin_output, "--json" }, 0);
    try std.testing.expectEqualStrings(skin_output, standalone.object.get("output").?.string);
    try std.testing.expect(standalone.object.get("source_version") == null);

    const out_model = try temp.dir.readFileAlloc(io, "out/Fixture.M2", a, .limited(2048));
    try std.testing.expectEqual(264, read(u32, out_model, 4));
    try std.testing.expectEqual(0x1f, read(u32, out_model, 0x10));
    try std.testing.expectEqual(99, read(u32, out_model, header));
    try std.testing.expectEqual(4, out_model[header + 0x28]);
    try std.testing.expectEqual(0x1d, read(u16, out_model, header + 0x16));
    try std.testing.expectEqual(100, read(u32, out_model, header + 476));
    try std.testing.expectEqualSlices(u8, &(@as([32]u8, @splat(0))), out_model[header + 952 ..][0..32]);
    try std.testing.expectEqualSlices(u8, model[header + 2 * particle ..], out_model[header + 2 * particle ..][0 .. model.len - header - 2 * particle]);
    try std.testing.expectEqual(2, read(u32, out_model, 0x88));
    try std.testing.expectEqual(model.len, read(u32, out_model, 0x8c));
    try std.testing.expectEqual(-1, read(i16, out_model, model.len));
    try std.testing.expectEqual(0, read(i16, out_model, model.len + 2));

    const out_skin = try temp.dir.readFileAlloc(io, "out/Fixture00.skin", a, .limited(2048));
    try std.testing.expectEqual(0x30, read(u32, out_skin, 8));
    try std.testing.expectEqual(53, read(u32, out_skin, 0x2c));
    const sub = read(u32, out_skin, 0x20);
    try std.testing.expectEqual(1, read(u16, out_skin, sub + 0x10));
    const batch = read(u32, out_skin, 0x28);
    try std.testing.expectEqual(0, batch % 16);
    try std.testing.expectEqual(0x10, out_skin[batch]);
    try std.testing.expectEqual(0, read(u16, out_skin, batch + 2));
    try std.testing.expectEqual(1, read(u16, out_skin, batch + 0x0e));
    try std.testing.expectEqual(0, read(u16, out_skin, batch + 0x12));
    try std.testing.expectEqual(1, read(u16, out_skin, batch + 0x18 + 0x12));

    const inspected = try run(a, &.{ exe, "inspect", model_output, "--section=particles", "--limit=1", "--json" }, 0);
    try std.testing.expectEqual(4, (try row(inspected)).object.get("emitter_type").?.integer);
}

test "Cata flags select the particle stride and empty skins become Wrath skins" {
    var temp = std.testing.tmpDir(.{});
    defer temp.cleanup();
    var scratch = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer scratch.deinit();
    const a = scratch.allocator();
    try temp.dir.createDir(io, "out", .default_dir);
    const base = try temp.dir.realPathFileAlloc(io, ".", a);
    const output = try std.fs.path.join(a, &.{ base, "out" });
    const input = try std.fs.path.join(a, &.{ base, "empty.m2" });
    const skin_input = try std.fs.path.join(a, &.{ base, "empty00.skin" });
    const model_output = try std.fs.path.join(a, &.{ output, "empty.m2" });
    const skin_output = try std.fs.path.join(a, &.{ output, "empty00.skin" });
    const skin: [64]u8 = "SKIN".* ++ @as([60]u8, @splat(0));
    try temp.dir.writeFile(io, .{ .sub_path = "empty00.skin", .data = &skin });

    for ([_]usize{ 476, 492 }) |stride| {
        var model: [header + 492]u8 = @splat(0);
        @memcpy(model[0..4], "MD20");
        put(u32, &model, 4, 271);
        put(u32, &model, 0x10, if (stride == 492) 0x200 else 0);
        put(u32, &model, 0x128, 1);
        put(u32, &model, 0x12c, header);
        model[header + 0x28] = 5;
        model[header + stride - 1] = 0xab;
        try temp.dir.writeFile(io, .{ .sub_path = "empty.m2", .data = model[0 .. header + stride] });
        _ = try run(a, &.{ exe, "convert", "--from", "cata", "--to", "wotlk", "--output", model_output, input, "--json" }, 0);
        const out = try temp.dir.readFileAlloc(io, "out/empty.m2", a, .limited(2048));
        try std.testing.expectEqual(4, out[header + 0x28]);
        try std.testing.expectEqual(@as(u8, if (stride == 476) 0xab else 0), out[out.len - 1]);
        try std.testing.expectError(error.FileNotFound, temp.dir.statFile(io, "out/empty00.skin", .{}));
        _ = try run(a, &.{ exe, "convert", skin_input, "--model", input, "--to=wotlk", "--output", skin_output, "--json" }, 0);
        const out_skin = try temp.dir.readFileAlloc(io, "out/empty00.skin", a, .limited(2048));
        try std.testing.expectEqual(0x30, out_skin.len);
        try std.testing.expectEqual(21, read(u32, out_skin, 0x2c));
        try temp.dir.deleteFile(io, "out/empty.m2");
        try temp.dir.deleteFile(io, "out/empty00.skin");
    }

    var wrath: [header]u8 = @splat(0);
    @memcpy(wrath[0..4], "MD20");
    put(u32, &wrath, 4, 264);
    try temp.dir.writeFile(io, .{ .sub_path = "empty.m2", .data = &wrath });
    _ = try run(a, &.{ exe, "convert", "--to=wotlk", "--output", model_output, input, "--json" }, 0);
    _ = try run(a, &.{ exe, "convert", skin_input, "--from=12340", "--to=wotlk", "--output", skin_output, "--json" }, 0);
    try std.testing.expectEqualSlices(u8, &wrath, try temp.dir.readFileAlloc(io, "out/empty.m2", a, .limited(2048)));
    try std.testing.expectEqualSlices(u8, &skin, try temp.dir.readFileAlloc(io, "out/empty00.skin", a, .limited(2048)));
}

test "formats advertises the same routes that convert enforces and failures leave no partial output" {
    var temp = std.testing.tmpDir(.{});
    defer temp.cleanup();
    var scratch = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer scratch.deinit();
    const a = scratch.allocator();
    const base = try temp.dir.realPathFileAlloc(io, ".", a);
    const output = try std.fs.path.join(a, &.{ base, "out" });
    const input = try std.fs.path.join(a, &.{ base, "model.m2" });
    const skin_input = try std.fs.path.join(a, &.{ base, "model00.skin" });
    const model_output = try std.fs.path.join(a, &.{ output, "model.m2" });
    const skin_output = try std.fs.path.join(a, &.{ output, "model00.skin" });
    try temp.dir.createDir(io, "out", .default_dir);
    const routes = try run(a, &.{ exe, "formats", "--type=m2", "--to=wotlk", "--json" }, 0);
    try std.testing.expectEqual(2, routes.object.get("routes").?.array.items.len);
    const none = try run(a, &.{ exe, "formats", "--to=mop", "--json" }, 0);
    try std.testing.expectEqual(0, none.object.get("routes").?.array.items.len);

    const args = &.{ exe, "convert", "--to=wotlk", "--output", model_output, input, "--skin", skin_input, "--json" };
    var model = geometryModel();
    var skin = geometrySkin();
    try temp.dir.writeFile(io, .{ .sub_path = "model.m2", .data = &model });
    try temp.dir.writeFile(io, .{ .sub_path = "model00.skin", .data = &skin });
    const mismatch = try run(a, &(args.* ++ [_][]const u8{"--from=wotlk"}), 1);
    try std.testing.expectEqualStrings("SourceBuildLayoutMismatch", mismatch.object.get("error").?.string);
    put(u32, &model, 0x44, 2);
    try temp.dir.writeFile(io, .{ .sub_path = "model.m2", .data = &model });
    try expectFailure(a, args, "MultipleSkinProfilesUnsupported");
    put(u32, &model, 0x44, 1);
    try temp.dir.writeFile(io, .{ .sub_path = "model.m2", .data = &model });

    const batch = read(u32, &skin, 0x28);
    put(u16, &skin, batch + 2, 0x8000);
    try temp.dir.writeFile(io, .{ .sub_path = "model00.skin", .data = &skin });
    try expectFailure(a, args, "UnsupportedSkinShader");
    put(u16, &skin, batch + 2, 0x4011);
    try temp.dir.writeFile(io, .{ .sub_path = "model00.skin", .data = &skin });
    try expectFailure(a, args, "UnsupportedSkinMaterialOverride");
    try std.testing.expectError(error.FileNotFound, temp.dir.statFile(io, "out/model.m2", .{}));
    try std.testing.expectError(error.FileNotFound, temp.dir.statFile(io, "out/model00.skin", .{}));

    skin = geometrySkin();
    try temp.dir.writeFile(io, .{ .sub_path = "model00.skin", .data = &skin });
    try temp.dir.writeFile(io, .{ .sub_path = "out/model00.skin", .data = "existing" });
    try expectFailure(a, &.{ exe, "convert", "--to=wotlk", "--output", skin_output, skin_input, "--model", input, "--json" }, "PathAlreadyExists");
    try std.testing.expectError(error.FileNotFound, temp.dir.statFile(io, "out/model.m2", .{}));
    try std.testing.expectEqualStrings("existing", try temp.dir.readFileAlloc(io, "out/model00.skin", a, .limited(64)));

    try temp.dir.writeFile(io, .{ .sub_path = "model.m2", .data = "MD21" });
    try expectFailure(a, args, "UnsupportedChunkedM2");
    put(u32, &model, 0x12c, model.len - 1);
    try temp.dir.writeFile(io, .{ .sub_path = "model.m2", .data = &model });
    try expectFailure(a, args, "ArrayOutOfBounds");
}

test "deps lists legacy paths without opening companions and can force a parser" {
    var temp = std.testing.tmpDir(.{});
    defer temp.cleanup();
    var scratch = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer scratch.deinit();
    const a = scratch.allocator();
    const base = try temp.dir.realPathFileAlloc(io, ".", a);
    const input = try std.fs.path.join(a, &.{ base, "Legacy.m2" });
    const original = geometryModel();
    var model = original ++ @as([3 * 64]u8, @splat(0));
    put(u32, &model, 0x1c, 3);
    put(u32, &model, 0x20, original.len);
    put(u16, &model, original.len, 66);
    put(u16, &model, original.len + 2, 1);
    put(u32, &model, original.len + 64 + 12, 0x20);
    put(u32, &model, original.len + 128 + 12, 0x40);
    try temp.dir.writeFile(io, .{ .sub_path = "Legacy.m2", .data = &model });

    const inferred = try run(a, &.{ exe, "deps", input, "--json" }, 0);
    try std.testing.expectEqualStrings("mop", inferred.object.get("parser").?.string);
    const deps = inferred.object.get("dependencies").?.array.items;
    try std.testing.expectEqual(4, deps.len);
    try expectPath(deps[0], "skin", "inferred_path", "Legacy00.skin");
    try expectPath(deps[1], "texture", "stored_path", texture_path);
    try expectPath(deps[2], "animation", "inferred_path", "Legacy0066-01.anim");
    try expectPath(deps[3], "physics", "inferred_path", "Legacy.phys");

    const forced = try run(a, &.{ exe, "deps", "-e", "cata", input, "--json" }, 0);
    try std.testing.expectEqualStrings("cata", forced.object.get("parser").?.string);
    try std.testing.expectEqual(3, forced.object.get("dependencies").?.array.items.len);
    try expectFailure(a, &.{ exe, "deps", "--expansion=wotlk", input, "--json" }, "ExpansionLayoutMismatch");
}

test "deps falls back to Legion chunk parsing and rejects corrupt data cleanly" {
    var temp = std.testing.tmpDir(.{});
    defer temp.cleanup();
    var scratch = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer scratch.deinit();
    const a = scratch.allocator();
    const base = try temp.dir.realPathFileAlloc(io, ".", a);
    const input = try std.fs.path.join(a, &.{ base, "Chunked.m2" });
    var model = geometryModel();
    put(u32, &model, 4, 274);
    var file: std.ArrayList(u8) = .empty;
    try chunk(a, &file, "SFID", "\x2a\x00\x00\x00");
    try chunk(a, &file, "SKIP", "unknown chunk");
    try chunk(a, &file, "MD21", &model);
    try chunk(a, &file, "TXID", "\x2b\x00\x00\x00");
    try chunk(a, &file, "AFID", "\x42\x00\x01\x00\x2c\x00\x00\x00");
    try chunk(a, &file, "PFID", "\x00\x00\x00\x00");
    try chunk(a, &file, "SKID", "\x2d\x00\x00\x00");
    try temp.dir.writeFile(io, .{ .sub_path = "Chunked.m2", .data = file.items });
    const args = &.{ exe, "deps", input, "--json" };
    const result = try run(a, args, 0);
    try std.testing.expectEqualStrings("legion", result.object.get("parser").?.string);
    try std.testing.expectEqualStrings("MD21", result.object.get("magic").?.string);
    const dependencies = result.object.get("dependencies").?.array.items;
    try std.testing.expectEqual(4, dependencies.len);
    for (dependencies, [_][]const u8{ "skin", "texture", "animation", "skeleton" }, 42..) |dep, kind, id| {
        try std.testing.expectEqualStrings(kind, dep.object.get("kind").?.string);
        try std.testing.expectEqualStrings("file_id", dep.object.get("source").?.string);
        try std.testing.expectEqual(@as(i64, @intCast(id)), dep.object.get("file_id").?.integer);
    }

    try temp.dir.writeFile(io, .{ .sub_path = "Chunked.m2", .data = file.items[0 .. file.items.len - 1] });
    try expectFailure(a, args, "TruncatedM2Chunk");
    try temp.dir.writeFile(io, .{ .sub_path = "Chunked.m2", .data = "NOPE\x00\x00\x00\x00" });
    try expectFailure(a, args, "MissingMd21Chunk");
}

fn expectPath(dep: std.json.Value, kind: []const u8, source: []const u8, path: []const u8) !void {
    try std.testing.expectEqualStrings(kind, dep.object.get("kind").?.string);
    try std.testing.expectEqualStrings(source, dep.object.get("source").?.string);
    try std.testing.expectEqualStrings(path, dep.object.get("path").?.string);
}

fn chunk(a: std.mem.Allocator, file: *std.ArrayList(u8), name: *const [4]u8, bytes: []const u8) !void {
    var size: [4]u8 = undefined;
    put(u32, &size, 0, @intCast(bytes.len));
    try file.appendSlice(a, name);
    try file.appendSlice(a, &size);
    try file.appendSlice(a, bytes);
}

fn geometryModel() [header + 2 * particle + tail.len + 16 + texture_path.len + 1]u8 {
    var data: [header + 2 * particle + tail.len + 16 + texture_path.len + 1]u8 = @splat(0);
    @memcpy(data[0..4], "MD20");
    put(u32, &data, 4, 272);
    put(u32, &data, 0x10, 0xff);
    put(u32, &data, 0x44, 1);
    put(u32, &data, 0x128, 2);
    put(u32, &data, 0x12c, header);
    put(u32, &data, header, 99);
    put(u32, &data, header + 4, 0x10000000);
    put(u16, &data, header + 0x16, 0xfffd);
    data[header + 0x28] = 7;
    @memset(data[header + 476 ..][0..16], 0xac);
    put(u32, &data, header + particle, 100);
    @memset(data[header + particle + 476 ..][0..16], 0xad);
    const end = header + 2 * particle;
    @memcpy(data[end..][0..tail.len], tail);
    const texture = end + tail.len;
    put(u32, &data, 0x50, 1);
    put(u32, &data, 0x54, texture);
    put(u32, &data, texture + 8, texture_path.len + 1);
    put(u32, &data, texture + 12, texture + 16);
    @memcpy(data[texture + 16 ..][0..texture_path.len], texture_path);
    return data;
}

fn geometrySkin() [0xd0]u8 {
    var data: [0xd0]u8 = @splat(0);
    @memcpy(data[0..4], "SKIN");
    for ([_]u32{ 3, 3, 3, 1, 2 }, [_]u32{ 0x40, 0x46, 0x4c, 0x58, 0x88 }, 0..) |count, offset, i| {
        put(u32, &data, 4 + 8 * i, count);
        put(u32, &data, 8 + 8 * i, offset);
    }
    put(u16, &data, 0x46 + 2, 1);
    put(u16, &data, 0x46 + 4, 2);
    put(u16, &data, 0x58 + 6, 3);
    put(u16, &data, 0x58 + 0x0a, 3);
    put(u16, &data, 0x58 + 0x0c, 22);
    data[0x88] = 0xff;
    put(u16, &data, 0x88 + 2, 0x80);
    put(u16, &data, 0x88 + 0x0e, 2);
    return data;
}

fn row(doc: std.json.Value) !std.json.Value {
    const rows = doc.object.get("rows").?.array.items;
    try std.testing.expectEqual(1, rows.len);
    return rows[0];
}

fn run(arena: std.mem.Allocator, args: []const []const u8, code: u32) !std.json.Value {
    const result = try std.process.run(arena, io, .{ .argv = args, .stdout_limit = .limited(8192) });
    if (result.term != .exited or result.term.exited != code) {
        std.debug.print("Exit: {any}\nstdout: {s}\nstderr: {s}\n", .{ result.term, result.stdout, result.stderr });
        return error.UnexpectedExit;
    }
    return (try std.json.parseFromSlice(std.json.Value, arena, result.stdout, .{})).value;
}

fn expectFailure(arena: std.mem.Allocator, args: []const []const u8, name: []const u8) !void {
    const failure = try run(arena, args, 1);
    try std.testing.expectEqualStrings(name, failure.object.get("error").?.string);
}

fn read(comptime T: type, data: []const u8, offset: usize) T {
    return std.mem.readInt(T, data[offset..][0..@sizeOf(T)], .little);
}

fn put(comptime T: type, data: []u8, offset: usize, value: T) void {
    std.mem.writeInt(T, data[offset..][0..@sizeOf(T)], value, .little);
}
