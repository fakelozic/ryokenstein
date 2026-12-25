//! Where a buffer is behind: a few rectangles, and one around all of them when they get many.

const std = @import("std");
const Rect = @import("pipe.zig").Rect;

pub const Behind = struct {
    buf: [most]Rect = undefined,
    len: usize = 0,

    /// PipeWire takes 16 at a time.
    pub const most = 16;

    pub fn rects(b: *const Behind) []const Rect {
        return b.buf[0..b.len];
    }
    pub fn clear(b: *Behind) void {
        b.len = 0;
    }
    pub fn all(b: *Behind, w: u32, h: u32) void {
        b.buf[0] = .{ .x = 0, .y = 0, .w = @intCast(w), .h = @intCast(h) };
        b.len = 1;
    }
    pub fn add(b: *Behind, r: Rect) void {
        if (r.w <= 0 or r.h <= 0) return;
        for (b.rects()) |x| if (holds(x, r)) return;
        // What it covers goes.
        var n: usize = 0;
        for (b.rects()) |x| if (!holds(r, x)) {
            b.buf[n] = x;
            n += 1;
        };
        b.len = n;
        if (b.len == most) {
            var one = r;
            for (b.rects()) |x| one = around(one, x);
            b.buf[0] = one;
            b.len = 1;
            return;
        }
        b.buf[b.len] = r;
        b.len += 1;
    }
    pub fn addAll(b: *Behind, other: *const Behind) void {
        for (other.rects()) |r| b.add(r);
    }
};

fn holds(a: Rect, b: Rect) bool {
    return b.x >= a.x and b.y >= a.y and b.x + b.w <= a.x + a.w and b.y + b.h <= a.y + a.h;
}
fn around(a: Rect, b: Rect) Rect {
    const x = @min(a.x, b.x);
    const y = @min(a.y, b.y);
    return .{ .x = x, .y = y, .w = @max(a.x + a.w, b.x + b.w) - x, .h = @max(a.y + a.h, b.y + b.h) - y };
}

test "nothing that was added is ever left out" {
    const t = std.testing;
    var random = std.Random.DefaultPrng.init(7);
    const rnd = random.random();
    for (0..2000) |_| {
        var want: [40][40]bool = @splat(@splat(false));
        var b: Behind = .{};
        for (0..rnd.uintLessThan(usize, 40)) |_| {
            const x = rnd.uintLessThan(u8, 40);
            const y = rnd.uintLessThan(u8, 40);
            const r: Rect = .{ .x = x, .y = y, .w = rnd.uintLessThan(u8, 41 - x), .h = rnd.uintLessThan(u8, 41 - y) };
            b.add(r);
            for (want[y..][0..@intCast(r.h)]) |*row| @memset(row[x..][0..@intCast(r.w)], true);
        }
        for (b.rects()) |r| {
            try t.expect(r.w > 0 and r.h > 0 and r.x + r.w <= 40 and r.y + r.h <= 40);
            for (want[@intCast(r.y)..][0..@intCast(r.h)]) |*row| @memset(row[@intCast(r.x)..][0..@intCast(r.w)], false);
        }
        for (want) |row| for (row) |left| try t.expect(!left);
    }
}
