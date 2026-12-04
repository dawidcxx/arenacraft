const std = @import("std");
const asset = @import("asset.zig");
const bin = @import("binary.zig");
const md20 = @import("md20.zig");
pub const Expansion = @import("../../builds.zig").Expansion;

pub const Options = struct { path: []const u8, expansion: ?Expansion = null };

const Kind = enum { skin, texture, animation, physics, skeleton, bone, particle_geometry, particle_recursion };
const Source = enum { stored_path, inferred_path, file_id };
const Dependency = struct {
    kind: Kind,
    source: Source,
    path: ?[]const u8 = null,
    file_id: ?u32 = null,
};

const Chunk = enum { MD21, SFID, TXID, AFID, BFID, PFID, SKID, GPID, RPID, PFDC };
const Chunks = std.EnumArray(Chunk, ?[]const u8);

pub fn run(io: std.Io, arena: std.mem.Allocator, out: *std.Io.Writer, options: Options, json: bool) !void {
    try asset.requireExtension(options.path);
    const data = try std.Io.Dir.cwd().readFileAlloc(io, options.path, arena, asset.file_limit);
    const is_md20 = std.mem.startsWith(u8, data, "MD20");
    const expansion = options.expansion orelse if (is_md20) switch (try md20.readVersion(data)) {
        264 => Expansion.wotlk,
        265...271 => .cata,
        272 => .mop,
        else => .legion,
    } else .legion;
    const chunked = expansion == .legion and !is_md20;
    const chunks: Chunks = if (chunked) try readChunks(data) else .initFill(null);
    const model = if (chunked) chunks.get(.MD21) orelse return error.MissingMd21Chunk else data;
    const version = try md20.readVersion(model);
    const compatible = switch (expansion) {
        .wotlk => version == 264,
        .cata => version >= 265 and version <= 272,
        .mop => version == 272,
        .legion => version >= 272 and version <= 274,
    };
    if (!compatible) return error.ExpansionLayoutMismatch;

    var dependencies: std.ArrayList(Dependency) = .empty;
    try collect(arena, &dependencies, std.fs.path.stem(options.path), model, version, expansion, chunks);
    if (json) {
        try std.json.Stringify.value(.{
            .parser = expansion,
            .magic = if (chunked) "MD21" else "MD20",
            .version = version,
            .dependencies = dependencies.items,
        }, .{ .emit_null_optional_fields = false }, out);
        try out.writeByte('\n');
    } else {
        try out.print("{s}: {s} v{d} ({t} parser)\n", .{ options.path, if (chunked) "MD21" else "MD20", version, expansion });
        for (dependencies.items) |dependency| {
            if (dependency.path) |path| {
                try out.print("  {t} ({t}): {s}\n", .{ dependency.kind, dependency.source, path });
            } else {
                try out.print("  {t} (file ID): {d}\n", .{ dependency.kind, dependency.file_id.? });
            }
        }
    }
}

fn readChunks(data: []const u8) !Chunks {
    var chunks: Chunks = .initFill(null);
    var remaining = data;
    while (remaining.len != 0) {
        if (remaining.len < 8) return error.TruncatedM2Chunk;
        const size = bin.read(u32, remaining, 4);
        if (size > remaining.len - 8) return error.TruncatedM2Chunk;
        if (std.meta.stringToEnum(Chunk, remaining[0..4])) |chunk| {
            if (chunks.get(chunk) != null) return error.DuplicateM2Chunk;
            chunks.set(chunk, remaining[8..][0..size]);
        }
        remaining = remaining[8 + @as(usize, size) ..];
    }
    return chunks;
}

fn collect(a: std.mem.Allocator, deps: *std.ArrayList(Dependency), stem: []const u8, model: []const u8, version: u32, expansion: Expansion, chunks: Chunks) !void {
    if (chunks.get(.SFID)) |ids| {
        try addFileIds(a, deps, .skin, ids, 4, 0);
    } else {
        const views = bin.read(u32, model, 0x44);
        if (views > 100) return error.InvalidSkinProfileCount;
        for (0..views) |i| try deps.append(a, .{
            .kind = .skin,
            .source = .inferred_path,
            .path = try std.fmt.allocPrint(a, "{s}{d:0>2}.skin", .{ stem, i }),
        });
    }

    const texture_ids = chunks.get(.TXID) orelse &.{};
    try addFileIds(a, deps, .texture, texture_ids, 4, 0);
    const textures = try bin.Array.readAt(model, 0x50).bytes(model, 16, md20.header_size);
    for (0..textures.len / 16) |i| {
        if (hasFileId(texture_ids, i)) continue;
        try addPath(a, deps, .texture, try md20.readPath(model, textures[i * 16 ..][0..16], 8));
    }

    if (chunks.get(.AFID)) |ids| {
        try addFileIds(a, deps, .animation, ids, 8, 4);
    } else if (chunks.get(.SKID) == null) {
        const sequences = try bin.Array.readAt(model, 0x1c).bytes(model, 64, md20.header_size);
        for (0..sequences.len / 64) |i| {
            const seq = sequences[i * 64 ..][0..64];
            // Embedded sequences and aliases do not have their own external file.
            if (bin.read(u32, seq, 12) & 0x60 != 0) continue;
            try deps.append(a, .{
                .kind = .animation,
                .source = .inferred_path,
                .path = try std.fmt.allocPrint(a, "{s}{d:0>4}-{d:0>2}.anim", .{ stem, bin.read(u16, seq, 0), bin.read(u16, seq, 2) }),
            });
        }
    }

    const flags = bin.read(u32, model, 0x10);
    if (chunks.get(.PFID)) |ids| {
        try addSingleId(a, deps, .physics, ids);
    } else if (chunks.get(.PFDC) == null and (expansion == .mop or expansion == .legion) and flags & 0x20 != 0) {
        try deps.append(a, .{
            .kind = .physics,
            .source = .inferred_path,
            .path = try std.fmt.allocPrint(a, "{s}.phys", .{stem}),
        });
    }
    if (chunks.get(.SKID)) |ids| try addSingleId(a, deps, .skeleton, ids);
    if (chunks.get(.BFID)) |ids| try addFileIds(a, deps, .bone, ids, 4, 0);

    const geometry_ids = chunks.get(.GPID) orelse &.{};
    const recursion_ids = chunks.get(.RPID) orelse &.{};
    try addFileIds(a, deps, .particle_geometry, geometry_ids, 4, 0);
    try addFileIds(a, deps, .particle_recursion, recursion_ids, 4, 0);
    const stride = md20.particleStrideFor(version, flags);
    const particles = try bin.Array.readAt(model, 0x128).bytes(model, stride, md20.header_size);
    for (0..particles.len / stride) |i| {
        const particle = particles[i * stride ..][0..stride];
        if (!hasFileId(geometry_ids, i)) try addPath(a, deps, .particle_geometry, try md20.readPath(model, particle, 0x18));
        if (!hasFileId(recursion_ids, i)) try addPath(a, deps, .particle_recursion, try md20.readPath(model, particle, 0x20));
    }
}

fn addPath(a: std.mem.Allocator, deps: *std.ArrayList(Dependency), kind: Kind, path: []const u8) !void {
    if (path.len != 0) try deps.append(a, .{ .kind = kind, .source = .stored_path, .path = path });
}

fn addSingleId(a: std.mem.Allocator, deps: *std.ArrayList(Dependency), kind: Kind, ids: []const u8) !void {
    if (ids.len != 4) return error.InvalidM2DependencyChunk;
    try addFileIds(a, deps, kind, ids, 4, 0);
}

fn addFileIds(a: std.mem.Allocator, deps: *std.ArrayList(Dependency), kind: Kind, ids: []const u8, stride: usize, offset: usize) !void {
    if (ids.len % stride != 0) return error.InvalidM2DependencyChunk;
    for (0..ids.len / stride) |i| {
        const id = bin.read(u32, ids, i * stride + offset);
        if (id != 0) try deps.append(a, .{ .kind = kind, .source = .file_id, .file_id = id });
    }
}

fn hasFileId(ids: []const u8, index: usize) bool {
    return index < ids.len / 4 and bin.read(u32, ids, index * 4) != 0;
}
