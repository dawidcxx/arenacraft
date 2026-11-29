//! Client for `ac launcher-server`.
//!
//! One connection per request keeps the lifetime rules simple: a call owns the
//! socket, its buffers and the response arena, and returns only what the caller
//! keeps (a parsed `Manifest` or the bytes streamed into its writer). Calls
//! block, so they belong on a worker (`io.concurrent`/`io.async`), never on the
//! GUI thread.
//!
//! The wire format is the server's (`src/launcher-server/protocol.zig`): one
//! JSON envelope line, then exactly `body_len` raw bytes.

const std = @import("std");

const config = @import("config.zig");

/// Which patch archive to ask for. The wire names match the server's
/// `get_patch`/`get_manifest` payload (`D` or `R`).
pub const Patch = enum {
    d,
    r,

    pub fn wireName(self: Patch) []const u8 {
        return switch (self) {
            .d => "D",
            .r => "R",
        };
    }
};

/// One file in a patch manifest: the MD5 of the input file (not the compressed
/// MPQ payload) and its path inside the archive.
pub const ManifestEntry = struct {
    md5: [16]u8,
    path: []const u8,
};

/// Parsed `patch-<X>.sum.txt` body. Owns the entry paths and the entry array.
pub const Manifest = struct {
    allocator: std.mem.Allocator,
    entries: []ManifestEntry,

    pub fn deinit(self: *Manifest) void {
        for (self.entries) |entry| self.allocator.free(entry.path);
        self.allocator.free(self.entries);
        self.* = undefined;
    }

    /// Parse the manifest format the server generates:
    ///
    ///     <32 hex md5>  <archive path>
    ///
    /// Lines are sorted by the server, but order is not part of this API.
    pub fn parse(allocator: std.mem.Allocator, text: []const u8) !Manifest {
        var entries: std.ArrayListUnmanaged(ManifestEntry) = .empty;
        errdefer {
            for (entries.items) |entry| allocator.free(entry.path);
            entries.deinit(allocator);
        }

        var lines = std.mem.splitScalar(u8, text, '\n');
        while (lines.next()) |raw| {
            const line = std.mem.trimEnd(u8, raw, "\r");
            if (line.len == 0) continue;

            // 32 hex digits, two spaces, then a non-empty archive path.
            if (line.len < 35 or line[32] != ' ' or line[33] != ' ') return error.InvalidManifest;

            var md5: [16]u8 = undefined;
            _ = std.fmt.hexToBytes(&md5, line[0..32]) catch return error.InvalidManifest;

            const path = try allocator.dupe(u8, line[34..]);
            errdefer allocator.free(path);
            try entries.append(allocator, .{ .md5 = md5, .path = path });
        }

        return .{ .allocator = allocator, .entries = try entries.toOwnedSlice(allocator) };
    }

    pub fn find(self: *const Manifest, path: []const u8) ?*const ManifestEntry {
        for (self.entries) |*entry| {
            if (std.mem.eql(u8, entry.path, path)) return entry;
        }
        return null;
    }
};

/// A connected client for one launcher backend.
pub const Client = struct {
    io: std.Io,
    allocator: std.mem.Allocator,
    backend: config.Backend,

    pub fn init(io: std.Io, allocator: std.mem.Allocator, backend: config.Backend) Client {
        return .{ .io = io, .allocator = allocator, .backend = backend };
    }

    /// Fetch the raw `patch-<X>.sum.txt` text. The update check compares this
    /// with the manifest embedded in the local archive, so the bytes have to be
    /// kept exactly as the server sent them.
    pub fn fetchManifestText(self: Client, patch: Patch) ![]u8 {
        var arena = std.heap.ArenaAllocator.init(self.allocator);
        defer arena.deinit();

        const stream = try self.connect();
        defer stream.close(self.io);

        var read_buffer: [max_header_len]u8 = undefined;
        var reader = stream.reader(self.io, &read_buffer);
        var write_buffer: [4 * 1024]u8 = undefined;
        var writer = stream.writer(self.io, &write_buffer);

        const response = try exchange(
            &reader.interface,
            &writer.interface,
            "get_manifest",
            patch,
            arena.allocator(),
        );

        // Manifests are small, so buffering one is fine and lets the caller
        // compare the whole text before the connection goes away.
        var body: std.Io.Writer.Allocating = .init(self.allocator);
        errdefer body.deinit();
        try readBody(&reader.interface, response, &body.writer, null);
        const text = try body.toOwnedSlice();
        logManifest(patch, text);
        return text;
    }

    /// Fetch and parse the current manifest for `patch`.
    pub fn fetchManifest(self: Client, patch: Patch) !Manifest {
        const text = try self.fetchManifestText(patch);
        defer self.allocator.free(text);
        return Manifest.parse(self.allocator, text);
    }

    /// Progress reports for a download. `done` and `total` are body bytes;
    /// `total` is the archive size from the response header.
    pub const Progress = struct {
        ctx: ?*anyopaque,
        callback: *const fn (?*anyopaque, done: u64, total: u64) void,
    };

    /// Download `patch` and stream the archive into `out`.
    ///
    /// The body is never buffered here: it is copied straight from the socket
    /// to `out`, which can be a file writer. `out` is flushed before returning.
    pub fn downloadPatch(self: Client, patch: Patch, out: *std.Io.Writer) !void {
        return self.downloadPatchWithProgress(patch, out, null);
    }

    pub fn downloadPatchWithProgress(
        self: Client,
        patch: Patch,
        out: *std.Io.Writer,
        progress: ?Client.Progress,
    ) !void {
        var arena = std.heap.ArenaAllocator.init(self.allocator);
        defer arena.deinit();

        const stream = try self.connect();
        defer stream.close(self.io);

        var read_buffer: [max_header_len]u8 = undefined;
        var reader = stream.reader(self.io, &read_buffer);
        var write_buffer: [4 * 1024]u8 = undefined;
        var writer = stream.writer(self.io, &write_buffer);

        const response = try exchange(
            &reader.interface,
            &writer.interface,
            "get_patch",
            patch,
            arena.allocator(),
        );
        try readBody(&reader.interface, response, out, progress);
        try out.flush();
        std.log.info("downloaded {s} patch: {d} bytes", .{ patch.wireName(), response.body_len });
    }

    fn connect(self: Client) !std.Io.net.Stream {
        std.log.debug("connecting to launcher backend {s}:{d}", .{ self.backend.host, self.backend.port });

        if (std.Io.net.IpAddress.parse(self.backend.host, self.backend.port)) |address| {
            return address.connect(self.io, .{ .mode = .stream }) catch |err| {
                std.log.err("cannot connect to {s}:{d} ({s})", .{
                    self.backend.host,
                    self.backend.port,
                    @errorName(err),
                });
                return err;
            };
        } else |_| {}

        std.Io.net.HostName.validate(self.backend.host) catch |err| {
            std.log.err("backend host '{s}' is not a valid host name ({s})", .{
                self.backend.host,
                @errorName(err),
            });
            return error.InvalidHost;
        };
        const host: std.Io.net.HostName = .{ .bytes = self.backend.host };
        return std.Io.net.HostName.connect(host, self.io, self.backend.port, .{ .mode = .stream }) catch |err| {
            std.log.err("cannot resolve/connect to {s}:{d} ({s})", .{
                self.backend.host,
                self.backend.port,
                @errorName(err),
            });
            return err;
        };
    }
};

/// Send one request and validate its response envelope. The returned size is
/// the body length the caller must stream next; header strings live in `arena`
/// until that call's arena goes away.
fn exchange(
    reader: *std.Io.Reader,
    writer: *std.Io.Writer,
    comptime cmd: []const u8,
    patch: Patch,
    arena: std.mem.Allocator,
) !Response {
    const id: u64 = 1;
    var stringify: std.json.Stringify = .{ .writer = writer };
    try stringify.beginObject();
    try stringify.objectField("id");
    try stringify.write(id);
    try stringify.objectField("cmd");
    try stringify.write(cmd);
    try stringify.objectField("payload");
    try stringify.write(PatchPayload{ .name = patch.wireName() });
    try stringify.objectField("body_len");
    try stringify.write(@as(u64, 0));
    try stringify.endObject();
    try writer.writeByte('\n');
    try writer.flush();
    std.log.debug("-> {s} {s} (id {d})", .{ cmd, patch.wireName(), id });

    const line = reader.takeDelimiter('\n') catch |err| switch (err) {
        error.StreamTooLong => {
            std.log.err("{s}: response header exceeds {d} bytes", .{ cmd, max_header_len });
            return error.ResponseTooLarge;
        },
        error.ReadFailed => {
            std.log.err("{s}: read failed while waiting for the response header", .{cmd});
            return error.ReadFailed;
        },
    } orelse {
        std.log.err("{s}: connection closed before a response header arrived", .{cmd});
        return error.ConnectionClosed;
    };
    const trimmed = std.mem.trimEnd(u8, line, "\r");
    if (trimmed.len == 0) {
        std.log.err("{s}: backend sent an empty response line", .{cmd});
        return error.MalformedResponse;
    }

    const header = std.json.parseFromSliceLeaky(Header, arena, trimmed, .{
        .allocate = .alloc_always,
        .ignore_unknown_fields = true,
    }) catch |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
        else => {
            std.log.err("{s}: cannot parse the response header ({s}): {s}", .{
                cmd,
                @errorName(err),
                head(trimmed),
            });
            return error.MalformedResponse;
        },
    };

    if (header.id != id) {
        std.log.err("{s}: response id {d} does not match request id {d}", .{ cmd, header.id, id });
        return error.MalformedResponse;
    }
    if (!std.ascii.eqlIgnoreCase(header.cmd, cmd)) {
        std.log.err("{s}: response cmd '{s}' does not match the request", .{ cmd, header.cmd });
        return error.MalformedResponse;
    }

    if (!header.ok) {
        if (header.@"error") |failure| {
            std.log.err("launcher backend: {s} failed ({s}): {s}", .{ cmd, failure.code, failure.message });
        } else {
            std.log.err("launcher backend: {s} failed without an error payload", .{cmd});
        }
        return error.BackendError;
    }

    if (header.payload.size != header.body_len) {
        std.log.err("{s}: payload.size {d} does not match body_len {d}", .{
            cmd,
            header.payload.size,
            header.body_len,
        });
        return error.MalformedResponse;
    }

    std.log.debug("<- {s} {s} ok, body {d} bytes", .{ cmd, patch.wireName(), header.body_len });
    return .{ .body_len = header.body_len };
}

/// First `max` bytes of a wire line, for error messages.
fn head(line: []const u8) []const u8 {
    return line[0..@min(line.len, 256)];
}

const max_header_len = 16 * 1024;

const PatchPayload = struct {
    name: []const u8,
};

const SizePayload = struct {
    size: u64 = 0,
};

const ErrorInfo = struct {
    code: []const u8,
    message: []const u8,
};

const Header = struct {
    id: u64 = 0,
    cmd: []const u8 = "",
    ok: bool,
    payload: SizePayload = .{},
    @"error": ?ErrorInfo = null,
    body_len: u64 = 0,
};

const Response = struct {
    body_len: u64,
};

/// Record what the server claims the current archives are, so a "manifest
/// mismatch" can be compared against what was actually downloaded.
fn logManifest(patch: Patch, text: []const u8) void {
    std.log.info("manifest {s}: {d} bytes", .{ patch.wireName(), text.len });

    var lines = std.mem.splitScalar(u8, text, '\n');
    var count: usize = 0;
    while (lines.next()) |raw| {
        if (raw.len == 0) continue;
        count += 1;
        if (count <= 8) std.log.debug(
            "  {s} | {s}",
            .{ patch.wireName(), std.mem.trimEnd(u8, raw, "\r") },
        );
    }
    std.log.info("manifest {s}: {d} lines", .{ patch.wireName(), count });
}

fn readBody(
    reader: *std.Io.Reader,
    response: Response,
    out: *std.Io.Writer,
    progress: ?Client.Progress,
) !void {
    var remaining = response.body_len;
    var buffer: [64 * 1024]u8 = undefined;

    while (remaining > 0) {
        const want: usize = @intCast(@min(@as(u64, buffer.len), remaining));
        const read = reader.readSliceShort(buffer[0..want]) catch |err| switch (err) {
            error.ReadFailed => return error.ReadFailed,
        };
        if (read == 0) return error.ConnectionClosed;

        try out.writeAll(buffer[0..read]);
        remaining -= read;

        if (progress) |report| {
            report.callback(report.ctx, response.body_len - remaining, response.body_len);
        }
    }
}
