//! The menu of the right mouse button.

const std = @import("std");
const zui = @import("zui");
const kit = @import("kit.zig");
const look = @import("look.zig");
const app_mod = @import("app.zig");
const App = app_mod.App;
const Ui = zui.Ui;
const Rect = zui.draw.Rect;
const put = kit.put;
const style = kit.style;

fn kindOf(m: *const app_mod.Menu) look.Menu {
    return if (m.tray == 0) .ours else .app;
}

/// So wide at most, when an app names its rows, and the names of files, which are long now and then.
const widest = 420;
const widest_file = 300;

/// One row, of our own menus or of an app's.
const Row = struct {
    words: []const u8,
    off: bool = false,
    line: bool = false,
    on: bool = false,
    more: bool = false,
    back: bool = false,
    picture: ?zui.draw.canvas.Image = null,
    icon: []const u8 = "",
    sign: ?kit.Sign = null,
    id: i32 = 0,
    deed: app_mod.Deed = .open,
    nth: u8 = 0,
};

fn rowOf(app: *const App, m: *const app_mod.Menu, i: usize) ?Row {
    if (m.tray == 0) {
        if (i >= m.len) return null;
        const q = &m.items[i];
        var words = q.words;
        var sign = signOf(q);
        if (q.deed == .recent and q.nth < app.recents.all.len) {
            words = app.recents.all[q.nth].words;
            sign = if (isPicture(words)) .do_picture else .do_file;
        }
        if (q.deed == .offer) {
            const o = if (app.apps.find(m.app.slice())) |a| a.offers else &.{};
            words = if (q.nth < o.len) o[q.nth].words else "";
            if (q.nth < o.len) sign = switch (o[q.nth].about) {
                .private => .do_private,
                .settings => .do_settings,
                .window => .do_window,
                .person => .do_person,
                .other => .do_start,
            };
        }
        return .{ .words = words, .off = q.off or words.len == 0, .line = q.line, .on = q.on, .more = q.deed == .move, .sign = sign, .deed = q.deed, .nth = q.nth };
    }
    const o = if (app.tray.menu) |*o| o else return null;
    if (o.item != m.tray) return null;
    const under = o.under();
    var k = i;
    if (o.deep > 0) {
        if (i == 0) return .{ .words = o.rows.find(under).?.words, .back = true };
        k -= 1;
    }
    const q = o.rows.at(under, k) orelse return null;
    return .{ .words = q.words, .off = q.off, .line = q.line or (o.deep > 0 and k == 0), .on = q.mark == .on, .more = q.sub, .picture = app.tray.image(q.points), .icon = q.icon, .id = q.id };
}

fn isPicture(name: []const u8) bool {
    for ([_][]const u8{ ".png", ".jpg", ".jpeg", ".webp", ".gif", ".svg", ".avif", ".heic" }) |end| if (std.ascii.endsWithIgnoreCase(name, end)) return true;
    return false;
}
/// What stands before the words. Two words that turn into each other have two signs.
fn signOf(q: *const app_mod.Menu.Item) ?kit.Sign {
    return switch (q.deed) {
        .open, .file, .show => .do_open,
        .admin => .do_root,
        .favourite => if (std.mem.startsWith(u8, q.words, "Remove")) .do_unstar else .do_star,
        .beside, .folder => .do_folder,
        .pin => if (std.mem.eql(u8, q.words, "Unpin")) .do_unpin else .do_pin,
        .new_window => .do_window,
        .all_windows => .do_windows,
        .offer, .recent, .to, .everywhere => null,
        .close => .do_close,
        .move => .do_move,
        .monitor => .do_monitor,
        .edit => .do_settings,
        .hide_dock => if (std.mem.startsWith(u8, q.words, "Stop")) .do_dock else .do_no_dock,
        .rename => .do_rename,
        .apart => .do_apart,
        .out => .do_out,
        .paste => .do_paste,
        .undo => .do_undo,
        .wallpaper => .do_picture,
        .displays => .do_screen,
        .copy => .do_copy,
        .remove => .do_remove,
    };
}

/// Words begin further in where a row has a picture, or a way back.
fn indent(app: *const App, m: *const app_mod.Menu) f32 {
    if (m.tray == 0) return 24;
    var i: usize = 0;
    while (rowOf(app, m, i)) |q| : (i += 1) if (q.picture != null or q.icon.len > 0 or q.back) return 24;
    return 0;
}

/// 4 around, 2 between, and 7 for a line. A long one of an app is cut at the screen's height, and moves.
pub fn sizeOf(app: *const App, fonts: *const zui.text.Fonts, m: *const app_mod.Menu) [2]f32 {
    var w: f32 = 128;
    const words = kindOf(m).words;
    const in = indent(app, m);
    var i: usize = 0;
    while (rowOf(app, m, i)) |q| : (i += 1) {
        w = @max(w, @min(@as(f32, if (q.deed == .recent) widest_file else widest), @ceil(kit.measure(fonts, style(if (q.back) .medium else .text, words), q.words)) + 24 + 8 + in + if (q.more) @as(f32, 20) else 0));
    }
    return .{ w, @min(app.screen[1] - app.high() - 16, high(app, m)) };
}
fn high(app: *const App, m: *const app_mod.Menu) f32 {
    var h: f32 = 8 - 2;
    var i: usize = 0;
    while (rowOf(app, m, i)) |q| : (i += 1) h += kindOf(m).row + 2 + if (q.line) @as(f32, 7) else 0;
    return h;
}

/// Where a row begins, from the top of its menu.
fn rowAt(app: *const App, m: *const app_mod.Menu, n: usize) f32 {
    var y: f32 = 4;
    for (0..n + 1) |i| {
        const q = rowOf(app, m, i) orelse break;
        if (q.line) y += 7;
        if (i < n) y += kindOf(m).row + 2;
    }
    return y;
}

/// The one beside the row "Move to workspace": its first row is as high as that one, if there is room. `menu`: where that is.
pub fn sideOf(app: *const App, menu: Rect) ?Rect {
    const m = app.sideMenu() orelse return null;
    const size: [2]f32 = .{ cell + 8, 4 + sideAt(m.len) - 2 + 4 };
    const from = &app.menu.?;
    const n = for (from.items[0..from.len], 0..) |*i, k| {
        if (i.deed == .move) break k;
    } else return null;
    const gap = 4;
    const right = menu.right() + gap;
    const at = limits(app);
    // A dock at that side keeps its place.
    const wall = app.screen[0] - 8 - if (from.dock and app.choices().panel.dock.edge == .right) app.dock.head() else 0;
    return .{
        .x = if (right + size[0] <= wall) right else @max(8, menu.x - gap - size[0]),
        .y = @max(at[0] + 8, @min(menu.y + rowAt(app, from, n) - 4 - (cell - look.Menu.ours.row) / 2, at[1] - 8 - size[1])),
        .w = size[0],
        .h = size[1],
    };
}
/// Its cells are squares, as those of the workspaces on the panel.
const cell = 28;
/// Where a cell begins, from the first one. A line is after the pin.
fn sideAt(k: usize) f32 {
    return (cell + 2) * @as(f32, @floatFromInt(k)) + if (k > 0) @as(f32, 7) else 0;
}

/// From where to where on the screen a menu may be, above and below.
fn limits(app: *const App) [2]f32 {
    const m = &app.menu.?;
    const beside_dock = m.dock and app.choices().panel.dock.edge != .bottom;
    return .{
        if (app.low()) 0 else app.high(),
        app.screen[1] - if (m.dock and !beside_dock) app.dock.head() else if (app.low()) app.high() else 0,
    };
}

/// Where it opens, on the screen: whole, and 8 from every edge.
pub fn placeOf(app: *const App, size: [2]f32) [2]f32 {
    const m = &app.menu.?;
    const edge = app.choices().panel.dock.edge;
    const beside_dock = m.dock and edge != .bottom;
    const bottom = app.low() or m.dock and !beside_dock;
    const top, const end = limits(app);
    // Beside the mouse, on the other side of it where there is no room: never under it, where the next press would choose
    // something.
    if (m.y) |y| return .{
        beside(m.x, size[0], 8, app.screen[0] - 8),
        beside(y, size[1], top + 8, end - 8),
    };
    if (beside_dock) return .{
        if (edge == .left) app.dock.head() + 8 else app.screen[0] - app.dock.head() - 8 - size[0],
        @max(top + 8, @min(@round(m.x - size[1] / 2), end - 8 - size[1])),
    };
    return .{
        @max(8, @min(@round(m.x - size[0] / 2), app.screen[0] - size[0] - 8)),
        if (bottom) end - 8 - size[1] else top + 8,
    };
}

fn beside(at: f32, size: f32, from: f32, to: f32) f32 {
    if (at + 2 + size <= to) return @max(from, at + 2);
    if (at - 2 - size >= from) return @min(to, at - 2) - size;
    return @max(from, to - size);
}

test beside {
    try std.testing.expectEqual(102, beside(100, 50, 8, 200));
    try std.testing.expectEqual(98, beside(150, 50, 8, 200));
    // Room on neither side: as far in as it goes.
    try std.testing.expectEqual(20, beside(100, 180, 8, 200));
    try std.testing.expectEqual(150, beside(500, 50, 8, 200));
}

/// So long the menu beside a row stays when the mouse goes over another row, as on a slanting way to it.
const patience = 250 * std.time.ns_per_ms;

/// When the menu beside a row closes, if the mouse stays where it is.
pub fn step(app: *App) ?u64 {
    const m = &(app.menu orelse return null);
    const at = (m.left orelse return null) + patience;
    if (app.time < at) return at;
    m.side = false;
    m.left = null;
    app.stir();
    return null;
}

pub fn view(ui: *Ui, app: *App, r: Rect) void {
    if (app.menu) |*m| draw(ui, app, m, r);
}
/// A pin for all workspaces, and one number for each. Where the app is has the ground it has on the panel.
pub fn viewSide(ui: *Ui, app: *App, r: Rect) void {
    const m = app.sideMenu() orelse return;
    const p = &app.pal;
    kit.level(ui, r.x + 8, r.y + 4 + cell + 4, r.w - 16, p.hair);
    var hit: ?*const app_mod.Menu.Item = null;
    for (m.items[0..m.len], 0..) |*i, k| {
        const q: Rect = .{ .x = r.x + 4, .y = r.y + 4 + sideAt(k), .w = cell, .h = cell };
        const h = kit.pressN(ui, "item", k, q);
        kit.elementN(ui, "item", k);
        // The mouse has arrived: the row beside it may keep it open.
        if (h.over and app.menu.?.left != null) {
            app.menu.?.left = null;
            app.stir();
        }
        if (i.on or h.over) kit.plate(ui, q, if (i.on) p.mark_ground else p.over);
        const ink = if (i.on) p.mark else p.ink;
        const at = [2]f32{ q.x + cell / 2, q.y + cell / 2 };
        if (i.deed == .everywhere) kit.signWith(ui, app, .all_spaces, at[0], at[1], if (i.on) ink else p.sub, if (i.on) ink else p.cool) else _ = put(ui, style(.text, look.Menu.ours.words), i.words, at[0], at[1], .middle, null, ink);
        if (h.hit) hit = i;
    }
    const i = hit orelse return;
    const id = m.app;
    app.close();
    app.sendTo(id.slice(), if (i.deed == .to) i.nth else null);
}

fn draw(ui: *Ui, app: *App, m: *const app_mod.Menu, r: Rect) void {
    const p = &app.pal;
    const in = indent(app, m);
    const row = kindOf(m).row;
    const words = kindOf(m).words;
    const s = &app.tray.menu_scroll;
    const all = high(app, m);
    var y = r.y + 4 - if (m.tray != 0) s.begin(ui, app, r, all) else 0;
    var hit: ?Row = null;
    // The row the mouse is on, and the one that keeps its ground because the menu beside it is open.
    var on: ?app_mod.Deed = null;
    var held: ?Rect = null;
    var n: usize = 0;
    while (rowOf(app, m, n)) |i| : (n += 1) {
        if (i.line) {
            kit.level(ui, r.x + 16, y + 2, r.w - 32, p.hair);
            y += 7;
        }
        const q: Rect = .{ .x = r.x + 4, .y = y, .w = r.w - 8, .h = row };
        y += row + 2;
        if (q.bottom() < r.y or q.y > r.bottom()) continue;
        const h = kit.pressN(ui, "item", n, kit.seen(app, q));
        kit.elementN(ui, "item", n);
        if (h.over and !i.off) {
            kit.plate(ui, q, p.over);
            on = i.deed;
        } else if (i.deed == .move and m.side) held = q;
        const mid = q.y + row / 2;
        const ink = if (i.off) p.dim.withAlpha(0.6) else p.ink;
        if (i.on) kit.chosen(ui, app, q);
        if (i.back) kit.sign(ui, app, .before, q.x + 12 + 7, mid, p.sub);
        if (i.picture) |image| kit.shown(ui, image, q.x + 12 + 8, mid, 16, 0) else if (i.icon.len > 0) drawNamed(ui, app, i.icon, q.x + 12 + 8, mid) else if (i.sign) |g| {
            kit.signWith(ui, app, g, q.x + 12 + 7, mid, if (i.off) ink else p.sub, if (i.off) ink else p.cool);
        }
        if (i.more) kit.sign(ui, app, .after, q.right() - 14, mid, p.sub);
        _ = put(ui, style(if (i.back) .medium else .text, words), i.words, q.x + 12 + in, mid, .left, if (m.tray == 0 and i.deed != .offer and i.deed != .recent) null else q.w - 24 - in - if (i.more) @as(f32, 16) else 0, ink);
        if (h.hit and !i.off) hit = i;
    }
    if (m.tray != 0) s.end(ui, app);
    if (m.tray == 0) {
        const own = &app.menu.?;
        // The one beside a row opens as soon as the mouse is on its row.
        const was = .{ own.side, own.left };
        const came = on == .move and !own.there;
        own.there = on == .move;
        if (on == .move) {
            if (came) own.side = true;
            own.left = null;
        } else if (on == null) {
            own.left = null;
            if (held) |q| kit.plate(ui, q, p.over);
        } else if (own.side and own.left == null) own.left = app.time;
        if (!std.meta.eql(was, .{ own.side, own.left })) app.stir();
    }
    const i = hit orelse return;
    if (m.tray == 0) {
        const id = m.app;
        switch (i.deed) {
            .move => {
                app.menu.?.side = true;
                return app.stir();
            },
            .offer => {
                app.close();
                app.startOffer(id.slice(), i.nth);
            },
            .recent => {
                app.close();
                app.startRecent(id.slice(), i.nth);
            },
            else => return app.do(i.deed),
        }
        return app.stir();
    }
    s.* = .{};
    const o = &app.tray.menu.?;
    if (i.back) o.deep -= 1 else if (i.more) {
        if (o.deep == o.way.len) return;
        o.way[o.deep] = i.id;
        o.deep += 1;
        app.tray.ask(.{ .under = .{ .item = o.item, .row = i.id } });
    } else {
        app.tray.press(.{ .item = o.item, .what = .{ .row = i.id } });
        app.note("menu", i.words);
        app.close();
    }
    app.stir();
}
/// A picture an app calls by its name.
fn drawNamed(ui: *Ui, app: *App, name: []const u8, x: f32, y: f32) void {
    const shape = std.mem.endsWith(u8, name, "-symbolic");
    switch (app.pictures.get("", name, app.pixels(16), if (shape) app.pal.txt.pixel() | 0xff000000 else 0)) {
        .image => |image| kit.shown(ui, image, x, y, 16, 0),
        .coming, .none => {},
    }
}
