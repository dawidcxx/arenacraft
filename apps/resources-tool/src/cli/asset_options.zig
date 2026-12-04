const std = @import("std");
const assets = @import("asset_tool");

pub const help =
    \\Usage: resources-tool convert [--from CLIENT] --to CLIENT -o FILE [--skin FILE | --model FILE] [--dry-run] [--json] INPUT
    \\       resources-tool deps [-e EXPANSION | --expansion EXPANSION] [--json] MODEL.m2
    \\       resources-tool inspect [--section bones|animations|particles|textures] [--limit N] [--cursor N] [--json] MODEL.m2
    \\       resources-tool formats [--type m2] [--to CLIENT] [--json]
    \\
    \\CLIENT is cata, mop, wotlk, or a supported exact build (e.g. 3.3.5a.12340).
    \\Convert writes one file and never discovers companions or overwrites files.
    \\-o is short for --output. Pass --skin to downport a model that declares a skin.
    \\For .skin inputs, use --from to select the source layout or --model to infer it.
    \\Deps lists direct references without opening them. EXPANSION is wotlk, cata, mop, or legion.
    \\Without an override, deps uses the header or falls back to the Legion parser.
    \\Inspect defaults to a summary. Section pages default to 10 records (max 1000).
    \\JSON reports the command result; inspect includes parsed summary or section records.
    \\
;

pub const Kind = enum { convert, inspect, formats, deps };
pub const Options = struct {
    json: bool,
    action: union(Kind) {
        convert: assets.convert.Options,
        inspect: assets.inspect.Options,
        formats: ?assets.convert.Profile,
        deps: assets.deps.Options,
    },
};

const Flag = enum {
    from,
    to,
    output,
    model,
    skin,
    expansion,
    @"dry-run",
    json,
    type,
    section,
    limit,
    cursor,
};

pub fn parse(kind: Kind, args: []const [:0]const u8) !?Options {
    var path: ?[]const u8 = null;
    var from: ?assets.convert.Profile = null;
    var to: ?assets.convert.Profile = null;
    var output: ?[]const u8 = null;
    var model: ?[]const u8 = null;
    var skin: ?[]const u8 = null;
    var expansion: ?assets.deps.Expansion = null;
    var section: ?assets.inspect.Section = null;
    var limit: ?usize = null;
    var cursor: ?usize = null;
    var seen: std.EnumSet(Flag) = .empty;
    var flags = true;
    var i: usize = 0;
    while (i < args.len) : (i += 1) {
        const arg = args[i];
        if (!flags or !std.mem.startsWith(u8, arg, "-")) {
            if (kind == .formats or path != null) return error.UnexpectedArgument;
            path = arg;
            continue;
        }
        if (std.mem.eql(u8, arg, "--")) {
            flags = false;
            continue;
        }
        if (std.mem.eql(u8, arg, "--help")) return null;
        const split = std.mem.findScalar(u8, arg, '=') orelse arg.len;
        const flag: Flag = if (std.mem.eql(u8, arg[0..split], "-e"))
            .expansion
        else if (std.mem.eql(u8, arg[0..split], "-o"))
            .output
        else if (std.mem.startsWith(u8, arg, "--"))
            std.meta.stringToEnum(Flag, arg[2..split]) orelse return error.UnknownOption
        else
            return error.UnknownOption;
        const allowed = switch (flag) {
            .json => true,
            .to, .type => kind == .convert or kind == .formats,
            .from, .output, .model, .skin, .@"dry-run" => kind == .convert,
            .expansion => kind == .deps,
            .section, .limit, .cursor => kind == .inspect,
        };
        if (!allowed) return error.UnknownOption;
        if (seen.contains(flag)) return error.DuplicateOption;
        seen.insert(flag);
        if (flag == .json or flag == .@"dry-run") {
            if (split != arg.len) return error.UnexpectedOptionValue;
            continue;
        }
        const value = if (split < arg.len) arg[split + 1 ..] else blk: {
            i += 1;
            if (i == args.len or std.mem.startsWith(u8, args[i], "--")) return error.MissingOptionValue;
            break :blk args[i];
        };
        if (value.len == 0) return error.MissingOptionValue;
        switch (flag) {
            .from => from = try assets.convert.Profile.parse(value),
            .to => to = try assets.convert.Profile.parse(value),
            .output => output = value,
            .model => model = value,
            .skin => skin = value,
            .expansion => expansion = try assets.deps.Expansion.parse(value),
            .type => if (!std.ascii.eqlIgnoreCase(value, "m2")) return error.UnsupportedAssetType,
            .section => section = std.meta.stringToEnum(assets.inspect.Section, value) orelse return error.UnknownSection,
            .limit => {
                limit = try number(value);
                if (limit.? < 1 or limit.? > 1000) return error.InvalidLimit;
            },
            .cursor => cursor = try number(value),
            .json, .@"dry-run" => unreachable,
        }
    }

    return .{
        .json = seen.contains(.json),
        .action = switch (kind) {
            .convert => .{ .convert = .{
                .path = path orelse return error.MissingAssetPath,
                .output = output orelse return error.MissingOutputPath,
                .model = model,
                .skin = skin,
                .from = from,
                .to = to orelse return error.MissingTargetBuild,
                .dry_run = seen.contains(.@"dry-run"),
            } },
            .inspect => blk: {
                if (section == null and (limit != null or cursor != null)) return error.PaginationRequiresSection;
                break :blk .{ .inspect = .{
                    .path = path orelse return error.MissingAssetPath,
                    .section = section,
                    .limit = limit orelse 10,
                    .cursor = cursor orelse 0,
                } };
            },
            .formats => .{ .formats = to },
            .deps => .{ .deps = .{ .path = path orelse return error.MissingAssetPath, .expansion = expansion } },
        },
    };
}

fn number(value: []const u8) !usize {
    for (value) |c| if (!std.ascii.isDigit(c)) return error.InvalidNumber;
    return std.fmt.parseUnsigned(usize, value, 10) catch return error.InvalidNumber;
}
