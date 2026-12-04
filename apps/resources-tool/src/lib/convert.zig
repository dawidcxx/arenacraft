const std = @import("std");
const m2 = @import("assets/m2/asset.zig");
const builds = @import("builds.zig");
const routes = @import("convert/routes.zig");
pub const Profile = builds.Profile;
pub const formats = routes.formats;

pub const Options = struct {
    path: []const u8,
    output: []const u8,
    model: ?[]const u8 = null,
    skin: ?[]const u8 = null,
    from: ?Profile = null,
    to: Profile,
    dry_run: bool = false,
};

pub fn run(io: std.Io, arena: std.mem.Allocator, out: *std.Io.Writer, opts: Options, json: bool) !void {
    const cwd = std.Io.Dir.cwd();
    const file_type = try m2.fileType(opts.path);
    const model_path = switch (file_type) {
        .m2 => if (opts.model == null) opts.path else return error.UnexpectedModelContext,
        .skin => if (opts.skin == null) opts.model else return error.UnexpectedSkinContext,
    };
    const source = if (model_path) |path|
        try m2.Model.parse(try cwd.readFileAlloc(io, path, arena, m2.file_limit))
    else
        null;
    const route = try routes.resolve(if (source) |model| model.layout else null, opts.from, opts.to);
    if (source) |model| {
        if (model.layout == .cata_mop and model.skinCount() > 1) return error.MultipleSkinProfilesUnsupported;
        if (model.layout == .cata_mop and file_type == .m2 and model.skinCount() != 0 and opts.skin == null)
            return error.MissingSkinContext;
        if (model.layout == .v264 and opts.skin != null) return error.UnexpectedSkinContext;
    }

    const skin_path = if (file_type == .skin) opts.path else opts.skin;
    const skin = if (skin_path) |path|
        try m2.Skin.parse(try cwd.readFileAlloc(io, path, arena, m2.file_limit), 0x30)
    else
        null;
    const converted = switch (file_type) {
        .m2 => try route.model(arena, source.?, skin),
        .skin => try route.skin(arena, skin.?),
    };
    const context = if (file_type == .m2) opts.skin else opts.model;

    const dir = try cwd.openDir(io, std.fs.path.dirname(opts.output) orelse ".", .{});
    defer dir.close(io);
    const name = std.fs.path.basename(opts.output);
    if (name.len == 0) return error.InvalidOutputPath;
    try checkAvailable(dir, io, name);
    if (!opts.dry_run) {
        var file = try dir.createFileAtomic(io, name, .{});
        defer file.deinit(io);
        try file.file.writeStreamingAll(io, converted);
        try file.link(io);
    }

    if (json) {
        try std.json.Stringify.value(.{
            .route = route.info,
            .source_version = if (source) |model| model.version else null,
            .input = opts.path,
            .context = context,
            .output = opts.output,
            .dry_run = opts.dry_run,
        }, .{ .emit_null_optional_fields = false }, out);
        try out.writeByte('\n');
    } else {
        if (source) |model| {
            try out.print("{s}: source model v{d} -> v{d} ({s})\n", .{ opts.path, model.version, route.info.target_version, route.info.target_build });
        } else {
            try out.print("{s}: {t} skin -> {s} skin\n", .{ opts.path, opts.from.?.expansion(), route.info.target_build });
        }
        try out.print("  {s} {s}\n", .{ if (opts.dry_run) "would write" else "wrote", opts.output });
        for (route.info.warnings) |warning| try out.print("  {s}\n", .{warning});
    }
}

fn checkAvailable(dir: std.Io.Dir, io: std.Io, path: []const u8) !void {
    if (dir.statFile(io, path, .{ .follow_symlinks = false })) |_| {
        return error.PathAlreadyExists;
    } else |err| switch (err) {
        error.FileNotFound => {},
        else => return err,
    }
}
