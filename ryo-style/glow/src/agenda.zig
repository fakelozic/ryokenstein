//! What is due, under the calendar that opens from the clock: what was missed, what of today is still to come, and a place
//! to write a reminder down. Another program knows all of it (`ryo-agenda --today`) and does what is pressed here
//! (`--done`, `--later`, `--hide`, `--add`). Without that program nothing of this is there.

const std = @import("std");
const zui = @import("zui");
const kit = @import("kit.zig");
const look = @import("look.zig");
const clock = @import("clock.zig");
const signs = @import("signs.zig");
const field = @import("field.zig");
const App = @import("app.zig").App;
const Job = @import("job.zig").Job;
const Folder = @import("folder.zig").Folder;
const Ui = zui.Ui;
const Rect = zui.draw.Rect;
const Color = zui.draw.Color;
const sys = zui.os.sys;
const put = kit.put;
const style = kit.style;
const Allocator = std.mem.Allocator;

/// More than anybody reads under a clock. The app has all of them.
const most = 40;
/// Files that come one after the other, as when a calendar is fetched, are one change.
const calm = 300 * std.time.ns_per_ms;

/// The colours a list can have. The same names as in the program's store.zig.
const Tone = enum {
    blue,
    green,
    orange,
    pink,
    violet,
    grey,

    fn on(t: Tone, light: bool) Color {
        return .hex(switch (t) {
            .blue => if (light) 0x2a659b else 0x8dbde6,
            .green => if (light) 0x2f7a3c else 0x9ad29c,
            .orange => if (light) 0xa65a10 else 0xf0b37a,
            .pink => if (light) 0xa83a6a else 0xe7a0bd,
            .violet => if (light) 0x6a4fa3 else 0xbba8ee,
            .grey => if (light) 0x6b7379 else 0x979fa5,
        });
    }
};
pub const Item = struct {
    what: enum { missed, todo, event },
    /// Which one, and which of its row.
    uid: [:0]const u8,
    at: i64,
    /// When it begins.
    moment: i64,
    whole: bool,
    tone: Tone,
    title: []const u8,
    /// Ticked off here. It stays until this is closed, so that it can be taken back.
    done: bool = false,

    fn is(i: *const Item, o: *const Item) bool {
        return i.at == o.at and std.mem.eql(u8, i.uid, o.uid);
    }
    pub fn key(i: *const Item) u64 {
        return std.hash.Wyhash.hash(@bitCast(i.at), i.uid);
    }
};
/// To when something is put off. The names are the program's words.
const Later = enum { @"10m", evening, tomorrow, week };
const later_words = [_][]const u8{ "10 min", "Evening", "Tomorrow", "A week" };

pub const Agenda = struct {
    /// What was said last, and the words in it.
    arena: ?std.heap.ArenaAllocator = null,
    items: []Item = &.{},
    /// The program is there.
    there: bool = false,
    /// What it says is another from this second on.
    until: i64 = 0,
    /// The day it was said on: the clock, or the place on earth, may be set.
    day: i64 = 0,
    asked: bool = false,
    stale: bool = false,
    job: Job = .{},
    folder: Folder = .{},
    /// A file changed, and maybe the next one does too.
    wait: u64 = 0,

    /// What was pressed, in its order.
    orders: std.ArrayList([]const [:0]const u8) = .empty,
    deed: Job = .{},
    adds: bool = false,

    /// The one that is being put off.
    later: ?u64 = null,
    adding: bool = false,
    field: zui.Field = .{},
    /// When the one that was just written down is: it may not be today's, and then it isn't seen here.
    added: ?struct { moment: i64, whole: bool } = null,

    pub fn deinit(a: *Agenda, gpa: Allocator) void {
        a.job.deinit(gpa);
        a.deed.deinit(gpa);
        a.folder.deinit();
        for (a.orders.items) |o| free(gpa, o);
        a.orders.deinit(gpa);
        a.field.deinit(gpa);
        if (a.arena) |*x| x.deinit();
    }

    // ── asking ───────────────────────────────────────────────────────────────────────────────

    /// It also has systemd start the program when the next one is due: after a login, and after another program changed a
    /// calendar, nobody else does.
    fn ask(a: *Agenda, app: *const App) void {
        a.asked = true;
        a.wait = 0;
        if (!app.live) return;
        if (a.job.runs()) a.stale = true else if (!a.job.start(app.env, &.{ "ryo-agenda", "--today", "--plan" }, "")) {
            a.there = false;
        }
    }
    fn busy(a: *const Agenda) bool {
        return a.orders.items.len > 0 or a.deed.runs();
    }
    /// Gives when it wants to be called again. `other`: it is another now.
    pub fn step(a: *Agenda, app: *App, now: u64, other: *bool) ?u64 {
        if (!a.asked) a.ask(app);
        if (a.folder.take() and a.wait == 0) a.wait = now + calm;
        if (a.wait != 0 and now >= a.wait) a.ask(app);
        if (a.deed.step(app.gpa)) |good| {
            if (a.adds and good) a.heardAdded(a.deed.said.items);
            if (!good) app.tell(.time, if (a.adds) "The reminder wasn’t saved" else "The reminder wasn’t changed", "It may have been changed elsewhere, or the disk is full.");
            if (a.orders.items.len == 0) a.ask(app);
            other.* = true;
        }
        if (a.job.step(app.gpa)) |good| {
            if (a.stale) {
                a.stale = false;
                a.ask(app);
            } else if (!a.busy()) {
                a.there = good;
                if (good) a.heard(app, a.job.said.items) catch {};
                other.* = true;
            }
        }
        if (a.orders.items.len > 0 and !a.deed.runs()) {
            const o = a.orders.orderedRemove(0);
            defer free(app.gpa, o);
            var argv: [8][*:0]const u8 = undefined;
            for (o, argv[0..o.len]) |from, *to| to.* = from.ptr;
            a.adds = std.mem.eql(u8, o[1], "--add");
            if (!a.deed.start(app.env, argv[0..o.len], "")) a.ask(app);
        }
        return if (a.wait != 0) a.wait else null;
    }
    /// The time went on.
    pub fn ticked(a: *Agenda, app: *const App) void {
        if (a.asked and a.there and (app.wall >= a.until or a.day != dayOf(app))) a.ask(app);
    }

    pub fn heard(a: *Agenda, app: *const App, said: []const u8) Allocator.Error!void {
        var arena: std.heap.ArenaAllocator = .init(app.gpa);
        errdefer arena.deinit();
        const mem = arena.allocator();
        var items: std.ArrayList(Item) = .empty;
        // Without an answer that makes sense it is asked again in an hour.
        var until = app.wall + 3600;
        var lines = std.mem.tokenizeScalar(u8, said, '\n');
        while (lines.next()) |line| {
            var parts = std.mem.splitScalar(u8, line, '\t');
            const what = parts.first();
            if (std.mem.eql(u8, what, "until")) {
                // Never more often than each second, whatever is said.
                until = @max(app.wall + 1, number(parts.next()) orelse continue);
                continue;
            }
            if (items.items.len == most) continue;
            const it: Item = .{
                .what = std.meta.stringToEnum(@FieldType(Item, "what"), what) orelse continue,
                .uid = try mem.dupeSentinel(u8, parts.next() orelse continue, 0),
                .at = number(parts.next()) orelse continue,
                .moment = number(parts.next()) orelse continue,
                .whole = std.mem.eql(u8, parts.next() orelse continue, "1"),
                .tone = std.meta.stringToEnum(Tone, parts.next() orelse continue) orelse .grey,
                .title = try mem.dupe(u8, parts.rest()),
            };
            if (it.uid.len == 0 or !std.unicode.utf8ValidateSlice(it.uid) or !std.unicode.utf8ValidateSlice(it.title)) continue;
            try items.append(mem, it);
        }
        // What was ticked off here stays where it was.
        for (a.items, 0..) |*old, i| {
            if (!old.done) continue;
            for (items.items) |*new| {
                if (new.is(old)) break;
            } else {
                var kept = old.*;
                kept.uid = try mem.dupeSentinel(u8, old.uid, 0);
                kept.title = try mem.dupe(u8, old.title);
                try items.insert(mem, @min(i, items.items.len), kept);
            }
        }
        if (a.arena) |*x| x.deinit();
        a.arena = arena;
        a.items = items.items;
        a.until = until;
        a.day = dayOf(app);
        a.there = true;
    }
    fn heardAdded(a: *Agenda, said: []const u8) void {
        var parts = std.mem.splitScalar(u8, std.mem.trim(u8, said, "\n"), '\t');
        if (!std.mem.eql(u8, parts.first(), "added")) return;
        a.added = .{ .moment = number(parts.next()) orelse return, .whole = std.mem.eql(u8, parts.next() orelse "", "1") };
    }

    // ── doing ────────────────────────────────────────────────────────────────────────────────

    pub fn opened(a: *Agenda) void {
        a.later = null;
        a.adding = false;
        a.added = null;
        var n: usize = 0;
        for (a.items) |x| if (!x.done) {
            a.items[n] = x;
            n += 1;
        };
        a.items = a.items[0..n];
    }
    fn order(a: *Agenda, app: *App, words: []const []const u8) void {
        app.note("agenda", words[0]);
        app.stir();
        if (!app.live) return;
        const own = app.gpa.alloc([:0]const u8, words.len + 1) catch return;
        own[0] = "ryo-agenda";
        for (words, own[1..], 1..) |w, *to, i| to.* = app.gpa.dupeSentinel(u8, w, 0) catch {
            for (own[1..i]) |x| app.gpa.free(x);
            return app.gpa.free(own);
        };
        a.orders.append(app.gpa, own) catch free(app.gpa, own);
    }
    fn one(a: *Agenda, app: *App, it: *const Item, what: []const u8, how: ?[]const u8) void {
        var b: [24]u8 = undefined;
        const at = std.fmt.bufPrint(&b, "{d}", .{it.at}) catch unreachable;
        a.order(app, &.{ what, it.uid, at, how orelse return a.order(app, &.{ what, it.uid, at }) });
    }
    fn tick(a: *Agenda, app: *App, it: *Item) void {
        it.done = !it.done;
        a.one(app, it, if (it.done) "--done" else "--open", null);
    }
    fn drop(a: *Agenda, n: usize) void {
        std.mem.copyForwards(Item, a.items[n..], a.items[n + 1 ..]);
        a.items.len -= 1;
        a.later = null;
    }
    /// Enter in the field.
    pub fn send(a: *Agenda, app: *App) void {
        const words = std.mem.trim(u8, a.field.text(), " \t");
        if (words.len == 0) return a.stop(app);
        a.added = null;
        a.order(app, &.{ "--add", words });
        // The next one can be written down right away.
        a.field.set(app.gpa, "", 0);
    }
    pub fn stop(a: *Agenda, app: *App) void {
        a.adding = false;
        a.field.set(app.gpa, "", 0);
        app.stir();
    }

    /// Something was missed: the clock has a dot.
    pub fn missed(a: *const Agenda) bool {
        for (a.items) |*x| if (x.what == .missed and !x.done) return true;
        return false;
    }
};
fn free(gpa: Allocator, o: []const [:0]const u8) void {
    for (o[1..]) |w| gpa.free(w);
    gpa.free(o);
}
fn number(s: ?[]const u8) ?i64 {
    return std.fmt.parseInt(i64, s orelse return null, 10) catch null;
}
fn dayOf(app: *const App) i64 {
    return clock.number(.{ .year = app.now.year, .month = app.now.month, .day = app.now.day });
}

// ── what is seen ─────────────────────────────────────────────────────────────────────────────

const pad = 16;
const head = 26;
const row = 44;
/// With the choices for later in it: as far below the two signs as they are from each other.
const row_open = 7 + 28 + choice_gap + choice + 6 + 2;
const choice = 24;
const choice_gap = 4;
const line_high = 34;
const gap = 6;

/// How many of them there is room for, when `room` is left for all of this.
const Fit = struct { shown: usize, heads: usize, high: f32 };
fn fit(a: *const Agenda, room: f32) Fit {
    var high: f32 = gap + line_high + gap;
    var heads: usize = 0;
    var last: ?bool = null;
    for (a.items, 0..) |*x, i| {
        const late = x.what == .missed;
        var more: f32 = if (a.later == x.key()) row_open else row;
        const new = last == null or last.? != late;
        if (new) more += head;
        // The last one leaves its place to "3 more", when that is needed.
        const rest: f32 = if (i + 1 < a.items.len) line_high else 0;
        if (i > 0 and high + more + rest > room) return .{ .shown = i, .heads = heads, .high = high + line_high };
        high += more;
        heads += @intFromBool(new);
        last = late;
    }
    return .{ .shown = a.items.len, .heads = heads, .high = high };
}
pub fn heightOf(app: *const App, room: f32) f32 {
    const a = &app.agenda;
    return if (a.there) fit(a, room).high else 0;
}

/// From `r.y` on, in the whole width.
pub fn view(ui: *Ui, app: *App, r: Rect) void {
    const a = &app.agenda;
    const p = &app.pal;
    if (!a.there) return;
    kit.level(ui, r.x, r.y, r.w, p.hair);
    const f = fit(a, r.h);
    var y = r.y + gap;
    var last: ?bool = null;
    for (0..f.shown) |i| {
        const x = &a.items[i];
        const late = x.what == .missed;
        if (last == null or last.? != late) {
            kit.elementN(ui, "due head", @intFromBool(late));
            _ = put(ui, style(.medium, 13), if (late) "Missed" else "Today", r.x + pad, y + head / 2 + 1, .left, null, if (late) p.warn else p.sub);
            y += head;
        }
        last = late;
        const open = a.later == x.key();
        const high: f32 = if (open) row_open else row;
        // What was pressed changed the list: the next picture has it.
        if (itemAt(ui, app, i, .{ .x = r.x + 4, .y = y, .w = r.w - 8, .h = high - 2 }, open)) return;
        y += high;
    }
    if (f.shown < a.items.len) {
        const q: Rect = .{ .x = r.x + 4, .y = y, .w = r.w - 8, .h = line_high - 2 };
        const h = kit.row(ui, app, "due more", 0, q);
        var b: [40]u8 = undefined;
        _ = put(ui, style(.text, 14), std.fmt.bufPrint(&b, "{d} more", .{a.items.len - f.shown}) catch "", q.x + words_in, q.y + q.h / 2, .left, null, p.sub);
        if (h.hit) return app.goTo("ryo-reminders");
        y += line_high;
    }
    const q: Rect = .{ .x = r.x + 4, .y = y, .w = r.w - 8, .h = line_high - 2 };
    if (a.adding) {
        // That it was added is said where the next one can be written.
        var b: [80]u8 = undefined;
        var at: [64]u8 = undefined;
        const words = if (a.added) |*n| (if (n.moment == 0) "Added, without a day" else std.fmt.bufPrint(&b, "Added: {s}", .{timeOf(app, n.moment, n.whole, false, &at)}) catch "Added") else "Call Anna tomorrow at 6 pm";
        _ = field.view(ui, app, .{ .x = q.x + 4, .y = q.y, .w = q.w - 8, .h = q.h }, words, &a.field, .{ .lens = false });
        return;
    }
    const h = kit.row(ui, app, "due add", 0, q);
    const mid = q.y + q.h / 2;
    kit.signAt(ui, app, .plus, q.x + ring_in, mid, 14, p.sub, p.sub);
    const w = put(ui, style(.text, 14), "Add a reminder", q.x + words_in, mid, .left, null, p.sub);
    if (a.added) |*n| {
        var b: [64]u8 = undefined;
        _ = put(ui, style(.text, 13), if (n.moment == 0) "Added, without a day" else timeOf(app, n.moment, n.whole, false, &b), q.right() - 12, mid, .right, q.w - words_in - w - 24, p.cool);
    }
    if (h.hit) {
        a.adding = true;
        a.added = null;
        app.stir();
    }
}
/// The middle of the ring, and where words begin.
const ring_in = 20;
const words_in = 42;

/// True: the list isn't the same any more.
fn itemAt(ui: *Ui, app: *App, n: usize, r: Rect, open: bool) bool {
    const a = &app.agenda;
    const x = &a.items[n];
    const p = &app.pal;
    const key = x.key();
    const todo = x.what != .event;
    const tone = x.tone.on(p.light);
    const top = r.y + 14;
    const low = r.y + 30;
    const on = kit.pressN(ui, "due", key, r);
    const ring: Rect = .{ .x = r.x + ring_in - 14, .y = top - 14, .w = 28, .h = 28 };
    const tick = if (todo) kit.pressN(ui, "due ring", key, ring) else null;
    const may = todo and !x.done;
    const cross: Rect = .{ .x = r.right() - 4 - 28, .y = r.y + 7, .w = 28, .h = 28 };
    const put_off: Rect = .{ .x = cross.x - 30, .y = cross.y, .w = 28, .h = 28 };
    const off = if (may) kit.pressN(ui, "due later", key, put_off) else null;
    const away = if (may) kit.pressN(ui, "due away", key, cross) else null;
    const over = on.over or open or (tick orelse on).over or (off orelse on).over or (away orelse on).over;
    kit.elementN(ui, "due", key);
    if (over) kit.plate(ui, r, if (on.down) p.on else p.over);
    if (todo) {
        const c: [2]f32 = .{ r.x + ring_in, top };
        if (x.done) {
            kit.circle(ui, c[0], c[1], 8, tone);
            kit.signAt(ui, app, .check, c[0], c[1], 10, p.pop, p.pop);
        } else {
            kit.box(ui, .{ .x = c[0] - 8, .y = c[1] - 8, .w = 16, .h = 16 }, .{ .radius = 8, .exponent = 2, .border = .{ .width = 1.75, .color = tone }, .fill = if (tick.?.over) tone.withAlpha(0.25) else tone.withAlpha(0) });
        }
    } else kit.box(ui, .{ .x = r.x + ring_in - 1.5, .y = r.y + 7, .w = 3, .h = row - 2 - 14 }, .{ .radius = 1.5, .fill = tone });
    var end = r.right() - 10;
    if (may and over) {
        end = put_off.x - 6;
        for ([_]Rect{ put_off, cross }, [_]@TypeOf(on){ off.?, away.? }, [_]signs.Name{ .hour, .close }) |q, h, sign| {
            if (h.over or h.down) kit.plate(ui, q, p.on);
            kit.sign(ui, app, sign, q.x + 14, q.y + 14, if (h.over) p.ink else p.sub);
        }
    }
    const from = r.x + words_in;
    const w = put(ui, style(.text, 14), if (x.title.len > 0) x.title else "No title", from, top, .left, end - from, if (x.done) p.dim else p.ink);
    if (x.done) kit.box(ui, .{ .x = from, .y = kit.onPixel(ui, top), .w = w, .h = kit.thin(ui) }, .{ .fill = p.dim });
    if (!open) {
        var b: [64]u8 = undefined;
        _ = put(ui, style(.text, 13), timeOf(app, x.moment, x.whole, x.what != .missed, &b), from, low, .left, end - from, p.sub);
    } else {
        // To when. In the place of its time, which is going to be another.
        const face = style(.medium, 12.5);
        var at = from - 6;
        for (later_words, 0..) |words, i| {
            const q: Rect = .{ .x = at, .y = r.y + 7 + 28 + choice_gap, .w = kit.wide(ui, face, words) + 12, .h = choice };
            const h = kit.pressN(ui, "due to", i, q);
            kit.elementN(ui, "due to", i);
            kit.plate(ui, q, if (h.over or h.down) p.track else p.on);
            _ = put(ui, face, words, q.x + q.w / 2, q.y + choice / 2, .middle, null, p.ink);
            at = q.right() + choice_gap;
            if (h.hit) {
                a.one(app, x, "--later", @tagName(@as(Later, @fromBackingInt(@intCast(i)))));
                a.drop(n);
                return true;
            }
        }
    }
    if (tick) |h| if (h.hit) {
        a.later = null;
        a.tick(app, x);
        return true;
    };
    if (off) |h| if (h.hit) {
        a.later = if (open) null else key;
        app.stir();
        return true;
    };
    if (away) |h| if (h.hit) {
        a.one(app, x, "--hide", null);
        a.drop(n);
        return true;
    };
    if (on.hit) {
        app.goTo(if (todo) "ryo-reminders" else "ryo-calendar");
        return true;
    }
    return false;
}

/// When it is: "18:00", "Yesterday, 20:00", "Before the day ends". `here`: under "Today", where the day is known.
fn timeOf(app: *const App, moment: i64, whole: bool, here: bool, buf: []u8) []const u8 {
    const l = clock.local(moment);
    const day = clock.number(.{ .year = l.year, .month = l.month, .day = l.day });
    const away = day - dayOf(app);
    var b: [3][32]u8 = undefined;
    const time = clock.time(l.hour, l.minute, app.choices().panel.twelve, &b[0]);
    const name = switch (away) {
        0 => "Today",
        1 => "Tomorrow",
        -1 => "Yesterday",
        2...6 => clock.long_weekdays[l.weekday],
        else => std.fmt.bufPrint(&b[1], "{d} {s}", .{ l.day, clock.months[l.month - 1] }) catch "",
    };
    if (here and (whole or away == 0)) return std.fmt.bufPrint(buf, "{s}", .{if (whole) "All day" else time}) catch "";
    // It goes on since then, as a night shift does.
    if (here and away < 0) return std.fmt.bufPrint(buf, "Since {s}", .{if (away == -1) "yesterday" else name}) catch "";
    return (if (whole) std.fmt.bufPrint(buf, "{s}", .{name}) else std.fmt.bufPrint(buf, "{s}, {s}", .{ name, time })) catch "";
}
