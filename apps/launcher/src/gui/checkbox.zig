//! Checkbox widget.
//!
//! A native Win32 `BUTTON` with `BS_AUTOCHECKBOX`, so Windows draws the box,
//! handles keyboard toggling and greys the label when disabled. `Checkbox` is an
//! opaque handle: launcher code never sees the `HWND`.
//!
//! `onToggle` fires after the control has already flipped its own state, so the
//! handler reads it with `Window.checkboxChecked` instead of receiving it.

const lib = @import("lib");
const c = lib.win32.c;

const geometry = @import("geometry.zig");
const layout = @import("layout.zig");
const Callback = @import("callback.zig").Callback;

pub const Options = struct {
    text: []const u8,
    /// Initial state. Defaults to unchecked, the safe choice.
    checked: bool = false,
    /// A disabled checkbox keeps its state but cannot be clicked.
    enabled: bool = true,
    onToggle: Callback,
    sizing: layout.Sizing = .{},
};

pub const Checkbox = struct {
    hwnd: c.HWND,
    callback: Callback,
    sizing: layout.Sizing,
    /// Measured label size, so `.fit` keeps the text fully visible next to the
    /// drawn box.
    text_size: geometry.Size = .{},
    rect: geometry.Rect = .{},

    /// Record the bounds computed by the layout pass. The window moves all
    /// controls in one `DeferWindowPos` batch afterwards.
    pub fn setRect(self: *Checkbox, rect: geometry.Rect) void {
        self.rect = rect;
    }
};
