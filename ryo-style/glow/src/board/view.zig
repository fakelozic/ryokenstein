//! The pictures on the desktop, drawn: small round corners, a fine line and a small shadow, and a ring in the accent
//! colour around the picked one.

const std = @import("std");
const zui = @import("zui");
const kit = @import("../kit.zig");
const look = @import("../look.zig");
const state = @import("state.zig");
const Shelf = @import("shelf.zig").Shelf;
const App = @import("../app.zig").App;
const Rect = zui.draw.Rect;

const round = 7;

pub fn view(ui: *zui.Ui, app: *App, b: *const state.Board, shelf: *Shelf) void {
    ui.column(.{});
    defer ui.end();
    _ = ui.place(@floatFromInt(ui.info.size[0]), @floatFromInt(ui.info.size[1]));
    const line = kit.thin(ui);
    shelf.begin();
    for (b.notes.items) |*n| {
        const r = placed(ui, b, n);
        const at = r.snap(ui.info.scale);
        const settled = if (b.grip) |g| g.number != n.number or g.corner == null else true;
        const q = shelf.get(n, .{ @intCast(@max(1, at.width())), @intCast(@max(1, at.height())) }, settled) orelse continue;
        kit.elementN(ui, "picture", n.number);
        if (!q.clear) ui.list.box(r, .{ .radius = round, .exponent = look.exponent, .fill = .hexAlpha(0, 0.01) }, .{ .dy = look.near.down, .blur = look.near.blur, .color = app.pal.shade }) catch |e| ui.fail(e);
        ui.list.image(.{ .rect = r, .image = q.image, .radius = if (q.clear) 0 else round, .exponent = look.exponent }) catch |e| ui.fail(e);
        if (!q.clear) kit.box(ui, r.inset(-line), .{ .radius = round + line, .exponent = look.exponent, .border = .{ .width = line, .color = app.pal.edge } });
        if (b.picked == n.number) kit.box(ui, r.inset(-3), .{ .radius = round + 3, .exponent = look.exponent, .border = .{ .width = 2, .color = app.pal.cool } });
    }
}

/// On whole dots of the screen, so that its own dots stay sharp.
fn placed(ui: *zui.Ui, b: *const state.Board, n: *const state.Note) Rect {
    const q = b.shown(n);
    return .{ .x = kit.onPixel(ui, q.x), .y = kit.onPixel(ui, q.y), .w = @max(1, kit.onPixel(ui, q.w)), .h = @max(1, kit.onPixel(ui, q.h)) };
}
