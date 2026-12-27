//! What the lock screen knows and does, without a window: who is asked, what was typed, what came of it. "Right" has one
//! way in, from the program that asks PAM (ryo-password), and everything else, whatever it is, leaves it locked.

const std = @import("std");
const zui = @import("zui");
const sys = zui.os.sys;
const app_mod = @import("../app.zig");
const fault = @import("../fault.zig");
const look = @import("../look.zig");
const walls = @import("walls");
const sky = @import("sky.zig");
const Job = @import("../job.zig").Job;
const People = @import("people.zig").People;
const shared = @import("shared.zig");
const App = app_mod.App;
const Ask = app_mod.Ask;
const Name = app_mod.Name;
const KeyEvent = zui.input.KeyEvent;
const Track = zui.motion.Track;
const ms = std.time.ns_per_ms;
const second = std.time.ns_per_s;

/// Nobody touches anything for so long: it rests again.
const patience = 15 * second;
/// And on the login screen, where nothing else goes on.
const patience_login = 60 * second;
/// The mouse goes so far, in units, before it counts as somebody.
const nudge = 12;
/// A wrong password darkens the light for so long.
const sorry = 900 * ms;
/// PAM answers a wrong one after two seconds. What takes this long doesn't answer any more.
const longest = 45 * second;
/// The light rises before it opens.
const rising = 140 * ms;
/// It breathes, so slowly that it is noticed only by one who waits.
const breath = 11 * second;

pub const Lock = struct {
    /// The colours, the signs and the choices, and what restarts or turns off the computer.
    app: App,
    env: sys.Environ,
    /// The program that asks PAM. Null: there is none, and nothing typed here can open it.
    asker: ?sys.Path = null,
    name: Name = .{},

    /// This is the login screen, and these can log in. The one who asks PAM is then `ryo-greet`.
    people: ?*People = null,

    /// Somebody is there.
    awake: bool = false,
    /// The password can be typed.
    open: bool = false,
    /// The one menu that is open: what turns the computer off, or the desktops to choose from.
    menu: enum { none, power, desktops } = .none,
    /// The one the keys are on in the list of desktops.
    pick: usize = 0,
    /// The mouse is over the password. The view says so with each picture.
    over_words: bool = false,
    ask: Ask = .{},
    caps: bool = false,
    job: Job = .{},
    since: u64 = 0,
    /// The last time anybody did something.
    touched: u64 = 0,
    way: f32 = 0,
    way_at: u64 = 0,
    wrong_at: ?u64 = null,
    /// The password was right, and so long it still takes. It had so many letters: they stay to be seen, not the password.
    until: ?u64 = null,
    typed: usize = 0,

    light: Track = .{},
    born: u64 = 0,
    wish: sky.Wish = undefined,
    minute: u8 = 99,

    /// What waits for the person.
    waits: @import("../waiting.zig").Heard = .{},
    song: @import("song.zig").Heard = .{},
    /// It broke the last time: only what is needed to get in.
    plain: bool = false,

    moves: Moves = .{},

    /// What moves in its picture (view.zig).
    pub const Moves = struct {
        man: Track = .{ .from = rest_seen, .target = rest_seen },
        also: Track = .{},
        ask: Track = .{},
        bad: Track = .{},
        signs: Track = .{},
        menu: Track = .{},
        desktops: Track = .{},
        waits: Track = .{},
        song: Track = .{},
        /// The letters that were typed last light up, each on its own.
        letters: [6]Track = @splat(.{ .from = 1, .target = 1 }),
        count: usize = 0,
        question: @import("../question.zig").Moves = .{},
    };
    pub const rest_seen = 0.62;

    /// In place: the program that asks gets the letters from where they lie.
    pub fn init(l: *Lock, gpa: std.mem.Allocator, env: sys.Environ) !void {
        l.* = .{ .app = try .init(gpa, env), .env = env };
        // They are never written to the disk.
        _ = std.os.linux.mlock(&l.ask.secret.buf, l.ask.secret.buf.len);
        l.dress();
        l.light.jump(rest_light) catch {};
    }
    pub fn deinit(l: *Lock) void {
        l.ask.secret.wipe();
        l.job.deinit(l.app.gpa);
        l.app.deinit();
    }

    /// The choices, once more.
    pub fn dress(l: *Lock) void {
        const app = &l.app;
        app.dress();
        const c = app.choices();
        l.wish = .of(c.lockWall(), .{ .light = app.pal.light, .accent = c.accent }, if (c.lock.layout == .beside) .left else .middle);
        // On a photo it is always night: white words are read on any picture under a shade.
        if (l.wish.kind == .photo) app.pal = .of(false, c.accent);
    }

    // ── time ─────────────────────────────────────────────────────────────────────────────────

    /// Time went by, or the program that asks said something. True: it is open.
    pub fn step(l: *Lock, now: u64) bool {
        const app = &l.app;
        app.time = now;
        if (l.job.step(app.gpa)) |good| l.heard(good, now);
        if (l.job.runs() and now >= l.since +| longest) {
            l.job.stop();
            l.failed(.{ .fault = .unchecked }, now);
        }
        if (l.until) |at| return now >= at;
        if (l.ask.waited(now)) app.stir();
        if (l.wrong_at) |at| if (now >= at + sorry) {
            l.wrong_at = null;
        };
        if (l.awake and !l.busy() and now >= l.touched +| l.patient()) l.rest();
        l.shine(now);
        return false;
    }
    /// When `step` has something to do again.
    pub fn next(l: *const Lock) ?u64 {
        var at: u64 = std.math.maxInt(u64);
        if (l.until) |u| return u;
        if (l.job.runs()) at = @min(at, l.since +| longest);
        if (l.ask.next(l.app.time)) |n| at = @min(at, n);
        if (l.wrong_at) |w| at = @min(at, w + sorry);
        if (l.awake and !l.busy()) at = @min(at, l.touched +| l.patient());
        return if (at == std.math.maxInt(u64)) null else at;
    }

    fn patient(l: *const Lock) u64 {
        return if (l.people != null) patience_login else patience;
    }
    /// Something is going on that nobody has to touch anything for.
    fn busy(l: *const Lock) bool {
        return l.ask.state == .trying or l.app.ask != null or l.app.end.way != null;
    }

    // ── the light ────────────────────────────────────────────────────────────────────────────

    const rest_light = 0.68;

    fn aim(l: *const Lock) f64 {
        if (l.until != null) return 1.6;
        if (l.wrong_at != null) return 0.5;
        if (l.ask.state == .trying) return 1.06;
        const letters: f64 = @floatFromInt(l.ask.secret.count());
        if (letters > 0) return @min(1.1, 0.8 + 0.035 * letters);
        return if (l.awake) 0.78 else rest_light;
    }
    fn shine(l: *Lock, now: u64) void {
        const to = l.aim();
        if (l.light.target == to) return;
        const motion = l.app.choices().motion;
        const long: u64 = if (l.until != null) rising else if (l.wrong_at != null) sorry else 5 * @as(u64, motion) * ms;
        if (motion == 0) l.light.jump(to) catch {} else l.light.tween(to, long, look.settle, now) catch {};
    }
    /// How bright it is now.
    pub fn brightness(l: *const Lock, now: u64) f32 {
        const base = l.light.sample(now).value;
        if (l.app.choices().motion == 0) return @floatCast(base);
        const part = @as(f64, @floatFromInt((now -| l.born) % breath)) / breath;
        return @floatCast(base * (1.05 - 0.05 * @cos(part * std.math.tau)));
    }
    /// It goes up or down, and doesn't only breathe.
    pub fn moving(l: *const Lock, now: u64) bool {
        return l.light.sample(now).next != .rest;
    }
    /// The next picture of it is wanted then. Null: it stays as it is.
    pub fn brighter(l: *const Lock, now: u64) ?u64 {
        if (l.moving(now)) return now;
        return if (l.app.choices().motion == 0) null else now + 100 * ms;
    }

    // ── somebody is there ────────────────────────────────────────────────────────────────────

    pub fn wake(l: *Lock, now: u64) void {
        l.touched = now;
        if (l.awake) return;
        l.awake = true;
        l.app.stir();
    }
    /// Nobody is there: what was typed goes.
    pub fn rest(l: *Lock) void {
        l.awake = false;
        l.open = false;
        l.menu = .none;
        l.way = 0;
        if (l.ask.state != .trying) {
            l.ask.secret.wipe();
            l.ask.shown = false;
            l.ask.all = false;
            if (l.ask.until == 0) l.ask.state = .waits;
            if (l.people) |q| if (q.listed) l.list();
        }
        l.app.stir();
    }
    /// The mouse went on. A bump against the table isn't somebody.
    pub fn moved(l: *Lock, by: f32, now: u64) void {
        if (now >= l.way_at +| 400 * ms) l.way = 0;
        l.way_at = now;
        l.way += by;
        if (l.awake or l.way > nudge) l.wake(now);
    }

    // ── who logs in ──────────────────────────────────────────────────────────────────────────

    /// All of them, to choose from.
    pub fn list(l: *Lock) void {
        const q = l.people orelse return;
        if (l.ask.state == .trying or l.until != null) return;
        if (q.who) |i| q.at = i;
        q.who = null;
        q.listed = true;
        l.open = false;
        l.menu = .none;
        l.fresh();
        l.app.stir();
    }
    /// This one, and what they type is their password.
    pub fn choose(l: *Lock, i: usize) void {
        const q = l.people orelse return;
        if (i >= q.len) return;
        q.who = i;
        q.at = i;
        l.name = q.all[i].name;
        l.fresh();
        l.wear(false);
        l.asks();
    }
    /// It looks as it does for them, and the keys are where they have them: the window program reads our choices too.
    /// `screens`: also how large and fast each screen is. That isn't changed under somebody's eyes.
    pub fn wear(l: *Lock, screens: bool) void {
        const q = l.people orelse return;
        const p = q.person() orelse return;
        const store = &l.app.store;
        var arena: std.heap.ArenaAllocator = .init(l.app.gpa);
        defer arena.deinit();
        var c = shared.lookOf(arena.allocator(), q.looks, p.uid);
        if (!screens) c.displays = store.now.displays;
        if (@import("../prefs.zig").same(@TypeOf(c), c, store.now)) return;
        store.set(c);
        l.dress();
        l.app.stir();
    }
    /// What was typed, and what was said of it, was for somebody else.
    fn fresh(l: *Lock) void {
        l.ask.secret.wipe();
        l.ask = .{};
        l.wrong_at = null;
    }
    /// The desktops, to choose from.
    pub fn sessions(l: *Lock) void {
        const q = l.people orelse return;
        if (l.ask.state == .trying or l.until != null) return;
        l.menu = .desktops;
        l.pick = q.desktop;
        l.app.stir();
    }
    /// With this one.
    pub fn with(l: *Lock, desktop: usize) void {
        const q = l.people orelse return;
        if (desktop < q.count) q.desktop = desktop;
        l.closes();
    }
    pub fn closes(l: *Lock) void {
        if (l.menu == .none) return;
        l.menu = .none;
        l.app.stir();
    }
    pub fn chooses(l: *const Lock) bool {
        return if (l.people) |q| q.who == null else false;
    }

    pub fn asks(l: *Lock) void {
        if (l.chooses()) return l.choose(l.people.?.at);
        if (l.open) return;
        l.open = true;
        l.app.stir();
    }

    /// A key. Letters go into the field from anywhere.
    pub fn key(l: *Lock, k: *const KeyEvent, now: u64) void {
        if (l.caps != k.mods.caps_lock) {
            l.caps = k.mods.caps_lock;
            l.app.stir();
        }
        if (l.until != null or !k.down()) return;
        // One that is only held with another says nothing yet.
        switch (k.key) {
            .left_shift, .right_shift, .left_ctrl, .right_ctrl, .left_alt, .right_alt, .left_super, .right_super, .caps_lock, .num_lock, .scroll_lock => return,
            else => {},
        }
        const held = k.state == .repeated;
        l.wake(now);
        if (l.app.ask != null or l.app.end.way != null) return l.answered(k, held);
        if (k.key == .escape) {
            if (held) return;
            if (l.menu == .none) return l.rest();
            return l.closes();
        }
        if (l.menu == .desktops) {
            const n = l.people.?.count;
            switch (k.key) {
                .up => l.pick = (l.pick + n - 1) % n,
                .down, .tab => l.pick = (l.pick + 1) % n,
                .enter, .kp_enter => return if (!held) l.with(l.pick),
                else => {},
            }
            switch (k.key) {
                .up, .down, .tab => return l.app.stir(),
                else => {},
            }
        }
        l.menu = .none;
        if (l.chooses()) {
            const q = l.people.?;
            switch (k.key) {
                .left, .up => q.at = if (q.at == 0) q.len -| 1 else q.at - 1,
                .right, .down, .tab => q.at = if (q.at + 1 >= q.len) 0 else q.at + 1,
                else => {},
            }
            switch (k.key) {
                .left, .up, .right, .down, .tab => return l.app.stir(),
                else => {},
            }
        }
        switch (k.key) {
            .enter, .kp_enter => {
                if (held) return;
                return if (l.open) l.enter(now) else l.asks();
            },
            .backspace => {
                l.asks();
                l.ask.back(k.mods.ctrl);
                return l.app.stir();
            },
            else => {},
        }
        if (k.mods.ctrl and !held) {
            if (k.isKey(.u)) l.ask.back(true);
            if (k.isKey(.a)) l.ask.all = l.ask.secret.len > 0;
            return l.app.stir();
        }
        // Many wake a screen with the space bar: that one isn't the first letter, also when the mouse was moved before.
        if (k.key == .space and !l.open) return l.asks();
        if (!k.mods.types() or k.text().len == 0) return;
        l.asks();
        const before = l.ask.secret.count();
        l.ask.add(k.text());
        const n = l.ask.secret.count();
        if (n > before and l.app.choices().motion > 0) {
            const one = &l.moves.letters[(n - 1) % l.moves.letters.len];
            one.jump(0) catch {};
            one.tween(1, 340 * ms, .linear, now) catch {};
        }
        l.app.stir();
    }
    /// While it is asked whether to turn the computer off.
    fn answered(l: *Lock, k: *const KeyEvent, held: bool) void {
        if (held) return;
        const app = &l.app;
        const a = app.ask orelse {
            if (k.key == .escape or k.key == .enter) app.end.stop();
            return app.stir();
        };
        switch (k.key) {
            .escape => app.answer(false),
            .left, .right, .tab => a.on = if (a.on == .no) .yes else .no,
            .enter, .kp_enter => app.answer(a.on != .no),
            else => return,
        }
        app.stir();
    }

    /// Restart, shut down or sleep.
    pub fn power(l: *Lock, way: app_mod.Way) void {
        l.menu = .none;
        l.app.power(way);
        l.app.stir();
        if (way == .sleep) l.rest();
    }

    // ── the password ─────────────────────────────────────────────────────────────────────────

    /// What was typed is tried.
    pub fn enter(l: *Lock, now: u64) void {
        if (l.until != null or l.job.runs() or !l.ask.can()) return;
        const a = &l.ask;
        a.state = .trying;
        l.menu = .none;
        a.all = false;
        a.shown = false;
        l.since = now;
        l.app.stir();
        // It ends with a zero: the byte behind the last letter always is one.
        std.debug.assert(a.secret.buf[a.secret.len] == 0);
        const begun = if (l.asker) |*at| l.begin(at, a.secret.buf[0 .. a.secret.len + 1]) else false;
        if (!begun) l.failed(.{ .fault = .unchecked }, now);
    }

    fn begin(l: *Lock, asker: *const sys.Path, typed: []const u8) bool {
        const q = l.people orelse return l.job.start(l.env, &.{asker.z()}, typed);
        const who = q.person() orelse return false;
        const d = &q.desktops[q.desktop];
        var room: [4096]u8 = undefined;
        var w: std.Io.Writer = .fixed(&room);
        var argv: [6][*:0]const u8 = undefined;
        argv[0] = asker.z();
        const text = d.id.len == 0;
        inline for (.{
            .{ "{s}", .{who.login.slice()} },
            .{ "{s}", .{d.command.slice()} },
            .{ "XDG_SESSION_TYPE={s}", .{if (text) "tty" else if (d.x11) "x11" else "wayland"} },
            .{ "XDG_SESSION_DESKTOP={s}", .{d.id.slice()} },
            .{ "XDG_CURRENT_DESKTOP={s}", .{d.known_as.slice()} },
        }, argv[1..]) |one, *arg| {
            const from = w.end;
            w.print(one[0] ++ "\x00", one[1]) catch return false;
            arg.* = room[from .. w.end - 1 :0].ptr;
        }
        return l.job.start(l.env, argv[0..if (text) 4 else argv.len], typed);
    }

    /// The program that asked has ended. `good`: without a complaint.
    fn heard(l: *Lock, good: bool, now: u64) void {
        const said = l.job.said.items;
        const end = std.mem.findScalar(u8, said, '\n') orelse return l.failed(.{ .fault = .unchecked }, now);
        const word = said[0..end];
        if (good and std.mem.eql(u8, word, "right")) {
            l.typed = l.ask.secret.count();
            l.ask.secret.wipe();
            if (l.people) |q| q.keep();
            l.until = if (l.app.choices().motion == 0) now else now + rising;
            l.shine(now);
            return l.app.stir();
        }
        var b: [80]u8 = undefined;
        l.failed(if (std.mem.eql(u8, word, "wrong"))
            .{ .fault = .password }
        else if (std.mem.eql(u8, word, "locked"))
            fault.locked(&b, said) orelse .{ .fault = .locked, .why = "Try again later." }
        else
            .{ .fault = .unchecked }, now);
    }
    fn failed(l: *Lock, h: fault.Heard, now: u64) void {
        l.ask.failed(h, now);
        l.wrong_at = now;
        l.touched = now;
        l.shine(now);
        l.app.stir();
    }
};

/// The person's name as the system has it: the whole one if it is there, or the one to log in with.
pub fn nameOf(whole: []const u8, short: []const u8) Name {
    // Room, telephone and the like come after a comma.
    const first = std.mem.trim(u8, whole[0 .. std.mem.findScalar(u8, whole, ',') orelse whole.len], " ");
    const best = if (first.len > 0 and first.len <= 120 and std.unicode.utf8ValidateSlice(first)) first else short;
    return .of(best);
}
