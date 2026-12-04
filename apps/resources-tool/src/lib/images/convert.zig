const std = @import("std");
const png = @import("png.zig");
const blp = @import("blp.zig");

pub const ToPngOptions = struct {
    input: []const u8,
    output: []const u8,
    mip: usize = 0,
    dry_run: bool = false,
};

pub const ToBlpOptions = struct {
    input: []const u8,
    output: []const u8,
    format: blp.Format = .blp2,
    mips: bool = true,
    dry_run: bool = false,
};

pub fn toPng(io: std.Io, arena: std.mem.Allocator, out: *std.Io.Writer, opts: ToPngOptions, json: bool) !void {
    const data = try readInput(io, arena, opts.input);
    const decoded = try blp.decode(arena, data, opts.mip);
    const encoded = try png.encode(arena, decoded.image);
    try writeOutput(io, opts.output, encoded, opts.dry_run);

    if (json) {
        try std.json.Stringify.value(.{
            .input = opts.input,
            .output = opts.output,
            .format = @tagName(decoded.info.format),
            .encoding = @tagName(decoded.info.encoding),
            .width = decoded.info.width,
            .height = decoded.info.height,
            .mip = decoded.info.mip,
            .mip_count = decoded.info.mip_count,
            .has_mips = decoded.info.has_mips,
            .alpha_depth = decoded.info.alpha_depth,
            .dry_run = opts.dry_run,
        }, .{}, out);
        try out.writeByte('\n');
    } else {
        try out.print("{s}: {t} {s} {d}x{d}, mip {d}/{d}\n", .{
            opts.input,
            decoded.info.format,
            @tagName(decoded.info.encoding),
            decoded.info.width,
            decoded.info.height,
            decoded.info.mip,
            decoded.info.mip_count,
        });
        try out.print("  {s} {s}\n", .{ if (opts.dry_run) "would write" else "wrote", opts.output });
    }
}

pub fn toBlp(io: std.Io, arena: std.mem.Allocator, out: *std.Io.Writer, opts: ToBlpOptions, json: bool) !void {
    const data = try readInput(io, arena, opts.input);
    const image = try png.decode(arena, data);
    const encoded = try blp.encode(arena, image, .{ .format = opts.format, .mips = opts.mips });
    try writeOutput(io, opts.output, encoded.bytes, opts.dry_run);

    if (json) {
        try std.json.Stringify.value(.{
            .input = opts.input,
            .output = opts.output,
            .format = @tagName(encoded.format),
            .encoding = "palette",
            .width = image.width,
            .height = image.height,
            .mip_count = encoded.mip_count,
            .alpha_depth = encoded.alpha_depth,
            .dry_run = opts.dry_run,
        }, .{}, out);
        try out.writeByte('\n');
    } else {
        try out.print("{s}: {d}x{d} -> {t} palette, {d} mip{s}, {s} alpha\n", .{
            opts.input,
            image.width,
            image.height,
            encoded.format,
            encoded.mip_count,
            if (encoded.mip_count == 1) "" else "s",
            if (encoded.alpha_depth == 0) "opaque" else "8-bit",
        });
        try out.print("  {s} {s}\n", .{ if (opts.dry_run) "would write" else "wrote", opts.output });
    }
}

fn readInput(io: std.Io, arena: std.mem.Allocator, path: []const u8) ![]const u8 {
    return std.Io.Dir.cwd().readFileAlloc(io, path, arena, .limited(std.math.maxInt(u32)));
}

fn writeOutput(io: std.Io, path: []const u8, bytes: []const u8, dry_run: bool) !void {
    const dir = try std.Io.Dir.cwd().openDir(io, std.fs.path.dirname(path) orelse ".", .{});
    defer dir.close(io);
    const name = std.fs.path.basename(path);
    if (name.len == 0) return error.InvalidOutputPath;
    if (dir.statFile(io, name, .{ .follow_symlinks = false })) |_| {
        return error.PathAlreadyExists;
    } else |err| switch (err) {
        error.FileNotFound => {},
        else => return err,
    }
    if (dry_run) return;
    var file = try dir.createFileAtomic(io, name, .{});
    defer file.deinit(io);
    try file.file.writeStreamingAll(io, bytes);
    try file.link(io);
}
