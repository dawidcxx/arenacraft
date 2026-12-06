const std = @import("std");
const dbc = @import("dbc");
const dbc_options = @import("dbc_options.zig");
const asset_options = @import("asset_options.zig");

pub const help =
    \\Usage: resources-tool list-files [--depth=N] [--json] [--listfile=FILE] [--] ARCHIVE...
    \\       resources-tool extract [--] ARCHIVE INTERNAL_PATH OUTPUT
    \\       resources-tool create --format=mpq|casc [--] OUTPUT SOURCE_DIR
    \\       resources-tool dbc-dump [OPTIONS] TABLE_OR_PATH
    \\       resources-tool convert|deps|inspect|formats [OPTIONS]
    \\       resources-tool blp-to-png|png-to-blp [OPTIONS]
    \\
    \\List the merged tree of local MPQ files and CASC storage directories.
    \\  --depth=N       Show at most N levels below the root (default: unlimited).
    \\  --json          Write a JSON array instead of an indented tree.
    \\  --listfile=FILE Resolve CASC FileDataIDs with a "id;path" listfile.
    \\  --help          Show this help.
    \\
    \\Extract INTERNAL_PATH from ARCHIVE (an MPQ or CASC storage directory) to
    \\OUTPUT. OUTPUT must not exist; the archive path is matched as-is, except
    \\that forward slashes are accepted as separators.
    \\
    \\Create an archive from the regular files in SOURCE_DIR. OUTPUT must not exist.
    \\Use dbc-dump --help for DBC queries, comparisons and overlay tools.
    \\Use convert --help for asset conversion, dependencies, inspection and supported routes.
    \\Use blp-to-png/png-to-blp for texture conversion.
    \\
;

const Format = @import("archives").Format;

pub const ProgramOptions = struct {
    command: union(enum) {
        help,
        dbc_help,
        dbc_dump: dbc.Query,
        asset_help,
        asset: asset_options.Options,
        list_files: struct {
            json: bool,
            depth: usize,
            listfile: ?[:0]const u8,
            archives: []const [:0]const u8,
        },
        extract: struct {
            archive: [:0]const u8,
            internal_path: [:0]const u8,
            output: [:0]const u8,
        },
        create: struct {
            format: Format,
            source: []const u8,
            output: []const u8,
        },
    },
};

pub fn parse(arena: std.mem.Allocator, args: []const [:0]const u8) !ProgramOptions {
    if (args.len == 0) return error.MissingCommand;
    if (std.mem.eql(u8, args[0], "--help")) return .{ .command = .help };
    if (std.mem.eql(u8, args[0], "dbc-dump")) {
        const q = try dbc_options.parse(arena, args[1..]) orelse return .{ .command = .dbc_help };
        return .{ .command = .{ .dbc_dump = q } };
    }
    if (std.meta.stringToEnum(asset_options.Kind, args[0])) |kind| {
        const asset = try asset_options.parse(kind, args[1..]) orelse return .{ .command = .asset_help };
        return .{ .command = .{ .asset = asset } };
    }
    if (std.mem.eql(u8, args[0], "extract")) {
        var paths: std.ArrayList([:0]const u8) = .empty;
        var flags = true;
        for (args[1..]) |arg| {
            if (flags and std.mem.startsWith(u8, arg, "-")) {
                if (std.mem.eql(u8, arg, "--")) {
                    flags = false;
                } else if (std.mem.eql(u8, arg, "--help")) {
                    return .{ .command = .help };
                } else return error.UnknownOption;
            } else {
                try paths.append(arena, arg);
            }
        }
        if (paths.items.len != 3) return error.ExpectedArchiveNameAndOutput;
        return .{ .command = .{ .extract = .{
            .archive = paths.items[0],
            .internal_path = paths.items[1],
            .output = paths.items[2],
        } } };
    }
    const creating = std.mem.eql(u8, args[0], "create");
    if (!creating and !std.mem.eql(u8, args[0], "list-files")) return error.UnknownCommand;

    var paths: std.ArrayList([:0]const u8) = .empty;
    var depth: usize = std.math.maxInt(usize);
    var format: ?Format = null;
    var listfile: ?[:0]const u8 = null;
    var json = false;
    var flags = true;
    for (args[1..]) |arg| {
        if (flags and std.mem.startsWith(u8, arg, "-")) {
            if (std.mem.eql(u8, arg, "--")) {
                flags = false;
            } else if (std.mem.eql(u8, arg, "--help")) {
                return .{ .command = .help };
            } else if (!creating and std.mem.eql(u8, arg, "--json")) {
                json = true;
            } else if (!creating and std.mem.startsWith(u8, arg, "--depth=")) {
                const value = arg["--depth=".len..];
                for (value) |c| if (!std.ascii.isDigit(c)) return error.InvalidDepth;
                depth = std.fmt.parseUnsigned(usize, value, 10) catch return error.InvalidDepth;
            } else if (!creating and std.mem.startsWith(u8, arg, "--listfile=")) {
                const value = arg["--listfile=".len..];
                if (value.len == 0) return error.MissingListfile;
                listfile = arg["--listfile=".len.. :0];
            } else if (creating and std.mem.startsWith(u8, arg, "--format=")) {
                if (format != null) return error.DuplicateFormat;
                format = std.meta.stringToEnum(Format, arg["--format=".len..]) orelse return error.InvalidFormat;
            } else return error.UnknownOption;
        } else {
            try paths.append(arena, arg);
        }
    }
    if (creating) {
        if (paths.items.len != 2) return error.ExpectedOutputAndSource;
        return .{ .command = .{ .create = .{
            .format = format orelse return error.MissingFormat,
            .output = paths.items[0],
            .source = paths.items[1],
        } } };
    }
    if (paths.items.len == 0) return error.MissingArchive;
    return .{ .command = .{ .list_files = .{ .depth = depth, .json = json, .listfile = listfile, .archives = paths.items } } };
}

test "mixed paths and flags, including literal paths after --" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const opts = try parse(arena.allocator(), &.{ "list-files", "a.mpq", "--depth=0", "--json", "--", "-storage" });
    const listing = opts.command.list_files;
    try std.testing.expect(listing.json and listing.depth == 0 and listing.archives.len == 2);
    try std.testing.expectEqualStrings("-storage", listing.archives[1]);
}

test "extract takes an archive, internal path and output" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const opts = try parse(arena.allocator(), &.{ "extract", "a.mpq", "Interface/Icons/x.blp", "out.blp" });
    const extract = opts.command.extract;
    try std.testing.expectEqualStrings("a.mpq", extract.archive);
    try std.testing.expectEqualStrings("Interface/Icons/x.blp", extract.internal_path);
    try std.testing.expectEqualStrings("out.blp", extract.output);
    try std.testing.expectError(error.ExpectedArchiveNameAndOutput, parse(arena.allocator(), &.{ "extract", "a.mpq" }));
    try std.testing.expectError(error.UnknownOption, parse(arena.allocator(), &.{ "extract", "--json", "a", "b", "c" }));
}

test "help requires no input; invalid invocations fail" {
    const a = std.testing.allocator;
    try std.testing.expect((try parse(a, &.{ "list-files", "--help" })).command == .help);
    try std.testing.expectError(error.UnknownOption, parse(a, &.{ "list-files", "--other" }));
    try std.testing.expectError(error.InvalidDepth, parse(a, &.{ "list-files", "--depth=-2" }));
    try std.testing.expectError(error.MissingArchive, parse(a, &.{"list-files"}));
}
