//! Waits for cameras that are opened and closed, and for what WirePlumber writes, and tells whoever asks.
//!
//! Most apps take a camera by themselves, straight from Linux, which tells nobody who it was: only that somebody opened
//! it, and then we look who has it. The others go through PipeWire, and so does every microphone. There WirePlumber knows
//! who it is, and our script in it writes that down.
//!
//! It costs nothing while nobody uses anything, and is written once each time an app is done.

const std = @import("std");
const zui = @import("zui");
const line = @import("line");
const words = @import("words.zig");
const holders = @import("holders.zig");
const List = @import("list.zig").List;
const private_file = zui.os.private_file;
const sys = zui.os.sys;
const linux = std.os.linux;
const IN = linux.IN;
const Allocator = std.mem.Allocator;
const eql = std.mem.eql;
const ms = std.time.ns_per_ms;

/// An app that only wants to know which cameras there are opens each for a moment. Who has it open that long uses it.
const held = 1000 * ms;
/// But so long after the first was opened it is looked in any case.
const longest = 3 * held;
/// What is closed is closed several times at once.
const closing = 50 * ms;
/// One camera has up to four files; more than this aren't watched.
const most_cameras = 32;
/// More than this was not written by us.
const most_text = 64 << 10;
/// What WirePlumber's script calls its file.
const theirs = "ryo-uses";

/// Where things are, for the tests somewhere else.
pub const Places = struct {
    dev: []const u8 = "/dev",
    /// Our file. Null: nothing is kept.
    file: ?sys.Path = null,
    /// WirePlumber's folder.
    pipes: ?sys.Path = null,

    pub fn of(env: sys.Environ) Places {
        const ours = sys.appFolder(env, "XDG_STATE_HOME", ".local/state", "ryo") catch null;
        return .{
            .file = if (ours) |o| sys.Path.join(&.{ o.slice(), "uses" }) catch null else null,
            .pipes = sys.appFolder(env, "XDG_STATE_HOME", ".local/state", "wireplumber") catch null,
        };
    }
};

pub const Server = line.Server(words.Asked, struct {});

pub const Part = struct {
    gpa: Allocator,
    places: Places,
    server: Server,
    /// Linux writes here what happened to the files below.
    news: sys.fd_t,
    /// The numbers by which it names our folders; -1 is none.
    dev: i32 = -1,
    pipes: i32 = -1,
    cameras: [most_cameras]line.Short(32) = undefined,
    numbers: [most_cameras]i32 = undefined,
    count: usize = 0,
    /// Who took a camera by themselves, and who used something through PipeWire.
    direct: List = .{},
    piped: List = .{},
    /// When it is looked who has a camera open, and when the first reason for it came.
    look: ?u64 = null,
    first: u64 = 0,
    /// Looks so far, for the tests and the bench.
    looks: u64 = 0,

    pub fn init(gpa: Allocator, server: Server, places: Places) sys.Error!Part {
        const news: sys.fd_t = @intCast(try sys.check(linux.inotify_init1(IN.CLOEXEC | IN.NONBLOCK)));
        var p: Part = .{ .gpa = gpa, .places = places, .server = server, .news = news };
        if (places.file) |f| if (private_file.readAlloc(gpa, f.z(), most_text, null)) |text| {
            defer gpa.free(text);
            p.direct.read(text);
            for (p.direct.items()) |*o| o.direct = true;
        } else |_| {};
        if (places.pipes) |f| {
            // WirePlumber makes it when it writes for the first time, and then we would have to wait for that.
            sys.makePath(f.slice(), 0o700) catch {};
            p.pipes = p.watch(f, IN.MOVED_TO | IN.CLOSE_WRITE);
            p.hear();
        }
        // A camera is there when its file is, and is ours to use when its rights say so, a moment later.
        if (sys.Path.from(places.dev)) |d| {
            p.dev = p.watch(d, IN.CREATE | IN.ATTRIB);
            var folder: holders.Folder = .open(d.z());
            defer folder.close();
            while (folder.next()) |name| p.found(name);
        } else |_| {}
        if (p.count > 0) p.look = 0;
        return p;
    }
    pub fn deinit(p: *Part) void {
        // The session ends, and with it what is in use.
        if (p.ended(&.{}, @intCast(@divFloor(sys.wallNs(), std.time.ns_per_s)))) p.keep();
        sys.close(p.news);
        p.server.deinit();
    }
    fn watch(p: *Part, path: sys.Path, what: u32) i32 {
        return @intCast(sys.check(linux.inotify_add_watch(p.news, path.z(), what)) catch return -1);
    }

    /// A file of a camera, perhaps.
    fn found(p: *Part, name: []const u8) void {
        const number = std.mem.cutPrefix(u8, name, "video") orelse return;
        _ = std.fmt.parseInt(u16, number, 10) catch return;
        for (p.cameras[0..p.count]) |*c| if (eql(u8, c.slice(), name)) return;
        if (p.count == most_cameras) return;
        const w = p.watch(sys.Path.join(&.{ p.places.dev, name }) catch return, IN.OPEN | IN.CLOSE);
        // Nobody may open it, we neither: then there is nothing to hear. When that changes we are told.
        if (w < 0) return;
        p.cameras[p.count] = .of(name);
        p.numbers[p.count] = w;
        p.count += 1;
    }

    /// Everything there is to do now.
    pub fn turn(p: *Part, now: u64, wall: i64) void {
        p.happened(now);
        if (p.look) |at| if (now >= at) {
            p.look = null;
            p.looks += 1;
            const apps = holders.of(p.places.dev, p.cameras[0..p.count]);
            p.hold(&apps, wall);
        };
        while (p.server.next()) |e| switch (e) {
            .asked => |a| a.from.owed = true,
            .came, .went => {},
        };
        while (p.server.owed()) |g| {
            for (p.piped.items()) |o| g.say(words.Said{ .one = o });
            for (p.direct.items()) |o| g.say(words.Said{ .one = o });
            g.say(words.Said{ .done = {} });
        }
    }
    /// Sleeps until something happens, or `end` can be read.
    pub fn wait(p: *Part, end: sys.fd_t) void {
        p.server.flush();
        const in = linux.POLL.IN;
        var fds = [_]linux.pollfd{
            .{ .fd = end, .events = in, .revents = 0 },
            .{ .fd = p.server.fd, .events = in, .revents = 0 },
            .{ .fd = p.news, .events = in, .revents = 0 },
        };
        sys.poll(&fds, if (p.look) |at| at -| sys.monoNs() else null) catch {};
    }

    fn happened(p: *Part, now: u64) void {
        var buf: [4096]u8 align(@alignOf(linux.inotify_event)) = undefined;
        while (true) {
            const n = sys.read(p.news, &buf) catch return;
            var at: usize = 0;
            while (at < n) {
                const e: *const linux.inotify_event = @ptrCast(@alignCast(&buf[at]));
                at += @sizeOf(linux.inotify_event) + e.len;
                // So much happened that some of it was lost.
                if (e.mask & IN.Q_OVERFLOW != 0) {
                    p.due(now, held);
                    p.hear();
                } else if (e.wd == p.dev) {
                    p.found(e.getName() orelse continue);
                } else if (e.wd == p.pipes) {
                    if (eql(u8, e.getName() orelse continue, theirs)) p.hear();
                } else if (e.mask & IN.IGNORED != 0) {
                    p.unplugged(e.wd);
                    p.due(now, closing);
                } else if (e.mask & IN.OPEN != 0) {
                    p.due(now, held);
                } else if (e.mask & IN.CLOSE != 0) {
                    if (p.anyDirect()) p.due(now, closing);
                }
            }
        }
    }
    fn due(p: *Part, now: u64, after: u64) void {
        if (p.look == null) p.first = now;
        p.look = @min(now + after, p.first + longest);
    }
    fn unplugged(p: *Part, number: i32) void {
        const i = std.mem.findScalar(i32, p.numbers[0..p.count], number) orelse return;
        p.count -= 1;
        p.cameras[i] = p.cameras[p.count];
        p.numbers[i] = p.numbers[p.count];
    }
    fn anyDirect(p: *Part) bool {
        for (p.direct.items()) |*o| if (o.now) return true;
        return false;
    }

    /// These have a camera open now.
    fn hold(p: *Part, apps: *const holders.Apps, wall: i64) void {
        var news = false;
        for (apps.items()) |*name| {
            const o = p.direct.get(.camera, name.slice()) orelse continue;
            if (o.now) continue;
            o.* = .{ .device = .camera, .app = name.*, .direct = true, .now = true, .last = wall };
            news = true;
        }
        if (p.ended(apps, wall)) {
            p.keep();
            news = true;
        }
        if (news) p.server.owe();
    }
    /// Who isn't among these any more is done. True: somebody is.
    fn ended(p: *Part, apps: *const holders.Apps, wall: i64) bool {
        var any = false;
        for (p.direct.items()) |*o| if (o.now and !apps.has(o.app.slice())) {
            o.now = false;
            o.last = wall;
            any = true;
        };
        return any;
    }

    /// What WirePlumber's script wrote.
    fn hear(p: *Part) void {
        const folder = p.places.pipes orelse return;
        const at = sys.Path.join(&.{ folder.slice(), theirs }) catch return;
        const text = private_file.readAlloc(p.gpa, at.z(), most_text, null) catch |err| {
            // Nobody used anything yet.
            if (err != error.NotFound) complain("can't read what WirePlumber wrote", err);
            return;
        };
        defer p.gpa.free(text);
        p.piped.told(text);
        p.server.owe();
    }
    fn keep(p: *Part) void {
        const at = p.places.file orelse return;
        var text: [words.most * (@sizeOf(line.Name) + 32)]u8 = undefined;
        var w: std.Io.Writer = .fixed(&text);
        p.direct.write(&w) catch unreachable;
        if (std.fs.path.dirname(at.slice())) |folder| sys.makePath(folder, 0o700) catch {};
        // Nobody waits for it on the disk: if the power goes now, one time of use is a little older than it was.
        private_file.replaceQuick(at.slice(), w.buffered()) catch |err| complain("can't keep who used a camera", err);
    }
};

fn complain(what: []const u8, err: anyerror) void {
    if (!@import("builtin").is_test) std.debug.print("ryo-uses: {s}: {s}\n", .{ what, sys.describe(err) });
}
