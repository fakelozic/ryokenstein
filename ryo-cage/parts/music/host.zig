//! The players on the session bus. All that is known of one is asked for anew when it says that something changed: one
//! question at a time, and not too often. Any program can be one and say anything, so everything here has a limit.

const std = @import("std");
const zui = @import("zui");
const line = @import("line");
const words = @import("words.zig");
const Link = @import("bus").Link;
const wire = zui.dbus.wire;
const bus = zui.dbus.bus;
const sys = zui.os.sys;
const eql = std.mem.eql;
const Allocator = std.mem.Allocator;
const Song = words.Song;
const ms = std.time.ns_per_ms;
const second = std.time.ns_per_s;

/// Every player has a name that begins so, one place, and says what it does there.
pub const family = "org.mpris.MediaPlayer2";
pub const path = "/org/mpris/MediaPlayer2";
pub const interface = family ++ ".Player";

/// More players aren't looked at.
pub const most = 16;
/// Between two questions to the same one.
const pause = 100 * ms;
/// An answer that hasn't come by then won't.
const patience = 5 * second;
/// It stays that long after the last one left: whoever locks the screen twice doesn't start it twice.
pub const linger = 25 * second;
const turn_most = 4 * ms;

const Tag = union(enum) { names, called: u32, facts: u32 };

const Player = struct {
    number: u32,
    name: line.Name,
    /// Its place on the bus, once it has answered.
    owner: line.Name = .{},
    called: line.Short(80) = .{},
    song: Song = .{},
    /// When it began to play, by our count. 0: it doesn't.
    since: u32 = 0,
    /// It was asked, and when; or is to be asked again, and not before.
    asked: ?u64 = null,
    stale: bool = true,
    at: u64 = 0,
};

pub const Part = struct {
    server: line.Server(words.Asked, struct {}),
    link: Link,
    pending: bus.Pending(Tag, 64) = .{},
    now: u64 = 0,
    players: std.ArrayList(Player) = .empty,
    gpa: Allocator,
    count: u32 = 0,
    turns: u32 = 0,
    /// The one that is meant.
    chosen: ?u32 = null,
    end: u64,

    /// In place: it can't move afterwards.
    pub fn init(p: *Part, gpa: Allocator, env: sys.Environ) line.place.Error!void {
        p.* = .{
            .gpa = gpa,
            .server = try .init(gpa, env, "music"),
            .link = .{ .gpa = gpa, .env = env, .sizes = .{ .in = 1 << 20, .out = 16 << 10, .scratch = 16 << 10 } },
            .end = sys.monoNs() + linger,
        };
    }
    pub fn deinit(p: *Part) void {
        p.players.deinit(p.gpa);
        p.link.deinit();
        p.server.deinit();
    }

    /// Everything there is to do, and then a wait for more. False: nobody needs it any more.
    pub fn turn(p: *Part) bool {
        const until = p.work(sys.monoNs()) orelse return false;
        p.link.wait(p.server.fd, until) catch p.lost();
        return true;
    }
    /// All of it but the wait. When to come again though nothing happens. Null: it has ended.
    pub fn work(p: *Part, now: u64) ?u64 {
        p.now = now;
        if (p.link.found(now)) p.begin();
        if (p.link.works) p.take(sys.monoNs() + turn_most) catch p.lost();
        while (p.server.next()) |e| switch (e) {
            .came => {
                // For somebody who comes now, one that had stopped before isn't playing.
                if (p.server.guests.items.len == 1) if (p.meant()) |q| if (!q.song.playing) p.choose(null);
            },
            .went => {},
            .asked => |a| p.does(a.what),
        };
        if (p.server.guests.items.len > 0) p.end = now + linger;
        if (now >= p.end) return null;
        const next = @min(p.asks(), p.end);
        while (p.server.owed()) |g| {
            if (p.meant()) |q| {
                var song = q.song;
                song.player = q.called;
                g.say(words.Said{ .song = song });
            }
            g.say(@as(words.Said, .done));
        }
        p.server.flush();
        return next;
    }

    // ── the bus ──────────────────────────────────────────────────────────────────────────────

    /// The calls wait in the buffer until the bus lets us in.
    pub fn begin(p: *Part) void {
        const c = &p.link.conn;
        _ = bus.addMatch(c, .{ .sender = bus.bus_name, .interface = bus.bus_name, .member = "NameOwnerChanged", .arg0namespace = family });
        _ = bus.addMatch(c, .{ .interface = bus.properties_interface, .member = "PropertiesChanged", .path = path });
        _ = p.pending.expectFromBus(c.call(bus.bus_name, bus.bus_path, bus.bus_name, "ListNames", "", .{}), .names);
    }
    pub fn lost(p: *Part) void {
        p.link.lost(p.now);
        p.pending = .{};
        p.players.clearRetainingCapacity();
        p.choose(null);
    }
    pub fn take(p: *Part, until: u64) !void {
        while (try p.link.next(until)) |m| p.message(&m);
    }

    fn message(p: *Part, m: *const wire.Message) void {
        if (bus.nameOwnerChanged(m)) |c| {
            if (!isPlayer(c.name)) return;
            p.gone(c.name);
            if (c.new.len > 0) p.add(c.name);
            return;
        }
        if (m.kind == .signal) {
            if (!m.is(bus.properties_interface, "PropertiesChanged") or !eql(u8, m.path, path)) return;
            for (p.players.items) |*q| if (eql(u8, q.owner.slice(), m.sender)) {
                q.stale = true;
            };
            return;
        }
        const tag = p.pending.take(m) orelse return;
        switch (tag) {
            .names => {
                p.link.welcomed();
                if (m.kind != .reply or !eql(u8, m.signature, "as")) return;
                var r = m.body();
                const end = r.arrayEnd(4) catch return;
                while (r.pos < end) {
                    const name = r.string() catch return;
                    if (isPlayer(name)) p.add(name);
                }
            },
            .called => |number| if (p.find(number)) |q| if (m.kind == .reply and eql(u8, m.signature, "v")) {
                var r = m.body();
                if (!eql(u8, r.variant() catch return, "s")) return;
                const called = std.mem.trim(u8, r.string() catch return, " \t\r\n");
                if (called.len == 0) return;
                q.called = .of(called);
                if (p.chosen == number) p.server.owe();
            },
            .facts => |number| if (p.find(number)) |q| {
                q.asked = null;
                // One that can't answer has nothing to say, until it says something.
                const song: Song = if (m.kind == .reply) read(m) catch .{} else .{};
                if (m.kind == .reply) q.owner = .of(m.sender);
                p.heard(q, song);
            },
        }
    }

    fn isPlayer(name: []const u8) bool {
        return std.mem.startsWith(u8, name, family ++ ".") and name.len <= 255;
    }
    fn find(p: *Part, number: u32) ?*Player {
        for (p.players.items) |*q| if (q.number == number) return q;
        return null;
    }
    fn add(p: *Part, name: []const u8) void {
        if (p.players.items.len == most) return;
        for (p.players.items) |*q| if (eql(u8, q.name.slice(), name)) return;
        p.count += 1;
        // Until it has said how it is called: "vlc" of "org.mpris.MediaPlayer2.vlc.instance7".
        const rest = name[family.len + 1 ..];
        p.players.append(p.gpa, .{ .number = p.count, .name = .of(name), .called = .of(rest[0 .. std.mem.findScalar(u8, rest, '.') orelse rest.len]) }) catch return;
        _ = p.pending.expect(p.link.conn.call(name, path, bus.properties_interface, "Get", "ss", .{ family, "Identity" }), .{ .called = p.count });
    }
    fn gone(p: *Part, name: []const u8) void {
        for (p.players.items, 0..) |*q, i| if (eql(u8, q.name.slice(), name)) {
            const number = q.number;
            _ = p.players.orderedRemove(i);
            if (p.chosen == number) p.choose(p.last());
            return;
        };
    }

    /// Asks those that said something changed. When to look again.
    fn asks(p: *Part) u64 {
        var next: u64 = std.math.maxInt(u64);
        if (!p.link.works) return next;
        for (p.players.items) |*q| {
            if (q.asked) |at| {
                if (p.now < at + patience) {
                    next = @min(next, at + patience);
                    continue;
                }
                // It hangs. What it plays, if it does, can't be stopped by us either.
                p.pending.forget(.{ .facts = q.number });
                q.asked = null;
                p.heard(q, .{});
            }
            if (!q.stale) continue;
            if (p.now < q.at) {
                next = @min(next, q.at);
                continue;
            }
            q.stale = false;
            q.at = p.now + pause;
            const serial = p.link.conn.call(q.name.slice(), path, bus.properties_interface, "GetAll", "s", .{interface});
            if (p.pending.expect(serial, .{ .facts = q.number })) {
                q.asked = p.now;
                next = @min(next, p.now + patience);
            }
        }
        return next;
    }

    // ── which one ────────────────────────────────────────────────────────────────────────────

    fn heard(p: *Part, q: *Player, song: Song) void {
        const same = std.meta.eql(sum(&q.song), sum(&song));
        q.song = song;
        if (song.playing and q.since == 0) {
            p.turns += 1;
            q.since = p.turns;
            // The one that began last is the one that is heard.
            return p.choose(q.number);
        }
        if (!song.playing) q.since = 0;
        if (p.chosen != q.number) return;
        // It stopped, or has ended: another one may still play. If none does it stays, to go on.
        if (!song.playing) if (p.last()) |other| return p.choose(other);
        if (song.title.len == 0 and !song.playing) return p.choose(null);
        if (!same) p.server.owe();
    }
    fn sum(s: *const Song) u64 {
        var h: std.hash.Wyhash = .init(0);
        for ([_][]const u8{ s.title.slice(), "\n", s.artist.slice(), "\n", s.art.slice() }) |w| h.update(w);
        h.update(&.{ @intFromBool(s.playing), @intFromBool(s.can), @intFromBool(s.next) });
        return h.final();
    }
    /// The one that plays and began last.
    fn last(p: *Part) ?u32 {
        var best: ?*Player = null;
        for (p.players.items) |*q| if (q.since > if (best) |b| b.since else 0) {
            best = q;
        };
        return if (best) |b| b.number else null;
    }
    fn choose(p: *Part, number: ?u32) void {
        if (p.chosen == number) return;
        p.chosen = number;
        p.server.owe();
    }
    fn meant(p: *Part) ?*Player {
        return p.find(p.chosen orelse return null);
    }

    fn does(p: *Part, what: words.Asked) void {
        const q = p.meant() orelse return;
        if (!p.link.works) return;
        const can = switch (what) {
            .toggle => q.song.can,
            .next => q.song.next,
        };
        if (!can) return;
        _ = p.link.conn.call(q.name.slice(), path, interface, switch (what) {
            .toggle => "PlayPause",
            .next => "Next",
        }, "", .{});
    }
};

/// What a player says of itself.
fn read(m: *const wire.Message) wire.Error!Song {
    var s: Song = .{};
    if (!eql(u8, m.signature, "a{sv}")) return s;
    var control = true;
    var pauses = false;
    var plays = false;
    var r = m.body();
    const end = try r.arrayEnd(8);
    while (r.pos < end) {
        try r.alignTo(8);
        const key = try r.string();
        const sig = try r.variant();
        if (eql(u8, key, "PlaybackStatus") and eql(u8, sig, "s")) {
            s.playing = eql(u8, try r.string(), "Playing");
        } else if (eql(u8, key, "Metadata") and eql(u8, sig, "a{sv}")) {
            try about(&r, &s);
        } else if (eql(u8, sig, "b")) {
            const v = try r.boolean();
            if (eql(u8, key, "CanControl")) control = v;
            if (eql(u8, key, "CanPause")) pauses = v;
            if (eql(u8, key, "CanPlay")) plays = v;
            if (eql(u8, key, "CanGoNext")) s.next = v;
        } else try r.skip(sig);
    }
    s.can = control and if (s.playing) pauses else plays;
    s.next = control and s.next;
    return s;
}
fn about(r: *wire.Reader, s: *Song) wire.Error!void {
    const end = try r.arrayEnd(8);
    while (r.pos < end) {
        try r.alignTo(8);
        const key = try r.string();
        const sig = try r.variant();
        if (eql(u8, key, "xesam:title") and eql(u8, sig, "s")) {
            s.title = .of(plain(try r.string()));
        } else if (eql(u8, key, "mpris:artUrl") and eql(u8, sig, "s")) {
            s.art = fileOf(try r.string());
        } else if (eql(u8, key, "xesam:artist") and eql(u8, sig, "as")) {
            // Several of them, as people write them.
            var buf: [240]u8 = undefined;
            var w: std.Io.Writer = .fixed(&buf);
            const last = try r.arrayEnd(4);
            while (r.pos < last) {
                const one = plain(try r.string());
                if (one.len == 0) continue;
                if (w.end > 0) w.writeAll(", ") catch {};
                w.writeAll(one) catch {};
            }
            s.artist = .of(whole(w.buffered()));
        } else try r.skip(sig);
    }
}
fn plain(text: []const u8) []const u8 {
    return std.mem.trim(u8, text, " \t\r\n");
}
/// Without the half of a letter at its end.
fn whole(text: []const u8) []const u8 {
    var n = text.len;
    while (n > 0 and text.len - n < 4) : (n -= 1) if (std.unicode.utf8ValidateSlice(text[0..n])) return text[0..n];
    return text;
}

/// The path in a `file://` address. Empty: it is another kind of address.
pub fn fileOf(address: []const u8) line.Short(1024) {
    const none: line.Short(1024) = .{};
    const start = "file://";
    if (!std.mem.startsWith(u8, address, start)) return none;
    var rest = address[start.len..];
    if (std.mem.startsWith(u8, rest, "localhost/")) rest = rest["localhost".len..];
    if (rest.len == 0 or rest[0] != '/') return none;
    var out = none;
    var i: usize = 0;
    while (i < rest.len) : (i += 1) {
        if (out.len == out.buf.len) return none;
        var c = rest[i];
        if (c == '%') {
            if (i + 2 >= rest.len) return none;
            c = std.fmt.parseInt(u8, rest[i + 1 ..][0..2], 16) catch return none;
            i += 2;
        }
        if (c < 32) return none;
        out.buf[out.len] = c;
        out.len += 1;
    }
    return out;
}
