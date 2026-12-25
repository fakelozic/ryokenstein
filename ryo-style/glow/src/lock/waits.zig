//! What waits, on the lock screen: which apps and how many messages each, beside each other; or the newest ones with their
//! words, below each other. They lie on the picture itself, without a box. What has no room isn't shown, and nothing ever
//! lies over anything else.

const std = @import("std");
const zui = @import("zui");
const kit = @import("../kit.zig");
const fonts = @import("fonts.zig");
const waiting = @import("../waiting.zig");
const Places = @import("places.zig").Places;
const Lock = @import("state.zig").Lock;
const Ui = zui.Ui;
const Color = zui.draw.Color;
const put = kit.put;

/// One message: its app's picture, and two lines of words beside it.
pub const wide = 400;
const picture = 32;
const beside = picture + 14;
const row = 60;
const line = 21;
/// "2 more", under the last one.
const last = 26;

/// How many of an app: its picture, and the number.
const small = 26;
const to_number = 10;
const between = 30;

/// Between it and what is beside it.
pub const air = 40;

const many: zui.text.Style = .{ .face = fonts.strong, .size = 17, .spacing = -0.07, .tabular = true };
const who: zui.text.Style = .{ .face = fonts.strong, .size = 16, .spacing = -0.07, .tabular = true };
const when = kit.style(.text, 14);
const said = kit.style(.text, 15);

/// `from`: what lies to its left ends there. `low`: what lies under it begins there.
pub fn draw(ui: *Ui, l: *Lock, at: *const Places, from: f32, low: f32) void {
    const list = &l.waits.now;
    const seen = l.app.slideIn(ui, &l.moves.waits, if (list.all > 0) 1 else 0, 2);
    if (seen <= 0.004 or list.all == 0) return;
    const room = low - at.side;
    const left = if (at.middle) at.x - wide / 2 else at.right - wide;
    if (at.middle or left >= from + air) {
        var n = list.ones;
        while (n > 0) : (n -= 1) {
            const more = list.all - @min(list.all, n);
            if (row * @as(f32, @floatFromInt(n)) + @as(f32, if (more > 0) last else 0) <= room) return words(ui, l, left, at.side, n, more, seen);
        }
    }
    if (small <= room) counts(ui, l, at, from, seen);
}

fn words(ui: *Ui, l: *Lock, x: f32, top: f32, n: usize, more: u32, seen: f32) void {
    const app = &l.app;
    const p = &app.pal;
    var y = top;
    for (l.waits.now.words[0..n], 0..) |*m, i| {
        const one = y + 9 + line / 2;
        const two = y + 9 + line + line / 2;
        kit.elementN(ui, "message", i);
        icon(ui, app, m.icon.slice(), m.name.slice(), m.sign, x + picture / 2, y + row / 2, picture, seen);
        var b: [16]u8 = undefined;
        const ago = put(ui, when, @import("../clip_view.zig").short(app.wall, m.at, &b), x + wide, one, .right, null, p.txt.withAlpha(0.85 * seen));
        _ = put(ui, who, m.title.slice(), x + beside, one, .left, wide - beside - ago - 14, p.ink.withAlpha(seen));
        _ = put(ui, said, m.words.slice(), x + beside, two, .left, wide - beside, p.txt.withAlpha(seen));
        y += row;
    }
    if (more == 0) return;
    var b: [32]u8 = undefined;
    kit.element(ui, "more messages");
    _ = put(ui, when, std.fmt.bufPrint(&b, "{d} more", .{more}) catch return, x + beside, y + 5 + 10, .left, null, p.txt.withAlpha(0.85 * seen));
}

fn counts(ui: *Ui, l: *Lock, at: *const Places, from: f32, seen: f32) void {
    const app = &l.app;
    const list = &l.waits.now;
    var b: [16]u8 = undefined;
    // As many as have room, the newest first.
    const most = if (at.middle) 2 * at.x - 2 * air else at.right - from - air;
    var n: usize = 0;
    var long: f32 = 0;
    for (list.apps[0..list.few]) |*a| {
        const next = long + (if (n > 0) @as(f32, between) else 0) + small + to_number + kit.wide(ui, many, number(&b, a.count));
        if (next > most) break;
        long = next;
        n += 1;
    }
    var x = if (at.middle) at.x - long / 2 else at.right - long;
    x = kit.onPixel(ui, x);
    const mid = at.side + small / 2;
    for (list.apps[0..n], 0..) |*a, i| {
        kit.elementN(ui, "waits", i);
        icon(ui, app, a.icon.slice(), a.name.slice(), a.sign, x + small / 2, mid, small, seen);
        x += small + to_number;
        x += put(ui, many, number(&b, a.count), x, mid, .left, null, app.pal.ink.withAlpha(seen)) + between;
    }
}
fn number(b: *[16]u8, n: u32) []const u8 {
    return if (n > 99) "99+" else std.fmt.bufPrint(b, "{d}", .{n}) catch "";
}

fn icon(ui: *Ui, app: *@import("../app.zig").App, picture_: []const u8, name: []const u8, sign: ?kit.Sign, x: f32, mid: f32, side: f32, seen: f32) void {
    if (sign) |s| return kit.signAt(ui, app, s, x, mid, side * 0.75, app.pal.ink.withAlpha(seen), app.pal.cool);
    kit.icon(ui, app, picture_, name, x, mid, side, seen);
}
