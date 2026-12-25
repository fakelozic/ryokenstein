//! The sounds of the desktop, and when there is one: a message came, the sound is louder or quieter now, the desktop is
//! there after the computer was started. The part `chime` of ryo-cage plays them; here is only whether.

const std = @import("std");
const zui = @import("zui");
const part = @import("chime");
const sound = @import("sound.zig");
const notify = @import("notify.zig");
const Sound = sound.Sound;
const App = @import("app.zig").App;
const sys = zui.os.sys;
const private_file = zui.os.private_file;
const ms = std.time.ns_per_ms;
const second = std.time.ns_per_s;

/// Our sound theme. What it doesn't have, the theme everybody falls back to may have.
const theme = "ryos";
pub const message = "message-new-instant";
pub const volume = "audio-volume-change";
pub const hello = "desktop-login";
pub const alarm = "alarm-clock-elapsed";

/// The kinds of sounds here, each with a slider of its own.
pub const Of = enum { interaction, messages, alarm };

pub const Chimes = struct {
    /// What was played last and how often something was, for the tests.
    last: part.Play = .{},
    count: usize = 0,
    /// Who made a sound with a message, and when: one conversation doesn't ring again and again.
    rang: [16]struct { key: u64 = 0, at: u64 = 0 } = @splat(.{}),
    /// Until when the first sound after the start may still come. Null: there is none to come.
    hello: ?struct { until: u64, at: ?u64 = null } = null,

    fn play(c: *Chimes, app: *const App, of: Of, what: part.Play) void {
        c.last = what;
        c.last.loud = switch (of) {
            inline else => |w| @field(app.choices().sounds.loud, @tagName(w)),
        };
        if (c.last.loud == 0) return;
        c.last.theme = .of(theme);
        c.count += 1;
        if (app.live) _ = part.ask(app.env, c.last);
    }

    /// Somebody chose how loud this one is, and hears it.
    pub fn tried(c: *Chimes, app: *const App, of: Of) void {
        c.play(app, of, switch (of) {
            .interaction => .{ .name = .of(volume) },
            .messages => .{ .name = .of(message) },
            // It goes round and round. Here ends its first phrase.
            .alarm => .{ .name = .of(alarm), .long = 3150 },
        });
    }

    /// One conversation makes a sound, and then not for so long.
    pub const rest = 5 * second;

    /// A message shows at the edge of the screen that wasn't there before.
    pub fn came(c: *Chimes, app: *const App, n: *const notify.Note) void {
        if (!app.choices().sounds.messages or n.silent or n.progress or n.urgency == .low) return;
        // What we tell ourselves was mostly just asked for by somebody who looks. An empty battery wasn't.
        if (n.sign != null and n.urgency != .critical) return;
        const key = std.hash.Wyhash.hash(std.hash.Wyhash.hash(3, n.app), n.title.text);
        var oldest = &c.rang[0];
        const place = for (&c.rang) |*r| {
            if (r.key == key and r.at != 0) {
                if (app.time -| r.at < rest) return;
                break r;
            }
            if (r.at < oldest.at) oldest = r;
        } else oldest;
        place.* = .{ .key = key, .at = @max(1, app.time) };
        // The app's own wish, if it has one.
        c.play(app, .messages, .{ .file = .of(n.sound_file), .name = .of(if (n.sound.len > 0) n.sound else message) });
    }

    /// Asked again and again. True once for each change that is over: how loud it is now can be heard.
    pub fn listen(c: *Chimes, app: *App) void {
        if (app.sound.tap.over(&app.sound, app.time) and app.choices().sounds.interaction) c.play(app, .interaction, .{ .name = .of(volume) });
        const h = if (c.hello) |*h| h else return;
        if (app.time >= h.until) {
            c.hello = null;
            return;
        }
        const o = app.sound.now.chosen(.out) orelse return;
        // It is there, but how loud it was the last time is only being set.
        const at = h.at orelse {
            h.at = app.time + 500 * ms;
            return;
        };
        if (app.time < at) return;
        c.hello = null;
        if (sound.quiet(o) or app.sound.plays()) return;
        c.play(app, .interaction, .{ .name = .of(hello) });
    }
    /// When `listen` is to be asked though nothing happened.
    pub fn deadline(c: *const Chimes, app: *const App) ?u64 {
        const one = app.sound.tap.due;
        const h = c.hello orelse return one;
        const two = h.at orelse h.until;
        return @min(one orelse two, two);
    }

    /// The desktop is there. The first time after the computer was started it says so, if it may, and if the sound is
    /// ready before long. Whatever comes of it, the next time isn't the first.
    pub fn began(c: *Chimes, app: *const App) void {
        if (first(app.env) and app.choices().sounds.interaction) c.hello = .{ .until = app.time + 10 * second };
    }
};

/// Whether nobody asked since the computer was started. The kernel gives each start a number.
fn first(env: sys.Environ) bool {
    var buf: [64]u8 = undefined;
    const now = read("/proc/sys/kernel/random/boot_id", &buf) orelse return false;
    const folder = (sys.appFolder(env, "XDG_STATE_HOME", ".local/state", "ryo") catch return false) orelse return false;
    const path = sys.Path.join(&.{ folder.slice(), "start" }) catch return false;
    var was: [64]u8 = undefined;
    if (read(path.z(), &was)) |w| if (std.mem.eql(u8, w, now)) return false;
    sys.makePath(folder.slice(), 0o700) catch return false;
    // If that can't be written down, it would be the first time every time.
    private_file.replace(path.slice(), now) catch return false;
    return true;
}
fn read(path: [*:0]const u8, buf: []u8) ?[]const u8 {
    const fd = sys.open(path, .{}, 0) catch return null;
    defer sys.close(fd);
    const n = sys.read(fd, buf) catch return null;
    const text = std.mem.trim(u8, buf[0..n], " \n");
    return if (text.len == 0) null else text;
}

/// The one change of the volume that is being made, and what it was before. When it is over, how loud it is now can be
/// heard once.
pub const Tap = struct {
    from: ?struct { key: u64, volume: u16 } = null,
    /// When it is over, for what has no end of its own: a wheel. Null: whoever does it says so.
    due: ?u64 = null,
    done: bool = false,

    /// So long after the last notch it is over.
    pub const pause = 180 * ms;

    /// Somebody is about to change how loud this output is.
    pub fn begin(p: *Tap, o: *const sound.One) void {
        if (p.from == null or p.from.?.key != o.key) p.from = .{ .key = o.key, .volume = o.volume };
        p.done = false;
        p.due = null;
    }
    pub fn soon(p: *Tap, now: u64) void {
        if (p.from != null) p.due = now + pause;
    }
    pub fn end(p: *Tap) void {
        p.due = null;
        p.done = p.from != null;
    }
    pub fn forget(p: *Tap) void {
        p.* = .{};
    }

    /// True once: it is over, the sound server has it, and nothing else that plays lets one hear it anyway.
    fn over(p: *Tap, s: *Sound, now: u64) bool {
        if (p.due) |at| if (now >= at) p.end();
        if (!p.done or !s.granted()) return false;
        const from = p.from.?;
        p.forget();
        const o = s.now.chosen(.out) orelse return false;
        return o.key == from.key and o.volume != from.volume and !sound.quiet(o) and !s.plays();
    }
};

const t = std.testing;

test "one tap for each change that is over, when it can be heard and nothing else can" {
    var app: App = try .init(t.allocator, .{ .block = &.{null} });
    defer app.deinit();
    const c = &app.chimes;
    const s = &app.sound;
    s.now.add(.{ .kind = .out, .key = 7, .volume = 40, .chosen = true });
    s.now.add(.{ .kind = .out, .key = 9, .volume = 55 });
    s.now.add(.{ .kind = .in, .key = 7, .volume = 40, .chosen = true });
    const Turn = struct {
        fn at(a: *App, time: u64) usize {
            a.time = time * ms;
            a.chimes.listen(a);
            defer a.chimes.count = 0;
            return a.chimes.count;
        }
    };
    // A wheel: only once it rests.
    app.time = 0;
    for (0..5) |i| {
        app.louder(2);
        s.tap.soon(app.time);
        try t.expectEqual(0, Turn.at(&app, i * 100));
    }
    try t.expectEqual(300 * ms + Tap.pause, c.deadline(&app).?);
    try t.expectEqual(0, Turn.at(&app, 479));
    try t.expectEqual(1, Turn.at(&app, 480));
    try t.expectEqualStrings(volume, c.last.name.slice());
    try t.expect(c.deadline(&app) == null);
    try t.expectEqual(0, Turn.at(&app, 5000));
    // A key that is held: when it is let go, however long that takes.
    for (0..3) |_| app.louder(5);
    try t.expectEqual(0, Turn.at(&app, 9000));
    s.tap.end();
    try t.expectEqual(1, Turn.at(&app, 9001));
    // At the end of the way nothing changes.
    s.now.chosen(.out).?.volume = 100;
    app.louder(5);
    s.tap.end();
    try t.expectEqual(0, Turn.at(&app, 9002));
    // All the way down, or off: nothing to hear.
    for (0..30) |_| app.louder(-5);
    s.tap.end();
    try t.expectEqual(0, Turn.at(&app, 9003));
    app.louder(30);
    app.mute();
    s.tap.end();
    try t.expectEqual(0, Turn.at(&app, 9004));
    app.mute();
    try t.expectEqual(0, Turn.at(&app, 9005));
    // Something plays: that is heard already. Paused, or itself off, it isn't.
    s.now.add(.{ .kind = .app, .key = 3, .volume = 80 });
    app.louder(5);
    s.tap.end();
    try t.expectEqual(0, Turn.at(&app, 9006));
    s.now.find(.app, 3).?.muted = true;
    app.louder(5);
    s.tap.end();
    try t.expectEqual(1, Turn.at(&app, 9007));
    // The headphones were pulled out meanwhile.
    app.louder(5);
    s.choose(.out, 9);
    s.tap.end();
    try t.expectEqual(0, Turn.at(&app, 9008));
    // Others change it: not our business.
    s.now.chosen(.out).?.volume = 12;
    try t.expectEqual(0, Turn.at(&app, 9009));
    // As loud as it was chosen to be. All the way down is nothing.
    try t.expectEqual(100, c.last.loud);
    app.store.now.sounds.loud.interaction = 35;
    app.louder(-5);
    s.tap.end();
    try t.expectEqual(1, Turn.at(&app, 9008));
    try t.expectEqual(35, c.last.loud);
    app.store.now.sounds.loud.interaction = 0;
    app.louder(5);
    s.tap.end();
    try t.expectEqual(0, Turn.at(&app, 9009));
    app.store.now.sounds.loud.interaction = 100;
    // Nobody wants it.
    app.store.now.sounds.interaction = false;
    app.louder(5);
    s.tap.end();
    try t.expectEqual(0, Turn.at(&app, 9010));
}

test "a tap waits until the sound server has the last wish" {
    const talk = @import("line");
    var room: talk.place.Room = undefined;
    try room.init();
    defer room.deinit();
    const there = @import("sound");
    var server: talk.Server(there.Asked, struct {}) = try .init(t.allocator, room.env(), "sound");
    defer server.deinit();
    var l: there.Client = try .init(t.allocator, room.env(), "sound");
    defer l.deinit();
    var app: App = try .init(t.allocator, .{ .block = &.{null} });
    defer app.deinit();
    const s = &app.sound;
    s.line = &l;
    defer s.line = null;
    _ = s.take(0);
    const guest = server.next().?.came;
    const Say = struct {
        fn all(g: anytype, level: u16, heard: u32) void {
            g.say(there.Said{ .one = .{ .kind = .out, .key = 7, .volume = level, .chosen = true } });
            g.say(there.Said{ .done = .{ .heard = heard } });
        }
    };
    Say.all(guest, 40, 0);
    server.flush();
    _ = s.take(0);
    app.louder(5);
    app.louder(5);
    s.tap.end();
    app.chimes.listen(&app);
    try t.expectEqual(0, app.chimes.count);
    Say.all(guest, 45, 1);
    server.flush();
    _ = s.take(0);
    app.chimes.listen(&app);
    try t.expectEqual(0, app.chimes.count);
    Say.all(guest, 50, 2);
    server.flush();
    _ = s.take(0);
    app.chimes.listen(&app);
    app.chimes.listen(&app);
    try t.expectEqual(1, app.chimes.count);
    // The part broke in the middle of a change: what comes after it is no news of ours.
    app.louder(5);
    s.tap.end();
    guest.wire.close();
    _ = s.take(1);
    // It is there again, and has another volume.
    _ = s.take(60 * second);
    const next = while (server.next()) |event| {
        if (event == .came) break event.came;
    } else return error.NotFound;
    Say.all(next, 70, 0);
    server.flush();
    _ = s.take(60 * second);
    try t.expectEqual(70, s.now.chosen(.out).?.volume);
    app.chimes.listen(&app);
    try t.expectEqual(1, app.chimes.count);
}

test "the desktop says hello once for each start of the computer, when the sound is ready" {
    const folder = try private_file.testing_dir.make("chimes");
    defer private_file.testing_dir.removeTree(folder.slice()) catch {};
    var line: [4096]u8 = undefined;
    const block = [_:null]?[*:0]const u8{(try std.fmt.bufPrintSentinel(&line, "XDG_STATE_HOME={s}", .{folder.slice()}, 0)).ptr};
    var app: App = try .init(t.allocator, .{ .block = &block });
    defer app.deinit();
    const c = &app.chimes;
    app.time = 5 * second;
    c.began(&app);
    c.listen(&app);
    try t.expectEqual(15 * second, c.deadline(&app).?);
    // There is an output now, but it isn't as loud as it was yet.
    app.sound.now.add(.{ .kind = .out, .key = 7, .volume = 40, .chosen = true });
    c.listen(&app);
    try t.expect(c.count == 0 and c.deadline(&app).? == 5 * second + 500 * ms);
    app.time += 499 * ms;
    c.listen(&app);
    try t.expectEqual(0, c.count);
    app.time += 1 * ms;
    c.listen(&app);
    c.listen(&app);
    try t.expect(c.count == 1 and c.deadline(&app) == null);
    try t.expectEqualStrings(hello, c.last.name.slice());
    // The panel began anew, or somebody logged in again.
    c.began(&app);
    try t.expect(c.hello == null);

    const mark = try sys.Path.join(&.{ folder.slice(), "ryo", "start" });
    // The computer was started again, and it is off: also when it is turned on a moment later.
    try private_file.replace(mark.slice(), "another");
    app.sound.now.chosen(.out).?.muted = true;
    c.began(&app);
    c.listen(&app);
    app.time += second;
    c.listen(&app);
    app.sound.now.chosen(.out).?.muted = false;
    app.time += second;
    c.listen(&app);
    try t.expectEqual(1, c.count);
    // The sound comes too late.
    try private_file.replace(mark.slice(), "another");
    app.sound.now = .{};
    c.began(&app);
    app.time += 10 * second;
    app.sound.now.add(.{ .kind = .out, .key = 7, .volume = 40, .chosen = true });
    c.listen(&app);
    app.time += second;
    c.listen(&app);
    try t.expect(c.count == 1 and c.deadline(&app) == null);
    // Nobody wants it. Turned on later, it waits for the next start.
    try private_file.replace(mark.slice(), "another");
    app.store.now.sounds.interaction = false;
    c.began(&app);
    try t.expect(c.hello == null);
    app.store.now.sounds.interaction = true;
    c.began(&app);
    try t.expect(c.hello == null);
}
