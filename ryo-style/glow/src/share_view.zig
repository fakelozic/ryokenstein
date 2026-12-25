//! What an app may see: the list in the question, the sign in the panel while it sees it, and the window with
//! "Stop sharing".

const std = @import("std");
const zui = @import("zui");
const kit = @import("kit.zig");
const look = @import("look.zig");
const share = @import("share.zig");
const App = @import("app.zig").App;
const Ui = zui.Ui;
const Rect = zui.draw.Rect;
const put = kit.put;
const style = kit.style;

// ── the question ─────────────────────────────────────────────────────────────────────────────

const most = 64;
const row = 30;
const between = 2;
/// So many rows are seen at once.
const seen = 7;
/// "Don’t ask again", and what is above it.
const keep_high = 24;
const keep_gap = 14;
const words_face = style(.text, 13.5);

/// The screen and the windows, and which of them it is to be.
pub const Choose = struct {
    types: share.Types = .{},
    /// 0 is the whole screen. The windows lie in the order they were in use when it was asked, and new ones come after
    /// them: nothing moves under the mouse.
    list: [most]u32 = undefined,
    len: usize = 0,
    pick: ?u32 = null,
    /// "Don’t ask again". Null: the app doesn't want to know.
    keep: ?bool = null,
    keeps: zui.motion.Track = .{},
    scroll: kit.Scroll = .{},

    /// There is nothing to choose when it can only be the screen.
    pub fn listed(c: *const Choose) bool {
        return c.types.window;
    }

    /// Windows come and go while it is asked. True: it is another list now.
    pub fn settle(c: *Choose, app: *const App) bool {
        if (c.len == 0 and c.types.screen) {
            c.list[0] = 0;
            c.len = 1;
            if (!c.listed()) c.pick = 0;
        }
        if (!c.listed()) return false;
        var other = false;
        var i: usize = 0;
        while (i < c.len) {
            if (c.list[i] == 0 or share.titleOf(app, c.list[i]) != null) {
                i += 1;
                continue;
            }
            if (c.pick == c.list[i]) c.pick = null;
            std.mem.copyForwards(u32, c.list[i .. c.len - 1], c.list[i + 1 .. c.len]);
            c.len -= 1;
            other = true;
        }
        while (c.len < most) {
            // The one used last of those that aren't in it.
            var best: ?*const @import("desk.zig").Window = null;
            for (app.desk.windows.items) |*w| {
                if (w.state.dialog or std.mem.findScalar(u32, c.list[0..c.len], w.number) != null) continue;
                if (best == null or w.used > best.?.used) best = w;
            }
            c.list[c.len] = (best orelse break).number;
            c.len += 1;
            other = true;
        }
        return other;
    }

    /// One further down, or up.
    pub fn step(c: *Choose, app: *App, by: enum { up, down }) void {
        if (!c.listed() or c.len == 0) return;
        const at = if (c.pick) |p| std.mem.findScalar(u32, c.list[0..c.len], p) else null;
        const k = if (at) |i| (if (by == .up) i -| 1 else @min(i + 1, c.len - 1)) else if (by == .up) c.len - 1 else 0;
        c.pick = c.list[k];
        // It is always in sight.
        const y = @as(f32, @floatFromInt(k)) * (row + between);
        c.scroll.to = std.math.clamp(c.scroll.to, y + row - rowsHigh(@min(c.len, seen)), y);
        app.stir();
    }

    pub fn high(c: *const Choose) f32 {
        const list = if (c.listed()) rowsHigh(@max(1, @min(c.len, seen))) else 0;
        const keep: f32 = if (c.keep != null) keep_high + @as(f32, if (c.listed()) keep_gap else 0) else 0;
        return list + keep;
    }
    fn rowsHigh(n: usize) f32 {
        return @as(f32, @floatFromInt(n)) * (row + between) - between;
    }

    /// `r`: as high as `high` says.
    pub fn view(c: *Choose, ui: *Ui, app: *App, r: Rect) void {
        const p = &app.pal;
        if (c.keep) |on| {
            kit.element(ui, "keep words");
            const mid = r.bottom() - keep_high / 2;
            const h = kit.press(ui, "keep words", .{ .x = r.x, .y = r.bottom() - keep_high, .w = r.w - 44, .h = keep_high });
            _ = put(ui, style(.text, 14.5), "Don’t ask again", r.x, mid, .left, r.w - 44, p.txt);
            if (kit.toggle(ui, app, "keep", r.right() - 36, mid, &c.keeps, on) or h.hit) {
                c.keep = !on;
                app.stir();
            }
        }
        if (!c.listed()) return;
        const area: Rect = .{ .x = r.x, .y = r.y, .w = r.w, .h = rowsHigh(@max(1, @min(c.len, seen))) };
        if (c.len == 0) {
            kit.element(ui, "no windows");
            _ = put(ui, words_face, "No windows are open.", r.x, r.y + row / 2, .left, r.w, p.sub);
            return;
        }
        // The scroll bar stands beside the rows, not on them.
        const long = c.len > seen;
        var y = area.y - c.scroll.begin(ui, app, .{ .x = area.x, .y = area.y, .w = area.w + 2, .h = area.h }, rowsHigh(c.len));
        for (c.list[0..c.len]) |number| {
            defer y += row + between;
            if (y + row < area.y or y > area.bottom()) continue;
            const q: Rect = .{ .x = r.x, .y = y, .w = r.w - if (long) @as(f32, 10) else 0, .h = row };
            const h = kit.pressN(ui, "see", number, kit.seen(app, q));
            kit.elementN(ui, "see", number);
            if (c.pick == number) {
                kit.plate(ui, q, p.on);
                kit.chosen(ui, app, q);
            } else if (h.over or h.down) kit.plate(ui, q, p.over);
            const mid = y + row / 2;
            const about = whatOf(app, number);
            picture(ui, app, about.icon, about.name, q.x + 14 + 10, mid, 20);
            _ = put(ui, words_face, about.words, q.x + 14 + 20 + 10, mid, .left, q.w - 14 - 20 - 10 - 10, p.ink);
            if (h.hit) {
                c.pick = number;
                app.stir();
            }
        }
        c.scroll.end(ui, app);
    }
};

/// The app a window is of, and what the window or the screen is called. Without an icon it is the screen, or nobody we
/// know.
fn whatOf(app: *App, number: u32) struct { icon: ?[]const u8, name: []const u8, words: []const u8 } {
    if (number == 0) return .{ .icon = null, .name = "", .words = "Whole screen" };
    for (app.desk.windows.items) |*w| if (w.number == number) {
        const known = app.apps.find(app.ownerOf(w));
        const name = if (known) |k| k.name else if (w.app.len > 0) w.app else "Window";
        return .{ .icon = if (known) |k| k.icon else "", .name = name, .words = if (w.title.len > 0) w.title else name };
    };
    return .{ .icon = "", .name = "Window", .words = "Window" };
}
fn picture(ui: *Ui, app: *App, icon: ?[]const u8, name: []const u8, x: f32, mid: f32, size: f32) void {
    if (icon) |i| kit.icon(ui, app, i, name, x, mid, size, 1) else kit.signAt(ui, app, .screen, x, mid, size, app.pal.txt, app.pal.cool);
}

// ── while it is seen ─────────────────────────────────────────────────────────────────────────

const wide = 340;
const one = 52;
const side = 8;
const button = 28;

pub fn sizeOf(app: *const App) [2]f32 {
    const n: f32 = @floatFromInt(@max(1, app.shares.running()));
    return .{ wide, @min(n * one + 2 * side, app.screen[1] - 64) };
}

pub fn view(ui: *Ui, app: *App, r: Rect) void {
    const p = &app.pal;
    const k = &app.shares;
    var y = r.y + side - k.scroll.begin(ui, app, r, @as(f32, @floatFromInt(k.running())) * one + 2 * side);
    defer k.scroll.end(ui, app);
    for (k.all.items) |q| {
        if (q.state != .runs) continue;
        defer y += one;
        const mid = y + one / 2;
        const known = app.apps.find(q.app.slice());
        const name = if (known) |a| a.name else "An app";
        kit.elementN(ui, "shown", q.number);
        picture(ui, app, if (known) |a| a.icon else null, name, r.x + side + 8 + 16, mid, 32);
        const face = style(.medium, 13);
        const w = @ceil(kit.wide(ui, face, "Stop sharing")) + 24;
        const b: Rect = .{ .x = r.right() - side - 6 - w, .y = mid - button / 2, .w = w, .h = button };
        const x = r.x + side + 8 + 32 + 12;
        const room = b.x - x - 12;
        _ = put(ui, style(.medium, 14), name, x, mid - 9.5, .left, room, p.ink);
        // The title as it is now, or as it was.
        const what = if (q.window == 0) "Whole screen" else share.titleOf(app, q.window) orelse q.title.slice();
        _ = put(ui, style(.text, 13), if (what.len > 0) what else "One window", x, mid + 9.5, .left, room, p.sub);
        const h = kit.pressN(ui, "stop", q.number, kit.seen(app, b));
        kit.elementN(ui, "stop", q.number);
        kit.plate(ui, b, if (h.over or h.down) p.track else p.on);
        _ = put(ui, face, "Stop sharing", b.x + b.w / 2, mid, .middle, null, p.ink);
        if (h.hit) {
            // What ends it comes next (share.zig).
            q.stopped = true;
            app.note("stop", q.app.slice());
            app.stir();
        }
    }
}
