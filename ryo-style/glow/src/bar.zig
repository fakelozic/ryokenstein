//! The panel: workspaces and memory; in the middle the ring that opens all apps, and the apps; what the PC
//! is doing and the time at the right; and at the very edge the strip that shows the desktop. With a dock
//! it is a thin bar at the top, and the ring and the apps are down there (dock.zig).

const std = @import("std");
const zui = @import("zui");
const kit = @import("kit.zig");
const look = @import("look.zig");
const clock = @import("clock.zig");
const hold = @import("hold.zig");
const memory = @import("memory.zig");
const energy = @import("energy.zig");
const timer = @import("timer.zig");
const internet = @import("internet.zig");
const tray = @import("tray.zig");
const app_mod = @import("app.zig");
const prefs = @import("prefs.zig");
const links = @import("links.zig");
const Desk = @import("desk.zig").Desk;

const App = app_mod.App;
const Ui = zui.Ui;
const Rect = zui.draw.Rect;
const Color = zui.draw.Color;
const Track = zui.motion.Track;
const put = kit.put;
const style = kit.style;

/// Cells are so wide at least.
const cell_least = 22;

/// So much of its surface is below the bar at the top, for the shadow of the corner.
pub fn below(app: *const App) f32 {
    return if (app.docked()) 8 else 0;
}

/// How much the panel says about memory.
const Says = enum(u8) { all, short, nothing };

pub const Cell = struct {
    id: []u8,
    x: Track = .{},
    /// 0: not there. It grows and shrinks around its middle.
    size: Track = .{},
    ground: Track = .{},
    /// The line at the edge: 0 none, 1 it is open, 2 it is in use.
    line: Track = .{},
    /// How far the app is with what it loads, and how much of that is seen.
    part: Track = .{},
    loads: Track = .{},
    going: bool = false,
};

pub const Bar = struct {
    cells: std.ArrayList(Cell) = .empty,
    /// How wide a cell is now, and where the first one begins.
    cell: f32 = 40,
    first: f32 = 0,
    /// So many have room.
    fit: usize = 0,
    /// So many are kept here. What is only open comes after them, behind a line.
    pinned: usize = 0,
    /// Where that line is, and how much of it is seen.
    seam_x: Track = .{},
    seam_seen: Track = .{},
    ring: Track = .{},
    drawn: bool = false,
    /// How much of the memory is seen: it may come only when it runs low.
    says: Track = .{},
    /// How much a workspace's dot is the long one.
    dots: [prefs.most_spaces]Track = @splat(.{}),
    begun: bool = false,
    /// 1: solid. In between: on its way.
    solid: Track = .{},
    /// The app the mouse went down on, and whether it is in the hand since.
    grab: struct { id: u64 = 0, state: enum { none, pressed, lifted } = .none } = .{},
    /// Where buttons are, for the wheel, the right button and what opens at them.
    start: f32 = 0,
    memory: f32 = 0,
    clock: f32 = 0,
    sound: f32 = 0,
    net: f32 = 0,
    bell: f32 = 0,
    more: f32 = 0,
    share: f32 = 0,
    clip: f32 = 0,
    /// Where the first of the background apps begins.
    kept: f32 = 0,
    /// The wheel's turns over the sound that were too small to count.
    turned: f32 = 0,

    pub fn deinit(b: *Bar, gpa: std.mem.Allocator) void {
        for (b.cells.items) |c| gpa.free(c.id);
        b.cells.deinit(gpa);
    }

    /// The app at `x`.
    pub fn at(b: *const Bar, x: f32) ?[]const u8 {
        for (b.cells.items) |*c| {
            if (!c.going and x >= c.x.target and x < c.x.target + b.cell) return if (x < b.first + @as(f32, @floatFromInt(b.fit)) * b.cell + b.apart(b.fit)) c.id else null;
        }
        return null;
    }

    /// The middle of an app's cell.
    pub fn middleOf(b: *Bar, id: []const u8) ?f32 {
        const c = b.cellOf(id) orelse return null;
        return @as(f32, @floatCast(c.x.target)) + b.cell / 2;
    }

    /// The background app at `x`.
    pub fn trayAt(b: *const Bar, app: *const App, x: f32) ?*tray.Item {
        if (x < b.kept) return null;
        var k: usize = @intFromFloat((x - b.kept) / app.barSize().step);
        var along: tray.Along = .{ .app = app };
        while (along.next()) |i| {
            if (k == 0) return i;
            k -= 1;
        }
        return null;
    }
    /// The middle of its button, or of the arrow it is behind.
    pub fn middleOfTray(b: *const Bar, app: *const App, number: u32) f32 {
        const d = app.barSize();
        var x = b.kept + d.step / 2 - 1;
        var along: tray.Along = .{ .app = app };
        while (along.next()) |i| {
            if (i.is.number == number) return x;
            x += d.step;
        }
        return b.more;
    }

    pub fn cellOf(b: *Bar, id: []const u8) ?*Cell {
        for (b.cells.items) |*c| if (std.mem.eql(u8, c.id, id)) return c;
        return null;
    }

    /// So many cells there are, without those that go.
    pub fn count(b: *const Bar, _: *const App) usize {
        var n: usize = 0;
        for (b.cells.items) |c| n += @intFromBool(!c.going);
        return n;
    }

    /// The room for the line between what is kept and what is only open, when there are so many cells.
    pub fn apart(b: *const Bar, all: usize) f32 {
        return if (b.pinned == 0 or b.pinned >= all) 0 else seam;
    }

    /// The line's middle. Null: it isn't there.
    pub fn seamAt(b: *Bar, ui: *Ui, app: *App) ?struct { x: f32, seen: f32 } {
        const there = b.apart(b.fit) > 0;
        const x = b.first + @as(f32, @floatFromInt(b.pinned)) * b.cell + seam / 2;
        if (!b.drawn or b.seam_seen.target == 0) b.seam_x.jump(x) catch {};
        const lies = app.slideIn(ui, &b.seam_x, if (there) x else @floatCast(b.seam_x.target), 1.3);
        const seen = app.slide(ui, &b.seam_seen, if (there) 1 else 0);
        return if (seen > 0) .{ .x = lies, .seen = seen } else null;
    }

    /// The cells as they should be: what is kept on the panel, then what else is open. One that has no
    /// place any more stays where it was until it has shrunk away.
    pub fn arrange(b: *Bar, app: *App) !void {
        const gpa = app.gpa;
        var arena: std.heap.ArenaAllocator = .init(gpa);
        defer arena.deinit();
        const a = arena.allocator();
        var ids: std.ArrayList([]const u8) = .empty;
        app.shelf.look(gpa, app.env, app.choices().files);
        app.trail.keep(app.choices().files);
        for (app.pins()) |id| {
            const there = app.apps.find(id) != null or app.has(id) or app.shelf.find(id) != null or std.mem.eql(u8, id, links.coming);
            if (!app_mod.holds(ids.items, id) and there) try ids.append(a, id);
        }
        const pinned = ids.items.len;
        for (app.desk.windows.items) |*w| {
            const id = app.ownerOf(w);
            if (id.len > 0 and !app_mod.holds(ids.items, id)) try ids.append(a, id);
        }
        const old = try a.dupe(Cell, b.cells.items);
        var next: std.ArrayList(Cell) = .empty;
        errdefer next.deinit(gpa);
        try next.ensureTotalCapacity(gpa, ids.items.len + old.len);
        // The names of the new ones are only ours as long as `b` hasn't taken them.
        errdefer for (next.items) |c| if (b.cellOf(c.id) == null) gpa.free(c.id);
        for (ids.items) |id| {
            var c: Cell = if (b.cellOf(id)) |c| c.* else .{ .id = try gpa.dupe(u8, id) };
            c.going = false;
            next.appendAssumeCapacity(c);
        }
        for (old, 0..) |c, i| {
            if (app_mod.holds(ids.items, c.id)) continue;
            var gone = c;
            gone.going = true;
            next.insertAssumeCapacity(@min(i, next.items.len), gone);
        }
        b.cells.deinit(gpa);
        b.cells = next;
        b.pinned = pinned;
    }
};

/// Opens what hangs at the button, or closes it.
fn opener(ui: *Ui, app: *App, name: []const u8, r: Rect, what: app_mod.Open) kit.Press {
    // The whole height counts, up to the screen's edge.
    const p = kit.press(ui, name, .{ .x = r.x, .y = 0, .w = r.w, .h = app.high() });
    if (p.hit) app.toggle(what, r.x + r.w / 2);
    kit.element(ui, name);
    if (app.open == what) kit.plate(ui, r, app.pal.on) else if (p.over) kit.plate(ui, r, app.pal.over);
    return p;
}

pub fn view(ui: *Ui, app: *App) void {
    const b = &app.bar;
    const wide: f32 = @floatFromInt(ui.info.size[0]);
    ui.column(.{});
    defer ui.end();
    const d = app.barSize();
    const high = d.high;
    _ = ui.place(wide, high + below(app));
    defer b.begun = true;

    const fill = app.fill(.bar);
    const solid = app.slideIn(ui, &b.solid, if (fill == .solid) 1 else 0, 1.3);
    const usual = app.pal;
    defer app.pal = usual;
    kit.element(ui, "ground");
    if (fill != .clear) {
        kit.box(ui, .{ .x = 0, .y = 0, .w = wide, .h = high }, .{ .fill = usual.bar.withAlpha(usual.bar_tint + (1 - usual.bar_tint) * solid) });
        kit.level(ui, 0, if (app.low()) 0 else high - kit.thin(ui), wide, usual.hair);
    }

    // A click where nothing is closes what is open. It lies under everything else.
    if (kit.press(ui, "bare", .{ .x = 0, .y = 0, .w = wide, .h = high }).hit) app.close();

    const end = d.end + rightWidth(ui, app) + 12;
    // Right on the desktop only the signs at the right have a ground, and not while an app fills the screen.
    const boxed = fill == .clear and !app.desk.full();
    if (boxed) {
        kit.element(ui, "ground");
        corner(ui, app, @round(wide - d.end - rightWidth(ui, app) - 4), wide + round);
    }
    const at_left, const at_middle, const at_right = if (fill == .clear) if (app.low()) .{ app.bare(.bottom_left), app.bare(.bottom), app.bare(.bottom_right) } else .{ app.bare(.top_left), app.bare(.top), app.bare(.top_right) } else .{ &usual, &usual, &usual };
    // The apps lie in the dock.
    if (app.docked()) {
        var says: Says = .all;
        while (says != .nothing and leftEnd(ui, app, says) + 12 + end > wide) says = @fromBackingInt(@backingInt(says) + 1);
        app.pal = at_left.*;
        left(ui, app, says);
        app.pal = if (boxed) usual else at_right.*;
        return right(ui, app, wide);
    }

    // What is in the hand stays there, also when its cell goes.
    if (b.grab.state == .lifted) {
        pulled(ui, app, kit.handleN(ui, "app", b.grab.id, hold.nowhere));
        if (b.grab.state == .none) return ui.refresh();
    }

    b.arrange(app) catch |e| ui.fail(e);
    const count = b.count(app);
    const n: f32 = @floatFromInt(count);
    // The apps lie in the middle. When it gets tight, memory says less, then nothing; then they move out of
    // the middle, and at last get closer together.
    var says: Says = .all;
    while (says != .nothing and wide - 2 * @max(leftEnd(ui, app, says) + 12, end) < d.ring + n * d.cell + b.apart(count)) says = @fromBackingInt(@backingInt(says) + 1);
    const from = leftEnd(ui, app, says) + 12;
    app.pal = at_left.*;
    left(ui, app, says);
    app.pal = if (boxed) usual else at_right.*;
    right(ui, app, wide);
    app.pal = at_middle.*;
    const room = @max(1, wide - end - from - d.ring - b.apart(count));
    b.cell = std.math.clamp(@floor(room / @max(1, n)), cell_least, d.cell);
    // Past that, the last ones don't fit.
    b.fit = @min(count, @as(usize, @intFromFloat(room / b.cell)));
    const row = @as(f32, @floatFromInt(b.fit)) * b.cell + b.apart(b.fit);
    b.first = d.ring + @round(std.math.clamp((wide - d.ring - row) / 2, from, @max(from, wide - end - row - d.ring)));
    ring(ui, app);
    apps(ui, app);
    b.drawn = true;
}

/// The ground of the signs at the right, round only where the screen doesn't end.
fn corner(ui: *Ui, app: *App, from: f32, to: f32) void {
    const p = &app.pal;
    const line = kit.thin(ui);
    const low = app.low();
    const r: Rect = .{ .x = from, .y = if (low) line else -round, .w = to - from, .h = app.high() + round - if (low) line else 0 };
    ui.list.box(r, .{ .radius = round, .exponent = look.exponent, .fill = p.bar }, .{ .dy = if (low) 0 else 1, .blur = 5, .color = p.shade.withAlpha(p.shade.a * 0.7) }) catch |e| ui.fail(e);
    kit.box(ui, .{ .x = r.x - line, .y = r.y - line, .w = r.w + 2 * line, .h = r.h + 2 * line }, .{ .radius = round + line, .exponent = look.exponent, .border = .{ .width = line, .color = p.edge } });
}
const round = look.round;

// ── left ─────────────────────────────────────────────────────────────────────────────────────

/// A round button at the left end, with the room after it.
const first_room = 26 + 2;
/// The bar at the top begins with what turns the computer off. Without a dock the ring follows.
fn lead(app: *const App) f32 {
    if (!app.docked()) return 0;
    return 4 + first_room + @as(f32, if (app.docks()) 0 else first_room);
}
/// Without workspaces the time stands in their place, so that no corner is empty; not on the bare desktop, where the time
/// belongs to the signs.
fn timeLeft(app: *const App) bool {
    return app.docked() and !app.choices().spaces.on and app.fill(.bar) != .clear;
}
fn spacesEnd(ui: *Ui, app: *App) f32 {
    const c = app.choices().spaces;
    const from = lead(app);
    if (!c.on) {
        if (!timeLeft(app)) return @max(8, from);
        var buf: [64]u8 = undefined;
        return from + 4 + time(ui, app, &buf).w + 18 + 4;
    }
    const n: f32 = @floatFromInt(app.desk.count);
    const d = app.barSize();
    if (c.show == .dots) return from + 6 + n * d.points + long + 6;
    return from + 8 + n * d.spaces - 2 + 6 + 2;
}

const Amount = struct { big: []const u8, rest: []const u8, w: f32, part: f32 };
fn amount(ui: *Ui, app: *App, says: Says, buf: *[48]u8) Amount {
    const m = &app.memory;
    const big = std.fmt.bufPrint(buf[0..16], "{d:.1}", .{memory.gb(m.used)}) catch "";
    const rest = if (says == .short) " GB" else std.fmt.bufPrint(buf[16..], " of {d:.1} GB", .{memory.gb(m.total)}) catch "";
    const size = app.barSize().text;
    const w = kit.wide(ui, style(.medium, size), big) + kit.wide(ui, style(.text, size), rest);
    const part: f32 = switch (app.choices().panel.memory) {
        .meter => 12 * 5 - 2 + 8,
        .graph => 24 * 4 - 2 + 8,
        .number => 0,
    };
    return .{ .big = big, .rest = rest, .w = @max(w, if (says == .short) @as(f32, 36) else 6.8 * size), .part = part };
}

/// It is there always, or while it runs low and no message says so; then also as long as somebody looks at what it opens.
fn remembers(app: *const App) bool {
    return switch (app.choices().panel.memory_when) {
        .always => true,
        .never => false,
        .low => app.open == .memory or app.memory.low and !app.memory.card.speaks(app),
    };
}

fn leftEnd(ui: *Ui, app: *App, says: Says) f32 {
    if (!remembers(app) or says == .nothing) return spacesEnd(ui, app);
    var buf: [48]u8 = undefined;
    const a = amount(ui, app, says, &buf);
    return spacesEnd(ui, app) + 9 + 20 + 8 + a.part + a.w + 9;
}

/// The dot of the workspace one is on is so much longer than its place would be.
const long = 12;
/// The workspaces as dots: the one that somebody is on is long, those with windows are large, the empty ones small.
/// Going from one to the next, the long one gets short while the other grows, and nothing beside them moves.
fn dots(ui: *Ui, app: *App) void {
    const p = &app.pal;
    const d = app.barSize();
    var x: f32 = 6 + lead(app);
    var place = x;
    // On a picture nobody knows what is behind them.
    const veil: ?zui.draw.canvas.Shadow = if (app.fill(.bar) == .clear and !p.light) .{ .dy = 0, .blur = 3, .color = .hexAlpha(0x040e1a, 0.42) } else null;
    for (0..app.desk.count) |i| {
        const now = i == app.desk.now;
        const w = d.points + if (now) @as(f32, long) else 0;
        const from: f32 = if (i == 0 and lead(app) == 0) 0 else place;
        const h = kit.pressN(ui, "space", i, .{ .x = from, .y = 0, .w = place + w - from, .h = d.high });
        place += w;
        if (h.hit) {
            app.close();
            app.desk.go(@intCast(i));
        }
        const t = &app.bar.dots[i];
        if (!app.bar.begun) t.jump(if (now) 1 else 0) catch {};
        const k = app.slideIn(ui, t, if (now) 1 else 0, 1);
        kit.elementN(ui, "space", i);
        const all = d.points + long * k;
        const used = app.desk.onDesk(@intCast(i));
        const own: f32 = if (used) d.point else look.empty.size;
        const size = own + (d.points - own) * k;
        const high = own + (d.point - own) * k;
        const seen: f32 = if (h.over) 1 else if (used) 0.9 else look.empty.strength;
        ui.list.box(.{ .x = x + (all - size) / 2, .y = d.mid() - high / 2, .w = size, .h = high }, .{
            .radius = high / 2,
            .exponent = zui.draw.circle_exponent,
            .fill = p.ink.withAlpha(seen).mix(p.mark, k),
        }, veil) catch |e| ui.fail(e);
        x += all;
    }
}
/// The workspaces as numbers. An empty one is the same small dot as above: one sees where windows are without reading.
fn numbers(ui: *Ui, app: *App) void {
    const p = &app.pal;
    const d = app.barSize();
    const mid = d.mid();
    for (0..app.desk.count) |i| {
        const x = lead(app) + 8 + @as(f32, @floatFromInt(i)) * d.spaces;
        // The first one counts up to the edge of the screen.
        const from: f32 = if (i == 0 and lead(app) == 0) 0 else x - 1;
        const h = kit.pressN(ui, "space", i, .{ .x = from, .y = 0, .w = x + d.spaces - 1 - from, .h = d.high });
        if (h.hit) {
            app.close();
            app.desk.go(@intCast(i));
        }
        kit.elementN(ui, "space", i);
        const now = i == app.desk.now;
        const used = app.desk.onDesk(@intCast(i));
        if (now or h.over) kit.plate(ui, .{ .x = x, .y = mid - d.space / 2, .w = d.space, .h = d.space }, if (now) p.mark_ground else p.over);
        if (!now and !used) {
            const q = look.empty.size;
            kit.box(ui, .{ .x = x + (d.space - q) / 2, .y = mid - q / 2, .w = q, .h = q }, .{ .radius = q / 2, .exponent = zui.draw.circle_exponent, .fill = p.ink.withAlpha(if (h.over) 1 else look.empty.strength) });
            continue;
        }
        var buf: [4]u8 = undefined;
        const words = std.fmt.bufPrint(&buf, "{d}", .{i + 1}) catch unreachable;
        _ = put(ui, style(.text, d.text), words, x + d.space / 2, mid, .middle, null, if (now) p.mark else p.ink);
    }
}

/// The power button. It counts up to the edges of the screen.
fn powerButton(ui: *Ui, app: *App) void {
    const p = &app.pal;
    const d = app.barSize();
    const x = 4 + 13;
    const h = kit.press(ui, "power", .{ .x = 0, .y = 0, .w = 4 + first_room, .h = d.high });
    if (h.hit) app.toggle(.power, x);
    kit.element(ui, "power");
    const open = app.open == .power;
    if (open or h.over) kit.plate(ui, d.ground(x - 13, 26), if (open) p.on else p.over);
    kit.signBy(ui, app, .power, x, d.mid(), d.signs(), p.ink, p.ink);
}

/// The ring, where there is no dock to have it.
fn start(ui: *Ui, app: *App) void {
    const p = &app.pal;
    const d = app.barSize();
    const h = kit.press(ui, "start", .{ .x = 4 + first_room, .y = 0, .w = first_room, .h = d.high });
    app.bar.start = 4 + first_room + 13;
    if (h.hit) app.toggle(.launcher, app.bar.start);
    kit.element(ui, "start");
    const open = app.open == .launcher;
    if (open or h.over) kit.box(ui, d.ground(app.bar.start - d.button / 2, d.button), .{ .radius = d.button / 2, .exponent = zui.draw.circle_exponent, .fill = if (open) p.on else p.over });
    kit.box(ui, .{ .x = app.bar.start - d.circle / 2, .y = d.mid() - d.circle / 2, .w = d.circle, .h = d.circle }, .{ .radius = d.circle / 2, .exponent = zui.draw.circle_exponent, .border = .{ .width = 2, .color = if (open) p.sun else p.ink } });
}

fn left(ui: *Ui, app: *App, says: Says) void {
    const p = &app.pal;
    const d = app.barSize();
    const mid = d.mid();
    const c = app.choices();
    if (app.docked()) {
        powerButton(ui, app);
        if (!app.docks()) start(ui, app);
    }
    if (c.spaces.on) if (c.spaces.show == .dots) dots(ui, app) else numbers(ui, app);
    if (timeLeft(app)) timeAt(ui, app, lead(app) + 4);
    const there = remembers(app) and says != .nothing;
    if (!app.bar.begun) app.bar.says.jump(if (there) 1 else 0) catch {};
    const seen = app.slide(ui, &app.bar.says, if (there) 1 else 0);
    if (seen == 0) return;
    const first = ui.list.commands.items.len;
    defer kit.dim(ui, first, ui.list.commands.items.len, seen);
    var buf: [48]u8 = undefined;
    const a = amount(ui, app, says, &buf);
    const x = spacesEnd(ui, app);
    const w = 9 + 20 + 8 + a.part + a.w + 9;
    app.bar.memory = x + w / 2;
    _ = opener(ui, app, "memory", d.ground(x, w), .memory);
    kit.signBy(ui, app, .memory, x + 9 + 10, mid, d.signs(), p.txt, p.cool);
    const m = &app.memory;
    const ink = if (m.tight()) p.warn else p.cool;
    const from = x + 9 + 20 + 8;
    switch (c.panel.memory) {
        .meter => for (0..12) |i| {
            const r: Rect = .{ .x = from + @as(f32, @floatFromInt(i)) * 5, .y = mid - 7, .w = 3, .h = 14 };
            const full = std.math.clamp(m.part() * 12 - @as(f32, @floatFromInt(i)), 0, 1);
            if (full < 1) kit.box(ui, r, .{ .radius = 1, .fill = p.ink.withAlpha(0.22) });
            if (full > 0) kit.box(ui, .{ .x = r.x, .y = r.y, .w = r.w * full, .h = r.h }, .{ .radius = if (full == 1) 1 else 0, .fill = ink });
        },
        .graph => {
            const l = m.history[m.history.len - 24 ..];
            var low: f32 = 1;
            var top: f32 = 0;
            for (l) |v| {
                low = @min(low, v);
                top = @max(top, v);
            }
            const span = @max(0.05, top - low);
            for (l, 0..) |v, i| {
                const h = @round(4 + (v - low) / span * 12);
                kit.box(ui, .{ .x = from + @as(f32, @floatFromInt(i)) * 4, .y = mid + 9 - h, .w = 2, .h = h }, .{ .radius = 1, .fill = ink });
            }
        },
        .number => {},
    }
    const at = put(ui, style(.medium, d.text), a.big, from + a.part, mid, .left, null, p.ink);
    _ = put(ui, style(.text, d.text), a.rest, from + a.part + at, mid, .left, null, p.sub);
}

// ── right ────────────────────────────────────────────────────────────────────────────────────

/// The hours and minutes are what one looks for: they are larger than the rest, and the rest is quieter.
fn timeFace(app: *App, part: usize) zui.text.Style {
    const size = app.barSize().clock + @as(f32, if (part == 1) 1 else 0);
    return switch (app.choices().panel.clock) {
        .mono => style(if (part == 1) .mono_bold else .mono, size),
        .text => style(if (part == 1) .bold else .text, size),
    };
}

/// `from`: where its words begin. Before them is a dot when something was missed.
const Time = struct { parts: [4][]const u8, from: f32, w: f32 };
const missed_room = 14;
fn time(ui: *Ui, app: *App, buf: *[64]u8) Time {
    const c = app.choices().panel;
    const t = app.now;
    var w: std.Io.Writer = .fixed(buf);
    var out: [4][]const u8 = @splat("");
    if (c.date) w.print("{s} {d} {s} ", .{ clock.weekdays[t.weekday], t.day, clock.months[t.month - 1][0..3] }) catch {};
    out[0] = w.buffered();
    var from = w.end;
    if (c.twelve) w.print("{d:>2}:{d:0>2}", .{ if (t.hour % 12 == 0) 12 else t.hour % 12, t.minute }) catch {} else w.print("{d:0>2}:{d:0>2}", .{ t.hour, t.minute }) catch {};
    out[1] = w.buffered()[from..];
    from = w.end;
    if (c.seconds) w.print(":{d:0>2}", .{t.second}) catch {};
    out[2] = w.buffered()[from..];
    if (c.twelve) out[3] = if (t.hour < 12) " AM" else " PM";
    const from_: f32 = if (app.agenda.missed()) missed_room else 0;
    var all = from_;
    for (out, 0..) |part, i| all += kit.wide(ui, timeFace(app, i), part);
    return .{ .parts = out, .from = from_, .w = all };
}

fn rightWidth(ui: *Ui, app: *App) f32 {
    var buf: [64]u8 = undefined;
    const w = if (timeLeft(app)) 0 else 18 + time(ui, app, &buf).w;
    return w + 4 + signs(app) * app.barSize().step + timer.room(ui, app);
}
/// So many of the signs beside the clock are there. Without a microphone there is nothing to turn off.
fn signs(app: *App) f32 {
    const more = @intFromBool(app.tray.arrow(app));
    return 5 + pinRoom(app) + @as(f32, @floatFromInt(@intFromBool(app.shares.running() > 0) + @as(usize, @intFromBool(app.sound.now.many(.in) > 0)) + app.tray.count(app, true) + more));
}

/// The pin, and the apps it holds.
fn pinRoom(app: *const App) f32 {
    if (!app.desk.canPin()) return 0;
    var held: [Desk.most_pinned]*const @import("desk.zig").Window = undefined;
    return 1 + @as(f32, @floatFromInt(app.desk.pinned(&held).len));
}
/// Pressed, the pin keeps the window in use in front of the others. The apps it holds stand before it, so it stays where it
/// is when one comes; pressed, one is let go.
fn pins(ui: *Ui, app: *App, from: f32) f32 {
    if (!app.desk.canPin()) return from;
    const p = &app.pal;
    const d = app.barSize();
    var held: [Desk.most_pinned]*const @import("desk.zig").Window = undefined;
    const all = app.desk.pinned(&held);
    var at = from;
    kit.element(ui, "pinned");
    // The apps and the pin are one thing.
    if (all.len > 0) kit.plate(ui, d.ground(at, d.step * @as(f32, @floatFromInt(all.len + 1)) - 2), p.over);
    for (all) |w| {
        const r = d.place(at);
        const h = kit.pressN(ui, "pinned", w.number, .{ .x = r.x, .y = 0, .w = d.step, .h = d.high });
        kit.elementN(ui, "pinned", w.number);
        if (h.over) kit.plate(ui, r, p.on);
        const face = app.face(app.ownerOf(w), @intFromFloat(@round(d.tray * ui.info.scale.factor())));
        kit.icon(ui, app, face.icon, face.name, at + d.step / 2 - 1, d.mid(), d.tray, 1);
        if (h.hit) app.desk.pin(w.number, false);
        at += d.step;
    }
    const r = d.place(at);
    const h = kit.press(ui, "pin", .{ .x = r.x, .y = 0, .w = d.step, .h = d.high });
    const now = app.desk.active();
    kit.element(ui, "pin");
    if (h.over) kit.plate(ui, r, if (all.len > 0) p.on else p.over);
    const ink = if (now == null) p.dim else if (now.?.state.pinned) p.mark else p.txt;
    kit.signBy(ui, app, .pin, at + d.step / 2 - 1, d.mid(), d.signs(), ink, ink);
    if (h.hit) app.pinNow();
    return at + d.step;
}

/// The date and the time. Pressed, they open the calendar.
fn timeAt(ui: *Ui, app: *App, from: f32) void {
    const p = &app.pal;
    const d = app.barSize();
    var buf: [64]u8 = undefined;
    const t = time(ui, app, &buf);
    app.bar.clock = from + (t.w + 18) / 2;
    _ = opener(ui, app, "clock", d.ground(from, t.w + 18), .calendar);
    var x = from + 9 + t.from;
    if (t.from > 0) kit.circle(ui, from + 9 + 3.5, d.mid(), 3.5, p.note);
    for (t.parts, 0..) |part, i| x += put(ui, timeFace(app, i), part, x, d.mid(), .left, null, if (i == 1) p.ink else if (app.fill(.bar) == .clear) p.ink.withAlpha(0.7) else p.sub);
}

/// Something waits here: at the sign whose place begins at `x`.
fn dot(ui: *Ui, app: *App, x: f32) void {
    const d = app.barSize();
    const at = x + d.step / 2 - 1 + d.dot[0];
    const y = d.mid() + d.dot[1];
    // It is cut out of the sign, where the ground is of one colour.
    if (app.fill(.bar) != .clear or !app.desk.full()) kit.circle(ui, at, y, 5.5, app.pal.bar);
    kit.circle(ui, at, y, 3.5, app.pal.note);
}

fn right(ui: *Ui, app: *App, wide: f32) void {
    const p = &app.pal;
    const d = app.barSize();
    const mid = d.mid();
    const half = d.step / 2 - 1;
    const by = d.signs();
    var buf: [64]u8 = undefined;
    const x = wide - d.end - if (timeLeft(app)) 0 else 18 + time(ui, app, &buf).w;
    {
        const s = &app.sound;
        var at = x - 4 - signs(app) * d.step;
        timer.inBar(ui, app, at - timer.room(ui, app));
        at = pins(ui, app, at);
        // Somebody sees the screen: nothing else in the panel is as loud.
        if (app.shares.running() > 0) {
            const r = d.place(at);
            app.bar.share = at + half;
            const h = kit.press(ui, "sharing", .{ .x = r.x, .y = 0, .w = d.step, .h = d.high });
            if (h.hit) app.toggle(.sharing, app.bar.share);
            kit.element(ui, "sharing");
            kit.plate(ui, r, if (h.over or app.open == .sharing) p.sun.mix(p.ink, 0.12) else p.sun);
            kit.signAt(ui, app, .screen, at + half, mid, d.sign, p.sun_ink, p.sun_ink);
            at += d.step;
        }
        app.bar.kept = at;
        const here = [2]f32{ 0, if (app.low()) app.screen[1] - d.high else 0 };
        if (tray.follow(ui, app, "kept", .corner, here)) return ui.refresh();
        var along: tray.Along = .{ .app = app };
        while (along.next()) |i| {
            const r: Rect = d.place(at);
            const whole: Rect = .{ .x = r.x, .y = 0, .w = d.step, .h = d.high };
            // Its place is empty while it is in the hand.
            if (tray.inHand(app, i)) {
                kit.elementN(ui, "kept", i.is.number);
                kit.plate(ui, r, p.on);
                at += d.step;
                continue;
            }
            const h = kit.handleN(ui, "kept", i.is.number, whole);
            const did = tray.touched(ui, app, i, h, .corner, here, whole);
            kit.elementN(ui, "kept", i.is.number);
            if (did == .taken) return ui.refresh();
            if (h.hovered and app.held == null) kit.plate(ui, r, p.over);
            tray.draw(ui, app, i, at + half, mid, d.tray);
            if (i.is.status == .attention or app.notes.unreadOf(i.is.app) > 0) dot(ui, app, at);
            if (did == .pressed) {
                tray.press(app, i, at + half, null);
                return ui.refresh();
            }
            at += d.step;
        }
        app.bar.more = at + half;
        if (app.tray.arrow(app)) {
            _ = opener(ui, app, "more", d.place(at), .more);
            // Let go here, the one in the hand goes behind it.
            if (app.held) |*q| if (q.over == .behind and app.open != .more) kit.plate(ui, d.place(at), p.on);
            kit.signBy(ui, app, if (app.low()) .up else .down, at + half, mid, by, p.sub, p.cool);
            at += d.step;
        }
        app.bar.clip = at + half;
        _ = opener(ui, app, "clip", d.place(at), .clipboard);
        kit.signBy(ui, app, .clipboard, at + half, mid, by, p.txt, p.cool);
        at += d.step;
        if (s.now.many(.in) > 0) {
            const r: Rect = d.place(at);
            const h = kit.press(ui, "mic", .{ .x = r.x, .y = 0, .w = d.step, .h = d.high });
            const o = s.now.chosen(.in);
            const off = o == null or o.?.muted;
            kit.element(ui, "mic");
            if (h.over) kit.plate(ui, r, p.over);
            kit.signBy(ui, app, if (off) .mic_off else .mic, at + half, mid, by, if (off) p.dim else p.txt, p.cool);
            if (h.hit) app.muteMic(false);
            at += d.step;
        }
        app.bar.sound = at + half;
        _ = opener(ui, app, "sound", d.place(at), .sound);
        s.draw(ui, app, at + half, mid, d.sign, p.txt, p.dim);
        at += d.step;
        _ = opener(ui, app, "net", d.place(at), .internet);
        app.bar.net = at;
        const way = internet.sign(&app.internet);
        kit.signBy(ui, app, way, at + half, mid, by, if (way == .net_off) p.dim else p.txt, p.cool);
        at += d.step;
        _ = opener(ui, app, "energy", d.place(at), .energy);
        kit.signBy(ui, app, energy.sign(app), at + half, mid, by, p.txt, p.cool);
        at += d.step;
        app.bar.bell = at + half;
        _ = opener(ui, app, "bell", d.place(at), .bell);
        const quiet = app.notes.hushed(app);
        kit.signBy(ui, app, if (quiet) .bell_off else .bell, at + half, mid, by, if (quiet) p.dim else p.txt, p.cool);
        if (app.notes.any()) dot(ui, app, at);
    }
    if (!timeLeft(app)) timeAt(ui, app, x);

    const strip: Rect = .{ .x = wide - d.strip, .y = 0, .w = d.strip, .h = d.high };
    const h = kit.press(ui, "desktop", strip);
    if (h.hit) {
        app.close();
        app.desk.showDesktop(!app.desk.bare);
    }
    kit.element(ui, "desktop");
    if (h.over) kit.box(ui, strip, .{ .fill = p.on });
    if (app.fill(.bar) != .clear) kit.box(ui, .{ .x = strip.x, .y = 0, .w = kit.thin(ui), .h = d.high }, .{ .fill = p.hair });
}

// ── the apps ─────────────────────────────────────────────────────────────────────────────────

/// The ring opens all apps. It moves with them when one comes or goes.
fn ring(ui: *Ui, app: *App) void {
    const b = &app.bar;
    const p = &app.pal;
    const d = app.barSize();
    const size = d.circle;
    const to = b.first - d.ring;
    if (!b.drawn) b.ring.jump(to) catch {};
    const x = app.slideIn(ui, &b.ring, to, 1.3);
    b.start = to + d.ring / 2;
    const h = kit.press(ui, "start", .{ .x = x, .y = 0, .w = d.ring, .h = d.high });
    if (h.hit) app.toggle(.launcher, b.start);
    kit.element(ui, "start");
    const open = app.open == .launcher;
    // Round as the ring itself.
    if (open or h.over) kit.box(ui, d.ground(x + (d.ring - d.button) / 2, d.button), .{ .radius = d.button / 2, .exponent = zui.draw.circle_exponent, .fill = if (open) p.on else p.over });
    kit.box(ui, .{ .x = x + (d.ring - size) / 2, .y = d.mid() - size / 2, .w = size, .h = size }, .{ .radius = size / 2, .exponent = zui.draw.circle_exponent, .border = .{ .width = 2, .color = if (open) p.sun else p.ink } });
}

/// The room for the line between what is kept and what is only open.
const seam = 12;

/// Goes over the cells: each slides to its place, and one that went is taken out.
pub const Walk = struct {
    x: f32,
    i: usize = 0,
    place: usize = 0,
    /// Beyond the line between what is kept and what is only open.
    past: bool = false,

    /// Where it is now, and how much of it is there.
    pub const Step = struct { cell: *Cell, at: f32, size: f32 };

    pub fn next(w: *Walk, ui: *Ui, app: *App) ?Step {
        const b = &app.bar;
        while (w.i < b.cells.items.len) {
            const c = &b.cells.items[w.i];
            if (!c.going and !w.past and w.place == b.pinned) {
                w.x += b.apart(b.fit);
                w.past = true;
            }
            if (!b.drawn) c.size.jump(1) catch {};
            // A new one grows where it belongs; the others make room.
            if (!b.drawn or (c.size.target == 0 and !c.going)) c.x.jump(w.x) catch {};
            const size = app.slide(ui, &c.size, if (c.going) 0 else 1);
            const at = app.slideIn(ui, &c.x, if (c.going) @floatCast(c.x.target) else w.x, 1.3);
            if (c.going and size == 0) {
                app.gpa.free(c.id);
                _ = b.cells.orderedRemove(w.i);
                continue;
            }
            w.i += 1;
            if (!c.going) {
                w.x += b.cell;
                w.place += 1;
                if (w.place > b.fit) continue;
            }
            return .{ .cell = c, .at = at, .size = size };
        }
        return null;
    }
};

/// This one is in somebody's hand, so its place is empty.
pub fn inHand(app: *const App, id: []const u8) bool {
    return if (app.held) |*q| std.mem.eql(u8, q.id.slice(), id) and (q.over == .panel or q.from == .panel) else false;
}

/// How many messages wait, up to `right`.
pub fn badge(ui: *Ui, app: *App, unread: usize, right_end: f32, y: f32, h: f32, size: f32) void {
    var buf: [4]u8 = undefined;
    const words = std.fmt.bufPrint(&buf, "{d}", .{@min(99, unread)}) catch "";
    const face = style(.bold, size);
    const w = @max(h, @ceil(kit.wide(ui, face, words)) + h / 2);
    const r: Rect = .{ .x = kit.onPixel(ui, right_end - w), .y = kit.onPixel(ui, y), .w = w, .h = h };
    kit.box(ui, r, .{ .radius = h / 2, .exponent = zui.draw.circle_exponent, .fill = app.pal.note });
    _ = put(ui, face, words, r.x + w / 2, r.y + h / 2, .middle, null, app.pal.note_ink);
}

/// The workspaces with a pin on them, in a small circle, at the upper left of an icon: the app is on every workspace. The menu has the same one.
pub fn allOver(ui: *Ui, app: *App, x: f32, y: f32) void {
    const p = &app.own;
    const r: Rect = .{ .x = kit.onPixel(ui, x), .y = kit.onPixel(ui, y), .w = 20, .h = 20 };
    kit.box(ui, r, .{ .radius = 10, .exponent = zui.draw.circle_exponent, .fill = p.pop, .border = .{ .width = 1, .color = p.edge } });
    kit.signBy(ui, app, .all_spaces, r.x + 10, r.y + 10, 0.875, p.sub, p.cool);
}

/// The line of an app that is open (1), or in use (2).
pub fn mark(ui: *Ui, app: *App, middle: f32, y: f32, line: f32, size: f32) void {
    const w = if (line > 1) 10 * line else 10;
    const color = app.pal.seat.mix(app.pal.sun, std.math.clamp(line - 1, 0, 1));
    kit.box(ui, .{ .x = middle - w / 2, .y = y, .w = w, .h = 2 }, .{ .fill = color.withAlpha(color.a * @min(1, line) * size) });
}

fn apps(ui: *Ui, app: *App) void {
    const b = &app.bar;
    const p = &app.pal;
    const d = app.barSize();
    const high = d.high;
    const active: []const u8 = if (app.desk.active()) |w| app.ownerOf(w) else "";
    const icon: f32 = @floatFromInt(@min(app.choices().panel.icons, @as(u8, @intFromFloat(@min(b.cell - 2, high - 8)))));
    var walk: Walk = .{ .x = b.first };
    while (walk.next(ui, app)) |q| {
        const c = q.cell;
        const key = kit.hash(c.id);
        const whole: Rect = .{ .x = q.at, .y = 0, .w = b.cell, .h = high };
        var over = false;
        if (b.grab.state != .lifted or b.grab.id != key) {
            const h = kit.handleN(ui, "app", key, whole);
            if (touched(ui, app, h, key, c.id, whole)) return ui.refresh();
            over = h.hovered and app.held == null and !c.going;
        }
        const mine = inHand(app, c.id);
        const open = app.has(c.id);
        const now = open and std.mem.eql(u8, c.id, active);
        const lit: f32 = if (mine or now) 1 else if (over) p.over.a / p.on.a else 0;
        const ground = app.slide(ui, &c.ground, lit);
        const line = app.slide(ui, &c.line, if (mine or !open) 0 else if (now) 2 else 1);

        kit.elementN(ui, "app", key);
        const middle = q.at + b.cell / 2;
        if (ground > 0) {
            const w = (b.cell - 4) * q.size;
            kit.plate(ui, .{ .x = middle - w / 2, .y = (high - d.button) / 2, .w = w, .h = d.button }, p.on.withAlpha(p.on.a * ground * q.size));
        }
        if (!mine) {
            const face = app.face(c.id, @intFromFloat(@round(icon * ui.info.scale.factor())));
            kit.icon(ui, app, face.icon, face.name, middle, high / 2, icon, q.size);
        }
        const unread = if (mine) 0 else app.notes.unreadOf(c.id);
        if (unread > 0 and q.size == 1) badge(ui, app, unread, q.at + b.cell, (high - d.button) / 2 - 1, 16, 11);
        if (!mine and q.size == 1 and app.everywhere(c.id)) allOver(ui, app, middle - icon / 2 - 6, (high - icon) / 2 - 5);
        if (line > 0) mark(ui, app, middle, if (app.low()) high - 2 else 0, line, q.size);
    }
    if (b.seamAt(ui, app)) |q| kit.upright(ui, q.x, (high - icon) / 2 + 1, icon - 2, p.hair.fade(q.seen));
}

/// What the mouse did with an app's cell. True: the cells are others now.
pub fn touched(ui: *Ui, app: *App, h: zui.ui.drag.Handle, key: u64, id: []const u8, whole: Rect) bool {
    const b = &app.bar;
    while (ui.dragged(h)) |d| switch (d.phase) {
        .grab => b.grab = .{ .id = key, .state = .pressed },
        .move => if (b.grab.state == .pressed and std.math.hypot(d.dx, d.dy) >= hold.enough and (app.apps.find(id) != null or app.shelf.find(id) != null)) {
            const on = onScreen(app, d.x, d.y);
            app.close();
            // A file can be let go over any app, so the desktop carries it.
            if (links.is(id)) {
                app.pulled = .of(id);
                b.grab.state = .none;
                return true;
            }
            app.lift(id, .panel, on[0], on[1]);
            b.grab.state = .lifted;
            hold.move(app, on);
            pulled(ui, app, h);
            return true;
        },
        .release => {
            b.grab.state = .none;
            if (!whole.contains(d.x, d.y)) continue;
            const name: app_mod.Name = .of(id);
            app.close();
            app.use(name.slice());
            return true;
        },
        .cancel => b.grab.state = .none,
    };
    return false;
}

/// What the mouse does with the one in the hand.
pub fn pulled(ui: *Ui, app: *App, h: zui.ui.drag.Handle) void {
    while (ui.dragged(h)) |d| switch (d.phase) {
        .grab => {},
        .move => hold.move(app, onScreen(app, d.x, d.y)),
        .release, .cancel => {
            app.bar.grab.state = .none;
            app.letGo(d.phase == .release);
        },
    };
}

/// A place on the panel, or on the dock if the apps are there, on the screen.
fn onScreen(app: *const App, x: f32, y: f32) [2]f32 {
    if (app.docked()) return app.dock.onScreen(app, x, y);
    return .{ x, y + if (app.low()) app.screen[1] - app.high() else 0 };
}

test "memory that runs out while the cells are put in order loses nothing and leaves the old ones" {
    const t = std.testing;
    var app: App = try .init(t.allocator, .{ .block = &.{null} });
    defer app.deinit();
    const b = &app.bar;
    const names = [_][]const u8{ "one", "two", "three" };
    for (names, 1..) |n, i| {
        const its = try t.allocator.dupe(u8, n);
        errdefer t.allocator.free(its);
        const title = try t.allocator.dupe(u8, n);
        errdefer t.allocator.free(title);
        try app.desk.windows.append(t.allocator, .{ .number = @intCast(i), .desk = 0, .state = .{}, .app = its, .title = title, .used = i });
        if (i == 1) try b.arrange(&app);
    }
    const before = b.cells.items.len;
    var fail: usize = 0;
    while (true) : (fail += 1) {
        var failing: t.FailingAllocator = .init(t.allocator, .{ .fail_index = fail });
        app.gpa = failing.allocator();
        defer app.gpa = t.allocator;
        // What is lost is told by the test's own allocator.
        b.arrange(&app) catch {
            try t.expectEqual(before, b.cells.items.len);
            continue;
        };
        break;
    }
    try t.expect(fail > 2);
    for (names) |n| try t.expect(b.cellOf(n) != null);
}
