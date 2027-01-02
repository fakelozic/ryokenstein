//! Flick, our mouse pointer: the arrow, the hand and the other pictures. Painted by us at the size the
//! screen needs, so they are sharp at every scale; or an app's own picture. The shapes are in `shapes.zig`.
//!
//! Whoever shows it takes it from here: the window program for the screen, its `flick.zig` for a cursor theme, and
//! Settings for the choice of its colour. So it looks the same everywhere.

const std = @import("std");
const Allocator = std.mem.Allocator;
pub const shapes = @import("shapes.zig");
const units = shapes.units;
const room = shapes.room;
const line = shapes.line;
const fall = shapes.fall;
const soft = shapes.soft;
const shade = shapes.shade;
const Shape = shapes.Shape;
const Part = shapes.Part;
const Paint = shapes.Paint;
const Point = shapes.Point;
pub const Body = shapes.Body;
pub const Kind = shapes.Kind;
pub const steps = shapes.steps;
pub const turn_steps = shapes.turn_steps;
pub const turn_millis = shapes.turn_millis;

/// The picture for a shape's number in `wp_cursor_shape_v1`.
pub fn kindOf(shape: u32) ?Kind {
    return switch (shape) {
        1 => .arrow,
        2 => .menu,
        3, 35 => .help, // help, dnd ask
        4 => .hand,
        5 => .busy,
        6 => .wait,
        7 => .cell,
        8 => .cross,
        9 => .text,
        10 => .side_text,
        11 => .link,
        12 => .copy,
        13, 32, 36 => .move, // move, all scroll, all resize
        14 => .no_drop,
        15 => .no,
        16 => .open_hand,
        17 => .fist,
        18, 25, 26 => .ew,
        19, 22, 27 => .ns,
        20, 24, 28 => .nesw,
        21, 23, 29 => .nwse,
        30 => .column,
        31 => .row,
        33 => .zoom_in,
        34 => .zoom_out,
        else => null,
    };
}

/// Where black and white share a pixel, the number in the middle looks much darker than half: the sides of a thin
/// slanted thing seem to have steps then. Mixed with this power the inside of the arrow's tail is even to a hundredth of
/// a pixel instead of seven. The eye's own would be 2.2, but then the line around it gets too thin.
const eye: f64 = 1.5;

/// BGRA pixels, colours multiplied by alpha.
pub const Image = struct {
    pixels: []u32,
    width: u32,
    height: u32,
    /// The pixel that clicks.
    tip: [2]i32,

    /// `scale` in 120ths. `step` is less than `steps(kind)`.
    pub fn draw(gpa: Allocator, kind: Kind, step: u32, body: Body, scale: u32) Allocator.Error!Image {
        return drawWith(gpa, kind, step, body, scale, 8);
    }

    /// For a pointer many times as large (`find.zig`). Its edges are long, so a quarter of the looks is enough.
    pub fn drawLarge(gpa: Allocator, kind: Kind, body: Body, scale: u32) Allocator.Error!Image {
        return drawWith(gpa, kind, 0, body, scale, 4);
    }

    /// Where a pixel has more than one colour, it is looked at in `fine` times `fine` places.
    fn drawWith(gpa: Allocator, kind: Kind, step: u32, body: Body, scale: u32, fine: u32) Allocator.Error!Image {
        const shape = shapes.shapeOf(kind, step);
        const size = ((units + 2 * room) * scale + 119) / 120;
        const pixels = try gpa.alloc(u32, size * size);
        const per: f64 = @as(f64, @floatFromInt(scale)) / 120;
        const angle = shape.turn * std.math.pi / 4;
        const sin = @sin(angle);
        const cos = @cos(angle);
        // The line is whole pixels thick, and an upright side lies between two of them: so both are sharp.
        const thick = @max(1, @round(line * per)) / per;
        const aside = if (shape.side) |x| @round((room + x) * per) / per - x else room;
        for (pixels, 0..) |*pixel, i| {
            var seen: u32 = 0;
            var sum: [3]f64 = @splat(0);
            // One look is enough where all of a pixel has one colour, and that is nearly everywhere.
            const middle_x = (@as(f64, @floatFromInt(i % size)) + 0.5) / per - aside - 12;
            const middle_y = (@as(f64, @floatFromInt(i / size)) + 0.5) / per - aside - 12;
            const edge = toChange(shape, .{ middle_x * cos - middle_y * sin + 12, middle_x * sin + middle_y * cos + 12 }, thick);
            const looks: u32 = if (edge * per > @sqrt(0.5)) 1 else fine;
            for (0..looks * looks) |k| {
                const x = (@as(f64, @floatFromInt(i % size)) + (@as(f64, @floatFromInt(k % looks)) + 0.5) / @as(f64, @floatFromInt(looks))) / per - aside - 12;
                const y = (@as(f64, @floatFromInt(i / size)) + (@as(f64, @floatFromInt(k / looks)) + 0.5) / @as(f64, @floatFromInt(looks))) / per - aside - 12;
                const paint = look(shape, .{ x * cos - y * sin + 12, x * sin + y * cos + 12 }, thick) orelse continue;
                seen += 1;
                for (&sum, [_]u5{ 16, 8, 0 }) |*to, by| to.* += std.math.pow(f64, @floatFromInt(paint.hex(body) >> by & 0xff), eye);
            }
            const whole: f64 = @floatFromInt(looks * looks);
            const alpha = @as(f64, @floatFromInt(seen)) / whole;
            const x = (@as(f64, @floatFromInt(i % size)) + 0.5) / per - aside - fall / 2.0 - 12;
            const y = (@as(f64, @floatFromInt(i / size)) + 0.5) / per - aside - fall - 12;
            const away = @max(0, distance(shape.parts, .{ x * cos - y * sin + 12, x * sin + y * cos + 12 }) - thick);
            const under = shade * std.math.pow(f64, @max(0, 1 - away / soft), 2) * (1 - alpha);
            pixel.* = byte((alpha + under) * 255) << 24;
            if (seen > 0) for (sum, [_]u5{ 16, 8, 0 }) |c, by| {
                pixel.* |= byte(std.math.pow(f64, c / @as(f64, @floatFromInt(seen)), 1 / eye) * alpha) << by;
            };
        }
        return .{ .pixels = pixels, .width = size, .height = size, .tip = .{ @intFromFloat(@round((shape.tip[0] + aside) * per)), @intFromFloat(@round((shape.tip[1] + aside) * per)) } };
    }

    /// The same picture, `part` as wide and high, at most 1. Each pixel is the mean of what it stands for.
    pub fn smaller(c: *const Image, gpa: Allocator, part: f32) Allocator.Error!Image {
        const size = [2]u32{ share(c.width, part), share(c.height, part) };
        const pixels = try gpa.alloc(u32, size[0] * size[1]);
        const wide = @as(f32, @floatFromInt(c.width)) / @as(f32, @floatFromInt(size[0]));
        const high = @as(f32, @floatFromInt(c.height)) / @as(f32, @floatFromInt(size[1]));
        for (0..size[1]) |y| {
            const down: Reach = .init(y, high, c.height);
            for (0..size[0]) |x| {
                const across: Reach = .init(x, wide, c.width);
                var sum: @Vector(4, f32) = @splat(0);
                for (down.first..down.end) |j| for (across.first..across.end) |i| {
                    const four: @Vector(4, u8) = @bitCast(c.pixels[j * c.width + i]);
                    sum += @as(@Vector(4, f32), @floatFromInt(four)) * @as(@Vector(4, f32), @splat(down.of(j) * across.of(i)));
                };
                const mean = sum / @as(@Vector(4, f32), @splat(wide * high));
                pixels[y * size[0] + x] = @bitCast(@as(@Vector(4, u8), @intFromFloat(@min(@round(mean), @as(@Vector(4, f32), @splat(255))))));
            }
        }
        return .{ .pixels = pixels, .width = size[0], .height = size[1], .tip = .{ near(c.tip[0], wide), near(c.tip[1], high) } };
    }

    fn share(n: u32, part: f32) u32 {
        return std.math.clamp(@as(u32, @intFromFloat(@round(@as(f32, @floatFromInt(n)) * part))), 1, n);
    }

    fn near(tip: i32, of_one: f32) i32 {
        return @intFromFloat(@round(@as(f32, @floatFromInt(tip)) / of_one));
    }

    /// The pixels one smaller pixel stands for, and how much of each.
    const Reach = struct {
        from: f32,
        to: f32,
        first: usize,
        end: usize,

        fn init(n: usize, each: f32, all: u32) Reach {
            const from = @as(f32, @floatFromInt(n)) * each;
            const to = from + each;
            return .{ .from = from, .to = to, .first = @intFromFloat(@floor(from)), .end = @min(all, @as(usize, @intFromFloat(@ceil(to)))) };
        }

        fn of(r: Reach, i: usize) f32 {
            const at: f32 = @floatFromInt(i);
            return @max(0, @min(r.to, at + 1) - @max(r.from, at));
        }
    };

    fn byte(v: f64) u32 {
        return @intFromFloat(@round(v));
    }

    /// An app's picture of `size` units, for a screen with this scale. The caller has checked that
    /// it isn't too large.
    pub fn of(gpa: Allocator, from: []const u32, from_size: [2]u32, size: [2]i32, tip: [2]i32, scale: u32) Allocator.Error!Image {
        const w: u32 = @max(1, @as(u32, @intCast(size[0])) * scale / 120);
        const h: u32 = @max(1, @as(u32, @intCast(size[1])) * scale / 120);
        const pixels = try gpa.alloc(u32, w * h);
        // The nearest pixel: most apps draw it in the right size already.
        for (0..h) |y| for (0..w) |x| {
            pixels[y * w + x] = from[y * from_size[1] / h * from_size[0] + x * from_size[0] / w];
        };
        const per = struct {
            fn per(n: i32, s: u32) i32 {
                return @intCast(@divFloor(@as(i64, std.math.clamp(n, -4096, 4096)) * s, 120));
            }
        }.per;
        return .{ .pixels = pixels, .width = w, .height = h, .tip = .{ per(tip[0], scale), per(tip[1], scale) } };
    }

    pub fn deinit(c: *Image, gpa: Allocator) void {
        gpa.free(c.pixels);
    }
};

/// Our own pictures, each drawn when it is needed first.
pub const Theme = struct {
    scale: u32,
    body: Body = .white,
    /// Each kind's first picture, then the other ones of what turns.
    images: [kinds + 2 * (turn_steps - 1)]?Image = @splat(null),

    const kinds = std.enums.values(Kind).len;

    pub fn deinit(t: *Theme, gpa: Allocator) void {
        for (&t.images) |*image| if (image.*) |*i| i.deinit(gpa);
    }

    pub fn become(t: *Theme, gpa: Allocator, scale: u32, body: Body) void {
        t.deinit(gpa);
        t.* = .{ .scale = scale, .body = body };
    }

    pub fn get(t: *Theme, gpa: Allocator, kind: Kind, step: u32) Allocator.Error!*const Image {
        const more: u32 = if (kind == .wait) turn_steps - 1 else 0;
        const at = &t.images[if (step == 0) @backingInt(kind) else kinds + more + step - 1];
        if (at.* == null) at.* = try .draw(gpa, kind, step, t.body, t.scale);
        return &at.*.?;
    }
};

/// The colour at a place, or null beside the picture.
fn look(shape: Shape, at: Point, thick: f64) ?Paint {
    const least = distance(shape.parts, at);
    if (least > 0) return if (least <= thick) .line else null;
    var paint: Paint = .body;
    for (shape.over) |over| if (distance(&.{over[0]}, at) <= 0) {
        paint = over[1];
    };
    return paint;
}

/// How far it is to the next place with another colour, at least.
fn toChange(shape: Shape, at: Point, thick: f64) f64 {
    const body = distance(shape.parts, at);
    var least = @min(@abs(body), @abs(body - thick));
    if (body <= least) for (shape.over) |over| {
        least = @min(least, @abs(distance(&.{over[0]}, at)));
    };
    return least;
}

/// How far a place is from the picture; in it, less than 0.
fn distance(parts: []const Part, at: Point) f64 {
    var least: f64 = std.math.inf(f64);
    for (parts) |part| switch (part) {
        .line => |l| least = @min(least, toLine(at, l.a, l.b) - l.r),
        .corners => |c| {
            const away = toEdge(c, at);
            least = @min(least, if (inside(c, at)) -away else away);
        },
        .ring => |r| least = @min(least, @abs(std.math.hypot(at[0] - r.at[0], at[1] - r.at[1]) - r.r) - r.r_line),
        .dot => |d| least = @min(least, std.math.hypot(at[0] - d.at[0], at[1] - d.at[1]) - d.r),
        .arc => |a| {
            // Turned so that its middle is on the first axis; the other half is a mirror of this one.
            const x = (at[0] - a.at[0]) * a.to[0] + (at[1] - a.at[1]) * a.to[1];
            const y = @abs((at[1] - a.at[1]) * a.to[0] - (at[0] - a.at[0]) * a.to[1]);
            const far = std.math.hypot(x, y);
            const away = if (x >= far * a.half[0]) @abs(far - a.r) else std.math.hypot(x - a.r * a.half[0], y - a.r * a.half[1]);
            least = @min(least, away - a.r_line);
        },
    };
    return least;
}

fn inside(corners: []const Point, at: Point) bool {
    var in = false;
    var b = corners[corners.len - 1];
    for (corners) |a| {
        if ((a[1] > at[1]) != (b[1] > at[1]) and at[0] < (b[0] - a[0]) * (at[1] - a[1]) / (b[1] - a[1]) + a[0]) in = !in;
        b = a;
    }
    return in;
}

fn toEdge(corners: []const Point, at: Point) f64 {
    var least: f64 = std.math.inf(f64);
    var b = corners[corners.len - 1];
    for (corners) |a| {
        least = @min(least, toLine(at, a, b));
        b = a;
    }
    return least;
}

fn toLine(at: Point, a: Point, b: Point) f64 {
    const dx = b[0] - a[0];
    const dy = b[1] - a[1];
    const long = dx * dx + dy * dy;
    // Its two ends may be one place: a dot.
    const t = if (long == 0) 0 else std.math.clamp(((at[0] - a[0]) * dx + (at[1] - a[1]) * dy) / long, 0, 1);
    return std.math.hypot(at[0] - a[0] - t * dx, at[1] - a[1] - t * dy);
}

test "every picture is seen, clear at its edge, and clicks inside itself" {
    const gpa = std.testing.allocator;
    for ([_]u32{ 120, 150, 240 }) |scale| {
        var theme: Theme = .{ .scale = scale };
        defer theme.deinit(gpa);
        for (std.enums.values(Kind)) |kind| for (0..steps(kind)) |step| {
            const c = try theme.get(gpa, kind, @intCast(step));
            var whole: usize = 0;
            for (c.pixels) |pixel| whole += @intFromBool(pixel >> 24 == 0xff);
            try std.testing.expect(whole > 16);
            for (0..c.width) |i| {
                for ([_]usize{ i * c.width + c.width - 1, (c.width - 1) * c.width + i }) |at| try std.testing.expectEqual(@as(u32, 0), c.pixels[at]);
            }
            try std.testing.expect(c.tip[0] > 0 and c.tip[0] < c.width and c.tip[1] > 0 and c.tip[1] < c.height);
        };
        const plain = try theme.get(gpa, .arrow, 0);
        const px = plain.pixels;
        const row = (room + 9) * scale / 120 * plain.width;
        try std.testing.expectEqual(@as(u32, 0xffffffff), px[row + (room + 4) * scale / 120]);
        // Its upright side is sharp at every scale: a whole line, and right beside it all of the body.
        const side: usize = @intCast(plain.tip[0]);
        const thick = @max(1, (scale + 60) / 120);
        for (0..thick) |i| try std.testing.expectEqual(@as(u32, 0xff000000), px[row + side - 1 - i]);
        try std.testing.expectEqual(@as(u32, 0xffffffff), px[row + side]);
        try std.testing.expect(px[row + side - 1 - thick] >> 24 < 0x60);
    }
    try std.testing.expect(kindOf(0) == null and kindOf(37) == null and kindOf(4) == .hand);
    // What a colour says doesn't depend on the arrow's own.
    for (std.enums.values(Body)) |body| for ([_]struct { Kind, u32 }{ .{ .no, 0xffbc484d }, .{ .no_drop, 0xffbc484d }, .{ .copy, 0xff338265 }, .{ .help, 0xff586abd }, .{ .wait, 0xffd87246 }, .{ .ew, 0xffd87246 } }) |want| {
        var c: Image = try .draw(gpa, want[0], 0, body, 240);
        defer c.deinit(gpa);
        var n: usize = 0;
        for (c.pixels) |pixel| n += @intFromBool(pixel == want[1]);
        try std.testing.expect(n > 40);
    };
    // Only words for the same thing share a picture.
    var used: std.EnumArray(Kind, u32) = .initFill(0);
    for (1..37) |shape| used.getPtr(kindOf(@intCast(shape)).?).* += 1;
    for (std.enums.values(Kind)) |kind| {
        const most: u32 = switch (kind) {
            .ew, .ns, .nesw, .nwse, .move => 3,
            .help => 2,
            .up, .down, .left, .right, .center, .right_arrow, .picker, .pencil, .pen, .skull => 0, // the protocol doesn't know them
            else => 1,
        };
        try std.testing.expectEqual(most, used.get(kind));
    }
}

test "what turns has another picture at every step, and the last leads back to the first" {
    const gpa = std.testing.allocator;
    for ([_]Kind{ .wait, .busy }) |kind| {
        var theme: Theme = .{ .scale = 240 };
        defer theme.deinit(gpa);
        var changes: [turn_steps]usize = @splat(0);
        for (&changes, 0..) |*n, step| {
            const one = try theme.get(gpa, kind, @intCast(step));
            const next = try theme.get(gpa, kind, @intCast((step + 1) % turn_steps));
            // Only what is in the disc moves; the disc and the arrow stand still.
            try std.testing.expectEqual(one.tip, next.tip);
            for (one.pixels, next.pixels) |a, b| {
                n.* += @intFromBool(a != b);
                try std.testing.expectEqual(a >> 24, b >> 24);
            }
        }
        // Each step is about as wide as the others, also the one back.
        const least = std.mem.min(usize, &changes);
        try std.testing.expect(least > 40 and std.mem.max(usize, &changes) < least + least / 3);
    }
}
