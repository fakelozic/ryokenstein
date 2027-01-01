//! The line to the panel: what it hears of windows and keys, and what it may do.

const std = @import("std");
const zui = @import("zui");
const p = zui.wl.protocol;
const more = @import("more");
const D = more.ryo_desk_v1;
const testing = std.testing;
const t = @import("tests.zig");
const Desk = t.Desk;
const App = t.App;
const Person = @import("input_tests.zig").Person;
const go = @import("input_tests.zig").go;
const click = @import("input_tests.zig").click;
const Plate = @import("layer_tests.zig").Plate;
const wt = @import("window_tests.zig");
const key = wt.key;
const windowOf = wt.windowOf;
const space = 57;
const v_key = 47;
const louder = 115;
const mute = 113;

/// A panel that writes down what it hears.
pub const Panel = struct {
    app: App,
    id: u32,
    buf: [1024]u8 = undefined,
    len: usize = 0,
    bright: ?u32 = null,
    /// The picture of the screen it was given.
    picture: ?struct { fd: zui.os.sys.fd_t, size: [2]u32 } = null,

    fn init(q: *Panel, d: *Desk) !void {
        return q.initAs(d, 1);
    }

    pub fn initAs(q: *Panel, d: *Desk, version: u32) !void {
        q.* = .{ .app = try .init(d), .id = undefined };
        q.app.client.is_panel = true;
        q.id = try q.app.bind(D, version);
        q.app.panel = q;
        try q.app.sync(d);
    }

    pub fn deinit(q: *Panel) void {
        if (q.picture) |x| zui.os.sys.close(x.fd);
        q.app.deinit();
    }

    pub fn hear(q: *Panel, m: zui.wl.Message) !void {
        const e = try m.as(D) orelse return;
        q.len += (switch (e) {
            .desks => |x| try std.fmt.bufPrint(q.buf[q.len..], "desks:{d}/{d}{s} ", .{ x.current, x.count, if (x.bare != 0) "bare" else "" }),
            .window => |x| try std.fmt.bufPrint(q.buf[q.len..], "{d}@{d}:{d}:{s}:{s} ", .{ x.window, x.desk, x.state, x.app, x.title }),
            .gone => |x| try std.fmt.bufPrint(q.buf[q.len..], "gone{d} ", .{x.window}),
            .done => try std.fmt.bufPrint(q.buf[q.len..], ". ", .{}),
            .key => |x| try std.fmt.bufPrint(q.buf[q.len..], "{s}{d} ", .{ if (x.down != 0) "key" else "up", x.press }),
            .elsewhere => try std.fmt.bufPrint(q.buf[q.len..], "elsewhere ", .{}),
            .woke => try std.fmt.bufPrint(q.buf[q.len..], "woke ", .{}),
            // For the tests that ask for it: every other one would have to name it.
            .wall => |x| wall: {
                q.bright = x.bright;
                break :wall q.buf[q.len..q.len];
            },
            .dock => |x| try std.fmt.bufPrint(q.buf[q.len..], "dock{s}{s} ", .{ if (x.covered != 0) "+" else "-", if (x.near != 0) "near" else "" }),
            .emptied => try std.fmt.bufPrint(q.buf[q.len..], "emptied ", .{}),
            .capture => |x| try std.fmt.bufPrint(q.buf[q.len..], "way{d}{s}{s}{s} ", .{ x.way, if (x.ready != 0) "+" else "", if (x.busy != 0) "busy" else "", if (x.pointer != 0) "arrow" else "" }),
            .captured => |x| taken: {
                if (q.picture) |old| zui.os.sys.close(old.fd);
                q.picture = .{ .fd = @backingInt(x.picture), .size = .{ x.width, x.height } };
                break :taken try std.fmt.bufPrint(q.buf[q.len..], "taken{d}:{d}x{d} ", .{ x.way, x.width, x.height });
            },
        }).len;
    }

    pub fn expect(q: *Panel, d: *Desk, comptime fmt: []const u8, args: anytype) !void {
        try q.app.sync(d);
        var buf: [1024]u8 = undefined;
        const heard = std.mem.trimEnd(u8, q.buf[0..q.len], " ");
        q.len = 0;
        try testing.expectEqualStrings(try std.fmt.bufPrint(&buf, fmt, args), heard);
        try testing.expect(!q.app.broken);
    }
};

test "a panel hears of every window once, and may move them" {
    var d: Desk = try .init(testing.allocator, 1000, 600, 120);
    defer d.deinit();
    const v = &d.server;
    var a: Person = undefined;
    try a.init(&d, 10, 10, 200, 100, 0xff0000);
    defer a.deinit();
    try p.xdg_toplevel.set_app_id(&a.app.conn, a.win.toplevel, "one");
    try a.app.sync(&d);
    var q: Panel = undefined;
    try q.init(&d);
    defer q.deinit();
    const na = windowOf(&a).number;
    try q.expect(&d, "desks:0/6 {d}@0:1:one: .", .{na});
    try q.expect(&d, "", .{});

    var b: Person = undefined;
    try b.init(&d, 300, 10, 200, 100, 0x00ff00);
    const nb = windowOf(&b).number;
    try q.expect(&d, "{d}@0:0:one: {d}@0:1:: .", .{ na, nb });
    // A title that changes twice in a turn is told once, and only if it is another one.
    const c = &a.app.conn;
    for ([_][]const u8{ "x", "y" }) |title| try p.xdg_toplevel.set_title(c, a.win.toplevel, title);
    try a.app.sync(&d);
    try q.expect(&d, "{d}@0:0:one:y .", .{na});

    const s = &q.app.conn;
    try D.raise(s, q.id, na);
    try q.expect(&d, "{d}@0:0:: {d}@0:1:one:y .", .{ nb, na });
    try D.minimize(s, q.id, na);
    try q.expect(&d, "{d}@0:1:: {d}@0:2:one:y .", .{ nb, na });
    try testing.expect(windowOf(&a).minimized);
    try D.move_to(s, q.id, nb, 2);
    try q.expect(&d, "{d}@2:0:: .", .{nb});
    try D.go(s, q.id, 2);
    try q.expect(&d, "desks:2/6 {d}@2:1:: .", .{nb});
    // To what isn't there, or no window of that number.
    try D.go(s, q.id, 6);
    try D.go(s, q.id, 4_000_000_000);
    try D.raise(s, q.id, 12345);
    try D.move_to(s, q.id, nb, 300);
    try q.expect(&d, "", .{});
    // Fewer workspaces: the window and the person move to the last one.
    try D.set_count(s, q.id, 2);
    try q.expect(&d, "desks:1/2 {d}@1:1:: .", .{nb});
    try D.show_desktop(s, q.id, 1);
    try D.show_desktop(s, q.id, 1);
    try q.expect(&d, "desks:1/2bare {d}@1:0:: .", .{nb});
    try testing.expect(v.bare);
    try D.show_desktop(s, q.id, 0);
    try q.expect(&d, "desks:1/2 {d}@1:1:: .", .{nb});
    try D.close(s, q.id, nb);
    try q.expect(&d, "", .{});
    try b.app.sync(&d);
    try testing.expectEqual(@as(usize, 1), b.app.closes);
    b.deinit();
    d.turn();
    try q.expect(&d, "gone{d} .", .{nb});
    // One that came and went in the same turn: never heard of, so it doesn't go either.
    try b.init(&d, 300, 10, 200, 100, 0x00ff00);
    try q.app.sync(&d);
    windowOf(&b).told = null;
    q.len = 0;
    b.deinit();
    d.turn();
    try q.expect(&d, "", .{});
    try D.raise(s, q.id, na);
    try q.expect(&d, "desks:0/2 {d}@0:1:one:y .", .{na});
    try p.xdg_toplevel.set_maximized(c, a.win.toplevel);
    try a.app.sync(&d);
    try q.expect(&d, "{d}@0:5:one:y .", .{na});
    try p.xdg_toplevel.set_fullscreen(c, a.win.toplevel, 0);
    try a.app.sync(&d);
    try q.expect(&d, "{d}@0:13:one:y .", .{na});
}

test "an app that doesn't answer when it is asked to close is stuck, until it answers, and may be ended" {
    var d: Desk = try .init(testing.allocator, 1000, 600, 120);
    defer d.deinit();
    const v = &d.server;
    var a: Person = undefined;
    try a.init(&d, 10, 10, 200, 100, 0xff0000);
    defer a.deinit();
    var b: Person = undefined;
    try b.init(&d, 300, 10, 200, 100, 0x00ff00);
    defer b.deinit();
    var q: Panel = undefined;
    try q.initAs(&d, 8);
    defer q.deinit();
    const na = windowOf(&a).number;
    const nb = windowOf(&b).number;
    try q.expect(&d, "desks:0/6 way0 {d}@0:0:: {d}@0:1:: .", .{ na, nb });
    const s = &q.app.conn;
    // This one answers. That it stays open is its own business.
    try D.close(s, q.id, nb);
    try q.app.sync(&d);
    // Once to be asked, once for its answer to arrive.
    try b.app.sync(&d);
    try b.app.sync(&d);
    try testing.expectEqual(1, b.app.closes);
    try testing.expectEqual(null, windowOf(&b).closing.number);
    // This one doesn't.
    a.app.answers = false;
    try D.close(s, q.id, na);
    try q.app.sync(&d);
    try a.app.sync(&d);
    try testing.expectEqual(5000, v.due(v.time).?);
    v.time +%= 4999;
    try q.expect(&d, "", .{});
    v.time +%= 1;
    try q.expect(&d, "{d}@0:32:: .", .{na});
    try testing.expect(windowOf(&a).closing.stuck);
    // It wakes up.
    try p.xdg_wm_base.pong(&a.app.conn, a.app.shell, a.app.pinged);
    try a.app.sync(&d);
    try q.expect(&d, "{d}@0:0:: .", .{na});
    // Ended by hand, and the other one lives on.
    try D.end(s, q.id, na);
    try D.end(s, q.id, 12345);
    try q.expect(&d, "gone{d} .", .{na});
    try testing.expectEqual(1, v.windows.items.len);
    try testing.expect(!q.app.broken and !b.app.broken);
}

test "the panel counts a dialog to the app of its window, whoever shows it" {
    var d: Desk = try .init(testing.allocator, 1000, 600, 120);
    defer d.deinit();
    var a: Person = undefined;
    try a.init(&d, 10, 10, 200, 100, 0xff0000);
    defer a.deinit();
    try p.xdg_toplevel.set_app_id(&a.app.conn, a.win.toplevel, "browser");
    _ = try more.zxdg_exporter_v2.export_toplevel(&a.app.conn, try a.app.bind(more.zxdg_exporter_v2, 1), a.win.surface);
    try a.app.sync(&d);
    var b: Person = undefined;
    try b.init(&d, 300, 10, 200, 100, 0x00ff00);
    defer b.deinit();
    try p.xdg_toplevel.set_app_id(&b.app.conn, b.win.toplevel, "files");
    try b.app.sync(&d);
    var q: Panel = undefined;
    try q.init(&d);
    defer q.deinit();
    const na = windowOf(&a).number;
    const nb = windowOf(&b).number;
    try q.expect(&d, "desks:0/6 {d}@0:0:browser: {d}@0:1:files: .", .{ na, nb });
    const taken = try more.zxdg_importer_v2.import_toplevel(&b.app.conn, try b.app.bind(more.zxdg_importer_v2, 1), &a.app.word);
    try more.zxdg_imported_v2.set_parent_of(&b.app.conn, taken, b.win.surface);
    try b.app.sync(&d);
    try q.expect(&d, "{d}@0:17:browser: .", .{nb});
    try p.xdg_toplevel.set_app_id(&a.app.conn, a.win.toplevel, "two");
    try a.app.sync(&d);
    try q.expect(&d, "{d}@0:0:two: {d}@0:17:two: .", .{ na, nb });
    try more.zxdg_imported_v2.destroy(&b.app.conn, taken);
    try b.app.sync(&d);
    try q.expect(&d, "{d}@0:1:files: .", .{nb});
}

test "the keys of the desktop go to the panel, and to the app if there is none" {
    var d: Desk = try .init(testing.allocator, 400, 300, 120);
    defer d.deinit();
    var a: Person = undefined;
    try a.init(&d, 10, 10, 200, 100, 0xff0000);
    defer a.deinit();
    wt.press(&d, &.{ key.meta, space });
    try a.hands.expect(&d, "down125 mods64/0 down57 up57 up125 mods0/0", .{});
    var q: Panel = undefined;
    try q.init(&d);
    defer q.deinit();
    q.len = 0;
    wt.press(&d, &.{ key.meta, space });
    try a.hands.expect(&d, "down125 mods64/0 up125 mods0/0", .{});
    try q.expect(&d, "key1", .{});
    wt.press(&d, &.{ key.meta, v_key });
    try q.expect(&d, "key2", .{});
    wt.press(&d, &.{louder});
    try q.expect(&d, "key4 up4", .{});
    // Only the volume is held.
    wt.press(&d, &.{mute});
    try q.expect(&d, "key6", .{});
    // The Windows key alone, and only alone.
    wt.press(&d, &.{key.meta});
    try q.expect(&d, "key0", .{});
    wt.press(&d, &.{ key.meta, key.shift });
    wt.press(&d, &.{ key.shift, key.meta });
    try q.expect(&d, "", .{});
    wt.hold(&d, key.meta);
    click(&d);
    wt.let(&d, key.meta);
    wt.hold(&d, key.meta);
    d.server.focus.scroll(0, .{ .source = .wheel });
    wt.let(&d, key.meta);
    // Held for long.
    wt.hold(&d, key.meta);
    d.server.time += 700;
    wt.let(&d, key.meta);
    try q.expect(&d, "elsewhere", .{});
    wt.press(&d, &.{key.meta});
    try q.expect(&d, "key0", .{});
}

test "the panel shows the windows it names, and only those" {
    var d: Desk = try .init(testing.allocator, 800, 600, 120);
    defer d.deinit();
    var a: Person = undefined;
    try a.init(&d, 10, 10, 200, 100, 0xff0000);
    defer a.deinit();
    var b: Person = undefined;
    try b.init(&d, 60, 60, 200, 100, 0x00ff00);
    defer b.deinit();
    var q: Panel = undefined;
    try q.initAs(&d, 11);
    defer q.deinit();
    const f = &d.server.focus;
    const say = struct {
        fn say(x: *Panel, y: *Desk, numbers: []const u32) !void {
            try D.choose(&x.app.conn, x.id, .{ .bytes = std.mem.sliceAsBytes(numbers) });
            try x.app.sync(y);
        }
    }.say;
    // A number that is no window's, and the same one twice.
    try say(&q, &d, &.{ windowOf(&a).number, 9999, windowOf(&a).number });
    try testing.expectEqual(@as(usize, 1), f.choosing().?.count);
    try testing.expect(f.choosing().?.windows[0] == windowOf(&a));
    wt.press(&d, &.{28});
    try testing.expect(d.server.in_use == windowOf(&a));
    // None at all.
    try say(&q, &d, &.{9999});
    try testing.expect(f.choosing() == null);
    try say(&q, &d, &.{});
    try testing.expect(f.choosing() == null and !q.app.broken);
}

test "the panel hears of a press on anything else" {
    var d: Desk = try .init(testing.allocator, 400, 300, 120);
    defer d.deinit();
    var a: Person = undefined;
    try a.init(&d, 10, 10, 200, 100, 0xff0000);
    defer a.deinit();
    var q: Panel = undefined;
    try q.init(&d);
    defer q.deinit();
    const shell = try q.app.bind(p.zwlr_layer_shell_v1, 3);
    var bar: Plate = try .show(&q.app, &d, shell, .{ .size = .{ 0, 40 }, .on = 14, .zone = 40 });
    defer bar.deinit();
    q.len = 0;
    go(&d, 100, 290);
    click(&d);
    try q.expect(&d, "", .{});
    go(&d, 50, 50);
    click(&d);
    try q.expect(&d, "elsewhere", .{});
    go(&d, 350, 200);
    click(&d);
    try q.expect(&d, "elsewhere", .{});
}

test "only the panel gets the line, once" {
    var d: Desk = try .init(testing.allocator, 100, 80, 120);
    defer d.deinit();
    {
        var a: App = try .init(&d);
        defer a.deinit();
        _ = try a.bind(D, 1);
        try a.sync(&d);
        try testing.expect(std.mem.find(u8, t.reason_buf[0..t.reason_len], "no global") != null);
        try testing.expectEqual(@as(usize, 0), d.server.clients.items.len);
    }
    var a: Person = undefined;
    try a.init(&d, 10, 10, 40, 30, 0xff0000);
    defer a.deinit();
    const n = windowOf(&a).number;
    var q: Panel = undefined;
    try q.init(&d);
    {
        var other: App = try .init(&d);
        defer other.deinit();
        other.client.is_panel = true;
        _ = try other.bind(D, 1);
        try other.sync(&d);
        try testing.expect(std.mem.find(u8, t.reason_buf[0..t.reason_len], "a panel already") != null);
    }
    try testing.expect(d.server.shell != null);
    // It ends, and the next one is told all again.
    q.deinit();
    d.turn();
    try testing.expect(d.server.shell == null);
    var again: Panel = undefined;
    try again.init(&d);
    defer again.deinit();
    try again.expect(&d, "desks:0/6 {d}@0:1:: .", .{n});
    try testing.expect(!d.server.leaving);
    try D.leave(&again.app.conn, again.id);
    try again.app.sync(&d);
    try testing.expect(d.server.leaving);
    try D.set_count(&again.app.conn, again.id, 11);
    try again.app.sync(&d);
    try testing.expect(std.mem.find(u8, t.reason_buf[0..t.reason_len], "11 workspaces") != null);
}

test "the panel hears when a window lies on its dock, and when the mouse wants it" {
    var d: Desk = try .init(testing.allocator, 1000, 600, 120);
    defer d.deinit();
    const v = &d.server;
    var q: Panel = undefined;
    try q.initAs(&d, 5);
    defer q.deinit();
    q.len = 0;
    go(&d, 500, 300);
    try q.expect(&d, "", .{});
    // 200 wide in the middle, 64 high and 8 above the edge.
    const s = &q.app.conn;
    try D.dock(s, q.id, 400, 200, 72, 100, 80);
    try q.expect(&d, "dock- .", .{});
    try q.expect(&d, "", .{});
    var a: Person = undefined;
    try a.init(&d, 390, 400, 200, 100, 0xff0000);
    defer a.deinit();
    const w = windowOf(&a);
    const n = w.number;
    try q.expect(&d, "{d}@0:1:: .", .{n});
    // One unit over it, beside it, and just not.
    const high = w.place().height();
    const Spot = struct { x: i32, y: i32, on: bool };
    var before = false;
    for ([_]Spot{ .{ .x = 390, .y = 528 - high, .on = false }, .{ .x = 390, .y = 529 - high, .on = true }, .{ .x = 200, .y = 500, .on = false }, .{ .x = 201, .y = 500, .on = true }, .{ .x = 600, .y = 500, .on = false } }) |at| {
        w.x = at.x;
        w.y = at.y;
        v.changed();
        d.turn();
        if (at.on == before) try q.expect(&d, "", .{}) else try q.expect(&d, "dock{s} .", .{if (at.on) "+" else "-"});
        before = at.on;
    }
    w.x = 390;
    d.turn();
    try q.expect(&d, "dock+ .", .{});
    // Out of sight, or on another workspace, it is in nobody's way.
    try D.show_desktop(s, q.id, 1);
    try q.expect(&d, "desks:0/6bare {d}@0:0:: dock- .", .{n});
    try D.show_desktop(s, q.id, 0);
    try q.expect(&d, "desks:0/6 {d}@0:1:: dock+ .", .{n});

    // The mouse: called at the very edge, near until it is 100 away.
    go(&d, 20, 595);
    try q.expect(&d, "", .{});
    go(&d, 20, 596);
    try q.expect(&d, "dock+near .", .{});
    go(&d, 20, 500);
    try q.expect(&d, "", .{});
    // Something in the hand changes nothing.
    d.server.focus.button(v, v.time, 0x110, true);
    go(&d, 20, 300);
    try q.expect(&d, "elsewhere", .{});
    d.server.focus.button(v, v.time, 0x110, false);
    try q.expect(&d, "dock+ .", .{});
    go(&d, 20, 599);
    try q.expect(&d, "dock+near .", .{});
    // Moving it doesn't forget that.
    try D.dock(s, q.id, 0, 10, 72, 100, 80);
    try q.expect(&d, "dock-near .", .{});
    try D.dock(s, q.id, 400, 200, 72, 100, 80);
    try q.expect(&d, "dock+near .", .{});
    // Over a film nobody calls it.
    try p.xdg_toplevel.set_fullscreen(&a.app.conn, a.win.toplevel, 0);
    try wt.follow(&a, &d);
    try q.expect(&d, "{d}@0:9:: . dock+ .", .{n});
    go(&d, 20, 300);
    go(&d, 20, 599);
    try q.expect(&d, "", .{});
    // None any more.
    try D.dock(s, q.id, 0, 0, 0, 0, 0);
    try q.app.sync(&d);
    try p.xdg_toplevel.unset_fullscreen(&a.app.conn, a.win.toplevel);
    try wt.follow(&a, &d);
    try q.expect(&d, "{d}@0:1:: .", .{n});
    // Whatever it says, nothing breaks.
    for ([_]i32{ std.math.minInt(i32), std.math.maxInt(i32) }) |x| {
        try D.dock(s, q.id, x, std.math.maxInt(u32), std.math.maxInt(u32), std.math.maxInt(u32), std.math.maxInt(u32));
        try q.app.sync(&d);
        _ = v.yard();
    }
}

test "a panel that understands it hears where the wallpaper is bright, and again when that changes" {
    for ([_]u32{ 6, 7 }) |version| {
        var d: Desk = try .init(testing.allocator, 640, 360, 120);
        defer d.deinit();
        const s = &d.server.scene;
        var q: Panel = undefined;
        try q.initAs(&d, version);
        defer q.deinit();
        // Nothing is known of a desktop without a wallpaper.
        try testing.expectEqual(null, q.bright);
        q.len = 0;
        s.with_wall = true;
        for ([_]struct { u24, u32 }{ .{ 0xe8ecf0, 63 }, .{ 0x203040, 0 }, .{ 0x204060, 0 } }, 0..) |x, i| {
            s.wants.look.plain = x[0];
            s.wants.name = .plain;
            d.server.changed();
            q.bright = null;
            d.turn();
            try q.app.sync(&d);
            // The third is as dark as the second: nothing to say.
            try testing.expectEqual(if (version < 7 or i == 2) null else x[1], q.bright);
        }
        try testing.expect(!q.app.broken);
    }
}

test "new windows stay off the dock, those that fill the screen don't" {
    var d: Desk = try .init(testing.allocator, 1000, 600, 120);
    defer d.deinit();
    const v = &d.server;
    var q: Panel = undefined;
    try q.initAs(&d, 5);
    defer q.deinit();
    try D.dock(&q.app.conn, q.id, 400, 200, 72, 100, 80);
    try q.app.sync(&d);
    try testing.expectEqual(@as(i32, 600), v.work().y1);
    try testing.expectEqual(@as(i32, 520), v.yard().y1);
    var a: Person = undefined;
    try a.init(&d, 10, 10, 200, 100, 0xff0000);
    defer a.deinit();
    const w = windowOf(&a);
    const low = v.placeFor(w, .{ 300, 500 });
    try testing.expect(low[1] >= 0 and low[1] + 500 <= 520);
    // Too tall for that: from the top, as far as it goes.
    try testing.expectEqual(@as(i32, 0), v.placeFor(w, .{ 300, 560 })[1]);
    try p.xdg_toplevel.set_maximized(&a.app.conn, a.win.toplevel);
    try a.app.sync(&d);
    try testing.expectEqual(@as(i32, 600), v.placeOf(w).y1);
}

test "a dock at a side: a window covers it there, the mouse calls it there, and new windows keep off it" {
    for ([_]u32{ D.Side.left, D.Side.right }) |side| {
        var d: Desk = try .init(testing.allocator, 1000, 600, 120);
        defer d.deinit();
        const v = &d.server;
        const left = side == D.Side.left;
        var q: Panel = undefined;
        try q.initAs(&d, 9);
        defer q.deinit();
        go(&d, 500, 300);
        q.len = 0;
        const s = &q.app.conn;
        try D.dock_at(s, q.id, side, 150, 300, 72, 100, 80);
        try q.expect(&d, "dock- .", .{});
        try testing.expectEqual(@as(i32, if (left) 80 else 0), v.yard().x0);
        try testing.expectEqual(@as(i32, if (left) 1000 else 920), v.yard().x1);
        try testing.expectEqual(@as(i32, 600), v.yard().y1);
        // The corner belongs to what is there, a button of the panel mostly.
        const last: f64 = if (left) 1 else 999;
        go(&d, last, 40);
        try q.expect(&d, "", .{});
        go(&d, last, 100);
        try q.expect(&d, "dock-near .", .{});
        go(&d, if (left) 99 else 901, 300);
        try q.expect(&d, "", .{});
        go(&d, 500, 300);
        try q.expect(&d, "dock- .", .{});
        var a: Person = undefined;
        try a.init(&d, 390, 400, 200, 100, 0xff0000);
        defer a.deinit();
        const w = windowOf(&a);
        try q.expect(&d, "{d}@0:1:: .", .{w.number});
        w.x = if (left) 71 else 929 - w.place().width();
        w.y = 200;
        v.changed();
        d.turn();
        try q.expect(&d, "dock+ .", .{});
        w.x = if (left) 72 else 928 - w.place().width();
        d.turn();
        try q.expect(&d, "dock- .", .{});
        try D.dock_at(s, q.id, 3, 0, 1, 1, 1, 1);
        try q.app.sync(&d);
        try testing.expect(std.mem.find(u8, t.reason_buf[0..t.reason_len], "side 3") != null);
    }
}

test "two windows can be pinned: they stay in front whichever is in use, and only a film goes over them" {
    var d: Desk = try .init(testing.allocator, 1000, 600, 120);
    defer d.deinit();
    const v = &d.server;
    var people: [3]Person = undefined;
    for (&people, 0..) |*k, i| try k.init(&d, 10 + 20 * @as(i32, @intCast(i)), 10, 300, 200, 0xff0000);
    defer for (&people) |*k| k.deinit();
    const a = windowOf(&people[0]);
    const b = windowOf(&people[1]);
    const c = windowOf(&people[2]);
    var q: Panel = undefined;
    try q.initAs(&d, 10);
    defer q.deinit();
    const line = &q.app.conn;
    try q.expect(&d, "desks:0/6 way0 {d}@0:0:: {d}@0:0:: {d}@0:1:: .", .{ a.number, b.number, c.number });
    const top = struct {
        fn top(s: anytype) @TypeOf(s.windows.items[0]) {
            return s.windows.items[s.windows.items.len - 1];
        }
    }.top;

    // It comes up at once, but whoever writes goes on writing.
    try D.pin(line, q.id, a.number, 1);
    try q.expect(&d, "{d}@0:64:: .", .{a.number});
    try testing.expect(top(v) == a and v.in_use == c);
    v.raise(b);
    try testing.expect(top(v) == a and v.windows.items[1] == b and v.in_use == b);
    // Where both are, the mouse finds the pinned one.
    try testing.expect(v.pick(150, 100).?.surface == a.surface);

    // Among the pinned ones the order is as ever. A third stays as it is.
    try D.pin(line, q.id, b.number, 1);
    try D.pin(line, q.id, c.number, 1);
    try q.app.sync(&d);
    try testing.expect(a.pinned and b.pinned and !c.pinned);
    v.raise(a);
    v.raise(c);
    try testing.expect(v.windows.items[0] == c and v.windows.items[1] == b and top(v) == a);

    // A film is in front as long as it is in use, and hides the panel then.
    try p.xdg_toplevel.set_fullscreen(&people[2].app.conn, people[2].win.toplevel, 0);
    try people[2].app.sync(&d);
    try testing.expect(top(v) == c);
    v.raise(b);
    try testing.expect(v.windows.items[0] == c and top(v) == b);
    v.raise(c);
    try testing.expect(top(v) == c);
    try p.xdg_toplevel.unset_fullscreen(&people[2].app.conn, people[2].win.toplevel);
    try people[2].app.sync(&d);
    try testing.expect(v.windows.items[0] == c);

    // Out of the way and back it is still pinned; let go, it is like any other.
    v.minimize(b);
    v.raise(b);
    v.raise(c);
    try testing.expect(b.pinned and v.windows.items[0] == c);
    try D.pin(line, q.id, b.number, 0);
    try q.app.sync(&d);
    v.raise(c);
    try testing.expect(v.windows.items[0] == b and v.windows.items[1] == c and top(v) == a);

    // Another one opens under the pinned one, and when it goes the one used before has the keys, not the highest.
    var late: Person = undefined;
    try late.init(&d, 40, 40, 100, 100, 0xff00);
    try testing.expect(top(v) == a and v.windows.items[2] == windowOf(&late) and v.in_use == windowOf(&late));
    late.deinit();
    d.turn();
    try testing.expect(v.in_use == c);
    try t.checkWindows(&d);
}

test "a dialog of a pinned window is in front with it, and a closed one is pinned no more" {
    var d: Desk = try .init(testing.allocator, 1000, 600, 120);
    defer d.deinit();
    const v = &d.server;
    var people: [3]Person = undefined;
    for (&people, 0..) |*k, i| try k.init(&d, 10 + 20 * @as(i32, @intCast(i)), 10, 300, 200, 0xff0000);
    defer for (&people) |*k| k.deinit();
    const a = windowOf(&people[0]);
    const b = windowOf(&people[1]);
    const c = windowOf(&people[2]);
    v.pin(a, true);
    // `b` turns out to be a dialog of it.
    b.over = a;
    v.join(b);
    try testing.expect(v.windows.items[0] == c);
    v.raise(b);
    v.raise(c);
    try testing.expect(v.windows.items[0] == c and v.windows.items[1] == a and v.windows.items[2] == b);
    // Asked for the dialog, its window is meant.
    v.pin(b, false);
    try testing.expect(!a.pinned and !b.pinned);
    v.pin(b, true);
    try testing.expect(a.pinned and !b.pinned);
    b.over = null;
    v.hide(a);
    try testing.expect(!a.pinned);
    v.show(a);
    v.raise(c);
    try testing.expect(v.windows.items[2] == c);
}

test "a window can be on every workspace: it comes along, and whoever works there has the keys" {
    var d: Desk = try .init(testing.allocator, 1000, 600, 120);
    defer d.deinit();
    const v = &d.server;
    var people: [3]Person = undefined;
    for (&people, 0..) |*k, i| try k.init(&d, 10 + 20 * @as(i32, @intCast(i)), 10, 300, 200, 0xff0000);
    defer for (&people) |*k| k.deinit();
    const film = windowOf(&people[0]);
    const text = windowOf(&people[1]);
    const other = windowOf(&people[2]);
    var q: Panel = undefined;
    try q.initAs(&d, 10);
    defer q.deinit();
    const line = &q.app.conn;
    try q.app.sync(&d);
    try D.move_to(line, q.id, text.number, 1);
    try D.move_to(line, q.id, other.number, 2);
    v.raise(film);
    try q.app.sync(&d);
    q.len = 0;
    try D.everywhere(line, q.id, film.number, 1);
    try q.expect(&d, "{d}@0:129:: .", .{film.number});

    // It is seen on the next one, but the keys go to the window that was used there.
    try D.go(line, q.id, 1);
    try q.app.sync(&d);
    try testing.expect(v.visible(film) and v.visible(text) and film.desk == 1);
    try testing.expect(v.in_use == text);
    // Where it was used last itself, it has them again.
    v.goTo(0);
    try testing.expect(v.in_use == film);
    v.goTo(1);
    v.raise(film);
    v.goTo(2);
    try testing.expect(v.in_use == other);
    v.goTo(1);
    try testing.expect(v.in_use == film);
    // One on an empty workspace.
    v.goTo(4);
    try testing.expect(v.in_use == film);
    // A window that is brought up elsewhere takes it there.
    v.raise(other);
    try testing.expect(v.desk == 2 and film.desk == 2);
    try t.checkWindows(&d);

    // Its dialogs are where it is, and so is one that is given to it.
    text.over = film;
    v.join(text);
    v.goTo(3);
    try testing.expect(v.visible(text) and v.visible(film));
    try t.checkWindows(&d);
    text.over = null;
    v.join(text);
    v.goTo(0);
    try testing.expect(!v.visible(text) and v.visible(film));

    // Moved to one, it is only there. Let go, it stays where it is seen.
    try D.move_to(line, q.id, film.number, 0);
    try q.app.sync(&d);
    try testing.expect(!film.everywhere and film.desk == 0);
    v.goTo(1);
    try testing.expect(!v.visible(film));
    try D.everywhere(line, q.id, film.number, 1);
    try q.app.sync(&d);
    try testing.expect(v.visible(film));
    try D.everywhere(line, q.id, film.number, 0);
    try q.app.sync(&d);
    v.goTo(0);
    try testing.expect(!v.visible(film) and film.desk == 1);
    // Fewer workspaces, and a window that is closed.
    v.everywhere(film, true);
    v.goTo(5);
    v.setDesks(2);
    try testing.expect(film.desk == 1 and v.desk == 1);
    try t.checkWindows(&d);
    v.hide(film);
    try testing.expect(!film.everywhere);
    v.show(film);
}

/// A square of one colour in a file, as the panel gives an icon.
fn iconFile(color: u32, count: usize) !zui.wl.Fd {
    const fd: zui.os.sys.fd_t = @intCast(try zui.os.sys.check(std.os.linux.memfd_create("icon", 0)));
    errdefer zui.os.sys.close(fd);
    const pixels = try testing.allocator.alloc(u32, count);
    defer testing.allocator.free(pixels);
    @memset(pixels, color);
    const bytes = std.mem.sliceAsBytes(pixels);
    try testing.expectEqual(bytes.len, try zui.os.sys.check(std.os.linux.write(fd, bytes.ptr, bytes.len)));
    return @fromBackingInt(fd);
}

test "the panel gives the icons of the apps, and a bad one ends only the panel" {
    var d: Desk = try .init(testing.allocator, 1000, 600, 120);
    defer d.deinit();
    const icons = &d.server.scene.icons;
    {
        var q: Panel = undefined;
        try q.initAs(&d, 10);
        defer q.deinit();
        const line = &q.app.conn;
        try D.icon(line, q.id, "files", 8, try iconFile(0xff112233, 64));
        try q.app.sync(&d);
        try testing.expect(!q.app.broken and try icons.at("notes", 8) == null);
        try testing.expectEqual(0xff112233, (try icons.at("files", 8)).?.picture.pixels[9]);
        // Smaller, it is still that colour.
        const small = (try icons.at("files", 4)).?;
        try testing.expect(small.picture.width == 4 and small.picture.pixels[5] == 0xff112233);
        // A new one takes the place of the old one.
        try D.icon(line, q.id, "files", 4, try iconFile(0xff445566, 16));
        try q.app.sync(&d);
        try testing.expectEqual(0xff445566, (try icons.at("files", 4)).?.picture.pixels[5]);
        // The first ones make room when there are too many.
        for (0..68) |i| {
            var name: [8]u8 = undefined;
            try D.icon(line, q.id, try std.fmt.bufPrint(&name, "app{d}", .{i}), 1, try iconFile(0xff000000, 1));
            try q.app.sync(&d);
        }
        try testing.expect(icons.all.items.len == 64 and try icons.at("files", 4) == null and try icons.at("app67", 1) != null and try icons.at("app4", 1) != null);
    }
    d.turn();
    for ([_]struct { u32, usize, []const u8 }{ .{ 0, 1, "side 0" }, .{ 257, 1, "side 257" }, .{ 8, 63, "shorter than it says" } }) |bad| {
        var q: Panel = undefined;
        try q.initAs(&d, 10);
        defer q.deinit();
        try D.icon(&q.app.conn, q.id, "bad", bad[0], try iconFile(0xff000000, bad[1]));
        try q.app.sync(&d);
        for (icons.all.items) |*i| try testing.expect(!std.mem.eql(u8, i.app, "bad"));
        try testing.expect(std.mem.find(u8, t.reason_buf[0..t.reason_len], bad[2]) != null);
        d.turn();
    }
}
