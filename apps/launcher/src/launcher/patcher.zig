//! Local patch-file state for the launcher.
//!
//! The launcher owns two files in the client's `Data` directory:
//!
//! * `patch-D.mpq` / `patch-R.mpq` while the Arenacraft realm is active;
//! * `Arenacraft-D.disabled` / `Arenacraft-R.disabled` for any other realm, so
//!   the client does not auto-load them.
//!
//! Everything here is plain `std` plus the MPQ manifest reader, so it builds
//! and runs natively in tests. Network work lives in `client.zig`; the update
//! flow in `home_view.zig` decides when to call these helpers.

const std = @import("std");

const client = @import("client.zig");
const mpq = @import("mpq.zig");

pub const Patch = client.Patch;

/// Both archives are one patch set: the DBCs and the resources they reference
/// must come from the same server build.
pub const patches = [_]Patch{ .d, .r };

/// Hosts that serve Arenacraft. The production logon host and the development
/// loopback backend are both ours, as is the `192.168.0.*` LAN range used for
/// cross-machine testing; anything else is a foreign realm that must never see
/// our patch set.
pub const arenacraft_hosts = [_][]const u8{ "logon.arenacraft.fun", "127.0.0.1" };

/// True when the launcher should install and enable Arenacraft assets.
pub fn isArenacraftRealm(host: []const u8) bool {
    for (arenacraft_hosts) |ours| {
        if (std.ascii.eqlIgnoreCase(host, ours)) return true;
    }
    return isLanHost(host);
}

/// True for `192.168.0.0` through `192.168.0.255`.
fn isLanHost(host: []const u8) bool {
    const prefix = "192.168.0.";
    if (!std.mem.startsWith(u8, host, prefix)) return false;
    const octet = host[prefix.len..];
    if (octet.len == 0 or octet.len > 3) return false;
    for (octet) |ch| {
        if (!std.ascii.isDigit(ch)) return false;
    }
    _ = std.fmt.parseInt(u8, octet, 10) catch return false;
    return true;
}

pub fn activeName(patch: Patch) []const u8 {
    return switch (patch) {
        .d => "patch-D.mpq",
        .r => "patch-R.mpq",
    };
}

pub fn disabledName(patch: Patch) []const u8 {
    return switch (patch) {
        .d => "Arenacraft-D.disabled",
        .r => "Arenacraft-R.disabled",
    };
}

pub fn tempName(patch: Patch) []const u8 {
    return switch (patch) {
        .d => "Download-patch-D.mpq",
        .r => "Download-patch-R.mpq",
    };
}

pub fn manifestName(patch: Patch) []const u8 {
    return switch (patch) {
        .d => "patch-D.sum.txt",
        .r => "patch-R.sum.txt",
    };
}

pub fn displayName(patch: Patch) []const u8 {
    return switch (patch) {
        .d => "patch-D",
        .r => "patch-R",
    };
}

/// A local archive whose embedded manifest matches the server's.
pub const Candidate = struct {
    patch: Patch,
    path: []const u8,
    /// The file is currently in the disabled namespace.
    disabled: bool,
};

/// Compare the embedded manifest of the local D/R archives with the server's.
/// Returns the first matching copy (active preferred), or null when neither is
/// current or readable. A corrupt or unreadable archive simply counts as stale.
pub fn findUpToDate(
    allocator: std.mem.Allocator,
    io: std.Io,
    dir: std.Io.Dir,
    patch: Patch,
    expected_manifest: []const u8,
) !?Candidate {
    if (try matches(allocator, io, dir, patch, activeName(patch), false, expected_manifest)) |found|
        return found;
    if (try matches(allocator, io, dir, patch, disabledName(patch), true, expected_manifest)) |found|
        return found;
    return null;
}

fn matches(
    allocator: std.mem.Allocator,
    io: std.Io,
    dir: std.Io.Dir,
    patch: Patch,
    path: []const u8,
    disabled: bool,
    expected_manifest: []const u8,
) !?Candidate {
    const local = mpq.readEmbeddedFile(allocator, io, dir, path, manifestName(patch)) catch |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
        // Missing, corrupt, encoded differently, or from an older writer: ask
        // for a fresh download rather than guessing.
        else => {
            std.log.debug("patch {s}: {s} is not a usable archive ({s})", .{
                displayName(patch),
                path,
                @errorName(err),
            });
            return null;
        },
    };
    defer allocator.free(local);

    if (!std.mem.eql(u8, local, expected_manifest)) {
        std.log.info("patch {s}: {s} is stale (local manifest {d} bytes, server {d} bytes)", .{
            displayName(patch),
            path,
            local.len,
            expected_manifest.len,
        });
        logFirstLines(patch, local, expected_manifest);
        return null;
    }

    std.log.debug("patch {s}: {s} matches the server manifest", .{ displayName(patch), path });
    return .{ .patch = patch, .path = path, .disabled = disabled };
}

/// The first line of each manifest identifies the archive layout and is the
/// usual cause of a mismatch after a writer change; paths follow.
fn logFirstLines(patch: Patch, local: []const u8, expected: []const u8) void {
    std.log.info("patch {s}: local manifest starts '{s}'", .{ displayName(patch), firstLine(local) });
    std.log.info("patch {s}: server manifest starts '{s}'", .{ displayName(patch), firstLine(expected) });
}

pub fn firstLine(text: []const u8) []const u8 {
    const end = std.mem.indexOfScalar(u8, text, '\n') orelse text.len;
    return std.mem.trimEnd(u8, text[0..end], "\r");
}

/// Move the active/disabled files to the namespace for `enabled`.
///
/// Idempotent: missing files are a no-op. If both spellings already exist, the
/// active file wins; the stale disabled duplicate is left for a successful
/// update to clean up.
pub fn setEnabled(io: std.Io, dir: std.Io.Dir, enabled: bool) !void {
    for (patches) |patch| {
        const active = activeName(patch);
        const disabled = disabledName(patch);

        if (enabled) {
            if (!try exists(io, dir, active) and try exists(io, dir, disabled)) {
                try dir.rename(disabled, dir, active, io);
            }
        } else {
            if (try exists(io, dir, active)) {
                try dir.rename(active, dir, disabled, io);
            }
        }
    }
}

/// Make a verified candidate the active file.
pub fn activate(io: std.Io, dir: std.Io.Dir, candidate: Candidate) !void {
    if (!candidate.disabled) return;
    try dir.rename(candidate.path, dir, activeName(candidate.patch), io);
}

/// Create the per-process download file. It is truncated so a leftover from a
/// previous crashed attempt cannot be appended to.
pub fn createTemp(io: std.Io, dir: std.Io.Dir, patch: Patch) !std.Io.File {
    return dir.createFile(io, tempName(patch), .{ .truncate = true });
}

/// Replace the active archive with the fully downloaded temp file and drop the
/// disabled copy. Both moves are same-directory renames, so they do not copy
/// archive bytes.
pub fn install(io: std.Io, dir: std.Io.Dir, patch: Patch) !void {
    try dir.rename(tempName(patch), dir, activeName(patch), io);
    // The active file is authoritative now; a leftover disabled duplicate is
    // harmless and must not turn a successful install into a failure.
    deleteIfExists(io, dir, disabledName(patch)) catch {};
}

pub fn removeTemp(io: std.Io, dir: std.Io.Dir, patch: Patch) void {
    deleteIfExists(io, dir, tempName(patch)) catch {};
}

/// Delete any half-downloaded files. Called before a new update and when the
/// launcher starts, so a crash cannot leave a stale `Download-*.mpq` behind.
pub fn cleanupTemps(io: std.Io, dir: std.Io.Dir) void {
    for (patches) |patch| removeTemp(io, dir, patch);
}

fn exists(io: std.Io, dir: std.Io.Dir, path: []const u8) !bool {
    dir.access(io, path, .{}) catch |err| switch (err) {
        error.FileNotFound => return false,
        else => return err,
    };
    return true;
}

fn deleteIfExists(io: std.Io, dir: std.Io.Dir, path: []const u8) !void {
    dir.deleteFile(io, path) catch |err| switch (err) {
        error.FileNotFound => {},
        else => return err,
    };
}

test "only Arenacraft hosts are our realm" {
    try std.testing.expect(isArenacraftRealm("logon.arenacraft.fun"));
    try std.testing.expect(isArenacraftRealm("LOGON.ARENACRAFT.FUN"));
    try std.testing.expect(isArenacraftRealm("127.0.0.1"));
    try std.testing.expect(isArenacraftRealm("192.168.0.1"));
    try std.testing.expect(isArenacraftRealm("192.168.0.0"));
    try std.testing.expect(isArenacraftRealm("192.168.0.255"));

    try std.testing.expect(!isArenacraftRealm("logon.warmane.com"));
    try std.testing.expect(!isArenacraftRealm("localhost"));
    try std.testing.expect(!isArenacraftRealm(""));
    try std.testing.expect(!isArenacraftRealm("logon.arenacraft.fun.example"));
    try std.testing.expect(!isArenacraftRealm("192.168.0."));
    try std.testing.expect(!isArenacraftRealm("192.168.0.256"));
    try std.testing.expect(!isArenacraftRealm("192.168.0.12a"));
    try std.testing.expect(!isArenacraftRealm("192.168.0.1000"));
    try std.testing.expect(!isArenacraftRealm("192.168.1.1"));
}

test "disabling and re-enabling moves both archives" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();

    try tmp.dir.writeFile(std.testing.io, .{ .sub_path = activeName(.d), .data = "d" });
    try tmp.dir.writeFile(std.testing.io, .{ .sub_path = activeName(.r), .data = "r" });

    try setEnabled(std.testing.io, tmp.dir, false);
    try std.testing.expectError(error.FileNotFound, tmp.dir.access(std.testing.io, activeName(.d), .{}));
    try std.testing.expectError(error.FileNotFound, tmp.dir.access(std.testing.io, activeName(.r), .{}));
    _ = try tmp.dir.access(std.testing.io, disabledName(.d), .{});
    _ = try tmp.dir.access(std.testing.io, disabledName(.r), .{});

    try setEnabled(std.testing.io, tmp.dir, true);
    _ = try tmp.dir.access(std.testing.io, activeName(.d), .{});
    _ = try tmp.dir.access(std.testing.io, activeName(.r), .{});
    try std.testing.expectError(error.FileNotFound, tmp.dir.access(std.testing.io, disabledName(.d), .{}));
    try std.testing.expectError(error.FileNotFound, tmp.dir.access(std.testing.io, disabledName(.r), .{}));
}

test "an existing active file wins over a stale disabled duplicate" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();

    try tmp.dir.writeFile(std.testing.io, .{ .sub_path = activeName(.r), .data = "active" });
    try tmp.dir.writeFile(std.testing.io, .{ .sub_path = disabledName(.r), .data = "disabled" });

    try setEnabled(std.testing.io, tmp.dir, true);

    const active = try tmp.dir.readFileAlloc(std.testing.io, activeName(.r), std.testing.allocator, .limited(64));
    defer std.testing.allocator.free(active);
    try std.testing.expectEqualStrings("active", active);
}

test "install replaces the active archive and removes the disabled copy" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();

    try tmp.dir.writeFile(std.testing.io, .{ .sub_path = activeName(.r), .data = "old" });
    try tmp.dir.writeFile(std.testing.io, .{ .sub_path = disabledName(.r), .data = "disabled" });
    try tmp.dir.writeFile(std.testing.io, .{ .sub_path = tempName(.r), .data = "new" });

    try install(std.testing.io, tmp.dir, .r);

    const active = try tmp.dir.readFileAlloc(std.testing.io, activeName(.r), std.testing.allocator, .limited(64));
    defer std.testing.allocator.free(active);
    try std.testing.expectEqualStrings("new", active);
    try std.testing.expectError(error.FileNotFound, tmp.dir.access(std.testing.io, disabledName(.r), .{}));
    try std.testing.expectError(error.FileNotFound, tmp.dir.access(std.testing.io, tempName(.r), .{}));
}

test "cleanupTemps removes leftovers" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();

    try tmp.dir.writeFile(std.testing.io, .{ .sub_path = tempName(.d), .data = "d" });
    try tmp.dir.writeFile(std.testing.io, .{ .sub_path = tempName(.r), .data = "r" });

    cleanupTemps(std.testing.io, tmp.dir);

    try std.testing.expectError(error.FileNotFound, tmp.dir.access(std.testing.io, tempName(.d), .{}));
    try std.testing.expectError(error.FileNotFound, tmp.dir.access(std.testing.io, tempName(.r), .{}));
}

test "findUpToDate compares the manifest embedded in the archive" {
    const allocator = std.testing.allocator;
    const manifest = "d41d8cd98f00b204e9800998ecf8427e  Interface\\Icons\\foo.blp\n";

    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();

    const archive = try mpq.test_support.build(allocator, &.{
        .{ .path = manifestName(.r), .data = manifest },
    });
    defer allocator.free(archive);
    try tmp.dir.writeFile(std.testing.io, .{ .sub_path = activeName(.r), .data = archive });

    const active = try findUpToDate(allocator, std.testing.io, tmp.dir, .r, manifest);
    try std.testing.expect(active != null);
    try std.testing.expect(!active.?.disabled);

    try std.testing.expect(
        try findUpToDate(allocator, std.testing.io, tmp.dir, .r, "another manifest\n") == null,
    );

    // The same bytes under the disabled name are still a usable candidate.
    try tmp.dir.rename(activeName(.r), tmp.dir, disabledName(.r), std.testing.io);
    const disabled = try findUpToDate(allocator, std.testing.io, tmp.dir, .r, manifest);
    try std.testing.expect(disabled != null);
    try std.testing.expect(disabled.?.disabled);
}
