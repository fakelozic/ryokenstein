//! What turns the computer off, locks it or logs out. With the bar at the top it has a button of its own there, at the
//! very left, so that it is within reach whatever fills the screen. With the panel at the bottom the same rows are at the
//! foot of the app menu.

const zui = @import("zui");
const kit = @import("kit.zig");
const look = @import("look.zig");
const app_mod = @import("app.zig");
const App = app_mod.App;
const Ui = zui.Ui;
const Rect = zui.draw.Rect;

/// One row. `line`: above it.
pub const Row = struct {
    deed: union(enum) { way: app_mod.Way, page: [:0]const u8 },
    sign: kit.Sign,
    words: []const u8,
    line: bool = false,

    pub fn act(w: *const Row, app: *App) void {
        switch (w.deed) {
            .way => |q| app.power(q),
            .page => |q| app.settings(q),
        }
    }
};
/// As on the lock screen.
const ways = [_]Row{
    .{ .deed = .{ .way = .lock }, .sign = .padlock, .words = "Lock" },
    .{ .deed = .{ .way = .sleep }, .sign = .moon, .words = "Sleep" },
    .{ .deed = .{ .way = .restart }, .sign = .again, .words = "Restart", .line = true },
    .{ .deed = .{ .way = .off }, .sign = .power, .words = "Shut down" },
    .{ .deed = .{ .way = .leave }, .sign = .leave, .words = "Log out", .line = true },
};
/// The same where the computer can't sleep.
const ways_awake = [_]Row{ ways[0], ways[2], ways[3], ways[4] };

/// Those there are on this computer.
pub fn rows(app: *const App) []const Row {
    return if (app.end.sleeps.can) &ways else &ways_awake;
}

/// Up and down go through `all`, and from the end to the beginning. Enter does what is picked.
pub fn key(app: *App, all: []const Row, picked: *?usize, k: enum { up, down, enter }) void {
    if (all.len == 0) return;
    // Sleep may have gone since.
    if (picked.*) |w| if (w >= all.len) {
        picked.* = null;
    };
    switch (k) {
        .enter => return all[picked.* orelse return].act(app),
        .up => picked.* = if (picked.*) |w| (w + all.len - 1) % all.len else all.len - 1,
        .down => picked.* = if (picked.*) |w| (w + 1) % all.len else 0,
    }
    app.stir();
}

const row_high = look.Menu.ways.row + 2;
/// A line between two rows, and what is around it.
const line_room = 8;
pub const wide = 132;
/// In a row: up to its sign, how large that is, and up to the words.
pub const in = 8;
pub const sign = 16;
pub const words_at = in + sign + 8;

/// With 4 above and below.
pub fn highOf(all: []const Row) f32 {
    var h: f32 = 8 - 2;
    for (all) |w| h += row_high + if (w.line) @as(f32, line_room) else 0;
    return h;
}

pub fn sizeOf(app: *const App) [2]f32 {
    return .{ wide, highOf(rows(app)) };
}

/// What the button in the bar opens.
pub fn view(ui: *Ui, app: *App, r: Rect) void {
    kit.element(ui, "ways");
    list(ui, app, r, rows(app), app.way);
}

/// The rows, one under the other from the top of `r`. One that is pressed does it at once.
pub fn list(ui: *Ui, app: *App, r: Rect, all: []const Row, picked: ?usize) void {
    const p = &app.pal;
    var y = r.y + 4;
    for (all, 0..) |*w, i| {
        if (w.line) {
            kit.level(ui, r.x + 4 + in, y + line_room / 2 - 1, r.w - 2 * (4 + in), p.hair);
            y += line_room;
        }
        const q: Rect = .{ .x = r.x + 4, .y = y, .w = r.w - 8, .h = look.Menu.ways.row };
        y += row_high;
        const k = kit.pressN(ui, "way", i, q);
        kit.elementN(ui, "way", i);
        if (picked == i) {
            kit.plate(ui, q, p.on);
            kit.chosen(ui, app, q);
        } else if (k.over) kit.plate(ui, q, p.over);
        kit.signAt(ui, app, w.sign, q.x + in + sign / 2, q.y + q.h / 2, sign, p.ink, p.cool);
        _ = kit.put(ui, kit.style(.text, look.Menu.ways.words), w.words, q.x + words_at, q.y + q.h / 2, .left, null, p.ink);
        if (k.hit) return w.act(app);
    }
}
