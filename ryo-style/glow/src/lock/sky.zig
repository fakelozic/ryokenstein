//! What lies behind the words: the wallpaper, and how bright it is. The light is the answer: low while it is locked, up
//! with every letter, down when the password was wrong, over everything when it was right.
//!
//! No picture is painted again for that. Some that differ only in their light lie over each other, and it is only said
//! how much of each is seen (`wp_alpha_modifier_v1`): the window program does the rest on the graphics card.

const std = @import("std");
const zui = @import("zui");
const sys = zui.os.sys;
const walls = @import("walls");
const Pictures = @import("../settings/pictures.zig").Pictures;

pub const most = 4;

pub const Kind = enum {
    /// Afterglow: its light itself reaches higher.
    glow,
    /// Any other painted one gets darker and brighter as it is.
    painted,
    /// A photo, or one that is always dark: the words on it are white, and a shade lies under them.
    photo,

    pub fn of(name: []const u8) Kind {
        return switch (walls.Name.of(name) orelse return .photo) {
            .afterglow => .glow,
            .glow, .dawn, .side, .two, .deep => .painted,
            .horizon, .fold, .rim, .plain, .still => .photo,
        };
    }
    pub fn pictures(k: Kind) usize {
        return if (k == .glow) reaches.len else 2;
    }
};

/// How far up the light reaches in each picture of the glow, the lowest first.
const reaches = [most]f32{ 0.5, 0.78, 1.1, 1.9 };

pub const Side = enum { left, middle };

pub const Wish = struct {
    kind: Kind,
    name: [256]u8 = @splat(0),
    look: walls.Look,
    /// Where the words are.
    side: Side = .left,

    pub fn of(name: []const u8, look: walls.Look, side: Side) Wish {
        var w: Wish = .{ .kind = .of(name), .look = look, .side = side };
        const n = @min(name.len, w.name.len);
        @memcpy(w.name[0..n], name[0..n]);
        return w;
    }
    fn slice(w: *const Wish) []const u8 {
        return std.mem.sliceTo(&w.name, 0);
    }
};

/// How much of each picture is seen at this light, the lowest first. Each lies over those before it.
pub fn seen(kind: Kind, light: f32) [most]f32 {
    var out: [most]f32 = @splat(0);
    if (kind != .glow) {
        out[0] = 1;
        out[1] = std.math.clamp(if (kind == .photo) 0.12 + 0.68 * light else 0.3 + 0.62 * light, 0, 1);
        return out;
    }
    const l = std.math.clamp(light, reaches[0], reaches[most - 1]);
    var i: usize = 0;
    while (i + 2 < most and l > reaches[i + 1]) i += 1;
    out[i] = 1;
    out[i + 1] = (l - reaches[i]) / (reaches[i + 1] - reaches[i]);
    return out;
}

/// Paints one of its pictures.
pub fn paint(gpa: std.mem.Allocator, env: sys.Environ, wish: *const Wish, which: usize, pixels: []u32, width: u32, height: u32) void {
    var look = wish.look;
    if (wish.kind == .glow) {
        look.reach = reaches[which];
        return walls.paint(pixels, width, height, .afterglow, &look);
    }
    if (which == 0) @memset(pixels, 0xff000000) else if (!Pictures.into(gpa, env, wish.slice(), &look, pixels, width, height)) {
        // A photo that is gone: ours, and the words on it are read as well.
        walls.paint(pixels, width, height, .afterglow, &look);
    }
    if (wish.kind == .photo) shade(pixels, width, height, wish.side);
}

/// Lies under white words, and doesn't get brighter with the picture: so it is in both of them.
fn shade(pixels: []u32, width: u32, height: u32, side: Side) void {
    const ink = [3]f32{ 0x09, 0x0b, 0x14 };
    const w: f32 = @floatFromInt(width);
    const h: f32 = @floatFromInt(height);
    for (0..height) |py| for (pixels[py * width ..][0..width], 0..) |*o, px| {
        const x = (@as(f32, @floatFromInt(px)) + 0.5) / w;
        const y = (@as(f32, @floatFromInt(py)) + 0.5) / h;
        const a: f32 = switch (side) {
            // Without a bend: on an even sky one would be seen as a line.
            .left => 0.2 + 0.4 * ease(1 - x / 0.62) + 0.13 * ease((x - 0.4) / 0.6),
            .middle => 0.48 - 0.33 * @min(1, @sqrt(sq((x - 0.5) / 0.7) + sq((y - 0.45) / 0.8)) / 0.9),
        };
        const grain = fine(px, py);
        var out: u32 = 0xff;
        for ([_]u5{ 16, 8, 0 }, ink) |shift, c| {
            const v: f32 = @floatFromInt(o.* >> shift & 255);
            out = out << 8 | @as(u32, @intFromFloat(@round(std.math.clamp(v + (c - v) * a + grain, 0, 255))));
        }
        o.* = out;
    };
}
/// From -0.5 to 0.5, evenly spread and never the same beside each other: without it an even sky gets stripes.
fn fine(x: usize, y: usize) f32 {
    const along = 0.06711056 * @as(f32, @floatFromInt(x)) + 0.00583715 * @as(f32, @floatFromInt(y));
    return @mod(52.9829189 * @mod(along, 1), 1) - 0.5;
}
fn ease(v: f32) f32 {
    const c = std.math.clamp(v, 0, 1);
    return c * c * (3 - 2 * c);
}
fn sq(v: f32) f32 {
    return v * v;
}

/// The same on a pile of pixels, as the window program does it: for the pictures and the tests.
pub fn mix(under: []u32, over: []const u32, much: f32) void {
    for (under, over) |*u, o| {
        var out: u32 = 0xff;
        for ([_]u5{ 16, 8, 0 }) |shift| {
            const a: f32 = @floatFromInt(u.* >> shift & 255);
            const b: f32 = @floatFromInt(o >> shift & 255);
            out = out << 8 | @as(u32, @intFromFloat(@round(a + (b - a) * much)));
        }
        u.* = out;
    }
}

const t = std.testing;

test "the light goes up and down without a jump, and something always covers the ground" {
    for (std.enums.values(Kind)) |kind| {
        var last = seen(kind, 0.3);
        var l: f32 = 0.3;
        while (l < 2.2) : (l += 0.001) {
            const now = seen(kind, l);
            // What is really seen of each, through those above it.
            var were: [most]f32 = undefined;
            var are: [most]f32 = undefined;
            for (0..most) |i| {
                were[i] = last[i];
                are[i] = now[i];
                for (i + 1..most) |k| {
                    were[i] *= 1 - last[k];
                    are[i] *= 1 - now[k];
                }
            }
            var all: f32 = 0;
            for (were, are) |a, b| {
                try t.expect(@abs(a - b) < 0.01);
                all += b;
            }
            try t.expectApproxEqAbs(1, all, 0.0001);
            last = now;
        }
    }
}

test "more light is brighter everywhere, on every wallpaper" {
    const w = 64;
    const h = 40;
    var pile: [most][w * h]u32 = undefined;
    for ([_][]const u8{ "afterglow", "glow", "fold", "horizon" }) |name| {
        const wish: Wish = .of(name, .{}, .left);
        const n = wish.kind.pictures();
        for (0..n) |i| paint(t.allocator, .{ .block = &.{} }, &wish, i, &pile[i], w, h);
        var before: u64 = 0;
        for ([_]f32{ 0.5, 0.68, 0.78, 1.0, 1.2 }) |l| {
            var out = pile[0];
            for (seen(wish.kind, l)[1..n], pile[1..n]) |much, *p| mix(&out, p, much);
            var sum: u64 = 0;
            for (out) |c| sum += (c >> 16 & 255) + (c >> 8 & 255) + (c & 255);
            try t.expect(sum > before);
            before = sum;
        }
    }
    // One that is gone is ours.
    const wish: Wish = .of("own:gone.png", .{}, .middle);
    try t.expectEqual(Kind.photo, wish.kind);
    paint(t.allocator, .{ .block = &.{} }, &wish, 1, &pile[0], w, h);
    var sum: u64 = 0;
    for (pile[0]) |c| sum += c & 0xffffff;
    try t.expect(sum > 0);
}

test "the shade on an even sky has no stripes" {
    const w = 640;
    const h = 64;
    var sky: [w * h]u32 = @splat(0xff1c4a88);
    shade(&sky, w, h, .left);
    // In each column more than one kind of colour, wherever the shade changes.
    var even: usize = 0;
    for (0..w) |x| {
        var same = true;
        for (1..h) |y| same = same and sky[y * w + x] == sky[x];
        even += @intFromBool(same);
    }
    try t.expect(even < w / 20);
    // And no more grain than one step.
    for (1..h) |y| for (0..w) |x| for ([_]u5{ 16, 8, 0 }) |shift| {
        const a: i32 = @intCast(sky[x] >> shift & 255);
        const b: i32 = @intCast(sky[y * w + x] >> shift & 255);
        try t.expect(@abs(a - b) <= 1);
    };
}
