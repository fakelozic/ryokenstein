//! Windows as a person moves them: edges that snap, sides that are pulled, keys, workspaces, dialogs
//! and Alt+Tab. Like tests.zig: real messages, no clock and no desktop.

const std = @import("std");
const zui = @import("zui");
const p = zui.wl.protocol;
const more = @import("more");
const testing = std.testing;
const t = @import("tests.zig");
const Desk = t.Desk;
const App = t.App;
const Win = t.Win;
const Paper = t.Paper;
const Person = @import("input_tests.zig").Person;
const go = @import("input_tests.zig").go;
const Window = @import("window.zig").Window;
const Rect = @import("region.zig").Rect;

const left = 0x110;
/// What an app without a frame of ours hears, wherever it lies: no round corners and no shadow of its own.
const square = bit(S.tiled_left) | bit(S.tiled_right) | bit(S.tiled_top) | bit(S.tiled_bottom);
const right = 0x111;
pub const key = struct {
    pub const esc = 1;
    pub const one = 2;
    pub const three = 4;
    pub const tab = 15;
    pub const q = 16;
    pub const f = 33;
    pub const d = 32;
    pub const shift = 42;
    pub const ctrl = 29;
    pub const alt = 56;
    pub const meta = 125;
    pub const backspace = 14;
    pub const enter = 28;
    pub const up = 103;
    pub const left = 105;
    pub const right = 106;
    pub const down = 108;
    pub const page_down = 109;
    pub const f4 = 62;
};

pub const S = p.xdg_toplevel.State;

pub fn bit(state: u32) u32 {
    return @as(u32, 1) << @intCast(state);
}

pub fn hold(d: *Desk, code: u32) void {
    d.server.focus.key(&d.server, 0, code, true);
}

pub fn let(d: *Desk, code: u32) void {
    d.server.focus.key(&d.server, 0, code, false);
}

/// Presses keys together: all but the last are held meanwhile.
pub fn press(d: *Desk, codes: []const u32) void {
    for (codes) |c| hold(d, c);
    var i = codes.len;
    while (i > 0) {
        i -= 1;
        let(d, codes[i]);
    }
}

pub fn down(d: *Desk, code: u32) void {
    d.server.focus.button(&d.server, 0, code, true);
}

pub fn up(d: *Desk, code: u32) void {
    d.server.focus.button(&d.server, 0, code, false);
}

/// The app draws what it was asked for. 0 by 0: as it was.
pub fn follow(k: *Person, d: *Desk) !void {
    try k.app.sync(d);
    try k.win.ack(&k.app);
    const size = k.app.last_size;
    if (size[0] > 0 and (size[0] != k.paper.w or size[1] != k.paper.h)) {
        const color = k.paper.pixels()[0];
        k.paper.deinit();
        k.paper = try .init(&k.app, size[0], size[1], t.xrgb, color);
    }
    try k.win.show(&k.app, d, &k.paper);
    try testing.expect(!k.app.broken);
}

pub fn windowOf(k: *const Person) *Window {
    return k.app.client.conn.get(k.win.toplevel).?.data.surface.window.?;
}

pub fn expectPlace(k: *const Person, x: i32, y: i32, w: i32, h: i32) !void {
    try testing.expectEqual(Rect.of(x, y, w, h), windowOf(k).place());
}

test "the keys of KDE send a window to halves, quarters, everything and back" {
    var d: Desk = try .init(testing.allocator, 1000, 600, 120);
    defer d.deinit();
    var k: Person = undefined;
    try k.init(&d, 100, 90, 300, 200, 0xff0000);
    defer k.deinit();
    press(&d, &.{ key.meta, key.left });
    try follow(&k, &d);
    try expectPlace(&k, 0, 0, 500, 600);
    // At its fourth side is the next window: nothing of it is round there either.
    try testing.expectEqual(bit(S.activated) | square, k.app.states);
    press(&d, &.{ key.meta, key.up });
    try follow(&k, &d);
    try expectPlace(&k, 0, 0, 500, 300);
    press(&d, &.{ key.meta, key.right });
    try follow(&k, &d);
    try expectPlace(&k, 0, 0, 1000, 300);
    press(&d, &.{ key.meta, key.f });
    try follow(&k, &d);
    try expectPlace(&k, 0, 0, 1000, 600);
    try testing.expectEqual(bit(S.activated) | bit(S.maximized), k.app.states);
    press(&d, &.{ key.meta, key.shift, key.f });
    try follow(&k, &d);
    try testing.expect(k.app.states & bit(S.fullscreen) != 0);
    // In full screen the arrows do nothing.
    press(&d, &.{ key.meta, key.right });
    try k.app.sync(&d);
    try testing.expectEqual([2]i32{ 1000, 600 }, k.app.last_size);
    press(&d, &.{ key.meta, key.shift, key.f });
    try follow(&k, &d);
    try testing.expect(k.app.states & bit(S.maximized) != 0);
    press(&d, &.{ key.meta, key.backspace });
    try follow(&k, &d);
    try expectPlace(&k, 100, 90, 300, 200);
    // Free again. An app that still thinks something lies beside it can't choose its own size.
    try testing.expectEqual(bit(S.activated), k.app.states);
    // The app heard of the modifiers, and of nothing else.
    try testing.expect(std.mem.find(u8, k.hands.buf[0..k.hands.len], "down33") == null);
    try testing.expect(std.mem.find(u8, k.hands.buf[0..k.hands.len], "up33") == null);
    try testing.expect(std.mem.find(u8, k.hands.buf[0..k.hands.len], "down125") != null);
    // Closing is only asked for.
    press(&d, &.{ key.alt, key.f4 });
    try k.app.sync(&d);
    try testing.expectEqual(@as(usize, 1), k.app.closes);
    try t.checkWindows(&d);
    try d.checkRedraw();
}

test "with the Windows key held a window is moved from anywhere in it, and pulled with the right button" {
    // KDE has it, and hands look for it. In a virtual machine on KDE it never arrives: KDE takes it for its own window.
    var d: Desk = try .init(testing.allocator, 1000, 600, 120);
    defer d.deinit();
    var k: Person = undefined;
    try k.init(&d, 200, 100, 300, 200, 0xff0000);
    defer k.deinit();
    const w = windowOf(&k);
    go(&d, 350, 200);
    hold(&d, key.meta);
    down(&d, left);
    go(&d, 420, 260);
    up(&d, left);
    try testing.expectEqual(Rect.of(270, 160, 300, 200), w.place());
    // Near its lower right corner: that corner comes along, and the others stay.
    go(&d, 560, 350);
    down(&d, 0x111);
    go(&d, 600, 380);
    up(&d, 0x111);
    let(&d, key.meta);
    try k.app.sync(&d);
    try follow(&k, &d);
    try testing.expectEqual(Rect.of(270, 160, 340, 230), w.place());
    // The app hears of the key, and of no button.
    try testing.expect(std.mem.find(u8, k.hands.buf[0..k.hands.len], "press") == null);
}

test "windows pulled together have one line between them, and at the screen's edge theirs is seen whole" {
    // In every size the magnets count in units and the line is a pixel.
    for ([_]u32{ 120, 150, 180, 240 }) |scale| {
        var d: Desk = try .init(testing.allocator, 1000 * scale / 120, 600 * scale / 120, scale);
        defer d.deinit();
        d.server.scene.style.shadow.line = true;
        const Dragged = struct {
            fn to(k: *Person, desk: *Desk, x: i32, y: i32) !void {
                const w = windowOf(k);
                // The hand moves in pixels, and the windows are in units.
                const per = @as(f64, @floatFromInt(desk.server.screen.scale)) / 120;
                go(desk, @as(f64, @floatFromInt(w.x + 100)) * per, @as(f64, @floatFromInt(w.y + 50)) * per);
                down(desk, left);
                try k.app.sync(desk);
                try p.xdg_toplevel.move(&k.app.conn, k.win.toplevel, k.hands.seat, k.hands.press);
                try k.app.sync(desk);
                go(desk, @as(f64, @floatFromInt(x + 100)) * per, @as(f64, @floatFromInt(y + 50)) * per);
                up(desk, left);
                try k.app.sync(desk);
                try desk.checkRedraw();
            }
        };
        var a: Person = undefined;
        try a.init(&d, 300, 200, 300, 200, 0xff0000);
        defer a.deinit();
        var b: Person = undefined;
        try b.init(&d, 50, 250, 200, 150, 0x0000ff);
        defer b.deinit();
        errdefer std.debug.print("scale {d}, {f}\n", .{ scale, std.json.fmt(windowOf(&b).place(), .{}) });
        const row = 300 * scale / 120;
        const edge = struct {
            /// Where this colour begins in the row, and its last pixel there.
            fn of(desk: *Desk, y: usize, colour: u32) [2]usize {
                var out: ?[2]usize = null;
                for (0..desk.server.screen.width) |x| if (desk.at(x, y) & 0xffffff == colour) {
                    if (out) |*o| o[1] = x else out = .{ x, x };
                };
                return out orelse .{ 0, 0 };
            }
        }.of;
        const unit = (scale + 119) / 120;
        // Beside the other one: between blue and red there is the line, and nothing of red lies under it. Where a unit is a
        // pixel and a part of one, the line is as wide as the larger room, so there is never a gap.
        const whole = edge(&d, row, 0xff0000)[0];
        try Dragged.to(&b, &d, 104, 250);
        const blue = edge(&d, row, 0x0000ff);
        const red = edge(&d, row, 0xff0000);
        errdefer std.debug.print("blue {any}, red {any}, red before {d}\n", .{ blue, red, whole });
        try testing.expect(red[0] - whole <= unit - 1);
        try testing.expect(red[0] - blue[1] >= 2 and red[0] - blue[1] <= 1 + unit);
        // At the left edge the line is the first thing there is.
        try Dragged.to(&b, &d, -4, 250);
        const at = edge(&d, row, 0x0000ff)[0];
        try testing.expect(at >= 1 and at <= unit);
    }
}

test "a window let go at an edge snaps there, and comes off again in its old size" {
    var d: Desk = try .init(testing.allocator, 1000, 600, 120);
    defer d.deinit();
    var k: Person = undefined;
    try k.init(&d, 100, 90, 300, 200, 0xff0000);
    defer k.deinit();
    const w = windowOf(&k);
    // Held at a quarter of its width.
    go(&d, 175, 100);
    down(&d, left);
    try k.app.sync(&d);
    try p.xdg_toplevel.move(&k.app.conn, k.win.toplevel, k.hands.seat, k.hands.press);
    try k.app.sync(&d);
    go(&d, 500, 300);
    try testing.expectEqual(null, d.server.focus.drag.?.how.move.drop);
    try testing.expectEqual([2]i32{ 425, 290 }, .{ w.x, w.y });
    // It sticks to the top edge already, and what a release would do still follows the hand.
    go(&d, 500, 12);
    try testing.expectEqual(null, d.server.focus.drag.?.how.move.drop);
    try testing.expectEqual([2]i32{ 425, 0 }, .{ w.x, w.y });
    go(&d, 500, 4);
    try testing.expectEqual([2]i32{ 425, 0 }, .{ w.x, w.y });
    try testing.expect(d.server.focus.drag.?.how.move.drop.? == .maximize);
    go(&d, 999, 10);
    try testing.expectEqual(@import("arrange.zig").Edges{ .right = true, .top = true }, d.server.focus.drag.?.how.move.drop.?.tile);
    up(&d, left);
    try follow(&k, &d);
    try expectPlace(&k, 500, 0, 500, 300);

    // A small tremble isn't a pull.
    go(&d, 750, 20);
    down(&d, left);
    try k.app.sync(&d);
    try p.xdg_toplevel.move(&k.app.conn, k.win.toplevel, k.hands.seat, k.hands.press);
    try k.app.sync(&d);
    go(&d, 752, 21);
    try testing.expect(w.want.mode() == .tiled);
    go(&d, 600, 200);
    try testing.expect(w.want.mode() == .normal);
    // Until its app has drawn the old size it stays where it was.
    try expectPlace(&k, 500, 0, 500, 300);
    try follow(&k, &d);
    try testing.expectEqual([2]i32{ 300, 200 }, .{ k.paper.w, k.paper.h });
    // It was held in the middle, so it still is.
    try testing.expectEqual([2]i32{ 450, 180 }, .{ w.x, w.y });
    // Escape puts it back into its quarter.
    press(&d, &.{key.esc});
    try follow(&k, &d);
    try expectPlace(&k, 500, 0, 500, 300);
    up(&d, left);
    // And its own place isn't forgotten.
    press(&d, &.{ key.meta, key.backspace });
    try follow(&k, &d);
    try expectPlace(&k, 100, 90, 300, 200);

    // The top is the whole screen.
    hold(&d, key.meta);
    go(&d, 200, 200);
    down(&d, left);
    go(&d, 500, 2);
    up(&d, left);
    let(&d, key.meta);
    try follow(&k, &d);
    try expectPlace(&k, 0, 0, 1000, 600);
    try t.checkWindows(&d);
}

test "sides are pulled one step at a time, and the other sides stay" {
    var d: Desk = try .init(testing.allocator, 1000, 600, 120);
    defer d.deinit();
    var k: Person = undefined;
    try k.init(&d, 200, 100, 300, 200, 0xff0000);
    defer k.deinit();
    try p.xdg_toplevel.set_min_size(&k.app.conn, k.win.toplevel, 120, 90);
    try k.win.ack(&k.app);
    try p.wl_surface.commit(&k.app.conn, k.win.surface);
    try k.hands.forget(&d);
    go(&d, 205, 105);
    down(&d, left);
    try k.app.sync(&d);
    try p.xdg_toplevel.resize(&k.app.conn, k.win.toplevel, k.hands.seat, k.hands.press, p.xdg_toplevel.ResizeEdge.top_left);
    try k.app.sync(&d);
    go(&d, 185, 95);
    try k.app.sync(&d);
    try testing.expectEqual([2]i32{ 320, 210 }, k.app.last_size);
    try testing.expect(k.app.states & bit(S.resizing) != 0);
    // Until it has drawn that, it isn't asked again.
    go(&d, 165, 85);
    try k.app.sync(&d);
    try testing.expectEqual([2]i32{ 320, 210 }, k.app.last_size);
    try expectPlace(&k, 200, 100, 300, 200);
    try follow(&k, &d);
    try expectPlace(&k, 180, 90, 320, 210);
    try testing.expectEqual([2]i32{ 340, 220 }, k.app.last_size);
    // One that takes too long is asked all the same.
    go(&d, 900, 500);
    try k.app.sync(&d);
    try testing.expectEqual(@as(u32, 100), d.server.focus.due(0).?);
    d.server.time += 100;
    try k.app.sync(&d);
    try testing.expectEqual([2]i32{ 120, 90 }, k.app.last_size);
    try follow(&k, &d);
    try expectPlace(&k, 380, 210, 120, 90);
    up(&d, left);
    try follow(&k, &d);
    try testing.expect(k.app.states & bit(S.resizing) == 0);
    try expectPlace(&k, 380, 210, 120, 90);
    // From now on it grows to the right again when its app likes.
    const larger: Paper = try .init(&k.app, 200, 90, t.xrgb, 0xff00);
    k.paper.deinit();
    k.paper = larger;
    try k.win.show(&k.app, &d, &k.paper);
    try expectPlace(&k, 380, 210, 200, 90);

    // Anywhere in the window with the Windows key and the right button.
    hold(&d, key.meta);
    go(&d, 570, 250);
    down(&d, right);
    go(&d, 600, 290);
    up(&d, right);
    let(&d, key.meta);
    try follow(&k, &d);
    try expectPlace(&k, 380, 210, 230, 90);
    try testing.expect(!k.app.broken);
    try t.checkWindows(&d);
    try d.checkRedraw();
}

test "the edge of a free window is ours, and what its app draws around it isn't there" {
    var d: Desk = try .init(testing.allocator, 1000, 600, 120);
    defer d.deinit();
    var k: Person = undefined;
    try k.init(&d, 200, 100, 300, 200, 0xff0000);
    defer k.deinit();
    try testing.expectEqual(0, k.app.states & square);
    // 20 around it are a shadow that the app still draws.
    try k.win.ack(&k.app);
    try p.xdg_surface.set_window_geometry(&k.app.conn, k.win.xdg, 20, 20, 260, 160);
    try p.wl_surface.commit(&k.app.conn, k.win.surface);
    try k.app.sync(&d);
    const r = windowOf(&k).place();
    try testing.expectEqual([2]i32{ 260, 160 }, [2]i32{ r.width(), r.height() });
    for ([_][2]i32{ .{ r.x0 - 9, r.y0 + 60 }, .{ r.x0 + 60, r.y1 + 9 } }) |at| {
        go(&d, at[0], at[1]);
        try testing.expect(d.server.focus.ours == null and d.server.under(@floatFromInt(at[0]), @floatFromInt(at[1])) == null);
    }
    go(&d, r.x1 + 6, r.y1 + 6);
    try testing.expectEqual(@import("arrange.zig").Edges{ .right = true, .bottom = true }, d.server.focus.ours.?.part.side);
    down(&d, left);
    go(&d, r.x1 + 46, r.y1 + 26);
    try k.app.sync(&d);
    try testing.expectEqual([2]i32{ 300, 180 }, k.app.last_size);
    up(&d, left);
    try testing.expect(std.mem.find(u8, k.hands.buf[0..k.hands.len], "press") == null);
    // Inside, all of it is the app's.
    go(&d, r.x0, r.y0);
    try testing.expect(d.server.focus.ours == null and d.server.under(@floatFromInt(r.x0), @floatFromInt(r.y0)) != null);
}

test "two halves share the line between them" {
    var d: Desk = try .init(testing.allocator, 1000, 600, 120);
    defer d.deinit();
    var a: Person = undefined;
    try a.init(&d, 0, 0, 300, 200, 0xff0000);
    defer a.deinit();
    var b: Person = undefined;
    try b.init(&d, 500, 0, 300, 200, 0xff00);
    defer b.deinit();
    press(&d, &.{ key.meta, key.right });
    try follow(&b, &d);
    d.server.raise(windowOf(&a));
    press(&d, &.{ key.meta, key.left });
    try follow(&a, &d);
    go(&d, 498, 300);
    down(&d, left);
    try a.app.sync(&d);
    try p.xdg_toplevel.resize(&a.app.conn, a.win.toplevel, a.hands.seat, a.hands.press, p.xdg_toplevel.ResizeEdge.right);
    try a.app.sync(&d);
    go(&d, 698, 300);
    try follow(&a, &d);
    try follow(&b, &d);
    try expectPlace(&a, 0, 0, 700, 600);
    try expectPlace(&b, 700, 0, 300, 600);
    up(&d, left);
    // A new half fits the moved line.
    press(&d, &.{ key.meta, key.right });
    try follow(&a, &d);
    try expectPlace(&a, 700, 0, 300, 600);
    // Pulled at an outer side, a half becomes a window of its own.
    go(&d, 990, 300);
    down(&d, left);
    try a.app.sync(&d);
    try p.xdg_toplevel.resize(&a.app.conn, a.win.toplevel, a.hands.seat, a.hands.press, p.xdg_toplevel.ResizeEdge.right);
    try a.app.sync(&d);
    go(&d, 940, 300);
    up(&d, left);
    try follow(&a, &d);
    try expectPlace(&a, 700, 0, 250, 600);
    try testing.expect(windowOf(&a).want.mode() == .normal);
}

test "a half is pulled at its inner side, whatever its app does there, and only from outside" {
    var d: Desk = try .init(testing.allocator, 1000, 600, 120);
    defer d.deinit();
    var a: Person = undefined;
    try a.init(&d, 0, 0, 300, 200, 0xff0000);
    defer a.deinit();
    var b: Person = undefined;
    try b.init(&d, 500, 0, 300, 200, 0xff00);
    defer b.deinit();
    press(&d, &.{ key.meta, key.right });
    try follow(&b, &d);
    d.server.raise(windowOf(&a));
    press(&d, &.{ key.meta, key.left });
    try follow(&a, &d);
    // In the upper window and out of reach of its side.
    for ([_]i32{ 499, 506 }) |x| {
        go(&d, x, 300);
        try testing.expectEqual(null, d.server.focus.ours);
    }
    go(&d, 502, 300);
    try testing.expectEqual(@import("arrange.zig").Edges{ .right = true }, d.server.focus.ours.?.part.side);
    // Nothing at the edge of the screen.
    for ([_]i32{ 0, 250 }) |x| {
        go(&d, x, 0);
        try testing.expectEqual(null, d.server.focus.ours);
    }
    go(&d, 502, 300);
    down(&d, left);
    go(&d, 702, 300);
    try follow(&a, &d);
    try follow(&b, &d);
    up(&d, left);
    try expectPlace(&a, 0, 0, 700, 600);
    try expectPlace(&b, 700, 0, 300, 600);
    // Neither app heard of the press.
    try testing.expect(std.mem.find(u8, a.hands.buf[0..a.hands.len], "press") == null);
    try testing.expect(std.mem.find(u8, b.hands.buf[0..b.hands.len], "press") == null);
    // In full, there is nothing to pull.
    press(&d, &.{ key.meta, key.f });
    try follow(&a, &d);
    go(&d, 999, 599);
    try testing.expectEqual(null, d.server.focus.ours);
}

test "workspaces keep their windows, and a window can be taken along" {
    var d: Desk = try .init(testing.allocator, 400, 300, 120);
    defer d.deinit();
    const v = &d.server;
    var a: Person = undefined;
    try a.init(&d, 0, 0, 100, 100, 0xff0000);
    defer a.deinit();
    press(&d, &.{ key.meta, key.three });
    try a.hands.expect(&d, "down125 mods64/0 up125 mods0/0 nokeys{d}", .{a.win.surface});
    try testing.expect(a.app.states & bit(S.suspended) != 0);
    try testing.expectEqual(@as(u32, t.background), d.at(50, 50));
    try testing.expectEqual(null, v.in_use);
    // What nobody sees isn't told to draw.
    a.app.frames = 0;
    _ = try p.wl_surface.frame(&a.app.conn, a.win.surface);
    try a.win.show(&a.app, &d, &a.paper);
    try testing.expectEqual(@as(usize, 0), a.app.frames);
    var b: Person = undefined;
    try b.init(&d, 0, 0, 100, 100, 0xff00);
    defer b.deinit();
    try testing.expectEqual(@as(u8, 2), windowOf(&b).desk);
    try testing.expectEqual(@as(u32, 0xff00ff00), d.at(50, 50));
    // One to the left, without and with the window. At the end of the row nothing happens.
    press(&d, &.{ key.meta, key.ctrl, key.left });
    try testing.expectEqual(@as(u8, 1), v.desk);
    press(&d, &.{ key.meta, key.ctrl, key.right });
    try testing.expect(v.in_use == windowOf(&b));
    press(&d, &.{ key.meta, key.ctrl, key.shift, key.left });
    try testing.expectEqual([2]u8{ 1, 1 }, .{ v.desk, windowOf(&b).desk });
    press(&d, &.{ key.meta, key.shift, key.one });
    try testing.expectEqual([2]u8{ 1, 0 }, .{ v.desk, windowOf(&b).desk });
    try testing.expectEqual(null, v.in_use);
    press(&d, &.{ key.meta, key.ctrl, key.left });
    press(&d, &.{ key.meta, key.ctrl, key.left });
    try testing.expectEqual(@as(u8, 0), v.desk);
    try b.app.sync(&d);
    try testing.expect(v.in_use == windowOf(&b));
    try a.app.sync(&d);
    try testing.expectEqual(@as(usize, 1), a.app.frames);
    try testing.expect(a.app.states & bit(S.suspended) == 0);
    try t.checkWindows(&d);
    try d.checkRedraw();
}

test "Alt+Tab goes back to the window used before, also a minimized one" {
    var d: Desk = try .init(testing.allocator, 400, 300, 120);
    defer d.deinit();
    const v = &d.server;
    var people: [3]Person = undefined;
    for (&people, 0..) |*k, i| try k.init(&d, @intCast(i * 50), 0, 100, 100, @as(u32, 0xff0000) >> @intCast(i * 8));
    defer for (&people) |*k| k.deinit();
    const a = windowOf(&people[0]);
    const b = windowOf(&people[1]);
    const c = windowOf(&people[2]);
    press(&d, &.{ key.alt, key.tab });
    try testing.expect(v.in_use == b);
    press(&d, &.{ key.alt, key.tab });
    try testing.expect(v.in_use == c);
    // While Alt is held nothing changes yet.
    hold(&d, key.alt);
    press(&d, &.{key.tab});
    press(&d, &.{key.tab});
    try testing.expect(v.in_use == c);
    try testing.expect(v.focus.walking.?.windows[v.focus.walking.?.at] == a);
    let(&d, key.alt);
    try testing.expect(v.in_use == a);
    // Backwards, and Escape changes nothing.
    hold(&d, key.alt);
    press(&d, &.{ key.shift, key.tab });
    try testing.expect(v.focus.walking.?.windows[v.focus.walking.?.at] == b);
    press(&d, &.{key.esc});
    let(&d, key.alt);
    try testing.expect(v.in_use == a);
    // Out of sight, and back.
    press(&d, &.{ key.meta, key.page_down });
    try testing.expect(v.in_use == c and !v.visible(a));
    d.turn();
    try testing.expectEqual(@as(u32, t.background), d.at(10, 10));
    press(&d, &.{ key.alt, key.tab });
    try testing.expect(v.in_use == a and v.visible(a));
    // One that ends meanwhile is no choice any more.
    hold(&d, key.alt);
    press(&d, &.{key.tab});
    try p.xdg_toplevel.destroy(&people[2].app.conn, people[2].win.toplevel);
    try people[2].app.sync(&d);
    try testing.expectEqual(@as(usize, 2), v.focus.walking.?.count);
    let(&d, key.alt);
    try testing.expect(v.in_use == b);
    // Everything away, and back.
    press(&d, &.{ key.meta, key.d });
    try testing.expect(v.in_use == null and !v.visible(a) and !v.visible(b));
    press(&d, &.{ key.meta, key.d });
    try testing.expect(v.in_use == b and v.visible(a));
    try t.checkWindows(&d);
}

test "all windows are shown side by side until one is taken, also those of other workspaces" {
    var d: Desk = try .init(testing.allocator, 1200, 800, 120);
    defer d.deinit();
    const v = &d.server;
    var people: [4]Person = undefined;
    for (&people, 0..) |*k, i| try k.init(&d, @intCast(i * 50), 0, 300, 200, @as(u32, 0xff0000) >> @intCast(i * 8));
    defer for (&people) |*k| k.deinit();
    const a = windowOf(&people[0]);
    const b = windowOf(&people[1]);
    const c = windowOf(&people[2]);
    const e = windowOf(&people[3]);
    v.sendTo(a, 2);
    v.minimize(b);
    v.use(e);
    const w_key = 17;
    press(&d, &.{ key.meta, w_key });
    // It stays without a key held, and is there at once.
    try testing.expectEqual(@as(usize, 3), v.focus.choosing().?.count);
    try testing.expect(v.focus.choosing().?.windows[0] == e);
    d.turn();
    // The app below hears neither the mouse nor the keys.
    try testing.expect(v.focus.under == null);
    // The same keys, Escape, and a click beside them end it, and nothing has changed.
    press(&d, &.{ key.meta, w_key });
    try testing.expect(v.focus.walking == null and v.in_use == e);
    press(&d, &.{ key.meta, w_key });
    press(&d, &.{key.esc});
    try testing.expect(v.focus.walking == null and v.in_use == e);
    press(&d, &.{ key.meta, w_key });
    d.turn();
    @import("input_tests.zig").go(&d, 1, 799);
    @import("input_tests.zig").click(&d);
    try testing.expect(v.focus.walking == null and v.in_use == e);
    // Arrows choose, and Enter takes: here one that was out of the way.
    press(&d, &.{ key.meta, w_key });
    d.turn();
    for (0..3) |_| if (v.focus.choosing().?.windows[v.focus.choosing().?.at] != b) press(&d, &.{106});
    press(&d, &.{28});
    try testing.expect(v.focus.walking == null and v.in_use == b and v.visible(b));
    // With those of all workspaces a click goes to the one where it is.
    v.focus.shows_all = true;
    press(&d, &.{ key.meta, w_key });
    d.turn();
    try testing.expectEqual(@as(usize, 4), v.focus.choosing().?.count);
    const there = for (v.focus.choosing().?.windows[0..4], 0..) |w, i| {
        if (w == a) break i;
    } else unreachable;
    const spot = v.scene.spread.of(v.focus.choosing().?.windows[there]).?.slot.?.at;
    @import("input_tests.zig").go(&d, spot[0] + 5, spot[1] + spot[3] - 5);
    @import("input_tests.zig").click(&d);
    try testing.expect(v.in_use == a and v.desk == 2);
    // The last one ends meanwhile.
    v.focus.shows_all = false;
    press(&d, &.{ key.meta, w_key });
    try testing.expectEqual(@as(usize, 1), v.focus.choosing().?.count);
    try p.xdg_toplevel.destroy(&people[0].app.conn, people[0].win.toplevel);
    try people[0].app.sync(&d);
    try testing.expect(v.focus.walking == null);
    // No window here, but there are other workspaces to go to. With only this one nothing happens.
    press(&d, &.{ key.meta, w_key });
    try testing.expect(v.focus.choosing().?.now() == null);
    press(&d, &.{ key.meta, w_key });
    try testing.expect(v.focus.walking == null);
    v.goTo(0);
    press(&d, &.{ key.meta, w_key });
    try testing.expect(v.focus.walking != null);
    v.focus.lockBegan(v);
    try testing.expect(v.focus.walking == null);
    _ = c;
    try t.checkWindows(&d);
}

test "a dialog stays in front of its window, in its middle, and goes where it goes" {
    var d: Desk = try .init(testing.allocator, 600, 400, 120);
    defer d.deinit();
    const v = &d.server;
    var k: Person = undefined;
    try k.init(&d, 100, 100, 300, 200, 0xff0000);
    defer k.deinit();
    const main = windowOf(&k);
    const c = &k.app.conn;
    const s = try p.wl_compositor.create_surface(c, k.app.compositor);
    const xdg = try p.xdg_wm_base.get_xdg_surface(c, k.app.shell, s);
    const dialog: Win = .{ .surface = s, .xdg = xdg, .toplevel = try p.xdg_surface.get_toplevel(c, xdg) };
    try p.xdg_toplevel.set_parent(c, dialog.toplevel, k.win.toplevel);
    try p.wl_surface.commit(c, s);
    try k.app.sync(&d);
    try dialog.ack(&k.app);
    var paper: Paper = try .init(&k.app, 100, 50, t.xrgb, 0xff);
    defer paper.deinit();
    try dialog.show(&k.app, &d, &paper);
    const small = v.in_use.?;
    try testing.expect(small.over == main);
    try testing.expectEqual(Rect.of(200, 175, 100, 50), small.place());
    var other: Person = undefined;
    try other.init(&d, 0, 0, 600, 400, 0xff00);
    defer other.deinit();
    // The window is used, the dialog is in front, and both are in front of the third.
    v.raise(main);
    try testing.expect(v.in_use == main);
    try testing.expect(v.windows.items[2] == small and v.windows.items[1] == main);
    v.minimize(small);
    try testing.expect(main.minimized and small.minimized);
    v.raise(small);
    v.sendTo(main, 3);
    try testing.expectEqual(@as(u8, 3), small.desk);
    v.goTo(3);
    try testing.expect(v.visible(small));
    try t.checkWindows(&d);
    // Its window ends first.
    try p.xdg_toplevel.destroy(c, k.win.toplevel);
    try k.app.sync(&d);
    try testing.expectEqual(null, small.over);
    try testing.expect(!k.app.broken and t.reason_len == 0);
    // Nothing is its own dialog.
    try p.xdg_toplevel.set_parent(c, dialog.toplevel, dialog.toplevel);
    try k.app.sync(&d);
    try testing.expect(t.reason_len > 0);
}

test "a dialog that comes before its window, or gets it later, ends up on the same workspace" {
    var d: Desk = try .init(testing.allocator, 300, 200, 120);
    defer d.deinit();
    const v = &d.server;
    var a: t.App = try .init(&d);
    defer a.deinit();
    const c = &a.conn;
    var paper: Paper = try .init(&a, 100, 50, t.xrgb, 0xff);
    defer paper.deinit();
    const main: Win = try .init(&a, &d);
    const dialog: Win = try .init(&a, &d);
    try p.xdg_toplevel.set_parent(c, dialog.toplevel, main.toplevel);
    v.goTo(2);
    try dialog.show(&a, &d, &paper);
    const small = v.in_use.?;
    // Its window isn't open, so it opens where the person is.
    try testing.expectEqual([2]u8{ 2, 2 }, .{ v.desk, small.desk });
    v.goTo(3);
    try main.show(&a, &d, &paper);
    const big = v.in_use.?;
    try testing.expect(small.over == big);
    try testing.expectEqual([2]u8{ 3, 3 }, .{ big.desk, small.desk });
    try t.checkWindows(&d);
    // On its own it can go elsewhere, until it hangs on that window again.
    try p.xdg_toplevel.set_parent(c, dialog.toplevel, 0);
    try a.sync(&d);
    v.sendTo(small, 1);
    try testing.expectEqual([2]u8{ 3, 1 }, .{ big.desk, small.desk });
    v.goTo(1);
    v.raise(small);
    try p.xdg_toplevel.set_parent(c, dialog.toplevel, main.toplevel);
    try a.sync(&d);
    try testing.expectEqual([2]u8{ 3, 3 }, .{ big.desk, small.desk });
    // It left this workspace, so it doesn't have the keys any more.
    try testing.expectEqual(null, v.in_use);
    try t.checkWindows(&d);
}

test "a window of one app is a dialog of another app's window, until either of them ends it" {
    var d: Desk = try .init(testing.allocator, 600, 400, 120);
    defer d.deinit();
    const v = &d.server;
    var browser: Person = undefined;
    try browser.init(&d, 100, 100, 300, 200, 0xff0000);
    defer browser.deinit();
    const main = windowOf(&browser);
    const exporter = try browser.app.bind(more.zxdg_exporter_v2, 1);
    var lent = try more.zxdg_exporter_v2.export_toplevel(&browser.app.conn, exporter, browser.win.surface);
    try browser.app.sync(&d);

    var other: t.App = try .init(&d);
    defer other.deinit();
    const c = &other.conn;
    const importer = try other.bind(more.zxdg_importer_v2, 1);
    // A made-up word means nothing.
    const none = try more.zxdg_importer_v2.import_toplevel(c, importer, "0123456789abcdef0123456789abcdef");
    var paper: Paper = try .init(&other, 100, 50, t.xrgb, 0xff);
    defer paper.deinit();
    var files: Win = try .init(&other, &d);
    try more.zxdg_imported_v2.set_parent_of(c, none, files.surface);
    try other.sync(&d);
    try testing.expectEqual(@as(usize, 1), other.ended_words);

    // It opens in the middle of the window it belongs to, and comes and goes with it.
    var taken = try more.zxdg_importer_v2.import_toplevel(c, importer, &browser.app.word);
    try more.zxdg_imported_v2.set_parent_of(c, taken, files.surface);
    try files.show(&other, &d, &paper);
    const small = v.in_use.?;
    try testing.expect(small.over == main and small != main);
    try testing.expectEqual(Rect.of(200, 175, 100, 50), small.place());
    v.raise(main);
    try testing.expect(v.windows.items[1] == small);
    v.sendTo(main, 3);
    try testing.expectEqual(@as(u8, 3), small.desk);
    try t.checkWindows(&d);
    try testing.expectEqual(@as(usize, 1), other.ended_words);

    // Not in a circle: the window can't be the dialog of its dialog.
    const back = try more.zxdg_exporter_v2.export_toplevel(c, try other.bind(more.zxdg_exporter_v2, 1), files.surface);
    try other.sync(&d);
    const taken_back = try more.zxdg_importer_v2.import_toplevel(&browser.app.conn, try browser.app.bind(more.zxdg_importer_v2, 1), &other.word);
    try more.zxdg_imported_v2.set_parent_of(&browser.app.conn, taken_back, browser.win.surface);
    try browser.app.sync(&d);
    try testing.expectEqual(null, main.over);
    try more.zxdg_exported_v2.destroy(c, back);
    try other.sync(&d);
    try browser.app.listen();
    try testing.expectEqual(@as(usize, 1), browser.app.ended_words);

    // The one who has the word lets go.
    try more.zxdg_imported_v2.destroy(c, taken);
    try other.sync(&d);
    try testing.expectEqual(null, small.over);
    try testing.expectEqual(@as(usize, 1), other.ended_words);
    // The one who gave it takes it back.
    taken = try more.zxdg_importer_v2.import_toplevel(c, importer, &browser.app.word);
    try more.zxdg_imported_v2.set_parent_of(c, taken, files.surface);
    try other.sync(&d);
    try testing.expect(small.over == main);
    try more.zxdg_exported_v2.destroy(&browser.app.conn, lent);
    try browser.app.sync(&d);
    try other.listen();
    try testing.expectEqual(null, small.over);
    try testing.expectEqual(@as(usize, 2), other.ended_words);
    // From then on it does nothing.
    try more.zxdg_imported_v2.set_parent_of(c, taken, files.surface);
    try other.sync(&d);
    try testing.expectEqual(null, small.over);

    // The window goes, with its word still out.
    lent = try more.zxdg_exporter_v2.export_toplevel(&browser.app.conn, exporter, browser.win.surface);
    try browser.app.sync(&d);
    taken = try more.zxdg_importer_v2.import_toplevel(c, importer, &browser.app.word);
    try more.zxdg_imported_v2.set_parent_of(c, taken, files.surface);
    try other.sync(&d);
    try testing.expect(small.over == main);
    try p.xdg_toplevel.destroy(&browser.app.conn, browser.win.toplevel);
    try browser.app.sync(&d);
    try testing.expectEqual(null, small.over);
    try p.xdg_surface.destroy(&browser.app.conn, browser.win.xdg);
    try p.wl_surface.destroy(&browser.app.conn, browser.win.surface);
    try browser.app.sync(&d);
    try other.listen();
    try testing.expectEqual(@as(usize, 3), other.ended_words);
    try t.checkWindows(&d);
    try testing.expect(!browser.app.broken and !other.broken and t.reason_len == 0);
    // Only a window can have one.
    _ = try more.zxdg_exporter_v2.export_toplevel(c, try other.bind(more.zxdg_exporter_v2, 1), try p.wl_compositor.create_surface(c, other.compositor));
    try other.sync(&d);
    try testing.expect(t.reason_len > 0);
}

test "an app that ends takes its words and its dialogs with it" {
    for ([_]bool{ false, true }) |browser_first| {
        var d: Desk = try .init(testing.allocator, 600, 400, 120);
        defer d.deinit();
        var apps: [2]t.App = undefined;
        for (&apps) |*a| a.* = try .init(&d);
        defer for (&apps) |*a| a.deinit();
        var papers: [2]Paper = undefined;
        for (&papers, &apps) |*q, *a| q.* = try .init(a, 100, 50, t.xrgb, 0xff);
        defer for (&papers) |*q| q.deinit();
        const main: Win = try .init(&apps[0], &d);
        try main.show(&apps[0], &d, &papers[0]);
        _ = try more.zxdg_exporter_v2.export_toplevel(&apps[0].conn, try apps[0].bind(more.zxdg_exporter_v2, 1), main.surface);
        try apps[0].sync(&d);
        const files: Win = try .init(&apps[1], &d);
        const taken = try more.zxdg_importer_v2.import_toplevel(&apps[1].conn, try apps[1].bind(more.zxdg_importer_v2, 1), &apps[0].word);
        try more.zxdg_imported_v2.set_parent_of(&apps[1].conn, taken, files.surface);
        try files.show(&apps[1], &d, &papers[1]);
        const v = &d.server;
        try testing.expect(v.in_use.?.over != null);
        const client = apps[if (browser_first) 0 else 1].client;
        _ = v.clients.orderedRemove(std.mem.findScalar(@TypeOf(client), v.clients.items, client).?);
        client.destroy();
        d.turn();
        try testing.expectEqual(@as(usize, 1), v.windows.items.len);
        try testing.expectEqual(null, v.windows.items[0].over);
        try testing.expectEqual(@as(usize, if (browser_first) 0 else 1), v.lent.items.len);
        try t.checkWindows(&d);
    }
}

test "the keys follow the mouse after a moment, and a click on the window beside brings it up" {
    var d: Desk = try .init(testing.allocator, 400, 300, 120);
    defer d.deinit();
    const v = &d.server;
    v.focus.follow_after = 240;
    v.focus.follow_rest = 80;
    var a: Person = undefined;
    try a.init(&d, 0, 0, 100, 100, 0xff0000);
    defer a.deinit();
    var b: Person = undefined;
    try b.init(&d, 50, 0, 100, 100, 0xff00);
    defer b.deinit();
    go(&d, 10, 50);
    d.turn();
    try testing.expect(v.in_use == windowOf(&b));
    v.time += 79;
    d.turn();
    try testing.expect(v.in_use == windowOf(&b));
    try testing.expectEqual(@as(u32, 1), v.focus.due(v.time).?);
    v.time += 1;
    d.turn();
    try testing.expect(v.in_use == windowOf(&a));
    // Only the keys: the other one is still in front.
    try testing.expectEqual(@as(u32, 0xff00ff00), d.at(75, 50));
    // Over the empty desktop nothing changes.
    go(&d, 350, 250);
    v.time += 1000;
    d.turn();
    try testing.expect(v.in_use == windowOf(&a));
    // Only passing by is nothing: the mouse never rests there.
    for (0..3) |i| {
        go(&d, 110 + 10 * @as(f64, @floatFromInt(i)), 50);
        v.time += 70;
        d.turn();
        try testing.expect(v.in_use == windowOf(&a));
    }
    go(&d, 10, 50);
    v.time += 1000;
    d.turn();
    try testing.expect(v.in_use == windowOf(&a));
    down(&d, left);
    up(&d, left);
    d.turn();
    try testing.expectEqual(@as(u32, 0xffff0000), d.at(75, 50));
    // A hand that never rests gets there too, a little later.
    const from = v.time;
    var x: f64 = 110;
    while (v.in_use == windowOf(&a)) : (v.time += 10) {
        x = if (x == 110) 112 else 110;
        go(&d, x, 50);
        d.turn();
        try testing.expect(v.time - from <= 250);
    }
    try testing.expect(v.time - from >= 240);
}

test "a window that comes by itself takes no letters away from somebody who writes" {
    var d: Desk = try .init(testing.allocator, 400, 300, 120);
    defer d.deinit();
    const v = &d.server;
    const writing = @import("server.zig").writing;
    var a: Person = undefined;
    try a.init(&d, 0, 0, 100, 100, 0xff0000);
    defer a.deinit();
    const text = v.in_use.?;
    // What was pressed last, how long ago, whether the other app was there before that, and whether its window takes
    // the keys.
    const cases = [_]struct { []const u32, u32, bool, bool }{
        .{ &.{key.d}, 100, true, false },
        .{ &.{ key.shift, key.d }, 100, true, false },
        .{ &.{ key.d, key.backspace, key.left, key.shift }, 100, true, false },
        // In the middle of a word it doesn't matter when the other one started. The same letter again is no word.
        .{ &.{ key.d, key.f, key.d, key.q }, 100, false, false },
        .{ &.{ key.d, key.d, key.d, key.d, key.q }, 100, false, true },
        // Long ago.
        .{ &.{key.d}, writing + 1, true, true },
        // The letter is what started it.
        .{ &.{key.d}, 100, false, true },
        // Enter, Escape and shortcuts may mean it.
        .{ &.{ key.d, key.enter }, 100, true, true },
        .{ &.{ key.d, key.esc }, 100, true, true },
        .{ &.{ key.ctrl, key.d }, 100, true, true },
        .{ &.{ key.alt, key.d }, 100, true, true },
        // Nobody wrote.
        .{ &.{key.left}, 100, true, true },
    };
    for (cases) |c| {
        const codes, const ago, const before, const takes = c;
        errdefer std.debug.print("{any}\n", .{c});
        v.raise(text);
        v.focus.typed = null;
        v.time +%= 10_000;
        var b: App = undefined;
        if (before) b = try .init(&d);
        v.time +%= 10;
        // Shift, Ctrl and Alt are held; the others are pressed one after the other.
        if (codes[0] == key.d) {
            for (codes) |code| press(&d, &.{code});
        } else press(&d, codes);
        v.time +%= 10;
        if (!before) b = try .init(&d);
        defer b.deinit();
        v.time +%= ago - 10;
        const w: Win = try .init(&b, &d);
        var paper: Paper = try .init(&b, 60, 40, t.xrgb, 0xff);
        defer paper.deinit();
        try w.show(&b, &d, &paper);
        try testing.expectEqual(2, v.windows.items.len);
        try testing.expectEqual(takes, v.in_use.? != text);
        // It lies right behind, and is the next one to go to.
        try testing.expectEqual(takes, v.windows.items[0] == text);
        if (!takes) {
            press(&d, &.{ key.alt, key.tab });
            try testing.expect(v.in_use.? != text);
        }
    }
    // Its own dialogs come up all the same, and so does what it asked another app to bring.
    v.raise(text);
    v.time +%= 10;
    press(&d, &.{key.d});
    v.time +%= 10;
    const own: Win = try .init(&a.app, &d);
    var paper: Paper = try .init(&a.app, 60, 40, t.xrgb, 0xff);
    defer paper.deinit();
    try own.show(&a.app, &d, &paper);
    try testing.expect(v.in_use.? != text);
    v.raise(text);
    var b: Person = undefined;
    b.app = try .init(&d);
    defer b.app.deinit();
    try b.hands.init(&b.app, 9);
    defer b.hands.deinit();
    v.time +%= 10;
    press(&d, &.{key.d});
    v.time +%= 10;
    const V = p.xdg_activation_v1;
    const ask = try V.get_activation_token(&a.app.conn, a.hands.activation);
    try p.xdg_activation_token_v1.commit(&a.app.conn, ask);
    try a.app.sync(&d);
    const w: Win = try .init(&b.app, &d);
    try V.activate(&b.app.conn, b.hands.activation, a.hands.token, w.surface);
    var page: Paper = try .init(&b.app, 60, 40, t.xrgb, 0xff);
    defer page.deinit();
    try w.show(&b.app, &d, &page);
    try testing.expect(v.in_use.?.surface.client == b.app.client);
    try d.checkRedraw();
}

test "behind somebody who writes, a dialog is still in front of its own window" {
    var d: Desk = try .init(testing.allocator, 400, 300, 120);
    defer d.deinit();
    const v = &d.server;
    var b: Person = undefined;
    try b.init(&d, 0, 0, 100, 100, 0xff00);
    defer b.deinit();
    const other = v.in_use.?;
    var a: Person = undefined;
    try a.init(&d, 0, 0, 100, 100, 0xff0000);
    defer a.deinit();
    const text = v.in_use.?;
    v.time +%= 10;
    press(&d, &.{key.d});
    const w: Win = try .init(&b.app, &d);
    try p.xdg_toplevel.set_parent(&b.app.conn, w.toplevel, b.win.toplevel);
    var paper: Paper = try .init(&b.app, 60, 40, t.xrgb, 0xff);
    defer paper.deinit();
    try w.show(&b.app, &d, &paper);
    try testing.expectEqual(text, v.in_use.?);
    try testing.expectEqual(3, v.windows.items.len);
    try testing.expect(v.windows.items[0] == other and v.windows.items[1].over == other and v.windows.items[2] == text);
}

test "an app that hangs can be ended with a click" {
    var d: Desk = try .init(testing.allocator, 400, 300, 120);
    defer d.deinit();
    var a: Person = undefined;
    try a.init(&d, 0, 0, 100, 100, 0xff0000);
    defer a.deinit();
    press(&d, &.{ key.meta, key.ctrl, key.esc });
    go(&d, 300, 200);
    down(&d, left);
    up(&d, left);
    d.turn();
    // Nothing there.
    try testing.expectEqual(@as(usize, 1), d.server.clients.items.len);
    press(&d, &.{ key.meta, key.ctrl, key.esc });
    go(&d, 50, 50);
    down(&d, left);
    up(&d, left);
    d.turn();
    try testing.expectEqual(@as(usize, 0), d.server.clients.items.len);
    try testing.expect(!d.server.focus.killing);
}
