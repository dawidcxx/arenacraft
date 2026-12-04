const std = @import("std");
const bin = @import("../../../assets/m2/binary.zig");
const asset = @import("../../../assets/m2/asset.zig");
const Skin = asset.Skin;
const v264 = @import("write_v264.zig");

const Units = struct {
    values: [2]i16 = undefined,
    len: usize = 0,

    fn slice(self: *const Units) []const i16 {
        return self.values[0..self.len];
    }

    fn indexFor(self: *Units, unit: i16) usize {
        if (std.mem.indexOfScalar(i16, self.slice(), unit)) |i| return i;
        const i = self.len;
        self.values[i] = unit;
        self.len += 1;
        return i;
    }
};

pub fn convertModel(arena: std.mem.Allocator, model: asset.Model, skin: ?Skin) ![]const u8 {
    const particles = try model.particles();
    const units = if (skin) |s| (try planSkin(s)).units else Units{};
    const out = try v264.writeModel(arena, model.data, units.slice());
    bin.write(u32, out, 0x10, model.flags & 0x1f);

    if (particles.len != 0) {
        const stride = model.particleStride();
        const offset = model.array(0x128).offset;
        const dest = out[offset..][0..particles.len];
        const count = particles.len / stride;
        for (0..count) |i| {
            const record = dest[i * v264.particle_stride ..][0..v264.particle_stride];
            @memcpy(record, particles[i * stride ..][0..v264.particle_stride]);
            record[0x28] = @min(record[0x28], 4);
            if (bin.read(u32, record, 4) & 0x10000000 != 0) {
                record[0x16] &= 0x1f;
                record[0x17] = 0;
            }
        }
        // Keep all following offsets unchanged when stripping the Cata tails.
        @memset(dest[count * v264.particle_stride ..], 0);
    }
    return out;
}

fn planSkin(source: Skin) !struct { max_bones: u32, units: Units } {
    const vertex_count = source.count(.vertices);
    const index_count = source.count(.indices);
    const submesh_count = source.count(.submeshes);
    if (source.count(.bones) != vertex_count) return error.SkinBoneVertexCountMismatch;

    var required_bones: u32 = 0;
    for (0..submesh_count) |i| {
        const sub = source.blocks.get(.submeshes)[i * 0x30 ..][0..0x30];
        const level: u32 = bin.read(u16, sub, 2);
        const vertex_start: u32 = bin.read(u16, sub, 4);
        const index_start: u64 = (@as(u64, level) << 16) + bin.read(u16, sub, 8);
        const indices = bin.read(u16, sub, 0x0a);
        if (vertex_start + bin.read(u16, sub, 6) > vertex_count) return error.SkinVertexRangeOutOfBounds;
        if (index_start + indices > index_count) return error.SkinIndexRangeOutOfBounds;
        if (indices % 3 != 0) return error.SkinIndicesNotTriangles;
        required_bones = @max(required_bones, bin.read(u16, sub, 0x0c));
    }

    const stock_max: u32 = for ([_]u32{ 21, 53, 64, 256 }) |n| {
        if (n >= required_bones) break n;
    } else return error.TooManySkinBones;
    const source_max = bin.read(u32, source.data, 0x2c);
    const max_bones = if (source_max == 0 or source_max < required_bones or
        vertex_count == 0 and index_count == 0 and submesh_count == 0 and source.count(.batches) == 0)
        stock_max
    else
        source_max;
    var units: Units = .{};
    for (0..source.count(.batches)) |i| {
        const batch = source.blocks.get(.batches)[i * 0x18 ..][0..0x18];
        const shader = bin.read(u16, batch, 2);
        if (shader >= 0x8000) return error.UnsupportedSkinShader;
        if (bin.read(u16, batch, 4) >= submesh_count) return error.SkinBatchSubmeshOutOfBounds;
        if (bin.read(u16, batch, 0x0e) > 1 and shader & 0x4000 != 0 and
            (shader >> 4) & 7 != 0 and shader & 7 != 0) return error.UnsupportedSkinMaterialOverride;
        _ = units.indexFor(textureUnit(shader));
    }
    return .{ .max_bones = max_bones, .units = units };
}

fn textureUnit(shader: u16) i16 {
    return if (shader & 0x80 != 0) -1 else 0;
}

pub fn convertSkin(arena: std.mem.Allocator, source: Skin) ![]const u8 {
    const plan = try planSkin(source);
    const out = try v264.writeSkin(arena, source, plan.max_bones);

    for (0..source.count(.submeshes)) |i| {
        const sub = out.blocks.get(.submeshes)[i * 0x30 ..][0..0x30];
        if (bin.read(u16, sub, 2) != 0) {
            @memset(sub[2..0x14], 0);
        } else if (sub[0x10] == 0) {
            sub[0x10] = 1;
        }
        sub[0x11] = 0;
    }

    for (0..source.count(.batches)) |i| {
        const batch = out.blocks.get(.batches)[i * 0x18 ..][0..0x18];
        const shader = bin.read(u16, batch, 2);
        const index = std.mem.indexOfScalar(i16, plan.units.slice(), textureUnit(shader)).?;
        bin.write(u16, batch, 2, 0);
        batch[0] &= 0x10;
        bin.write(u16, batch, 0x0e, 1);
        bin.write(u16, batch, 0x12, @intCast(index));
    }
    return out.data;
}
