const std = @import("std");

const NameContext = struct {
    pub fn hash(_: NameContext, name: []const u8) u32 {
        var h = std.hash.Fnv1a_32.init();
        for (name) |c| h.update(&.{std.ascii.toLower(c)});
        return h.final();
    }

    pub fn eql(_: NameContext, a: []const u8, b: []const u8, _: usize) bool {
        return std.ascii.eqlIgnoreCase(a, b);
    }
};

const Node = struct { file: bool = false, children: ?*Children = null };
const Children = std.array_hash_map.Custom([]const u8, Node, NameContext, true);

pub const Tree = struct {
    arena: std.mem.Allocator,
    depth: usize,
    root: Children = .empty,

    pub fn add(tree: *Tree, path: []const u8) !void {
        var names = std.mem.tokenizeAny(u8, path, "/\\");
        var children = &tree.root;
        for (0..tree.depth) |_| {
            const name = names.next() orelse return;
            const entry = try children.getOrPut(tree.arena, name);
            if (!entry.found_existing) {
                entry.key_ptr.* = try tree.arena.dupe(u8, name);
                entry.value_ptr.* = .{};
            }
            const node = entry.value_ptr;
            if (names.peek() == null) {
                node.file = true;
                return;
            }
            if (node.children == null) {
                node.children = try tree.arena.create(Children);
                node.children.?.* = .empty;
            }
            children = node.children.?;
        }
    }

    pub fn render(tree: *Tree, out: *std.Io.Writer, json: bool) !void {
        if (!json) try out.writeAll(".\n");
        try renderChildren(&tree.root, out, json, 0);
        if (json) try out.writeByte('\n');
    }
};

const ByName = struct {
    names: []const []const u8,
    pub fn lessThan(ctx: ByName, a: usize, b: usize) bool {
        return std.ascii.orderIgnoreCase(ctx.names[a], ctx.names[b]) == .lt;
    }
};

fn renderChildren(children: *Children, out: *std.Io.Writer, json: bool, level: usize) std.Io.Writer.Error!void {
    children.sortUnstable(ByName{ .names = children.keys() });
    if (json) try out.writeByte('[');
    for (children.keys(), children.values(), 0..) |name, node, i| {
        if (json) {
            if (i != 0) try out.writeByte(',');
            try out.writeAll("{\"name\":");
            try std.json.Stringify.value(name, .{}, out);
            if (node.file) try out.writeAll(",\"file\":true");
            if (node.children != null) try out.writeAll(",\"children\":");
        } else {
            try out.splatBytesAll("  ", level + 1);
            try out.print("{f}", .{std.zig.fmtString(name)});
            if (node.children != null) try out.writeAll(if (node.file) " (file and directory)/" else "/");
            try out.writeByte('\n');
        }
        if (node.children) |nested| try renderChildren(nested, out, json, level + 1);
        if (json) try out.writeByte('}');
    }
    if (json) try out.writeByte(']');
}

test "merge shared prefixes case-insensitively, sort, clip and escape output" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    var tree: Tree = .{ .arena = arena.allocator(), .depth = 2 };
    for ([_][]const u8{ "Z", "Dir\\nested\\hidden", "dir/a\"", "DIR/A\"", "dir/nested" }) |path| try tree.add(path);
    var out: std.Io.Writer.Allocating = .init(arena.allocator());
    try tree.render(&out.writer, true);
    try std.testing.expectEqualStrings(
        \\[{"name":"Dir","children":[{"name":"a\"","file":true},{"name":"nested","file":true,"children":[]}]},{"name":"Z","file":true}]
        \\
    , out.written());
    out.clearRetainingCapacity();
    try tree.render(&out.writer, false);
    try std.testing.expectEqualStrings(".\n  Dir/\n    a\\\"\n    nested (file and directory)/\n  Z\n", out.written());
}
