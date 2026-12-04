const std = @import("std");
const assets = @import("asset_tool");
const exe = @import("test_options").exe;
const io = std.testing.io;

const Image = assets.images.image.Image;
const png = assets.images.png;

test "PNG encoder and decoder round-trip RGBA pixels" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    var pixels = [_]u8{
        255, 0,   0,   255,
        0,   255, 0,   128,
        0,   0,   255, 0,
        255, 255, 255, 64,
    };
    const encoded = try png.encode(arena.allocator(), .{ .width = 2, .height = 2, .rgba = &pixels });
    const decoded = try png.decode(arena.allocator(), encoded);
    try std.testing.expectEqual(2, decoded.width);
    try std.testing.expectEqual(2, decoded.height);
    try std.testing.expectEqualSlices(u8, &pixels, decoded.rgba);
}

test "PNG decoder handles every scanline filter" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const raw = [_]u8{ 0, 10, 1, 20, 2, 10, 3, 25, 4, 10 };
    const file = try makePng(a, 1, 5, 8, 0, &raw, null, null);
    const decoded = try png.decode(a, file);
    for ([_]u8{ 10, 20, 30, 40, 50 }, 0..) |expected, i| {
        try std.testing.expectEqualSlices(u8, &.{ expected, expected, expected, 255 }, decoded.rgba[i * 4 ..][0..4]);
    }
}

test "PNG decoder handles packed palette and grayscale samples" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();

    const palette = [_]u8{ 255, 0, 0, 0, 255, 0 };
    const transparency = [_]u8{ 0, 255 };
    const palette_raw = [_]u8{ 0, 0x40 }; // indices 0,1,0,0 in the high nibble first
    const palette_png = try makePng(a, 4, 1, 1, 3, &palette_raw, &palette, &transparency);
    const palette_image = try png.decode(a, palette_png);
    const expected = [_]u8{
        255, 0,   0, 0,
        0,   255, 0, 255,
        255, 0,   0, 0,
        255, 0,   0, 0,
    };
    try std.testing.expectEqualSlices(u8, &expected, palette_image.rgba);

    const gray_raw = [_]u8{ 0, 0x0f };
    const gray_png = try makePng(a, 2, 1, 4, 0, &gray_raw, null, null);
    const gray_image = try png.decode(a, gray_png);
    try std.testing.expectEqualSlices(u8, &.{ 0, 0, 0, 255, 255, 255, 255, 255 }, gray_image.rgba);
}

test "CLI converts PNG to BLP and back without losing mip 0" {
    var temp = std.testing.tmpDir(.{});
    defer temp.cleanup();
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();

    var pixels: [4 * 4 * 4]u8 = undefined;
    const colors = [_][4]u8{
        .{ 0, 0, 0, 255 },
        .{ 255, 255, 255, 255 },
        .{ 255, 0, 0, 255 },
        .{ 0, 0, 0, 0 },
    };
    for (0..16) |i| @memcpy(pixels[i * 4 ..][0..4], &colors[i % colors.len]);
    const encoded = try png.encode(a, .{ .width = 4, .height = 4, .rgba = &pixels });
    try temp.dir.writeFile(io, .{ .sub_path = "input.png", .data = encoded });

    const base = try temp.dir.realPathFileAlloc(io, ".", a);
    const input = try std.fs.path.join(a, &.{ base, "input.png" });
    const blp_path = try std.fs.path.join(a, &.{ base, "output.blp" });
    const png_path = try std.fs.path.join(a, &.{ base, "output.png" });

    const created = try run(a, &.{ exe, "png-to-blp", input, "-o", blp_path, "--json" });
    const created_json = (try std.json.parseFromSlice(std.json.Value, a, created, .{})).value;
    try std.testing.expectEqualStrings("blp2", created_json.object.get("format").?.string);
    try std.testing.expectEqual(3, created_json.object.get("mip_count").?.integer);
    try std.testing.expectEqual(8, created_json.object.get("alpha_depth").?.integer);

    const restored = try run(a, &.{ exe, "blp-to-png", blp_path, "-o", png_path, "--json" });
    const restored_json = (try std.json.parseFromSlice(std.json.Value, a, restored, .{})).value;
    try std.testing.expectEqualStrings("blp2", restored_json.object.get("format").?.string);
    try std.testing.expectEqual(4, restored_json.object.get("width").?.integer);
    const decoded = try png.decode(a, try temp.dir.readFileAlloc(io, "output.png", a, .limited(4096)));
    try std.testing.expectEqualSlices(u8, &pixels, decoded.rgba);

    const mip_path = try std.fs.path.join(a, &.{ base, "mip1.png" });
    const mip = try run(a, &.{ exe, "blp-to-png", blp_path, "--mip", "1", "-o", mip_path, "--json" });
    const mip_json = (try std.json.parseFromSlice(std.json.Value, a, mip, .{})).value;
    try std.testing.expectEqual(2, mip_json.object.get("width").?.integer);
    try std.testing.expectEqual(2, mip_json.object.get("height").?.integer);

    const dry_path = try std.fs.path.join(a, &.{ base, "dry.blp" });
    const dry = try run(a, &.{ exe, "png-to-blp", input, "-o", dry_path, "--dry-run", "--json" });
    const dry_json = (try std.json.parseFromSlice(std.json.Value, a, dry, .{})).value;
    try std.testing.expect(dry_json.object.get("dry_run").?.bool);
    try std.testing.expectError(error.FileNotFound, temp.dir.statFile(io, "dry.blp", .{}));

    try expectFailure(a, &.{ exe, "png-to-blp", input, "-o", blp_path }, "PathAlreadyExists");

    const blp1_path = try std.fs.path.join(a, &.{ base, "output1.blp" });
    _ = try run(a, &.{ exe, "png-to-blp", input, "--format=blp1", "--no-mips", "-o", blp1_path, "--json" });
    const blp1_png = try std.fs.path.join(a, &.{ base, "output1.png" });
    const blp1_doc = try run(a, &.{ exe, "blp-to-png", blp1_path, "-o", blp1_png, "--json" });
    const blp1_json = (try std.json.parseFromSlice(std.json.Value, a, blp1_doc, .{})).value;
    try std.testing.expectEqualStrings("blp1", blp1_json.object.get("format").?.string);
    try std.testing.expectEqual(1, blp1_json.object.get("mip_count").?.integer);
}

fn makePng(
    a: std.mem.Allocator,
    width: u32,
    height: u32,
    bit_depth: u8,
    color_type: u8,
    raw: []const u8,
    palette: ?[]const u8,
    transparency: ?[]const u8,
) ![]u8 {
    const signature = "\x89PNG\r\n\x1a\n";
    var out: std.ArrayList(u8) = .empty;
    try out.appendSlice(a, signature);
    var ihdr: [13]u8 = undefined;
    std.mem.writeInt(u32, ihdr[0..4], width, .big);
    std.mem.writeInt(u32, ihdr[4..8], height, .big);
    ihdr[8] = bit_depth;
    ihdr[9] = color_type;
    ihdr[10] = 0;
    ihdr[11] = 0;
    ihdr[12] = 0;
    try appendChunk(a, &out, "IHDR", &ihdr);
    if (palette) |bytes| try appendChunk(a, &out, "PLTE", bytes);
    if (transparency) |bytes| try appendChunk(a, &out, "tRNS", bytes);
    try appendChunk(a, &out, "IDAT", try deflate(a, raw));
    try appendChunk(a, &out, "IEND", &.{});
    return out.toOwnedSlice(a);
}

fn appendChunk(a: std.mem.Allocator, out: *std.ArrayList(u8), kind: *const [4]u8, payload: []const u8) !void {
    var header: [8]u8 = undefined;
    std.mem.writeInt(u32, header[0..4], @intCast(payload.len), .big);
    @memcpy(header[4..8], kind);
    try out.appendSlice(a, &header);
    try out.appendSlice(a, payload);
    var crc = std.hash.Crc32.init();
    crc.update(kind);
    crc.update(payload);
    var footer: [4]u8 = undefined;
    std.mem.writeInt(u32, &footer, crc.final(), .big);
    try out.appendSlice(a, &footer);
}

fn deflate(a: std.mem.Allocator, raw: []const u8) ![]u8 {
    var compressed: std.Io.Writer.Allocating = try .initCapacity(a, 64 * 1024);
    var window: [std.compress.flate.max_window_len * 2]u8 = undefined;
    var compressor = try std.compress.flate.Compress.init(&compressed.writer, &window, .zlib, .default);
    try compressor.writer.writeAll(raw);
    try compressor.finish();
    return compressed.toOwnedSlice();
}

fn run(a: std.mem.Allocator, argv: []const []const u8) ![]const u8 {
    const result = try std.process.run(a, io, .{ .argv = argv, .stdout_limit = .limited(64 * 1024) });
    if (result.term != .exited or result.term.exited != 0 or result.stderr.len != 0) {
        std.debug.print("{s} failed: {any}\n{s}\n", .{ argv[1], result.term, result.stderr });
        return error.CommandFailed;
    }
    return result.stdout;
}

fn expectFailure(a: std.mem.Allocator, argv: []const []const u8, message: []const u8) !void {
    const result = try std.process.run(a, io, .{ .argv = argv });
    try std.testing.expect(result.term == .exited and result.term.exited != 0);
    try std.testing.expect(std.mem.find(u8, result.stderr, message) != null);
}
