//! A timer that runs in the Clock app: how much of it is left stands in the bar, and from there it is paused, gets a
//! minute more, or is stopped. The time is the app's, and so is what it means: the panel only reads what `noon --next`
//! says (calendar.zig), and says `noon --timer WORD`. That it changed is heard from the folder the app writes to.

const std = @import("std");
const zui = @import("zui");
const kit = @import("kit.zig");
const look = @import("look.zig");
const clock = @import("clock.zig");
const App = @import("app.zig").App;
const Job = @import("job.zig").Job;
const Ui = zui.Ui;
const Rect = zui.draw.Rect;
const sys = zui.os.sys;
const linux = std.os.linux;
const style = kit.style;
const put = kit.put;

/// What the app is told. The same words as in its soon.zig.
pub const Word = enum { pause, go, more, stop };
/// Pressed faster than the app starts, they wait here in their order.
const most = 16;

pub const Timer = struct {
    news: News = .{},
    job: Job = .{},
    words: [most]Word = undefined,
    count: usize = 0,
    /// It is another now, by our own hand or because the app said so: the clock looks again.
    fresh: bool = false,
    /// The last one the bar showed.
    shown: ?i64 = null,

    pub fn deinit(s: *Timer, gpa: std.mem.Allocator) void {
        s.job.deinit(gpa);
        s.news.deinit();
    }

    /// What is asked meanwhile may say how it was before.
    pub fn busy(s: *const Timer) bool {
        return s.count > 0 or s.job.runs();
    }

    /// The seconds that are left, or null without one.
    pub fn left(app: *const App) ?i64 {
        const c = &app.calendar;
        if (c.paused) |n| return n;
        const end = c.timer orelse return null;
        // A second counts until it is over, as in the app.
        return if (end > app.wall_ms) std.math.divCeil(i64, end - app.wall_ms, 1000) catch unreachable else null;
    }
    pub fn stands(app: *const App) bool {
        return app.calendar.paused != null;
    }

    /// So many milliseconds until what is seen of it says something else. Null: nothing moves.
    pub fn next(app: *const App) ?i64 {
        if (stands(app)) return null;
        const n = left(app) orelse return null;
        // Where it is seen to the second, each of them counts.
        const exactly = n <= 60 or app.open == .timer or app.open == .calendar;
        const then = if (exactly) n - 1 else @divFloor(n - 1, 60) * 60;
        // And one more, so that it surely is over.
        return app.calendar.timer.? - then * 1000 - app.wall_ms + 1;
    }
    /// True: the bar has to be drawn again.
    pub fn other(s: *Timer, app: *const App) bool {
        const n: ?i64 = if (left(app)) |n| (if (n < 60) n else 60 * (std.math.divCeil(i64, n, 60) catch unreachable)) else null;
        if (std.meta.eql(n, s.shown)) return false;
        s.shown = n;
        return true;
    }

    /// Something was pressed. It is seen at once, and the app has the last word.
    pub fn press(s: *Timer, app: *App, word: Word) void {
        const c = &app.calendar;
        const n = left(app) orelse return;
        if (s.count == most) return;
        switch (word) {
            .pause => {
                c.paused = n;
                c.timer = null;
            },
            .go => {
                c.timer = app.wall_ms + n * 1000;
                c.paused = null;
            },
            .more => if (stands(app)) {
                c.paused = n + 60;
            } else {
                c.timer.? += 60_000;
            },
            .stop => {
                c.timer = null;
                c.paused = null;
                if (app.open == .timer) app.close();
            },
        }
        s.fresh = true;
        app.note("timer", @tagName(word));
        app.stir();
        if (!app.live) return;
        s.words[s.count] = word;
        s.count += 1;
    }

    /// Without a timer there is nothing to show.
    pub fn over(_: *const Timer, app: *App) void {
        if (app.open == .timer and left(app) == null) app.close();
    }

    /// True: it is another now.
    pub fn step(s: *Timer, app: *App) bool {
        if (s.news.take()) app.calendar.again(app.env, app.live);
        if (s.job.step(app.gpa) != null and s.count == 0) app.calendar.again(app.env, app.live);
        while (s.count > 0 and !s.job.runs()) {
            const word = s.words[0];
            std.mem.copyForwards(Word, s.words[0 .. s.count - 1], s.words[1..s.count]);
            s.count -= 1;
            // Without the app nothing of it is true, and that is what it will say.
            if (!s.job.start(app.env, &.{ "noon", "--timer", @tagName(word) }, "") and s.count == 0) app.calendar.again(app.env, app.live);
        }
        s.over(app);
        defer s.fresh = false;
        return s.fresh;
    }
};

/// The folder the Clock app keeps its things in. It may come later: who never opened the clock has none.
pub const News = struct {
    fd: sys.fd_t = -1,
    folder: ?sys.Path = null,
    at: i32 = -1,
    above: i32 = -1,

    pub fn init(env: sys.Environ) News {
        const folder = (sys.appFolder(env, "XDG_DATA_HOME", ".local/share", "noon") catch return .{}) orelse return .{};
        var n: News = .{ .folder = folder };
        n.fd = @intCast(sys.check(linux.inotify_init1(linux.IN.NONBLOCK | linux.IN.CLOEXEC)) catch return .{});
        _ = n.look();
        return n;
    }
    pub fn deinit(n: *News) void {
        if (n.fd >= 0) sys.close(n.fd);
        n.* = .{};
    }

    /// Listens to the folder, or to the one it will be in. True: it is there since now.
    fn look(n: *News) bool {
        const f = &n.folder.?;
        if (n.at >= 0) return false;
        // The one above first: what is made in between isn't missed.
        if (n.above < 0) if (f.parent()) |p| if (sys.Path.from(p)) |up| {
            n.above = n.watch(&up, linux.IN.CREATE | linux.IN.MOVED_TO);
        } else |_| {};
        n.at = n.watch(f, linux.IN.MOVED_TO | linux.IN.CLOSE_WRITE | linux.IN.DELETE | linux.IN.MOVE_SELF);
        if (n.at < 0) return false;
        // Much is made beside it that is nothing to us.
        if (n.above >= 0) _ = linux.inotify_rm_watch(n.fd, n.above);
        n.above = -1;
        return true;
    }
    fn watch(n: *News, path: *const sys.Path, what: u32) i32 {
        return @intCast(sys.check(linux.inotify_add_watch(n.fd, path.z(), what | linux.IN.ONLYDIR)) catch return -1);
    }

    /// True: something in it was written.
    pub fn take(n: *News) bool {
        if (n.fd < 0) return false;
        var any = false;
        var buf: [4096]u8 align(@alignOf(linux.inotify_event)) = undefined;
        while (true) {
            const got = sys.read(n.fd, &buf) catch 0;
            if (got == 0) break;
            var i: usize = 0;
            while (i < got) {
                const e: *const linux.inotify_event = @ptrCast(@alignCast(&buf[i]));
                i += @sizeOf(linux.inotify_event) + e.len;
                if (e.wd != n.at) continue;
                any = true;
                // It went away, or has another name now.
                if (e.mask & (linux.IN.IGNORED | linux.IN.MOVE_SELF) != 0) {
                    if (e.mask & linux.IN.MOVE_SELF != 0) _ = linux.inotify_rm_watch(n.fd, n.at);
                    n.at = -1;
                }
            }
        }
        if (n.at < 0 and n.look()) any = true;
        return any;
    }
};

// ── in the bar ───────────────────────────────────────────────────────────────────────────────

/// What is left, as short as it can be said: nobody has to watch the seconds run.
fn short(n: i64, buf: []u8) []const u8 {
    if (n < 60) return std.fmt.bufPrint(buf, "{d} s", .{@max(0, n)}) catch "";
    const m: u64 = @intCast(std.math.divCeil(i64, n, 60) catch unreachable);
    if (m < 100) return std.fmt.bufPrint(buf, "{d} min", .{m}) catch "";
    return (if (m % 60 == 0) std.fmt.bufPrint(buf, "{d} h", .{m / 60}) else std.fmt.bufPrint(buf, "{d} h {d} min", .{ m / 60, m % 60 })) catch "";
}
/// And to the second.
pub fn exact(n: i64, buf: []u8) []const u8 {
    const s: u64 = @intCast(@max(0, n));
    return (if (s >= 3600) std.fmt.bufPrint(buf, "{d}:{d:0>2}:{d:0>2}", .{ s / 3600, s / 60 % 60, s % 60 }) else std.fmt.bufPrint(buf, "{d}:{d:0>2}", .{ s / 60, s % 60 })) catch "";
}

fn face(app: *const App) zui.text.Style {
    const size = app.barSize().clock;
    return switch (app.choices().panel.clock) {
        .mono => style(.mono, size),
        .text => style(.text, size),
    };
}

/// How much of the bar it takes.
pub fn room(ui: *Ui, app: *const App) f32 {
    var buf: [32]u8 = undefined;
    const n = Timer.left(app) orelse return 0;
    return app.barSize().step + @ceil(kit.wide(ui, face(app), short(n, &buf))) + 10;
}

/// It stands before everything else at the right, so nothing moves when it comes, or says less.
pub fn inBar(ui: *Ui, app: *App, from: f32) void {
    const n = Timer.left(app) orelse return;
    const p = &app.pal;
    const d = app.barSize();
    const w = room(ui, app);
    const r = d.ground(from, w - 2);
    const h = kit.press(ui, "timer", .{ .x = r.x, .y = 0, .w = w, .h = d.high });
    if (h.hit) app.toggle(.timer, r.x + r.w / 2);
    kit.element(ui, "timer");
    if (app.open == .timer) kit.plate(ui, r, p.on) else if (h.over) kit.plate(ui, r, p.over);
    const quiet = Timer.stands(app);
    const ink = if (quiet) p.dim else p.txt;
    kit.signBy(ui, app, if (quiet) .pause else .timer, from + d.step / 2 - 1, d.mid(), d.signs(), ink, p.cool);
    var buf: [32]u8 = undefined;
    _ = put(ui, face(app), short(n, &buf), from + d.step + 1, d.mid(), .left, null, ink);
}

// ── what opens from it ───────────────────────────────────────────────────────────────────────

const wide = 264;
const in = 14;
const head = look.Head.sound.high;
const time_high = 48;
const words_high = 30;
const button = 30;
const gap = 6;

pub fn sizeOf() [2]f32 {
    return .{ wide, head + time_high + words_high + button + in };
}

pub fn view(ui: *Ui, app: *App, r: Rect) void {
    const p = &app.pal;
    kit.head(ui, app, r, .sound, "Timer");
    if (kit.small(ui, app, "open", .do_open, r.right() - 8 - 28, r.y + head / 2, null)) return app.goTo("noon");
    const n = Timer.left(app) orelse return;
    const quiet = Timer.stands(app);
    var buf: [64]u8 = undefined;

    kit.element(ui, "left");
    digits(ui, style(.big, 38), exact(n, &buf), r.x + in, r.y + head + time_high / 2 - 2, if (quiet) p.sub else p.ink);
    var words: [32]u8 = undefined;
    const end = clock.local(if (app.calendar.timer) |ms| @divFloor(ms, 1000) else 0);
    const said = if (quiet) "Paused" else std.fmt.bufPrint(&buf, "Rings at {s}", .{clock.time(end.hour, end.minute, app.choices().panel.twelve, &words)}) catch "";
    _ = put(ui, style(.text, 13), said, r.x + in, r.y + head + time_high + 8, .left, null, p.sub);

    const each = (r.w - 2 * in - 2 * gap) / 3;
    const y = r.y + head + time_high + words_high;
    const names = [_][]const u8{ if (quiet) "Resume" else "Pause", "+1 min", "Stop" };
    for (names, [_]Word{ if (quiet) .go else .pause, .more, .stop }, 0..) |name, word, i| {
        const b: Rect = .{ .x = r.x + in + @as(f32, @floatFromInt(i)) * (each + gap), .y = y, .w = each, .h = button };
        const h = kit.pressN(ui, "do", i, b);
        kit.elementN(ui, "do", i);
        kit.plate(ui, b, if (h.over or h.down) p.track else p.on);
        _ = put(ui, style(.medium, 13), name, b.x + b.w / 2, y + button / 2, .middle, null, p.ink);
        if (h.hit) return app.timer.press(app, word);
    }
}

/// Each digit has the same room, so that none moves when another changes.
fn digits(ui: *Ui, s: zui.text.Style, words: []const u8, from: f32, mid: f32, ink: zui.draw.Color) void {
    const each = kit.wide(ui, s, "0");
    // What is seen of the first one begins where the words below it do.
    var x = from + 1 - if (zui.text.ink(ui.fonts, kit.sized(s), words[0..1])) |k| k.left else 0;
    for (words, 0..) |_, i| {
        const one = words[i..][0..1];
        const own = kit.wide(ui, s, one);
        const w = if (one[0] == ':') own else each;
        _ = put(ui, s, one, x + if (i == 0) 0 else (w - own) / 2, mid, .left, null, ink);
        x += w;
    }
}

// ── tests ────────────────────────────────────────────────────────────────────────────────────

test "what is left is said in minutes, and in seconds at the end" {
    const t = std.testing;
    var b: [32]u8 = undefined;
    for ([_]i64{ 0, 1, 59, 60, 61, 300, 299, 241, 240, 99 * 60, 100 * 60, 120 * 60, 24 * 3600 }, [_][]const u8{ "0 s", "1 s", "59 s", "1 min", "2 min", "5 min", "5 min", "5 min", "4 min", "99 min", "1 h 40 min", "2 h", "24 h" }) |n, words| try t.expectEqualStrings(words, short(n, &b));
    try t.expectEqualStrings("0:07", exact(7, &b));
    try t.expectEqualStrings("59:59", exact(3599, &b));
    try t.expectEqualStrings("1:00:00", exact(3600, &b));
}

test "the folder of the Clock app is heard, also if it comes later, goes, and comes again" {
    const t = std.testing;
    const pf = zui.os.private_file;
    const dir = try pf.testing_dir.make("glow-timer-news");
    defer pf.testing_dir.removeTree(dir.slice()) catch {};
    var b: [5000]u8 = undefined;
    const env: sys.Environ = .{ .block = &[_:null]?[*:0]const u8{try std.fmt.bufPrintSentinel(&b, "XDG_DATA_HOME={s}", .{dir.slice()}, 0)} };
    var n: News = .init(env);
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
    var none: News = .init(.{ .block = &[_:null]?[*:0]const u8{} });
    defer none.deinit();
    try t.expect(none.fd < 0 and !none.take());
}
