//! Settings, drawn: the title bar, the list at the left, the page, and what opens over it.

const std = @import("std");
const zui = @import("zui");
const look = @import("../look.zig");
const prefs = @import("../prefs.zig");
const kit = @import("../kit.zig");
const question = @import("../question.zig");
const pal = @import("pal.zig");
const pages = @import("pages.zig");
const parts = @import("parts.zig");
const state = @import("state.zig");
const walls = @import("walls");
const pictures = @import("pictures.zig");
const clock = @import("../clock.zig");
const sky = @import("../lock/sky.zig");
const people = @import("../face.zig");
const lock = @import("../lock/places.zig");
const pointer = @import("pointer");
const Time = @import("../lock/time.zig").Time;
const screens = @import("screens.zig");
const book = @import("book.zig");
const Settings = state.Settings;
const Id = state.Id;
const View = parts.View;
const Row = pages.Row;
const Group = pages.Group;
const faces = parts.faces;

const draw = zui.draw;
const Ui = zui.Ui;
const Rect = draw.Rect;
const Color = draw.Color;
const second = std.time.ns_per_s;

/// The window as it opens, and how small it can be made: as low as a screen 540 high has room for, between the panel
/// and the dock. It never gets wider than it opens. All pages of the list are in sight then, so its height comes from them.
pub const start_size = [2]u32{ 1080, 20 * (std.math.divCeil(u32, list_high, 20) catch unreachable) };
pub const min_size = [2]u32{ 600, 420 };
/// Narrower than this only the signs of the list are left.
const narrow = 760;
/// How wide the list is then.
const strip_wide = 56;
/// How far the page goes down while the search box lies over it.
const search_room = 43;

pub const head = pal.head;
const nav_step = 38;
/// The list lies between the search box and the window's edge, with this much free above and below its pages.
const nav_from = head + 52;
const nav_end = 6;
const nav_room = 4;
/// Before a line, the line, and after it.
const nav_line = 13;
/// As high as the window has to be for every page of the list.
const list_high = blk: {
    var high: u32 = nav_from + nav_end + 2 * nav_room;
    for (pages.list) |q| high += nav_step + if (q.line) nav_line else 0;
    break :blk high;
};

pub fn build(ui: *Ui, s: *Settings) void {
    s.stops.clearRetainingCapacity();
    s.pictures.turn();
    s.over_words = false;
    s.clocked = false;
    const w: f32 = @floatFromInt(ui.info.size[0]);
    const h: f32 = @floatFromInt(ui.info.size[1]);
    s.size = .{ w, h };
    s.app.scale = ui.info.scale.factor();
    // It isn't drawn until the window is large enough, and would be made a second time.
    if (s.viewer) |*n| _ = s.pictures.screenful(n.slice());
    const small = w <= narrow and s.window == .settings;
    if (!s.rail.ready) {
        s.rail.ready = true;
        s.rail.wide.jump(if (small) strip_wide else pal.rail) catch {};
        s.rail.words.jump(if (small) 0 else 1) catch {};
    }
    // It closes in one movement, and its signs stay where they are.
    const rail = s.app.slideIn(ui, &s.rail.wide, if (small) strip_wide else pal.rail, 2);
    const words = s.app.slideIn(ui, &s.rail.words, if (small) 0 else 1, 1.25);
    const over = small and s.dialog == null and (s.focused(.{ .what = .search }) or s.field.text().len > 0);
    const search = s.app.slideIn(ui, &s.rail.search, if (over) 1 else 0, 1.5);
    // Where a window program makes it wider all the same, the page stays as wide as is best, in the middle.
    const more = @floor(@max(0, w - start_size[0]) / 2);
    var v: View = .{
        .ui = ui,
        .s = s,
        .app = &s.app,
        .p = &s.app.pal,
        .t = &s.tint,
        .w = w,
        .h = h,
        .rail = rail,
        .left = more + rail + @round(std.math.clamp(w * 0.05 - 12, 18, 38)),
        // The bar of a long page has room of its own, also in a narrow window.
        .right = w - more - 5 - @round(std.math.clamp(w * 0.05 - 16, 21, 34)),
        .words = words,
        .search = search,
    };
    if (s.viewing()) |name| {
        viewer(&v, name.slice());
    } else if (s.window == .walls) {
        book.build(&v);
    } else {
        ground(&v);
        header(&v);
        list(&v);
        page(&v);
        if (s.menu != null) menu(&v);
        snack(&v);
    }
    if (s.dialog != null) dialog(&v);
    edge(&v);
    // What a key was meant for isn't there any more.
    s.act = null;
    // Whatever else was pressed has the keys now, or nothing has: a name that was typed is as with Enter.
    if (s.editing) |id| if (!s.focused(id)) {
        s.leaveField();
        ui.refresh();
    };
    if (v.todo) |t| {
        finish(s, t);
        ui.refresh();
    }
}

/// Does what was done while the picture was made.
fn finish(s: *Settings, t: parts.Todo) void {
    switch (t) {
        .set => |q| {
            if (s.menu) |*m| if (m.id.eql(q.id)) {
                s.menu = null;
            };
            s.set(q.id, q.v);
            s.stir();
        },
        .slid => |q| s.slid(q.id, q.v, q.let),
        .nudged => |q| s.nudged(q.id, q.v),
        .go => |p| {
            // With the keys one goes on through the list.
            const on = s.focus;
            s.go(p);
            if (on) |id| if (id.what == .nav) {
                s.focus = id;
            };
        },
        .travel => |by| s.travel(by),
        .hit => |i| s.hit(i),
        .menu => |id| if (id) |i| s.openMenu(i) else {
            s.menu = null;
            s.stir();
        },
        .answer => |yes| s.answer(yes),
        .enter => |id| {
            if (id.what == .search) {
                s.leaveField();
                s.take(id);
                s.stir();
            } else {
                s.take(id);
                s.enterField(id);
            }
        },
        .look => |by| s.lookOn(by),
        .shelf => |to| s.shelve(to),
    }
}

// ── the window ───────────────────────────────────────────────────────────────────────────────

fn ground(v: *View) void {
    kit.element(v.ui, "ground");
    const t = v.t;
    const all: Rect = .{ .x = 0, .y = 0, .w = v.w, .h = v.h };
    kit.box(v.ui, all, .{ .fill = t.page });
    kit.box(v.ui, .{ .x = 0, .y = 0, .w = v.rail, .h = v.h }, .{ .fill = t.sidebar });
    // Where the one ends and the other begins, softly.
    const r: Rect = if (v.p.light) .{ .x = v.rail - 16, .y = 0, .w = 16, .h = v.h } else .{ .x = v.rail, .y = 0, .w = 18, .h = v.h };
    const none = t.shade.withAlpha(0);
    v.ui.list.gradient(if (v.p.light) shade(r, none, t.shade, 0, 1) else shade(r, t.shade, none, 0, 1)) catch |e| v.ui.fail(e);
}
fn shade(r: Rect, a: Color, b: Color, from: f32, to: f32) draw.Gradient {
    var g: draw.Gradient = .{ .rect = r, .angle = 90, .stop_count = 2 };
    g.stops[0] = .{ .at = from, .color = a };
    g.stops[1] = .{ .at = to, .color = b };
    return g;
}

/// The window's own edge, over everything in it.
fn edge(v: *View) void {
    kit.element(v.ui, "edge");
    if (v.s.square or v.s.viewing() != null) return;
    const t = kit.thin(v.ui);
    const k: f32 = if (v.s.active) 1 else 0.55;
    const all: Rect = .{ .x = 0, .y = 0, .w = v.w, .h = v.h };
    kit.box(v.ui, all, .{ .radius = look.window, .exponent = look.exponent, .border = .{ .width = t, .color = v.t.rim.fade(k) } });
}

/// The title bar was taken by hand: the window goes along, and with two presses it becomes large.
pub fn taken(v: *View, bar: zui.ui.drag.Handle) void {
    const s = v.s;
    while (v.ui.dragged(bar)) |d| switch (d.phase) {
        .grab => {
            if (s.editing != null) s.focus = null;
            const now = v.ui.eventTime();
            const again = s.title_at != 0 and now - s.title_at < 400 * std.time.ns_per_ms;
            if (again) s.asks.maximize = true;
            s.title_at = if (again) 0 else now;
            // The window leaves the hand while it becomes large. What that press does next isn't meant to take it along.
            s.title_held = !again;
        },
        .move => if (s.title_held and @abs(d.dx) + @abs(d.dy) >= 4) {
            s.asks.move = true;
            s.title_at = 0;
            s.title_held = false;
        },
        else => s.title_held = false,
    };
}

fn header(v: *View) void {
    const s = v.s;
    if (kit.press(v.ui, "list ground", .{ .x = 0, .y = head, .w = v.rail, .h = v.h - head }).down and s.editing != null) s.focus = null;
    taken(v, v.ui.handle("title bar", .{ .x = 0, .y = 0, .w = v.w, .h = head }));
    kit.element(v.ui, "title bar");
    const mid = head / 2;
    v.sign(.gear, 30, mid, v.p.txt);
    if (v.words > 0) _ = v.put(faces.window, "Settings", 50, mid, .left, null, v.p.ink.fade(v.words));
    for ([_]kit.Sign{ .before, .after }, [_]pages.What{ .back, .forward }, [_]i2{ -1, 1 }, 0..) |g, what, by, i| {
        const r: Rect = .{ .x = v.left - 21 + 30 * @as(f32, @floatFromInt(i)), .y = mid - 13, .w = 28, .h = 26 };
        const can = s.canTravel(by);
        v.dim = if (can) 1 else 0.38;
        if (tool(v, what, g, r, can)) v.does(.{ .travel = by });
        v.dim = 1;
    }
    if (tool(v, .minimize, .minimize, .{ .x = v.w - 96, .y = mid - 13, .w = 28, .h = 26 }, true)) s.asks.minimize = true;
    if (tool(v, .maximize, if (s.maximized) .restore else .maximize, .{ .x = v.w - 66, .y = mid - 13, .w = 28, .h = 26 }, true)) s.asks.maximize = true;
    if (tool(v, .close, .close, .{ .x = v.w - 36, .y = mid - 13, .w = 28, .h = 26 }, true)) s.asks.close = true;
}
/// One of the title bar's buttons. They have keys of their own, and aren't on the way of Tab.
pub fn tool(v: *View, what: pages.What, sign: kit.Sign, r: Rect, can: bool) bool {
    const k = if (can) kit.press(v.ui, @tagName(what), r) else kit.Press{ .over = false, .down = false, .hit = false };
    kit.element(v.ui, @tagName(what));
    if (k.over or k.down) v.box(r, pal.button, v.p.on, null);
    // A window that isn't in use keeps its buttons, but quietly.
    v.sign(sign, r.x + 14, r.y + 13, if (k.over) v.p.ink else if (v.s.active) v.p.sub else v.p.sub.fade(0.6));
    return k.hit;
}

// ── the list at the left ─────────────────────────────────────────────────────────────────────

fn list(v: *View) void {
    const s = v.s;
    // In a narrow window it opens where it is, over the page.
    const shut = v.rail - 18;
    const field: Rect = .{ .x = 9, .y = head + 8, .w = @round(shut + (v.w - 18 - shut) * v.search), .h = 36 };
    const seen = @max(v.words, v.search);
    const id: Id = .{ .what = .search };
    _ = s.stop(id, field);
    const on = s.focused(id) and s.dialog == null;
    const some = s.field.text().len > 0;
    kit.element(v.ui, "search ground");
    if (on) v.box(.{ .x = field.x - 1, .y = field.y - 1, .w = field.w + 2, .h = field.h + 2 }, 8, .transparent, v.p.cool);
    v.box(field, 7, v.t.content.fade(0.72), if (on) v.p.cool else v.t.rule);
    v.sign(.lens, 29, field.y + 18, v.p.sub);
    v.dim = seen;
    v.typing("search", field, @min(42, field.w - 1), if (some and seen > 0.9) 36 else if (seen > 0) 9 else 0, faces.search, &s.field, "Search settings", on and seen > 0.5);
    v.dim = 1;
    if (some and seen > 0.9 and tool(v, .clear, .close, .{ .x = field.right() - 32, .y = field.y + 5, .w = 28, .h = 26 }, true)) {
        s.clearSearch();
        v.ui.refresh();
    }

    const now = pages.parent(s.page) orelse s.page;
    var high: f32 = 4;
    // Where the page that is open stands in it.
    var here: f32 = 4;
    var first = true;
    for (pages.list) |q| {
        const shown = pages.there(s, q.page);
        if (q.line and !first) high += nav_line;
        if (shown) {
            if (q.page == now) here = high;
            high += nav_step;
            first = false;
        }
    }
    const area: Rect = .{ .x = 0, .y = nav_from, .w = v.rail, .h = v.h - nav_from - nav_end };
    if (s.nav_seen.page != now or s.nav_seen.high != area.h) {
        const n = &s.nav;
        n.to = std.math.clamp(n.to, here + nav_step + nav_room - area.h, here - nav_room);
        // As the window opens it is there already.
        if (s.nav_seen.page == null) n.at.jump(std.math.clamp(n.to, 0, @max(0, high + nav_room - area.h))) catch {};
        s.nav_seen = .{ .page = now, .high = area.h };
    }
    const off = s.nav.begin(v.ui, v.app, area, high + nav_room);
    defer s.nav.end(v.ui, v.app);
    var y = area.y + nav_room - off;
    var act = if (s.stop(.{ .what = .nav }, .{ .x = 9, .y = area.y, .w = v.rail - 18, .h = 36 })) |a| a else null;
    if (act == .press) act = null;
    var before: ?pages.Page = null;
    var take_next = false;
    var last: pages.Page = .look;
    var line = false;
    for (pages.list) |q| {
        line = line or q.line;
        if (!pages.there(s, q.page)) continue;
        if (line and before != null) {
            kit.level(v.ui, 19, y + 5, v.rail - 38, v.t.rule);
            y += nav_line;
        }
        line = false;
        const r: Rect = .{ .x = 9, .y = y, .w = v.rail - 18, .h = 36 };
        const k = kit.pressN(v.ui, "page", @backingInt(q.page), kit.seen(v.app, r));
        kit.elementN(v.ui, "page", @backingInt(q.page));
        const picked = q.page == now and !some;
        if (picked) {
            v.box(r, pal.button, v.t.press, null);
            kit.box(v.ui, .{ .x = r.x, .y = r.y + 10, .w = 3, .h = 16 }, .{ .radius = 1.5, .fill = v.p.hot });
        } else if (k.over or k.down) v.box(r, pal.button, v.p.over, null);
        const ink = if (picked) v.p.ink else v.p.txt;
        v.sign(pages.sign(q.page), 29, r.y + 18, ink);
        if (v.words > 0) {
            kit.clip(v.ui, r);
            _ = v.put(faces.nav, pages.title(q.page), 51, r.y + 18, .left, pal.rail - 70, ink.fade(v.words));
            kit.unclip(v.ui);
        }
        if (picked) v.ring(.{ .what = .nav }, r, pal.button);
        if (k.hit) {
            s.take(.{ .what = .nav });
            v.does(.{ .go = q.page });
        }
        if (take_next or (act == .first and before == null)) {
            v.does(.{ .go = q.page });
            take_next = false;
            act = null;
        }
        if (act != null and q.page == now) switch (act.?) {
            .up, .less => if (before) |b| v.does(.{ .go = b }),
            .down, .more => take_next = true,
            else => {},
        };
        before = q.page;
        last = q.page;
        y += nav_step;
    }
    if (act == .last) v.does(.{ .go = last });
}
// ── the page ─────────────────────────────────────────────────────────────────────────────────

fn page(v: *View) void {
    const s = v.s;
    const searching = s.field.text().len > 0;
    const groups: []const Group = if (searching) &.{} else s.rowsNow();
    const down = @round(search_room * v.search);
    const area: Rect = .{ .x = v.rail, .y = head + down, .w = v.w - v.rail, .h = v.h - head - down };
    // Whoever presses beside everything is done with searching.
    // And whoever types a name in there is done with that.
    if (kit.press(v.ui, "page ground", area).down and (s.editing != null or !searching and s.focused(.{ .what = .search }))) {
        s.focus = null;
        v.ui.refresh();
    }
    // How high it is, is known when it is drawn: another height is right with the next picture.
    const at = s.scroll.begin(v.ui, v.app, area, s.page_high);
    const moves = s.scroll.most > 0;
    if (!moves) kit.clip(v.ui, area);
    const top = area.y - at;
    var y = title(v, top + 31);
    if (searching) y = results(v, top + 62) else for (groups, 0..) |*g, i| {
        y = group(v, g, i, if (i > 0) y + between else y - 4);
    }
    const high = @ceil(y - top) + 28;
    v.app.seen = null;
    kit.unclip(v.ui);
    const known = high == s.page_high;
    if (!known) {
        s.page_high = high;
        v.ui.refresh();
    }
    pageBar(v, area, at);
    // How far the page can go is known from the second picture on. Until then it would stay at the top.
    if (known) reveal(v, area);
}

/// Brings into sight what the keys are on, or what was found.
pub fn reveal(v: *View, area: Rect) void {
    const s = v.s;
    if (s.found) |*f| if (!f.seen) if (v.found) |r| {
        f.seen = true;
        const to = std.math.clamp(s.scroll.to + r.y + r.h / 2 - (area.y + area.h / 2), 0, s.scroll.most);
        s.scroll.to = to;
        s.scroll.at.jump(to) catch {};
        v.ui.refresh();
    };
    if (!s.reveal) return;
    s.reveal = false;
    for (s.stops.items) |q| if (s.focused(q.id) and q.r.x >= area.x) {
        const over = area.y + 16 - q.r.y;
        const under = q.r.bottom() + 16 - area.bottom();
        if (over > 0) s.scroll.wheel(v.app, -over) else if (under > 0) s.scroll.wheel(v.app, under);
        v.ui.refresh();
    };
}

/// How far down the page is. It can be taken.
pub fn pageBar(v: *View, area: Rect, at: f32) void {
    const s = v.s;
    kit.element(v.ui, "page bar");
    const r = kit.Bar.of(area, at, area.h + s.scroll.most) orelse return;
    const h = v.ui.handle("page bar", .{ .x = r.x - 9, .y = area.y, .w = 14, .h = area.h });
    while (v.ui.dragged(h)) |d| {
        if (d.phase == .grab) s.bar_from = if (d.y >= r.y and d.y < r.bottom()) d.y - r.y else r.h / 2;
        if (d.phase == .grab or d.phase == .move) {
            s.scroll.to = std.math.clamp((d.y - s.bar_from - area.y - kit.Bar.off) / @max(1, area.h - 2 * kit.Bar.off - r.h), 0, 1) * s.scroll.most;
            s.scroll.at.jump(s.scroll.to) catch {};
            v.ui.refresh();
        }
    }
    kit.bar(v.ui, r, if (h.held or h.hovered) v.p.dim else v.p.track);
}

/// The page's name, and before it where it belongs. Gives back where the page begins.
fn title(v: *View, mid: f32) f32 {
    const s = v.s;
    var x = v.left;
    if (s.field.text().len > 0) {
        kit.element(v.ui, "title");
        _ = v.put(faces.title, "Search results", x, mid, .left, null, v.p.ink);
        return mid;
    }
    if (pages.parent(s.page)) |p| {
        const id: Id = .{ .what = .crumb };
        const w = v.wide(faces.crumb, pages.title(p));
        const k = v.press(id, .{ .x = x, .y = mid - 12, .w = w + 4, .h = 24 });
        if (k.hit) v.does(.{ .go = p });
        _ = v.put(faces.crumb, pages.title(p), x, mid, .left, null, if (k.over) v.p.ink else v.p.dim);
        v.ring(id, .{ .x = x - 3, .y = mid - 12, .w = w + 6, .h = 24 }, look.inner);
        v.sign(.after, x + w + 16, mid, v.p.dim);
        x += w + 29;
    }
    kit.element(v.ui, "title");
    _ = v.put(faces.title, pages.title(s.page), x, mid, .left, v.right - x, v.p.ink);
    return mid + 31;
}

/// From one section to the next.
const between = 16;
/// What belongs together: its name, and its rows, on a ground of their own, which begins at `top`. Gives back where that
/// ends.
fn group(v: *View, g: *const Group, at: usize, top: f32) f32 {
    if (g.rows.len == 0) return top;
    const named = g.name.len > 0;
    const above: f32 = if (named) 46 else edged(&g.rows[0]);
    const below = edged(&g.rows[g.rows.len - 1]);
    var y = top + above;
    // How high it is, is known once its rows are drawn: another height is right with the next picture.
    const high = &v.s.section_high[@min(at, v.s.section_high.len - 1)];
    // In a narrow window it keeps off the list.
    const beside = @min(16, v.left - v.rail - 8);
    kit.elementN(v.ui, "section", at);
    v.box(.{ .x = v.left - beside, .y = top, .w = v.right - v.left + 2 * beside, .h = high.* }, look.round, v.t.section, v.t.section_edge);
    if (named) {
        kit.elementN(v.ui, "group", kit.hash(g.name));
        _ = v.put(faces.head, g.name, v.left, top + 22, .left, null, v.p.ink);
    }
    for (g.rows, 0..) |*r, i| {
        const next_sub = i + 1 < g.rows.len and g.rows[i + 1].sub;
        // The devices stand close together. What comes after them doesn't, nor after pictures.
        if (i > 0 and r.kind != .note and (g.rows[i - 1].kind != .device or r.kind != .device)) y += edged(&g.rows[i - 1]);
        y += row(v, g, r, y, i == 0, next_sub, i > 0 and g.rows[i - 1].help.len > 0);
    }
    y += below;
    if (high.* != y - top) {
        high.* = y - top;
        v.ui.refresh();
    }
    return y;
}

/// A row has air above and below its words. What fills its whole height needs some.
fn edged(r: *const Row) f32 {
    return switch (r.kind) {
        .walls, .minis, .monitors, .brand, .me, .sample => 14,
        .device => 8,
        else => 0,
    };
}

/// How wide what is at the right of a row is.
fn controlWidth(v: *View, r: *const Row) f32 {
    return switch (r.kind) {
        .toggle => 36,
        .range => sliderWidth(v) + slider_number,
        .volume => sliderWidth(v) + slider_number + 40,
        .button => |b| v.buttonWidth(b.words, false),
        .network => |n| v.buttonWidth(n.words, false) + 34,
        .select => |q| q.wide,
        .fixed => |q| v.capsWidth(q) + 4,
        .choice => |c| if (c.style == .colors) parts.swatchesWidth(c.names.len) + 130 else blk: {
            var w: f32 = 6;
            for (c.names) |n| w += v.wide(faces.choice, n) + 28;
            break :blk w;
        },
        .value => |q| if (q.len == 0) 0 else v.wide(faces.number, q),
        else => 80,
    };
}
/// All that stands at the right of a row: what is set there, and before it what goes on right now.
fn rightWidth(v: *View, r: *const Row) f32 {
    const control = controlWidth(v, r);
    if (r.now.len == 0) return control;
    return control + v.wide(faces.help, r.now) + nowGap(control);
}
/// Between the two. With nothing to set, the words stand at the edge themselves.
fn nowGap(control: f32) f32 {
    return if (control > 0) 14 else 0;
}
/// The room of the number beside a slider: the same for all, so all begin and end at the same place.
const slider_number = 70;

fn sliderWidth(v: *View) f32 {
    return @round(std.math.clamp(v.w * 0.25, 126, 240));
}

fn row(v: *View, g: *const Group, r: *const Row, y: f32, first: bool, next_sub: bool, after_help: bool) f32 {
    const s = v.s;
    switch (r.kind) {
        .walls => return wallpapers(v, r, y),
        .minis => return minis(v, r, y),
        .monitors => return monitors(v, y),
        .brand => return brand(v, y),
        .me => return me(v, r, y),
        .sample => return sample(v, y),
        .device => |*d| return device(v, r, d, y),
        .note => |words| {
            kit.elementN(v.ui, "note", kit.hash(words));
            return 14 + 21 * @as(f32, @floatFromInt(v.lines(faces.plain, words, v.left, y + 4, v.right - v.left, 21, v.p.sub)));
        },
        else => {},
    }
    const jump = r.kind == .jump;
    const lined = !r.sub and !first;
    const t: f32 = if (lined) 1 else 0;
    var high: f32 = if (r.sub) (if (next_sub) 46 else 52) else if (g.low) 52 + t else 54 + t;
    const signed = (jump and !r.sub or r.strong) and r.sign != null;
    const in: f32 = if (r.sub) 26 else if (r.app != null or r.face != null) 34 else if (signed) 32 else 0;
    var mid = y + if (r.sub) 23 else (high + t) / 2;
    var name = mid;
    const room = v.right - rightWidth(v, r) - 20 - v.left - in;
    var n: usize = 0;
    var out: [6][]const u8 = undefined;
    if (r.help.len > 0) {
        n = @min(out.len, kit.wrap(v.ui.fonts, faces.help, r.help, room, &out));
        high = 60 + t + 18 * @as(f32, @floatFromInt(n -| 1));
        mid = y + t + 30 + 9 * @as(f32, @floatFromInt(n -| 1));
        name = y + t + 19;
    }
    const whole: Rect = .{ .x = v.left - 10, .y = y, .w = v.right - v.left + 20, .h = high };

    if (s.found) |*f| if (f.id.eql(r.id)) {
        v.found = whole;
        flash(v, f.at, .{ .x = v.left - 5, .y = y, .w = v.right - v.left + 10, .h = high });
    };
    const was = v.dim;
    defer v.dim = was;
    // What lies under it with the mouse on it keeps off the lines, and off the edge of its section.
    // Of one under another its words are in the middle of it: the last has more air below, which isn't its own.
    const plate: Rect = if (r.sub and n == 0) .{ .x = v.left + 16, .y = mid - 19, .w = v.right - v.left - 6, .h = 38 } else .{ .x = whole.x, .y = y + t + 4, .w = whole.w, .h = high - t - 8 };
    const pressed: parts.Press = if (jump and !r.off) v.press(r.id, whole) else .{};
    if (!(jump and !r.off)) kit.elementN(v.ui, "row", rowKey(r));
    if (pressed.over or pressed.down) v.box(plate, look.inner, v.p.over, null);
    if (jump and !r.off) v.ring(r.id, plate, look.inner);
    if (pressed.hit) v.does(.{ .go = r.kind.jump.page });
    if (lined) v.line(v.left, y, v.right - v.left);
    if (r.sub) {
        const name_at: f32 = if (n > 0) 19 else 23;
        branch(v, y, name_at, if (next_sub) high else null, after_help, v.p.track);
        if (pressed.over or pressed.down) branch(v, y, name_at, null, after_help, v.p.hot);
    }

    if (r.off) v.dim *= 0.4;
    const x = v.left + in;
    const seen = v.app.seen == null or (y < v.app.seen.?.bottom() and y + high > v.app.seen.?.y);
    if (r.app) |a| if (seen) kit.icon(v.ui, v.app, a.icon, a.name, v.left + 11, mid, 22, v.dim);
    if (r.face) |*f| people.draw(v.ui, v.app, f, r.label, v.left + 12, mid, 24, v.dim);
    if (signed) if (r.sign) |g_| v.sign(g_, v.left + 10, mid, v.p.sub);
    const wide = v.put(if (r.strong) faces.head else faces.label, r.label, x, name, .left, if (r.kind == .value or jump) null else room, v.t.key);
    {
        // Why it can't be changed is to be read, whatever else is grey.
        const grey = v.dim;
        defer v.dim = grey;
        if (r.reason) v.dim = was;
        for (out[0..n], 0..) |l, i| _ = v.put(faces.help, l, x, y + t + 41 + 18 * @as(f32, @floatFromInt(i)), .left, null, v.p.sub);
    }
    const rest = v.right - x - wide - 24;

    const control = controlWidth(v, r);
    if (r.now.len > 0) _ = v.put(faces.help, r.now, v.right - control - nowGap(control), mid, .right, null, v.p.hot);

    switch (r.kind) {
        .toggle => |on| v.toggle(r.id, v.right, mid, on, r.off),
        .choice => |q| switch (q.style) {
            .plain => v.segmented(r.id, v.right, mid, q.names, null, q.now, r.off),
            .colors => v.colors(r.id, v.right, mid, q.names, q.now),
        },
        .select => |q| v.select(r.id, v.right, mid, q.names, q.now, r.off, @max(90, @min(q.wide, rest))),
        .range => |q| {
            const now = if (s.held) |k| (if (k.id.eql(r.id)) k.value else q.now) else q.now;
            var b: [40]u8 = undefined;
            const words = if (now == 0 and q.zero != null) q.zero.? else std.fmt.bufPrint(&b, "{d}{s}", .{ @round(now), q.unit }) catch "";
            _ = v.put(faces.number, words, v.right, mid, .right, null, v.p.txt);
            v.slider(r.id, v.right - slider_number - sliderWidth(v), mid, sliderWidth(v), q.low, q.low, q.high, q.step, now, false, r.off, null);
        },
        .volume => |q| {
            const quiet: Id = .{ .what = .hush, .n = kit.hash(@tagName(r.id.what)) ^ r.id.n };
            const x0 = v.right - slider_number - sliderWidth(v);
            const b: Rect = .{ .x = x0 - 40, .y = mid - 14, .w = 28, .h = 28 };
            // One that is only written down when it is let go.
            const held: ?u16 = if (s.held) |k| (if (k.id.eql(r.id)) @intFromFloat(@round(k.value)) else null) else null;
            const now = held orelse q.now;
            const muted = if (held) |h| h == 0 else q.muted;
            const k: parts.Press = if (q.sign == .fixed) .{} else v.press(quiet, b);
            if (k.hit) v.does(.{ .set = .{ .id = r.id, .v = .press } });
            if (k.over or k.down) v.box(b, look.inner, v.p.on, null);
            const ink = if (k.over) v.p.ink else v.p.sub;
            if (q.sign == .mic) v.sign(if (muted) .mic_off else .mic, b.x + 14, mid, ink) else kit.speaker(v.ui, v.app, null, 0, kit.wavesOf(@intCast(now), muted), b.x + 14, mid, kit.usual, ink, ink);
            if (q.sign != .fixed) v.ring(quiet, b, look.inner);
            var words: [16]u8 = undefined;
            _ = v.put(faces.number, std.fmt.bufPrint(&words, "{d}%", .{now}) catch "", v.right, mid, .right, null, v.p.txt);
            if (q.hears) |level| {
                const l: Rect = .{ .x = x0, .y = mid + 13, .w = sliderWidth(v), .h = 3 };
                v.box(l, 1.5, v.p.flat, null);
                if (level > 0.01) v.box(.{ .x = l.x, .y = l.y, .w = l.w * @min(1, level), .h = 3 }, 1.5, v.p.good, null);
            }
            v.slider(r.id, x0, mid, sliderWidth(v), 0, @floatFromInt(q.least), @floatFromInt(@max(q.most, 1)), 1, @floatFromInt(@min(now, q.most)), muted, false, if (q.most > 100) 100 / @as(f32, @floatFromInt(q.most)) else null);
        },
        .button => |q| if (v.button(r.id, v.right - v.buttonWidth(q.words, false), mid, 32, q.words, null, q.ready and !r.off)) v.does(.{ .set = .{ .id = r.id, .v = .press } }),
        .value => |q| _ = v.put(faces.number, q, v.right, mid, .right, rest, v.p.sub),
        .jump => |q| {
            v.sign(.after, v.right - 8, mid, v.p.sub);
            _ = v.put(faces.number, q.value, v.right - 28, mid, .right, rest - 28, if (q.good) v.p.good else v.p.sub);
        },
        .field => |q| v.field(r.id, v.right, mid, q.words, q.hint),
        .count => |q| v.count(r.id, v.right, mid, q.now, r.off),
        .keys => |q| v.keys(r.id, v.right, mid, q),
        .fixed => |q| _ = v.caps(v.right - v.capsWidth(q) - 4, mid, q),
        .network => |q| {
            const w = v.buttonWidth(q.words, false);
            bars(v, v.right - w - 32, mid, q.bars);
            if (v.button(r.id, v.right - w, mid, 32, q.words, null, true)) v.does(.{ .set = .{ .id = r.id, .v = .press } });
        },
        .head => {},
        .walls, .minis, .monitors, .brand, .me, .sample, .device, .note => unreachable,
    }
    return high;
}
/// A click on it chooses it. Its button puts it into the sound menu.
fn device(v: *View, r: *const Row, d: *const @FieldType(pages.Kind, "device"), y: f32) f32 {
    const high = 36;
    const words = if (d.pinned) "Unpin" else "Pin";
    // As wide with either word, so nothing moves when it changes.
    const w = v.buttonWidth("Unpin", true);
    const mid = y + high / 2;
    const all: Rect = .{ .x = v.left - 10, .y = y + 1, .w = v.right - v.left + 10 - w - 8, .h = high - 2 };
    if (v.s.found) |*f| if (f.id.eql(r.id)) {
        v.found = all;
        flash(v, f.at, all);
    };
    const k = v.press(r.id, all);
    if (k.over or k.down) v.box(all, look.inner, v.p.over, null);
    if (d.chosen) kit.box(v.ui, .{ .x = all.x, .y = mid - 8, .w = 3, .h = 16 }, .{ .radius = 1.5, .fill = v.p.hot });
    _ = v.put(faces.label, r.label, v.left, mid, .left, all.w - 90, v.t.key);
    if (d.chosen) _ = v.put(faces.number, "In use", all.right() - 12, mid, .right, null, v.p.sub);
    v.ring(r.id, all, look.inner);
    if (k.hit and !d.chosen) v.does(.{ .set = .{ .id = r.id, .v = .press } });

    const pin: Id = .{ .what = .pin_device, .n = r.id.n *% 2 +% @intFromBool(r.id.what == .in_device) };
    const b: Rect = .{ .x = v.right - w, .y = mid - 15, .w = w, .h = 30 };
    const q = v.press(pin, b);
    v.box(b, pal.button, if (d.pinned or q.over or q.down) v.p.on else v.p.flat, v.t.rule);
    const ink = if (d.pinned or q.over) v.p.ink else v.p.sub;
    v.sign(.pin, b.x + 20, mid, ink);
    _ = v.put(faces.choice, words, b.x + 35, mid, .left, null, ink);
    v.ring(pin, b, pal.button);
    if (q.hit) v.does(.{ .set = .{ .id = pin, .v = .press } });
    return high;
}
fn rowKey(r: *const Row) u64 {
    return kit.hash(r.label) ^ @as(u64, @backingInt(r.id.what)) << 40 ^ r.id.n;
}

/// The line that joins a row to the switch above it: it turns to the row's name, `name` below `y`, and
/// goes on for all of the row's height, `on`, when another such row follows.
fn branch(v: *View, y: f32, name: f32, on: ?f32, after_help: bool, color: Color) void {
    const top: f32 = if (after_help) y - 4 else y - 12;
    const x = v.left + 5;
    const thin = kit.thin(v.ui);
    const end = y + name;
    // The turn: a corner of a box, the rest of which is cut off.
    kit.clip(v.ui, .{ .x = x, .y = top, .w = 12, .h = end - top });
    kit.box(v.ui, .{ .x = x, .y = top - 20, .w = 40, .h = end - top + 20 }, .{ .radius = 4, .exponent = draw.circle_exponent, .border = .{ .width = thin, .color = color } });
    kit.unclip(v.ui);
    if (on) |high| kit.box(v.ui, .{ .x = x, .y = y, .w = thin, .h = high }, .{ .fill = color });
}

/// What was found shines for a moment.
fn flash(v: *View, since: u64, r: Rect) void {
    kit.element(v.ui, "found");
    const long: f32 = 1.8;
    const at = @as(f32, @floatFromInt(v.ui.time() -| since)) / second / long;
    if (at >= 1) return;
    var a: f32 = if (at < 0.3) 1 else 1 - (at - 0.3) / 0.7;
    if (v.ui.motion and v.s.choices().motion > 0) {
        if (at < 0.3) v.ui.request(.{ .at = since + @as(u64, @intFromFloat(0.3 * long * second)) }) else v.ui.request(.frame);
        a *= a;
    } else {
        a = 1;
        v.ui.request(.{ .at = since + @as(u64, @intFromFloat(long * second)) });
    }
    v.box(r, 12, v.t.press.fade(a), null);
}

/// How well a network is heard.
fn bars(v: *View, x: f32, mid: f32, n: u8) void {
    for (0..4) |i| {
        const h = 4 + 3.5 * @as(f32, @floatFromInt(i));
        kit.box(v.ui, .{ .x = x + 5 * @as(f32, @floatFromInt(i)), .y = mid + 7.5 - h, .w = 3, .h = h }, .{ .radius = 1, .fill = v.c(if (i < n) v.p.sub else v.p.track) });
    }
}

// ── wallpapers ───────────────────────────────────────────────────────────────────────────────

/// One wallpaper, filling `r`.
pub fn painted(v: *View, wall: []const u8, r: Rect, radius: f32, opacity: f32) void {
    if (v.app.seen) |all| if (r.bottom() <= all.y or r.y >= all.bottom()) return;
    const k = v.ui.info.scale.factor();
    const image = v.s.pictures.get(wall, &v.s.wall(), @intFromFloat(@ceil(r.w * k)), @intFromFloat(@ceil(r.h * k))) orelse
        // It was taken away while it was shown.
        return v.box(r, radius, v.p.flat, null);
    v.ui.list.image(.{ .rect = r, .radius = radius, .exponent = look.exponent, .image = image, .opacity = opacity }) catch |e| v.ui.fail(e);
}

/// The three used last. All of them have a window of their own.
fn wallpapers(v: *View, r: *const Row, top: f32) f32 {
    const s = v.s;
    const every = s.wallsNow();
    const now = s.wallNow();
    if (s.found) |*f| if (f.id.eql(r.id)) {
        v.found = .{ .x = v.left, .y = top, .w = v.right - v.left, .h = 120 };
    };
    kit.element(v.ui, "wallpapers");
    _ = v.put(faces.head, r.label, v.left, top + 15, .left, null, v.p.ink);
    viewAll(v, top + 15, every.len);
    const y = top + 42;
    const w = (v.right - v.left - 28) / 3;
    const h = w / 2.04;
    for (s.threeNow(), 0..) |i, column| {
        const q: Rect = .{ .x = v.left + @as(f32, @floatFromInt(column)) * (w + 14), .y = y, .w = w, .h = h };
        card(v, &every[i], i, q, std.mem.eql(u8, every[i].slice(), now));
    }
    return 42 + h;
}
/// "View all 19 ›"
fn viewAll(v: *View, mid: f32, n: usize) void {
    const id: Id = .{ .what = .all };
    var b: [8]u8 = undefined;
    const many = std.fmt.bufPrint(&b, "{d}", .{n}) catch "";
    const words = v.wide(faces.choice, "View all");
    const number = v.wide(faces.choice, many);
    const w = 13 + words + 8 + number + 8 + 25;
    const r: Rect = .{ .x = v.right - w, .y = mid - 15, .w = w, .h = 30 };
    const k = v.press(id, r);
    v.box(r, pal.button, if (k.over or k.down) v.p.on else v.p.flat, v.t.rule);
    _ = v.put(faces.choice, "View all", r.x + 13, mid, .left, null, v.p.ink);
    _ = v.put(faces.choice, many, r.x + 21 + words, mid, .left, null, v.p.sub);
    v.sign(.after, r.right() - 18, mid, v.p.sub);
    v.ring(id, r, pal.button);
    if (k.hit) v.does(.{ .set = .{ .id = id, .v = .press } });
}

/// One wallpaper to choose. The mouse on it, or the keys, bring up what else can be done with it.
pub fn card(v: *View, wall: *const pictures.Wall, i: usize, r: Rect, on: bool) void {
    const name = wall.slice();
    const all = v.s.window == .walls;
    const id: Id = .{ .what = .wall, .n = kit.hash(name) };
    const large: Id = .{ .what = .large, .n = id.n };
    const remove: Id = .{ .what = .remove, .n = id.n };
    const keyed = v.s.ringed and (v.s.focused(id) or v.s.focused(large) or v.s.focused(remove));
    const k = v.press(id, r);
    if (k.hit and !on) v.does(.{ .set = .{ .id = id, .v = .{ .pick = i } } });
    if (v.app.seen) |area| if (r.bottom() < area.y - 6 or r.y > area.bottom() + 6) return;
    painted(v, name, r, pal.card, 1);
    // The small buttons lie over it, and the mouse on those is still on the picture.
    const side: f32 = if (all) 28 else 26;
    const n: usize = if (all and wall.kind == .own) 2 else 1;
    var b: [2]Rect = undefined;
    var over = k.over;
    var told: [2]kit.Press = undefined;
    for (b[0..n], told[0..n], 0..) |*q, *o, j| {
        q.* = .{ .x = r.right() - 7 - side - (side + 4) * @as(f32, @floatFromInt(n - 1 - j)), .y = r.y + 7, .w = side, .h = side };
        o.* = kit.pressN(v.ui, if (j == 0) "large" else "remove", id.n, kit.seen(v.app, q.*));
        over = over or o.over or o.down;
    }
    if (told[0].over) _ = v.s.foresee(name);
    if (over) v.box(r, pal.card, Color.white.withAlpha(0.05), null);
    v.box(r, pal.card, .transparent, Color.white.withAlpha(0.125));
    const words = pictures.titleOf(name);
    const wide = @min(v.wide(faces.wall, words), r.w - 30);
    v.box(.{ .x = r.x + 7, .y = r.bottom() - 30, .w = wide + 16, .h = 23 }, look.inner, .hexAlpha(0x0b0c11, 0.77), null);
    _ = v.put(faces.wall, words, r.x + 15, r.bottom() - 19, .left, wide + 0.5, .white);
    for (b[0..n], told[0..n], 0..) |q, o, j| {
        const what = if (j == 0) large else remove;
        // Among many pictures only those of the one the keys are on: they would be hundreds.
        const act = if (keyed or !all) v.s.stop(what, q) else null;
        if (!over and !keyed) continue;
        v.box(q, pal.button, .hexAlpha(0x101116, if (o.over) 1 else 0.8), null);
        v.sign(if (j == 0) .expand else .trash, q.x + side / 2, q.y + side / 2, .white);
        if (keyed) v.ring(what, q, pal.button);
        if (o.hit or act == .press) v.does(.{ .set = .{ .id = what, .v = .press } });
    }
    if (on) v.outline(r, pal.card, 2, v.p.hot);
    if (v.s.ringed and v.s.focused(id)) v.outline(r, pal.card, if (on) 5 else 2, v.p.cool);
}

/// Small desktops: where the panel is, where windows open, or where messages come.
fn minis(v: *View, r: *const Row, start: f32) f32 {
    const s = v.s;
    const q = r.kind.minis;
    var top = start;
    if (q.of == .corner) {
        // The place and trying it are one thing.
        _ = v.put(faces.head, r.label, v.left, top + 16, .left, null, v.p.ink);
        if (v.button(.{ .what = .note }, v.right - v.buttonWidth("Send test notification", false), top + 16, 32, "Send test notification", null, true)) v.does(.{ .set = .{ .id = .{ .what = .note }, .v = .press } });
        top += 37;
    } else if (q.of == .menus) {
        _ = v.put(faces.head, r.label, v.left, top + 15, .left, null, v.p.ink);
        top += 28;
        top += 21 * @as(f32, @floatFromInt(v.lines(faces.help, r.help, v.left, top, v.right - v.left, 21, v.p.sub))) + 2;
    }
    const n = q.names.len;
    const w = (v.right - v.left - 14 * @as(f32, @floatFromInt(n - 1))) / @as(f32, @floatFromInt(n));
    // On whole pixels, as all that comes below it.
    const h = @round(w / @as(f32, if (q.of == .mode) 2.3 else if (n > 2) 1.78 else 2.55));
    const y = top + @as(f32, if (q.of == .mode) 3 else 7);
    if (s.found) |*f| if (f.id.eql(r.id)) {
        v.found = .{ .x = v.left, .y = y, .w = v.right - v.left, .h = h };
    };
    const whole: Rect = .{ .x = v.left, .y = y, .w = v.right - v.left, .h = h };
    if (s.stop(r.id, whole)) |a| {
        const next: usize = switch (a) {
            .first => 0,
            .last => n - 1,
            .less => q.now -| 1,
            .more => @min(n - 1, q.now + 1),
            else => q.now,
        };
        if (next != q.now) v.does(.{ .set = .{ .id = r.id, .v = .{ .pick = next } } });
    }
    for (0..n) |i| {
        const c: Rect = .{ .x = v.left + (w + 14) * @as(f32, @floatFromInt(i)), .y = y, .w = w, .h = h };
        // A page can have two such rows.
        const nth = @as(usize, @backingInt(q.of)) * 8 + i;
        const k = kit.pressN(v.ui, "mini", nth, kit.seen(v.app, .{ .x = c.x, .y = c.y, .w = w, .h = h + 26 }));
        kit.elementN(v.ui, "mini", nth);
        if (k.hit) {
            s.take(r.id);
            if (i != q.now) v.does(.{ .set = .{ .id = r.id, .v = .{ .pick = i } } });
        }
        const side = if (q.of == .side) std.enums.values(prefs.Side)[i] else s.choices().panel.side;
        switch (q.of) {
            .mode => modePicture(v, c, i),
            .menus => menuPicture(v, c, i == 0),
            .corner => banner(v, c, i == 1, side),
            .pointer => pointerOn(v, c, std.enums.values(pointer.Body)[i]),
            .lock => locked(v, c, std.enums.values(@FieldType(prefs.Prefs.Lock, "layout"))[i]),
            else => desktop(v, c, q.of == .place and i == 0, side),
        }
        kit.elementN(v.ui, "mini edge", nth);
        if (k.over) v.box(c, pal.card, Color.white.withAlpha(0.05), null);
        v.box(c, pal.card, .transparent, Color.white.withAlpha(0.125));
        if (i == q.now) v.outline(c, pal.card, 2, v.p.hot);
        if (i == q.now and s.ringed and s.focused(r.id)) v.outline(c, pal.card, 5, v.p.cool);
        _ = v.put(faces.body, q.names[i], c.x, c.bottom() + 16, .left, null, if (i == q.now or k.over) v.p.ink else v.p.txt);
    }
    return y - start + h + 26;
}
/// Two windows, by day, by night, or one of each.
fn modePicture(v: *View, c: Rect, which: usize) void {
    var g: draw.Gradient = .{ .rect = c, .radius = pal.card, .exponent = look.exponent, .angle = if (which == 2) 105 else 160, .stop_count = if (which == 2) 4 else 2 };
    const day: [2]u24 = @splat(walls.still(true, v.s.choices().accent));
    const night: [2]u24 = @splat(walls.still(false, v.s.choices().accent));
    if (which == 2) {
        // The two halves meet along a slanted line. It is as wide as a dot and a half, so it has no steps.
        const a = std.math.degreesToRadians(105.0);
        const long = @abs(c.w * @sin(a)) + @abs(c.h * @cos(a));
        const soft = 0.75 / v.ui.info.scale.factor() / long;
        g.stops[0..4].* = .{ .{ .at = 0, .color = .hex(day[0]) }, .{ .at = 0.5 - soft, .color = .hex(day[1]) }, .{ .at = 0.5 + soft, .color = .hex(night[0]) }, .{ .at = 1, .color = .hex(night[1]) } };
    } else g.stops[0..2].* = if (which == 0) .{ .{ .at = 0.2, .color = .hex(day[0]) }, .{ .at = 1, .color = .hex(day[1]) } } else .{ .{ .at = 0.3, .color = .hex(night[0]) }, .{ .at = 1, .color = .hex(night[1]) } };
    v.ui.list.gradient(g) catch |e| v.ui.fail(e);
    // Where each window is, in hundredths, and its colour.
    const Pane = struct { [4]f32, u24 };
    const panes: [2]Pane = switch (which) {
        0 => .{ .{ .{ 16, 22, 46, 58 }, 0xffffff }, .{ .{ 40, 36, 44, 50 }, 0xeceff1 } },
        1 => .{ .{ .{ 16, 22, 46, 58 }, 0x2a2f32 }, .{ .{ 40, 36, 44, 50 }, 0x3a4044 } },
        else => .{ .{ .{ 9, 22, 36, 58 }, 0xffffff }, .{ .{ 55, 22, 36, 58 }, 0x3a4044 } },
    };
    for (panes) |q| {
        const r: Rect = .{ .x = c.x + c.w * q[0][0] / 100, .y = c.y + c.h * q[0][1] / 100, .w = c.w * q[0][2] / 100, .h = c.h * q[0][3] / 100 };
        v.ui.list.box(r, .{ .radius = 8, .exponent = look.exponent, .fill = .hex(q[1]) }, .{ .dy = 4, .blur = 14, .color = Color.black.withAlpha(0.2) }) catch |e| v.ui.fail(e);
    }
}
/// A menu over a window with a picture in it, on the wallpaper: the colours behind it shine through, or they don't.
fn menuPicture(v: *View, c: Rect, glass: bool) void {
    const p = v.p;
    painted(v, v.s.choices().wallName(), c, pal.card, 1);
    const win: Rect = .{ .x = kit.onPixel(v.ui, c.x + c.w * 0.12), .y = kit.onPixel(v.ui, c.y + c.h * 0.16), .w = kit.onPixel(v.ui, c.w * 0.5), .h = kit.onPixel(v.ui, c.h * 0.66) };
    v.ui.list.box(win, .{ .radius = look.inner, .exponent = look.exponent, .fill = v.t.content }, .{ .dy = 5, .blur = 14, .color = Color.black.withAlpha(0.25) }) catch |e| v.ui.fail(e);
    v.box(.{ .x = win.x - 1, .y = win.y - 1, .w = win.w + 2, .h = win.h + 2 }, look.inner + 1, .transparent, Color.white.withAlpha(0.15));
    // Two strong colours, whatever the accent, and most of them under the menu: that is what there is to see.
    const sea: Color = .hex(0x2f8cff);
    const sand: Color = .hex(0xff8a1f);
    const shown: Rect = .{ .x = win.x + win.w * 0.34, .y = win.y + win.h * 0.12, .w = win.w * 0.6, .h = win.h * 0.38 };
    v.box(shown, 0, sea, null);
    const low: Rect = .{ .x = shown.x, .y = shown.bottom(), .w = shown.w, .h = shown.h };
    v.box(low, 0, sand, null);
    for ([_]f32{ 0.2, 0.2, 0.13 }, 0..) |part, i| kit.box(v.ui, .{ .x = win.x + win.w * 0.07, .y = win.y + win.h * (0.2 + 0.14 * @as(f32, @floatFromInt(i))), .w = win.w * part, .h = 3 }, .{ .radius = 1.5, .fill = p.track });

    const menu_: Rect = .{ .x = kit.onPixel(v.ui, c.x + c.w * 0.38), .y = kit.onPixel(v.ui, c.y + c.h * 0.26), .w = kit.onPixel(v.ui, @min(118, c.w * 0.44)), .h = kit.onPixel(v.ui, c.h * 0.6) };
    const near = look.near;
    v.ui.list.box(menu_, .{ .radius = look.inner, .exponent = look.exponent, .fill = p.pop }, .{ .dy = near.down, .blur = near.blur, .color = p.shade }) catch |e| v.ui.fail(e);
    if (glass) {
        const things = [_]pictures.Thing{ .{ .at = win, .color = v.t.content }, .{ .at = shown, .color = sea }, .{ .at = low, .color = sand } };
        if (v.s.pictures.behind(v.s.choices().wallName(), &v.s.wall(), c, menu_, &things, p)) |image|
            v.ui.list.image(.{ .rect = menu_, .radius = look.inner, .exponent = look.exponent, .image = image }) catch |e| v.ui.fail(e);
    }
    v.box(.{ .x = menu_.x - 1, .y = menu_.y - 1, .w = menu_.w + 2, .h = menu_.h + 2 }, look.inner + 1, .transparent, p.edge);
    const rows = 4;
    const apart = (menu_.h - 8) / rows;
    for ([_]f32{ 0.5, 0.68, 0.42, 0.58 }, 0..) |part, i| {
        const y = menu_.y + 4 + apart * @as(f32, @floatFromInt(i));
        if (i == 1) v.box(.{ .x = menu_.x + 4, .y = y, .w = menu_.w - 8, .h = apart }, 4, p.over, null);
        kit.box(v.ui, .{ .x = menu_.x + 13, .y = kit.onPixel(v.ui, y + apart / 2 - 1.5), .w = (menu_.w - 26) * part, .h = 3 }, .{ .radius = 1.5, .fill = p.txt });
    }
}
/// A small desktop with a message in one of its corners.
fn banner(v: *View, c: Rect, high: bool, side: prefs.Side) void {
    painted(v, v.s.choices().wallName(), c, pal.card, 1);
    strip(v, c, side);
    // Beside the dock, as on the screen.
    const w = @round(@min(c.w * 0.36, if (side == .dock) c.w / 2 - 46 - 9 - 8 else c.w));
    const b: Rect = .{ .x = c.right() - w - 9, .y = if (high) c.y + 9 + @as(f32, if (side != .bottom) 13 else 0) else c.bottom() - 9 - 27 - @as(f32, if (side != .bottom) 0 else 13), .w = w, .h = 27 };
    v.ui.list.box(b, .{ .radius = look.inner, .exponent = look.exponent, .fill = v.p.pop, .border = .{ .width = 1, .color = Color.white.withAlpha(0.17) } }, .{ .dy = 3, .blur = 8, .color = Color.black.withAlpha(0.267) }) catch |e| v.ui.fail(e);
    kit.box(v.ui, .{ .x = b.x + 8, .y = b.y + 8, .w = 11, .h = 11 }, .{ .radius = 3, .fill = v.p.cool });
    // The title and the text, or only the title, beside the middle of the sign.
    const lines: []const f32 = if (v.s.choices().notify.words) &.{ 0.5, 0.36 } else &.{0.5};
    const first = b.y + if (lines.len > 1) @as(f32, 8.5) else 12;
    // Two others, not the same ones moved.
    kit.elementN(v.ui, "mini words", lines.len * 2 + @intFromBool(high));
    for (lines, 0..) |part, i| kit.box(v.ui, .{ .x = b.x + 27, .y = first + 6.5 * @as(f32, @floatFromInt(i)), .w = b.w * part, .h = 3 }, .{ .radius = 1.5, .fill = if (i == 0) v.p.txt else v.p.track });
}
/// The lock screen, as small as that: its clock is where it will be. What comes and goes has a name of its own, or
/// what is drawn after it would be taken for something that moved, and be soft for a moment.
fn locked(v: *View, c: Rect, layout: @FieldType(prefs.Prefs.Lock, "layout")) void {
    const s = v.s;
    const name = if (s.choices().lock.wall.len > 0) s.choices().lock.wall else s.choices().wallName();
    const photo = sky.Kind.of(name) == .photo;
    painted(v, name, c, pal.card, 1);
    if (photo) v.box(c, pal.card, .hexAlpha(0x090b14, 0.44), null);
    const ink = if (photo) Color.hex(0xf4f5fb) else v.p.ink;
    // The real one is drawn from the screen's size, and so is this.
    const k = c.w / 1920;
    const at: lock.Places = .of(layout, 1920, c.h / k);
    const t = &s.app.now;
    if (if (s.app.seen) |all| c.y < all.bottom() and c.bottom() > all.y else true) s.clocked = true;
    const time: Time = .of(t, s.choices().panel.twelve, s.choices().lock.seconds);
    const size = at.big * k;
    const face: zui.text.Style = .{ .face = kit.Face.text.id(), .size = size, .spacing = -0.055 * size };
    var beside = face;
    beside.tabular = true;
    const lay = time.lay(v.ui.fonts, face, beside, c.x + at.x * k, at.middle) orelse return;
    const real = kit.sized(face);
    const top = c.y + (at.time + 0.4 * at.big) * k - (lay.ink.top + lay.ink.bottom) / 2 - v.ui.fonts.get(face.face).ascent(real.size);
    _ = zui.text.render.addText(&v.ui.list, v.ui.fonts, real, lay.x, top, ink, time.words(), null) catch |e| v.ui.fail(e);
    const which = @backingInt(layout);
    kit.elementN(v.ui, "mini seconds", which);
    if (time.seconds().len > 0) _ = zui.text.render.addText(&v.ui.list, v.ui.fonts, kit.sized(beside), lay.seconds, top, ink.withAlpha(Time.quiet), time.seconds(), null) catch |e| v.ui.fail(e);
    kit.elementN(v.ui, "mini date", which);
    var d: [48]u8 = undefined;
    const day = std.fmt.bufPrint(&d, "{s} {d} {s}", .{ clock.long_weekdays[t.weekday], t.day, clock.months[t.month - 1] }) catch return;
    _ = kit.put(v.ui, .{ .face = kit.Face.text.id(), .size = at.date_size * k, .tabular = true }, day, c.x + at.x * k, c.y + at.date * k, if (at.middle) .middle else .left, null, ink);
    // Who is asked: their picture, and a line for the name, which is too small to read.
    const man: f32 = 4;
    const name_w: f32 = 9;
    const left = c.x + at.x * k - if (at.middle) (man + 2 + name_w) / 2 else 0;
    const mid = c.y + at.man * k;
    kit.box(v.ui, .{ .x = left, .y = mid - man / 2, .w = man, .h = man }, .{ .radius = man / 2, .fill = v.p.hot });
    kit.box(v.ui, .{ .x = left + man + 2, .y = kit.onPixel(v.ui, mid), .w = name_w, .h = 1 }, .{ .fill = ink.withAlpha(0.6) });
    const show = &s.choices().lock;
    kit.elementN(v.ui, "mini waits", which);
    if (show.messages) hints(v, c, &at, k, show.previews, ink);
    // What plays: its picture, and a line.
    kit.elementN(v.ui, "mini song", which);
    if (show.music) {
        const y = c.bottom() - lock.song_up * k;
        const end = c.x + at.song * k;
        kit.box(v.ui, .{ .x = end - name_w - 2 - man, .y = y - man / 2, .w = man, .h = man }, .{ .radius = 1, .fill = v.p.cool });
        kit.box(v.ui, .{ .x = end - name_w, .y = kit.onPixel(v.ui, y), .w = name_w, .h = 1 }, .{ .fill = ink.withAlpha(0.6) });
    }
}
/// What waits, very small: three apps beside each other, or three messages with their words.
fn hints(v: *View, c: Rect, at: *const lock.Places, k: f32, previews: bool, ink: Color) void {
    const app: f32 = 3;
    const apart: f32 = 6;
    const wide = if (previews) app + 2 + 24 else 2 * apart + app;
    const x = c.x + at.right * k - if (at.middle) (c.w + wide) / 2 else wide;
    const y = c.y + at.side * k + 1;
    for (0..3) |i| {
        const on = apart * @as(f32, @floatFromInt(i));
        const box: Rect = if (previews) .{ .x = x, .y = y + on, .w = app, .h = app } else .{ .x = x + on, .y = y, .w = app, .h = app };
        kit.box(v.ui, box, .{ .radius = 1, .fill = ink.withAlpha(0.85) });
        if (previews) kit.box(v.ui, .{ .x = x + app + 2, .y = kit.onPixel(v.ui, box.y + 1), .w = ([_]f32{ 24, 17, 21 })[i], .h = 1 }, .{ .fill = ink.withAlpha(0.6) });
    }
}
fn desktop(v: *View, c: Rect, aside: bool, side: prefs.Side) void {
    painted(v, v.s.choices().wallName(), c, pal.card, 1);
    const p: Rect = .{ .x = c.x + c.w * @as(f32, if (aside) 0.09 else 0.27), .y = c.y + c.h * @as(f32, if (aside) 0.11 else 0.19), .w = c.w * 0.46, .h = c.h * 0.58 };
    v.ui.list.box(p, .{ .radius = look.inner, .exponent = look.exponent, .fill = v.t.content }, .{ .dy = 6, .blur = 15, .color = Color.black.withAlpha(0.267) }) catch |e| v.ui.fail(e);
    kit.clip(v.ui, .{ .x = p.x, .y = p.y, .w = p.w, .h = p.h * 0.18 });
    kit.box(v.ui, p, .{ .radius = look.inner, .exponent = look.exponent, .fill = v.p.pop });
    kit.unclip(v.ui);
    v.line(p.x, p.y + p.h * 0.18 - 1, p.w);
    v.box(.{ .x = p.x - 1, .y = p.y - 1, .w = p.w + 2, .h = p.h + 2 }, look.inner + 1, .transparent, Color.white.withAlpha(0.2));
    for ([_]f32{ 0.65, 0.65, 0.38 }, 0..) |part, i| {
        const y = p.y + p.h * 0.18 + p.w * 0.06 + (p.w * 0.06 + p.h * 0.05) * @as(f32, @floatFromInt(i));
        kit.box(v.ui, .{ .x = p.x + p.w * 0.1, .y = y, .w = p.w * part, .h = p.h * 0.05 }, .{ .radius = 2, .fill = v.p.track });
    }
    strip(v, c, side);
}

/// Our pointer on a small desktop, twice as large as it is, half of it on a window and half beside it.
fn pointerOn(v: *View, c: Rect, body: pointer.Body) void {
    desktop(v, c, false, v.s.choices().panel.side);
    const f = v.ui.info.scale.factor();
    const made = v.s.pictures.pointerIn(body, @intFromFloat(@round(240 * f))) orelse return;
    const tip = [2]f32{ @floatFromInt(made.tip[0]), @floatFromInt(made.tip[1]) };
    kit.elementN(v.ui, "mini pointer", @backingInt(body));
    v.ui.list.image(.{ .rect = .{
        .x = kit.onPixel(v.ui, c.x + c.w * 0.68) - tip[0] / f,
        .y = kit.onPixel(v.ui, c.y + c.h * 0.44) - tip[1] / f,
        .w = @as(f32, @floatFromInt(made.image.width)) / f,
        .h = @as(f32, @floatFromInt(made.image.height)) / f,
    }, .image = made.image }) catch |e| v.ui.fail(e);
}

/// The panel of a small desktop, and its dock, on what they stand on.
fn strip(v: *View, c: Rect, side: prefs.Side) void {
    const p = v.p;
    const k = &v.s.choices().panel;
    const solid = if (p.light) Color.white else p.bar.mix(p.ink, 0.2);
    const Look = struct {
        under: Color,
        ink: Color,

        fn of(q: *const look.Pal, under: Color, how: prefs.Fill) @This() {
            return switch (how) {
                .clear => .{ .under = .transparent, .ink = .white },
                .glass, .adaptive => .{ .under = under.withAlpha(0.62), .ink = q.txt },
                .solid => .{ .under = under, .ink = q.txt },
            };
        }
    };
    const fill = if (side == .dock) k.bar else k.low;
    var on: Look = .of(p, solid, fill);
    // By day the painted wallpapers are pale at the top, and the signs there are dark.
    if (fill == .clear and side == .dock and p.light and sky.Kind.of(v.s.choices().wallName()) != .photo) on.ink = p.txt;
    const tall: f32 = 11;
    const r: Rect = .{ .x = c.x, .y = if (side == .bottom) c.bottom() - tall else c.y, .w = c.w, .h = tall };
    // Clear: only the signs at the right have a ground.
    const from = if (fill == .clear) c.right() - 42 else c.x;
    kit.clip(v.ui, .{ .x = from, .y = r.y, .w = c.right() - from, .h = tall });
    v.box(c, pal.card, if (fill == .clear) solid else on.under, null);
    kit.unclip(v.ui);
    for ([_][2]f32{ .{ 36, 4 }, .{ 28, 4 }, .{ 20, 14 } }) |q| kit.box(v.ui, .{ .x = c.right() - q[0], .y = r.y + 4, .w = q[1], .h = 3 }, .{ .radius = 1.5, .fill = p.txt });
    for (0..3) |i| kit.box(v.ui, .{ .x = c.x + 6 + 8 * @as(f32, @floatFromInt(i)), .y = r.y + 4, .w = 4, .h = 3 }, .{ .radius = 1, .fill = on.ink });
    if (side != .dock) {
        for (0..7) |i| kit.box(v.ui, .{ .x = kit.onPixel(v.ui, c.x + c.w / 2 - 26) + 8 * @as(f32, @floatFromInt(i)), .y = r.y + 4, .w = 4, .h = 3 }, .{ .radius = 1, .fill = on.ink });
        return;
    }
    if (!k.dock.on) return;
    const below: Look = .of(p, solid, k.dock.fill);
    const long = 92;
    const thick = 17;
    const up = k.dock.edge != .bottom;
    const d: Rect = .{
        .x = kit.onPixel(v.ui, switch (k.dock.edge) {
            .bottom => c.x + c.w / 2 - long / 2,
            .left => c.x + 6,
            .right => c.right() - 6 - thick,
        }),
        .y = kit.onPixel(v.ui, if (up) c.y + (c.h - long) / 2 + 4 else c.bottom() - 6 - thick),
        .w = if (up) thick else long,
        .h = if (up) long else thick,
    };
    if (k.dock.fill != .clear) kit.box(v.ui, d, .{ .radius = 7, .exponent = look.exponent, .fill = below.under });
    for (0..7) |i| {
        const along = 6 + 12.17 * @as(f32, @floatFromInt(i));
        kit.box(v.ui, .{ .x = d.x + if (up) 5 else along, .y = d.y + if (up) along else 5, .w = 7, .h = 7 }, .{ .radius = 1.5, .fill = below.ink });
    }
}

// ── displays ─────────────────────────────────────────────────────────────────────────────────

/// Every display as it is: its shape, and the wallpaper on it.
fn monitors(v: *View, top: f32) f32 {
    const s = v.s;
    const all = s.screens.items;
    const high: f32 = 204;
    kit.element(v.ui, "displays");
    v.box(.{ .x = v.left, .y = top, .w = v.right - v.left, .h = high }, look.round, v.p.flat, null);
    if (all.len == 0) return high;
    const gap: f32 = 40;
    const n: f32 = @floatFromInt(all.len);
    const most = @min(192, (v.right - v.left - 48 - gap * (n - 1)) / n);
    var size: [8][2]f32 = undefined;
    var whole: f32 = -gap;
    for (all[0..@min(8, all.len)], 0..) |*o, i| {
        const m = o.mode(null);
        const wide: f32 = @floatFromInt(@max(1, m.width));
        const tall: f32 = @floatFromInt(@max(1, m.height));
        const k = @min(most / wide, 108 / tall);
        size[i] = .{ @round(wide * k), @round(tall * k) };
        whole += @max(size[i][0], most * 0.8) + gap;
    }
    var x = (v.left + v.right - whole) / 2;
    var arena: std.heap.ArenaAllocator = .init(v.app.gpa);
    defer arena.deinit();
    const a = arena.allocator();
    for (all[0..@min(8, all.len)], 0..) |*o, i| {
        const cell = @max(size[i][0], most * 0.8);
        const r: Rect = .{ .x = @round(x + (cell - size[i][0]) / 2), .y = top + 24 + (108 - size[i][1]) / 2, .w = size[i][0], .h = size[i][1] };
        const id: Id = .{ .what = .monitor, .n = i };
        if (all.len > 1) {
            if (v.press(id, r).hit) v.does(.{ .set = .{ .id = id, .v = .{ .pick = i } } });
        } else kit.elementN(v.ui, "monitor", i);
        painted(v, s.choices().wallName(), r, 8, 1);
        v.box(.{ .x = r.x - 1, .y = r.y - 1, .w = r.w + 2, .h = r.h + 2 }, 9, .transparent, v.p.dim);
        var b: [24]u8 = undefined;
        const name = if (all.len > 1) std.fmt.bufPrint(&b, "Display {d}", .{i + 1}) catch "" else "Display";
        if (all.len > 1) {
            const on = i == @min(s.screen, all.len - 1);
            if (on) v.outline(r, 8, 3, v.p.hot);
            if (s.ringed and s.focused(id)) v.outline(r, 8, if (on) 6 else 3, v.p.cool);
            _ = v.put(faces.big, name[8..], r.x + r.w / 2, r.y + r.h / 2 + 1, .middle, null, Color.black.withAlpha(0.45));
            _ = v.put(faces.big, name[8..], r.x + r.w / 2, r.y + r.h / 2, .middle, null, .white);
        }
        _ = v.put(faces.strong, name, x + cell / 2, top + 154, .middle, null, v.p.ink);
        const m = o.now orelse o.mode(null);
        const words = a.print("{s} · {s}", .{ screens.dots(a, .{ m.width, m.height }), screens.hertz(a, m.rate, o.rates(a, .{ m.width, m.height })) }) catch "";
        _ = v.put(faces.body, words, x + cell / 2, top + 176, .middle, cell + gap - 8, v.p.sub);
        x += cell + gap;
    }
    return high;
}

/// Who is logged in. Their picture, or the sky of their letter, is what they are known by, also on the login screen.
fn me(v: *View, r: *const Row, top: f32) f32 {
    const q = r.kind.me;
    const big = 72;
    const mid = top + big / 2;
    kit.element(v.ui, "me");
    if (v.s.found) |*f| if (f.id.eql(r.id)) {
        v.found = .{ .x = v.left, .y = top, .w = v.right - v.left, .h = big };
    };
    people.draw(v.ui, v.app, &q.is, q.name, v.left + big / 2, mid, big, 1);
    // The picture, if there is one, and the skies. In a narrow window they go under the name.
    const own: usize = @intFromBool(q.is.photo.len > 0);
    const many = own + people.many;
    const now = if (q.is.shown().len > 0) 0 else own + @min(q.is.hue, people.many - 1);
    const apart = 34 + 8;
    const all: f32 = apart * @as(f32, @floatFromInt(many)) - 8;
    const x = v.left + big + 18;
    const beside = v.right - x - all - 24 > 120;
    _ = v.put(faces.me, q.name, x, if (q.words.len > 0) mid - 11 else mid, .left, if (beside) v.right - x - all - 24 else v.right - x, v.p.ink);
    _ = v.put(faces.plain, q.words, x, mid + 13, .left, null, v.p.sub);
    const row_mid = if (beside) mid else top + big + 16 + 17;
    const from = if (beside) v.right - all else v.left;
    const whole: Rect = .{ .x = from, .y = row_mid - 17, .w = all, .h = 34 };
    if (v.s.stop(r.id, whole)) |a| {
        const next = switch (a) {
            .less, .up => now -| 1,
            .more, .down => @min(many - 1, now + 1),
            .first => 0,
            .last => many - 1,
            .press => now,
        };
        if (next != now) choose(v, r.id, next, own);
    }
    for (0..many) |i| {
        const at = from + 17 + apart * @as(f32, @floatFromInt(i));
        const k = kit.pressN(v.ui, "sky", i, kit.seen(v.app, .{ .x = at - 17, .y = row_mid - 17, .w = 34, .h = 34 }));
        kit.elementN(v.ui, "sky", i);
        if (k.hit) {
            v.s.take(r.id);
            if (i != now) choose(v, r.id, i, own);
        }
        if (i == now) ring(v, at, row_mid, 19, 2, v.p.hot) else if (k.over) ring(v, at, row_mid, 18, 1, v.p.dim);
        if (i == now and v.s.ringed and v.s.focused(r.id)) ring(v, at, row_mid, 22, 2, v.p.cool);
        const one: prefs.Prefs.Me = if (i < own) .{ .photo = q.is.photo } else .{ .hue = @intCast(i - own) };
        people.draw(v.ui, v.app, &one, q.name, at, row_mid, 30, 1);
    }
    return row_mid + 17 - top + if (beside) @as(f32, 19) else 0;
}
/// The picture counts as the one after the skies.
fn choose(v: *View, id: state.Id, i: usize, own: usize) void {
    v.does(.{ .set = .{ .id = id, .v = .{ .pick = if (i < own) people.many else i - own } } });
}
fn ring(v: *View, x: f32, y: f32, radius: f32, thick: f32, color: Color) void {
    kit.box(v.ui, .{ .x = x - radius, .y = y - radius, .w = 2 * radius, .h = 2 * radius }, .{ .radius = radius, .exponent = draw.circle_exponent, .border = .{ .width = thick, .color = color } });
}
fn brand(v: *View, top: f32) f32 {
    const high: f32 = 108;
    kit.element(v.ui, "brand");
    v.box(.{ .x = v.left, .y = top, .w = v.right - v.left, .h = high }, look.round, v.p.flat, null);
    const x = v.left + 51;
    const y = top + high / 2;
    // The ring: what is above is warm, what is at the left cool.
    arc(v, x, y, 315, 495, v.p.ink);
    arc(v, x, y, 135, 225, v.p.cool);
    arc(v, x, y, 225, 315, v.p.hot);
    _ = v.put(faces.brand, "RyOS", v.left + 93, top + 42, .left, null, v.p.ink);
    _ = v.put(faces.small, "Experimental desktop", v.left + 93, top + 72, .left, null, v.p.sub);
    return high;
}
/// A piece of a ring 50 wide and 4 thick. Degrees go round as a clock does, from the right.
fn arc(v: *View, x: f32, y: f32, from: f32, to: f32, color: Color) void {
    const steps = 48;
    var points: [2 * (steps + 1)][2]f32 = undefined;
    for (0..steps + 1) |i| {
        const a = std.math.degreesToRadians(from + (to - from) * @as(f32, @floatFromInt(i)) / steps);
        points[i] = .{ 25 + 25 * @cos(a), 25 + 25 * @sin(a) };
        points[2 * steps + 1 - i] = .{ 25 + 21 * @cos(a), 25 + 21 * @sin(a) };
    }
    v.ui.list.path(.{ .x = x - 25, .y = y - 25, .w = 50, .h = 50 }, .{ 50, 50 }, &.{&points}, .{ .fill = color }) catch |e| v.ui.fail(e);
}

// ── what was found ───────────────────────────────────────────────────────────────────────────

fn results(v: *View, top: f32) f32 {
    const s = v.s;
    var y = top + 4;
    if (s.hits.len == 0) {
        kit.element(v.ui, "nothing");
        var b: [1200]u8 = undefined;
        const typed = std.mem.trim(u8, s.field.text(), " ");
        const words = std.fmt.bufPrint(&b, "No results for “{s}”. Try another word.", .{typed}) catch "";
        return y + 20 + 21 * @as(f32, @floatFromInt(v.lines(faces.plain, words, v.left, y + 14, v.right - v.left, 21, v.p.sub)));
    }
    for (s.hits, 0..) |*h, i| {
        const r: Rect = .{ .x = v.left - 10, .y = y, .w = v.right - v.left + 20, .h = 56 };
        const k = kit.pressN(v.ui, "result", i, kit.seen(v.app, r));
        kit.elementN(v.ui, "result", i);
        const picked = i == s.cursor;
        if (picked or k.over or k.down) v.box(r, look.inner, if (picked) v.p.flat else v.p.over, null);
        if (picked) kit.box(v.ui, .{ .x = r.x, .y = r.y + 20, .w = 3, .h = 16 }, .{ .radius = 1.5, .fill = v.p.hot });
        v.sign(pages.sign(h.page), r.x + 26, r.y + 28, v.p.sub);
        _ = v.put(faces.label, h.row.alone(), r.x + 48, r.y + 18, .left, r.w - 90, v.t.key);
        _ = v.put(faces.help, pages.title(h.page), r.x + 48, r.y + 39, .left, r.w - 90, v.p.sub);
        v.sign(.after, r.right() - 18, r.y + 28, v.p.sub);
        if (k.hit) v.does(.{ .hit = i });
        if (picked and s.reveal) {
            s.reveal = false;
            const area = s.scroll.area;
            if (r.y < area.y + 8) s.scroll.wheel(v.app, r.y - area.y - 8) else if (r.bottom() > area.bottom() - 8) s.scroll.wheel(v.app, r.bottom() - area.bottom() + 8);
            v.ui.refresh();
        }
        y += 58;
    }
    return y;
}

/// The chosen fonts, seen before they are read about.
fn sample(v: *View, top: f32) f32 {
    kit.element(v.ui, "sample");
    const r: Rect = .{ .x = v.left, .y = top, .w = v.right - v.left, .h = 124 };
    v.box(r, pal.card, v.p.flat, null);
    const lines = [_][]const u8{ "$ sudo pacman -Syu", "0O 1lI {} => 12 345" };
    const w = @min(@ceil(@max(v.wide(faces.code, lines[0]), v.wide(faces.code, lines[1]))) + 32, r.w - 52);
    const q: Rect = .{ .x = r.right() - 26 - w, .y = r.y + 26, .w = w, .h = 72 };
    const room = q.x - 28 - r.x - 26;
    _ = v.put(faces.brand, "Morning light", r.x + 26, r.y + 50, .left, room, v.p.ink);
    _ = v.put(faces.help, "The quick brown fox jumps over the lazy dog.", r.x + 26, r.y + 82, .left, room, v.p.sub);
    v.box(q, 8, v.p.flat, null);
    for (lines, 0..) |l, i| _ = v.put(faces.code, l, q.x + 16, q.y + 24 + 24 * @as(f32, @floatFromInt(i)), .left, w - 31, v.p.ink);
    return r.h;
}

// ── what opens over the page ─────────────────────────────────────────────────────────────────

/// The names of the choice whose list is open, and which one it is now.
pub fn choicesOf(s: *Settings, id: Id) ?struct { names: []const []const u8, now: ?usize } {
    for (s.rowsNow()) |g| for (g.rows) |r| if (r.id.eql(id) and r.kind == .select) return .{ .names = r.kind.select.names, .now = r.kind.select.now };
    return null;
}

const menu_row = 32;
fn menu(v: *View) void {
    const s = v.s;
    const m = &s.menu.?;
    const all = choicesOf(s, m.id) orelse {
        s.menu = null;
        return;
    };
    // Whatever else is pressed only closes it.
    const veil = kit.press(v.ui, "veil", .{ .x = 0, .y = 0, .w = v.w, .h = v.h });
    if (veil.hit) v.does(.{ .menu = null });
    const whole: f32 = menu_row * @as(f32, @floatFromInt(all.names.len)) + 8;
    const under = v.h - 10 - (m.r.bottom() + 4);
    const over = m.r.y - 4 - (head + 4);
    const down = under >= @min(whole, 232) or under >= over;
    const high = @min(whole, @min(if (down) under else over, 392));
    const wide = @max(m.r.w, @min(360, v.s.widget(m.id).wide + 44));
    const r: Rect = .{ .x = m.r.right() - wide, .y = if (down) m.r.bottom() + 4 else m.r.y - 4 - high, .w = wide, .h = high };
    // Nothing under it can be pressed through its edges.
    _ = v.ui.handle("menu", r);
    kit.element(v.ui, "menu");
    v.ui.list.box(r, .{ .radius = look.round, .exponent = look.exponent, .fill = v.p.pop }, .{ .dy = look.near.down, .blur = look.near.blur, .color = v.p.shade }) catch |e| v.ui.fail(e);
    v.box(r, look.round, .transparent, v.p.edge);
    if (m.fresh) {
        // What is chosen is in sight at once.
        m.scroll.to = std.math.clamp(menu_row * (@as(f32, @floatFromInt(m.at)) + 0.5) - high / 2 + 4, 0, @max(0, whole - high));
        m.scroll.at.jump(m.scroll.to) catch {};
        m.fresh = false;
    }
    if (m.follow) {
        m.follow = false;
        const top = menu_row * @as(f32, @floatFromInt(m.at));
        m.scroll.to = std.math.clamp(m.scroll.to, @max(0, top + menu_row + 8 - high), top);
    }
    const area: Rect = .{ .x = r.x, .y = r.y + 1, .w = r.w, .h = r.h - 2 };
    const at = m.scroll.begin(v.ui, v.app, area, whole - 2);
    defer m.scroll.end(v.ui, v.app);
    for (all.names, 0..) |n, i| {
        const q: Rect = .{ .x = r.x + 4, .y = r.y + 4 + menu_row * @as(f32, @floatFromInt(i)) - at, .w = r.w - 8, .h = menu_row };
        if (q.bottom() < r.y or q.y > r.bottom()) continue;
        const ground_: Rect = .{ .x = q.x, .y = q.y + 1, .w = q.w, .h = q.h - 2 };
        const k = kit.pressN(v.ui, "choice", i, kit.seen(v.app, q));
        kit.elementN(v.ui, "choice", i);
        if (k.over and s.pointed) m.at = i;
        if (m.at == i) v.box(ground_, look.inner, if (k.down) v.p.on else v.p.over, null);
        if (all.now == i) kit.box(v.ui, .{ .x = q.x, .y = q.y + 9, .w = 2, .h = 14 }, .{ .radius = 1, .fill = v.p.hot });
        _ = v.put(faces.choice, n, q.x + 10, q.y + menu_row / 2, .left, q.w - 20, if (all.now == i) v.p.ink else v.p.txt);
        if (k.hit) v.does(.{ .set = .{ .id = m.id, .v = .{ .pick = i } } });
    }
}

fn snack(v: *View) void {
    const s = v.s;
    if (s.snack.until <= s.app.time) return;
    kit.element(v.ui, "snack");
    const words = s.snack.words.slice();
    const w = @min(v.wide(faces.body, words), (v.w - v.rail) * 0.9 - 32);
    const r: Rect = .{ .x = v.rail + (v.w - v.rail - w - 32) / 2, .y = v.h - 16 - 37, .w = w + 32, .h = 37 };
    v.ui.list.box(r, .{ .radius = 8, .exponent = look.exponent, .fill = v.t.key }, .{ .dy = look.near.down, .blur = look.near.blur, .color = Color.black.withAlpha(0.2) }) catch |e| v.ui.fail(e);
    _ = v.put(faces.body, words, r.x + 16, r.y + 18, .left, w + 1, v.t.content);
}

fn dialog(v: *View) void {
    const s = v.s;
    const d = &s.dialog.?;
    // Only what is in it can be reached.
    s.stops.clearRetainingCapacity();
    _ = v.ui.handle("dialog veil", .{ .x = 0, .y = 0, .w = v.w, .h = v.h });
    kit.element(v.ui, "dialog");
    kit.box(v.ui, .{ .x = 0, .y = 0, .w = v.w, .h = v.h }, .{ .fill = if (v.p.light) .hexAlpha(0x1a2144, 0.2) else .hexAlpha(0x05060c, 0.4) });
    const no: Id = .{ .what = .no };
    const yes: Id = .{ .what = .yes };
    var q: question.Question = .{
        .art = switch (d.what) {
            .display => .{ .count = .{
                .left = @intCast((d.until -| s.app.time + second - 1) / second),
                .part = @as(f32, @floatFromInt((d.until -| s.app.time + second - 1) / second)) / 15,
            } },
            .forget => .{ .sign = .windows },
            .keys => .{ .sign = .keyboard },
            .reset_keys => .{ .sign = .again },
            .wifi => .{ .sign = .wifi },
            .admin, .password => .{ .sign = .padlock },
            .clear, .clear_recent => .{ .sign = .trash },
        },
        .title = d.title.slice(),
        .words = d.words.slice(),
        .keys = if (d.what != .keys) .no else if (d.ready) .pressed else .said,
        .yes = d.yes,
        .no = d.no,
        .ready = d.ready,
        .on = if (!s.ringed) .nothing else if (s.focused(no)) .no else if (s.focused(yes)) .yes else .nothing,
    };
    var b: [200]u8 = undefined;
    if (d.secret) question.withPassword(&q, &d.ask, s.app.time, &b);
    if (d.what == .password) {
        const c = &s.change_password;
        q.password.?.hint = c.words().hint;
        if (q.wrong != null and c.wrong.len > 0) {
            q.wrong = c.wrong;
            // What can be made good in the field is seen on it.
            q.bad = c.then.len > 0;
        }
    }
    const high = question.height(v.ui.fonts, &q);
    const r: Rect = .{ .x = @round((v.w - question.wide) / 2), .y = @round((v.h - high) / 2 - v.h * 0.04), .w = question.wide, .h = high };
    kit.groundOf(v.ui, v.app, r, look.far, v.p.pop);
    const said = question.view(v.ui, v.app, r, &q, &d.ask.moves);
    const by_no = s.stop(no, said.no) == .press;
    const by_yes = s.stop(yes, said.yes) == .press;
    if (said.hit == .no or by_no) v.does(.{ .answer = false }) else if (said.hit == .yes or by_yes and q.ready) v.does(.{ .answer = true });
    if (said.hit == .eye) {
        d.ask.shown = !d.ask.shown;
        s.stir();
    }
}

/// The one that was made for it. It isn't made here: that takes as long as twenty pictures of the window. While the window
/// isn't as large as the screen yet, or with a scale that gives no whole number of dots, it has another size than the window.
fn filled(v: *View, name: []const u8) void {
    const image = v.s.pictures.screenful(name) orelse return painted(v, name, .{ .x = 0, .y = 0, .w = v.w, .h = v.h }, 0, 1);
    const k = v.ui.info.scale.factor();
    var w = @as(f32, @floatFromInt(image.width)) / k;
    var h = @as(f32, @floatFromInt(image.height)) / k;
    // One dot more or less: each stays a dot of the screen.
    if (@abs(w - v.w) * k > 2 or @abs(h - v.h) * k > 2) {
        const fill = @max(v.w / w, v.h / h);
        w *= fill;
        h *= fill;
    }
    const r: Rect = .{ .x = if (w - v.w > 2) (v.w - w) / 2 else 0, .y = if (h - v.h > 2) (v.h - h) / 2 else 0, .w = w, .h = h };
    v.ui.list.image(.{ .rect = r, .radius = 0, .image = image, .opacity = 1 }) catch |e| v.ui.fail(e);
}
/// One wallpaper as large as the screen.
fn viewer(v: *View, name: []const u8) void {
    const s = v.s;
    s.stops.clearRetainingCapacity();
    kit.element(v.ui, "viewer");
    filled(v, name);
    const close: Rect = .{ .x = v.w - 54, .y = 20, .w = 34, .h = 34 };
    const id: Id = .{ .what = .done };
    const k = v.press(id, close);
    kit.circle(v.ui, close.x + 17, close.y + 17, 17, .hexAlpha(0x101116, if (k.over) 1 else 0.8));
    v.sign(.close, close.x + 17, close.y + 17, .white);
    v.ring(id, close, 17);
    if (k.hit) v.does(.{ .look = null });

    const now = std.mem.eql(u8, name, s.wallNow());
    const words = pictures.titleOf(name);
    const use = if (now) "Done" else "Use wallpaper";
    const named = std.math.clamp(v.wide(faces.body, words), 95, @max(95, v.w * 0.25));
    const last = v.buttonWidth(use, false);
    const w = 8 + 28 + 6 + named + 6 + 28 + 6 + last + 8;
    const r: Rect = .{ .x = @round((v.w - w) / 2), .y = v.h - 32 - 48, .w = w, .h = 48 };
    kit.element(v.ui, "viewer bar");
    _ = v.ui.handle("viewer bar", r);
    v.ui.list.box(r, .{ .radius = look.round, .exponent = look.exponent, .fill = v.p.pop }, .{ .dy = 4, .blur = 18, .color = Color.black.withAlpha(0.27) }) catch |e| v.ui.fail(e);
    const mid = r.y + 24;
    var x = r.x + 8;
    if (step(v, .before, .before, x, mid)) v.does(.{ .look = -1 });
    x += 34;
    _ = v.put(faces.body, words, x + named / 2, mid, .middle, named + 0.5, v.p.ink);
    x += named + 6;
    if (step(v, .after, .after, x, mid)) v.does(.{ .look = 1 });
    x += 34;
    if (v.solid(.{ .what = .yes }, x, mid, 32, use, true)) v.does(.{ .look = 0 });
}
fn step(v: *View, what: pages.What, sign: kit.Sign, x: f32, mid: f32) bool {
    const r: Rect = .{ .x = x, .y = mid - 14, .w = 28, .h = 28 };
    const k = v.press(.{ .what = what }, r);
    if (k.over or k.down) v.box(r, look.inner, v.p.on, null);
    v.sign(sign, x + 14, mid, if (k.over) v.p.ink else v.p.sub);
    v.ring(.{ .what = what }, r, look.inner);
    return k.hit;
}
