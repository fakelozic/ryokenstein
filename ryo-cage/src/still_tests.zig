//! The moment of the key press: it is kept, handed to the program that takes pictures, and nobody else gets anything of it.

const std = @import("std");
const zui = @import("zui");
const sys = zui.os.sys;
const spawn = zui.os.spawn;
const linux = std.os.linux;
const testing = std.testing;
const p = zui.wl.protocol;
const more = @import("more");
const S = more.ryo_still_v1;
const D = more.ryo_desk_v1;
const t = @import("tests.zig");
const Desk = t.Desk;
const App = t.App;
const input = @import("input_tests.zig");
const Person = input.Person;
const go = input.go;
const click = input.click;
const wt = @import("window_tests.zig");
const press = wt.press;
const Panel = @import("shell_tests.zig").Panel;
const Plate = @import("layer_tests.zig").Plate;
const Guard = @import("lock_tests.zig").Guard;
const Shop = @import("card_tests.zig").Shop;
const Card = @import("card.zig").Card;
const Rect = @import("region.zig").Rect;
const Way = @import("still.zig").Way;
const offeredTo = @import("client.zig").offeredTo;

const left = 0x110;
const key = struct {
    const escape = 1;
    const q = 16;
    const a = 30;
    const s = 31;
    const c = 46;
    const shift = 42;
    const alt = 56;
    const tab = 15;
    const print = 99;
    const louder = 115;
    const meta = 125;
};
const red = 0xffff0000;
const green = 0xff00ff00;
const blue = 0xff0000ff;

const Picture = struct { pixels: []u32 = &.{}, size: [2]u32 = .{ 0, 0 } };
fn pixelsOf(fd: zui.wl.Fd, w: u32, h: u32) !Picture {
    const from = @backingInt(fd);
    defer sys.close(from);
    const out = try testing.allocator.alloc(u32, @as(usize, w) * h);
    errdefer testing.allocator.free(out);
    const bytes = std.mem.sliceAsBytes(out);
    try testing.expectEqual(bytes.len, try sys.check(linux.pread(from, bytes.ptr, bytes.len, 0)));
    try testing.expectEqual(bytes.len, (try sys.fstat(from)).size);
    return .{ .pixels = out, .size = .{ w, h } };
}

/// The program that takes pictures, played by the test. What is really started ends at once.
pub const Taker = struct {
    app: App,
    shell: u32,
    id: u32 = 0,
    buf: [1024]u8 = undefined,
    len: usize = 0,
    screen: Picture = .{},
    arrow: Picture = .{},
    face: Picture = .{},
    plate: ?Plate = null,

    pub fn init(k: *Taker, d: *Desk) !void {
        k.* = .{ .app = try .init(d), .shell = undefined };
        k.app.client.is_still = true;
        k.app.taker = k;
        k.shell = try k.app.bind(p.zwlr_layer_shell_v1, 4);
        try k.app.sync(d);
        d.server.still.program = .{ .path = if (spawn.runnable("/bin/true")) "/bin/true" else "/usr/bin/true", .environ = .empty, .display = "x" };
    }
    pub fn deinit(k: *Taker, d: *Desk) void {
        for ([_]Picture{ k.screen, k.arrow, k.face }) |x| testing.allocator.free(x.pixels);
        if (k.plate) |*q| q.deinit();
        for (d.server.still.children.items) |c| _ = spawn.wait(c.pid) catch {};
        k.app.deinit();
    }

    /// It takes the place of the one that was started.
    pub fn steps(k: *Taker, d: *Desk) !void {
        const s = &d.server.still;
        const other = s.client orelse return error.NothingStarted;
        s.client = k.app.client;
        for (s.children.items) |*c| if (c.client == other) {
            c.client = k.app.client;
        };
        other.conn.ended = true;
        k.id = try k.app.bind(S, 2);
        try k.app.sync(d);
    }
    /// Meta+Shift+S, and the program is there.
    pub fn freeze(k: *Taker, d: *Desk) !void {
        press(d, &.{ key.meta, key.shift, key.s });
        try k.steps(d);
        d.turn();
        try k.asks(d);
        try testing.expect(d.server.still.holds());
    }
    /// It wants the pixels too.
    pub fn asks(k: *Taker, d: *Desk) !void {
        try k.app.sync(d);
        try S.screen(&k.app.conn, k.id);
        try k.app.sync(d);
    }
    pub fn shows(k: *Taker, d: *Desk) !void {
        k.plate = try .ask(&k.app, k.shell, .{ .level = 3, .on = 15, .zone = -1, .keys = .always, .color = blue });
        try k.plate.?.draw(&k.app, d);
        d.turn();
    }
    pub fn leaves(k: *Taker, d: *Desk) !void {
        try S.destroy(&k.app.conn, k.id);
        k.id = 0;
        if (k.plate) |*q| {
            try q.close(&k.app, d);
            q.deinit();
        }
        k.plate = null;
        try k.app.sync(d);
    }

    pub fn hear(k: *Taker, m: zui.wl.Message) !void {
        const e = try m.as(S) orelse return;
        const to = k.buf[k.len..];
        k.len += (switch (e) {
            .wanted => |x| try std.fmt.bufPrint(to, "way{d}{s} ", .{ x.way, if (x.at_once != 0) "!" else "" }),
            .moment => |x| moment: {
                testing.allocator.free(k.screen.pixels);
                k.screen = .{ .size = .{ x.width, x.height } };
                break :moment try std.fmt.bufPrint(to, "moment{d}x{d}/{d} ", .{ x.width, x.height, x.scale });
            },
            .screen => |x| screen: {
                k.screen = try pixelsOf(x.picture, k.screen.size[0], k.screen.size[1]);
                break :screen try std.fmt.bufPrint(to, "screen ", .{});
            },
            .no_screen => try std.fmt.bufPrint(to, "noscreen ", .{}),
            .room => |x| try std.fmt.bufPrint(to, "room{d},{d},{d}x{d} ", .{ x.x, x.y, x.width, x.height }),
            .pointer => |x| arrow: {
                testing.allocator.free(k.arrow.pixels);
                k.arrow = try pixelsOf(x.picture, x.width, x.height);
                break :arrow try std.fmt.bufPrint(to, "arrow{d},{d} ", .{ x.x, x.y });
            },
            .window => |x| try std.fmt.bufPrint(to, "window{d}:{d},{d},{d}x{d}:{d} ", .{ x.number, x.x, x.y, x.width, x.height, x.flags }),
            .done => try std.fmt.bufPrint(to, ". ", .{}),
            .picture => |x| face: {
                testing.allocator.free(k.face.pixels);
                k.face = try pixelsOf(x.picture, 200, 200);
                break :face try std.fmt.bufPrint(to, "picture{d} ", .{x.window});
            },
            .no_picture => |x| try std.fmt.bufPrint(to, "no{d} ", .{x.window}),
            .asks => try std.fmt.bufPrint(to, "asks ", .{}),
            .over => try std.fmt.bufPrint(to, "over ", .{}),
        }).len;
    }
    pub fn expect(k: *Taker, d: *Desk, comptime fmt: []const u8, args: anytype) !void {
        try k.app.sync(d);
        var buf: [1024]u8 = undefined;
        const heard = std.mem.trimEnd(u8, k.buf[0..k.len], " ");
        k.len = 0;
        try testing.expectEqualStrings(try std.fmt.bufPrint(&buf, fmt, args), heard);
        try testing.expect(!k.app.broken);
    }
};
fn button(d: *Desk, code: u32, down: bool) void {
    d.server.focus.button(&d.server, 0, code, down);
}

fn handOver(card: ?*Card) !void {
    var d: Desk = try .initWith(testing.allocator, 1000, 600, 120, card);
    defer d.deinit();
    const v = &d.server;
    var a: Person = undefined;
    try a.init(&d, 100, 100, 200, 200, red & 0xffffff);
    defer a.deinit();
    var k: Taker = undefined;
    try k.init(&d);
    defer k.deinit(&d);
    go(&d, 400, 300);
    d.turn();
    try a.hands.forget(&d);
    v.scene.style.corner.radius = 10;
    v.scene.style.shadow.strength = 0.4;
    v.changed();
    d.turn();
    const n = wt.windowOf(&a).number;
    const r = wt.windowOf(&a).place();
    const tip = (try v.cursorImage()).?.tip;

    try k.freeze(&d);
    try k.expect(&d, "way1 moment1000x600/120 room0,0,1000x600 arrow{d},{d} window{d}:{d},{d},{d}x{d}:3 . screen", .{ 400 - tip[0], 300 - tip[1], n, r.x0, r.y0, r.width(), r.height() });
    // The app lost the keys, and what it draws from now on is in no picture.
    try testing.expect(v.focus.keys_on == null and v.focus.under == null);
    a.paper.fill(.of(0, 0, 200, 200), green);
    try t.present(&a.app, a.win.surface, &a.paper);
    try a.app.sync(&d);
    d.turn();
    for (k.screen.pixels) |x| try testing.expect(x >> 24 == 0xff);
    try testing.expectEqual(red, k.screen.pixels[150 * 1000 + 150]);
    try testing.expectEqual(t.background | 0xff000000, k.screen.pixels[590 * 1000 + 990]);
    try testing.expect(k.arrow.size[0] > 4 and std.mem.findNone(u32, k.arrow.pixels, &.{0}) != null);
    // The screen stands still already, without the program. Its pixels are there once.
    try testing.expectEqual(red, d.at(150, 150));
    try S.screen(&k.app.conn, k.id);
    try k.expect(&d, "noscreen", .{});

    // Now only the program is seen, and has the mouse and the keys.
    try k.shows(&d);
    d.rest();
    try testing.expectEqual(blue, d.at(150, 150));
    try testing.expectEqual(k.app.client, v.focus.keyClient().?);
    go(&d, 150, 150);
    try testing.expectEqual(k.app.client, v.focus.under.?.client);

    // Its own window, as it was: also after the screen was given.
    try S.picture(&k.app.conn, k.id, n);
    if (card == null) {
        try k.expect(&d, "no{d}", .{n});
    } else {
        try k.app.sync(&d);
        try testing.expectEqual(red, k.face.pixels[100 * 200 + 100]);
        // The corners are round, without a shadow in them.
        try testing.expectEqual(0, k.face.pixels[199 * 200 + 199] >> 24);
        k.len = 0;
        // The card needn't keep it: a second question gets nothing.
        try S.picture(&k.app.conn, k.id, n);
        try k.expect(&d, "no{d}", .{n});
    }

    try k.leaves(&d);
    try testing.expect(!v.still.holds() and v.still.client == null and v.still.kept == null);
    d.rest();
    // The living screen is back, and the keys with it.
    try testing.expectEqual(green, d.at(150, 150));
    try testing.expectEqual(a.app.client, v.focus.keyClient().?);
}
test "the screen is handed over as it was, and what happens behind it isn't seen" {
    try handOver(null);
}
test "the screen is handed over as it was, with the card" {
    try handOver(try Shop.card());
}

test "a window alone is whole, also where another one lay over it" {
    const card = try Shop.card();
    var d: Desk = try .initWith(testing.allocator, 1000, 600, 120, card);
    defer d.deinit();
    var a: Person = undefined;
    try a.init(&d, 100, 100, 200, 200, red & 0xffffff);
    defer a.deinit();
    var b: Person = undefined;
    try b.init(&d, 150, 150, 200, 200, green & 0xffffff);
    defer b.deinit();
    var k: Taker = undefined;
    try k.init(&d);
    defer k.deinit(&d);
    try k.freeze(&d);
    try testing.expectEqual(green, k.screen.pixels[200 * 1000 + 200]);
    k.len = 0;
    const n = wt.windowOf(&a).number;
    // Also when it is closed meanwhile.
    try S.picture(&k.app.conn, k.id, n);
    try k.expect(&d, "picture{d}", .{n});
    try testing.expectEqual(red, k.face.pixels[150 * 200 + 150]);
    // One that was never there breaks the rule.
    try S.picture(&k.app.conn, k.id, 4000);
    try k.app.sync(&d);
    d.turn();
    try testing.expect(d.server.still.client == null);
}

test "at once: nobody is held up, the light of the last one isn't in the next, and a hand goes on" {
    var d: Desk = try .init(testing.allocator, 1000, 600, 120);
    defer d.deinit();
    const v = &d.server;
    var a: Person = undefined;
    try a.init(&d, 100, 100, 200, 200, red & 0xffffff);
    defer a.deinit();
    var k: Taker = undefined;
    try k.init(&d);
    defer k.deinit(&d);
    for (0..2) |_| {
        press(&d, &.{ key.shift, key.print });
        try k.steps(&d);
        d.turn();
        try k.asks(&d);
        try testing.expect(std.mem.startsWith(u8, k.buf[0..k.len], "way3! moment") and std.mem.endsWith(u8, k.buf[0..k.len], ". screen "));
        // Nobody chooses in it, so nothing of it is kept.
        try testing.expect(v.still.kept.?.shot == null and v.still.kept.?.plate == null);
        k.len = 0;
        try testing.expect(!v.still.holds() and v.focus.keyClient() == a.app.client);
        try testing.expectEqual(t.background | 0xff000000, k.screen.pixels[590 * 1000 + 990]);
        // The next one is taken while this one still lights up the screen.
        try S.destroy(&k.app.conn, k.id);
        if (k.plate == null) {
            k.plate = try .ask(&k.app, k.shell, .{ .level = 3, .on = 15, .zone = -1, .color = blue });
            try k.plate.?.draw(&k.app, &d);
            d.turn();
            try testing.expectEqual(blue, d.at(990, 590));
        }
        try k.app.sync(&d);
    }
}

test "an open menu is in the picture, and closes; so does what the panel has open" {
    var d: Desk = try .init(testing.allocator, 1000, 600, 120);
    defer d.deinit();
    var a: Person = undefined;
    try a.init(&d, 100, 100, 200, 200, red & 0xffffff);
    defer a.deinit();
    var q: Panel = undefined;
    try q.initAs(&d, 13);
    defer q.deinit();
    var k: Taker = undefined;
    try k.init(&d);
    defer k.deinit(&d);
    go(&d, 150, 150);
    click(&d);
    try a.app.sync(&d);
    const menu = try a.menu(a.win.xdg, 10, 10, 60, 40);
    try p.xdg_popup.grab(&a.app.conn, menu.popup, a.hands.seat, a.hands.press);
    var paper: t.Paper = try .init(&a.app, 60, 40, t.xrgb, green & 0xffffff);
    defer paper.deinit();
    try a.showMenu(&d, menu, &paper);
    try testing.expectEqual(1, d.server.focus.menus.items.len);
    try q.app.sync(&d);
    q.len = 0;
    try k.freeze(&d);
    try testing.expectEqual(0, d.server.focus.menus.items.len);
    try testing.expectEqual(green, k.screen.pixels[130 * 1000 + 120]);
    try q.app.sync(&d);
    try testing.expect(std.mem.find(u8, q.buf[0..q.len], "elsewhere") != null);
}

test "until the program shows something the keys and the mouse are nobody's, and Escape ends it" {
    var d: Desk = try .init(testing.allocator, 1000, 600, 120);
    defer d.deinit();
    const v = &d.server;
    var a: Person = undefined;
    try a.init(&d, 100, 100, 200, 200, red & 0xffffff);
    defer a.deinit();
    var k: Taker = undefined;
    try k.init(&d);
    defer k.deinit(&d);
    go(&d, 150, 150);
    try a.app.sync(&d);
    try k.freeze(&d);
    k.len = 0;
    try a.hands.forget(&d);
    press(&d, &.{key.a});
    click(&d);
    try a.hands.expect(&d, "", .{});
    try testing.expect(v.focus.button_count == 0 and v.focus.down_count == 0);
    press(&d, &.{key.escape});
    try k.expect(&d, "over", .{});
    try testing.expect(!v.still.holds());
    d.turn();
    try testing.expectEqual(a.app.client, v.focus.keyClient().?);
    press(&d, &.{key.a});
    // Nothing new begins until it is gone.
    press(&d, &.{key.print});
    try testing.expect(v.still.client == k.app.client and !v.still.wanted);
    try k.leaves(&d);
    try testing.expect(v.still.client == null and v.still.until == null);
}

test "while it chooses the desktop's keys are its own, but for sound, and for another way" {
    var d: Desk = try .init(testing.allocator, 1000, 600, 120);
    defer d.deinit();
    const v = &d.server;
    var a: Person = undefined;
    try a.init(&d, 100, 100, 200, 200, red & 0xffffff);
    defer a.deinit();
    var q: Panel = undefined;
    try q.initAs(&d, 13);
    defer q.deinit();
    var k: Taker = undefined;
    try k.init(&d);
    defer k.deinit(&d);
    try k.freeze(&d);
    try k.shows(&d);
    k.len = 0;
    try q.app.sync(&d);
    q.len = 0;
    press(&d, &.{ key.meta, key.q });
    press(&d, &.{ key.alt, key.tab });
    press(&d, &.{ key.meta, 32 });
    press(&d, &.{key.meta});
    try q.expect(&d, "", .{});
    try a.app.sync(&d);
    try testing.expect(a.app.closes == 0 and v.focus.walking == null and !v.bare);
    press(&d, &.{key.louder});
    try q.app.sync(&d);
    try testing.expect(std.mem.startsWith(u8, q.buf[0..q.len], "key"));
    press(&d, &.{ key.meta, key.shift, key.c });
    try k.expect(&d, "way4", .{});
    // One that is taken at once doesn't take what is being chosen.
    press(&d, &.{ key.shift, key.print });
    try k.expect(&d, "", .{});
    try testing.expectEqual(1, v.still.children.items.len);
}

test "a program that hangs is ended: after Escape, when it has to go, and when it never begins" {
    var d: Desk = try .init(testing.allocator, 1000, 600, 120);
    defer d.deinit();
    const v = &d.server;
    var k: Taker = undefined;
    try k.init(&d);
    defer k.deinit(&d);
    try k.freeze(&d);
    try k.shows(&d);
    k.len = 0;
    press(&d, &.{key.escape});
    try k.expect(&d, "asks", .{});
    try testing.expect(v.due(v.time).? <= 2000);
    // It is well, and its own matter.
    try S.here(&k.app.conn, k.id);
    try k.app.sync(&d);
    v.time += 10_000;
    d.turn();
    try testing.expect(v.still.holds());
    press(&d, &.{key.escape});
    press(&d, &.{key.escape});
    try k.expect(&d, "asks", .{});
    v.time += 1999;
    d.turn();
    try testing.expect(v.still.holds());
    v.time += 1;
    d.turn();
    try testing.expect(!v.still.holds() and v.still.client == null and v.layers.items.len == 0);
    d.rest();
    try testing.expectEqual(t.background | 0xff000000, d.at(500, 300) | 0xff000000);

    var late: Taker = undefined;
    try late.init(&d);
    defer late.deinit(&d);
    try late.freeze(&d);
    try late.shows(&d);
    v.still.end(v);
    // Saying that it is there isn't enough then.
    try S.here(&late.app.conn, late.id);
    try late.app.sync(&d);
    v.time += 2000;
    d.turn();
    try testing.expect(v.still.client == null and v.layers.items.len == 0);

    press(&d, &.{key.print});
    try testing.expect(v.still.holds());
    d.turn();
    v.time += 5000;
    d.turn();
    d.turn();
    try testing.expect(v.still.client == null and v.still.kept == null);
}

test "a lock, sleep and a screen of another size end it, and the next one begins anew" {
    var d: Desk = try .init(testing.allocator, 1000, 600, 120);
    defer d.deinit();
    const v = &d.server;
    for (0..3) |how| {
        var k: Taker = undefined;
        try k.init(&d);
        defer k.deinit(&d);
        defer d.turn();
        try k.freeze(&d);
        try k.shows(&d);
        k.len = 0;
        switch (how) {
            0 => {
                var g: Guard = undefined;
                try g.init(&d, false);
                try g.lock(&d, green);
                try k.expect(&d, "over", .{});
                try testing.expectEqual(green, d.at(500, 300));
                // Nor does a new one begin.
                press(&d, &.{key.print});
                try testing.expect(!v.still.holds() and !v.still.wanted);
                try g.open(&d);
                g.deinit();
            },
            1 => {
                v.rest.sleeps(v);
                try k.expect(&d, "over", .{});
                v.rest.wakes(v);
            },
            else => {
                var shape = v.screen.shape();
                shape.width = 800;
                try d.reshape(shape);
                try k.expect(&d, "over", .{});
            },
        }
        try k.leaves(&d);
        try testing.expect(v.still.client == null);
    }
}

test "a card that crashes ends it" {
    const card = try Shop.card();
    var d: Desk = try .initWith(testing.allocator, 1000, 600, 120, card);
    defer d.deinit();
    var k: Taker = undefined;
    try k.init(&d);
    defer k.deinit(&d);
    try k.freeze(&d);
    k.len = 0;
    card.crash = true;
    d.server.changed();
    d.turn();
    try k.expect(&d, "over", .{});
    try testing.expect(!d.server.still.holds() and d.server.still.kept == null);
}

test "without memory it is told that there is no picture, and all goes on" {
    var n: usize = 0;
    while (n < 60) : (n += 1) {
        var d: Desk = try .init(testing.allocator, 400, 300, 120);
        defer d.deinit();
        var k: Taker = undefined;
        try k.init(&d);
        defer k.deinit(&d);
        press(&d, &.{key.print});
        try k.steps(&d);
        var failing: std.testing.FailingAllocator = .init(testing.allocator, .{ .fail_index = n });
        const own = d.server.still.gpa;
        d.server.still.gpa = failing.allocator();
        d.turn();
        try k.asks(&d);
        const heard = k.buf[0..k.len];
        try testing.expect(std.mem.startsWith(u8, heard, "way1 ") and std.mem.find(u8, heard, ". ") != null);
        try testing.expect(std.mem.endsWith(u8, heard, if (failing.has_induced_failure) ". noscreen " else ". screen "));
        try k.leaves(&d);
        d.server.still.gpa = own;
        if (!failing.has_induced_failure) break;
    } else return error.TooManyAllocations;
}

test "not while a window is in the hand, and another shortcut can be chosen" {
    var d: Desk = try .init(testing.allocator, 1000, 600, 120);
    defer d.deinit();
    const v = &d.server;
    var a: Person = undefined;
    try a.init(&d, 100, 100, 200, 200, red & 0xffffff);
    defer a.deinit();
    var k: Taker = undefined;
    try k.init(&d);
    defer k.deinit(&d);
    go(&d, 150, 150);
    wt.hold(&d, key.meta);
    button(&d, left, true);
    go(&d, 200, 200);
    try testing.expect(v.focus.drag != null);
    press(&d, &.{key.print});
    try testing.expect(v.still.client == null and v.focus.drag != null);
    button(&d, left, false);
    wt.let(&d, key.meta);
    d.rest();

    const Action = @import("shortcuts.zig").Action;
    const area: Action = .{ .capture = .{ .way = .area } };
    try testing.expectEqual(area, v.focus.own.find(.{ .meta = true, .shift = true }, 's', 6).?);
    v.choose(&.{ .keys = .{ .capture = "Ctrl + Alt + P" } }, &.{}, 12);
    try testing.expectEqual(area, v.focus.own.find(.{ .ctrl = true, .alt = true }, 'p', 6).?);
    try testing.expectEqual(null, v.focus.own.find(.{ .meta = true, .shift = true }, 's', 6));
    // The key that is made for it always does it.
    try testing.expectEqual(area, v.focus.own.find(.{}, 0xff61, 6).?);

    // Without such a program the keys are the apps'.
    v.still.program = null;
    try a.app.sync(&d);
    try a.hands.forget(&d);
    press(&d, &.{key.print});
    try a.app.sync(&d);
    try testing.expect(a.hands.len > 0);
}

test "no other app gets the screen, or lies over it" {
    var d: Desk = try .init(testing.allocator, 1000, 600, 120);
    defer d.deinit();
    var a: Person = undefined;
    try a.init(&d, 100, 100, 200, 200, red & 0xffffff);
    defer a.deinit();
    var q: Panel = undefined;
    try q.initAs(&d, 13);
    defer q.deinit();
    var k: Taker = undefined;
    try k.init(&d);
    defer k.deinit(&d);
    for ([_]*@import("client.zig").Client{ a.app.client, q.app.client, k.app.client }, [_]bool{ false, false, true }) |c, yes| try testing.expectEqual(yes, offeredTo(c, &S.interface));
    try testing.expect(!offeredTo(k.app.client, &D.interface));
    const shell = try a.app.bind(p.zwlr_layer_shell_v1, 3);
    try k.freeze(&d);
    try k.shows(&d);
    var over: Plate = try .ask(&a.app, shell, .{ .level = 3, .size = .{ 200, 40 }, .on = p.zwlr_layer_surface_v1.Anchor.bottom, .keys = .always, .color = 0xff112233 });
    try over.draw(&a.app, &d);
    defer over.deinit();
    d.rest();
    try testing.expectEqual(blue, d.at(500, 580));
    go(&d, 500, 580);
    try testing.expectEqual(k.app.client, d.server.focus.under.?.client);
    try testing.expectEqual(k.app.client, d.server.focus.keyClient().?);
}

test "what it took can be copied after it is off the screen, and no other app may do that" {
    var d: Desk = try .init(testing.allocator, 1000, 600, 120);
    defer d.deinit();
    var a: Person = undefined;
    try a.init(&d, 100, 100, 200, 200, red & 0xffffff);
    defer a.deinit();
    var k: Taker = undefined;
    try k.init(&d);
    defer k.deinit(&d);
    var b: App = try .init(&d);
    defer b.deinit();
    for ([_]*App{ &b, &k.app }, [_]bool{ false, true }) |app, yes| {
        const seat = try app.bind(p.wl_seat, 9);
        const manager = try app.bind(p.wl_data_device_manager, 3);
        const device = try p.wl_data_device_manager.get_data_device(&app.conn, manager, seat);
        const source = try p.wl_data_device_manager.create_data_source(&app.conn, manager);
        try p.wl_data_source.offer(&app.conn, source, "image/png");
        try p.wl_data_device.set_selection(&app.conn, device, source, 0);
        try app.sync(&d);
        try testing.expectEqual(yes, d.server.clipboard.source != null);
    }
}

fn pipeOf() ![2]sys.fd_t {
    var ends: [2]sys.fd_t = undefined;
    _ = try sys.check(linux.pipe2(&ends, .{ .CLOEXEC = true }));
    return ends;
}
/// All that comes out of it until it is closed.
fn all(fd: sys.fd_t, b: []u8) ![]const u8 {
    var n: usize = 0;
    while (true) {
        var fds = [_]linux.pollfd{.{ .fd = fd, .events = linux.POLL.IN, .revents = 0 }};
        try sys.poll(&fds, 5 * std.time.ns_per_s);
        if (fds[0].revents == 0) return error.Timeout;
        const got = try sys.check(linux.read(fd, b[n..].ptr, b.len - n));
        if (got == 0) return b[0..n];
        n += got;
    }
}

test "the program for pictures joins in the middle of a turn, by a key and by another app, and waits for its own" {
    var d: Desk = try .init(testing.allocator, 1000, 600, 120);
    defer d.deinit();
    const v = &d.server;
    var q: Panel = undefined;
    try q.initAs(&d, 13);
    defer q.deinit();
    var k: Taker = undefined;
    try k.init(&d);
    defer k.deinit(&d);

    // A real keyboard is read after the apps were asked, and before they are heard.
    var fds: std.ArrayList(linux.pollfd) = .empty;
    defer fds.deinit(testing.allocator);
    try v.polls(testing.allocator, &fds);
    const before = v.clients.items.len;
    press(&d, &.{key.print});
    try testing.expectEqual(before + 1, v.clients.items.len);
    _ = v.hears(fds.items);
    try testing.expect(v.still.client != null);
    // It ended, and is gone.
    for (v.still.children.items) |c| _ = spawn.wait(c.pid) catch {};
    d.turn();
    try testing.expect(v.still.client == null);

    // While the panel is heard, and the list of apps has no room left: it moves.
    v.clients.shrinkAndFree(testing.allocator, v.clients.items.len);
    const pipe = try pipeOf();
    defer sys.close(pipe[0]);
    try D.shoot(&q.app.conn, q.id, D.Way.area, 0, @fromBackingInt(pipe[1]));
    q.app.conn.flush() catch {};
    _ = try d.hear();
    try testing.expectEqual(before + 1, v.clients.items.len);
}

test "another app asks over the panel: it gets the answer, or the end of the line" {
    var d: Desk = try .init(testing.allocator, 1000, 600, 120);
    defer d.deinit();
    const v = &d.server;
    var q: Panel = undefined;
    try q.initAs(&d, 13);
    defer q.deinit();
    const files = zui.os.private_file;
    const dir = try files.testing_dir.make("ryo-still");
    defer files.testing_dir.removeTree(dir.slice()) catch {};
    const script = try sys.Path.join(&.{ dir.slice(), "take" });
    // Without --answer it says nothing: its words would go where the tests tell the build how they went.
    try files.replace(script.slice(), "#!/bin/sh\n[ \"$1\" = --answer ] || exit 3\necho \"$* ${WAYLAND_SOCKET:+line} $WAYLAND_DISPLAY $DISPLAY\"\n");
    _ = try sys.check(linux.chmod(script.z(), 0o700));
    const block = [_:null]?[*:0]const u8{ "WAYLAND_SOCKET=99", "WAYLAND_DISPLAY=y", "DISPLAY=:7" };
    var b: [200]u8 = undefined;
    for ([_]struct { program: bool, locked: bool, says: []const u8 }{
        .{ .program = false, .locked = false, .says = "" },
        .{ .program = true, .locked = true, .says = "" },
        .{ .program = true, .locked = false, .says = "--answer line x :9\n" },
    }) |x| {
        v.still.program = if (x.program) .{ .path = script.z(), .environ = .{ .block = &block }, .display = "x", .older = ":9" } else null;
        v.lock.on = x.locked;
        defer v.lock.on = false;
        const pipe = try pipeOf();
        defer sys.close(pipe[0]);
        try D.shoot(&q.app.conn, q.id, D.Way.colour, 0, @fromBackingInt(pipe[1]));
        try q.app.sync(&d);
        try testing.expectEqualStrings(x.says, try all(pipe[0], &b));
    }
    try testing.expectEqual(.colour, v.still.way);
    // It ended without having asked for anything: the desktop is there again, and it is heard how it ended.
    for ([_]bool{ false, true }) |bad| {
        if (bad) press(&d, &.{key.print});
        d.turn();
        var fds: std.ArrayList(linux.pollfd) = .empty;
        defer fds.deinit(testing.allocator);
        try v.still.polls(testing.allocator, &fds);
        try testing.expectEqual(1, fds.items.len);
        try sys.poll(fds.items, 5 * std.time.ns_per_s);
        try testing.expectEqual(bad, v.still.heard(fds.items));
        for (v.clients.items) |c| _ = c.work();
        d.turn();
        try testing.expect(!v.still.holds() and v.still.client == null and v.still.children.items.len == 0);
    }
    // A way that isn't there breaks the rule.
    const pipe = try pipeOf();
    defer sys.close(pipe[0]);
    try D.shoot(&q.app.conn, q.id, 9, 0, @fromBackingInt(pipe[1]));
    try q.app.sync(&d);
    try testing.expect(v.shell == null);
    try testing.expectEqualStrings("", try all(pipe[0], &b));
}
