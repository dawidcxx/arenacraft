const std = @import("std");

/// A decoded image with 8 bits per channel in RGBA order, top row first.
pub const Image = struct {
    width: u32,
    height: u32,
    rgba: []u8,

    pub fn pixels(self: Image) usize {
        return @as(usize, self.width) * self.height;
    }
};

/// Textures are loaded into memory whole, so reject absurd dimensions before
/// multiplying them out. 16k is already far beyond any 3.3.5 client texture.
pub const max_dimension: u32 = 16384;
pub const max_pixels: u32 = 1 << 26;

pub fn validateSize(width: u32, height: u32) !void {
    if (width == 0 or height == 0) return error.InvalidImageSize;
    if (width > max_dimension or height > max_dimension) return error.ImageTooLarge;
    if (@as(u64, width) * height > max_pixels) return error.ImageTooLarge;
    const bytes = @as(u64, width) * height * 4;
    if (bytes > std.math.maxInt(u32)) return error.ImageTooLarge;
}
