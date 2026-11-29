//! Application state shared by the views and the helpers every view needs.
//!
//! The window shows one view at a time (`home_view`, `realms_view`). A view is
//! a function that declares its controls; switching destroys the previous
//! controls and records the other tree (`gui` replays the tree on resize).

const std = @import("std");
const gui = @import("gui");
const build_options = @import("build_options");

const config = @import("config.zig");
const client_mod = @import("client.zig");
const home_view = @import("home_view.zig");
const patcher = @import("patcher.zig");
const realmlist = @import("realmlist.zig");
const realms_view = @import("realms_view.zig");

pub const allocator = std.heap.smp_allocator;

pub const title = "Arenacraft Launcher";

/// Backend this executable was built against. The build option is validated at
/// compile time, so a malformed `-Dbackend` stops the build instead of shipping
/// a launcher that cannot reach anything.
pub const backend: config.Backend = config.parse(build_options.backend) catch |err| {
    @compileError("invalid -Dbackend '" ++ build_options.backend ++ "': " ++ @errorName(err));
};

/// Which view the window currently shows.
pub const View = enum { home, realms };

/// Where the launch-time patch update currently is. `done` is a one-shot state
/// the GUI reads before returning to `idle` or launching the game.
pub const UpdatePhase = enum { idle, checking, downloading, installing, done };

/// Which operation failed. Kept separate from `anyerror` so the message can
/// name the step in player terms.
pub const UpdateStage = enum {
    prepare,
    manifest,
    check_local,
    download,
    verify,
    install,
};

pub const UpdateFailure = struct {
    stage: UpdateStage,
    patch: ?client_mod.Patch = null,
    err: anyerror,
};

/// Progress shared between the update worker and the GUI thread. The worker is
/// the only writer; the GUI locks only to copy a snapshot or take the result.
pub const Update = struct {
    mutex: std.Io.Mutex = .init,
    phase: UpdatePhase = .idle,
    patch: client_mod.Patch = .d,
    done: u64 = 0,
    total: u64 = 0,
    failure: ?UpdateFailure = null,
};

pub const UpdateSnapshot = struct {
    phase: UpdatePhase,
    patch: client_mod.Patch,
    done: u64,
    total: u64,
};

pub const UpdateResult = struct {
    failure: ?UpdateFailure,
};

/// Taglines shown under the launcher title, picked once per start. They are
/// stored uppercase because the native `STATIC` has no letter-spacing control;
/// full caps give the line a badge look that separates it from the title.
pub const taglines = [_][]const u8{
    "WHERE THE CHALLENGE BEGINS",
    "WOTLK+ FOREVER ANNIVERSARY",
};

/// Choose the tagline for this process. The layout is rebuilt on every view
/// switch, so the choice is made once here and kept in `App` instead of being
/// re-rolled every time the realm switcher closes.
pub fn pickTagline(io: std.Io) []const u8 {
    var bytes: [2]u8 = undefined;
    io.random(&bytes);
    const value = std.mem.readInt(u16, &bytes, .little);
    return taglines[value % taglines.len];
}

/// State shared with the widget callbacks. `gui.run` keeps the stack frame in
/// `main` alive, so pointers into this struct stay valid until the window is
/// destroyed. The client and the committed realm list are borrowed from `main`;
/// the switcher's draft is owned here.
pub const App = struct {
    io: std.Io,
    window: *gui.Window,
    /// Backend client for launcher content (patch archives and manifests).
    /// Its calls block, so run them on a worker and post results back.
    backend_client: client_mod.Client,
    /// Game directory, owned by `main`.
    install_dir: []const u8,
    /// Borrowed from `main`; owns the resolved realmlist paths.
    client: *realmlist.Client,
    /// Borrowed from `main`; the committed list Launch Game writes.
    realms: *realmlist.List,
    view: View = .home,
    /// Shared with the update worker while a launch is checking/downloading.
    update: Update = .{},
    /// Progress bar and status label of the updating home view; null in every
    /// other view or state.
    update_progress: ?*gui.Progress = null,
    update_status: ?*gui.Label = null,
    /// PTR checkbox of the home view; null in every other view.
    ptr_checkbox: ?*gui.Checkbox = null,
    /// Opt-in for the work-in-progress PTR assets. Only honoured on an
    /// Arenacraft realm, where it starts ticked; off everywhere else so the WIP
    /// DBCs/resources never follow a player to another server.
    ptr_selected: bool = false,
    /// Tagline under the title, chosen once per start by `pickTagline`.
    tagline: []const u8,
    /// Controls of the realm view; reset by `showView` since the switch
    /// destroys them.
    switcher: realms_view.State = .{},
    /// Editable copy of `realms` while the switcher is open. Row picks,
    /// renames and removals only touch this draft; Apply writes it and adopts
    /// it, while Cancel or closing the window drops it.
    draft: ?realmlist.List = null,

    /// Replace the window content with `view`.
    pub fn showView(self: *App, view: View) void {
        self.window.clear();
        self.discardDraft();
        self.switcher = .{};
        self.view = view;
        self.update_progress = null;
        self.update_status = null;
        self.ptr_checkbox = null;

        // The switcher must not mutate the committed list while the player is
        // still deciding, so it starts from a deep copy.
        if (view == .realms) self.draft = self.realms.clone() catch unreachable;

        self.buildUi();
    }

    /// Drop the uncommitted draft. Called when leaving the switcher and when
    /// the process tears down with the switcher still open.
    pub fn deinit(self: *App) void {
        self.discardDraft();
    }

    fn discardDraft(self: *App) void {
        if (self.draft) |*list| {
            list.deinit();
            self.draft = null;
        }
    }

    /// Write the draft to every realmlist file, then adopt it as the committed
    /// list. Returns false (after the write alert) and keeps the draft in place
    /// when the write fails, so the player can retry or cancel.
    pub fn commitDraft(self: *App) bool {
        const draft = if (self.draft) |*list| list else return false;
        if (!self.writeList(draft)) return false;

        const committed = self.draft.?;
        self.draft = null;
        self.realms.deinit();
        self.realms.* = committed;

        // PTR assets are an Arenacraft-realm feature: selecting our realm
        // ticks the box again (it is the default there), leaving it clears it
        // so the WIP assets can never follow a player to another server.
        self.ptr_selected = patcher.isArenacraftRealm(self.realms.activeHost());
        return true;
    }

    // -- Patch state and update progress ------------------------------------

    /// Data directory of the game client. Every patch file lives there so the
    /// final rename is same-volume and immediate.
    pub fn openDataDir(self: *App) !std.Io.Dir {
        const path = try std.fs.path.join(allocator, &.{ self.install_dir, "Data" });
        defer allocator.free(path);

        return if (std.fs.path.isAbsolute(path))
            std.Io.Dir.openDirAbsolute(self.io, path, .{ .iterate = true })
        else
            std.Io.Dir.cwd().openDir(self.io, path, .{ .iterate = true });
    }

    /// Rename the patch files to match the current realm and PTR choice: enabled
    /// only on an Arenacraft realm with the PTR checkbox ticked, disabled for
    /// every other realm (so the client does not load our custom DBCs/assets).
    /// Returns false after showing the reason when the rename fails.
    pub fn syncPatchState(self: *App) bool {
        const enabled = patcher.isArenacraftRealm(self.realms.activeHost()) and self.ptr_selected;
        std.log.info("patch state: {s} (realm {s}, PTR {s})", .{
            if (enabled) "enabled" else "disabled",
            self.realms.activeHost(),
            if (self.ptr_selected) "on" else "off",
        });
        const dir = self.openDataDir() catch |err| {
            patchStateError(err);
            return false;
        };
        defer dir.close(self.io);

        patcher.setEnabled(self.io, dir, enabled) catch |err| {
            patchStateError(err);
            return false;
        };
        return true;
    }

    /// Toggle the work-in-progress PTR assets. The patch files are renamed right
    /// away, like a realm switch, so a direct `Wow.exe` start follows the choice.
    pub fn setPtrSelected(self: *App, selected: bool) void {
        if (self.ptr_selected == selected) return;

        self.ptr_selected = selected;
        std.log.info("PTR assets: {s}", .{if (selected) "on" else "off"});
        _ = self.syncPatchState();
    }

    pub fn beginUpdate(self: *App) void {
        self.update.mutex.lockUncancelable(self.io);
        defer self.update.mutex.unlock(self.io);

        self.update.phase = .checking;
        self.update.done = 0;
        self.update.total = 0;
        self.update.failure = null;
    }

    pub fn setUpdateDownloading(self: *App, patch: client_mod.Patch, done: u64, total: u64) void {
        self.update.mutex.lockUncancelable(self.io);
        defer self.update.mutex.unlock(self.io);

        self.update.phase = .downloading;
        self.update.patch = patch;
        self.update.done = done;
        self.update.total = total;
    }

    pub fn setUpdateInstalling(self: *App) void {
        self.update.mutex.lockUncancelable(self.io);
        defer self.update.mutex.unlock(self.io);
        self.update.phase = .installing;
    }

    pub fn finishUpdate(self: *App, failure: ?UpdateFailure) void {
        self.update.mutex.lockUncancelable(self.io);
        defer self.update.mutex.unlock(self.io);

        self.update.phase = .done;
        self.update.failure = failure;
    }

    pub fn updateSnapshot(self: *App) UpdateSnapshot {
        self.update.mutex.lockUncancelable(self.io);
        defer self.update.mutex.unlock(self.io);

        return .{
            .phase = self.update.phase,
            .patch = self.update.patch,
            .done = self.update.done,
            .total = self.update.total,
        };
    }

    /// Consume the finished state. The caller owns the result and decides
    /// whether to launch, retry, or quit.
    pub fn takeUpdateResult(self: *App) UpdateResult {
        self.update.mutex.lockUncancelable(self.io);
        defer self.update.mutex.unlock(self.io);

        const failure = self.update.failure;
        self.update.phase = .idle;
        self.update.patch = .d;
        self.update.done = 0;
        self.update.total = 0;
        self.update.failure = null;
        return .{ .failure = failure };
    }

    /// Cancel the current update task and return to an idle home view.
    pub fn cancelUpdate(self: *App) void {
        self.window.cancelTasks();
        _ = self.takeUpdateResult();
        self.showView(.home);
    }

    fn buildUi(self: *App) void {
        const window = self.window;

        window.beginLayout();
        defer window.endLayout();

        window.container(.{
            .sizing = .grow_both,
            .padding = .all(20),
            .gap = 14,
            .direction = .top_to_bottom,
        });

        switch (self.view) {
            .home => home_view.build(self),
            .realms => realms_view.build(self),
        }

        window.endContainer();
    }

    /// Write the committed realm list to every realmlist file.
    pub fn writeRealms(self: *App) bool {
        return self.writeList(self.realms);
    }

    /// Write `list` to every realmlist file. Reports the failure (usually a
    /// read-only game directory) and returns false when nothing was written.
    fn writeList(self: *App, list: *const realmlist.List) bool {
        self.client.write(self.io, list) catch |err| {
            if (err == error.OutOfMemory) unreachable;
            alert(
                .critical,
                "Could not write {s} ({s}).\n\n" ++
                    "If the game is in Program Files, move it somewhere the user can write to, " ++
                    "or start the launcher as administrator.",
                .{ self.client.primary(), @errorName(err) },
            );
            return false;
        };
        return true;
    }
};

/// Show a message box with a formatted text. The launcher is a GUI-subsystem
/// binary, so this is how every failure reaches the player. When the text does
/// not fit the buffer the unformatted template is shown instead.
pub fn alert(kind: gui.MessageKind, comptime format: []const u8, args: anytype) void {
    var buffer: [2048]u8 = undefined;
    const text = std.fmt.bufPrint(&buffer, format, args) catch format;
    gui.showMessage(kind, title, text);
}

/// Renaming the patch files failed. Write-protected installs are common (a
/// game under Program Files, or a `readonly` attribute copied with the folder),
/// so name that cause instead of only echoing the error code.
fn patchStateError(err: anyerror) void {
    const hint: []const u8 = switch (err) {
        error.AccessDenied, error.PermissionDenied, error.ReadOnlyFileSystem => "Windows denied writing to the game folder.\n\n" ++
            "Check that the Data folder is not read-only. If the game is in Program Files, " ++
            "move it somewhere writable or start the launcher as administrator.",
        error.FileNotFound, error.NotDir => "The game folder has no Data directory.",
        else => "The game folder could not be updated.",
    };
    alert(
        .critical,
        "Could not prepare the Arenacraft patch files.\n\n{s}\n\n({s})",
        .{ hint, @errorName(err) },
    );
}
