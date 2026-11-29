//! Home view: a compact, mobile-style column. The title and tagline sit at the
//! top, the game actions are full-width buttons stacked above the bottom edge,
//! and the realm the launch will use sits in the bottom-left corner as small
//! secondary text.
//!
//! While assets are updating, the launch button is replaced by a progress bar
//! and a Cancel button. Change Realm is unavailable in that state; closing the
//! window still quits, and both paths cancel the background task.

const std = @import("std");
const gui = @import("gui");

const app_mod = @import("app.zig");
const client = @import("client.zig");
const game = @import("game.zig");
const log = @import("log.zig");
const mpq = @import("mpq.zig");
const patcher = @import("patcher.zig");

const App = app_mod.App;

/// Height of the action buttons. Generous enough to read as a phone launcher
/// button instead of a dialog control.
const action_height = 48;

pub fn build(app: *App) void {
    const window = app.window;

    // Header: the product name and a tagline picked for this start.
    window.container(.{
        .sizing = .grow_width,
        .gap = 2,
        .direction = .top_to_bottom,
        .alignment = .{ .x = .center },
    });
    _ = window.addLabel(.{ .text = "Arenacraft Launcher", .font = .title, .wrap = .none });
    _ = window.addLabel(.{ .text = app.tagline, .font = .small, .wrap = .none });
    window.endContainer();

    // Keep the actions on the bottom edge, like a phone's home screen.
    window.spacer(.top_to_bottom);

    // Actions, stacked vertically and sharing the full width.
    window.container(.{
        .sizing = .grow_width,
        .gap = 10,
        .direction = .top_to_bottom,
    });

    const snapshot = app.updateSnapshot();
    if (snapshot.phase != .idle) {
        var text_buffer: [96]u8 = undefined;
        app.update_status = window.addLabel(.{
            .text = updateText(&text_buffer, snapshot),
            .font = .small,
            .wrap = .none,
            .sizing = .grow_width,
        });
        const progress = window.addProgress(.{ .sizing = .fixedHeight(24) });
        app.update_progress = progress;
        applyProgress(progress, snapshot);

        _ = window.addButton(.{
            .text = "Cancel Download",
            .sizing = .fixedHeight(action_height),
            .onClick = .bind(app, onCancelUpdate),
        });
    } else {
        _ = window.addButton(.{
            .text = "Launch Game",
            .sizing = .fixedHeight(action_height),
            .onClick = .bind(app, onLaunch),
        });
        _ = window.addButton(.{
            .text = "Change Realm",
            .sizing = .fixedHeight(action_height),
            .onClick = .bind(app, onChangeRealm),
        });
        _ = window.addButton(.{
            .text = "Quit",
            .sizing = .fixedHeight(action_height),
            .onClick = .bind(app, onQuit),
        });
    }
    window.endContainer();

    // Footer: the realm the launch will connect to, then the PTR opt-in at the
    // far edge. The labels use `.wrap = .none`, so a long address is clipped
    // instead of breaking onto a second line; the spacer keeps the checkbox
    // right aligned whatever the host length.
    window.container(.{
        .sizing = .grow_width,
        .gap = 4,
        .direction = .left_to_right,
        .alignment = .{ .y = .center },
    });
    _ = window.addLabel(.{ .text = "realm:", .font = .small, .wrap = .none });
    _ = window.addLabel(.{ .text = app.realms.activeHost(), .font = .small_bold, .wrap = .none });
    window.spacer(.left_to_right);

    // Work-in-progress assets are an Arenacraft-realm feature, so the box is
    // disabled (and stays off) on every other logon server. It is also frozen
    // while an update runs: the download owns the patch files, and a toggle
    // now would race the install rename.
    app.ptr_checkbox = window.addCheckbox(.{
        .text = "PTR",
        .checked = app.ptr_selected,
        .enabled = patcher.isArenacraftRealm(app.realms.activeHost()) and snapshot.phase == .idle,
        .onToggle = .bind(app, onTogglePtr),
    });
    window.endContainer();
}

fn onTogglePtr(app: *App) void {
    const checkbox = app.ptr_checkbox orelse return;
    app.setPtrSelected(app.window.checkboxChecked(checkbox));
}

fn onChangeRealm(app: *App) void {
    app.showView(.realms);
}

fn onLaunch(app: *App) void {
    // The update view has no Launch button, but a queued click or a future
    // keyboard path must not start a second job.
    if (app.updateSnapshot().phase != .idle) return;

    // Nothing is written at startup, so a fresh installation gets its file
    // here even if the player never opened the switcher.
    if (!app.writeRealms()) return;

    const our_realm = patcher.isArenacraftRealm(app.realms.activeHost());
    std.log.info("launch requested: realm {s} ({s}), PTR assets {s}", .{
        app.realms.activeHost(),
        if (our_realm) "ours" else "foreign",
        if (app.ptr_selected) "on" else "off",
    });

    // Patch archives are the work-in-progress set: only an Arenacraft realm
    // with the PTR box ticked may run them. Every other case behaves like a
    // foreign realm - no backend contact, and the client must not load our
    // custom DBCs/assets.
    if (!our_realm or !app.ptr_selected) {
        std.log.info("custom assets are not selected; skipping the asset update", .{});
        if (!app.syncPatchState()) return;
        launchNow(app);
        return;
    }

    startUpdate(app);
}

fn startUpdate(app: *App) void {
    // A previous update may have finished without its group being reaped.
    app.window.cancelTasks();

    app.beginUpdate();
    app.showView(.home);

    app.window.spawn(runUpdate, .{app}) catch |err| {
        _ = app.takeUpdateResult();
        app.showView(.home);
        app_mod.alert(.critical, "Could not start the asset update ({s}).", .{@errorName(err)});
    };
}

fn onCancelUpdate(app: *App) void {
    app.cancelUpdate();
}

fn onQuit(app: *App) void {
    app.window.close();
}

fn launchNow(app: *App) void {
    const outcome = game.launchWow(app_mod.allocator, app.install_dir) catch unreachable;

    switch (outcome) {
        .started => app.window.close(),
        .failed => |text| {
            defer app_mod.allocator.free(text);
            gui.showMessage(.critical, app_mod.title, text);
        },
    }
}

// -- Update worker ---------------------------------------------------------

fn runUpdate(app: *App) std.Io.Cancelable!void {
    const allocator = app_mod.allocator;
    const io = app.io;

    var dir = app.openDataDir() catch |err| {
        if (err == error.Canceled) return error.Canceled;
        finishFailure(app, .prepare, null, err);
        return;
    };
    defer dir.close(io);

    patcher.cleanupTemps(io, dir);
    std.log.info("update check: data dir {s}/Data", .{app.install_dir});

    const expected_d = app.backend_client.fetchManifestText(.d) catch |err| {
        if (err == error.Canceled) return error.Canceled;
        finishFailure(app, .manifest, .d, err);
        return;
    };
    defer allocator.free(expected_d);

    const expected_r = app.backend_client.fetchManifestText(.r) catch |err| {
        if (err == error.Canceled) return error.Canceled;
        finishFailure(app, .manifest, .r, err);
        return;
    };
    defer allocator.free(expected_r);

    var candidates: [patcher.patches.len]?patcher.Candidate = @splat(null);
    for (patcher.patches, 0..) |patch, index| {
        const expected = expectedFor(patch, expected_d, expected_r);
        candidates[index] = patcher.findUpToDate(allocator, io, dir, patch, expected) catch |err| {
            if (err == error.Canceled) return error.Canceled;
            finishFailure(app, .check_local, patch, err);
            return;
        };
        std.log.info("update check: {s} is {s}", .{
            patcher.displayName(patch),
            if (candidates[index] == null) "missing or stale" else "up to date",
        });
    }

    const stale = staleCount(candidates);
    if (stale == 0) {
        activateCandidates(app, io, dir, candidates) catch return;
        finishSuccess(app);
        return;
    }
    std.log.info("update check: {d} of {d} archives need a download", .{ stale, patcher.patches.len });

    var committed = false;
    defer if (!committed) patcher.cleanupTemps(io, dir);

    // Stage every stale archive first. Only after both verify do we replace
    // the active files, so a failed second download cannot leave a new DBC set
    // next to an old resource set.
    for (patcher.patches, 0..) |patch, index| {
        if (candidates[index] != null) continue;

        const expected = expectedFor(patch, expected_d, expected_r);
        var stage: app_mod.UpdateStage = .download;
        downloadOne(app, io, dir, patch, expected, &stage) catch |err| {
            if (err == error.Canceled) return error.Canceled;
            finishFailure(app, stage, patch, err);
            return;
        };
    }

    app.setUpdateInstalling();
    postProgress(app);

    for (patcher.patches, 0..) |patch, index| {
        if (candidates[index]) |candidate| {
            patcher.activate(io, dir, candidate) catch |err| {
                if (err == error.Canceled) return error.Canceled;
                finishFailure(app, .install, patch, err);
                return;
            };
        } else {
            patcher.install(io, dir, patch) catch |err| {
                if (err == error.Canceled) return error.Canceled;
                finishFailure(app, .install, patch, err);
                return;
            };
        }
    }

    committed = true;
    finishSuccess(app);
}

fn expectedFor(patch: client.Patch, expected_d: []const u8, expected_r: []const u8) []const u8 {
    return switch (patch) {
        .d => expected_d,
        .r => expected_r,
    };
}

fn staleCount(candidates: [patcher.patches.len]?patcher.Candidate) usize {
    var count: usize = 0;
    for (candidates) |candidate| {
        if (candidate == null) count += 1;
    }
    return count;
}

fn downloadOne(
    app: *App,
    io: std.Io,
    dir: std.Io.Dir,
    patch: client.Patch,
    expected_manifest: []const u8,
    stage: *app_mod.UpdateStage,
) !void {
    const allocator = app_mod.allocator;

    stage.* = .download;

    {
        var file = try patcher.createTemp(io, dir, patch);
        defer file.close(io);

        var buffer: [64 * 1024]u8 = undefined;
        var writer = file.writer(io, &buffer);
        var progress = ProgressContext{ .app = app, .patch = patch };

        app.setUpdateDownloading(patch, 0, 0);
        postProgress(app);

        try app.backend_client.downloadPatchWithProgress(
            patch,
            &writer.interface,
            .{ .ctx = &progress, .callback = reportProgress },
        );
        try file.sync(io);
    }

    // Close the write handle before reopening the archive below. On Windows an
    // open-for-write handle can make the second handle see stale/partial data,
    // which previously showed up as a bogus ManifestMismatch.
    stage.* = .verify;
    const actual = try mpq.readEmbeddedFile(
        allocator,
        io,
        dir,
        patcher.tempName(patch),
        patcher.manifestName(patch),
    );
    defer allocator.free(actual);

    if (!std.mem.eql(u8, actual, expected_manifest)) {
        std.log.err("patch {s}: downloaded archive does not embed the manifest the server reported", .{
            patcher.displayName(patch),
        });
        std.log.err("  downloaded {s}: {d} bytes, starts '{s}'", .{
            patcher.manifestName(patch),
            actual.len,
            patcher.firstLine(actual),
        });
        std.log.err("  server {s}: {d} bytes, starts '{s}'", .{
            patcher.manifestName(patch),
            expected_manifest.len,
            patcher.firstLine(expected_manifest),
        });
        if (firstDifference(actual, expected_manifest)) |offset| {
            std.log.err("  first difference at byte {d}", .{offset});
        }
        return error.ManifestMismatch;
    }

    std.log.info("patch {s}: downloaded archive verified", .{patcher.displayName(patch)});
}

/// Byte offset of the first difference between two manifests, or null when one
/// is a prefix of the other (the lengths are logged separately).
fn firstDifference(a: []const u8, b: []const u8) ?usize {
    const common = @min(a.len, b.len);
    for (a[0..common], b[0..common], 0..) |x, y, index| {
        if (x != y) return index;
    }
    return null;
}

fn activateCandidates(
    app: *App,
    io: std.Io,
    dir: std.Io.Dir,
    candidates: [patcher.patches.len]?patcher.Candidate,
) !void {
    for (patcher.patches, 0..) |patch, index| {
        if (candidates[index]) |candidate| {
            patcher.activate(io, dir, candidate) catch |err| {
                if (err == error.Canceled) return error.Canceled;
                finishFailure(app, .install, patch, err);
                return err;
            };
        }
    }
}

const ProgressContext = struct {
    app: *App,
    patch: client.Patch,
    last_report: u64 = 0,
};

fn reportProgress(raw: ?*anyopaque, done: u64, total: u64) void {
    const context: *ProgressContext = @ptrCast(@alignCast(raw orelse return));
    context.app.setUpdateDownloading(context.patch, done, total);

    // A chunk callback fires often on a fast connection; keep the GUI message
    // queue bounded without making the bar look frozen.
    const first = context.last_report == 0;
    const finished = total != 0 and done >= total;
    if (first or finished or done - context.last_report >= 128 * 1024) {
        context.last_report = done;
        postProgress(context.app);
    }
}

fn postProgress(app: *App) void {
    app.window.dispatcher().post(.bind(app, onUpdateProgress)) catch {};
}

fn onUpdateProgress(app: *App) void {
    const snapshot = app.updateSnapshot();
    // A fast download can queue progress posts while the worker already moved
    // on to installing/done; still apply the last value so the bar does not
    // stay empty for the whole update.
    if (snapshot.phase == .idle) return;

    if (app.update_progress) |progress| applyProgress(progress, snapshot);
    if (app.update_status) |label| {
        var text_buffer: [96]u8 = undefined;
        app.window.setLabelText(label, updateText(&text_buffer, snapshot));
    }
}

fn applyProgress(progress: *gui.Progress, snapshot: app_mod.UpdateSnapshot) void {
    if (snapshot.total == 0) {
        progress.setMarquee(true);
        return;
    }

    progress.setMarquee(false);
    const per_mille: u64 = @min(1000, snapshot.done * 1000 / snapshot.total);
    progress.setValue(@intCast(per_mille));
}

fn updateText(buffer: []u8, snapshot: app_mod.UpdateSnapshot) []const u8 {
    return switch (snapshot.phase) {
        .idle => "",
        .checking => "Checking for asset updates...",
        .downloading => if (snapshot.total == 0)
            std.fmt.bufPrint(buffer, "Downloading {s}...", .{patcher.displayName(snapshot.patch)}) catch "Downloading assets..."
        else
            std.fmt.bufPrint(
                buffer,
                "Downloading {s}... {d}%",
                .{ patcher.displayName(snapshot.patch), snapshot.done * 100 / snapshot.total },
            ) catch "Downloading assets...",
        .installing => "Installing assets...",
        .done => "Finishing...",
    };
}

fn finishSuccess(app: *App) void {
    app.finishUpdate(null);
    app.window.dispatcher().post(.bind(app, onUpdateFinished)) catch {};
}

fn finishFailure(app: *App, stage: app_mod.UpdateStage, patch: ?client.Patch, err: anyerror) void {
    std.log.err("update failed while {s} ({s}): {s}", .{
        @tagName(stage),
        if (patch) |p| patcher.displayName(p) else "patch set",
        @errorName(err),
    });
    app.finishUpdate(.{ .stage = stage, .patch = patch, .err = err });
    app.window.dispatcher().post(.bind(app, onUpdateFinished)) catch {};
}

fn onUpdateFinished(app: *App) void {
    const result = app.takeUpdateResult();
    app.showView(.home);

    if (result.failure) |failure| {
        showUpdateFailure(failure);
        return;
    }

    launchNow(app);
}

fn showUpdateFailure(failure: app_mod.UpdateFailure) void {
    const stage = switch (failure.stage) {
        .prepare => "opening the game folder",
        .manifest => "asking the update server for the patch manifest",
        .check_local => "reading the local patch files",
        .download => "downloading the patch",
        .verify => "checking the downloaded patch",
        .install => "replacing the old patch file",
    };

    const hint = switch (failure.err) {
        error.AccessDenied, error.PermissionDenied, error.ReadOnlyFileSystem => "Windows denied writing to the game folder.\n\n" ++
            "Check that the Data folder is not read-only. If the game is in Program Files, " ++
            "move it somewhere writable or start the launcher as administrator.",
        error.BackendError, error.ConnectionClosed, error.ReadFailed => "The update server could not be reached or closed the connection.",
        error.ManifestMismatch => "The downloaded patch did not match the server's manifest.",
        error.NotAnArchive, error.Truncated, error.InvalidTables => "The local or downloaded patch file appears to be corrupt.",
        error.FileNotFound, error.NotDir => "The game folder has no Data directory.",
        else => "The launcher could not update the Arenacraft assets.",
    };

    var buffer: [1536]u8 = undefined;
    const patch = if (failure.patch) |p| patcher.displayName(p) else "the patch set";
    const text = std.fmt.bufPrint(
        &buffer,
        "Arenacraft could not update its game assets.\n\n" ++
            "While {s} ({s}).\n\n{s}\n\n({s})\n\n" ++
            "Details were written to {s} next to the game.\n\n" ++
            "The game was not started. You can retry, or switch to another realm.",
        .{ stage, patch, hint, @errorName(failure.err), log.file_name },
    ) catch "Arenacraft could not update its game assets.\n\nYou can retry, or switch to another realm.";
    app_mod.alert(.critical, "{s}", .{text});
}
