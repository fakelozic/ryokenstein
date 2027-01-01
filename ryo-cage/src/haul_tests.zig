//! Dragging from one app to another (haul.zig), as the two apps see it.

const std = @import("std");
const zui = @import("zui");
const p = zui.wl.protocol;
const testing = std.testing;
const t = @import("tests.zig");
const Desk = t.Desk;
const Paper = t.Paper;
const input = @import("input_tests.zig");
const Person = input.Person;
const go = input.go;
const Haul = @import("haul.zig").Haul;
const left = 0x110;
const right = 0x111;

fn button(d: *Desk, code: u32, down: bool) void {
    d.server.focus.button(&d.server, 0, code, down);
}
fn key(d: *Desk, code: u32, down: bool) void {
    d.server.focus.key(&d.server, 0, code, down);
}

/// Presses on it, and starts to drag two kinds of text. `can`: null for an app that doesn't say.
fn take(k: *Person, d: *Desk, can: ?u32, icon: u32) !u32 {
    button(d, left, true);
    try k.app.sync(d);
    const c = &k.app.conn;
    const source = try p.wl_data_device_manager.create_data_source(c, k.hands.manager);
    try p.wl_data_source.offer(c, source, "text/plain");
    try p.wl_data_source.offer(c, source, "text/html");
    if (can) |x| try p.wl_data_source.set_actions(c, source, x);
    try p.wl_data_device.start_drag(c, k.hands.device, source, k.win.surface, icon, k.hands.press);
    return source;
}

const Two = struct {
    d: Desk,
    a: Person = undefined,
    b: Person = undefined,

    fn init(q: *Two) !void {
        q.d = try .init(testing.allocator, 200, 100, 120);
        try q.a.init(&q.d, 0, 0, 80, 80, 0x112233);
        try q.b.init(&q.d, 100, 0, 80, 80, 0x445566);
        go(&q.d, 20, 20);
        try q.a.hands.forget(&q.d);
        try q.b.hands.forget(&q.d);
    }
    fn deinit(q: *Two) void {
        q.a.deinit();
        q.b.deinit();
        q.d.deinit();
    }
    fn forget(q: *Two) !void {
        try q.a.hands.forget(&q.d);
        try q.b.hands.forget(&q.d);
    }
    fn wants(q: *Two, kind: ?[]const u8, can: u32, first: u32) !void {
        const c = &q.b.app.conn;
        try p.wl_data_offer.accept(c, q.b.hands.dragged, q.b.hands.dragged_at, kind);
        try p.wl_data_offer.set_actions(c, q.b.hands.dragged, can, first);
        try q.b.app.sync(&q.d);
    }
    fn shape(q: *Two) @import("cursor.zig").Kind {
        return q.d.server.focus.cursor.kind;
    }
};

test "something is dragged to another app, which takes it" {
    var q: Two = undefined;
    try q.init();
    defer q.deinit();
    const d = &q.d;
    const a = &q.a.hands;
    const b = &q.b.hands;
    _ = try take(&q.a, d, 3, 0);
    // Its own mouse leaves it, and it is the first to be shown what hangs there.
    try a.expect(d, "press110 . paste-nothing keys{d}:0 mods0/0 off{d} . text/plain text/html can3 over{d}:20,20", .{ q.a.win.surface, q.a.win.surface, q.a.win.surface });
    try testing.expectEqual(.no_drop, q.shape());
    go(d, 90, 20);
    try a.expect(d, "gone target-", .{});
    go(d, 120, 30);
    try b.expect(d, "nokeys{d} text/plain text/html can3 over{d}:20,30", .{ q.b.win.surface, q.b.win.surface });
    try q.wants("text/plain", 3, 1);
    try a.expect(d, "target-text/plain will1", .{});
    try b.expect(d, "does1", .{});
    try testing.expectEqual(.copy, q.shape());
    go(d, 125, 30);
    try b.expect(d, "at:25,30", .{});
    // Shift asks for a move, Ctrl for a copy. The app with the keys hears of them too.
    key(d, 42, true);
    try b.expect(d, "does2", .{});
    try testing.expectEqual(.fist, q.shape());
    key(d, 42, false);
    try b.expect(d, "does1", .{});
    // It may look at it before it is dropped.
    const early = try input.paste(&q.b, b.dragged, "text/html");
    try b.expect(d, "", .{});
    try a.app.sync(d);
    try testing.expect(std.mem.endsWith(u8, std.mem.trimEnd(u8, a.buf[0..a.len], " "), "send-text/html"));
    try input.expectRead(early, "hello");
    a.len = 0;

    button(d, left, false);
    try b.expect(d, "drop on{d}:25,30 .", .{q.b.win.surface});
    try a.expect(d, "dropped", .{});
    const good = try input.paste(&q.b, b.dragged, "text/plain");
    try b.expect(d, "", .{});
    try a.expect(d, "send-text/plain", .{});
    try input.expectRead(good, "hello");
    try p.wl_data_offer.finish(&q.b.app.conn, b.dragged);
    try p.wl_data_offer.destroy(&q.b.app.conn, b.dragged);
    try b.expect(d, "", .{});
    try a.expect(d, "finished", .{});
    try testing.expectEqualStrings("", t.reason_buf[0..t.reason_len]);
}

test "nobody takes it: beside the windows, not wanted, Escape, and nothing in common" {
    var q: Two = undefined;
    try q.init();
    defer q.deinit();
    const d = &q.d;
    const a = &q.a.hands;
    const b = &q.b.hands;
    const Way = enum { beside, unwanted, escape, nothing_in_common, refused, source_gone, lock };
    for (std.enums.values(Way)) |way| {
        go(d, 20, 20);
        try q.forget();
        const source = try take(&q.a, d, 2, 0);
        try q.a.app.sync(d);
        go(d, 120, 30);
        try q.forget();
        var left_out = false;
        switch (way) {
            .beside => {
                try q.wants("text/plain", 2, 2);
                go(d, 90, 30);
                try b.expect(d, "does2 gone", .{});
            },
            .unwanted => {},
            .escape => {
                try q.wants("text/plain", 2, 2);
                key(d, 1, true);
                key(d, 1, false);
                // The app doesn't hear of the key.
                try b.expect(d, "does2 gone", .{});
            },
            // It can only be copied there, and only be moved here.
            .nothing_in_common => try q.wants("text/plain", 1, 1),
            .refused => {
                try q.wants("text/plain", 2, 2);
                try q.wants(null, 2, 2);
            },
            .source_gone => {
                try p.wl_data_source.destroy(&q.a.app.conn, source);
                try q.a.app.sync(d);
                try testing.expect(d.server.focus.haul == null);
                left_out = true;
            },
            .lock => d.server.focus.captureBegan(&d.server),
        }
        button(d, left, false);
        try q.a.app.sync(d);
        try testing.expect(d.server.focus.haul == null);
        try testing.expect((std.mem.find(u8, a.buf[0..a.len], "cancelled") != null) != left_out);
        try testing.expect(std.mem.find(u8, a.buf[0..a.len], "dropped") == null);
        try testing.expectEqual(.arrow, q.shape());
        // What it was offered means nothing any more.
        const late = try input.paste(&q.b, b.dragged, "text/plain");
        try q.b.app.sync(d);
        try q.a.app.sync(d);
        try testing.expect(std.mem.find(u8, a.buf[0..a.len], "send") == null);
        try input.expectRead(late, "");
        try p.wl_data_offer.destroy(&q.b.app.conn, b.dragged);
    }
    try testing.expectEqualStrings("", t.reason_buf[0..t.reason_len]);
}

test "a drop that is never finished comes to nothing, and an app may end at any time" {
    const Way = enum { destroyed, taker_ends, giver_ends_held, giver_ends_dropped };
    for (std.enums.values(Way)) |way| {
        var q: Two = undefined;
        try q.init();
        var ended: enum { none, a, b } = .none;
        defer {
            if (ended != .a) q.a.deinit();
            if (ended != .b) q.b.deinit();
            q.d.deinit();
        }
        const d = &q.d;
        _ = try take(&q.a, d, 1, 0);
        try q.a.app.sync(d);
        go(d, 120, 30);
        try q.forget();
        try q.wants("text/plain", 1, 1);
        try q.forget();
        if (way == .giver_ends_held) {
            q.a.deinit();
            ended = .a;
            d.turn();
            try q.b.hands.expect(d, "gone paste-nothing keys{d}:0 mods0/0", .{q.b.win.surface});
            button(d, left, false);
        } else button(d, left, false);
        try testing.expect(d.server.focus.haul == null);
        if (way != .giver_ends_held) try q.a.hands.expect(d, "dropped", .{});
        switch (way) {
            .destroyed => {
                try p.wl_data_offer.destroy(&q.b.app.conn, q.b.hands.dragged);
                try q.b.app.sync(d);
                try q.a.hands.expect(d, "cancelled", .{});
            },
            .taker_ends => {
                q.b.deinit();
                ended = .b;
                d.turn();
                try q.a.app.sync(d);
                try testing.expect(std.mem.find(u8, q.a.hands.buf[0..q.a.hands.len], "cancelled") != null);
            },
            .giver_ends_dropped => {
                q.a.deinit();
                ended = .a;
                d.turn();
                const nobody = try input.paste(&q.b, q.b.hands.dragged, "text/plain");
                try p.wl_data_offer.finish(&q.b.app.conn, q.b.hands.dragged);
                try q.b.app.sync(d);
                try input.expectRead(nobody, "");
            },
            .giver_ends_held => {},
        }
    }
}

test "only with a button that is down, one thing at a time, and what an app keeps for itself" {
    var q: Two = undefined;
    try q.init();
    defer q.deinit();
    const d = &q.d;
    const a = &q.a.hands;
    // Without a source only the app itself hears of it.
    button(d, left, true);
    try q.a.app.sync(d);
    try p.wl_data_device.start_drag(&q.a.app.conn, a.device, 0, q.a.win.surface, 0, a.press);
    try q.forget();
    go(d, 120, 30);
    try q.b.hands.expect(d, "", .{});
    try testing.expectEqual(.no_drop, q.shape());
    // A second one meanwhile is called off, and the first goes on. Another button doesn't end it.
    const second = try p.wl_data_device_manager.create_data_source(&q.a.app.conn, a.manager);
    try p.wl_data_device.start_drag(&q.a.app.conn, a.device, second, q.a.win.surface, 0, a.press);
    try a.expect(d, "gone cancelled", .{});
    button(d, right, true);
    button(d, right, false);
    try testing.expect(d.server.focus.haul != null);
    go(d, 30, 30);
    button(d, left, false);
    try a.expect(d, "over{d}:30,30-alone drop on{d}:30,30 .", .{ q.a.win.surface, q.a.win.surface });
    // The other app never had the mouse.
    const source = try p.wl_data_device_manager.create_data_source(&q.b.app.conn, q.b.hands.manager);
    try p.wl_data_device.start_drag(&q.b.app.conn, q.b.hands.device, source, q.b.win.surface, 0, a.press);
    try q.b.hands.expect(d, "cancelled", .{});
    try testing.expect(d.server.focus.haul == null);
    try testing.expectEqualStrings("", t.reason_buf[0..t.reason_len]);
}

test "a key pressed after the button may start it too, but nothing from before, nor from the future" {
    var q: Two = undefined;
    try q.init();
    defer q.deinit();
    const d = &q.d;
    const a = &q.a.hands;
    button(d, left, true);
    button(d, left, false);
    const before = d.server.serial;
    button(d, left, true);
    const shift = 42;
    key(d, shift, true);
    try q.a.app.sync(d);
    // What GTK and Qt name: the last thing they heard.
    const last = d.server.serial;
    for ([_]u32{ before, last + 1, before -% 0x7fffffff, last }) |serial| {
        try testing.expect(d.server.focus.haul == null);
        const source = try p.wl_data_device_manager.create_data_source(&q.a.app.conn, a.manager);
        try p.wl_data_source.set_actions(&q.a.app.conn, source, 3);
        try p.wl_data_device.start_drag(&q.a.app.conn, a.device, source, q.a.win.surface, 0, serial);
        try q.a.app.sync(d);
    }
    try testing.expectEqual(@as(u32, 2), d.server.focus.haul.?.keys);
    button(d, left, false);
    key(d, shift, false);
}

test "its picture hangs at the mouse, over everything, and is gone with the drag" {
    var q: Two = undefined;
    try q.init();
    defer q.deinit();
    const d = &q.d;
    var paper: Paper = try .init(&q.a.app, 10, 10, t.xrgb, 0xff0000);
    defer paper.deinit();
    const c = &q.a.app.conn;
    const icon = try p.wl_compositor.create_surface(c, q.a.app.compositor);
    _ = try take(&q.a, d, 1, icon);
    try p.wl_surface.attach(c, icon, paper.buffer, 0, 0);
    try p.wl_surface.offset(c, icon, 4, -6);
    try p.wl_surface.damage_buffer(c, icon, 0, 0, 10, 10);
    try p.wl_surface.commit(c, icon);
    try q.a.app.sync(d);
    d.turn();
    try testing.expectEqual(@as(u32, 0xff0000), d.at(24, 14) & 0xffffff);
    try testing.expectEqual(@as(u32, 0x112233), d.at(23, 14) & 0xffffff);
    go(d, 120, 30);
    d.turn();
    try testing.expectEqual(@as(u32, 0xff0000), d.at(133, 33) & 0xffffff);
    try testing.expectEqual(@as(u32, 0x112233), d.at(24, 14) & 0xffffff);
    try d.checkRedraw();
    button(d, left, false);
    d.turn();
    try testing.expectEqual(@as(u32, 0x445566), d.at(133, 33) & 0xffffff);
    try d.checkRedraw();
}

test "what Shift or Ctrl asked for stays after the drop, whatever the app says again" {
    for ([_]struct { u32, u32, u32 }{ .{ 42, 2, 1 }, .{ 29, 1, 2 } }) |c| {
        const held, const does, const first = c;
        var q: Two = undefined;
        try q.init();
        defer q.deinit();
        const d = &q.d;
        _ = try take(&q.a, d, 3, 0);
        try q.forget();
        go(d, 120, 30);
        try q.forget();
        try q.wants("text/plain", 3, first);
        try q.forget();
        key(d, held, true);
        try q.b.hands.expect(d, "does{d}", .{does});
        button(d, left, false);
        key(d, held, false);
        try q.forget();
        // GTK says it at every step, its first choice always the same one. Nothing changes for either.
        try q.wants("text/plain", 3, first);
        try q.b.hands.expect(d, "", .{});
        try q.a.hands.expect(d, "", .{});
        try p.wl_data_offer.finish(&q.b.app.conn, q.b.hands.dragged);
        try q.b.hands.expect(d, "", .{});
        try q.a.hands.expect(d, "finished", .{});
        try testing.expectEqualStrings("", t.reason_buf[0..t.reason_len]);
    }
}
