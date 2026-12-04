const std = @import("std");
const builds = @import("../builds.zig");
const md20 = @import("../assets/m2/md20.zig");
const asset = @import("../assets/m2/asset.zig");
const wotlk = @import("wotlk/m2/from_cata_mop.zig");
const v264 = @import("wotlk/m2/write_v264.zig");

pub const Route = struct {
    asset_type: []const u8 = "m2",
    source_layout: md20.Layout,
    source_expansions: []const builds.Expansion,
    source_builds: []const []const u8,
    target: builds.Expansion = .wotlk,
    target_build: []const u8 = "3.3.5a.12340",
    target_version: u32 = 264,
    file_types: []const []const u8 = &.{ "m2", "skin" },
    warnings: []const []const u8,
};

const Entry = struct {
    info: Route,
    model: *const fn (std.mem.Allocator, asset.Model, ?asset.Skin) anyerror![]const u8,
    skin: *const fn (std.mem.Allocator, asset.Skin) anyerror![]const u8,
};

const entries = [_]Entry{
    .{
        .info = .{
            .source_layout = .cata_mop,
            .source_expansions = &.{ .cata, .mop },
            .source_builds = &.{ "4.3.4.15595", "5.4.8.18414" },
            .warnings = &.{
                "Model downporting supports only one declared skin profile.",
                "Later particle, shader, and shadow-batch features may be lost.",
                "External textures and animations are not copied or converted.",
            },
        },
        .model = wotlk.convertModel,
        .skin = wotlk.convertSkin,
    },
    .{
        .info = .{
            .source_layout = .v264,
            .source_expansions = &.{.wotlk},
            .source_builds = &.{"3.3.5a.12340"},
            .warnings = &.{},
        },
        .model = v264.copyModel,
        .skin = v264.copySkin,
    },
};

pub fn resolve(layout: ?md20.Layout, from: ?builds.Profile, to: builds.Profile) !Entry {
    if (layout == null and from == null) return error.MissingSkinSourceBuild;
    for (entries) |entry| {
        const info = entry.info;
        if (info.target != to.expansion()) continue;
        if (layout) |detected| if (info.source_layout != detected) continue;
        if (from) |source| {
            if (std.mem.findScalar(builds.Expansion, info.source_expansions, source.expansion()) == null) {
                if (layout != null) return error.SourceBuildLayoutMismatch;
                continue;
            }
        }
        return entry;
    }
    return error.UnsupportedConversion;
}

pub fn formats(out: *std.Io.Writer, to: ?builds.Profile, json: bool) !void {
    var supported: [entries.len]Route = undefined;
    var n: usize = 0;
    for (entries) |entry| {
        if (to) |target| if (entry.info.target != target.expansion()) continue;
        supported[n] = entry.info;
        n += 1;
    }
    if (json) {
        try std.json.Stringify.value(.{ .routes = supported[0..n] }, .{}, out);
        try out.writeByte('\n');
    } else if (n == 0) {
        try out.writeAll("No supported conversion routes.\n");
    } else {
        for (supported[0..n]) |route| {
            try out.print("{s} ({t}) from", .{ route.asset_type, route.source_layout });
            for (route.source_expansions) |from| try out.print(" {t}", .{from});
            try out.print(" -> {t} ({s})\n", .{ route.target, route.target_build });
            for (route.warnings) |warning| try out.print("  {s}\n", .{warning});
        }
    }
}
