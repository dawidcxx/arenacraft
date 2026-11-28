//! `ac dbc-overlay` - upserts the repository's DBC overrides into a directory.
//!
//! The overlays themselves live as `*.zon` files next to this file; the build
//! pastes them into the generated `overlays` module (see `zig-build/Src.zig`).
//! The C ABI below is what `Cli.cpp` calls with the parsed target directory.

const std = @import("std");

const apply = @import("apply.zig");

/// Applies all compiled-in overlays to `target_directory`. Returns 0 on
/// success, 1 on an I/O/format error and 2 when called without a directory.
pub export fn dbcOverlayRun(target_directory: ?[*:0]const u8) c_int {
    const target = target_directory orelse {
        std.log.err("dbc-overlay: no target directory", .{});
        return 2;
    };

    var threaded: std.Io.Threaded = .init_single_threaded;
    defer threaded.deinit();
    const io = threaded.io();

    const summary = apply.run(io, std.heap.smp_allocator, std.mem.span(target)) catch |err| {
        std.log.err("dbc-overlay stopped: {s}", .{@errorName(err)});
        return 1;
    };

    std.log.info("dbc-overlay: {d} file(s), {d} updated, {d} inserted", .{
        summary.files, summary.updated, summary.inserted,
    });
    return 0;
}
