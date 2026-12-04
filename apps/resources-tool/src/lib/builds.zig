const std = @import("std");

pub const Expansion = enum {
    wotlk,
    cata,
    mop,
    legion,

    pub fn parse(value: []const u8) !Expansion {
        for (std.enums.values(Expansion)) |expansion|
            if (std.ascii.eqlIgnoreCase(value, @tagName(expansion))) return expansion;
        return error.UnknownExpansion;
    }
};

pub const Profile = enum {
    wotlk,
    cata,
    mop,
    wrath_12340,
    cata_15595,
    mop_18414,

    pub fn parse(value: []const u8) !Profile {
        if (std.ascii.eqlIgnoreCase(value, "3.3.5a.12340") or std.mem.eql(u8, value, "12340")) return .wrath_12340;
        if (std.mem.eql(u8, value, "4.3.4.15595") or std.mem.eql(u8, value, "15595")) return .cata_15595;
        if (std.mem.eql(u8, value, "5.4.8.18414") or std.mem.eql(u8, value, "18414")) return .mop_18414;
        for ([_]Profile{ .wotlk, .cata, .mop }) |profile|
            if (std.ascii.eqlIgnoreCase(value, @tagName(profile))) return profile;
        return error.UnknownClientBuild;
    }

    pub fn expansion(self: Profile) Expansion {
        return switch (self) {
            .wotlk, .wrath_12340 => .wotlk,
            .cata, .cata_15595 => .cata,
            .mop, .mop_18414 => .mop,
        };
    }
};
