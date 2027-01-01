//! Sticks, drives, phones and cameras on USB: a word when one comes, and when it is gone.
//!
//! The kernel says that something happened, and its folders say what is there. So it also works for what nobody opens, and
//! needs no other program. What is on a drive, and how it is opened, is for Files.

const std = @import("std");
const zui = @import("zui");
const app_mod = @import("app.zig");
const dirs = @import("dirs.zig");
const App = app_mod.App;
const Name = app_mod.Name;
const sys = zui.os.sys;
const linux = std.os.linux;
const eql = std.mem.eql;

/// News come in a burst, and what wakes up from sleep or changes how it speaks is gone for a moment: only what is different
/// after so long without news is told.
const rest = std.time.ns_per_s;
const most = 16;

pub const Thing = struct {
    /// Where it is plugged in, as the kernel counts: "1-4".
    at: Name,
    name: Name,
    what: What,

    const What = enum { drive, phone };
    fn same(a: *const Thing, b: *const Thing) bool {
        return a.what == b.what and eql(u8, a.at.slice(), b.at.slice()) and eql(u8, a.name.slice(), b.name.slice());
    }
};
const Things = struct {
    all: [most]Thing = undefined,
    len: usize = 0,

    fn slice(l: *const Things) []const Thing {
        return l.all[0..l.len];
    }
    fn has(l: *const Things, one: *const Thing) bool {
        for (l.slice()) |*q| if (q.same(one)) return true;
        return false;
    }
};

pub const Plugged = struct {
    /// What the kernel knows is on USB.
    dir: []const u8 = "/sys/bus/usb/devices",
    there: Things = .{},
    look_at: ?u64 = null,
    /// What was said last about one: it goes when there is something newer to say.
    said: [4]struct { name: Name = .{}, id: u32 = 0 } = @splat(.{}),
    next: usize = 0,

    /// What is there already is no news.
    pub fn start(p: *Plugged) void {
        p.there = find(p.dir);
    }
    /// The kernel said something.
    pub fn heard(p: *Plugged, fd: sys.fd_t, now: u64) void {
        if (isUsb(fd)) p.look_at = now + rest;
    }
    /// When to look.
    pub fn step(p: *Plugged, app: *App) ?u64 {
        const at = p.look_at orelse return null;
        if (app.time < at) return at;
        p.look_at = null;
        const was = p.there;
        p.there = find(p.dir);
        for (was.slice()) |*one| if (!p.there.has(one)) p.tell(app, one, false) catch {};
        for (p.there.slice()) |*one| if (!was.has(one)) p.tell(app, one, true) catch {};
        return null;
    }

    pub fn tell(p: *Plugged, app: *App, one: *const Thing, came: bool) !void {
        var b: [400]u8 = undefined;
        const state = if (came) "connected" else "disconnected";
        const n = switch (one.what) {
            .drive => try app.notes.ours(app, "System", .stick, if (came) "USB drive connected" else "USB drive disconnected", one.name.slice()),
            // Until it is unlocked, a phone shows nothing of what is on it.
            .phone => try app.notes.ours(app, "System", .phone, try std.fmt.bufPrint(&b, "{s} {s}", .{ one.name.slice(), state }), if (came) "Unlock it to see its files." else ""),
        };
        n.kind = .plugged;
        if (came) n.actions = &.{.{ .key = "files", .label = "Open Files" }};
        // It is for whoever has it in their hand, and for nobody later.
        n.transient = true;
        n.on_lock = .nothing;
        const said = for (&p.said) |*s| {
            if (eql(u8, s.name.slice(), one.name.slice())) break s;
        } else new: {
            const s = &p.said[p.next];
            p.next = (p.next + 1) % p.said.len;
            s.* = .{ .name = one.name };
            break :new s;
        };
        // Not in the place of the old one: that may lie behind the word of something else.
        if (app.notes.find(said.id)) |old| if (old.kind == .plugged) app.notes.remove(app, old, .expired);
        said.id = n.id;
        app.notes.take(app, n);
    }
};

/// The kernel's news of what is plugged in.
pub fn watch() !sys.fd_t {
    const uevent = 15;
    const fd: sys.fd_t = @intCast(try sys.check(linux.socket(linux.AF.NETLINK, linux.SOCK.DGRAM | linux.SOCK.CLOEXEC | linux.SOCK.NONBLOCK, uevent)));
    errdefer sys.close(fd);
    const address: linux.sockaddr.nl = .{ .pid = 0, .groups = 1 };
    _ = try sys.check(linux.bind(fd, @ptrCast(&address), @sizeOf(linux.sockaddr.nl)));
    return fd;
}
/// Reads all there is. Whether something on USB came or went.
fn isUsb(fd: sys.fd_t) bool {
    var any = false;
    var buf: [8192]u8 = undefined;
    while (true) {
        // So much at once that some of it was lost: then it may have been that.
        const n = sys.read(fd, &buf) catch |e| return any or e != error.WouldBlock;
        if (n == 0) return any;
        // "add@/devices/…", and then its properties, each with a zero after it.
        const what = std.mem.sliceTo(buf[0..n], '@');
        for ([_][]const u8{ "add", "remove", "bind" }) |w| {
            if (eql(u8, w, what)) break;
        } else continue;
        var parts = std.mem.splitScalar(u8, buf[0..n], 0);
        while (parts.next()) |q| any = any or eql(u8, q, "SUBSYSTEM=usb");
    }
}

fn find(dir: []const u8) Things {
    var out: Things = .{};
    const folder = sys.Path.from(dir) catch return out;
    var list: dirs.Lister = .open(folder.z());
    defer list.close();
    while (list.next()) |e| {
        // "1-4:1.0" is one of the things that "1-4" can do.
        const at = e.name[0 .. std.mem.findScalar(u8, e.name, ':') orelse continue];
        const what = kindOf(dir, e.name) orelse continue;
        const known = for (out.all[0..out.len]) |*q| {
            if (eql(u8, q.at.slice(), at)) break q;
        } else null;
        // A phone can have a drive in it as well, with the programs it wants to bring.
        if (known) |q| {
            if (what == .phone and q.what == .drive) q.* = .{ .at = q.at, .name = nameOf(dir, at, what), .what = what };
            continue;
        }
        if (out.len == most) return out;
        out.all[out.len] = .{ .at = .of(at), .name = nameOf(dir, at, what), .what = what };
        out.len += 1;
    }
    return out;
}
fn kindOf(dir: []const u8, one: []const u8) ?Thing.What {
    var b: [3][128]u8 = undefined;
    const class = word(&b[0], dir, one, "bInterfaceClass");
    if (eql(u8, class, "08")) return .drive;
    // Still pictures, which cameras and iPhones speak, and what Android calls it.
    if (eql(u8, class, "06") and eql(u8, word(&b[1], dir, one, "bInterfaceSubClass"), "01")) return .phone;
    return if (eql(u8, word(&b[2], dir, one, "interface"), "MTP")) .phone else null;
}
/// "SanDisk Ultra": who made it, unless its own name says that already.
fn nameOf(dir: []const u8, at: []const u8, what: Thing.What) Name {
    var b: [2][128]u8 = undefined;
    const name = word(&b[0], dir, at, "product");
    const by = word(&b[1], dir, at, "manufacturer");
    if (name.len == 0) return .of(if (by.len > 0) by else if (what == .drive) "USB drive" else "Phone");
    if (what == .phone or by.len == 0 or std.ascii.startsWithIgnoreCase(name, by)) return .of(name);
    var both: [257]u8 = undefined;
    return .of(std.fmt.bufPrint(&both, "{s} {s}", .{ by, name }) catch unreachable);
}
/// A device may say what it likes: only what can be shown is taken.
fn word(b: *[128]u8, dir: []const u8, one: []const u8, file: []const u8) []const u8 {
    const path = sys.Path.join(&.{ dir, one, file }) catch return "";
    const fd = sys.open(path.z(), .{ .ACCMODE = .RDONLY, .CLOEXEC = true }, 0) catch return "";
    defer sys.close(fd);
    const said = std.mem.trim(u8, b[0 .. sys.read(fd, b) catch 0], " \n\t");
    for (said) |*c| if (std.ascii.isControl(c.*)) return "";
    return if (std.unicode.utf8ValidateSlice(said)) said else "";
}

const t = std.testing;

/// What the kernel shows of a computer with things plugged in.
const Usb = struct {
    dir: sys.Path,

    fn init() !Usb {
        return .{ .dir = try private_file.testing_dir.make("ryo-usb") };
    }
    fn deinit(u: *const Usb) void {
        private_file.testing_dir.removeTree(u.dir.slice()) catch {};
    }
    fn plug(u: *const Usb, one: []const u8, files: []const [2][]const u8) !void {
        const folder = try sys.Path.join(&.{ u.dir.slice(), one });
        try sys.makePath(folder.slice(), 0o755);
        // The kernel ends each with a new line.
        for (files) |f| {
            var b: [200]u8 = undefined;
            try private_file.replace((try sys.Path.join(&.{ folder.slice(), f[0] })).slice(), try std.fmt.bufPrint(&b, "{s}\n", .{f[1]}));
        }
    }
    fn pull(u: *const Usb, one: []const u8) !void {
        try private_file.testing_dir.removeTree((try sys.Path.join(&.{ u.dir.slice(), one })).slice());
    }
    fn stick(u: *const Usb) !void {
        try u.plug("1-4", &.{ .{ "manufacturer", "SanDisk" }, .{ "product", "Ultra" } });
        try u.plug("1-4:1.0", &.{.{ "bInterfaceClass", "08" }});
    }
};
const private_file = zui.os.private_file;

test "what is on USB is known by what it can do, and has the name people know it by" {
    const u: Usb = try .init();
    defer u.deinit();
    try u.stick();
    try u.plug("1-2", &.{ .{ "manufacturer", "Logitech" }, .{ "product", "Mouse" } });
    try u.plug("1-2:1.0", &.{.{ "bInterfaceClass", "03" }});
    try u.plug("2-1", &.{ .{ "manufacturer", "Google" }, .{ "product", "Pixel 8" } });
    try u.plug("2-1:1.0", &.{ .{ "bInterfaceClass", "ff" }, .{ "interface", "MTP" } });
    try u.plug("2-1:1.1", &.{.{ "bInterfaceClass", "08" }});
    try u.plug("2-2", &.{ .{ "manufacturer", "HP" }, .{ "product", "HP x796w" } });
    try u.plug("2-2:1.0", &.{.{ "bInterfaceClass", "08" }});
    try u.plug("2-3", &.{});
    try u.plug("2-3:1.0", &.{.{ "bInterfaceClass", "08" }});
    try u.plug("2-4", &.{.{ "product", "iPhone" }});
    try u.plug("2-4:1.0", &.{ .{ "bInterfaceClass", "06" }, .{ "bInterfaceSubClass", "01" } });
    const got = find(u.dir.slice());
    const want = [_]struct { []const u8, []const u8, Thing.What }{ .{ "1-4", "SanDisk Ultra", .drive }, .{ "2-1", "Pixel 8", .phone }, .{ "2-2", "HP x796w", .drive }, .{ "2-3", "USB drive", .drive }, .{ "2-4", "iPhone", .phone } };
    try t.expectEqual(want.len, got.len);
    for (want) |w| try t.expect(got.has(&.{ .at = .of(w[0]), .name = .of(w[1]), .what = w[2] }));
}

test "a stick says that it came and that it is gone, a moment later, in one message; what was there is no news" {
    const s = try @import("notify_tests.zig").Stage.init(.{});
    defer s.deinit();
    const u: Usb = try .init();
    defer u.deinit();
    try u.plug("2-1", &.{.{ "product", "Pixel 8" }});
    try u.plug("2-1:1.0", &.{.{ "interface", "MTP" }});
    const app = &s.app;
    const p = &app.plugged;
    p.dir = u.dir.slice();
    p.start();
    const Act = struct {
        fn news(q: *@TypeOf(s.*), ms: u64) !void {
            q.app.plugged.look_at = q.app.time + rest;
            try q.wait(ms);
            _ = q.app.plugged.step(&q.app);
        }
        fn only(q: *@TypeOf(s.*), title: []const u8, body: []const u8) !void {
            const all = q.app.notes.all.items;
            try t.expectEqual(1, all.len);
            try t.expectEqualStrings(title, all[0].title.text);
            try t.expectEqualStrings(body, all[0].body.text);
        }
    };
    try Act.news(s, 1100);
    try t.expectEqual(0, app.notes.all.items.len);
    try u.stick();
    try Act.news(s, 500);
    try t.expectEqual(0, app.notes.all.items.len);
    try s.wait(600);
    _ = p.step(app);
    try Act.only(s, "USB drive connected", "SanDisk Ultra");
    // Gone and there again before anybody looked, as after sleep: that is no news.
    try u.pull("1-4:1.0");
    try Act.news(s, 500);
    try u.stick();
    try Act.news(s, 1100);
    try Act.only(s, "USB drive connected", "SanDisk Ultra");
    try u.pull("1-4:1.0");
    try Act.news(s, 1100);
    try Act.only(s, "USB drive disconnected", "SanDisk Ultra");
    app.notes.clear(app);
    try u.pull("2-1:1.0");
    try Act.news(s, 1100);
    try Act.only(s, "Pixel 8 disconnected", "");
    try u.plug("2-1:1.0", &.{.{ "interface", "MTP" }});
    try Act.news(s, 1100);
    try Act.only(s, "Pixel 8 connected", "Unlock it to see its files.");
    // The newest word lies in front, also where there was an older one about the same.
    try u.stick();
    try Act.news(s, 1100);
    try u.pull("2-1:1.0");
    try Act.news(s, 1100);
    try t.expectEqual(2, app.notes.all.items.len);
    const d = &app.notes.decks[app.notes.order[0]];
    try t.expectEqualStrings("Pixel 8 disconnected", app.notes.find(d.ids[d.len - 1]).?.title.text);
    try u.pull("1-4:1.0");
    try u.plug("2-1:1.0", &.{.{ "interface", "MTP" }});
    try Act.news(s, 1100);
    app.notes.clear(app);
    try u.pull("2-1:1.0");
    try Act.news(s, 1100);
    try u.plug("2-1:1.0", &.{.{ "interface", "MTP" }});
    try Act.news(s, 1100);
    // Its button opens Files, and it has done what it was for.
    app.notes.press(app, app.notes.all.items[0], 0);
    try t.expectEqualStrings("start buzz", app.did.slice());
    try t.expectEqual(0, app.notes.all.items.len);
}

test "the kernel's news is understood, and its line can be opened" {
    const fd = watch() catch return error.SkipZigTest;
    defer sys.close(fd);
    _ = isUsb(fd);
    var two: [2]i32 = undefined;
    _ = try sys.check(linux.socketpair(linux.AF.UNIX, linux.SOCK.DGRAM | linux.SOCK.NONBLOCK, 0, &two));
    defer for (two) |f| sys.close(f);
    for ([_]struct { []const u8, bool }{
        .{ "add@/devices/x\x00ACTION=add\x00SUBSYSTEM=usb\x00", true },
        .{ "change@/devices/x\x00ACTION=change\x00SUBSYSTEM=usb\x00", false },
        .{ "add@/devices/x\x00ACTION=add\x00SUBSYSTEM=net\x00", false },
        .{ "", false },
    }) |one| {
        try sys.writeAll(two[0], "add@/devices/y\x00SUBSYSTEM=block\x00");
        if (one[0].len > 0) try sys.writeAll(two[0], one[0]);
        try t.expectEqual(one[1], isUsb(two[1]));
    }
}
