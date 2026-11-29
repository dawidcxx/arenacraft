//! Build-time configuration of the launcher.
//!
//! The address is fixed when the executable is built: a plain local build talks
//! to the development backend on `127.0.0.1:5815` (a literal, not `localhost`,
//! so no DNS or hosts-file lookup can break a local build), while the CI and
//! release workflows pass `-Dbackend=logon.arenacraft.fun:5815`. There is
//! deliberately no runtime setting: a shipped launcher must not be able to end
//! up pointing at a developer's machine, and updating the address is a release
//! concern, not a player-visible option.

const std = @import("std");

/// Port used when the configured address does not spell one out.
pub const default_port: u16 = 5815;

/// Longest accepted host name (DNS limit).
const max_host_len = 253;

/// Where the launcher asks for launcher content (patches, manifests, files).
pub const Backend = struct {
    host: []const u8,
    port: u16 = default_port,

    /// `host:port`, as used in diagnostics and `std.net` addresses. Owned by
    /// the caller.
    pub fn address(self: Backend, allocator: std.mem.Allocator) ![]u8 {
        return std.fmt.allocPrint(allocator, "{s}:{d}", .{ self.host, self.port });
    }
};

pub const ParseError = error{
    EmptyHost,
    InvalidHost,
    InvalidPort,
};

/// Parse a `host[:port]` backend address.
///
/// Only a host name or IPv4 literal is accepted (no scheme, path, whitespace or
/// IPv6 brackets); a missing port means `default_port`. The syntax is
/// validated here rather than in the connection code so a mistyped `-Dbackend`
/// fails the build instead of producing a launcher that cannot reach anything.
pub fn parse(text: []const u8) ParseError!Backend {
    if (text.len == 0) return error.EmptyHost;

    // Split on the last colon so a scheme (`http://...`) or an accidental
    // `host:port:extra` is rejected as a host instead of parsed as something
    // surprising. IPv6 needs brackets, which this syntax does not accept.
    const colon = std.mem.lastIndexOfScalar(u8, text, ':');
    const host = if (colon) |index| text[0..index] else text;
    const port_text = if (colon) |index| text[index + 1 ..] else "";

    if (host.len == 0) return error.EmptyHost;
    if (host.len > max_host_len or !validHost(host)) return error.InvalidHost;

    if (port_text.len == 0) {
        if (colon != null) return error.InvalidPort;
        return .{ .host = host };
    }

    const port = std.fmt.parseInt(u16, port_text, 10) catch return error.InvalidPort;
    if (port == 0) return error.InvalidPort;
    return .{ .host = host, .port = port };
}

fn validHost(host: []const u8) bool {
    if (host[0] == '.' or host[0] == '-') return false;
    for (host) |ch| {
        if (!std.ascii.isAlphanumeric(ch) and ch != '.' and ch != '-') return false;
    }
    return true;
}
