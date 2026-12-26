//! The folders somebody pinned in Files, for the app menu. The list is the one GTK's apps keep for their windows that open
//! and save files, gtk-3.0/bookmarks in the config folder: an address and maybe a name in each line. It is only read here.

const std = @import("std");
const zui = @import("zui");
const Name = @import("line").Name;
const sys = zui.os.sys;
const linux = std.os.linux;

pub const Pin = struct { name: Name, path: sys.Path };

/// More than this have no room at the foot of the menu.
pub const most = 12;

pub const Pins = struct {
    all: [most]Pin = undefined,
    count: usize = 0,
    seen: sys.Version = .unknown,

    /// Reads the list again if it is another one now, and leaves out what isn't there any more.
    pub fn look(s: *Pins, gpa: std.mem.Allocator, env: sys.Environ) void {
        const folder = (sys.appFolder(env, "XDG_CONFIG_HOME", ".config", "gtk-3.0") catch return) orelse return;
        const file = sys.Path.join(&.{ folder.slice(), "bookmarks" }) catch return;
        if (!s.seen.same(sys.versionAt(file.z()))) {
            const text = zui.os.private_file.readAlloc(gpa, file.z(), 1 << 20, &s.seen) catch |err| {
                if (err == error.NotFound) s.count = 0;
                return;
            };
            defer gpa.free(text);
            s.read(text);
        }
        var i: usize = 0;
        while (i < s.count) if (there(&s.all[i].path)) {
            i += 1;
        } else {
            std.mem.copyForwards(Pin, s.all[i .. s.count - 1], s.all[i + 1 .. s.count]);
            s.count -= 1;
            // It may come back, on a disk that is plugged in.
            s.seen = .unknown;
        };
    }

    fn read(s: *Pins, text: []const u8) void {
        s.count = 0;
        var lines = std.mem.tokenizeScalar(u8, text, '\n');
        while (lines.next()) |line| {
            if (s.count == most) return;
            const end = std.mem.findScalar(u8, line, ' ') orelse line.len;
            var rest = std.mem.cutPrefix(u8, line[0..end], "file://") orelse continue;
            rest = std.mem.cutPrefix(u8, rest, "localhost") orelse rest;
            if (rest.len == 0 or rest[0] != '/' or rest.len > linux.PATH_MAX) continue;
            var buf: [linux.PATH_MAX]u8 = undefined;
            @memcpy(buf[0..rest.len], rest);
            const long = std.Uri.percentDecodeInPlace(buf[0..rest.len]);
            const path = sys.Path.from(if (long.len > 1) std.mem.trimEnd(u8, long, "/") else long) catch continue;
            if (std.mem.findScalar(u8, path.slice(), 0) != null) continue;
            const twice = for (s.all[0..s.count]) |*p| {
                if (std.mem.eql(u8, p.path.slice(), path.slice())) break true;
            } else false;
            if (twice) continue;
            const own = std.mem.trim(u8, line[end..], " \t\r");
            const name = if (own.len > 0) own else if (path.slice().len == 1) "/" else std.fs.path.basename(path.slice());
            if (!std.unicode.utf8ValidateSlice(name)) continue;
            s.all[s.count] = .{ .name = .of(name), .path = path };
            s.count += 1;
        }
    }

    /// What the kernel knows of it: a server that has gone silent isn't waited for.
    fn there(path: *const sys.Path) bool {
        var st: linux.Statx = undefined;
        _ = sys.check(linux.statx(linux.AT.FDCWD, path.z(), linux.AT.STATX_DONT_SYNC | linux.AT.NO_AUTOMOUNT, .{ .TYPE = true }, &st)) catch return false;
        return st.mode & linux.S.IFMT == linux.S.IFDIR;
    }
};

test "folders pinned by any app, once each, and nothing we can't show" {
    const t = std.testing;
    var s: Pins = .{};
    s.read("file:///a/Music\nsftp://server/x Far\nfile:///a/B%20C My own name\nfile://localhost/a/Music/\nfile://elsewhere/x\nrubbish\nfile:///nul%00\nfile:///%ff%fe\nfile:///\n");
    try t.expectEqual(3, s.count);
    for ([_][2][]const u8{ .{ "Music", "/a/Music" }, .{ "My own name", "/a/B C" }, .{ "/", "/" } }, s.all[0..3]) |want, *p| {
        try t.expectEqualStrings(want[0], p.name.slice());
        try t.expectEqualStrings(want[1], p.path.slice());
    }
    var b: [40]u8 = undefined;
    var all: std.ArrayList(u8) = .empty;
    defer all.deinit(t.allocator);
    for (0..30) |i| try all.appendSlice(t.allocator, try std.fmt.bufPrint(&b, "file:///d{d}\n", .{i}));
    s.read(all.items);
    try t.expectEqual(most, s.count);
    try t.expect(Pins.there(&try .from("/proc")) and !Pins.there(&try .from("/proc/version")) and !Pins.there(&try .from("/nowhere")));
}
