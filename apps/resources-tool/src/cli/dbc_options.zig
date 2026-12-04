const std = @import("std");
const dbc = @import("dbc");
const eq = std.mem.eql;

pub const help =
    \\Usage: resources-tool dbc-dump [OPTIONS] [--] TABLE_OR_PATH
    \\
    \\Query a WDBC file or an overlay by zero-based field index.
    \\  --overlay              Query a .zon overlay (automatic for .zon paths).
    \\  --id ID[,ID...]        Match exact IDs (decimal or 0x-prefixed).
    \\  -i, --id-field N       ID field (default: 0).
    \\  -n, --name-field N     Include this string field as the name.
    \\  -s, --search TEXT      ASCII case-insensitive name search.
    \\  --regex PATTERN       Case-insensitive PCRE2 name search, instead of --search.
    \\  -f, --fields LIST      Project e.g. 71-73,80:i32,136:str,216:f32.
    \\                         Unqualified binary fields are u32; ZON is literal.
    \\  --has-flag FIELD:MASK  Require all mask bits (repeatable, WDBC queries only).
    \\  -l, --limit N          Maximum matching rows per page (default: 10).
    \\  --cursor N             Resume at the next_cursor from the previous page.
    \\  --max-id               Emit the highest ID in the table or overlay.
    \\  --json                 Emit { "rows": [...], "next_cursor": N or null }.
    \\  --diff DBC             Compare one exact --id; JSON emits field changes.
    \\  --zon-through N        Emit one exact Spell.dbc --id as ZON through field N.
    \\  --new-id ID            Replace the ID in the generated ZON row.
    \\  --help                 Show this help.
    \\
;

pub fn parse(a: std.mem.Allocator, args: []const [:0]const u8) !?dbc.Query {
    var q: dbc.Query = .{ .table = "" };
    var ids: std.ArrayList(u32) = .empty;
    var fields: std.ArrayList(dbc.Fields) = .empty;
    var masks: std.ArrayList(dbc.Flag) = .empty;
    var new_id: ?u32 = null;
    var flags = true;
    var i: usize = 0;
    while (i < args.len) : (i += 1) {
        const arg = args[i];
        if (!flags or !std.mem.startsWith(u8, arg, "-")) {
            if (q.table.len != 0) return error.ExpectedOneTable;
            q.table = arg;
            continue;
        }
        if (eq(u8, arg, "--")) {
            flags = false;
            continue;
        }
        const split = std.mem.findScalar(u8, arg, '=') orelse arg.len;
        const key = arg[0..split];
        if (split == arg.len) {
            if (eq(u8, key, "--help")) return null;
            if (eq(u8, key, "--overlay")) {
                q.overlay = true;
                continue;
            }
            if (eq(u8, key, "--json")) {
                q.json = true;
                continue;
            }
            if (eq(u8, key, "--max-id")) {
                q.max_id = true;
                continue;
            }
        }
        const option = optionName(key) orelse return error.UnknownOption;
        const value = if (split < arg.len) arg[split + 1 ..] else blk: {
            i += 1;
            if (i == args.len or std.mem.startsWith(u8, args[i], "-")) return error.MissingOptionValue;
            break :blk args[i];
        };
        switch (option) {
            .id => {
                var parts = std.mem.splitScalar(u8, value, ',');
                while (parts.next()) |part| {
                    const id = try uint(part);
                    if (std.mem.findScalar(u32, ids.items, id) == null) try ids.append(a, id);
                }
            },
            .id_field => q.id_field = try uint(value),
            .name_field => q.name_field = try uint(value),
            .fields => {
                var parts = std.mem.splitScalar(u8, value, ',');
                while (parts.next()) |part| try fields.append(a, try fieldSpec(part));
            },
            .has_flag => {
                const colon = std.mem.findScalar(u8, value, ':') orelse return error.ExpectedFieldAndMask;
                try masks.append(a, .{ .field = try uint(value[0..colon]), .mask = try uint(value[colon + 1 ..]) });
            },
            .search => q.search = value,
            .regex => q.regex = value,
            .limit => q.limit = try uint(value),
            .cursor => q.cursor = try uint(value),
            .diff => {
                if (q.mode != .rows) return error.ConflictingDbcModes;
                q.mode = .{ .diff = value };
            },
            .zon_through => {
                if (q.mode != .rows) return error.ConflictingDbcModes;
                q.mode = .{ .zon = .{ .last = try uint(value), .new_id = null } };
            },
            .new_id => new_id = try uint(value),
        }
    }
    if (q.table.len == 0) return error.MissingTable;
    if (new_id != null) {
        if (q.mode != .zon) return error.NewIdRequiresZonThrough;
        q.mode.zon.new_id = new_id;
    }
    q.ids = ids.items;
    q.fields = fields.items;
    q.flags = masks.items;
    return q;
}

const Option = enum {
    id,
    id_field,
    name_field,
    fields,
    has_flag,
    search,
    regex,
    limit,
    cursor,
    diff,
    zon_through,
    new_id,
};

fn optionName(key: []const u8) ?Option {
    return (std.StaticStringMap(Option).initComptime(.{
        .{ "--id", .id },
        .{ "--id-field", .id_field },
        .{ "-i", .id_field },
        .{ "--name-field", .name_field },
        .{ "-n", .name_field },
        .{ "--fields", .fields },
        .{ "-f", .fields },
        .{ "--has-flag", .has_flag },
        .{ "--search", .search },
        .{ "-s", .search },
        .{ "--regex", .regex },
        .{ "--limit", .limit },
        .{ "-l", .limit },
        .{ "--cursor", .cursor },
        .{ "--diff", .diff },
        .{ "--zon-through", .zon_through },
        .{ "--new-id", .new_id },
    })).get(key);
}

fn uint(text: []const u8) !u32 {
    const trimmed = std.mem.trim(u8, text, " \t");
    const hex = std.ascii.startsWithIgnoreCase(trimmed, "0x");
    const digits = if (hex) trimmed[2..] else trimmed;
    for (digits) |c| {
        if (!(if (hex) std.ascii.isHex(c) else std.ascii.isDigit(c))) return error.InvalidUnsignedInteger;
    }
    return std.fmt.parseUnsigned(u32, digits, if (hex) 16 else 10) catch error.InvalidUnsignedInteger;
}

fn fieldSpec(text: []const u8) !dbc.Fields {
    const colon = std.mem.findScalar(u8, text, ':') orelse text.len;
    const range = text[0..colon];
    const dash = std.mem.findScalar(u8, range, '-') orelse range.len;
    const first = try uint(range[0..dash]);
    return .{
        .first = first,
        .last = if (dash == range.len) first else try uint(range[dash + 1 ..]),
        .encoding = if (colon == text.len) null else std.meta.stringToEnum(dbc.Encoding, std.mem.trim(u8, text[colon + 1 ..], " \t")) orelse return error.InvalidFieldEncoding,
    };
}

test "--max-id is a boolean query mode" {
    const a = std.testing.allocator;
    const q = (try parse(a, &.{ "SpellVisualEffectName", "--overlay", "--max-id" })).?;
    try std.testing.expect(q.overlay and q.max_id);
}

