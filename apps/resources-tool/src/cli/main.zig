const std = @import("std");
const options = @import("options.zig");
const archives = @import("archives");
const dbc = @import("dbc");
const dbc_options = @import("dbc_options.zig");
const asset_options = @import("asset_options.zig");
const assets = @import("asset_tool");

pub fn main(init: std.process.Init) !u8 {
    const arena = init.arena.allocator();
    const args = try init.minimal.args.toSlice(arena);
    const opts = options.parse(arena, args[1..]) catch |err| {
        const help = if (args.len > 1 and std.mem.eql(u8, args[1], "dbc-dump"))
            dbc_options.help
        else if (args.len > 1 and std.meta.stringToEnum(asset_options.Kind, args[1]) != null)
            asset_options.help
        else
            options.help;
        std.debug.print("resources-tool: {t}\n{s}", .{ err, help });
        return 2;
    };
    var buffer: [8192]u8 = undefined;
    var stdout = std.Io.File.stdout().writerStreaming(init.io, &buffer);
    const out = &stdout.interface;
    switch (opts.command) {
        .help => try out.writeAll(options.help),
        .dbc_help => try out.writeAll(dbc_options.help),
        .asset_help => try out.writeAll(asset_options.help),
        .asset => |asset| {
            const result = switch (asset.action) {
                .convert => |convert| assets.convert.run(init.io, arena, out, convert, asset.json),
                .inspect => |inspect| assets.inspect.run(init.io, arena, out, inspect, asset.json),
                .formats => |to| assets.convert.formats(out, to, asset.json),
                .deps => |deps| assets.deps.run(init.io, arena, out, deps, asset.json),
                .@"blp-to-png" => |image| assets.images.convert.toPng(init.io, arena, out, image, asset.json),
                .@"png-to-blp" => |image| assets.images.convert.toBlp(init.io, arena, out, image, asset.json),
            };
            result catch |err| {
                const action = @tagName(asset.action);
                if (asset.json and err != error.WriteFailed) {
                    try std.json.Stringify.value(.{ .command = action, .@"error" = @errorName(err) }, .{}, out);
                    try out.writeByte('\n');
                    try out.flush();
                } else {
                    std.debug.print("resources-tool: {s}: {t}\n", .{ action, err });
                }
                return 1;
            };
        },
        .dbc_dump => |query| {
            dbc.run(init.io, init.gpa, out, "../..", query) catch |err| {
                std.debug.print("resources-tool: dbc-dump '{s}': {t}", .{ query.table, err });
                if (query.mode == .diff) std.debug.print(" (compared with '{s}')", .{query.mode.diff});
                std.debug.print("\n", .{});
                return 1;
            };
        },
        .list_files => |listing| {
            var tree: archives.Tree = .{ .arena = arena, .depth = listing.depth };
            for (listing.archives) |path| {
                archives.addToTree(init.io, path, listing.listfile, &tree) catch |err| {
                    std.debug.print("resources-tool: {s}: {t}\n", .{ path, err });
                    return 1;
                };
            }
            try tree.render(out, listing.json);
        },
        .extract => |extract| {
            archives.extract(init.io, extract.archive, extract.internal_path, extract.output) catch |err| {
                std.debug.print("resources-tool: {s}: {s} -> {s}: {t}\n", .{
                    extract.archive,
                    extract.internal_path,
                    extract.output,
                    err,
                });
                return 1;
            };
        },
        .create => |create| {
            archives.create(init.io, arena, create.format, create.output, create.source) catch |err| {
                std.debug.print("resources-tool: {s} -> {s}: {t}\n", .{ create.source, create.output, err });
                return 1;
            };
        },
    }
    try out.flush();
    return 0;
}

test {
    _ = options;
}
