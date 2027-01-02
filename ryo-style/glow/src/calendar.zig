//! What opens from the clock: the time with its seconds, a calendar, and what the Clock app knows: the cities somebody
//! chose there, the next alarm and a timer that runs. The app tells it itself, when it is asked (`noon --next`), so another
//! clock that says the same would do as well. Below it is what is due (agenda.zig).

const std = @import("std");
const zui = @import("zui");
const kit = @import("kit.zig");
const look = @import("look.zig");
const clock = @import("clock.zig");
const app_mod = @import("app.zig");
const Job = @import("job.zig").Job;
const App = app_mod.App;
const Timer = @import("timer.zig").Timer;
const agenda = @import("agenda.zig");
const Name = app_mod.Name;
const Rect = zui.draw.Rect;
const sys = zui.os.sys;
const put = kit.put;
const style = kit.style;

const wide = 312;
const pad = 16;
const now_high = 84;
const head = 42;
const week = 34;
const days_high = 24 + 6 * week;
const day_high = 34;
const row = 30;
const most_cities = 4;
/// As far as one can go: two hundred years.
const far = 200 * 12;

/// Months by days, a year by months, or some years.
const Shows = enum { days, months, years };
const years_shown = 12;

pub const City = struct { offset: i32, name: Name };

pub const Calendar = struct {
    /// Months from now.
    month: i32 = 0,
    shows: Shows = .days,
    /// The day that was pressed.
    day: ?clock.Day = null,
    /// What the wheel turned and hasn't counted yet.
    turned: f32 = 0,

    cities: [most_cities]City = undefined,
    count: usize = 0,
    /// Seconds since 1970, and what it is called.
    alarm: ?struct { at: i64, name: Name } = null,
    /// When it ends, in milliseconds since 1970, or how many seconds one that stands still has left.
    timer: ?i64 = null,
    paused: ?i64 = null,
    asked: bool = false,
    /// What is being said may be old by now.
    stale: bool = false,
    job: Job = .{},

    pub fn deinit(c: *Calendar, gpa: std.mem.Allocator) void {
        c.job.deinit(gpa);
    }

    pub fn opened(c: *Calendar, env: sys.Environ, live: bool) void {
        c.month = 0;
        c.shows = .days;
        c.day = null;
        c.turned = 0;
        c.ask(env, live);
    }
    /// What is known stays until there is an answer, so nothing jumps.
    fn ask(c: *Calendar, env: sys.Environ, live: bool) void {
        c.asked = true;
        if (live and !c.job.runs()) _ = c.job.start(env, &.{ "noon", "--next" }, "");
    }
    /// Something changed there.
    pub fn again(c: *Calendar, env: sys.Environ, live: bool) void {
        if (c.job.runs()) c.stale = true else c.ask(env, live);
    }
    /// True: it is another now. `busy`: the app is being told something, and is asked again after that.
    pub fn step(c: *Calendar, gpa: std.mem.Allocator, env: sys.Environ, live: bool, busy: bool) bool {
        // Once before anybody looks: then it is there when it opens the first time.
        if (!c.asked) c.ask(env, live);
        const good = c.job.step(gpa) orelse return false;
        if (c.stale) {
            c.stale = false;
            c.ask(env, live);
            return false;
        }
        if (!good or busy) return false;
        c.heard(c.job.said.items);
        return true;
    }
    pub fn heard(c: *Calendar, said: []const u8) void {
        c.count = 0;
        c.alarm = null;
        c.timer = null;
        c.paused = null;
        var lines = std.mem.tokenizeScalar(u8, said, '\n');
        while (lines.next()) |line| {
            var parts = std.mem.splitScalar(u8, line, '\t');
            const what = parts.first();
            const n = std.fmt.parseInt(i64, parts.next() orelse continue, 10) catch continue;
            const name = parts.rest();
            if (!std.unicode.utf8ValidateSlice(name)) continue;
            if (std.mem.eql(u8, what, "city") and c.count < most_cities and @abs(n) <= 26 * 3600 and name.len > 0) {
                c.cities[c.count] = .{ .offset = @intCast(n), .name = .of(name) };
                c.count += 1;
            } else if (n > 0 and n < 100_000_000_000) {
                if (std.mem.eql(u8, what, "alarm")) c.alarm = .{ .at = n, .name = .of(name) };
                if (std.mem.eql(u8, what, "timer")) c.timer = n * 1000 - std.math.clamp(std.fmt.parseInt(i64, name, 10) catch 0, 0, 999);
                if (std.mem.eql(u8, what, "paused")) c.paused = n;
            }
        }
    }

    /// So many of what is shown further, or back.
    fn go(c: *Calendar, app: *App, by: i32) void {
        c.month = std.math.clamp(c.month + by * @as(i32, switch (c.shows) {
            .days => 1,
            .months => 12,
            .years => 12 * years_shown,
        }), -far, far);
        app.stir();
    }
    pub fn wheel(c: *Calendar, app: *App, by: f32) void {
        c.turned += by;
        const whole = @trunc(c.turned);
        c.turned -= whole;
        if (whole != 0) c.go(app, @intFromFloat(std.math.clamp(whole, -12, 12)));
    }

    fn rows(c: *const Calendar, app: *const App) usize {
        return c.count + @intFromBool(c.alarm != null and c.alarm.?.at > app.wall) + @intFromBool(Timer.left(app) != null);
    }
};

pub fn sizeOf(app: *const App) [2]f32 {
    const own = ownHigh(app);
    const due = agenda.heightOf(app, app.popRoom() - own);
    const foot: f32 = if (due == 0 and app.calendar.rows(app) == 0) 4 else 0;
    return .{ wide, own + due + foot };
}
/// Without what is due.
fn ownHigh(app: *const App) f32 {
    const n: f32 = @floatFromInt(app.calendar.rows(app));
    return now_high + head + days_high + day_high + if (n > 0) 6 + n * row + 6 else 0;
}

pub fn view(ui: *zui.Ui, app: *App, r: Rect) void {
    const p = &app.pal;
    const c = &app.calendar;
    const twelve = app.choices().panel.twelve;
    var buf: [80]u8 = undefined;

    // Now.
    kit.element(ui, "now");
    const hm = clock.hm(app.now.hour, app.now.minute, twelve, &buf);
    const big = style(.big, 38);
    const small = style(.text, 19);
    const mid = r.y + 34;
    // What is seen of the first digit begins where the words below it do: a 1 has much room at its left.
    const air = if (zui.text.ink(ui.fonts, kit.sized(big), hm)) |k| k.left else 0;
    var x = r.x + pad - air + 1;
    x += put(ui, big, hm, x, mid, .left, null, p.ink);
    x += put(ui, small, std.fmt.bufPrint(buf[20..], ":{d:0>2}", .{app.now.second}) catch "", x + 1, mid + 5.5, .left, null, p.sub);
    if (twelve) _ = put(ui, small, clock.half(app.now.hour), x + 7, mid + 5.5, .left, null, p.sub);
    _ = put(ui, style(.text, 14), std.fmt.bufPrint(&buf, "{s}, {d} {s} {d}", .{ clock.long_weekdays[app.now.weekday], app.now.day, clock.months[app.now.month - 1], app.now.year }) catch "", r.x + pad, r.y + 65, .left, r.w - 2 * pad, p.sub);
    if (kit.gear(ui, app, r.right() - 8 - 28, r.y + 26, "time")) return;
    kit.level(ui, r.x, r.y + now_high, r.w, p.hair);

    // Which month, year or years. Pressed, it shows more at once.
    const year, const month = clock.monthFrom(app.now.year, app.now.month, c.month);
    const at = r.y + now_high + head / 2 + 2;
    const from_year = year - @mod(year, years_shown);
    const name = switch (c.shows) {
        .days => std.fmt.bufPrint(&buf, "{s} {d}", .{ clock.months[month - 1], year }) catch "",
        .months => std.fmt.bufPrint(&buf, "{d}", .{year}) catch "",
        .years => std.fmt.bufPrint(&buf, "{d} – {d}", .{ from_year, from_year + years_shown - 1 }) catch "",
    };
    const title = style(.bold, 15);
    const place: Rect = .{ .x = r.x + 8, .y = at - 14, .w = kit.wide(ui, title, name) + 16, .h = 28 };
    if (c.shows == .years) {
        kit.element(ui, "month");
    } else {
        const h = kit.press(ui, "month", place);
        kit.element(ui, "month");
        if (h.over) kit.plate(ui, place, p.over);
        if (h.hit) {
            c.shows = if (c.shows == .days) .months else .years;
            app.stir();
        }
    }
    _ = put(ui, title, name, r.x + pad, at, .left, null, p.ink);
    if (kit.small(ui, app, "before", .before, r.right() - 8 - 58, at, null)) c.go(app, -1);
    if (kit.small(ui, app, "after", .after, r.right() - 8 - 28, at, null)) c.go(app, 1);
    if (c.month != 0 or c.shows != .days or c.day != null) {
        const face = style(.medium, 13);
        const w = kit.wide(ui, face, "Today") + 16;
        const q: Rect = .{ .x = r.right() - 8 - 58 - 4 - w, .y = at - 14, .w = w, .h = 28 };
        const h = kit.press(ui, "today", q);
        kit.element(ui, "today");
        if (h.over) kit.plate(ui, q, p.on);
        _ = put(ui, face, "Today", q.x + 8, at, .left, null, if (h.over) p.ink else p.sub);
        if (h.hit) {
            c.month = 0;
            c.shows = .days;
            c.day = null;
            app.stir();
        }
    }

    const top = r.y + now_high + head;
    if (c.shows == .days) days(ui, app, r, top, year, month) else grid(ui, app, r, top, year, month, from_year);

    // The day that was pressed, or today.
    const here = today(app);
    const day = c.day orelse here;
    const y = top + days_high + day_high / 2 - 1;
    kit.element(ui, "day");
    const number = clock.number(day);
    const away = number - clock.number(here);
    const how = switch (away) {
        0 => std.fmt.bufPrint(&buf, "Week {d}", .{clock.weekOf(day)}),
        1 => std.fmt.bufPrint(&buf, "Tomorrow, week {d}", .{clock.weekOf(day)}),
        -1 => std.fmt.bufPrint(&buf, "Yesterday, week {d}", .{clock.weekOf(day)}),
        else => if (away > 0) std.fmt.bufPrint(&buf, "In {d} days, week {d}", .{ away, clock.weekOf(day) }) else std.fmt.bufPrint(&buf, "{d} days ago, week {d}", .{ -away, clock.weekOf(day) }),
    } catch "";
    const right = put(ui, style(.text, 13), how, r.right() - pad, y, .right, null, p.sub);
    var words: [48]u8 = undefined;
    const said = if (away == 0) "Today" else std.fmt.bufPrint(&words, "{s} {d} {s}", .{ clock.weekdays[clock.weekdayOf(day)], day.day, clock.months[day.month - 1] }) catch "";
    _ = put(ui, style(.medium, 13), said, r.x + pad, y, .left, r.w - 2 * pad - right - 8, p.txt);

    const own = ownHigh(app);
    agenda.view(ui, app, .{ .x = r.x, .y = r.y + own, .w = r.w, .h = r.h - own });
    if (app.open != .calendar or c.rows(app) == 0) return;
    kit.level(ui, r.x, top + days_high + day_high, r.w, p.hair);
    var line: Rect = .{ .x = r.x + 4, .y = top + days_high + day_high + 6, .w = r.w - 8, .h = row };
    // So many seconds this PC is ahead of the time without a zone.
    const ahead = clock.number(here) * 86400 + @as(i64, app.now.hour) * 3600 + @as(i64, app.now.minute) * 60 + app.now.second - app.wall;
    for (c.cities[0..c.count], 0..) |*city, i| {
        const there = app.wall + city.offset;
        const sec: u32 = @intCast(@mod(there, 86400));
        const other = @divFloor(there, 86400) - clock.number(here);
        const when = clock.time(@intCast(sec / 3600), @intCast(sec / 60 % 60), twelve, &words);
        const more = if (other > 0) "tomorrow" else if (other < 0) "yesterday" else clock.apart(@divFloor(city.offset - ahead + 30, 60), &buf);
        if (one(ui, app, i, line, city.name.slice(), more, when)) return;
        line.y += row;
    }
    if (c.alarm) |*a| if (a.at > app.wall) {
        const l = clock.local(a.at);
        const until = clock.number(.{ .year = l.year, .month = l.month, .day = l.day }) - clock.number(here);
        const more = switch (until) {
            0 => "",
            1 => "tomorrow",
            2...6 => clock.long_weekdays[l.weekday],
            else => std.fmt.bufPrint(&buf, "{d} {s}", .{ l.day, clock.months[l.month - 1] }) catch "",
        };
        if (one(ui, app, 10, line, if (a.name.len > 0) a.name.slice() else "Alarm", more, clock.time(l.hour, l.minute, twelve, &words))) return;
        line.y += row;
    };
    if (Timer.left(app)) |left| _ = one(ui, app, 11, line, "Timer", if (Timer.stands(app)) "paused" else "left", @import("timer.zig").exact(left, &words));
}

/// One line of what the Clock app knows. Pressed, it opens that app.
fn one(ui: *zui.Ui, app: *App, n: u64, r: Rect, name: []const u8, more: []const u8, when: []const u8) bool {
    const p = &app.pal;
    const h = kit.row(ui, app, "clock", n, r);
    const mid = r.y + r.h / 2;
    const right = r.right() - pad + 4;
    const time = put(ui, style(.medium, 14), when, right, mid, .right, null, p.ink);
    const beside = put(ui, style(.text, 13), more, right - time - 10, mid, .right, null, p.sub);
    _ = put(ui, style(.text, 14), name, r.x + pad - 4, mid, .left, r.w - 2 * pad - time - beside - 24, p.txt);
    if (h.hit) app.goTo("noon");
    return h.hit;
}

fn today(app: *const App) clock.Day {
    return .{ .year = app.now.year, .month = app.now.month, .day = app.now.day };
}

fn days(ui: *zui.Ui, app: *App, r: Rect, top: f32, year: i32, month: u8) void {
    const p = &app.pal;
    const c = &app.calendar;
    const cell = (r.w - 16) / 7;
    var buf: [8]u8 = undefined;
    kit.elementN(ui, "days", @bitCast(@as(i64, c.month)));
    for (clock.weekdays, 0..) |d, i| _ = put(ui, style(.text, 13), d, r.x + 8 + cell * (@as(f32, @floatFromInt(i)) + 0.5), top + 11, .middle, null, p.sub);
    const here = today(app);
    for (clock.weeks(year, month), 0..) |d, i| {
        const x = r.x + 8 + cell * (@as(f32, @floatFromInt(i % 7)) + 0.5);
        const y = top + 24 + week * @as(f32, @floatFromInt(i / 7)) + week / 2;
        // They don't touch: one in use beside one under the mouse are two.
        const q: Rect = .{ .x = x - 16, .y = y - 16, .w = 32, .h = 32 };
        const h = kit.pressN(ui, "day", i, q);
        kit.elementN(ui, "day", i);
        const is = std.meta.eql(d, here);
        const picked = if (c.day) |o| std.meta.eql(o, d) else false;
        const ours = d.month == month;
        if (is) kit.plate(ui, q, if (ours) p.hot else p.on) else if (picked) kit.plate(ui, q, p.on) else if (h.over) kit.plate(ui, q, p.over);
        if (is and picked) kit.box(ui, q.inset(-2), .{ .radius = look.inner + 2, .exponent = look.exponent, .border = .{ .width = 1, .color = p.hot } });
        const ink = if (is and ours) p.hot_ink else if (!ours) p.dim else if (i % 7 >= 5 and !picked) p.sub else p.txt;
        _ = put(ui, style(if (is or picked) .bold else .text, 14), std.fmt.bufPrint(&buf, "{d}", .{d.day}) catch "", x, y, .middle, null, ink);
        if (h.hit) {
            c.day = if (picked or is and c.day == null) null else d;
            app.stir();
        }
    }
}

/// The months of a year, or some years.
fn grid(ui: *zui.Ui, app: *App, r: Rect, top: f32, year: i32, month: u8, from_year: i32) void {
    const p = &app.pal;
    const c = &app.calendar;
    const cell = [2]f32{ (r.w - 16) / 3, days_high / 4 };
    for (0..12) |i| {
        const x = r.x + 8 + cell[0] * @as(f32, @floatFromInt(i % 3));
        const y = top + cell[1] * @as(f32, @floatFromInt(i / 3));
        const q: Rect = .{ .x = x + 3, .y = y + 6, .w = cell[0] - 6, .h = cell[1] - 12 };
        const h = kit.pressN(ui, "part", i, q);
        kit.elementN(ui, "part", i);
        const its: i32 = if (c.shows == .years) from_year + @as(i32, @intCast(i)) else year;
        const is = if (c.shows == .years) its == app.now.year else its == app.now.year and i + 1 == app.now.month;
        const shown = if (c.shows == .years) its == year else i + 1 == month;
        if (is) kit.plate(ui, q, p.hot) else if (h.over) kit.plate(ui, q, p.over) else if (shown) kit.plate(ui, q, p.flat);
        var buf: [8]u8 = undefined;
        const name = if (c.shows == .years) std.fmt.bufPrint(&buf, "{d}", .{its}) catch "" else clock.months[i][0..3];
        _ = put(ui, style(if (is) .bold else .text, 14), name, q.x + q.w / 2, q.y + q.h / 2, .middle, null, if (is) p.hot_ink else p.txt);
        if (h.hit) {
            const to_month: i32 = if (c.shows == .years) month else @intCast(i + 1);
            c.month = std.math.clamp((its - app.now.year) * 12 + to_month - app.now.month, -far, far);
            c.shows = if (c.shows == .years) .months else .days;
            app.stir();
        }
    }
}

test "what the Clock app says is taken, and what can't be right is left out" {
    const t = std.testing;
    var c: Calendar = .{};
    c.heard("city\t32400\tTokyo\ncity\t-18000\tNew York\nalarm\t1798126200\t\ntimer\t1798113631\n");
    try t.expectEqual(2, c.count);
    try t.expectEqualStrings("New York", c.cities[1].name.slice());
    try t.expect(c.alarm.?.at == 1798126200 and c.alarm.?.name.slice().len == 0 and c.timer.? == 1798113631000);
    c.heard("timer\t1798113631\t250\n");
    try t.expectEqual(1798113630750, c.timer.?);
    c.heard("timer\t1798113631\t-7\n");
    try t.expectEqual(1798113631000, c.timer.?);
    // Another answer takes the place of all of the last one.
    c.heard("city\t999999999\tNowhere\ncity\t0\t\ncity\nalarm\t-5\tx\ntimer\tsoon\ncity\t0\t\xff\nweather\t1\tRain");
    try t.expect(c.count == 0 and c.alarm == null and c.timer == null);
    c.heard("paused\t240\n");
    try t.expect(c.paused.? == 240 and c.timer == null);
    c.heard("timer\t1798113631\n");
    try t.expect(c.paused == null and c.timer != null);
    c.heard("city\t0\ta\ncity\t0\tb\ncity\t0\tc\ncity\t0\td\ncity\t0\te");
    try t.expectEqual(most_cities, c.count);
}
