//! A field to type in, for the panel and all that opens from it: the search in the app menu, the clipboard's, the answer to
//! a message.

const zui = @import("zui");
const kit = @import("kit.zig");
const look = @import("look.zig");
const App = @import("app.zig").App;
const Ui = zui.Ui;
const Rect = zui.draw.Rect;
const put = kit.put;
const style = kit.style;

/// `lens`: with a sign in front. `on`: it has the keys.
const How = struct { lens: bool = true, on: bool = true };

/// A field to type in. Words, caret and what is selected; the keys come from main.zig. True: the mouse went
/// down in it.
pub fn view(ui: *Ui, app: *App, r: Rect, hint: []const u8, f: *zui.Field, how: How) bool {
    const p = &app.pal;
    const face = style(.text, 14);
    const text = f.text();
    const at = kit.wide(ui, face, text[0..f.caret]);
    const in: f32 = if (how.lens) 40 else 9;
    const room: Rect = .{ .x = r.x + in, .y = r.y, .w = r.w - in - if (how.lens) @as(f32, 10) else 9, .h = r.h };
    const x = room.x - @max(0, at - room.w + 3);
    const h = ui.handle("field", r);
    var pressed = false;
    while (ui.dragged(h)) |d| if (d.phase == .grab or d.phase == .move) {
        pressed = pressed or d.phase == .grab;
        place(ui, face, f, d.x - x, d.phase == .move);
        ui.refresh();
    };
    kit.element(ui, "field");
    // The one that searches lies a little deeper than what it is in.
    if (how.lens) kit.box(ui, r, .{ .radius = look.inner, .exponent = look.exponent, .fill = if (p.light) p.flat else zui.draw.Color.black.withAlpha(0.2), .border = .{ .width = 1, .color = p.hair.withAlpha(p.hair.a * 0.85) } }) else kit.plate(ui, r, p.flat);
    if (how.lens) kit.sign(ui, app, .lens, r.x + 20, r.y + r.h / 2, p.sub);
    kit.clip(ui, room);
    defer kit.unclip(ui);
    const mid = r.y + r.h / 2;
    const s = f.range();
    if (s[0] != s[1]) {
        const a = kit.wide(ui, face, text[0..s[0]]);
        kit.box(ui, .{ .x = x + a, .y = mid - 10, .w = kit.wide(ui, face, text[0..s[1]]) - a, .h = 20 }, .{ .radius = 3, .fill = p.cool.withAlpha(0.35) });
    }
    _ = if (text.len == 0) put(ui, face, hint, x + if (how.on) @as(f32, 3) else 0, mid, .left, null, if (how.lens) p.sub else p.dim) else put(ui, face, text, x, mid, .left, null, p.ink);
    if (how.on and s[0] == s[1]) kit.box(ui, .{ .x = kit.onPixel(ui, x + kit.wide(ui, face, text[0..f.caret])), .y = mid - 9, .w = 2 * kit.thin(ui), .h = 18 }, .{ .fill = p.hot });
    return pressed;
}

/// Puts the caret where `x` means: between two letters, never inside one.
pub fn place(ui: *Ui, face: zui.text.Style, f: *zui.Field, x: f32, select: bool) void {
    const text = f.text();
    var before: f32 = 0;
    f.place(0, select);
    while (f.caret < text.len) {
        const at = f.caret;
        f.move(.on, .letter, select);
        const after = kit.wide(ui, face, text[0..f.caret]);
        if (x < (before + after) / 2) return f.place(at, select);
        before = after;
    }
}
