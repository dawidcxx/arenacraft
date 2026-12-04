const std = @import("std");

pub const Model = @import("md20.zig").Model;
pub const Skin = @import("skin.zig").Skin;
pub const file_limit: std.Io.Limit = .limited(std.math.maxInt(u32));

pub const FileType = enum { m2, skin };

pub fn fileType(path: []const u8) !FileType {
    const extension = std.fs.path.extension(path);
    if (std.ascii.eqlIgnoreCase(extension, ".m2")) return .m2;
    if (std.ascii.eqlIgnoreCase(extension, ".skin")) return .skin;
    return error.UnsupportedAssetType;
}

pub fn requireExtension(path: []const u8) !void {
    if (try fileType(path) != .m2) return error.UnsupportedAssetType;
}
