//! `std.log` plumbing for the launcher.
//!
//! The launcher is a GUI-subsystem Windows binary, so stderr is invisible
//! unless it is built with `-Dconsole-window=true` (or run under wine, which
//! forwards it to the launching terminal). Every line therefore also goes to
//! `Arenacraft-launcher.log` in the installation directory, truncated once per
//! start, so a bug report can just attach that file.
//!
//! `std_options` in `main.zig` routes `std.log` here. `open` is called as soon
//! as the install directory is known; before that (or when the file cannot be
//! created) lines only go to stderr and the launcher keeps working.

const std = @import("std");

/// Created next to `Wow.exe` at startup.
pub const file_name = "Arenacraft-launcher.log";

/// One formatted line must fit here; longer messages are cut off.
const max_line = 2048;

const Sink = struct {
    io: std.Io,
    file: std.Io.File,
};

/// Serializes writes from the GUI thread and the update worker. The debug io is
/// a stable global, so it can guard the sink even before one exists.
var mutex: std.Io.Mutex = .init;
var sink: ?Sink = null;

/// Start logging to `<dir>/Arenacraft-launcher.log`, replacing any previous
/// run's file. A failure to create the file is reported on stderr only.
pub fn open(io: std.Io, dir: std.Io.Dir, path: []const u8) void {
    const file = dir.createFile(io, file_name, .{ .truncate = true }) catch |err| {
        std.log.warn("cannot create {s} ({s}); logging to stderr only", .{ path, @errorName(err) });
        return;
    };

    mutex.lockUncancelable(std.Options.debug_io);
    sink = .{ .io = io, .file = file };
    mutex.unlock(std.Options.debug_io);

    std.log.info("log file: {s}", .{path});
}

/// Flush and drop the file sink. Missing `close` is harmless: the OS closes the
/// handle at process exit.
pub fn close() void {
    std.log.info("launcher exiting", .{});

    mutex.lockUncancelable(std.Options.debug_io);
    const previous = sink orelse {
        mutex.unlock(std.Options.debug_io);
        return;
    };
    sink = null;
    mutex.unlock(std.Options.debug_io);

    previous.file.close(previous.io);
}

/// `std_options.logFn`: stderr plus the log file when one is open.
pub fn logFn(
    comptime level: std.log.Level,
    comptime scope: @EnumLiteral(),
    comptime format: []const u8,
    args: anytype,
) void {
    std.log.defaultLog(level, scope, format, args);

    const io = std.Options.debug_io;
    mutex.lockUncancelable(io);
    defer mutex.unlock(io);

    const log_sink = sink orelse return;

    var buffer: [max_line]u8 = undefined;
    var writer: std.Io.Writer = .fixed(&buffer);
    writer.writeAll(level.asText()) catch {};
    writer.writeAll(": ") catch {};
    if (scope != .default) writer.print("({t}): ", .{scope}) catch {};
    writer.print(format ++ "\n", args) catch {};
    log_sink.file.writeStreamingAll(log_sink.io, writer.buffered()) catch {};
}
