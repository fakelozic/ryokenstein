//! Flick, our mouse pointer: the arrow, the hand and the other pictures. Drawn by us at the size the
//! screen needs, so they are sharp at every scale; or an app's own picture. `flick.zig` writes the same
//! pictures as a cursor theme.

const std = @import("std");
const Allocator = std.mem.Allocator;

/// Width and height of what is drawn, in units, and the room around it for its line and its shadow.
const units = 24;
const room = 3;
/// The line around it.
const line = 1.0;
/// The shadow: so far down and half of that to the right, so far out, and how dark right under it.
const fall = 1.2;
const soft = 2.4;
const shade = 0.36;

/// Its body, and the line around it the other way round. With an ember the arrow's tail glows, and so does the middle of
/// what pulls an edge.
pub const Body = enum {
    white,
    black,
    white_ember,
    black_ember,

    fn dark(b: Body) bool {
        return b == .black or b == .black_ember;
    }
    fn ember(b: Body) bool {
        return b == .white_ember or b == .black_ember;
    }
    /// The theme with the same pictures, for apps that draw the pointer themselves: the name of its folder.
    pub fn theme(b: Body) [:0]const u8 {
        return switch (b) {
            .white => "Flick",
            .black => "Flick-Black",
            .white_ember => "Flick-Ember",
            .black_ember => "Flick-Ember-Black",
        };
    }
};

pub const Kind = enum { arrow, hand, open_hand, fist, text, side_text, cross, cell, move, ew, ns, nesw, nwse, column, row, no, wait, up, zoom_in, zoom_out, menu, help, busy, link, copy, no_drop };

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

/// A pointer's colours. Body and line change places in the black theme; the others say what it means and stay: red no,
/// green more, blue to know, orange now. Orange, blue and green are Glow's (`look.zig`), red is that of the apps.
const Paint = enum {
    body,
    line,
    white,
    red,
    green,
    blue,
    orange,
    glass,

    fn rgb(p: Paint, body: Body) [3]f64 {
        const hex: u24 = switch (p) {
            .body => if (body.dark()) 0 else 0xffffff,
            .line => if (body.dark()) 0xffffff else 0,
            .white => 0xffffff,
            .red => 0xe3263c,
            .green => 0x0a9a6e,
            .blue => 0x384bff,
            .orange => 0xff541e,
            .glass => 0xdfe4ff,
        };
        return .{ @floatFromInt(hex >> 16), @floatFromInt(hex >> 8 & 0xff), @floatFromInt(hex & 0xff) };
    }
};

const Point = [2]f64;

const Part = union(enum) {
    /// A line with round ends.
    line: struct { a: Point, b: Point, r: f64 },
    corners: []const Point,
    ring: struct { at: Point, r: f64, r_line: f64 },
    dot: struct { at: Point, r: f64 },
};

/// Something on top of the body, such as the dark line between two fingers. The body's edge cuts it off.
const Over = struct { Part, Paint };

const Shape = struct {
    parts: []const Part,
    /// The later ones lie over the earlier ones.
    over: []const Over = &.{},
    /// Only with an ember: a part of the body that glows.
    ember: ?Part = null,
    /// The point that clicks.
    tip: Point = .{ 12, 12 },
    /// Where its upright side is, if it has one that matters.
    side: ?f64 = null,
    /// Turned around the middle, in eighths of a circle.
    turn: f64 = 0,
};

const both_ways = [_]Part{
    .{ .line = .{ .a = .{ 6, 12 }, .b = .{ 18, 12 }, .r = 1 } },
    .{ .corners = &.{ .{ 2.5, 12 }, .{ 7, 7.8 }, .{ 7, 16.2 } } },
    .{ .corners = &.{ .{ 21.5, 12 }, .{ 17, 7.8 }, .{ 17, 16.2 } } },
};

const pull: Shape = .{ .parts = &both_ways, .ember = .{ .dot = .{ .at = .{ 12, 12 }, .r = 2.2 } } };

/// What parts two things that are beside each other, and the ways it can go.
const bar = [_]Part{.{ .corners = &.{ .{ 11, 4 }, .{ 13, 4 }, .{ 13, 20 }, .{ 11, 20 } } }};
const divider: Shape = .{ .side = 11, .parts = &(both_ways ++ bar), .over = &.{.{ bar[0], .orange }} };

// All in the middle of a pixel, so that it is sharp at scale 1.
const ibeam: Shape = .{ .side = 12, .parts = &.{
    .{ .line = .{ .a = .{ 12.5, 4.5 }, .b = .{ 12.5, 19.5 }, .r = 0.5 } },
    .{ .line = .{ .a = .{ 10.5, 4.5 }, .b = .{ 14.5, 4.5 }, .r = 0.5 } },
    .{ .line = .{ .a = .{ 10.5, 19.5 }, .b = .{ 14.5, 19.5 }, .r = 0.5 } },
} };

fn turned(shape: Shape, eighths: f64) Shape {
    var s = shape;
    s.turn = eighths;
    return s;
}

/// The arrow, with a small sign beside it.
fn arrow(comptime sign: []const Part, comptime over: []const Over) Shape {
    const tail: Part = .{ .corners = &.{ .{ 5.75, 13.9 }, .{ 8.3, 19.7 }, .{ 10.9, 18.55 }, .{ 8.4, 12.9 } } };
    return .{ .tip = .{ 2, 2 }, .side = 2, .over = over, .ember = tail, .parts = &[_]Part{
        .{ .corners = &.{ .{ 2, 2 }, .{ 2, 17.4 }, .{ 5.75, 13.9 }, .{ 8.3, 19.7 }, .{ 10.9, 18.55 }, .{ 8.4, 12.9 }, .{ 13.6, 12.9 } } },
    } ++ sign };
}

/// The sign is a disc in this colour with white lines in it.
fn disc(comptime paint: Paint, comptime lines: []const [2]Point) Shape {
    const round: Part = .{ .dot = .{ .at = .{ 17.5, 17.5 }, .r = 4.5 } };
    return arrow(&.{round}, &[_]Over{.{ round, paint }} ++ strokes(0.5, .white, lines));
}

fn strokes(comptime r: f64, comptime paint: Paint, comptime lines: []const [2]Point) []const Over {
    var all: []const Over = &.{};
    for (lines) |l| all = all ++ [_]Over{.{ .{ .line = .{ .a = l[0], .b = l[1], .r = r } }, paint }};
    return all;
}

/// A round "no" sign, red on white.
fn no(comptime at: Point, comptime r: f64, comptime r_line: f64) []const Over {
    const far = (r - r_line) * 0.7071;
    return &.{
        .{ .{ .dot = .{ .at = at, .r = r + 1 } }, .white },
        .{ .{ .ring = .{ .at = at, .r = r - r_line, .r_line = r_line } }, .red },
        .{ .{ .line = .{ .a = .{ at[0] - far, at[1] - far }, .b = .{ at[0] + far, at[1] + far }, .r = r_line } }, .red },
    };
}

/// A magnifying glass: a rim with pale glass in it, and a handle. It clicks in the middle of the glass.
fn glass(comptime lines: []const [2]Point) Shape {
    const at: Point = .{ 9.5, 9.5 };
    return .{ .tip = at, .side = 9, .parts = &.{
        .{ .dot = .{ .at = at, .r = 7 } },
        .{ .line = .{ .a = .{ 14.4, 14.4 }, .b = .{ 19.8, 19.8 }, .r = 1.5 } },
    }, .over = &[_]Over{
        .{ .{ .dot = .{ .at = at, .r = 5.5 } }, .line },
        .{ .{ .dot = .{ .at = at, .r = 4.6 } }, .glass },
    } ++ strokes(0.5, .blue, lines) };
}

fn shapeOf(kind: Kind) Shape {
    return switch (kind) {
        .arrow => comptime arrow(&.{}, &.{}),
        .copy => comptime disc(.green, &.{ .{ .{ 15.5, 17.5 }, .{ 19.5, 17.5 } }, .{ .{ 17.5, 15.5 }, .{ 17.5, 19.5 } } }),
        .link => comptime disc(.blue, &.{ .{ .{ 15.7, 19.3 }, .{ 19, 16 } }, .{ .{ 16.4, 15.5 }, .{ 19.5, 15.5 } }, .{ .{ 19.5, 15.5 }, .{ 19.5, 18.6 } } }),
        .help => comptime disc(.blue, &.{
            .{ .{ 15.9, 15.9 }, .{ 16.6, 14.9 } }, .{ .{ 16.6, 14.9 }, .{ 18.4, 14.9 } }, .{ .{ 18.4, 14.9 }, .{ 19, 16 } },
            .{ .{ 19, 16 }, .{ 17.5, 17.4 } },     .{ .{ 17.5, 17.4 }, .{ 17.5, 18 } },   .{ .{ 17.5, 20 }, .{ 17.5, 20 } },
        }),
        .busy => comptime disc(.orange, &.{ .{ .{ 17.5, 14.7 }, .{ 17.5, 17.5 } }, .{ .{ 17.5, 17.5 }, .{ 19.5, 18.6 } } }),
        .no_drop => comptime arrow(&.{.{ .dot = .{ .at = .{ 17.5, 17.5 }, .r = 4.5 } }}, no(.{ 17.5, 17.5 }, 4.5, 0.8)),
        .menu => comptime arrow(
            &.{.{ .corners = &.{ .{ 14, 13 }, .{ 22, 13 }, .{ 22, 22 }, .{ 14, 22 } } }},
            strokes(0.5, .orange, &.{.{ .{ 16, 15.5 }, .{ 20, 15.5 } }}) ++ strokes(0.5, .line, &.{ .{ .{ 16, 17.5 }, .{ 20, 17.5 } }, .{ .{ 16, 19.5 }, .{ 20, 19.5 } } }),
        ),
        .no => comptime .{ .tip = .{ 12.5, 12.5 }, .parts = &.{.{ .dot = .{ .at = .{ 12.5, 12.5 }, .r = 8 } }}, .over = no(.{ 12.5, 12.5 }, 8, 1.3) },
        .wait => comptime .{ .tip = .{ 12.5, 12.5 }, .side = 12, .parts = &.{.{ .dot = .{ .at = .{ 12.5, 12.5 }, .r = 7.5 } }}, .over = &[_]Over{
            .{ .{ .dot = .{ .at = .{ 12.5, 12.5 }, .r = 9 } }, .orange },
        } ++ strokes(0.6, .white, &.{ .{ .{ 12.5, 7.5 }, .{ 12.5, 12.5 } }, .{ .{ 12.5, 12.5 }, .{ 15.9, 14.5 } } }) },
        .zoom_in => comptime glass(&.{ .{ .{ 7.5, 9.5 }, .{ 11.5, 9.5 } }, .{ .{ 9.5, 7.5 }, .{ 9.5, 11.5 } } }),
        .zoom_out => comptime glass(&.{.{ .{ 7.5, 9.5 }, .{ 11.5, 9.5 } }}),
        .up => .{ .tip = .{ 12, 2 }, .side = 11, .parts = &.{
            .{ .corners = &.{ .{ 12, 2 }, .{ 6.5, 9 }, .{ 11, 9 }, .{ 11, 21 }, .{ 13, 21 }, .{ 13, 9 }, .{ 17.5, 9 } } },
        } },
        .cell => .{ .side = 10, .parts = &.{
            .{ .corners = &.{ .{ 10, 5 }, .{ 14, 5 }, .{ 14, 10 }, .{ 19, 10 }, .{ 19, 14 }, .{ 14, 14 }, .{ 14, 19 }, .{ 10, 19 }, .{ 10, 14 }, .{ 5, 14 }, .{ 5, 10 }, .{ 10, 10 } } },
        } },
        .column => divider,
        .row => comptime turned(divider, 2),
        .hand => comptime .{ .tip = .{ 9.4, 2.4 }, .parts = &.{
            .{ .line = .{ .a = .{ 9.4, 4 }, .b = .{ 9.4, 15 }, .r = 1.6 } },
            .{ .line = .{ .a = .{ 12.5, 10 }, .b = .{ 12.5, 15 }, .r = 1.6 } },
            .{ .line = .{ .a = .{ 15.4, 10.7 }, .b = .{ 15.4, 15 }, .r = 1.5 } },
            .{ .line = .{ .a = .{ 18.1, 11.8 }, .b = .{ 18.1, 15.5 }, .r = 1.4 } },
            .{ .line = .{ .a = .{ 5.6, 12.6 }, .b = .{ 9.6, 17.4 }, .r = 1.5 } },
            .{ .line = .{ .a = .{ 11.6, 17.4 }, .b = .{ 15.8, 17.4 }, .r = 3.7 } },
        }, .over = strokes(0.4, .line, &.{ .{ .{ 11, 11 }, .{ 11, 14.6 } }, .{ .{ 14, 11.8 }, .{ 14, 14.6 } }, .{ .{ 16.8, 12.8 }, .{ 16.8, 14.8 } } }) },
        .open_hand => comptime .{ .parts = &.{
            .{ .line = .{ .a = .{ 8.4, 5.6 }, .b = .{ 9, 14 }, .r = 1.5 } },
            .{ .line = .{ .a = .{ 11.6, 4 }, .b = .{ 11.7, 14 }, .r = 1.5 } },
            .{ .line = .{ .a = .{ 14.8, 4.8 }, .b = .{ 14.5, 14 }, .r = 1.5 } },
            .{ .line = .{ .a = .{ 18, 7.4 }, .b = .{ 17.2, 15 }, .r = 1.4 } },
            .{ .line = .{ .a = .{ 4.8, 12.4 }, .b = .{ 9.4, 17 }, .r = 1.5 } },
            .{ .line = .{ .a = .{ 11.6, 16.8 }, .b = .{ 15, 16.8 }, .r = 3.9 } },
        }, .over = strokes(0.4, .line, &.{ .{ .{ 10.1, 8 }, .{ 10.3, 13 } }, .{ .{ 13.2, 7.4 }, .{ 13.1, 13 } }, .{ .{ 16.2, 9 }, .{ 15.9, 13.4 } } }) },
        .fist => comptime .{ .parts = &.{
            .{ .line = .{ .a = .{ 8.6, 10 }, .b = .{ 9, 14 }, .r = 1.6 } },
            .{ .line = .{ .a = .{ 11.6, 9.2 }, .b = .{ 11.7, 14 }, .r = 1.6 } },
            .{ .line = .{ .a = .{ 14.7, 9.5 }, .b = .{ 14.5, 14 }, .r = 1.6 } },
            .{ .line = .{ .a = .{ 17.5, 10.6 }, .b = .{ 17.2, 15 }, .r = 1.5 } },
            .{ .line = .{ .a = .{ 6.6, 13.6 }, .b = .{ 9.4, 17 }, .r = 1.6 } },
            .{ .line = .{ .a = .{ 11.6, 16.8 }, .b = .{ 15, 16.8 }, .r = 3.9 } },
        }, .over = strokes(0.4, .line, &.{ .{ .{ 10.1, 10.2 }, .{ 10.2, 12.4 } }, .{ .{ 13.2, 9.8 }, .{ 13.1, 12.4 } }, .{ .{ 16.1, 10.6 }, .{ 16, 12.6 } } }) },
        .text => ibeam,
        .side_text => comptime turned(ibeam, 2),
        .cross => .{ .parts = &.{
            .{ .line = .{ .a = .{ 12.5, 4 }, .b = .{ 12.5, 21 }, .r = 0.6 } },
            .{ .line = .{ .a = .{ 4, 12.5 }, .b = .{ 21, 12.5 }, .r = 0.6 } },
        } },
        .move => .{ .parts = &.{
            .{ .line = .{ .a = .{ 5, 12 }, .b = .{ 19, 12 }, .r = 1 } },
            .{ .line = .{ .a = .{ 12, 5 }, .b = .{ 12, 19 }, .r = 1 } },
            .{ .corners = &.{ .{ 2, 12 }, .{ 5.8, 8.8 }, .{ 5.8, 15.2 } } },
            .{ .corners = &.{ .{ 22, 12 }, .{ 18.2, 8.8 }, .{ 18.2, 15.2 } } },
            .{ .corners = &.{ .{ 12, 2 }, .{ 8.8, 5.8 }, .{ 15.2, 5.8 } } },
            .{ .corners = &.{ .{ 12, 22 }, .{ 8.8, 18.2 }, .{ 15.2, 18.2 } } },
        } },
        .ew => pull,
        .ns => comptime turned(pull, 2),
        .nesw => comptime turned(pull, 1),
        .nwse => comptime turned(pull, -1),
    };
}

/// BGRA pixels, colours multiplied by alpha.
pub const Image = struct {
    pixels: []u32,
    width: u32,
    height: u32,
    /// The pixel that clicks.
    tip: [2]i32,

    /// `scale` in 120ths.
    pub fn draw(gpa: Allocator, kind: Kind, body: Body, scale: u32) Allocator.Error!Image {
        const shape = shapeOf(kind);
        const ember = if (body.ember()) shape.ember else null;
        const size = ((units + 2 * room) * scale + 119) / 120;
        const pixels = try gpa.alloc(u32, size * size);
        const per: f64 = @as(f64, @floatFromInt(scale)) / 120;
        const angle = shape.turn * std.math.pi / 4;
        const sin = @sin(angle);
        const cos = @cos(angle);
        // The line is whole pixels thick, and an upright side lies between two of them: so both are sharp.
        const thick = @max(1, @round(line * per)) / per;
        const aside = if (shape.side) |x| @round((room + x) * per) / per - x else room;
        const looks = 8;
        for (pixels, 0..) |*pixel, i| {
            var seen: u32 = 0;
            var sum: [3]f64 = @splat(0);
            for (0..looks * looks) |k| {
                const x = (@as(f64, @floatFromInt(i % size)) + (@as(f64, @floatFromInt(k % looks)) + 0.5) / looks) / per - aside - 12;
                const y = (@as(f64, @floatFromInt(i / size)) + (@as(f64, @floatFromInt(k / looks)) + 0.5) / looks) / per - aside - 12;
                const paint = look(shape, ember, .{ x * cos - y * sin + 12, x * sin + y * cos + 12 }, thick) orelse continue;
                seen += 1;
                for (&sum, paint.rgb(body)) |*to, c| to.* += c;
            }
            const whole = looks * looks;
            const alpha: f64 = @as(f64, @floatFromInt(seen)) / whole;
            const x = (@as(f64, @floatFromInt(i % size)) + 0.5) / per - aside - fall / 2.0 - 12;
            const y = (@as(f64, @floatFromInt(i / size)) + 0.5) / per - aside - fall - 12;
            const away = @max(0, distance(shape.parts, .{ x * cos - y * sin + 12, x * sin + y * cos + 12 }) - thick);
            const under = shade * std.math.pow(f64, @max(0, 1 - away / soft), 2) * (1 - alpha);
            pixel.* = byte((alpha + under) * 255) << 24;
            for (sum, [_]u5{ 16, 8, 0 }) |c, by| pixel.* |= byte(c / whole) << by;
        }
        return .{ .pixels = pixels, .width = size, .height = size, .tip = .{ @intFromFloat(@round((shape.tip[0] + aside) * per)), @intFromFloat(@round((shape.tip[1] + aside) * per)) } };
    }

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
    images: std.EnumArray(Kind, ?Image) = .initFill(null),

    pub fn deinit(t: *Theme, gpa: Allocator) void {
        for (&t.images.values) |*image| if (image.*) |*i| i.deinit(gpa);
    }

    pub fn become(t: *Theme, gpa: Allocator, scale: u32, body: Body) void {
        t.deinit(gpa);
        t.* = .{ .scale = scale, .body = body };
    }

    pub fn get(t: *Theme, gpa: Allocator, kind: Kind) Allocator.Error!*const Image {
        const at = t.images.getPtr(kind);
        if (at.* == null) at.* = try .draw(gpa, kind, t.body, t.scale);
        return &at.*.?;
    }
};

/// The colour at a place, or null beside the picture.
fn look(shape: Shape, ember: ?Part, at: Point, thick: f64) ?Paint {
    const glows = if (ember) |e| distance(&.{e}, at) else std.math.inf(f64);
    const least = @min(distance(shape.parts, at), glows);
    if (least > 0) return if (least <= thick) .line else null;
    var paint: Paint = if (glows <= 0) .orange else .body;
    for (shape.over) |over| if (distance(&.{over[0]}, at) <= 0) {
        paint = over[1];
    };
    return paint;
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
        for (std.enums.values(Kind)) |kind| {
            const c = try theme.get(gpa, kind);
            var whole: usize = 0;
            for (c.pixels) |pixel| whole += @intFromBool(pixel >> 24 == 0xff);
            try std.testing.expect(whole > 16);
            for (0..c.width) |i| {
                for ([_]usize{ i * c.width + c.width - 1, (c.width - 1) * c.width + i }) |at| try std.testing.expectEqual(@as(u32, 0), c.pixels[at]);
            }
            try std.testing.expect(c.tip[0] > 0 and c.tip[0] < c.width and c.tip[1] > 0 and c.tip[1] < c.height);
        }
        const plain = try theme.get(gpa, .arrow);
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
    for (std.enums.values(Body)) |body| for ([_]struct { Kind, u32 }{ .{ .no, 0xffe3263c }, .{ .no_drop, 0xffe3263c }, .{ .copy, 0xff0a9a6e }, .{ .help, 0xff384bff }, .{ .wait, 0xffff541e } }) |want| {
        var c: Image = try .draw(gpa, want[0], body, 240);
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
            .up => 0, // the protocol doesn't know it
            else => 1,
        };
        try std.testing.expectEqual(most, used.get(kind));
    }
}
