const std = @import("std");
const options = @import("options.zig");
const archives = @import("archives");
const dbc = @import("dbc");
const dbc_options = @import("dbc_options.zig");

pub fn main(init: std.process.Init) !u8 {
    const arena = init.arena.allocator();
    const args = try init.minimal.args.toSlice(arena);
    const opts = options.parse(arena, args[1..]) catch |err| {
        const help = if (args.len > 1 and std.mem.eql(u8, args[1], "dbc-dump")) dbc_options.help else options.help;
        std.debug.print("resources-tool: {t}\n{s}", .{ err, help });
        return 2;
    };
    var buffer: [8192]u8 = undefined;
    var stdout = std.Io.File.stdout().writerStreaming(init.io, &buffer);
    const out = &stdout.interface;
    switch (opts.command) {
        .help => try out.writeAll(options.help),
        .dbc_help => try out.writeAll(dbc_options.help),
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
                archives.addToTree(init.io, path, &tree) catch |err| {
                    std.debug.print("resources-tool: {s}: {t}\n", .{ path, err });
                    return 1;
                };
            }
            try tree.render(out, listing.json);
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
