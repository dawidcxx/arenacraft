//! Entry point: startup and the window.
//!
//! The window is a Windows GUI (subsystem) binary, so failures before the
//! window exists are reported with a message box instead of stderr. Views and
//! their callbacks live in `app.zig`, `home_view.zig` and `realms_view.zig`.

const std = @import("std");
const gui = @import("gui");
const zio = @import("zio");

const app_mod = @import("app.zig");
const client_mod = @import("client.zig");
const install = @import("install.zig");
const log = @import("log.zig");
const patcher = @import("patcher.zig");
const realmlist = @import("realmlist.zig");

const allocator = app_mod.allocator;
const alert = app_mod.alert;

/// `std.log` goes to stderr and to `Arenacraft-launcher.log` (see `log.zig`).
/// Debug lines stay enabled in release builds on purpose: the launcher is a
/// small GUI app whose only forensic artifact is that file.
pub const std_options: std.Options = .{
    .log_level = .debug,
    .logFn = log.logFn,
};

pub fn main() void {
    // zio implements std.Io on IOCP (including Wine), unlike std's own Windows
    // Threaded implementation, whose AFD path rejects SO_REUSE_UNICASTPORT and
    // whose hosts lookup crashes on Wine.
    var runtime = zio.Runtime.init(allocator, .{
        // The launcher GUI thread blocks in the Win32 message loop, so it
        // cannot also pump zio's event loop. Keep every executor on background
        // threads and leave the main thread to the window.
        .enable_main_executor = false,
        .executors = .exact(1),
    }) catch |err| {
        alert(.critical, "Could not start the launcher I/O runtime ({s}).", .{@errorName(err)});
        return;
    };
    defer runtime.deinit();
    const io = runtime.io();

    const install_dir = install.dir(io, allocator) catch |err| {
        if (err == error.OutOfMemory) unreachable;
        alert(.critical, "Could not determine where Arenacraft is installed ({s}).", .{@errorName(err)});
        return;
    };
    defer allocator.free(install_dir);

    // The installation handle stays with main; `Client` only borrows it.
    var game_dir = std.Io.Dir.cwd().openDir(io, install_dir, .{ .iterate = true }) catch |err| {
        if (err == error.OutOfMemory) unreachable;
        alert(.critical, "Could not open the game folder:\n\n{s}\n\n{s}", .{ install_dir, @errorName(err) });
        return;
    };
    defer game_dir.close(io);

    // Log into the game folder: the launcher already needs it writable to
    // install patches, and it is the one place a player can always find.
    var log_path_buffer: [std.fs.max_path_bytes]u8 = undefined;
    const log_path = std.fmt.bufPrint(
        &log_path_buffer,
        "{s}{c}{s}",
        .{ install_dir, std.fs.path.sep, log.file_name },
    ) catch log.file_name;
    log.open(io, game_dir, log_path);
    defer log.close();

    std.log.info("Arenacraft launcher starting", .{});
    std.log.info("install dir: {s}", .{install_dir});
    std.log.info("backend: {s}:{d} (built into this executable)", .{
        app_mod.backend.host,
        app_mod.backend.port,
    });

    var client = realmlist.Client.init(io, allocator, game_dir) catch |err| {
        if (err == error.OutOfMemory) unreachable;
        alert(.critical, "Could not inspect the game folder for realmlist.wtf ({s}).", .{@errorName(err)});
        return;
    };
    defer client.deinit();

    var realms = client.load(io) catch |err| {
        if (err == error.OutOfMemory) unreachable;
        alert(.critical, "Could not read the realm list ({s}).", .{@errorName(err)});
        return;
    };
    defer realms.deinit();

    realms.ensurePresets() catch unreachable;
    std.log.info("active realm: {s}", .{realms.activeHost()});

    const window = gui.createWindow(.{
        .io = io,
        .title = app_mod.title,
        .size = .{ .width = 360, .height = 520 },
        .min_size = .{ .width = 320, .height = 460 },
    }) catch |err| {
        if (err == error.OutOfMemory) unreachable;
        alert(.critical, "Could not create the launcher window ({s}).", .{@errorName(err)});
        return;
    };
    defer window.deinit();

    // `window`, `client` and `realms` outlive the callbacks: `gui.run` keeps
    // this stack frame alive. The app borrows them; `main` still owns them and
    // deinits them below in reverse order.
    var app = app_mod.App{
        .io = io,
        .window = window,
        .backend_client = client_mod.Client.init(io, allocator, app_mod.backend),
        .install_dir = install_dir,
        .client = &client,
        .realms = &realms,
        // The custom assets are the point of our realm, so the PTR opt-in
        // starts ticked there. A foreign realm cannot use them at all.
        .ptr_selected = patcher.isArenacraftRealm(realms.activeHost()),
        .tagline = app_mod.pickTagline(io),
    };
    // The switcher's uncommitted draft is owned by the app, not by `main`.
    defer app.deinit();

    // Make the patch namespace match the realm loaded from realmlist.wtf even
    // before the player presses Launch, so a direct Wow.exe start cannot pick
    // up Arenacraft's patches on a foreign realm (and vice versa).
    _ = app.syncPatchState();

    app.showView(.home);
    gui.run();
}
