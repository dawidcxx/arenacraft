const std = @import("std");
const m2 = @import("asset.zig");
const bin = @import("binary.zig");
const md20 = @import("md20.zig");
const header_size = md20.header_size;

pub const Section = enum {
    bones,
    animations,
    particles,
    textures,

    fn header(self: Section) usize {
        return switch (self) {
            .bones => 0x2c,
            .animations => 0x1c,
            .particles => 0x128,
            .textures => 0x50,
        };
    }

    fn stride(self: Section, model: m2.Model) usize {
        return switch (self) {
            .bones => 88,
            .animations => 64,
            .particles => model.particleStride(),
            .textures => 16,
        };
    }
};

pub const Options = struct {
    path: []const u8,
    section: ?Section = null,
    limit: usize = 10,
    cursor: usize = 0,
};

pub fn run(io: std.Io, arena: std.mem.Allocator, out: *std.Io.Writer, options: Options, json: bool) !void {
    try m2.requireExtension(options.path);
    const data = try std.Io.Dir.cwd().readFileAlloc(io, options.path, arena, m2.file_limit);
    const model = try m2.Model.parse(data);
    if (options.section) |section| {
        const array = model.array(section.header());
        const stride = section.stride(model);
        const bytes = try array.bytes(data, stride, header_size);
        if (options.cursor > array.count) return error.CursorOutOfBounds;
        const count = @min(options.limit, array.count - options.cursor);
        const end = options.cursor + count;
        const next = if (end < array.count) end else null;
        if (section == .textures) {
            for (options.cursor..end) |i| _ = try md20.readPath(data, bytes[i * stride ..][0..stride], 8);
        }
        if (json) {
            var stream: std.json.Stringify = .{ .writer = out, .options = .{} };
            try stream.beginObject();
            try stream.objectField("section");
            try stream.write(section);
            try stream.objectField("rows");
            try stream.beginArray();
            for (options.cursor..end) |i| try renderRecord(out, &stream, section, data, bytes[i * stride ..][0..stride], i);
            try stream.endArray();
            try stream.objectField("next_cursor");
            try stream.write(next);
            try stream.endObject();
            try out.writeByte('\n');
        } else {
            try out.print("{t} ({d} total)\n", .{ section, array.count });
            for (options.cursor..end) |i| try renderRecord(out, null, section, data, bytes[i * stride ..][0..stride], i);
            if (next) |cursor| try out.print("# next_cursor: {d}\n", .{cursor});
        }
        return;
    }

    if (json) {
        try std.json.Stringify.value(.{
            .type = "m2",
            .magic = "MD20",
            .version = model.version,
            .layout = model.layout,
            .flags = model.flags,
            .skin_profiles = model.skinCount(),
            .counts = .{
                .bones = model.array(Section.bones.header()).count,
                .animations = model.array(Section.animations.header()).count,
                .particles = model.array(Section.particles.header()).count,
                .textures = model.array(Section.textures.header()).count,
            },
        }, .{}, out);
        try out.writeByte('\n');
    } else {
        try out.print("{s}: MD20 v{d} ({t}), flags 0x{x}\n", .{ options.path, model.version, model.layout, model.flags });
        for (std.enums.values(Section)) |section| {
            try out.print("  {t}: {d}\n", .{ section, model.array(section.header()).count });
        }
        try out.print("  Skin profiles: {d} declared (use deps to list dependencies)\n", .{model.skinCount()});
    }
}

fn renderRecord(out: *std.Io.Writer, json: ?*std.json.Stringify, section: Section, data: []const u8, record: []const u8, i: usize) !void {
    switch (section) {
        .bones => {
            const key = bin.read(i32, record, 0);
            const flags = bin.read(u32, record, 4);
            const parent = bin.read(i16, record, 8);
            if (json) |j| try j.write(.{ .index = i, .key_bone = key, .flags = flags, .parent = parent }) else try out.print("  [{d}] key bone {d}, parent {d}, flags 0x{x}\n", .{ i, key, parent, flags });
        },
        .animations => {
            const id = bin.read(u16, record, 0);
            const variation = bin.read(u16, record, 2);
            const duration = bin.read(u32, record, 4);
            if (json) |j| try j.write(.{ .index = i, .id = id, .variation = variation, .duration_ms = duration }) else try out.print("  [{d}] animation {d}, variation {d}, {d} ms\n", .{ i, id, variation, duration });
        },
        .particles => {
            const id = bin.read(u32, record, 0);
            const flags = bin.read(u32, record, 4);
            const texture = bin.read(u16, record, 0x16);
            const emitter = record[0x28];
            if (json) |j| try j.write(.{ .index = i, .id = id, .flags = flags, .texture_raw = texture, .emitter_type = emitter }) else try out.print("  [{d}] particle {d}, emitter {d}, texture field 0x{x}, flags 0x{x}\n", .{ i, id, emitter, texture, flags });
        },
        .textures => {
            const kind = bin.read(u32, record, 0);
            const flags = bin.read(u32, record, 4);
            const path = try md20.readPath(data, record, 8);
            if (json) |j| try j.write(.{ .index = i, .type = kind, .flags = flags, .path = path }) else try out.print("  [{d}] type {d}, flags 0x{x}: {s}\n", .{ i, kind, flags, path });
        },
    }
}
