//! The keyboard of this computer: which letters its keys give until a person chooses otherwise. It is chosen when RyOS is
//! installed, or with `localectl`. The window program types with it, and the login screen and Settings say which it is.

const std = @import("std");
const zui = @import("zui");
const sys = zui.os.sys;

/// The names libxkbcommon knows them by. Empty: nothing is said of it.
pub const Keys = struct {
    layout: []const u8 = "",
    model: []const u8 = "",
    variant: []const u8 = "",
    options: []const u8 = "",

    /// The first of its layouts: "mk" of "mk,us".
    pub fn first(k: *const Keys) []const u8 {
        return std.mem.sliceTo(if (k.layout.len > 0) k.layout else "us", ',');
    }
};

/// What the file of this computer says. `room` holds the words.
pub fn ofComputer(room: *[4096]u8) Keys {
    const fd = sys.open("/etc/X11/xorg.conf.d/00-keyboard.conf", .{ .ACCMODE = .RDONLY, .CLOEXEC = true }, 0) catch return .{};
    defer sys.close(fd);
    return parse(room[0 .. sys.read(fd, room) catch return .{}]);
}

pub fn parse(text: []const u8) Keys {
    var keys: Keys = .{};
    var lines = std.mem.splitScalar(u8, text, '\n');
    while (lines.next()) |line| {
        // Option "XkbLayout" "us"
        var parts = std.mem.splitScalar(u8, line, '"');
        if (!std.mem.eql(u8, std.mem.trim(u8, parts.first(), " \t"), "Option")) continue;
        const name = parts.next() orelse continue;
        _ = parts.next() orelse continue;
        const value = parts.next() orelse continue;
        inline for (.{ .{ "XkbLayout", "layout" }, .{ "XkbModel", "model" }, .{ "XkbVariant", "variant" }, .{ "XkbOptions", "options" } }) |one| {
            if (std.mem.eql(u8, name, one[0])) @field(keys, one[1]) = value;
        }
    }
    return keys;
}

test "the computer's keyboard is read from its file" {
    const t = std.testing;
    const keys = parse(
        \\# Written by systemd-localed(8)
        \\Section "InputClass"
        \\        Identifier "system-keyboard"
        \\        Option "XkbLayout" "us,de"
        \\        Option "XkbModel" "pc105"
        \\        Option "XkbOptions" "grp:alt_shift_toggle"
        \\        Option "XkbVariant
        \\EndSection
    );
    try t.expectEqualStrings("us,de", keys.layout);
    try t.expectEqualStrings("us", keys.first());
    try t.expectEqualStrings("pc105", keys.model);
    try t.expectEqualStrings("", keys.variant);
    try t.expectEqualStrings("grp:alt_shift_toggle", keys.options);
    try t.expectEqualStrings("us", parse("").first());
}
