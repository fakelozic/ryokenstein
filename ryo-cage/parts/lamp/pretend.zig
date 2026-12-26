//! For the tests and the bench: a computer made of folders, with monitors at its wires.

const std = @import("std");
const zui = @import("zui");
const line = @import("line");
const ddc = @import("ddc.zig");
const host = @import("host.zig");
const words = @import("words.zig");
const wires_mod = @import("wires.zig");
const sys = zui.os.sys;
const linux = std.os.linux;
const FakeBus = zui.dbus.testing.FakeBus;
const eql = std.mem.eql;

pub const gpa = if (@import("builtin").is_test) std.testing.allocator else std.heap.c_allocator;
const ms = std.time.ns_per_ms;

pub const Monitor = struct {
    wires: u16,
    maker: [2]u8 = .{ 0x09, 0xd1 },
    name: []const u8 = "Screen A",
    serial: u8 = 1,
    now: u16 = 50,
    most: u16 = 100,
    /// What it does with what it is told.
    does: enum { right, nothing, mute, unknown, lies } = .right,
    /// So many answers go wrong first.
    bad: usize = 0,
    /// How often it was told something, and asked.
    told: usize = 0,
    asked: usize = 0,
    /// Not before then does it hear again, or answer.
    busy: u64 = 0,
    waiting: ?ddc.Answer = null,
    /// Somebody spoke while it was busy.
    hurried: bool = false,

    pub fn edid(m: *const Monitor) [128]u8 {
        var e: [128]u8 = @splat(0);
        e[8..10].* = m.maker;
        e[12] = m.serial;
        e[57] = 0xfc;
        @memset(e[59..72], ' ');
        @memcpy(e[59..][0..m.name.len], m.name);
        if (m.name.len < 13) e[59 + m.name.len] = '\n';
        return e;
    }
};

pub const Wires = struct {
    monitors: []Monitor,
    allowed: bool = true,
    now: u64 = 1000 * std.time.ns_per_s,
    /// How often one was asked who it is.
    who_asked: usize = 0,

    fn at(w: *Wires, number: u16) wires_mod.Error!*Monitor {
        if (!w.allowed) return error.NotAllowed;
        for (w.monitors) |*m| if (m.wires == number) return m;
        return error.Failed;
    }
    pub fn clock(w: *Wires) u64 {
        return w.now;
    }
    pub fn who(w: *Wires, number: u16, into: *[128]u8) wires_mod.Error!void {
        w.who_asked += 1;
        into.* = (try w.at(number)).edid();
    }
    pub fn write(w: *Wires, number: u16, bytes: []const u8) wires_mod.Error!void {
        const m = try w.at(number);
        if (m.does == .mute) return error.Failed;
        if (w.now < m.busy) m.hurried = true;
        if (eql(u8, bytes, &ddc.ask(ddc.light))) {
            m.asked += 1;
            m.waiting = ddc.answer(ddc.light, m.now, m.most);
            if (m.does == .unknown) m.waiting = ddc.answer(ddc.light, 0, 0);
            if (m.bad > 0) {
                m.bad -= 1;
                m.waiting = if (m.bad % 2 == 0) ddc.nothing else @splat(0xa5);
            }
            m.busy = w.now + ddc.thinks_ms * ms;
            return;
        }
        const to = @as(u16, bytes[4]) << 8 | bytes[5];
        std.debug.assert(eql(u8, bytes, &ddc.tell(ddc.light, to)));
        m.told += 1;
        m.busy = w.now + ddc.rests_ms * ms;
        switch (m.does) {
            .right => m.now = to,
            .lies => m.now = m.most / 4,
            else => {},
        }
    }
    pub fn read(w: *Wires, number: u16, into: []u8) wires_mod.Error!void {
        const m = try w.at(number);
        if (m.does == .mute) return error.Failed;
        if (w.now < m.busy) m.hurried = true;
        @memcpy(into, &(m.waiting orelse return error.Failed));
        m.waiting = null;
    }
};

/// Where the graphics card is in /sys.
pub const card = "/sys/devices/pci0000:00/0000:01:00.0";

pub const Stage = struct {
    room: line.place.Room,
    part: host.Part(Wires),
    wires: Wires,
    fake: FakeBus = .{},
    /// What logind was asked for, one line each.
    lit: std.ArrayList(u8) = .empty,
    vars: [2:null]?[*:0]const u8 = undefined,

    /// In place: it can't move afterwards. What is plugged in is said with `plug` and so on, and then `begin`.
    pub fn init(s: *Stage, monitors: []Monitor) !void {
        s.* = .{ .room = undefined, .part = undefined, .wires = .{ .monitors = monitors } };
        try s.room.init();
        errdefer s.room.deinit();
        for ([_][]const u8{ card ++ "/drm/card1", "/sys/class/drm", "/sys/class/backlight", "/sys/bus/i2c/devices" }) |dir| try s.folder(dir);
    }
    pub fn begin(s: *Stage) !void {
        // Never the bus of the computer the tests run on.
        s.vars = .{ s.room.block[0], "DBUS_SYSTEM_BUS_ADDRESS=unix:path=/nowhere" };
        s.part = try .init(gpa, .{ .block = &s.vars }, &s.wires, s.room.dir.slice());
        // The real kernel has nothing to say here.
        if (s.part.news) |fd| {
            _ = linux.epoll_ctl(s.part.ears, linux.EPOLL.CTL_DEL, fd, null);
            sys.close(fd);
            s.part.news = null;
        }
        s.part.end = s.wires.now + host.linger;
    }
    pub fn deinit(s: *Stage) void {
        if (s.part.link.works) s.fake.stop(&s.part.link.conn);
        s.part.link.works = false;
        s.part.deinit();
        s.lit.deinit(gpa);
        s.room.deinit();
    }

    fn at(s: *Stage, comptime form: []const u8, args: anytype) !sys.Path {
        var buf: [4096]u8 = undefined;
        return sys.Path.from(try std.fmt.bufPrint(&buf, "{s}" ++ form, .{s.room.dir.slice()} ++ args));
    }
    pub fn folder(s: *Stage, path: []const u8) !void {
        const p = try s.at("{s}", .{path});
        try sys.makePath(p.slice(), 0o700);
    }
    pub fn file(s: *Stage, dir: []const u8, name: []const u8, bytes: []const u8) !void {
        const p = try s.at("{s}/{s}", .{ dir, name });
        const fd = try sys.open(p.z(), .{ .ACCMODE = .WRONLY, .CREAT = true, .TRUNC = true }, 0o600);
        defer sys.close(fd);
        try sys.writeAll(fd, bytes);
    }
    /// `from` is a way to `to`.
    fn link(s: *Stage, from: []const u8, to: []const u8) !void {
        const a = try s.at("{s}", .{to});
        const b = try s.at("{s}", .{from});
        _ = try sys.check(linux.symlinkat(a.z(), linux.AT.FDCWD, b.z()));
    }

    /// A plug of the card, and which monitor is in it.
    pub fn plug(s: *Stage, comptime name: []const u8, monitor: ?*const Monitor) !void {
        const dir = card ++ "/drm/card1/card1-" ++ name;
        const there = if (s.at("/sys/class/drm/card1-" ++ name, .{})) |p| (if (sys.stat(p.z(), true)) |_| true else |_| false) else |_| false;
        if (!there) {
            try s.folder(dir);
            try s.link("/sys/class/drm/card1-" ++ name, dir);
        }
        try s.file(dir, "status", if (monitor == null) "disconnected\n" else "connected\n");
        try s.file(dir, "edid", if (monitor) |m| &m.edid() else "");
    }
    /// Wires of the card, or of something else.
    pub fn wire(s: *Stage, comptime n: []const u8, comptime where: []const u8, name: []const u8) !void {
        try s.folder(where ++ "/i2c-" ++ n);
        try s.file(where ++ "/i2c-" ++ n, "name", name);
        try s.link("/sys/bus/i2c/devices/i2c-" ++ n, where ++ "/i2c-" ++ n);
    }
    /// A driver that says which wires belong to a plug.
    pub fn belongs(s: *Stage, comptime plugged: []const u8, comptime n: []const u8) !void {
        try s.link(card ++ "/drm/card1/card1-" ++ plugged ++ "/ddc", "/sys/bus/i2c/devices/i2c-" ++ n);
    }
    pub fn light(s: *Stage, comptime name: []const u8, comptime where: []const u8, kind: []const u8, now: []const u8, top: []const u8) !void {
        const dir = where ++ "/" ++ name;
        try s.folder(dir);
        try s.file(dir, "type", kind);
        try s.file(dir, "brightness", now);
        try s.file(dir, "max_brightness", top);
        try s.link("/sys/class/backlight/" ++ name, dir);
    }

    fn logind(s: *Stage) !void {
        const l = &s.part.link;
        if (l.again == null and !l.works) return;
        if (!l.works) {
            try l.prepare();
            s.fake = .{};
            try s.fake.start(&l.conn, .{ .in = l.in, .out = l.out, .scratch = l.scratch });
            l.works = true;
            l.again = null;
        }
        // Getting in takes some words to and fro.
        for (0..6) |_| {
            try l.conn.flush();
            try s.serve();
            try l.conn.pump(linux.POLL.IN);
        }
    }
    fn serve(s: *Stage) !void {
        while (try s.fake.pending()) {
            const m = try s.fake.receive();
            if (s.fake.serveBus(&m)) continue;
            var r = m.body();
            const what = try r.string();
            const name = try r.string();
            const to = try r.uint32();
            try s.lit.print(gpa, "{s} {s} {s} {d}\n", .{ m.member, what, name, to });
            var buf: [16]u8 = undefined;
            const real = try s.at("/sys/class/backlight/{s}/brightness", .{name});
            const fd = try sys.open(real.z(), .{ .ACCMODE = .WRONLY, .TRUNC = true }, 0);
            defer sys.close(fd);
            try sys.writeAll(fd, try std.fmt.bufPrint(&buf, "{d}\n", .{to}));
            var w = s.fake.reply(&m, "");
            s.fake.send(&w);
        }
    }

    /// So much time goes by. The part is called whenever it wanted to be.
    pub fn wait(s: *Stage, wait_ms: u64) !void {
        const until = s.wires.now + wait_ms * ms;
        var turns: usize = 0;
        while (true) {
            const next = s.part.work(s.wires.now) orelse return error.Ended;
            try s.logind();
            if (next > until and turns > 1) break;
            s.wires.now = @min(until, @max(next, s.wires.now));
            turns += 1;
            // It mustn't be called again and again for nothing.
            if (turns > 40 + wait_ms) return error.Restless;
        }
        s.wires.now = until;
        _ = s.part.work(s.wires.now) orelse return error.Ended;
        try s.logind();
    }
};

/// Somebody who asks, and what they know.
pub const Listener = struct {
    client: line.Client(words.Said),
    all: [words.most]words.One = undefined,
    count: usize = 0,
    coming: usize = 0,
    heard: u32 = 0,
    sent: u32 = 0,
    times: usize = 0,
    /// Every step of the first display that was told.
    steps: std.ArrayList(u8) = .empty,

    pub fn init(s: *Stage) !Listener {
        return .{ .client = try .init(gpa, s.room.env(), "lamp") };
    }
    pub fn deinit(l: *Listener) void {
        l.steps.deinit(gpa);
        l.client.deinit();
    }
    pub fn hear(l: *Listener, s: *Stage) !void {
        while (l.client.next(s.wires.now)) |event| switch (event) {
            .began => {},
            .ended => return error.Ended,
            .said => |said| switch (said) {
                .one => |o| {
                    l.all[l.coming] = o;
                    l.coming += 1;
                },
                .done => |d| {
                    l.count = l.coming;
                    l.coming = 0;
                    l.heard = d.heard;
                    l.times += 1;
                    if (l.count > 0) try l.steps.append(gpa, l.all[0].to);
                },
            },
        };
    }
    pub fn set(l: *Listener, s: *Stage, screen: []const u8, to: u8) !void {
        l.sent += 1;
        try std.testing.expect(l.client.ask(words.Asked{ .set = .{ .screen = .of(screen), .to = to, .n = l.sent } }));
        try s.wait(0);
        try l.hear(s);
    }
    pub fn after(l: *Listener, s: *Stage, wait_ms: u64) !void {
        // In small steps: what is told in between is heard.
        try l.hear(s);
        var left = wait_ms;
        while (true) {
            const some = @min(left, 20);
            try s.wait(some);
            try l.hear(s);
            left -= some;
            if (left == 0) break;
        }
    }
    pub fn expect(l: *Listener, s: *Stage, wait_ms: u64, want: []const u8) !void {
        try l.after(s, wait_ms);
        var b: [2000]u8 = undefined;
        var w: std.Io.Writer = .fixed(&b);
        for (l.all[0..l.count], 0..) |*o, i| {
            if (i > 0) try w.writeAll(", ");
            try w.print("{s} {s}", .{ o.screen.slice(), @tagName(o.how) });
            if (o.how == .can) try w.print(" {d}", .{o.to});
        }
        try std.testing.expectEqualStrings(want, w.buffered());
    }
};
