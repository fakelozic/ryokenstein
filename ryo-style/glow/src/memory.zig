//! Memory: how much is in use, and what opens from the panel to say more about it.

const std = @import("std");
const zui = @import("zui");
const kit = @import("kit.zig");
const look = @import("look.zig");
const light = @import("light.zig");
const App = @import("app.zig").App;
const Name = @import("app.zig").Name;
const Ui = zui.Ui;
const Rect = zui.draw.Rect;
const put = kit.put;
const style = kit.style;

pub const steps = 60;

pub fn gb(bytes: u64) f32 {
    return @floatCast(@as(f64, @floatFromInt(bytes)) / (1024 * 1024 * 1024));
}

pub const Top = struct {
    /// The app's id, or a program's name.
    id: Name = .{},
    bytes: u64 = 0,
};

/// What takes longer to find out, and only while somebody looks. NaN: this PC doesn't say.
pub const More = struct {
    tops: [5]Top = @splat(.{}),
    count: usize = 0,
    processor: f32 = nan,
    processor_heat: f32 = nan,
    card: f32 = nan,
    card_heat: f32 = nan,

    const nan = std.math.nan(f32);

    /// How many rows there are. While the apps are still being counted there is room for all: the window must not grow under
    /// the eyes of who opened it.
    fn rows(m: *const More) f32 {
        return @floatFromInt(if (m.count == 0) m.tops.len else m.count);
    }
};

pub const Memory = struct {
    total: u64 = 0,
    used: u64 = 0,
    /// Files kept ready in what is left. They go when an app needs the room.
    ready: u64 = 0,
    /// The part in use, once a second, the newest last.
    history: [steps]f32 = @splat(0),
    began: bool = false,
    more: More = .{},
    /// It runs low, as the panel says it: from 80 % on, and until there is room again, so the sign doesn't come and go.
    low: bool = false,
    card: Card = .{},
    light: light.Painter = .{},

    pub fn deinit(m: *Memory, gpa: std.mem.Allocator) void {
        m.light.deinit(gpa);
    }

    pub fn opened(m: *Memory) void {
        m.more = .{};
    }

    pub fn part(m: *const Memory) f32 {
        return if (m.total == 0) 0 else @as(f32, @floatFromInt(m.used)) / @as(f32, @floatFromInt(m.total));
    }
    /// It gets tight: an app may have to go soon.
    pub fn tight(m: *const Memory) bool {
        return m.part() >= 0.85;
    }

    /// A second went by. `text`: /proc/meminfo.
    pub fn second(m: *Memory, text: []const u8) void {
        const total = field(text, "MemTotal:");
        const free = field(text, "MemFree:");
        const can = field(text, "MemAvailable:");
        if (total == 0) return;
        m.total = total;
        m.used = total -| can;
        m.ready = can -| free;
        m.low = m.part() >= if (m.low) @as(f32, 0.75) else 0.8;
        if (!m.began) @memset(&m.history, m.part());
        m.began = true;
        std.mem.copyForwards(f32, m.history[0 .. steps - 1], m.history[1..]);
        m.history[steps - 1] = m.part();
    }
};

/// One message when memory runs low. It doesn't leave by itself: it goes when there is room again. Put away by hand it
/// doesn't come back for the same shortage; then the small sign in the panel takes its place. Never both.
pub const Card = struct {
    /// Its number among the messages. 0: it isn't there.
    id: u32 = 0,
    /// This shortage was told.
    told: bool = false,
    /// The app that uses the most, and when we heard of it. 0: not yet.
    top: Top = .{},
    heard: u64 = 0,
    /// What it says now.
    percent: u32 = 0,

    /// The app is looked for again after this long. To look costs a little, and that is what runs low.
    const again = 30 * std.time.ns_per_s;

    /// Whether it says it, or will in a moment, so the panel needn't.
    pub fn speaks(c: *const Card, app: *const App) bool {
        return c.id != 0 or c.may(app);
    }
    /// Nothing comes over a film, or while somebody wants no messages. It comes afterwards, if there still is no room.
    fn may(c: *const Card, app: *const App) bool {
        return !c.told and app.memory.low and app.choices().panel.memory_when != .never and !app.notes.hushed(app) and !app.desk.covered() and !app.away;
    }
    /// It has to know which app uses the most.
    pub fn asks(c: *const Card, app: *const App) bool {
        return c.speaks(app) and (c.heard == 0 or app.time -| c.heard > again);
    }

    /// `news`: the apps were counted just now.
    pub fn step(c: *Card, app: *App, news: bool) void {
        const m = &app.memory;
        const there = if (c.id != 0) app.notes.find(c.id) else null;
        if (!m.low or app.choices().panel.memory_when == .never) {
            if (c.id == 0 and !c.told) return;
            c.* = .{};
            if (there) |n| app.notes.remove(app, n, .expired);
            return app.stir();
        }
        if (c.id != 0 and there == null) {
            c.id = 0;
            app.stir();
        }
        if (c.id == 0 and !c.may(app)) return;
        var other = c.id == 0;
        if (news) {
            c.heard = @max(1, app.time);
            const top: Top = for (m.more.tops[0..m.more.count]) |t| {
                // The desktop itself nobody can close.
                if (!std.mem.eql(u8, t.id.slice(), "RyOS")) break t;
            } else .{};
            if (!std.mem.eql(u8, top.id.slice(), c.top.id.slice()) or @abs(gb(top.bytes) - gb(c.top.bytes)) >= 0.1) {
                c.top = top;
                other = true;
            }
        }
        if (c.heard == 0) return;
        // Not every single step: a number that flickers is one more thing to watch.
        const percent: u32 = @intFromFloat(@round(m.part() * 100));
        if (!other and @max(percent, c.percent) - @min(percent, c.percent) < 2) return;
        c.percent = percent;
        c.say(app) catch {};
    }

    fn say(c: *Card, app: *App) !void {
        var b: [2][400]u8 = undefined;
        const id = c.top.id.slice();
        const name = if (app.apps.find(id)) |a| a.name else id;
        const n = try app.notes.ours(app, "System", .memory, try std.fmt.bufPrint(&b[0], "Memory is {d}% full", .{c.percent}), if (id.len == 0) "" else try std.fmt.bufPrint(&b[1], "{s} uses the most, {d:.1} of {d} GB.", .{ name, gb(c.top.bytes), @ceil(gb(app.memory.total)) }));
        errdefer n.destroy(app.gpa);
        const a = n.arena.allocator();
        const all: []const Action = &.{.{ .key = "all", .label = "See all apps" }};
        n.actions = if (id.len > 0 and app.has(id)) try std.mem.concat(a, Action, &.{ &.{.{ .key = "close", .label = try std.fmt.allocPrint(a, "Close {s}", .{name}) }}, all }) else all;
        n.kind = .memory;
        if (c.id != 0) n.id = c.id;
        n.urgency = .critical;
        n.transient = true;
        n.silent = true;
        // Only the first one shows itself; what comes after takes its place.
        n.progress = true;
        n.on_lock = .nothing;
        c.id = n.id;
        c.told = true;
        app.notes.take(app, n);
    }

    /// One of its buttons, or null: a click on it.
    pub fn press(c: *Card, app: *App, button: ?[]const u8) void {
        if (button == null or !std.mem.eql(u8, button.?, "close")) return app.goTo("watchtower");
        const id = c.top.id;
        for (app.desk.windows.items) |*w| if (std.mem.eql(u8, app.ownerOf(w), id.slice())) app.desk.close(w.number);
        app.note("close", id.slice());
        if (app.notes.find(c.id)) |n| app.notes.remove(app, n, .dismissed);
    }
};
const Action = @import("notify.zig").Action;

fn field(text: []const u8, name: []const u8) u64 {
    const at = std.mem.find(u8, text, name) orelse return 0;
    var w = std.mem.tokenizeAny(u8, text[at + name.len ..], " \t\n");
    return (std.fmt.parseInt(u64, w.next() orelse return 0, 10) catch 0) * 1024;
}

const wide = 310;
const in = 14;
const row_high = 31;
pub fn sizeOf(app: *const App) [2]f32 {
    return .{ wide, 116 + 5 + 30 + 28 + app.memory.more.rows() * row_high + 6 + 60 + 5 + 30 + 2 };
}

pub fn view(ui: *Ui, app: *App, r: Rect) void {
    const m = &app.memory;
    const p = &app.pal;
    var buf: [48]u8 = undefined;
    kit.element(ui, "sum");
    const top = r.y + 24;
    var x = r.x + in;
    x += put(ui, style(.big, 20), print(&buf, "{d:.1} GB", .{gb(m.used)}), x, top, .left, null, p.ink) + 7;
    _ = put(ui, style(.text, 13), print(&buf, "of {d:.1} GB RAM in use", .{gb(m.total)}), x, top + 2, .left, null, p.sub);
    _ = put(ui, style(.text, 13), print(&buf, "{d:.0}%", .{m.part() * 100}), r.right() - in, top + 2, .right, null, if (m.tight()) p.warn else p.ink);

    var y = r.y + 39;
    // Small changes are to be seen, so it begins at half of the lowest and ends not far above the highest.
    const low = std.mem.min(f32, &m.history) / 2;
    const span = @max(0.36, (std.mem.max(f32, &m.history) - low) / 0.85);
    var all: [steps]f32 = undefined;
    for (&all, m.history) |*a, v| a.* = 0.1 + (v - low) / span;
    light.draw(ui, app, &m.light, "light", .{ .x = r.x, .y = y, .w = r.w, .h = 72 }, &all, .{ .base = 16, .top = 14, .side = 16 });
    y += 72 + 5;

    kit.element(ui, "parts");
    const room = r.w - 2 * in - 4;
    const total: f32 = @floatFromInt(@max(1, m.total));
    const parts = [_]f32{ @floatFromInt(m.used), @floatFromInt(m.ready), @floatFromInt(m.total -| m.used -| m.ready) };
    const inks = [_]zui.draw.Color{ if (m.tight()) p.warn else p.cool, p.dim.withAlpha(0.6), p.track };
    x = r.x + in;
    for (parts, inks) |v, ink| {
        const w = room * v / total;
        kit.box(ui, .{ .x = x, .y = y, .w = w, .h = 5 }, .{ .radius = 2, .fill = ink });
        x += w + 2;
    }
    y += 5 + 8;
    x = r.x + in;
    for ([_][]const u8{ "Apps", "Kept ready", "Free" }, parts, inks) |words, v, ink| {
        kit.box(ui, .{ .x = x, .y = y + 6, .w = 7, .h = 7 }, .{ .radius = 2, .fill = ink });
        x += 13;
        x += put(ui, style(.text, 12), words, x, y + 9.5, .left, null, p.sub) + 4;
        x += put(ui, style(.medium, 12), print(&buf, "{d:.1}", .{gb(@intFromFloat(v))}), x, y + 9.5, .left, null, p.ink) + 13;
    }
    y += 18 + 4;

    kit.element(ui, "most");
    _ = put(ui, style(.medium, 12), "Apps that use the most", r.x + in, y + 17, .left, null, p.sub);
    y += 28;
    if (m.more.count == 0) y += m.more.rows() * row_high;
    for (m.more.tops[0..m.more.count]) |*t| {
        const id = t.id.slice();
        const row: Rect = .{ .x = r.x + 5, .y = y, .w = r.w - 10, .h = 30 };
        const h = kit.row(ui, app, "top", kit.hash(id), row);
        const known = app.apps.owner(id);
        const middle = y + 15;
        kit.icon(ui, app, if (known) |a| a.icon else id, if (known) |a| a.name else id, row.x + 12 + 9, middle, 18, 1);
        const w = put(ui, style(.text, 13), if (t.bytes >= 100 << 20) print(&buf, "{d:.1} GB", .{gb(t.bytes)}) else print(&buf, "{d} MB", .{t.bytes >> 20}), row.right() - 12, middle, .right, null, p.sub);
        _ = put(ui, style(.text, 13), if (known) |a| a.name else id, row.x + 40, middle, .left, row.w - 40 - 12 - w - 11, if (h.over) p.ink else p.txt);
        if (h.hit) if (known) |a| return app.goTo(a.id);
        y += row_high;
    }

    y += 6;
    kit.element(ui, "pair");
    kit.level(ui, r.x, y, r.w, p.hair);
    const half = r.w / 2;
    const v = &m.more;
    const pair = [_]struct { []const u8, f32, f32 }{ .{ "Processor", v.processor, v.processor_heat }, .{ "Graphics card", v.card, v.card_heat } };
    for (pair, 0..) |one, i| {
        const a = r.x + half * @as(f32, @floatFromInt(i));
        _ = put(ui, style(.text, 13), one[0], a + in, y + 9 + 9, .left, null, p.sub);
        _ = put(ui, style(.medium, 13), if (std.math.isNan(one[1])) "\u{2013}" else print(&buf, "{d:.0}%", .{one[1]}), a + half - in, y + 9 + 9, .right, null, p.ink);
        _ = put(ui, style(.text, 13), "Warmth", a + in, y + 9 + 19 + 9, .left, null, p.sub);
        _ = put(ui, style(.medium, 13), if (std.math.isNan(one[2])) "\u{2013}" else print(&buf, "{d:.0}\u{b0}", .{one[2]}), a + half - in, y + 9 + 19 + 9, .right, null, p.ink);
    }
    kit.box(ui, .{ .x = r.x + half, .y = y, .w = kit.thin(ui), .h = 56 }, .{ .fill = p.hair });
    y += 60;
    kit.level(ui, r.x, y, r.w, p.hair);
    y += 5;
    const row: Rect = .{ .x = r.x + 5, .y = y, .w = r.w - 10, .h = 30 };
    const h = kit.row(ui, app, "monitor", 0, row);
    const known = app.apps.find("watchtower");
    kit.icon(ui, app, if (known) |a| a.icon else "", "S", row.x + 21, y + 15, 18, 1);
    _ = put(ui, style(.text, 13), "Open System Monitor", row.x + 40, y + 15, .left, null, if (h.over) p.ink else p.txt);
    if (h.hit) app.goTo("watchtower");
}

fn print(buf: []u8, comptime words: []const u8, args: anytype) []const u8 {
    return std.fmt.bufPrint(buf, words, args) catch "";
}

test "what /proc/meminfo says" {
    const t = std.testing;
    var m: Memory = .{};
    m.second("MemTotal:       16000000 kB\nMemFree:         2000000 kB\nMemAvailable:    6000000 kB\nBuffers: 1 kB\n");
    try t.expectEqual(10_000_000 * 1024, m.used);
    try t.expectEqual(4_000_000 * 1024, m.ready);
    try t.expectApproxEqAbs(0.625, m.history[0], 1e-6);
    m.second("MemTotal: 16000000 kB\nMemFree: 9 kB\nMemAvailable: 1600000 kB\n");
    try t.expect(m.tight() and m.history[steps - 1] > 0.89 and m.history[0] < 0.63);
    m.second("nothing of use");
    try t.expect(m.tight());
}

test "low comes at 80 %, and stays until there is room again" {
    const t = std.testing;
    var m: Memory = .{};
    for ([_]struct { u8, bool }{ .{ 79, false }, .{ 81, true }, .{ 78, true }, .{ 76, true }, .{ 74, false }, .{ 78, false }, .{ 80, true } }) |q| {
        var buf: [96]u8 = undefined;
        m.second(std.fmt.bufPrint(&buf, "MemTotal: 1000000 kB\nMemFree: 9 kB\nMemAvailable: {d} kB\n", .{(100 - @as(u32, q[0])) * 10000 - 1}) catch unreachable);
        try t.expectEqual(q[1], m.low);
    }
}
