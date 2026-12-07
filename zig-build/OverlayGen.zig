const std = @import("std");

pub fn main(init: std.process.Init) !void {
    const allocator = init.arena.allocator();
    const args = try init.minimal.args.toSlice(allocator);
    if (args.len < 2) return error.MissingOutputPath;
    const io = init.io;
    const cwd = std.Io.Dir.cwd();
    const output = try cwd.createFile(io, args[1], .{});
    defer output.close(io);

    var buffer: [4096]u8 = undefined;
    var writer = output.writer(io, &buffer);
    const out = &writer.interface;
    try out.writeAll("// GENERATED from src/dbc-overlay/zon/*.zon - DO NOT EDIT.\npub const files = .{\n");
    for (args[2..]) |path| {
        const zon = cwd.readFileAlloc(io, path, allocator, .limited(1 << 22)) catch |err| {
            std.log.err("cannot read overlay '{s}': {s}", .{ path, @errorName(err) });
            return err;
        };
        defer allocator.free(zon);
        const stem = std.fs.path.stem(path);
        try out.print("    .{{ .name = \"{s}\", .raw = ", .{stem});
        try out.writeAll(zon);
        // A trailing line comment must not swallow the generated closing brace.
        try out.writeAll("\n    },\n");
    }
    try out.writeAll("};\n");
    try out.flush();
}
