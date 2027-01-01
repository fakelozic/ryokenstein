//! Taking an app in the hand: into the favourites, onto the panel, or to another place there; or one that runs in the
//! background, from behind the arrow onto the panel and back. What shows
//! while it is held is what stays when it is let go; the place it would take is a dent in the surface.

const std = @import("std");
const zui = @import("zui");
const look = @import("look.zig");
const kit = @import("kit.zig");
const app_mod = @import("app.zig");
const folders = @import("folders.zig");
const fold = @import("fold.zig");
const launcher = @import("launcher.zig");
const tray = @import("tray.zig");
const App = app_mod.App;
const Rect = zui.draw.Rect;

/// So far it has to move first.
pub const enough = 6;
/// The held icon's surface is so large, for its shadow.
pub const room = 88;
/// Where the handle of what is in the hand is: the mouse is held, so any place does.
pub const nowhere: Rect = .{ .x = -100, .y = -100, .w = 1, .h = 1 };

/// So long it is held over the middle of another one until the two become a folder, over another place until the
/// others make way, and beside the open folder until that closes. On the way across nothing stirs.
const to_join = 180 * std.time.ns_per_ms;
const to_part = 130 * std.time.ns_per_ms;
const to_leave = 220 * std.time.ns_per_ms;

/// The surface `kind` goes, and with it all it would still have heard of the mouse. What was in the hand out of it goes back
/// to its place: otherwise it hangs there, and the next app that is pressed is taken beside it.
pub fn gone(app: *App, kind: @import("view.zig").Kind) void {
    if (kind != .bar and kind != .dock) return;
    if (app.bar.grab.state == .lifted) app.letGo(false);
    app.bar.grab.state = .none;
}

/// The mouse is at `at` on the screen, with an app in the hand.
pub fn move(app: *App, at: [2]f32) void {
    const h = &(app.held orelse return);
    h.x = at[0];
    h.y = at[1];
    var got = under(app, at);
    const aims = got.onto.len > 0;
    if (h.onto.len > 0 and !same(&h.onto, &got.onto)) {
        h.onto = .{};
        app.stir();
    }
    if (!got.leaves and if (aims) h.onto.len > 0 else got.over == h.over and got.k == h.k) {
        h.next = null;
        return;
    }
    if (h.next) |*n| if (n.over == got.over and n.k == got.k and n.leaves == got.leaves and same(&n.onto, &got.onto)) return;
    const wait: u64 = if (got.leaves) to_leave else if (aims) to_join else if (got.over == .favourites) to_part else 0;
    if (wait == 0) {
        h.next = null;
        return app.carry(got.over, got.k);
    }
    // Where it was before, it isn't any more.
    if (h.over == .panel or h.over == .list) app.carry(.nothing, 0);
    got.at = app.time + wait;
    h.next = got;
}
fn same(a: *const app_mod.Name, b: *const app_mod.Name) bool {
    return std.mem.eql(u8, a.slice(), b.slice());
}

/// What was waited for. Gives back when to look again.
pub fn step(app: *App) ?u64 {
    const h = &(app.held orelse return null);
    const n = h.next orelse return null;
    if (app.time < n.at) return n.at;
    h.next = null;
    if (n.leaves) {
        app.launcher.fold.shut(app);
        move(app, .{ h.x, h.y });
        return if (h.next) |q| q.at else null;
    }
    if (n.onto.len > 0) {
        h.onto = n.onto;
        app.stir();
    } else app.carry(n.over, n.k);
    return null;
}

fn under(app: *const App, at: [2]f32) app_mod.Held.Next {
    const h = &app.held.?;
    const c = app.choices();
    const id = h.id.slice();
    const l = &app.launcher;
    const folder = folders.is(id);
    if (h.from == .folder and l.fold.open()) {
        return .{ .over = .within, .leaves = !l.fold.area.contains(at[0], at[1]) };
    }
    const bar: Rect = .{ .x = 0, .y = if (app.low()) app.screen[1] - app.high() else 0, .w = app.screen[0], .h = app.high() };
    if (h.background()) {
        const x = at[0];
        const b = &app.bar;
        if (!bar.contains(x, at[1]) or b.kept == 0) return .{ .over = .nothing };
        const step_ = app.barSize().step;
        if (x >= b.more - step_ / 2) {
            if (app.tray.arrow(app) and x < b.more + step_ / 2) return .{ .over = .behind };
            // "Onto the panel" is also beside the clock: from behind the arrow it comes to lie as the last one. One that
            // is there already stays where it is, and the arrow with it, so that it can still be put behind that.
            if (h.from != .behind) return .{ .over = .nothing };
        }
        // Without the one in the hand they begin a place further right.
        const there = tray.Tray.shown(app, id);
        const first = b.kept - if (there) 0 else step_;
        const place: usize = @intFromFloat(@max(0, @floor((x - first) / step_)));
        return .{ .over = .corner, .k = tray.placeIn(app, id, place) };
    }
    if (if (app.docked()) app.docks() and app.dock.under(app, at) else bar.contains(at[0], at[1])) {
        // Only apps are kept there.
        if (folder) return .{ .over = .nothing };
        // With one more they begin half a place further left.
        const b = &app.bar;
        const have = for (b.cells.items) |*q| {
            if (!q.going and std.mem.eql(u8, q.id, id)) break true;
        } else false;
        const first = b.first - if (have) 0 else b.cell / 2;
        const most = without(c.pins, id);
        const along = if (app.docked()) @import("dock.zig").fromEdge(app, at)[0] else at[0];
        const place = @floor((along - first) / b.cell);
        return .{ .over = .panel, .k = @min(most, @as(usize, @intFromFloat(@max(0, place)))) };
    }
    if (app.open != .launcher or h.file()) return .{ .over = .nothing };
    if (l.shelf.contains(at[0], at[1])) {
        const cols: f32 = @floatFromInt(l.columns(app));
        const g = l.shelf_grid;
        const high = l.rowHigh(app);
        const wide = g.w / cols;
        const row = @floor(@max(0, at[1] - g.y) / high);
        const col = std.math.clamp(@floor((at[0] - g.x) / wide), 0, cols - 1);
        const cell: usize = @intFromFloat(row * cols + col);
        const base = c.favourites orelse c.pins[0..@min(12, c.pins.len)];
        var next: app_mod.Held.Next = .{ .over = .favourites, .k = @min(without(base, id), cell) };
        // Over the middle of another one, the two would lie together.
        const x = (at[0] - g.x) / wide - col;
        const y = (at[1] - g.y) / high - row;
        const middle = if (cols > 1) x > 0.24 and x < 0.76 and y > 0.06 and y < 0.76 else y > 0.3 and y < 0.7;
        if (middle and !folder) if (launcher.favourite(app, cell)) |other| if (!std.mem.eql(u8, other, id)) {
            next.onto = .of(other);
        };
        return next;
    }
    // Beside the favourites a folder stays what it is: taking it away would take all that is in it.
    return .{ .over = if (l.area.contains(at[0], at[1]) and !folder) .list else .nothing };
}

fn without(list: []const []const u8, id: []const u8) usize {
    return list.len - @intFromBool(app_mod.holds(list, id));
}

/// The icon in the hand, in the middle of its own small surface.
pub fn view(ui: *zui.Ui, app: *App) void {
    ui.column(.{});
    defer ui.end();
    _ = ui.place(room, room);
    const h = &(app.held orelse return);
    kit.element(ui, "held");
    if (folders.is(h.id.slice())) return fold.small(ui, app, h.id.slice(), .{ .x = (room - 50) / 2, .y = (room - 50) / 2, .w = 50, .h = 50 }, 0, 1);
    if (h.background()) {
        const i = app.tray.named(h.id.slice()) orelse return;
        return tray.draw(ui, app, i, room / 2, room / 2, if (h.over == .corner) app.barSize().tray else 24);
    }
    const known = app.apps.find(h.id.slice()) orelse return;
    const px: f32 = if (h.over != .panel) 50 else if (app.docked()) app.dock.shape.icon else 36;
    kit.icon(ui, app, known.icon, known.name, room / 2, room / 2, px, 1);
}
