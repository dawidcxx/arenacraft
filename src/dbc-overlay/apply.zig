//! Applies the compiled-in `.zon` overlays to the DBC files in a directory.
//!
//! Each overlay updates records in place (keyed by field 0) and appends records
//! that do not exist yet. Files are rewritten atomically and only when their
//! bytes actually change, so running the tool twice is a no-op.

const std = @import("std");
const builtin = @import("builtin");

const dbc = @import("dbc.zig");
const overlays = @import("overlays.zig");

pub const Summary = struct {
    files: usize = 0,
    updated: usize = 0,
    inserted: usize = 0,
};

/// The zig test runner fails a test whenever `std.log.err` is called, and the
/// tests assert on expected failures; keep diagnostics out of test builds.
fn report(comptime format: []const u8, args: anytype) void {
    if (comptime builtin.is_test) return;
    std.log.err(format, args);
}

/// Opens `target_dir` and applies every overlay compiled into the binary.
pub fn run(io: std.Io, allocator: std.mem.Allocator, target_dir: []const u8) !Summary {
    var dir = if (std.fs.path.isAbsolute(target_dir))
        try std.Io.Dir.openDirAbsolute(io, target_dir, .{ .iterate = true })
    else
        try std.Io.Dir.cwd().openDir(io, target_dir, .{ .iterate = true });
    defer dir.close(io);

    return applyOverlays(io, allocator, dir, target_dir, &overlays.all);
}

pub fn applyOverlays(
    io: std.Io,
    allocator: std.mem.Allocator,
    dir: std.Io.Dir,
    target_dir: []const u8,
    list: []const overlays.Overlay,
) !Summary {
    var summary: Summary = .{};

    for (list) |overlay| {
        // An empty `.zon` is a placeholder for a DBC that may not exist here;
        // skipping it keeps the file optional.
        if (overlay.rows.len == 0) continue;

        const file_name = try findDbc(allocator, io, dir, overlay.name);
        defer allocator.free(file_name);

        const original = dir.readFileAlloc(io, file_name, allocator, .unlimited) catch |err| {
            report("dbc-overlay: cannot read '{s}/{s}': {s}", .{
                target_dir, file_name, @errorName(err),
            });
            return err;
        };
        defer allocator.free(original);

        var data = dbc.Dbc.parse(allocator, original) catch |err| {
            report("dbc-overlay: cannot parse '{s}': {s}", .{ file_name, @errorName(err) });
            return err;
        };
        defer data.deinit(allocator);

        var updated: usize = 0;
        var inserted: usize = 0;
        for (overlay.rows, 0..) |row, index| {
            const outcome = data.upsert(allocator, row) catch |err| {
                report("dbc-overlay: {s}: row {d}: {s}", .{
                    file_name, index + 1, @errorName(err),
                });
                return err;
            };
            switch (outcome) {
                .updated => updated += 1,
                .inserted => inserted += 1,
            }
        }

        const patched = try data.serialize(allocator);
        defer allocator.free(patched);

        const changed = !std.mem.eql(u8, patched, original);
        if (changed) try writeAtomically(io, dir, file_name, patched);

        std.log.info("dbc-overlay: {s}: {d} updated, {d} inserted{s}", .{
            file_name, updated, inserted, if (changed) "" else " (unchanged)",
        });

        summary.files += 1;
        summary.updated += updated;
        summary.inserted += inserted;
    }

    return summary;
}

/// Finds exactly `<stem>.dbc` in `dir`. The overlay file name is the target
/// name: a case difference (or any other name) is an error instead of a fuzzy
/// match, so `spellicon.zon` can never silently patch `SpellIcon.dbc`.
fn findDbc(
    allocator: std.mem.Allocator,
    io: std.Io,
    dir: std.Io.Dir,
    stem: []const u8,
) ![]u8 {
    const expected = try std.fmt.allocPrint(allocator, "{s}.dbc", .{stem});
    defer allocator.free(expected);

    var case_variant: ?[]u8 = null;
    defer if (case_variant) |name| allocator.free(name);

    var iterator = dir.iterate();
    while (try iterator.next(io)) |entry| {
        // `entry.kind` may be unknown on some filesystems; let the read report
        // a directory/special file instead of treating a present DBC as absent.
        if (entry.kind == .directory) continue;
        if (std.mem.eql(u8, entry.name, expected))
            return allocator.dupe(u8, entry.name);

        // Remember a wrong-case match so the error can say how to fix it.
        if (case_variant == null and std.ascii.eqlIgnoreCase(entry.name, expected))
            case_variant = try allocator.dupe(u8, entry.name);
    }

    if (case_variant) |name| {
        const actual_stem = name[0 .. name.len - ".dbc".len];
        report("dbc-overlay: target is '{s}', not '{s}'; rename the overlay to '{s}.zon'", .{
            name, expected, actual_stem,
        });
        return error.DbcNameMismatch;
    }

    report("dbc-overlay: no '{s}' in target directory", .{expected});
    return error.MissingDbc;
}

fn writeAtomically(
    io: std.Io,
    dir: std.Io.Dir,
    file_name: []const u8,
    bytes: []const u8,
) !void {
    var atomic = try dir.createFileAtomic(io, file_name, .{ .replace = true });
    defer atomic.deinit(io);

    try atomic.file.writeStreamingAll(io, bytes);
    try atomic.replace(io);
}

test "applies an overlay into the target directory and is idempotent" {
    const allocator = std.testing.allocator;
    const io = std.testing.io;

    var tmp = std.testing.tmpDir(.{ .iterate = true });
    defer tmp.cleanup();

    var source: dbc.Dbc = .{ .field_count = 2 };
    defer source.deinit(allocator);
    try source.fields.appendSlice(allocator, &.{ 1, 0 });
    try source.strings.append(allocator, 0);

    const original = try source.serialize(allocator);
    defer allocator.free(original);
    try tmp.dir.writeFile(io, .{ .sub_path = "SpellIcon.dbc", .data = original });

    const rows = [_][]const overlays.Value{
        &.{ .{ .int = 123 }, .{ .string = "assets/foo/bar" } },
    };
    const list = [_]overlays.Overlay{
        .{ .name = "SpellIcon", .rows = &rows },
    };

    const summary = try applyOverlays(io, allocator, tmp.dir, "tmp", &list);
    try std.testing.expectEqual(@as(usize, 1), summary.files);
    try std.testing.expectEqual(@as(usize, 1), summary.inserted);
    try std.testing.expectEqual(@as(usize, 0), summary.updated);

    const patched = try tmp.dir.readFileAlloc(io, "SpellIcon.dbc", allocator, .unlimited);
    defer allocator.free(patched);

    var data = try dbc.Dbc.parse(allocator, patched);
    defer data.deinit(allocator);
    try std.testing.expectEqual(@as(usize, 2), data.recordCount());
    try std.testing.expectEqual(@as(u32, 123), data.fields.items[2]);
    try std.testing.expectEqualStrings("assets/foo/bar", data.stringAt(data.fields.items[3]));

    // Running again rewrites nothing: the same record is updated and the
    // string is reused, so the file bytes stay identical.
    const again = try applyOverlays(io, allocator, tmp.dir, "tmp", &list);
    try std.testing.expectEqual(@as(usize, 0), again.inserted);

    const second = try tmp.dir.readFileAlloc(io, "SpellIcon.dbc", allocator, .unlimited);
    defer allocator.free(second);
    try std.testing.expectEqualSlices(u8, patched, second);
}

test "empty overlays do not require the DBC to exist" {
    const allocator = std.testing.allocator;
    const io = std.testing.io;

    var tmp = std.testing.tmpDir(.{ .iterate = true });
    defer tmp.cleanup();

    const list = [_]overlays.Overlay{
        .{ .name = "Spell", .rows = &.{} },
    };
    const summary = try applyOverlays(io, allocator, tmp.dir, "tmp", &list);
    try std.testing.expectEqual(@as(usize, 0), summary.files);
}

test "missing target DBC is an error" {
    const allocator = std.testing.allocator;
    const io = std.testing.io;

    var tmp = std.testing.tmpDir(.{ .iterate = true });
    defer tmp.cleanup();

    const rows = [_][]const overlays.Value{
        &.{.{ .int = 1 }},
    };
    const list = [_]overlays.Overlay{
        .{ .name = "SpellIcon", .rows = &rows },
    };

    try std.testing.expectError(
        error.MissingDbc,
        applyOverlays(io, allocator, tmp.dir, "tmp", &list),
    );
}

test "the overlay name must match the DBC name exactly" {
    const allocator = std.testing.allocator;
    const io = std.testing.io;

    var tmp = std.testing.tmpDir(.{ .iterate = true });
    defer tmp.cleanup();

    var source: dbc.Dbc = .{ .field_count = 1 };
    defer source.deinit(allocator);
    try source.fields.append(allocator, 1);

    const original = try source.serialize(allocator);
    defer allocator.free(original);
    try tmp.dir.writeFile(io, .{ .sub_path = "SpellIcon.dbc", .data = original });

    const rows = [_][]const overlays.Value{
        &.{.{ .int = 1 }},
    };
    const list = [_]overlays.Overlay{
        // A case difference is not a match; the overlay must be `SpellIcon.zon`.
        .{ .name = "spellicon", .rows = &rows },
    };

    try std.testing.expectError(
        error.DbcNameMismatch,
        applyOverlays(io, allocator, tmp.dir, "tmp", &list),
    );
}
