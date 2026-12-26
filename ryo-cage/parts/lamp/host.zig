//! The displays and their lights, between whoever asks and the wires.
//!
//! A monitor is slow and easily confused, and a change may be written into a memory chip of its that doesn't last for
//! ever. So one thing is said at a time, with the pauses the standard asks for; of a slider that is moved only every now
//! and then a step gets through, and the last one always; and what it is already isn't said again. How bright it is then
//! is read back, for some say yes and don't do it: what is told is how it is, not how it was wished.

const std = @import("std");
const zui = @import("zui");
const line = @import("line");
const Link = @import("bus").Link;
const words = @import("words.zig");
const ddc = @import("ddc.zig");
const screens = @import("screens.zig");
const sys = zui.os.sys;
const linux = std.os.linux;
const Allocator = std.mem.Allocator;
const eql = std.mem.eql;

const ms = std.time.ns_per_ms;
const second = std.time.ns_per_s;
const never = std.math.maxInt(u64);

/// A step goes out once the slider has rested that long, or after so long without a rest.
const settled = 50 * ms;
const longest = 400 * ms;
/// A built-in light is quick, and wears nothing out.
const quickly = 30 * ms;
/// So long after the last step it is looked at whether it did what was asked.
const proof = 600 * ms;
/// So often one thing is tried, each time after a longer wait; and so often all of that.
const most_tries = 5;
const most_rounds = 4;
/// After a cable was plugged in, a monitor needs a moment.
const plugging = 700 * ms;
/// What was read so long ago is still true.
const fresh = second;
/// It stays that long after the last one left.
pub const linger = 25 * second;

const Screen = struct {
    found: screens.Found,
    how: words.How,
    /// What it said last, or was told since.
    level: ddc.Level = .{ .now = 0, .most = 0 },
    /// What was asked for in hundredths and is so now: not every light has a hundred steps.
    told: ?u8 = null,
    want: ?u8 = null,
    /// When the first and the last wish came that it hasn't heard yet.
    first: u64 = 0,
    moved: u64 = 0,
    /// It was asked how it is, and the answer is to be read.
    asked: bool = false,
    /// When it is to be asked. Null: not at all.
    look: ?u64 = 0,
    read: u64 = 0,
    /// It is left alone until then.
    quiet: u64 = 0,
    /// It was told something, and what it said after wasn't that.
    doubt: bool = false,
    proving: bool = false,
    tries: u6 = 0,
    rounds: u8 = 0,

    fn percent(s: *const Screen) u8 {
        if (s.want) |w| return w;
        if (s.told) |v| if (s.raw(v) == s.level.now) return v;
        if (s.level.most == 0) return 0;
        return @intCast((@as(u64, s.level.now) * 100 + s.level.most / 2) / s.level.most);
    }
    fn raw(s: *const Screen, v: u8) u32 {
        const got: u32 = @intCast((@as(u64, @min(v, 100)) * s.level.most + 50) / 100);
        // Some built-in displays are black at nothing, and then nobody finds the slider again.
        return if (s.found.way == .built_in) @max(got, 1, s.level.most / 100) else got;
    }
    fn known(s: *const Screen, now: u64) bool {
        return s.how == .can and now < s.read + fresh;
    }
    fn due(s: *const Screen) ?u64 {
        if (s.want == null or s.how != .can) return null;
        return if (s.found.way == .built_in) s.first + quickly else @min(s.moved + settled, s.first + longest);
    }
};

/// `Wires`: see wires.zig.
pub fn Part(comptime Wires: type) type {
    return struct {
        const Self = @This();

        server: line.Server(words.Asked, Mine),
        wires: *Wires,
        /// Before /sys. Only tests have something there.
        root: []const u8,
        /// The system's bus, where logind changes a built-in light for whoever sits at the computer. Only looked for
        /// if there is one.
        link: Link,
        /// The kernel says there when something is plugged in, and when a built-in light changed.
        news: ?sys.fd_t,
        /// The guests and the news, as one thing to wait for.
        ears: sys.fd_t,
        screens: [words.most]Screen = undefined,
        count: usize = 0,
        /// When to look which displays there are.
        search: ?u64 = 0,
        now: u64 = 0,
        end: u64,

        const Mine = struct { n: u32 = 0 };

        pub fn init(gpa: Allocator, env: sys.Environ, wires: *Wires, root: []const u8) line.place.Error!Self {
            var server: line.Server(words.Asked, Mine) = try .init(gpa, env, "lamp");
            errdefer server.deinit();
            const ears: sys.fd_t = @intCast(try sys.check(linux.epoll_create1(linux.EPOLL.CLOEXEC)));
            errdefer sys.close(ears);
            const news = listen();
            for ([_]?sys.fd_t{ server.fd, news }) |fd| if (fd) |it| {
                var event: linux.epoll_event = .{ .events = linux.EPOLL.IN, .data = .{ .fd = it } };
                _ = try sys.check(linux.epoll_ctl(ears, linux.EPOLL.CTL_ADD, it, &event));
            };
            return .{
                .server = server,
                .wires = wires,
                .root = root,
                .link = .{ .gpa = gpa, .env = env, .sizes = .{ .in = 64 << 10, .out = 4 << 10, .scratch = 4 << 10 }, .which = .system, .again = null },
                .news = news,
                .ears = ears,
                .end = sys.monoNs() + linger,
            };
        }
        pub fn deinit(p: *Self) void {
            p.link.deinit();
            sys.close(p.ears);
            if (p.news) |fd| sys.close(fd);
            p.server.deinit();
        }

        /// The kernel's own announcements. Without them it is only looked when somebody comes.
        fn listen() ?sys.fd_t {
            const fd: sys.fd_t = @intCast(sys.check(linux.socket(linux.AF.NETLINK, linux.SOCK.DGRAM | linux.SOCK.CLOEXEC | linux.SOCK.NONBLOCK, linux.NETLINK.KOBJECT_UEVENT)) catch return null);
            const address: linux.sockaddr.nl = .{ .pid = 0, .groups = 1 };
            _ = sys.check(linux.bind(fd, @ptrCast(&address), @sizeOf(linux.sockaddr.nl))) catch {
                sys.close(fd);
                return null;
            };
            return fd;
        }

        /// Everything there is to do, and then a wait for more. False: nobody needs it any more.
        pub fn turn(p: *Self) bool {
            const until = p.work(sys.monoNs()) orelse return false;
            p.link.wait(p.ears, until) catch p.link.lost(p.now);
            return true;
        }

        /// All of it but the wait. When to come again though nothing happens. Null: it has ended.
        pub fn work(p: *Self, now: u64) ?u64 {
            p.now = now;
            p.hear();
            while (p.server.next()) |e| switch (e) {
                .came => p.lookAgain(),
                .went => {},
                .asked => |a| p.does(a.from, &a.what),
            };
            if (p.server.guests.items.len > 0) p.end = now + linger;
            if (now >= p.end) return null;
            if (p.search) |at| if (now >= at) p.find();
            p.bus();

            var next: u64 = @min(p.end, p.search orelse never);
            for (p.screens[0..p.count]) |*s| next = @min(next, p.step(s));
            while (p.server.owed()) |g| {
                for (p.screens[0..p.count]) |*s| g.say(words.Said{ .one = .{ .screen = s.found.name, .how = s.how, .to = s.percent() } });
                g.say(words.Said{ .done = .{ .heard = g.mine.n } });
            }
            p.server.flush();
            return next;
        }

        fn does(p: *Self, from: *line.Server(words.Asked, Mine).Guest, what: *const words.Asked) void {
            switch (what.*) {
                .look => p.lookAgain(),
                .set => |w| {
                    from.mine.n = w.n;
                    from.owed = true;
                    const s = for (p.screens[0..p.count]) |*s| {
                        if (eql(u8, s.found.name.slice(), w.screen.slice())) break s;
                    } else return;
                    if (s.how != .can) return;
                    const to = @min(w.to, 100);
                    if (s.percent() == to) return;
                    if (s.want == null) s.first = p.now;
                    s.want = to;
                    s.moved = p.now;
                    // Others who look at it see it move too.
                    p.server.owe();
                },
            }
        }

        // ── which there are ──────────────────────────────────────────────────────────────────────

        /// Somebody wants to know: what was true a while ago may not be any more.
        fn lookAgain(p: *Self) void {
            for (p.screens[0..p.count]) |*s| {
                if (s.found.way != .wires and s.found.way != .built_in) continue;
                if (s.look != null or s.asked or s.known(p.now)) continue;
                s.look = p.now;
                s.rounds = 0;
            }
            if (p.news == null or p.wayless()) p.search = p.search orelse p.now;
        }
        /// One had no way: the right to it may have come since.
        fn wayless(p: *Self) bool {
            for (p.screens[0..p.count]) |*s| if (s.how == .forbidden) return true;
            return false;
        }

        fn find(p: *Self) void {
            p.search = null;
            var all: [words.most]screens.Found = undefined;
            const n = screens.find(p.root, p.wires, &all);
            var next: [words.most]Screen = undefined;
            var same = n == p.count;
            for (all[0..n], next[0..n], 0..) |f, *s, i| {
                s.* = for (p.screens[0..p.count], 0..) |*old, k| {
                    // Another monitor at the same plug is another one.
                    if (!eql(u8, old.found.name.slice(), f.name.slice()) or old.found.who != f.who or !old.found.way.same(f.way)) continue;
                    if (k != i) same = false;
                    break old.*;
                } else new: {
                    same = false;
                    const how: words.How = switch (f.way) {
                        .none => .none,
                        .forbidden => .forbidden,
                        .wires, .built_in => .looking,
                    };
                    break :new .{ .found = f, .how = how, .look = if (how == .looking) p.now else null };
                };
                // It was plugged in again, or woke up.
                if (s.look == null and !s.known(p.now) and (f.way == .wires or f.way == .built_in)) {
                    s.look = p.now;
                    s.rounds = 0;
                }
            }
            @memcpy(p.screens[0..n], next[0..n]);
            p.count = n;
            if (!same) p.server.owe();
            for (p.screens[0..n]) |*s| if (s.found.way == .built_in and !p.link.works and p.link.again == null) {
                p.link.tries = 0;
                p.link.again = p.now;
            };
        }

        fn hear(p: *Self) void {
            const fd = p.news orelse return;
            var buf: [8192]u8 = undefined;
            for (0..64) |_| {
                const n = sys.read(fd, &buf) catch |err| {
                    // It said more than there was room for.
                    if (err == error.Failed and sys.last == .NOBUFS) p.search = p.now + plugging;
                    return;
                };
                p.said(buf[0..n]);
            }
        }
        /// "change@/devices/…", and then one line after the other with a zero at its end.
        pub fn said(p: *Self, message: []const u8) void {
            var lines = std.mem.splitScalar(u8, message, 0);
            while (lines.next()) |l| {
                if (eql(u8, l, "SUBSYSTEM=drm")) p.search = p.now + plugging;
                if (eql(u8, l, "SUBSYSTEM=backlight")) for (p.screens[0..p.count]) |*s| if (s.found.way == .built_in and s.want == null) {
                    s.look = p.now;
                };
            }
        }

        // ── one of them ──────────────────────────────────────────────────────────────────────────

        /// What is to be done with it now. When it is to be looked at again.
        fn step(p: *Self, s: *Screen) u64 {
            for (0..4) |_| {
                const at = @max(s.quiet, if (s.asked) p.now else @min(s.due() orelse never, s.look orelse never));
                if (at > p.now) return at;
                if (s.asked) p.answer(s) else if ((s.due() orelse never) <= p.now) p.tell(s) else p.ask(s);
            }
            return p.now;
        }

        fn ask(p: *Self, s: *Screen) void {
            switch (s.found.way) {
                .built_in => |*name| p.heard(s, p.lit(name.slice()) orelse return p.failed(s)),
                .wires => |n| {
                    p.wires.write(n, &ddc.ask(ddc.light)) catch return p.failed(s);
                    s.asked = true;
                    // One that didn't answer in time gets more of it.
                    s.quiet = p.after(ddc.thinks_ms + 15 * @as(u64, s.tries));
                },
                .none, .forbidden => s.look = null,
            }
        }
        fn answer(p: *Self, s: *Screen) void {
            s.asked = false;
            var bytes: ddc.Answer = undefined;
            p.wires.read(s.found.way.wires, &bytes) catch return p.failed(s);
            const level = ddc.read(&bytes, ddc.light) catch |err| switch (err) {
                error.Unknown => {
                    s.look = null;
                    s.want = null;
                    return p.is(s, .none);
                },
                error.NotYet, error.Garbled => return p.failed(s),
            };
            s.quiet = p.after(ddc.rests_ms);
            p.heard(s, level);
        }
        fn heard(p: *Self, s: *Screen, level: ddc.Level) void {
            s.tries = 0;
            s.rounds = 0;
            s.look = null;
            s.read = p.now;
            // Some still say how it was for a while. They are asked twice before they are believed.
            if (s.proving and !s.doubt and level.now != s.level.now) {
                s.doubt = true;
                s.look = p.now + second;
                return;
            }
            s.proving = false;
            s.doubt = false;
            const was = s.percent();
            s.level = level;
            if (s.percent() != was) p.server.owe();
            p.is(s, .can);
        }
        fn tell(p: *Self, s: *Screen) void {
            const to = s.want.?;
            const raw = s.raw(to);
            if (raw != s.level.now) {
                switch (s.found.way) {
                    .wires => |n| {
                        p.wires.write(n, &ddc.tell(ddc.light, @intCast(raw))) catch return p.failed(s);
                        s.quiet = p.after(ddc.rests_ms);
                    },
                    .built_in => |*name| if (p.link.works) {
                        // Whether it worked is seen by looking.
                        _ = p.link.conn.call("org.freedesktop.login1", "/org/freedesktop/login1/session/auto", "org.freedesktop.login1.Session", "SetBrightness", "ssu", .{ "backlight", name.slice(), raw });
                    } else return p.failed(s),
                    .none, .forbidden => unreachable,
                }
                s.level.now = raw;
                s.proving = true;
                s.doubt = false;
            }
            s.tries = 0;
            s.told = to;
            s.want = null;
            // What was to be read before is old now.
            s.look = p.now + proof;
        }
        /// It didn't hear, or can't be heard. Another try after a while; one that never answers is left alone.
        fn failed(p: *Self, s: *Screen) void {
            s.tries += 1;
            if (s.tries < most_tries) {
                s.quiet = p.after(@as(u64, ddc.rests_ms) << s.tries - 1);
                return;
            }
            s.tries = 0;
            s.want = null;
            s.proving = false;
            s.doubt = false;
            s.rounds += 1;
            s.look = if (s.rounds < most_rounds) p.now + 2 * second * @as(u64, s.rounds) else null;
            p.is(s, .silent);
        }
        /// A pause begins when the last word was said, and saying it takes a moment too.
        fn after(p: *Self, wait: u64) u64 {
            return p.wires.clock() + wait * ms;
        }
        fn is(p: *Self, s: *Screen, how: words.How) void {
            if (s.how == how) return;
            s.how = how;
            p.server.owe();
        }

        /// How bright a built-in one is.
        fn lit(p: *Self, name: []const u8) ?ddc.Level {
            var path: [4096]u8 = undefined;
            const dir = std.fmt.bufPrint(&path, "{s}/sys/class/backlight/{s}", .{ p.root, name }) catch return null;
            var buf: [32]u8 = undefined;
            const most = std.fmt.parseInt(u32, screens.text(dir, "max_brightness", &buf), 10) catch return null;
            const now = std.fmt.parseInt(u32, screens.text(dir, "brightness", &buf), 10) catch return null;
            if (most == 0) return null;
            return .{ .now = @min(now, most), .most = most };
        }

        fn bus(p: *Self) void {
            const l = &p.link;
            if (!l.works and l.again == null) return;
            _ = l.found(p.now);
            if (!l.works) return;
            while (l.next(sys.monoNs() + ms) catch return l.lost(p.now)) |m| if (m.kind == .reply) l.welcomed();
        }
    };
}
