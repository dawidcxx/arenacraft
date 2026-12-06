const std = @import("std");
const write_casc = @import("write_casc.zig");

pub const Tree = @import("tree").Tree;
pub const Format = enum { mpq, casc };

const VisitName = *const fn (*Collector, [*:0]const u8) callconv(.c) bool;
extern fn list_mpq([*:0]const u8, VisitName, *Collector) u32;
extern fn list_casc([*:0]const u8, ?[*:0]const u8, VisitName, *Collector) u32;
extern fn extract_mpq([*:0]const u8, [*:0]const u8, [*:0]const u8) u32;
extern fn extract_casc([*:0]const u8, [*:0]const u8, [*:0]const u8) u32;
extern fn create_mpq([*:0]const u8, [*]const [*:0]const u8, [*]const [*:0]const u8, usize) u32;

const Collector = struct {
    tree: *Tree,
    failure: ?std.mem.Allocator.Error = null,

    fn visit(ctx: *Collector, name: [*:0]const u8) callconv(.c) bool {
        ctx.tree.add(std.mem.span(name)) catch |err| {
            ctx.failure = err;
            return false;
        };
        return true;
    }
};

pub fn addToTree(io: std.Io, path: [:0]const u8, listfile: ?[:0]const u8, tree: *Tree) !void {
    const stat = try std.Io.Dir.cwd().statFile(io, path, .{});
    const name = std.fs.path.basename(path);
    const casc = stat.kind == .directory or std.ascii.eqlIgnoreCase(name, ".build.info") or
        std.ascii.eqlIgnoreCase(name, ".build.db");
    if (!casc and stat.kind != .file) return error.ExpectedMpqFileOrCascDirectory;
    var collector: Collector = .{ .tree = tree };
    const code = if (casc)
        list_casc(path.ptr, if (listfile) |lf| lf.ptr else null, Collector.visit, &collector)
    else
        list_mpq(path.ptr, Collector.visit, &collector);
    if (collector.failure) |err| return err;
    if (code != 0) {
        std.log.err("{s}: {s} error {d}", .{ path, if (casc) "CascLib" else "StormLib", code });
        return error.ArchiveReadFailed;
    }
}

pub fn extract(io: std.Io, path: [:0]const u8, internal_path: [:0]const u8, output: [:0]const u8) !void {
    const stat = try std.Io.Dir.cwd().statFile(io, path, .{});
    const name = std.fs.path.basename(path);
    const casc = stat.kind == .directory or std.ascii.eqlIgnoreCase(name, ".build.info") or
        std.ascii.eqlIgnoreCase(name, ".build.db");
    if (!casc and stat.kind != .file) return error.ExpectedMpqFileOrCascDirectory;
    if (std.Io.Dir.cwd().statFile(io, output, .{ .follow_symlinks = false })) |_| {
        return error.PathAlreadyExists;
    } else |err| switch (err) {
        error.FileNotFound => {},
        else => return err,
    }
    const code = if (casc)
        extract_casc(path.ptr, internal_path.ptr, output.ptr)
    else
        extract_mpq(path.ptr, internal_path.ptr, output.ptr);
    if (code != 0) {
        std.Io.Dir.cwd().deleteFile(io, output) catch {};
        std.log.err("{s}: {s} error {d} while extracting '{s}'", .{
            path,
            if (casc) "CascLib" else "StormLib",
            code,
            internal_path,
        });
        return error.ArchiveReadFailed;
    }
}

pub fn create(io: std.Io, allocator: std.mem.Allocator, format: Format, output: []const u8, source_path: []const u8) !void {
    var scratch = std.heap.ArenaAllocator.init(allocator);
    defer scratch.deinit();
    const arena = scratch.allocator();
    const cwd = std.Io.Dir.cwd();
    const source = try cwd.openDir(io, source_path, .{ .iterate = true });
    defer source.close(io);
    const files = try collectFiles(io, arena, source);

    const basename = std.fs.path.basename(output);
    if (basename.len == 0 or std.mem.eql(u8, basename, ".") or std.mem.eql(u8, basename, ".."))
        return error.InvalidOutputPath;
    const parent = try cwd.openDir(io, std.fs.path.dirname(output) orelse ".", .{});
    defer parent.close(io);
    if (parent.statFile(io, basename, .{ .follow_symlinks = false })) |_| {
        return error.PathAlreadyExists;
    } else |err| switch (err) {
        error.FileNotFound => {},
        else => return err,
    }
    var nonce: [12]u8 = undefined;
    try io.randomSecure(&nonce);
    var name_buffer: [".resources-tool-".len + nonce.len * 2]u8 = undefined;
    const staging_name = try std.fmt.bufPrint(&name_buffer, ".resources-tool-{s}", .{std.fmt.bytesToHex(nonce, .lower)});
    try parent.createDir(io, staging_name, .default_dir);
    defer parent.deleteTree(io, staging_name) catch |err|
        std.log.warn("could not remove staging directory {s}: {t}", .{ staging_name, err });
    const staging = try parent.openDir(io, staging_name, .{});
    defer staging.close(io);

    switch (format) {
        .mpq => try writeMpq(io, arena, staging, source, files),
        .casc => {
            try staging.createDir(io, "archive", .default_dir);
            const dest = try staging.openDir(io, "archive", .{});
            defer dest.close(io);
            try write_casc.create(io, arena, dest, source, files);
        },
    }

    try staging.renamePreserve("archive", parent, basename, io);
}

fn collectFiles(io: std.Io, arena: std.mem.Allocator, source: std.Io.Dir) ![]const []const u8 {
    var files: std.ArrayList([]const u8) = .empty;
    var walker = try source.walk(arena);
    defer walker.deinit();
    while (try walker.next(io)) |entry| {
        switch (entry.kind) {
            .directory, .sym_link => continue,
            .file => {},
            else => return error.UnsupportedSourceEntry,
        }
        if (std.fs.path.sep != '\\' and std.mem.findScalar(u8, entry.path, '\\') != null)
            return error.BackslashInSourceName;
        const path = try arena.dupe(u8, entry.path);
        if (std.fs.path.sep != '/') std.mem.replaceScalar(u8, path, std.fs.path.sep, '/');
        if (std.mem.findAny(u8, path, "\r\n") != null) return error.LineBreakInSourceName;
        try files.append(arena, path);
    }
    std.mem.sortUnstable([]const u8, files.items, {}, lessThan);
    for (1..@max(1, files.items.len)) |i| {
        if (std.ascii.eqlIgnoreCase(files.items[i], files.items[i - 1])) return error.DuplicateArchiveName;
    }
    return files.items;
}

fn lessThan(_: void, a: []const u8, b: []const u8) bool {
    return std.ascii.orderIgnoreCase(a, b) == .lt;
}

fn writeMpq(io: std.Io, arena: std.mem.Allocator, staging: std.Io.Dir, source: std.Io.Dir, files: []const []const u8) !void {
    const staging_path = try staging.realPathFileAlloc(io, ".", arena);
    const dest_path = try std.fmt.allocPrintSentinel(arena, "{s}{c}archive", .{ staging_path, std.fs.path.sep }, 0);
    const sources = try arena.alloc([*:0]const u8, files.len);
    const names = try arena.alloc([*:0]const u8, files.len);
    for (files, sources, names) |path, *disk, *name| {
        disk.* = (try source.realPathFileAlloc(io, path, arena)).ptr;
        const mpq_name = try arena.dupeSentinel(u8, path, 0);
        std.mem.replaceScalar(u8, mpq_name, '/', '\\');
        name.* = mpq_name.ptr;
    }
    const code = create_mpq(dest_path.ptr, sources.ptr, names.ptr, files.len);
    if (code != 0) {
        std.log.err("StormLib error {d} while creating MPQ", .{code});
        return error.MpqWriteFailed;
    }
}
