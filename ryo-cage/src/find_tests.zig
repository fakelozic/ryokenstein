//! The pointer that gets large when the mouse is shaken (`find.zig`).

const std = @import("std");
const testing = std.testing;
const cursor = @import("cursor.zig");
const find = @import("find.zig");
const Desk = @import("tests.zig").Desk;
const input = @import("input_tests.zig");
/// The left button, as the kernel calls it.
const left = 0x110;

/// The hand goes `by` in every step of 8 ms, and back after `each` of them.
fn sway(d: *Desk, by: [2]f64, each: usize, steps: usize) void {
    for (0..steps) |n| {
        const back: f64 = if (n / each % 2 == 1) -1 else 1;
        d.server.time +%= 8;
        d.server.movePointer(d.server.time, .{ by[0] * back, by[1] * back });
        d.turn();
    }
}

fn wait(d: *Desk, ms: u32) void {
    for (0..ms / 8) |_| {
        d.server.time +%= 8;
        d.turn();
    }
}

fn wide(d: *Desk) !u32 {
    return (try d.server.cursorImage()).?.width;
}

test "a shaken mouse makes the pointer large, and it gets small again by itself" {
    var d: Desk = try .init(testing.allocator, 600, 400, 120);
    defer d.deinit();
    const v = &d.server;
    input.go(&d, 300, 200);
    d.rest();
    const usual = try wide(&d);
    try testing.expectEqual(null, v.find.due(v.time));
    sway(&d, .{ 20, 5 }, 7, 70);
    wait(&d, 240);
    try testing.expectEqual(usual * find.most, try wide(&d));
    // The tip stays where it clicks: at the same part of the picture.
    const tip = (try v.cursorImage()).?.tip;
    const small = (try v.cursors.get(v.gpa, .arrow, 0)).tip;
    for (tip, small) |a, b| try testing.expect(@abs(a - b * find.most) <= find.most / 2);
    // Nothing else is drawn in between while it only waits, and then it goes back without anybody moving.
    try testing.expect(v.due(v.time).? > 0);
    wait(&d, find.stays + 400);
    try testing.expectEqual(usual, try wide(&d));
    try testing.expectEqual(null, v.find.due(v.time));
    // Nothing of it is kept.
    try testing.expect(v.find.large == null and v.find.now == null and !v.find.moving(v));
    // On the way it has sizes in between, one after the other.
    var was = usual;
    sway(&d, .{ 20, 5 }, 7, 42);
    for (0..30) |_| {
        sway(&d, .{ 20, 5 }, 7, 1);
        const now = try wide(&d);
        try testing.expect(now >= was);
        was = now;
    }
    try testing.expectEqual(usual * find.most, was);
}

test "going somewhere, a circle, a trembling hand and work with a button down aren't a shake" {
    var d: Desk = try .init(testing.allocator, 600, 400, 120);
    defer d.deinit();
    const v = &d.server;
    input.go(&d, 300, 200);
    d.rest();
    // Far, one way.
    sway(&d, .{ 40, 10 }, 1000, 120);
    wait(&d, 1000);
    try testing.expectEqual(1, v.find.drawn);
    // There and back, as one does between two places.
    sway(&d, .{ 20, 0 }, 40, 160);
    wait(&d, 1000);
    try testing.expectEqual(1, v.find.drawn);
    // One circle in less than a second.
    for (0..90) |n| {
        const turn = @as(f64, @floatFromInt(n)) / 90 * 2 * std.math.pi;
        v.time +%= 8;
        v.movePointer(v.time, .{ 12 * @cos(turn), 12 * @sin(turn) });
        d.turn();
    }
    try testing.expectEqual(1, v.find.drawn);
    wait(&d, 1000);
    // A few units there and back.
    sway(&d, .{ 4, 2 }, 5, 200);
    try testing.expectEqual(1, v.find.drawn);
    wait(&d, 1000);
    // Scribbling with a brush.
    v.focus.button(v, v.time, left, true);
    sway(&d, .{ 20, 5 }, 7, 100);
    v.focus.button(v, v.time, left, false);
    d.turn();
    try testing.expectEqual(1, v.find.drawn);
    // What was done with the button doesn't count afterwards.
    sway(&d, .{ 20, 5 }, 7, 7);
    try testing.expectEqual(1, v.find.drawn);
}

test "the pointer stays as it is when the switch is off, and jumps without motion" {
    var d: Desk = try .init(testing.allocator, 600, 400, 120);
    defer d.deinit();
    const v = &d.server;
    input.go(&d, 300, 200);
    d.rest();
    v.find.on = false;
    sway(&d, .{ 20, 5 }, 7, 100);
    try testing.expectEqual(1, v.find.drawn);
    v.find.on = true;
    v.scene.style.motion.on = false;
    var seen: [2]bool = @splat(false);
    for (0..100) |_| {
        sway(&d, .{ 20, 5 }, 7, 1);
        seen[@intFromBool(v.find.drawn == find.most)] = true;
        try testing.expect(v.find.drawn == 1 or v.find.drawn == find.most);
    }
    // Switched off while it is large: it goes at once.
    v.find.on = false;
    wait(&d, 16);
    try testing.expectEqual(1, v.find.drawn);
}

test "a pointer made smaller keeps its colours and its edge, at every size" {
    const gpa = testing.allocator;
    for (std.enums.values(cursor.Body)) |body| {
        var large: cursor.Image = try .drawLarge(gpa, .arrow, body, 480);
        defer large.deinit(gpa);
        for (0..16) |n| {
            const part = 0.25 + @as(f32, @floatFromInt(n)) / 20;
            var c = try large.smaller(gpa, part);
            defer c.deinit(gpa);
            var whole: usize = 0;
            for (c.pixels) |pixel| {
                const a = pixel >> 24;
                whole += @intFromBool(a == 255);
                // No colour is brighter than what is seen of it: otherwise it glows at its edge.
                for ([_]u5{ 0, 8, 16 }) |by| try testing.expect(pixel >> by & 0xff <= a + 1);
            }
            try testing.expect(whole > 30);
            for (0..c.width) |i| for ([_]usize{ i, i * c.width, i * c.width + c.width - 1, (c.width - 1) * c.width + i }) |at| try testing.expect(c.pixels[at] >> 24 < 8);
        }
        var same = try large.smaller(gpa, 1);
        defer same.deinit(gpa);
        try testing.expectEqualSlices(u32, large.pixels, same.pixels);
    }
}
