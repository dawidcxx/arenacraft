//! Progress bar widget.
//!
//! Backed by the native common-controls progress bar (`msctls_progress32`),
//! like the other widgets are backed by stock Win32 controls. The launcher uses
//! it in place of the launch button while assets update.

const lib = @import("lib");
const c = lib.win32.c;

const geometry = @import("geometry.zig");
const layout = @import("layout.zig");

pub const Options = struct {
    sizing: layout.Sizing = .{},
};

pub const Progress = struct {
    hwnd: c.HWND,
    sizing: layout.Sizing,
    rect: geometry.Rect = .{},

    /// Record the bounds computed by the layout pass.
    pub fn setRect(self: *Progress, rect: geometry.Rect) void {
        self.rect = rect;
    }

    pub fn setValue(self: *Progress, per_mille: u16) void {
        _ = c.SendMessageW(self.hwnd, c.PBM_SETPOS, @min(per_mille, range_max), 0);
    }

    /// An indeterminate bar for short phases (checking, installing).
    pub fn setMarquee(self: *Progress, enabled: bool) void {
        _ = c.SendMessageW(self.hwnd, c.PBM_SETMARQUEE, @intFromBool(enabled), 30);
    }
};

/// Width of the native progress range. Percentages are reported in per-mille
/// so a small update still moves visibly.
pub const range_max: u16 = 1000;
