//! The title bars, the desktop, the windows to choose from, and how it all moves. With the clock in
//! the test's hands, so each moment of a motion can be looked at.

const std = @import("std");
const zui = @import("zui");
const p = zui.wl.protocol;
const testing = std.testing;
const build_options = @import("build_options");
const t = @import("tests.zig");
const Desk = t.Desk;
const App = t.App;
const Win = t.Win;
const Paper = t.Paper;
const Person = @import("input_tests.zig").Person;
const go = @import("input_tests.zig").go;
const wt = @import("window_tests.zig");
const key = wt.key;
const press = wt.press;
const follow = wt.follow;
const windowOf = wt.windowOf;
const Shop = @import("card_tests.zig").Shop;
const Card = @import("card.zig").Card;
const Rect = @import("region.zig").Rect;
const trim = @import("trim.zig");
const paint = @import("paint.zig");
const Row = @import("row.zig").Row;
const Window = @import("window.zig").Window;
const Style = @import("style.zig").Style;
const Choices = @import("choices").Choices;
const scene_mod = @import("scene.zig");

const left = 0x110;
const Deco = p.zxdg_toplevel_decoration_v1;

/// A screen with everything switched on.
fn lively(w: u32, h: u32, scale: u32, card: ?*Card) !Desk {
    var d: Desk = try .initWith(testing.allocator, w, h, scale, card);
    d.dress();
    return d;
}

/// Time goes by, picture by picture. Says how many were drawn.
fn wait(d: *Desk, millis: u64) usize {
    var drawn: usize = 0;
    const until = d.now + millis * std.time.ns_per_ms;
    while (d.now < until) {
        d.now += 7 * std.time.ns_per_ms;
        d.server.scene.now = d.now;
        d.server.time = @truncate(d.now / std.time.ns_per_ms);
        if (d.server.settle(true)) drawn += 1;
        d.server.shown(d.now);
    }
    return drawn;
}

/// The app wants a title bar from us, and gets one.
pub fn frame(k: *Person, d: *Desk) !void {
    const manager = try k.app.bind(p.zxdg_decoration_manager_v1, 1);
    const deco = try p.zxdg_decoration_manager_v1.get_toplevel_decoration(&k.app.conn, manager, k.win.toplevel);
    try Deco.set_mode(&k.app.conn, deco, Deco.Mode.server_side);
    try p.xdg_toplevel.set_title(&k.app.conn, k.win.toplevel, "A window");
    try follow(k, d);
}

/// All is at its place, nothing moves, and nobody draws for nothing.
fn expectRest(d: *Desk) !void {
    _ = wait(d, 3000);
    try testing.expectEqual(@as(usize, 0), wait(d, 100));
    try testing.expect(d.server.screen.pace.resting() and !d.server.scene.moving);
    try testing.expectEqual(@as(usize, 0), d.server.scene.ghosts.items.len);
    if (d.server.screen.card) |card| try testing.expectEqual(d.server.scene.faces.items.len + @intFromBool(d.server.scene.spread.row.wall != null), card.shots);
}

/// The brightness of a pixel's green, which windows in these tests have and the desktop hardly.
fn green(d: *Desk, x: usize, y: usize) u32 {
    return d.at(x, y) >> 8 & 0xff;
}

fn middleOf(k: *const Person, b: trim.Button) [2]f64 {
    const w = windowOf(k);
    const r = w.place();
    const at = trim.buttonAt(b, r.width(), w.bar(), true).?;
    return .{ @floatFromInt(r.x0 + at.x0 + @divFloor(at.width(), 2)), @floatFromInt(r.y0 + at.y0 + @divFloor(at.height(), 2)) };
}

test "the buttons of a title bar do what they say, if let go on them" {
    var d: Desk = try .init(testing.allocator, 1000, 600, 120);
    defer d.deinit();
    var k: Person = undefined;
    try k.init(&d, 100, 90, 300, 200, 0x00ff00);
    defer k.deinit();
    try frame(&k, &d);
    const w = windowOf(&k);
    try testing.expectEqual(Rect.of(100, 90, 300, 236), w.place());
    try testing.expectEqual(@as(u32, 0xff00ff00), d.at(200, 90 + 36));
    try testing.expect(d.at(200, 90 + 35) != 0xff00ff00);

    // A new title is seen at once.
    try testing.expect(d.server.screen.pace.resting());
    try p.xdg_toplevel.set_title(&k.app.conn, k.win.toplevel, "Another name");
    try k.app.conn.flush();
    _ = k.app.client.work();
    try testing.expect(!d.server.screen.pace.resting());
    d.turn();

    // Lit while the mouse is on it.
    const close = middleOf(&k, .close);
    const dark = d.at(@intFromFloat(close[0] - 8), @intFromFloat(close[1]));
    go(&d, close[0], close[1]);
    d.turn();
    try testing.expect(d.at(@intFromFloat(close[0] - 8), @intFromFloat(close[1])) != dark);
    // Not while a click means something else.
    press(&d, &.{ key.meta, key.ctrl, key.esc });
    go(&d, close[0], close[1] + 1);
    d.turn();
    try testing.expectEqual(dark, d.at(@intFromFloat(close[0] - 8), @intFromFloat(close[1])));
    press(&d, &.{key.esc});
    go(&d, close[0], close[1]);
    // Pressed here and let go elsewhere means nothing, and the window doesn't move.
    wt.down(&d, left);
    go(&d, 500, 500);
    wt.up(&d, left);
    try k.app.sync(&d);
    try testing.expectEqual(@as(usize, 0), k.app.closes);
    try testing.expectEqual(@as(u32, dark), d.at(@intFromFloat(close[0] - 8), @intFromFloat(close[1])));
    try testing.expectEqual(Rect.of(100, 90, 300, 236), w.place());
    go(&d, close[0], close[1]);
    wt.down(&d, left);
    wt.up(&d, left);
    try k.app.sync(&d);
    try testing.expectEqual(@as(usize, 1), k.app.closes);

    const grow = middleOf(&k, .maximize);
    go(&d, grow[0], grow[1]);
    wt.down(&d, left);
    wt.up(&d, left);
    try follow(&k, &d);
    try testing.expectEqual(Rect.of(0, 0, 1000, 600), w.place());
    // The same button brings it back.
    const back = middleOf(&k, .maximize);
    go(&d, back[0], back[1]);
    wt.down(&d, left);
    wt.up(&d, left);
    try follow(&k, &d);
    try testing.expectEqual(Rect.of(100, 90, 300, 236), w.place());

    const down = middleOf(&k, .minimize);
    go(&d, down[0], down[1]);
    wt.down(&d, left);
    wt.up(&d, left);
    try k.app.sync(&d);
    try testing.expect(w.minimized and d.server.focus.ours == null);
    // The app never heard of the mouse in all that.
    try k.hands.forget(&d);
}

test "a title bar moves its window, and twice quickly fills the screen" {
    var d: Desk = try .init(testing.allocator, 1000, 600, 120);
    defer d.deinit();
    var k: Person = undefined;
    try k.init(&d, 100, 90, 300, 200, 0x00ff00);
    defer k.deinit();
    try frame(&k, &d);
    const w = windowOf(&k);
    go(&d, 150, 100);
    wt.down(&d, left);
    go(&d, 200, 130);
    wt.up(&d, left);
    try k.app.sync(&d);
    try testing.expectEqual(Rect.of(150, 120, 300, 236), w.place());
    // That was a pull and no click: a click now is the first one.
    _ = wait(&d, 500);
    for (0..2) |i| {
        try testing.expect(!w.want.maximized);
        wt.down(&d, left);
        wt.up(&d, left);
        if (i == 0) _ = wait(&d, 100);
    }
    try testing.expect(w.want.maximized);
    try follow(&k, &d);
    // Too slow, or too far away: two clicks.
    go(&d, 150, 10);
    _ = wait(&d, 1000);
    for (0..2) |_| {
        d.server.focus.button(&d.server, d.server.time, left, true);
        d.server.focus.button(&d.server, d.server.time, left, false);
        _ = wait(&d, 500);
    }
    d.server.focus.button(&d.server, d.server.time, left, true);
    d.server.focus.button(&d.server, d.server.time, left, false);
    go(&d, 180, 10);
    d.server.focus.button(&d.server, d.server.time, left, true);
    d.server.focus.button(&d.server, d.server.time, left, false);
    try testing.expect(w.want.maximized);
}

test "the edge just outside a window with our title bar is pulled" {
    var d: Desk = try .init(testing.allocator, 1000, 600, 120);
    defer d.deinit();
    var k: Person = undefined;
    try k.init(&d, 100, 90, 300, 200, 0x00ff00);
    defer k.deinit();
    try frame(&k, &d);
    const w = windowOf(&k);
    go(&d, 404, 200);
    d.turn();
    try testing.expect(d.server.focus.cursor.kind == .ew);
    go(&d, 403, 326);
    d.turn();
    try testing.expect(d.server.focus.cursor.kind == .nwse);
    wt.down(&d, left);
    go(&d, 423, 336);
    try follow(&k, &d);
    wt.up(&d, left);
    try follow(&k, &d);
    try testing.expectEqual(Rect.of(100, 90, 320, 246), w.place());
    go(&d, 500, 500);
    d.turn();
    try testing.expect(d.server.focus.cursor.kind == .arrow);
    // One that fills the screen has no such edge, and the app has its own cursor inside.
    press(&d, &.{ key.meta, key.f });
    try follow(&k, &d);
    go(&d, 999, 300);
    d.turn();
    try testing.expect(d.server.focus.ours == null);
}

test "a window opens and closes softly, and then nothing is left to do" {
    const card = try Shop.card();
    var d = try lively(400, 300, 120, card);
    defer d.deinit();
    try expectRest(&d);
    const empty = d.at(200, 150);
    var a: App = try .init(&d);
    defer a.deinit();
    const w: Win = try .init(&a, &d);
    var paper: Paper = try .init(&a, 200, 100, t.xrgb, 0x00ff00);
    defer paper.deinit();
    try w.show(&a, &d, &paper);
    // Half there: between the desktop and the window.
    _ = wait(&d, 35);
    try testing.expect(d.server.scene.moving);
    const some = green(&d, 200, 150);
    try testing.expect(some > (empty >> 8 & 0xff) + 20 and some < 250);
    // It starts a little smaller.
    const ground = empty >> 8 & 0xff;
    try testing.expect(green(&d, 101, 150) - ground < (some - ground) / 2);
    // The mouse finds it at its real place from the start.
    try testing.expect(d.server.pick(101, 150) != null);
    try expectRest(&d);
    try testing.expectEqual(@as(u32, 0xff00ff00), d.at(100, 150));
    try d.checkCard(2);

    // Its picture goes, and what it looked like stays a moment.
    try p.wl_surface.attach(&a.conn, w.surface, 0, 0, 0);
    try p.wl_surface.commit(&a.conn, w.surface);
    try a.sync(&d);
    try testing.expectEqual(@as(usize, 1), d.server.scene.ghosts.items.len);
    try testing.expect(d.server.pick(200, 150) == null);
    _ = wait(&d, 40);
    const less = green(&d, 200, 150);
    try testing.expect(less > (empty >> 8 & 0xff) + 20 and less < 250);
    try expectRest(&d);
    try testing.expectEqual(empty, d.at(200, 150));
}

test "an app that ends takes its windows away softly, the parts it lost just before too" {
    const card = try Shop.card();
    var d = try lively(400, 300, 120, card);
    defer d.deinit();
    {
        var a: App = try .init(&d);
        defer a.deinit();
        const w: Win = try .init(&a, &d);
        var black: Paper = try .init(&a, 200, 100, t.xrgb, 0);
        defer black.deinit();
        // Like Firefox: all that is seen is in a part of the window.
        const s = try p.wl_compositor.create_surface(&a.conn, a.compositor);
        const part = try p.wl_subcompositor.get_subsurface(&a.conn, a.subcompositor, s, w.surface);
        var paper: Paper = try .init(&a, 200, 100, t.xrgb, 0x00ff00);
        defer paper.deinit();
        try t.present(&a, s, &paper);
        try w.show(&a, &d, &black);
        try expectRest(&d);
        try testing.expectEqual(@as(u32, 0xff00ff00), d.at(200, 150));
        try p.wl_subsurface.destroy(&a.conn, part);
        try p.wl_surface.destroy(&a.conn, s);
        try p.xdg_toplevel.destroy(&a.conn, w.toplevel);
        try a.conn.flush();
    }
    d.turn();
    _ = wait(&d, 14);
    try testing.expectEqual(@as(usize, 1), d.server.scene.ghosts.items.len);
    try testing.expect(green(&d, 200, 150) > 100);
    try expectRest(&d);

    // One that just ends, without a word: once is enough.
    var k: Person = undefined;
    try k.init(&d, 50, 50, 200, 200, 0x00ff00);
    try expectRest(&d);
    k.deinit();
    d.turn();
    _ = wait(&d, 14);
    try testing.expectEqual(@as(usize, 1), d.server.scene.ghosts.items.len);
    try expectRest(&d);
}

test "a window goes to its new place in steps, and the old picture fades into the new" {
    const card = try Shop.card();
    var d = try lively(1000, 600, 120, card);
    defer d.deinit();
    var k: Person = undefined;
    try k.init(&d, 300, 200, 300, 200, 0x00ff00);
    defer k.deinit();
    try expectRest(&d);
    press(&d, &.{ key.meta, key.f });
    // Until the app has drawn it large, all stays.
    try k.app.sync(&d);
    _ = wait(&d, 30);
    try testing.expectEqual(@as(u32, 0xff00ff00), d.at(300, 300));
    try testing.expect(green(&d, 296, 300) < 120);
    try k.win.ack(&k.app);
    k.paper.deinit();
    k.paper = try .init(&k.app, 1000, 600, t.xrgb, 0x00ff00);
    try k.win.show(&k.app, &d, &k.paper);
    var least: u32 = 255;
    var last: usize = 300;
    while (d.server.scene.moving) {
        _ = wait(&d, 7);
        least = @min(least, green(&d, 450, 300));
        var x: usize = 0;
        while (green(&d, x, 300) < 200 and x < 450) x += 1;
        // It never goes back.
        try testing.expect(x <= last);
        last = x;
    }
    try testing.expect(least > 120);
    try testing.expectEqual(@as(usize, 0), last);
    try expectRest(&d);
    try d.checkCard(2);

    press(&d, &.{ key.meta, key.f });
    try follow(&k, &d);
    try testing.expect(d.server.scene.moving);
    try expectRest(&d);

    // In the hand nothing lags behind.
    wt.hold(&d, key.meta);
    go(&d, 450, 300);
    wt.down(&d, left);
    go(&d, 500, 320);
    d.turn();
    try testing.expectEqual(@as(u32, 0xff00ff00), d.at(362, 232));
    try testing.expect(green(&d, 345, 230) < 150);
    // Escape sends it back, softly.
    press(&d, &.{key.esc});
    d.turn();
    _ = wait(&d, 7);
    try testing.expect(d.server.scene.moving);
    wt.up(&d, left);
    wt.let(&d, key.meta);
    try expectRest(&d);
    try testing.expectEqual(Rect.of(300, 200, 300, 200), windowOf(&k).place());

    // An app that never draws the new size: what was kept for it goes after a while.
    press(&d, &.{ key.meta, key.f });
    try k.app.sync(&d);
    _ = wait(&d, 500);
    try testing.expectEqual(@as(usize, 1), card.shots);
    try expectRest(&d);
}

test "minimizing, the bare desktop and back" {
    const card = try Shop.card();
    var d = try lively(600, 400, 120, card);
    defer d.deinit();
    var one: Person = undefined;
    try one.init(&d, 50, 50, 200, 200, 0x00ff00);
    defer one.deinit();
    var two: Person = undefined;
    try two.init(&d, 300, 50, 200, 200, 0x00ff00);
    defer two.deinit();
    try expectRest(&d);
    d.server.minimize(windowOf(&two));
    _ = wait(&d, 30);
    try testing.expectEqual(@as(usize, 1), d.server.scene.ghosts.items.len);
    try testing.expect(green(&d, 400, 150) > 100);
    // Back before it is gone.
    d.server.raise(windowOf(&two));
    try expectRest(&d);
    try testing.expectEqual(@as(u32, 0xff00ff00), d.at(312, 62));
    press(&d, &.{ key.meta, key.d });
    _ = wait(&d, 30);
    try testing.expectEqual(@as(usize, 2), d.server.scene.ghosts.items.len);
    try expectRest(&d);
    try testing.expect(green(&d, 100, 100) < 150);
    press(&d, &.{ key.meta, key.d });
    try expectRest(&d);
    try testing.expectEqual(@as(u32, 0xff00ff00), d.at(100, 100));
    try d.checkCard(2);
    // One that fades on this workspace isn't seen on another.
    d.server.goTo(1);
    try expectRest(&d);
    const bare = d.at(400, 150);
    d.server.goTo(0);
    try expectRest(&d);
    try testing.expect(d.at(400, 150) != bare);
    d.server.minimize(windowOf(&two));
    d.server.goTo(1);
    _ = wait(&d, 14);
    try testing.expectEqual(@as(usize, 1), d.server.scene.ghosts.items.len);
    try testing.expectEqual(bare, d.at(400, 150));
}

test "many windows at once: some fade, and the card isn't filled with them" {
    const card = try Shop.card();
    var d = try lively(400, 300, 120, card);
    defer d.deinit();
    var a: App = try .init(&d);
    defer a.deinit();
    var paper: Paper = try .init(&a, 40, 40, t.xrgb, 0x00ff00);
    defer paper.deinit();
    for (0..20) |_| {
        const w: Win = try .init(&a, &d);
        try w.show(&a, &d, &paper);
    }
    try expectRest(&d);
    press(&d, &.{ key.meta, key.d });
    try testing.expectEqual(@as(usize, 12), d.server.scene.ghosts.items.len);
    try expectRest(&d);
}

test "the place a window will snap to is shown under it" {
    for ([_]bool{ true, false }) |moves| {
        const card: ?*Card = if (moves) try Shop.card() else null;
        var d = try lively(1000, 600, 120, card);
        defer d.deinit();
        d.server.scene.with_wall = false;
        d.server.scene.style.motion.on = moves;
        var k: Person = undefined;
        try k.init(&d, 300, 200, 300, 200, 0x00ff00);
        defer k.deinit();
        _ = wait(&d, 1000);
        wt.hold(&d, key.meta);
        go(&d, 310, 210);
        wt.down(&d, left);
        go(&d, 5, 300);
        d.turn();
        // It opens where it belongs, and doesn't fly in from somewhere.
        _ = wait(&d, 7);
        try testing.expect(d.server.scene.zone.at(d.now)[2] > 440);
        _ = wait(&d, 1000);
        // The left half, a little brighter than the desktop, with a bright edge. The window is above.
        const inside = d.at(480, 500);
        try testing.expect(inside != t.background and inside & 0xff > 0x20 and inside & 0xff < 0x60);
        try testing.expect(d.at(250, 594 - 1) & 0xff > 0x90);
        try testing.expectEqual(@as(u32, t.background), d.at(600, 500));
        try testing.expectEqual(@as(u32, 0xff00ff00), d.at(100, 400));
        go(&d, 500, 300);
        d.turn();
        _ = wait(&d, 1000);
        try testing.expectEqual(@as(u32, t.background), d.at(470, 590));
        wt.up(&d, left);
        wt.let(&d, key.meta);
        try expectRest(&d);
    }
}

test "the window in use has a line in the cool colour, and it goes over from one to the next" {
    for ([_]bool{ true, false }) |with_card| {
        const card: ?*Card = if (with_card) try Shop.card() else null;
        var d = try lively(1000, 600, 120, card);
        defer d.deinit();
        d.server.scene.with_wall = false;
        var a: Person = undefined;
        try a.init(&d, 100, 100, 200, 200, 0x00ff00);
        defer a.deinit();
        var b: Person = undefined;
        try b.init(&d, 500, 100, 200, 200, 0x00ff00);
        defer b.deinit();
        try expectRest(&d);
        const blue = struct {
            fn at(desk: *Desk, x: usize, y: usize) i32 {
                const c = desk.at(x, y);
                return @as(i32, @intCast(c & 0xff)) - @as(i32, @intCast(c >> 16 & 0xff));
            }
        }.at;
        // All around it, just outside, and one pixel wide.
        for ([_][2]usize{ .{ 499, 200 }, .{ 700, 200 }, .{ 600, 99 }, .{ 600, 300 } }) |at| try testing.expect(blue(&d, at[0], at[1]) > 40);
        try testing.expect(blue(&d, 498, 200) < 20 and blue(&d, 99, 200) < 20);
        try testing.expectEqual(@as(u32, 0xff00ff00), d.at(500, 200));
        // The other one has a fine line too: a little brighter than what is around it.
        try testing.expect(green(&d, 99, 200) > green(&d, 96, 200));
        const strong = blue(&d, 499, 200);
        d.server.use(windowOf(&a));
        _ = wait(&d, 42);
        try testing.expect(blue(&d, 499, 200) < strong and blue(&d, 499, 200) > 14 and blue(&d, 99, 200) > 14);
        try expectRest(&d);
        try testing.expect(blue(&d, 99, 200) == strong and blue(&d, 499, 200) < 20);
    }
}

test "a half has its line only where the next one begins, and nothing of the app is seen beside it" {
    for ([_]bool{ true, false }) |with_card| {
        const card: ?*Card = if (with_card) try Shop.card() else null;
        var d = try lively(1000, 600, 120, card);
        defer d.deinit();
        d.server.scene.with_wall = false;
        var k: Person = undefined;
        try k.init(&d, 100, 100, 300, 200, 0x00ff00);
        defer k.deinit();
        wt.press(&d, &.{ key.meta, key.left });
        // The app draws a line around its page: 502 by 602, of which 500 by 600 count.
        try k.app.sync(&d);
        try k.win.ack(&k.app);
        k.paper.deinit();
        k.paper = try .init(&k.app, 502, 602, t.xrgb, 0x00ff00);
        try p.xdg_surface.set_window_geometry(&k.app.conn, k.win.xdg, 1, 1, 500, 600);
        try k.win.show(&k.app, &d, &k.paper);
        try expectRest(&d);
        try wt.expectPlace(&k, 0, 0, 500, 600);
        try testing.expectEqual(@as(u32, t.background), d.at(500, 300));
        try testing.expect(d.at(499, 300) & 0xff > 0x60 and d.at(498, 300) == 0xff00ff00);
        for ([_][2]usize{ .{ 0, 300 }, .{ 250, 0 }, .{ 250, 599 }, .{ 0, 599 } }) |at| try testing.expectEqual(@as(u32, 0xff00ff00), d.at(at[0], at[1]));
        // A quarter has two lines, and they meet.
        wt.press(&d, &.{ key.meta, key.up });
        try wt.follow(&k, &d);
        try p.xdg_surface.set_window_geometry(&k.app.conn, k.win.xdg, 0, 0, 500, 300);
        try k.win.show(&k.app, &d, &k.paper);
        try expectRest(&d);
        const line = d.at(499, 100);
        try testing.expect(line & 0xff > 0x60);
        for ([_][2]usize{ .{ 499, 299 }, .{ 200, 299 }, .{ 0, 299 } }) |at| try testing.expectEqual(line, d.at(at[0], at[1]));
        try testing.expectEqual(@as(u32, 0xff00ff00), d.at(498, 298));
    }
}

test "the windows to choose from appear after a moment, and can be clicked" {
    for ([_]bool{ true, false }) |with_card| {
        const card: ?*Card = if (with_card) try Shop.card() else null;
        var d = try lively(1000, 600, 120, card);
        defer d.deinit();
        var all: [3]Person = undefined;
        for (&all, 0..) |*k, i| try k.init(&d, 50 + 60 * @as(i32, @intCast(i)), 40, 300, 200, 0x00ff00);
        defer for (&all) |*k| k.deinit();
        try expectRest(&d);
        const s = &d.server.scene;
        // Quickly to the last one: nothing is shown.
        press(&d, &.{ key.alt, key.tab });
        _ = wait(&d, 7);
        try testing.expect(s.chooser == null and d.server.in_use == windowOf(&all[1]));
        wt.hold(&d, key.alt);
        press(&d, &.{key.tab});
        _ = wait(&d, 70);
        try testing.expect(s.chooser == null);
        _ = wait(&d, 40);
        try testing.expect(s.chooser != null);
        try testing.expectEqual(@as(usize, if (with_card) 3 else 0), s.faces.items.len);
        _ = wait(&d, 1000);
        try testing.expectEqual(@as(usize, 0), wait(&d, 100));
        // The pictures are the windows'.
        const face = s.cards.picture(2).moved(s.cards.panel.x0, s.cards.panel.y0);
        const x: usize = @intCast(face.x0 + @divFloor(face.width(), 2));
        const y: usize = @intCast(face.y0 + @divFloor(face.height(), 2));
        try testing.expectEqual(@as(u32, 0xff00ff00), d.at(x, y));
        // All of the window and nothing of its shadow.
        try testing.expectEqual(@as(u32, 0xff00ff00), d.at(@intCast(face.x0 + 4), y));
        // Its corners are round.
        try testing.expect(d.at(@intCast(face.x0), @intCast(face.y0)) != 0xff00ff00);
        // A new title is seen at once, and the same one again is no news.
        {
            const k = &all[0];
            for ([_]usize{ 1, 0 }) |pictures| {
                try p.xdg_toplevel.set_title(&k.app.conn, k.win.toplevel, "Another name");
                try k.app.conn.flush();
                _ = k.app.client.work();
                try testing.expectEqual(pictures, wait(&d, 100));
            }
        }
        // Whoever draws anew is seen anew.
        {
            const third = d.server.focus.walking.?.windows[2];
            const k = for (&all) |*k| {
                if (windowOf(k) == third) break k;
            } else unreachable;
            k.paper.fill(.of(0, 0, 300, 200), 0x00ffff);
            try k.win.show(&k.app, &d, &k.paper);
            _ = wait(&d, 14);
            try testing.expectEqual(@as(u32, 0xff00ffff), d.at(x, y));
        }
        // It is there twice now, large and small. Where it was is drawn anew when it goes elsewhere.
        for (&all) |*k| windowOf(k).y += 250;
        d.server.changed();
        _ = wait(&d, 1000);
        try d.checkRedraw();
        const want = d.server.focus.walking.?.windows[2];
        // The mouse chooses where it goes, with a hand for a pointer, and the keys go on from there.
        const walk = &d.server.focus.walking.?;
        const first = s.cards.at[0].moved(s.cards.panel.x0, s.cards.panel.y0);
        go(&d, @floatFromInt(first.x0 + 20), @floatFromInt(first.y0 + 20));
        try testing.expect(walk.at == 0 and d.server.focus.cursor.kind == .hand);
        press(&d, &.{key.tab});
        try testing.expectEqual(@as(usize, 1), walk.at);
        // A hand that only lies on it changes nothing, one that moves it does.
        go(&d, @floatFromInt(first.x0 + 21), @floatFromInt(first.y0 + 20));
        try testing.expectEqual(@as(usize, 1), walk.at);
        go(&d, @floatFromInt(first.x0 + 30), @floatFromInt(first.y0 + 20));
        try testing.expectEqual(@as(usize, 0), walk.at);
        go(&d, 2, 2);
        try testing.expect(walk.at == 0 and d.server.focus.cursor.kind == .arrow);
        go(&d, @floatFromInt(x), @floatFromInt(y));
        try testing.expectEqual(@as(usize, 2), walk.at);
        wt.down(&d, left);
        wt.up(&d, left);
        try testing.expect(d.server.in_use == want and d.server.focus.walking == null);
        wt.let(&d, key.alt);
        try expectRest(&d);
        try testing.expectEqual(@as(usize, 0), s.faces.items.len);
    }
}

test "each window to choose from has the icon of its app on it, and the card under the chosen one has a breath of the accent" {
    for ([_]bool{ true, false }) |with_card| for ([_]u32{ 120, 180 }) |scale| {
        const card: ?*Card = if (with_card) try Shop.card() else null;
        var d = try lively(1200, 700, scale, card);
        defer d.deinit();
        const s = &d.server.scene;
        s.style.motion.on = false;
        s.style.night.cool = 0x0000ff;
        s.style.night.hot = 0xff0000;
        var all: [3]Person = undefined;
        for (&all, [_][:0]const u8{ "files", "notes", "files" }) |*k, app| {
            try k.init(&d, 20, 60, 300, 200, 0x00ff00);
            try p.xdg_toplevel.set_app_id(&k.app.conn, k.win.toplevel, app);
            try k.app.sync(&d);
        }
        defer for (&all) |*k| k.deinit();
        var blue_icon: [96 * 96]u32 = @splat(0xff0000ff);
        const fd: zui.os.sys.fd_t = @intCast(try zui.os.sys.check(std.os.linux.memfd_create("icon", 0)));
        defer zui.os.sys.close(fd);
        _ = try zui.os.sys.check(std.os.linux.write(fd, @ptrCast(&blue_icon), @sizeOf(@TypeOf(blue_icon))));
        try s.icons.put("files", 96, fd);
        try expectRest(&d);
        wt.hold(&d, key.alt);
        press(&d, &.{key.tab});
        _ = wait(&d, 1000);
        const per = @as(f32, @floatFromInt(scale)) / 120;
        const px = struct {
            fn px(at: i32, by: f32) usize {
                return @intFromFloat(@round(@as(f32, @floatFromInt(at)) * by));
            }
        }.px;
        var icons: usize = 0;
        for (d.server.focus.walking.?.windows[0..3], 0..) |w, i| {
            const face = s.cards.picture(i).moved(s.cards.panel.x0, s.cards.panel.y0);
            const middle = px(@divFloor(face.x0 + face.x1, 2), per);
            const theirs = std.mem.eql(u8, w.app_id, "files");
            icons += @intFromBool(theirs);
            // Above the edge of the picture and below it.
            try testing.expectEqual(@as(u32, if (theirs) 0xff0000ff else 0xff00ff00), d.at(middle, px(face.y1 - 8, per)));
            try testing.expectEqual(theirs, d.at(middle, px(face.y1 + 8, per)) == 0xff0000ff);
            // It ends before the name.
            try testing.expect(d.at(middle, px(s.cards.named(i).moved(s.cards.panel.x0, s.cards.panel.y0).y0, per) - 1) != 0xff0000ff);
        }
        try testing.expectEqual(@as(usize, 2), icons);
        // The card has both colours of the accent, one at each end, and little of them.
        const at = d.server.focus.walking.?.at;
        const on = s.cards.at[at].moved(s.cards.panel.x0, s.cards.panel.y0);
        const off = s.cards.at[(at + 1) % 3].moved(s.cards.panel.x0, s.cards.panel.y0);
        const bare = d.at(px(off.x0 + 4, per), px(off.y0 + 60, per));
        const ends = [2]u32{ d.at(px(on.x0 + 4, per), px(on.y0 + 60, per)), d.at(px(on.x1 - 4, per), px(on.y0 + 60, per)) };
        for (ends, [_]u5{ 0, 2 }) |end, its| for ([_]u5{ 0, 2 }) |which| {
            const more = level(end, which) - level(bare, which);
            try testing.expect(if (which == its) more >= 7 and more <= 20 else more < 5);
        };
        try d.checkRedraw();
        press(&d, &.{key.tab});
        _ = wait(&d, 1000);
        try d.checkRedraw();
        wt.let(&d, key.alt);
        try expectRest(&d);
        for (s.icons.all.items) |*i| try testing.expect(i.plate == null);
    };
}

fn level(color: u32, which: u5) i32 {
    return @intCast(color >> (8 * which) & 0xff);
}

test "side by side: the windows go to their places and come back, and the one that is taken lies above" {
    const card = try Shop.card();
    for ([_]u32{ 120, 180 }) |scale| {
        var d = try lively(1400 * scale / 120, 900 * scale / 120, scale, card);
        defer d.deinit();
        const v = &d.server;
        const s = &v.scene;
        // Three that lie over each other. The last one is above.
        var all: [3]Person = undefined;
        for (&all, [_]u32{ 0xff0000, 0x00ff00, 0x0000ff }, 0..) |*k, color, i| try k.init(&d, 200 + 60 * @as(i32, @intCast(i)), 150 + 40 * @as(i32, @intCast(i)), 700, 500, color);
        defer for (&all) |*k| k.deinit();
        try expectRest(&d);
        const before = try d.copy();
        defer testing.allocator.free(before);
        const q = &s.spread;
        press(&d, &.{ key.meta, 17 });
        d.turn();
        // At first each is where it was.
        const red = windowOf(&all[0]);
        const was = scene_mod.floats(red.place());
        const from = q.of(red).?.place.at(s.now);
        for (was, from) |a, b| try testing.expect(@abs(a - b) < 120);
        // On the way it goes one way only, and never jumps.
        var last = from;
        const to = q.of(red).?.slot.?.at;
        for (0..40) |_| {
            _ = wait(&d, 16);
            const at = q.of(red).?.place.at(s.now);
            for (at, last, to, was) |now, old, end, start| {
                try testing.expect(@abs(now - end) <= @abs(old - end) + 0.5);
                try testing.expect(@abs(now - old) < @max(40, @abs(end - start) / 2));
            }
            last = at;
        }
        try expectRest(&d);
        const per = @as(f32, @floatFromInt(scale)) / 120;
        for (&all, [_]u32{ 0xffff0000, 0xff00ff00, 0xff0000ff }) |*k, color| {
            const a = q.of(windowOf(k)).?.slot.?.at;
            // Seen whole, in its own colour, from one side to the other.
            for ([_]f32{ 0.06, 0.5, 0.94 }) |part| try testing.expectEqual(color, d.at(@intFromFloat((a[0] + a[2] * part) * per), @intFromFloat((a[1] + a[3] * 0.4) * per)));
        }
        try d.checkRedraw();
        // The red one is taken: it comes back to its old place, above the others.
        const a = q.of(red).?.slot.?.at;
        go(&d, (a[0] + a[2] / 2) * per, (a[1] + a[3] / 2) * per);
        @import("input_tests.zig").click(&d);
        try testing.expect(v.in_use == red);
        try expectRest(&d);
        try testing.expectEqual(@as(usize, 0), q.count);
        try testing.expectEqual(@as(u32, 0xffff0000), d.at(@intFromFloat(600 * per), @intFromFloat(450 * per)));
        try d.checkRedraw();
        // Given up, all is as it was.
        v.raise(windowOf(&all[1]));
        v.raise(windowOf(&all[2]));
        go(&d, 3, 3);
        try expectRest(&d);
        press(&d, &.{ key.meta, 17 });
        _ = wait(&d, 60);
        press(&d, &.{key.esc});
        try expectRest(&d);
        const after = try d.copy();
        defer testing.allocator.free(after);
        try testing.expectEqualSlices(u32, before, after);
        try testing.expectEqual(@as(usize, 0), s.faces.items.len);
    }
}

test "side by side: windows on the same spot keep their places, whichever came to the front since" {
    var d: Desk = try .init(testing.allocator, 1400, 900, 120);
    defer d.deinit();
    const v = &d.server;
    var all: [5]Person = undefined;
    for (&all, 0..) |*k, i| try k.init(&d, 300, 200, 400 + 60 * @as(i32, @intCast(i)), 380, 0x00ff00);
    defer for (&all) |*k| k.deinit();
    var first: [5][4]f32 = undefined;
    for (0..all.len) |round| {
        press(&d, &.{ key.meta, 17 });
        d.turn();
        for (&all, &first) |*k, *at| {
            const now = v.scene.spread.of(windowOf(k)).?.slot.?.at;
            if (round == 0) at.* = now else try testing.expectEqual(at.*, now);
        }
        press(&d, &.{key.esc});
        d.turn();
        v.raise(windowOf(&all[(round * 2) % all.len]));
    }
}

test "side by side: a window is closed by the button on its corner, and one that comes up ends it" {
    const card = try Shop.card();
    var d = try lively(1400, 900, 120, card);
    defer d.deinit();
    const v = &d.server;
    const q = &v.scene.spread;
    var all: [3]Person = undefined;
    for (&all, 0..) |*k, i| try k.init(&d, 50 + 400 * @as(i32, @intCast(i)), 100, 380, 300, 0x00ff00);
    defer for (all[0..2]) |*k| k.deinit();
    v.minimize(windowOf(&all[0]));
    try expectRest(&d);
    press(&d, &.{ key.meta, 17 });
    try expectRest(&d);
    // One that was out of the way is there too, and seen.
    try testing.expectEqual(@as(f32, 1), q.of(windowOf(&all[0])).?.seen.value(v.scene.now));
    const w = windowOf(&all[2]);
    try testing.expect(v.focus.choosing().?.windows[v.focus.choosing().?.at] == w);
    const a = q.of(w).?.slot.?.at;
    go(&d, a[0] + a[2], a[1]);
    @import("input_tests.zig").click(&d);
    try all[2].app.sync(&d);
    // Its app was asked, and the others wait.
    try testing.expectEqual(@as(u32, 1), all[2].app.closes);
    try testing.expect(v.focus.choosing() != null);
    all[2].deinit();
    d.turn();
    try testing.expectEqual(@as(usize, 2), v.focus.choosing().?.count);
    try expectRest(&d);
    // The two left have the room now.
    for (all[0..2]) |*k| try testing.expect(q.of(windowOf(k)).?.place.at(v.scene.now)[2] >= 379);
    try d.checkRedraw();
    var new: Person = undefined;
    try new.init(&d, 300, 300, 200, 200, 0xff0000);
    defer new.deinit();
    try testing.expect(v.focus.choosing() == null);
    try expectRest(&d);
    try testing.expectEqual(@as(u32, 0xffff0000), d.at(400, 400));
    // The one that was out of the way is so again.
    try testing.expect(!v.visible(windowOf(&all[0])) and q.count == 0);
    try d.checkRedraw();
}

test "side by side: with many windows each picture is the one of its window, from the first moment on" {
    // The list for a picture points at them. They lay in a list that grew while it was made, and moved: with enough
    // windows open this ended the whole session.
    const card = try Shop.card();
    var d = try lively(1400, 900, 120, card);
    defer d.deinit();
    const s = &d.server.scene;
    var all: [14]Person = undefined;
    for (&all, 0..) |*k, i| try k.init(&d, 20 + 60 * @as(i32, @intCast(i)), 60, 300, 200, 0x00ff00);
    defer for (&all) |*k| k.deinit();
    try expectRest(&d);
    press(&d, &.{ key.meta, 17 });
    d.server.scene.now = d.now;
    var list: paint.List = .{ .gpa = testing.allocator, .scale = 120 };
    defer list.items.deinit(testing.allocator);
    try s.collect(&d.server, &list);
    var seen: usize = 0;
    for (list.items.items) |e| if (e.from == .shot) {
        if (s.spread.row.wall) |*w| if (e.from.shot == w) continue;
        seen += 1;
        for (s.faces.items) |f| {
            if (e.from.shot == &f.shot) break;
        } else return error.Elsewhere;
    };
    try testing.expect(seen >= all.len);
    try testing.expectEqual(all.len, s.faces.items.len);
    try expectRest(&d);
    try d.checkRedraw();
    press(&d, &.{key.esc});
    try expectRest(&d);
}

test "side by side: the line that is around a window gets wider at the one it would be, right at its edge, and doesn't run" {
    const card = try Shop.card();
    for ([_]u32{ 108, 120, 180 }) |scale| {
        var d = try lively(1400 * scale / 120, 900 * scale / 120, scale, card);
        defer d.deinit();
        const v = &d.server;
        v.scene.with_wall = false;
        var all: [2]Person = undefined;
        for (&all, 0..) |*k, i| try k.init(&d, 40 + 650 * @as(i32, @intCast(i)), 200, 600, 400, 0x00ff00);
        defer for (&all) |*k| k.deinit();
        press(&d, &.{ key.meta, 17 });
        try expectRest(&d);
        const q = &v.scene.spread;
        const per = @as(f32, @floatFromInt(scale)) / 120;
        const strong = struct {
            fn at(desk: *Desk, x: usize, y: usize) bool {
                const c = desk.at(x, y);
                return (c & 0xff) > (c >> 16 & 0xff) + 60 and (c & 0xff) > 90;
            }
            /// So many pixels of the line there are to the left of a window, from its edge on.
            fn wide(desk: *Desk, k: *const Person, how: f32) usize {
                const a = desk.server.scene.spread.of(windowOf(k)).?.place.at(desk.server.scene.now);
                const x: usize = @intFromFloat(@round(a[0] * how));
                const y: usize = @intFromFloat((a[1] + a[3] / 2) * how);
                for (1..20) |n| if (!at(desk, x - n, y)) return n - 1;
                return 20;
            }
        };
        try testing.expect(strong.wide(&d, &all[1], per) >= @as(usize, @intFromFloat(@floor(3 * per))));
        try testing.expect(strong.wide(&d, &all[1], per) <= @as(usize, @intFromFloat(@ceil(3 * per))));
        try testing.expectEqual(0, strong.wide(&d, &all[0], per));
        // To the other one: it gets narrow here as it gets wide there, and is nowhere between them.
        press(&d, &.{key.left});
        _ = wait(&d, 60);
        const a = q.of(windowOf(&all[0])).?.place.at(v.scene.now);
        const b = q.of(windowOf(&all[1])).?.place.at(v.scene.now);
        const from: usize = @intFromFloat(@round((a[0] + a[2] + 6) * per));
        const to: usize = @intFromFloat(@round((b[0] - 6) * per));
        for (from..to) |x| try testing.expect(!strong.at(&d, x, @intFromFloat((a[1] + a[3] / 2) * per)));
        try expectRest(&d);
        try testing.expect(strong.wide(&d, &all[0], per) >= 2);
        try testing.expectEqual(0, strong.wide(&d, &all[1], per));
        try d.checkRedraw();
        press(&d, &.{key.esc});
        try expectRest(&d);
    }
}

test "side by side: the workspaces are above, a click goes to one, and a window is carried to another" {
    for ([_]bool{ true, false }) |with_card| {
        const card: ?*Card = if (with_card) try Shop.card() else null;
        var d = try lively(1400, 900, 120, card);
        defer d.deinit();
        const v = &d.server;
        const q = &v.scene.spread;
        v.setDesks(3);
        var all: [3]Person = undefined;
        for (&all, [_]u32{ 0xff0000, 0x00ff00, 0x0000ff }, 0..) |*k, color, i| try k.init(&d, 100 + 300 * @as(i32, @intCast(i)), 200, 600, 400, color);
        defer for (&all) |*k| k.deinit();
        const red = windowOf(&all[0]);
        const green_ = windowOf(&all[1]);
        v.sendTo(windowOf(&all[2]), 1);
        press(&d, &.{ key.meta, 17 });
        try expectRest(&d);
        const middle = struct {
            fn of(a: [4]f32) [2]f32 {
                return .{ a[0] + a[2] / 2, a[1] + a[3] / 2 };
            }
        }.of;
        // No window lies over them, and each shows what is on it.
        for (q.all[0..q.count]) |*one| if (one.slot) |slot| try testing.expect(slot.at[1] >= Row.at(v, 0)[1] + Row.at(v, 0)[3]);
        const second = Row.at(v, 1);
        const fit = second[2] / 1400;
        try testing.expectEqual(@as(u32, 0xff0000ff), d.at(@intFromFloat(second[0] + (700 + 300) * fit), @intFromFloat(second[1] + (200 + 200) * fit)));
        try d.checkRedraw();
        // A click: that one is shown, with its windows side by side.
        go(&d, middle(second)[0], middle(second)[1]);
        try testing.expect(v.focus.cursor.kind == .hand);
        @import("input_tests.zig").click(&d);
        try testing.expect(v.desk == 1 and v.focus.choosing().?.count == 1);
        try expectRest(&d);
        try d.checkRedraw();
        // A key does the same, also to one without any window, and back.
        press(&d, &.{ key.meta, key.ctrl, key.right });
        try testing.expect(v.desk == 2 and v.focus.choosing().?.count == 0);
        press(&d, &.{key.enter});
        try testing.expect(v.desk == 2 and v.focus.walking == null);
        try expectRest(&d);
        press(&d, &.{ key.meta, 17 });
        try testing.expect(v.focus.walking != null);
        const first = Row.at(v, 0);
        go(&d, middle(first)[0], middle(first)[1]);
        @import("input_tests.zig").click(&d);
        try testing.expect(v.desk == 0 and v.focus.choosing().?.count == 2);
        try expectRest(&d);
        // The red one is taken by the hand and let go on the third.
        const a = middle(q.of(red).?.slot.?.at);
        go(&d, a[0], a[1]);
        wt.down(&d, left);
        go(&d, a[0] + 40, a[1] - 40);
        _ = wait(&d, 500);
        try testing.expect(q.of(red).?.place.at(v.scene.now)[2] < 300);
        const third = middle(Row.at(v, 2));
        go(&d, third[0], third[1]);
        _ = wait(&d, 300);
        try d.checkRedraw();
        wt.up(&d, left);
        try testing.expect(red.desk == 2 and green_.desk == 0 and v.desk == 0);
        try testing.expect(v.focus.choosing().?.count == 1);
        try expectRest(&d);
        // Let go elsewhere it goes back to its place, and isn't taken.
        const b = middle(q.of(green_).?.slot.?.at);
        go(&d, b[0], b[1]);
        wt.down(&d, left);
        go(&d, b[0] + 90, b[1] + 30);
        wt.up(&d, left);
        try testing.expect(v.focus.choosing() != null and green_.desk == 0);
        try expectRest(&d);
        try testing.expectEqual(q.of(green_).?.slot.?.at, q.of(green_).?.place.at(v.scene.now));
        // The one that is shown already: into it.
        go(&d, middle(first)[0], middle(first)[1]);
        @import("input_tests.zig").click(&d);
        try testing.expect(v.focus.walking == null and v.desk == 0);
        try expectRest(&d);
        try testing.expectEqual(0, v.scene.faces.items.len);
        try d.checkRedraw();
    }
}

test "two windows that touch, and one at the screen's edge, have no gap the desktop is seen through" {
    for ([_]u32{ 108, 120, 150, 180, 240 }) |scale| {
        var d = try lively(1000 * scale / 120, 600 * scale / 120, scale, null);
        defer d.deinit();
        const v = &d.server;
        v.scene.with_wall = false;
        var a: Person = undefined;
        try a.init(&d, 1, 100, 301, 200, 0x00ff00);
        defer a.deinit();
        var b: Person = undefined;
        try b.init(&d, 303, 100, 300, 200, 0x00ff00);
        defer b.deinit();
        try expectRest(&d);
        const y = 200 * scale / 120;
        // From the edge of the screen to the far side of the second one: its page, or the line, which is never the desktop.
        for (0..602 * scale / 120) |x| {
            const c = d.at(x, y);
            const on = c & 0xff00ff == 0 and c >> 8 & 0xff > 0xc0;
            const line = c == (0xff000000 | @as(u32, trim.Pen.edge(&v.scene.style, false))) or c == (0xff000000 | @as(u32, trim.Pen.edge(&v.scene.style, true)));
            if (!on and !line) std.debug.print("{d}% at {d}: {x}\n", .{ scale * 100 / 120, x, c });
            try testing.expect(on or line);
        }
    }
}

test "side by side: arrows go to the next one, from row to row, and around" {
    var d: Desk = try .init(testing.allocator, 1400, 900, 120);
    defer d.deinit();
    const v = &d.server;
    var all: [4]Person = undefined;
    // Two above, two below.
    for (&all, [_][2]i32{ .{ 20, 50 }, .{ 720, 50 }, .{ 20, 480 }, .{ 720, 480 } }) |*k, at| try k.init(&d, at[0], at[1], 650, 380, 0x00ff00);
    defer for (&all) |*k| k.deinit();
    press(&d, &.{ key.meta, 17 });
    d.turn();
    const q = &v.scene.spread;
    const w = [4]*Window{ windowOf(&all[0]), windowOf(&all[1]), windowOf(&all[2]), windowOf(&all[3]) };
    for ([_]struct { usize, @import("shortcuts.zig").Way, usize }{
        .{ 0, .right, 1 }, .{ 1, .right, 2 }, .{ 3, .right, 0 }, .{ 0, .left, 3 }, .{ 2, .left, 1 },
        .{ 0, .down, 2 },  .{ 1, .down, 3 },  .{ 3, .up, 1 },    .{ 0, .up, 0 },   .{ 2, .down, 2 },
    }) |step| try testing.expect(q.beside(w[step[0]], step[1]) == w[step[2]]);
    press(&d, &.{key.esc});
    d.turn();
}

test "the small pictures to choose from are sharp, and none is larger than its window" {
    const card = try Shop.card();
    var d = try lively(1600, 900, 120, card);
    defer d.deinit();
    d.server.scene.style.motion.on = false;
    var large: Person = undefined;
    try large.init(&d, 50, 60, 600, 500, 0x000000);
    defer large.deinit();
    // Stripes of 5, black and white: on the small picture two pixels each.
    for (0..60) |i| large.paper.fill(.of(@intCast(10 * i), 0, 5, 500), 0xffffff);
    try large.win.show(&large.app, &d, &large.paper);
    var tiny: Person = undefined;
    try tiny.init(&d, 700, 60, 120, 80, 0x00ff00);
    defer tiny.deinit();
    try expectRest(&d);
    wt.hold(&d, key.alt);
    press(&d, &.{key.tab});
    _ = wait(&d, 1000);
    const s = &d.server.scene;
    for (d.server.focus.walking.?.windows[0..2], 0..) |w, i| {
        const box = s.cards.picture(i).moved(s.cards.panel.x0, s.cards.panel.y0);
        const y: usize = @intCast(@divFloor(box.y0 + box.y1, 2));
        var own: usize = 0;
        var between: usize = 0;
        var x: usize = @intCast(box.x0 + 2);
        while (x < box.x1 - 2) : (x += 1) {
            const c = d.at(x, y);
            if (c == 0xff00ff00) own += 1;
            const part = c & 0xff;
            if (part > 0x18 and part < 0xe8) between += 1;
        }
        if (w == windowOf(&tiny)) {
            try testing.expect(own >= 118 and own <= 120);
            continue;
        }
        try testing.expect(between < 24);
    }
    wt.let(&d, key.alt);
}

test "a window that ends while it could be chosen" {
    const card = try Shop.card();
    var d = try lively(1000, 600, 120, card);
    defer d.deinit();
    var all: [3]Person = undefined;
    for (&all, 0..) |*k, i| try k.init(&d, 50 + 60 * @as(i32, @intCast(i)), 40, 300, 200, 0x00ff00);
    defer for (all[0..2]) |*k| k.deinit();
    try expectRest(&d);
    wt.hold(&d, key.alt);
    press(&d, &.{key.tab});
    _ = wait(&d, 200);
    try testing.expectEqual(@as(usize, 3), d.server.scene.faces.items.len);
    all[2].deinit();
    d.turn();
    try testing.expectEqual(@as(usize, 2), d.server.scene.faces.items.len);
    try testing.expectEqual(@as(usize, 2), d.server.focus.walking.?.count);
    _ = wait(&d, 1000);
    // Another size needs another small picture, and the old one goes.
    all[0].paper.deinit();
    all[0].paper = try .init(&all[0].app, 200, 200, t.xrgb, 0x00ff00);
    try all[0].win.show(&all[0].app, &d, &all[0].paper);
    _ = wait(&d, 1000);
    try testing.expectEqual(@as(usize, 2), card.shots);
    // The panel has a place less.
    try testing.expectEqual(@as(usize, 2), d.server.scene.cards.count);
    wt.let(&d, key.alt);
    try expectRest(&d);
}

test "a card that crashes while things move" {
    const card = try Shop.card();
    var d = try lively(600, 400, 120, card);
    defer d.deinit();
    var one: Person = undefined;
    try one.init(&d, 50, 50, 200, 200, 0x00ff00);
    defer one.deinit();
    try expectRest(&d);
    press(&d, &.{ key.meta, key.f });
    try follow(&one, &d);
    var two: Person = undefined;
    try two.init(&d, 300, 50, 200, 200, 0x00ff00);
    defer two.deinit();
    d.server.minimize(windowOf(&two));
    _ = wait(&d, 14);
    try testing.expect(card.shots > 0);
    card.crash = true;
    d.server.changed();
    _ = wait(&d, 14);
    try testing.expect(!card.crash and d.server.failed == null);
    try expectRest(&d);
    // The desktop's pixels were let go once the card had them; they are painted again.
    try d.checkCard(2);
    try testing.expectEqual(@as(u32, 0xff00ff00), d.at(599, 399));
}

test "another design is put on at once, and all of it" {
    const card = try Shop.card();
    var d = try lively(600, 400, 150, card);
    defer d.deinit();
    var k: Person = undefined;
    try k.init(&d, 50, 50, 200, 200, 0x00ff00);
    defer k.deinit();
    try frame(&k, &d);
    try expectRest(&d);
    try d.checkCard(3);
    const corner = d.at(1, 1);
    const w = windowOf(&k);
    const before = w.place();
    const beside = d.at(55, 200);
    d.server.wear(&.{ .shadow = .{ .size = 40, .strength = 1 } });
    try expectRest(&d);
    try testing.expect(d.at(55, 200) != beside);
    d.server.choose(&.{ .mode = .light }, &.{ .bar = .{ .height = 50 } }, 0);
    try follow(&k, &d);
    try expectRest(&d);
    try testing.expect(corner != d.at(1, 1) and d.at(1, 1) & 0xff > (corner & 0xff) + 0x40);
    try testing.expectEqual(before.height() + 14, w.place().height());
    try testing.expectEqual(0xff000000 | @as(u32, (Style.Day{}).bar), d.at(70, 70));
    try d.checkCard(3);
}

test "the words on a title bar have the size that was chosen" {
    var d: Desk = try .init(testing.allocator, 600, 400, 150);
    defer d.deinit();
    var k: Person = undefined;
    try k.init(&d, 50, 50, 300, 200, 0x00ff00);
    defer k.deinit();
    try frame(&k, &d);
    try p.xdg_toplevel.set_title(&k.app.conn, k.win.toplevel, "HHHH");
    try k.app.sync(&d);
    d.turn();
    const wide = struct {
        /// From the first to the last pixel of the title.
        fn wide(w: *Window) u32 {
            const pic = &w.dress.bar.?.picture;
            const row = pic.pixels[pic.width * (pic.height / 2) ..][0 .. pic.width * 2 / 3];
            var from: u32 = 0;
            while (from < row.len and row[from] == row[0]) from += 1;
            var to: u32 = @intCast(row.len);
            while (to > from and row[to - 1] == row[0]) to -= 1;
            return to - from;
        }
    }.wide;
    const w = windowOf(&k);
    const normal = wide(w);
    try testing.expect(normal > 30);
    for ([_]struct { @import("choices").Text, f32 }{ .{ .{ .size = .large }, 16.0 / 14.0 }, .{ .{ .size = .small }, 13.0 / 14.0 }, .{ .{}, 1 } }) |x| {
        d.server.choose(&.{ .text = x[0] }, &.{}, 0);
        d.turn();
        try testing.expectApproxEqAbs(@as(f32, @floatFromInt(normal)) * x[1], @as(f32, @floatFromInt(wide(w))), 2);
    }
    // The same again: nothing is drawn.
    const version = d.server.scene.version;
    d.server.choose(&.{}, &.{}, 0);
    try testing.expectEqual(version, d.server.scene.version);
}

test "pretend hands do what the script says, and then rest" {
    const act = @import("act.zig");
    const gpa = testing.allocator;
    var d: Desk = try .init(gpa, 400, 300, 120);
    defer d.deinit();
    var line: usize = 0;
    var s: act.Script = try .read(gpa, try gpa.dupe(u8, "0 move 10 10\n0.1 glide 110 210 0.2\n0.5 picture /x\n"), &line);
    defer s.deinit(gpa);
    const ms = std.time.ns_per_ms;
    try testing.expectEqual(null, s.work(&d.server, 0));
    try testing.expectEqual([2]f64{ 10, 10 }, d.server.pointerUnits());
    try testing.expectEqual(null, s.work(&d.server, 100 * ms));
    try testing.expectEqual(null, s.work(&d.server, 200 * ms));
    try testing.expectEqual([2]f64{ 60, 110 }, d.server.pointerUnits());
    try testing.expectEqual(@as(?u64, 207 * ms), s.due(200 * ms, 7 * ms));
    try testing.expectEqual(null, s.work(&d.server, 310 * ms));
    try testing.expectEqual([2]f64{ 110, 210 }, d.server.pointerUnits());
    // There: nothing to do until the next line.
    try testing.expectEqual(@as(?u64, 500 * ms), s.due(310 * ms, 7 * ms));
    try testing.expectEqualStrings("/x", s.work(&d.server, 500 * ms).?);
    try s.keep(gpa, &d.server, "/x");
    try testing.expectEqual(d.at(3, 3), s.shots.items[0].pixels[3 * 400 + 3]);
    try testing.expectEqual(null, s.due(500 * ms, 7 * ms));
}

test "whatever a person does, it ends at rest with the right picture" {
    const card = try Shop.card();
    try anything(card, @max(3, build_options.fuzz_rounds / 60));
}

fn anything(card: *Card, rounds: usize) !void {
    var random = std.Random.DefaultPrng.init(build_options.seed);
    const rnd = random.random();
    for (0..rounds) |round| {
        errdefer std.debug.print("round {d}\n", .{round});
        const scale = ([_]u32{ 120, 150, 180 })[rnd.uintLessThan(usize, 3)];
        var d = try lively(500, 360, scale, card);
        defer d.deinit();
        d.server.scene.with_wall = rnd.boolean();
        var people: [3]Person = undefined;
        for (&people, 0..) |*k, i| {
            try k.init(&d, @intCast(20 + 40 * i), @intCast(10 + 30 * i), rnd.intRangeAtMost(i32, 20, 300), rnd.intRangeAtMost(i32, 20, 200), rnd.int(u24));
            if (rnd.boolean()) try frame(k, &d);
        }
        defer for (&people) |*k| k.deinit();
        const keys = [_]u32{ key.meta, key.alt, key.shift, key.ctrl, key.tab, key.up, key.down, key.left, key.right, key.f, key.d, key.esc, key.backspace, key.page_down, key.one, key.three };
        for (0..150) |_| {
            switch (rnd.uintLessThan(u32, 12)) {
                0, 1, 2 => {
                    const k = keys[rnd.uintLessThan(usize, keys.len)];
                    if (rnd.uintLessThan(u32, 3) != 0) wt.hold(&d, k) else wt.let(&d, k);
                },
                3, 4, 5 => go(&d, rnd.float(f64) * 500, rnd.float(f64) * 360),
                6 => wt.down(&d, left),
                7 => wt.up(&d, left),
                8 => _ = wait(&d, rnd.intRangeAtMost(u64, 1, 300)),
                9 => switch (rnd.uintLessThan(u32, 20)) {
                    0, 1 => {
                        card.crash = true;
                        d.server.changed();
                    },
                    2, 3 => try d.reshape(.{
                        .width = rnd.intRangeAtMost(u32, 200, 600),
                        .height = rnd.intRangeAtMost(u32, 150, 400),
                        .scale = ([_]u32{ 120, 150, 180, 240 })[rnd.uintLessThan(usize, 4)],
                        .mhz = rnd.intRangeAtMost(u32, 30_000, 240_000),
                    }),
                    4, 5 => d.server.choose(&.{
                        .mode = if (rnd.boolean()) .light else .dark,
                        .accent = .green,
                        .open = if (rnd.boolean()) .smooth else .instant,
                        .motion = rnd.uintLessThan(u16, 300),
                        .snap = rnd.boolean(),
                        .wall = .{ .name = if (rnd.boolean()) "deep" else "plain" },
                    }, &.{}, 0),
                    else => {},
                },
                10 => {
                    const k = &people[rnd.uintLessThan(usize, 3)];
                    const w = windowOf(k);
                    switch (rnd.uintLessThan(u32, 6)) {
                        0 => if (w.shown) d.server.minimize(w),
                        1 => d.server.raise(w),
                        2 => if (w.shown) d.server.toggleMaximized(w),
                        3 => d.server.everywhere(w, rnd.boolean()),
                        4 => d.server.goTo(rnd.uintLessThan(u8, 3)),
                        else => if (w.shown) d.server.sendTo(w, rnd.uintLessThan(u8, 3)),
                    }
                },
                else => {
                    const k = &people[rnd.uintLessThan(usize, 3)];
                    try k.app.sync(&d);
                    // It may not have been asked for anything.
                    if (k.app.serial.contains(k.win.xdg)) follow(k, &d) catch |err| if (err != error.NoConfigure) return err;
                },
            }
            // Nobody is ended by hand here: the three are needed until the end.
            if (d.server.focus.killing) {
                wt.let(&d, key.esc);
                press(&d, &.{key.esc});
            }
            _ = d.server.settle(rnd.boolean());
            try t.checkWindows(&d);
            try testing.expect(d.server.failed == null);
        }
        d.server.focus.letGo(&d.server, 0);
        for (&people) |*k| for (0..3) |_| {
            try k.app.sync(&d);
            if (k.app.serial.contains(k.win.xdg)) try follow(k, &d);
        };
        d.server.scene.style.motion.on = true;
        try expectRest(&d);
        try d.checkCard(3);
        try d.checkRedraw();
    }
}
