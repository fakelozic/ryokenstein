//! Pretend players on a pretend bus, with the real part between them and whoever asks it.

const std = @import("std");
const builtin = @import("builtin");
const zui = @import("zui");
const line = @import("line");
const host = @import("host.zig");
const words = @import("words.zig");
const wire = zui.dbus.wire;
const bus = zui.dbus.bus;
const FakeBus = zui.dbus.testing.FakeBus;
const sys = zui.os.sys;
const eql = std.mem.eql;
const gpa = if (builtin.is_test) std.testing.allocator else std.heap.c_allocator;

pub const Player = struct {
    /// What stands behind "org.mpris.MediaPlayer2.", and its place on the bus.
    name: []const u8,
    owner: []const u8,
    there: bool = true,
    called: []const u8 = "",
    status: []const u8 = "Stopped",
    title: []const u8 = "",
    artists: []const []const u8 = &.{},
    art: []const u8 = "",
    next: bool = true,
    control: bool = true,
    /// It hears, and doesn't answer.
    mute: bool = false,
};

pub const Stage = struct {
    room: line.place.Room,
    part: host.Part,
    fake: FakeBus = .{},
    now: u64 = 1000 * std.time.ns_per_s,
    players: []Player,
    /// What players were told, one line each; and how often they were asked what they play.
    told: std.ArrayList(u8) = .empty,
    asked: usize = 0,
    spoils: ?std.Random = null,

    /// In place: it can't move afterwards.
    pub fn init(s: *Stage, players: []Player) !void {
        s.* = .{ .room = undefined, .part = undefined, .players = players };
        try s.room.init();
        errdefer s.room.deinit();
        try s.part.init(gpa, s.room.env());
        s.part.end = s.now + host.linger;
        try s.connect();
        try s.still();
    }
    pub fn deinit(s: *Stage) void {
        if (s.part.link.works) s.fake.stop(&s.part.link.conn);
        s.part.link.works = false;
        s.part.deinit();
        s.told.deinit(gpa);
        s.room.deinit();
    }
    pub fn connect(s: *Stage) !void {
        const l = &s.part.link;
        try l.prepare();
        s.fake = .{};
        try s.fake.start(&l.conn, .{ .in = l.in, .out = l.out, .scratch = l.scratch });
        l.works = true;
        l.again = null;
        s.part.now = s.now;
        s.part.begin();
    }

    pub fn turn(s: *Stage) !bool {
        var any = false;
        const conn = &s.part.link.conn;
        while (try s.fake.pending()) {
            any = true;
            const m = try s.fake.receive();
            if (eql(u8, m.member, "ListNames")) s.names(&m) else if (!s.fake.serveBus(&m)) try s.heard(&m);
        }
        var fds = [_]std.os.linux.pollfd{ conn.pollfd(), .{ .fd = s.part.server.fd, .events = std.os.linux.POLL.IN, .revents = 0 } };
        try sys.poll(&fds, 0);
        if (fds[0].revents != 0 or fds[1].revents != 0) any = true;
        try conn.pump(fds[0].revents);
        _ = s.part.work(s.now);
        try conn.flush();
        return any or try s.fake.pending();
    }
    pub fn still(s: *Stage) !void {
        while (try s.turn()) {}
    }
    pub fn wait(s: *Stage, ms: u64) !void {
        s.now += ms * std.time.ns_per_ms;
        try s.still();
    }

    fn names(s: *Stage, m: *const wire.Message) void {
        var w = s.fake.reply(m, "as");
        const a = w.beginArray(4);
        w.string("org.freedesktop.DBus");
        var b: [300]u8 = undefined;
        for (s.players) |*q| if (q.there) w.string(full(&b, q));
        w.endArray(a);
        s.fake.send(&w);
    }
    fn full(b: *[300]u8, q: *const Player) []const u8 {
        return std.fmt.bufPrint(b, host.family ++ ".{s}", .{q.name}) catch unreachable;
    }
    /// It comes, or goes.
    pub fn comes(s: *Stage, q: *Player, there: bool) !void {
        q.there = there;
        var b: [300]u8 = undefined;
        var w = s.fake.signal(bus.bus_name, bus.bus_path, bus.bus_name, "NameOwnerChanged", "sss");
        w.string(full(&b, q));
        w.string(if (there) "" else q.owner);
        w.string(if (there) q.owner else "");
        s.fake.send(&w);
        try s.still();
    }
    /// It says that something of it changed.
    pub fn says(s: *Stage, q: *const Player) !void {
        var w = s.fake.signal(q.owner, host.path, bus.properties_interface, "PropertiesChanged", "sa{sv}as");
        w.string(host.interface);
        w.endArray(w.beginArray(8));
        w.endArray(w.beginArray(4));
        s.fake.send(&w);
        try s.wait(200);
    }

    fn heard(s: *Stage, m: *const wire.Message) !void {
        if (m.kind != .call) return;
        var b: [300]u8 = undefined;
        const q = for (s.players) |*q| {
            if (q.there and eql(u8, full(&b, q), m.destination)) break q;
        } else return s.fake.failWith(m, "org.freedesktop.DBus.Error.ServiceUnknown", "nobody");
        if (q.mute) return;
        if (eql(u8, m.member, "Get")) {
            if (q.called.len == 0) return s.fake.failFrom(q.owner, m, "org.freedesktop.DBus.Error.UnknownProperty", "none");
            var w = s.fake.replyFrom(q.owner, m, "v");
            w.variant("s");
            w.string(q.called);
            return s.sends(q, m, &w);
        }
        if (eql(u8, m.member, "GetAll")) {
            s.asked += 1;
            var w = s.fake.replyFrom(q.owner, m, "a{sv}");
            const a = w.beginArray(8);
            w.entry("Rate", "d", @as(f64, 1));
            w.entry("PlaybackStatus", "s", q.status);
            w.beginStruct();
            w.string("Metadata");
            w.variant("a{sv}");
            const about = w.beginArray(8);
            w.entry("mpris:length", "x", @as(i64, 1000));
            if (q.title.len > 0) w.entry("xesam:title", "s", q.title);
            w.beginStruct();
            w.string("xesam:artist");
            w.variant("as");
            const list = w.beginArray(4);
            for (q.artists) |one| w.string(one);
            w.endArray(list);
            if (q.art.len > 0) w.entry("mpris:artUrl", "s", q.art);
            w.endArray(about);
            for ([_][]const u8{ "CanPause", "CanPlay" }) |k| w.entry(k, "b", true);
            w.entry("CanGoNext", "b", q.next);
            w.entry("CanControl", "b", q.control);
            w.endArray(a);
            return s.sends(q, m, &w);
        }
        try s.told.print(gpa, "{s} {s}\n", .{ q.name, m.member });
        var w = s.fake.replyFrom(q.owner, m, "");
        s.fake.send(&w);
    }
    fn sends(s: *Stage, q: *const Player, m: *const wire.Message, w: *wire.Writer) void {
        const r = s.spoils orelse return s.fake.send(w);
        wire.finish(w);
        const from = (wire.parse(w.buf[0..w.len]) catch unreachable).body_start;
        for (0..r.uintLessThan(usize, 4)) |_| w.buf[from + r.uintLessThan(usize, w.len - from)] = r.int(u8);
        // A real bus lets only whole ones through.
        if (wire.parse(w.buf[0..w.len])) |_| s.fake.send(w) else |_| s.fake.failFrom(q.owner, m, "org.freedesktop.DBus.Error.Failed", "spoiled");
    }
};

/// Somebody who asks, and what they know.
pub const Listener = struct {
    client: line.Client(words.Said),
    song: ?words.Song = null,
    coming: ?words.Song = null,
    /// How often it was told.
    times: usize = 0,

    pub fn init(s: *Stage) !Listener {
        var l: Listener = .{ .client = try .init(gpa, s.room.env(), "music") };
        errdefer l.client.deinit();
        try l.hear(s);
        return l;
    }
    pub fn deinit(l: *Listener) void {
        l.client.deinit();
    }
    pub fn hear(l: *Listener, s: *Stage) !void {
        for (0..4) |_| {
            while (l.client.next(s.now)) |event| switch (event) {
                .began => {},
                .ended => return error.Ended,
                .said => |said| switch (said) {
                    .song => |song| l.coming = song,
                    .done => {
                        l.song = l.coming;
                        l.coming = null;
                        l.times += 1;
                    },
                },
            };
            try s.still();
        }
    }
    pub fn expect(l: *Listener, s: *Stage, want: []const u8) !void {
        try l.hear(s);
        var b: [900]u8 = undefined;
        const now = if (l.song) |*q| try std.fmt.bufPrint(&b, "{s}: {s} by {s}{s}{s}{s}", .{ q.player.slice(), q.title.slice(), q.artist.slice(), if (q.playing) "" else ", stopped", if (q.can) "" else ", as it is", if (q.next) "" else ", the last" }) else "nothing";
        try std.testing.expectEqualStrings(want, now);
    }
};
