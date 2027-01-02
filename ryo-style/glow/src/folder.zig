//! A folder another program of ours keeps its things in, such as the Clock app's: that something in it changed is heard. It
//! may come later: who never opened the clock has none.

const std = @import("std");
const zui = @import("zui");
const Lister = @import("dirs.zig").Lister;
const sys = zui.os.sys;
const linux = std.os.linux;
const IN = linux.IN;

/// Folders in it that are listened to. Nobody has more calendars, and each takes a little of the kernel's memory.
const most = 64;
const written = IN.MOVED_TO | IN.CLOSE_WRITE | IN.DELETE | IN.MOVE_SELF;

pub const Folder = struct {
    fd: sys.fd_t = -1,
    path: ?sys.Path = null,
    at: i32 = -1,
    above: i32 = -1,
    /// What is in its own folders counts too.
    deep: bool = false,
    within: [most]i32 = undefined,
    count: usize = 0,

    /// The one called `name` where programs keep what belongs to the person.
    pub fn init(env: sys.Environ, name: [:0]const u8, deep: bool) Folder {
        const path = (sys.appFolder(env, "XDG_DATA_HOME", ".local/share", name) catch return .{}) orelse return .{};
        var n: Folder = .{ .path = path, .deep = deep };
        n.fd = @intCast(sys.check(linux.inotify_init1(IN.NONBLOCK | IN.CLOEXEC)) catch return .{});
        _ = n.look();
        return n;
    }
    pub fn deinit(n: *Folder) void {
        if (n.fd >= 0) sys.close(n.fd);
        n.* = .{};
    }

    /// Listens to the folder, or to the one it will be in. True: it is there since now.
    fn look(n: *Folder) bool {
        const f = &n.path.?;
        if (n.at >= 0) return false;
        // The one above first: what is made in between isn't missed.
        if (n.above < 0) if (f.parent()) |p| if (sys.Path.from(p)) |up| {
            n.above = n.watch(&up, IN.CREATE | IN.MOVED_TO);
        } else |_| {};
        n.at = n.watch(f, if (n.deep) written | IN.CREATE | IN.MOVED_FROM else written);
        if (n.at < 0) return false;
        // Much is made beside it that is nothing to us.
        if (n.above >= 0) _ = linux.inotify_rm_watch(n.fd, n.above);
        n.above = -1;
        n.lookWithin();
        return true;
    }
    /// The folders in it, as they are now.
    fn lookWithin(n: *Folder) void {
        if (!n.deep or n.at < 0) return;
        const before = n.within;
        const had = n.count;
        n.count = 0;
        var names: Lister = .open(n.path.?.z());
        defer names.close();
        while (names.next()) |x| {
            if (n.count == most or x.name[0] == '.') continue;
            const inner = sys.Path.join(&.{ n.path.?.slice(), x.name }) catch continue;
            // A file is none, and isn't listened to. Of a folder that was heard already this is the same number again.
            const got = n.watch(&inner, written | IN.MOVED_FROM);
            if (got < 0) continue;
            n.within[n.count] = got;
            n.count += 1;
        }
        // One that was carried elsewhere would still be heard there.
        for (before[0..had]) |old| if (std.mem.findScalar(i32, n.within[0..n.count], old) == null) {
            _ = linux.inotify_rm_watch(n.fd, old);
        };
    }
    fn watch(n: *Folder, path: *const sys.Path, what: u32) i32 {
        return @intCast(sys.check(linux.inotify_add_watch(n.fd, path.z(), what | IN.ONLYDIR)) catch return -1);
    }

    /// True: something in it was written.
    pub fn take(n: *Folder) bool {
        if (n.fd < 0) return false;
        var any = false;
        var others = false;
        var buf: [4096]u8 align(@alignOf(linux.inotify_event)) = undefined;
        while (true) {
            const got = sys.read(n.fd, &buf) catch 0;
            if (got == 0) break;
            var i: usize = 0;
            while (i < got) {
                const e: *const linux.inotify_event = @ptrCast(@alignCast(&buf[i]));
                i += @sizeOf(linux.inotify_event) + e.len;
                // More happened than the kernel keeps.
                if (e.mask & IN.Q_OVERFLOW != 0) others = true;
                if (e.wd != n.at) {
                    any = any or std.mem.findScalar(i32, n.within[0..n.count], e.wd) != null;
                    continue;
                }
                any = true;
                others = others or e.mask & IN.ISDIR != 0;
                // It went away, or has another name now.
                if (e.mask & (IN.IGNORED | IN.MOVE_SELF) != 0) {
                    if (e.mask & IN.MOVE_SELF != 0) _ = linux.inotify_rm_watch(n.fd, n.at);
                    n.at = -1;
                }
            }
        }
        if (others) n.lookWithin();
        if (n.at < 0 and n.look()) any = true;
        return any or others;
    }
};

test "the folder of the Clock app is heard, also if it comes later, goes, and comes again" {
    const t = std.testing;
    const pf = zui.os.private_file;
    const dir = try pf.testing_dir.make("glow-folder");
    defer pf.testing_dir.removeTree(dir.slice()) catch {};
    var b: [5000]u8 = undefined;
    const env: sys.Environ = .{ .block = &[_:null]?[*:0]const u8{try std.fmt.bufPrintSentinel(&b, "XDG_DATA_HOME={s}", .{dir.slice()}, 0)} };
    var n: Folder = .init(env, "noon", false);
    defer n.deinit();
    try t.expect(n.fd >= 0 and !n.take());
    const beside = try sys.Path.join(&.{ dir.slice(), "other" });
    try pf.replace(beside.slice(), "x");
    try t.expect(!n.take());
    const folder = try sys.Path.join(&.{ dir.slice(), "noon" });
    const file = try sys.Path.join(&.{ dir.slice(), "noon", "state" });
    for (0..2) |_| {
        try sys.makePath(folder.slice(), 0o700);
        try pf.replace(file.slice(), "1");
        try t.expect(n.take());
        try t.expect(!n.take());
        try pf.replace(file.slice(), "2");
        try t.expect(n.take());
        try t.expect(!n.take());
        // Nothing beside it is heard now.
        try pf.replace(beside.slice(), "y");
        try t.expect(!n.take());
        try pf.testing_dir.removeTree(folder.slice());
        try t.expect(n.take());
        try t.expect(!n.take());
    }
    // Without a place for it nobody listens, and nothing breaks.
    var none: Folder = .init(.{ .block = &[_:null]?[*:0]const u8{} }, "noon", false);
    defer none.deinit();
    try t.expect(none.fd < 0 and !none.take());
}

test "in a folder of folders each is heard, the ones that come later too, and none that was carried away" {
    const t = std.testing;
    const pf = zui.os.private_file;
    const dir = try pf.testing_dir.make("glow-folders");
    defer pf.testing_dir.removeTree(dir.slice()) catch {};
    var b: [5000]u8 = undefined;
    const env: sys.Environ = .{ .block = &[_:null]?[*:0]const u8{try std.fmt.bufPrintSentinel(&b, "XDG_DATA_HOME={s}", .{dir.slice()}, 0)} };
    const at = struct {
        fn at(d: *const sys.Path, name: []const u8) !sys.Path {
            return .join(&.{ d.slice(), name });
        }
    }.at;
    try sys.makePath((try at(&dir, "calendars/home")).slice(), 0o700);
    var n: Folder = .init(env, "calendars", true);
    defer n.deinit();
    try t.expect(!n.take());
    try pf.replace((try at(&dir, "calendars/home/a.ics")).slice(), "1");
    try t.expect(n.take() and !n.take());
    // A new one, and right after it something in it.
    try sys.makePath((try at(&dir, "calendars/work")).slice(), 0o700);
    try t.expect(n.take() and !n.take());
    try pf.replace((try at(&dir, "calendars/work/b.ics")).slice(), "1");
    try t.expect(n.take() and !n.take());
    sys.removeIfThere((try at(&dir, "calendars/work/b.ics")).z()) catch {};
    try t.expect(n.take() and !n.take());
    // Another name for it, and then it is somewhere else.
    try t.expectEqual(0, linux.rename((try at(&dir, "calendars/work")).z(), (try at(&dir, "calendars/office")).z()));
    try t.expect(n.take() and !n.take());
    try t.expectEqual(2, n.count);
    try pf.replace((try at(&dir, "calendars/office/c.ics")).slice(), "1");
    try t.expect(n.take() and !n.take());
    try t.expectEqual(0, linux.rename((try at(&dir, "calendars/office")).z(), (try at(&dir, "elsewhere")).z()));
    try t.expect(n.take());
    try t.expectEqual(1, n.count);
    _ = n.take();
    try pf.replace((try at(&dir, "elsewhere/c.ics")).slice(), "2");
    try t.expect(!n.take());
    // All of it goes, and comes again with something in it.
    try pf.testing_dir.removeTree((try at(&dir, "calendars")).slice());
    try t.expect(n.take());
    _ = n.take();
    try sys.makePath((try at(&dir, "calendars/home")).slice(), 0o700);
    try t.expect(n.take());
    try pf.replace((try at(&dir, "calendars/home/a.ics")).slice(), "1");
    try t.expect(n.take());
}
