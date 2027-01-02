//! The pictures of Flick, our mouse pointer, as plain shapes: `pointer.zig`
//! paints them.
//!
//! What its colours say is always said by a sign too, and they are quiet: red, green and blue are equally light, so
//! none of them calls louder than the others, and white on them has a contrast of more than 4.5.

const std = @import("std");

/// Width and height of what is drawn, in units, and the room around it for its line and its shadow.
pub const units = 24;
pub const room = 4;
/// The line around it.
pub const line = 1.0;
/// The shadow: so far down and half of that to the right, so far out, and how dark right under it.
pub const fall = 1.2;
pub const soft = 2.4;
pub const shade = 0.36;

/// Its body, and the line around it the other way round.
pub const Body = enum {
    white,
    black,

    /// The theme with the same pictures, for apps that draw the pointer themselves: the name of its folder.
    pub fn theme(b: Body) [:0]const u8 {
        return switch (b) {
            .white => "Flick",
            .black => "Flick-Black",
        };
    }
};

pub const Kind = enum {
    arrow,
    hand,
    open_hand,
    fist,
    text,
    side_text,
    cross,
    cell,
    move,
    ew,
    ns,
    nesw,
    nwse,
    column,
    row,
    no,
    wait,
    zoom_in,
    zoom_out,
    menu,
    help,
    busy,
    link,
    copy,
    no_drop,
    // Only in the theme: `wp_cursor_shape_v1` doesn't know them.
    up,
    down,
    left,
    right,
    center,
    right_arrow,
    picker,
    pencil,
    pen,
    skull,
};

/// So many pictures make up what turns, and each of them stays for so many milliseconds. They are half a turn, because a
/// half looks like the other: a whole one takes 0.8 seconds.
pub const turn_steps = 12;
pub const turn_millis = 33;

/// How many pictures it has. More than one: it turns.
pub fn steps(kind: Kind) u32 {
    return if (kind == .wait or kind == .busy) turn_steps else 1;
}

/// Body and line change places in the black theme, the rest stays.
pub const Paint = enum {
    body,
    line,
    white,
    /// No.
    red,
    /// More.
    green,
    /// To know.
    blue,
    /// Now, and what is in the hand.
    orange,
    glass,

    pub fn hex(p: Paint, body: Body) u24 {
        return switch (p) {
            .body => if (body == .black) 0 else 0xffffff,
            .line => if (body == .black) 0xffffff else 0,
            .white => 0xffffff,
            .red => 0xbc484d,
            .green => 0x338265,
            .blue => 0x586abd,
            .orange => 0xd87246,
            .glass => 0xe4e8f4,
        };
    }
};

pub const Point = [2]f64;

pub const Part = union(enum) {
    /// A line with round ends.
    line: struct { a: Point, b: Point, r: f64 },
    corners: []const Point,
    ring: struct { at: Point, r: f64, r_line: f64 },
    /// A piece of a ring, with round ends. `to` is where its middle is: a way of length 1. `half` is the cosine and the
    /// sine of half of its angle.
    arc: struct { at: Point, r: f64, r_line: f64, to: Point, half: Point },
    dot: struct { at: Point, r: f64 },
};

/// Something on top of the body, such as the dark line between two fingers. It never goes beyond the body.
pub const Over = struct { Part, Paint };

pub const Shape = struct {
    parts: []const Part,
    /// The later ones lie over the earlier ones.
    over: []const Over = &.{},
    /// The point that clicks.
    tip: Point = .{ 12, 12 },
    /// Where its upright side is, if it has one that matters.
    side: ?f64 = null,
    /// Turned around the middle, in eighths of a circle. The tip is where it is after that.
    turn: f64 = 0,
};

const both_ways = [_]Part{
    .{ .line = .{ .a = .{ 6, 12 }, .b = .{ 18, 12 }, .r = 1 } },
    .{ .corners = &.{ .{ 2.5, 12 }, .{ 7, 7.8 }, .{ 7, 16.2 } } },
    .{ .corners = &.{ .{ 21.5, 12 }, .{ 17, 7.8 }, .{ 17, 16.2 } } },
};

const knob: Part = .{ .dot = .{ .at = .{ 12, 12 }, .r = 2.2 } };
const pull: Shape = .{ .parts = &(both_ways ++ [_]Part{knob}), .over = &.{.{ knob, .orange }} };

/// What parts two things that are beside each other, and the ways it can go.
const bar = [_]Part{.{ .corners = &.{ .{ 11, 4 }, .{ 13, 4 }, .{ 13, 20 }, .{ 11, 20 } } }};
const divider: Shape = .{ .side = 11, .parts = &(both_ways ++ bar), .over = &.{.{ bar[0], .orange }} };

// All in the middle of a pixel, so that it is sharp at scale 1.
const ibeam: Shape = .{ .side = 12, .parts = &.{
    .{ .line = .{ .a = .{ 12.5, 4.5 }, .b = .{ 12.5, 19.5 }, .r = 0.5 } },
    .{ .line = .{ .a = .{ 10.5, 4.5 }, .b = .{ 14.5, 4.5 }, .r = 0.5 } },
    .{ .line = .{ .a = .{ 10.5, 19.5 }, .b = .{ 14.5, 19.5 }, .r = 0.5 } },
} };

fn turned(shape: Shape, eighths: f64, tip: Point) Shape {
    var s = shape;
    s.turn = eighths;
    s.tip = tip;
    return s;
}

/// All its corners are sharp, only the end of its tail is a little softer: one feels it more than one sees it.
///
/// The tail goes two down for one to the right and is three wide, and the wing ends at a whole number. So at 100 % both
/// of its sides have the same steps, each as long as the one before, and the edge of the wing is sharp.
const arrow_corners = tail: {
    const left: Point = .{ 5.545, 14.09 };
    const right: Point = .{ 8, 13 };
    const end = [2]Point{ .{ 8.25, 19.5 }, .{ 10.65, 18.3 } };
    break :tail [_]Point{ .{ 2, 2 }, .{ 2, 17.4 }, left } ++ softer(left, end[0], end[1], 0.7) ++ softer(end[0], end[1], right, 0.7) ++ [_]Point{ right, .{ 13.6, 13 } };
};

/// The corner `at` between two others, cut off by a curve that begins `r` before it and ends `r` behind it.
fn softer(before: Point, at: Point, after: Point, r: f64) [5]Point {
    var all: [5]Point = undefined;
    const a = std.math.hypot(before[0] - at[0], before[1] - at[1]);
    const b = std.math.hypot(after[0] - at[0], after[1] - at[1]);
    for (&all, 0..) |*point, i| {
        const t = @as(f64, @floatFromInt(i)) / 4;
        for (point, before, at, after) |*to, from, corner, next| {
            to.* = corner + (1 - t) * (1 - t) * r * (from - corner) / a + t * t * r * (next - corner) / b;
        }
    }
    return all;
}

/// The arrow, with a small sign beside it.
fn arrow(comptime beside: []const Part, comptime over: []const Over) Shape {
    return .{ .tip = .{ 2, 2 }, .side = 2, .over = over, .parts = &[_]Part{.{ .corners = &arrow_corners }} ++ beside };
}

/// The same for the other hand.
const right_arrow: Shape = mirror: {
    var corners = arrow_corners;
    for (&corners) |*c| c[0] = units - c[0];
    const all = corners;
    break :mirror .{ .tip = .{ 22, 2 }, .side = 22, .parts = &.{.{ .corners = &all }} };
};

const up: Shape = .{ .tip = .{ 12, 2 }, .side = 11, .parts = &.{
    .{ .corners = &.{ .{ 12, 2 }, .{ 6.5, 9 }, .{ 11, 9 }, .{ 11, 21 }, .{ 13, 21 }, .{ 13, 9 }, .{ 17.5, 9 } } },
} };

/// Where the sign beside the arrow is, and how large.
const sign_at: Point = .{ 17.5, 17.5 };
const sign_r = 5.25;
const sign: Part = .{ .dot = .{ .at = sign_at, .r = sign_r } };

/// The sign is a disc in this colour with something white in it.
fn disc(comptime paint: Paint, comptime white: []const Over) Shape {
    return arrow(&.{sign}, &[_]Over{.{ sign, paint }} ++ white);
}

/// A piece of a ring, from one angle to a larger one, in degrees: 0 is at the right, 90 below.
fn arc(at: Point, r: f64, r_line: f64, from: f64, to: f64) Part {
    const middle = std.math.degreesToRadians((from + to) / 2);
    const half = std.math.degreesToRadians((to - from) / 2);
    return .{ .arc = .{ .at = at, .r = r, .r_line = r_line, .to = .{ @cos(middle), @sin(middle) }, .half = .{ @cos(half), @sin(half) } } };
}

/// What turns, after so many steps: two quarters across from each other. Only they have a colour, not the disc.
fn turning(comptime at: Point, comptime r: f64, comptime r_line: f64, comptime step: u32) []const Over {
    const begin = 180.0 * @as(f64, step) / turn_steps - 90;
    return &.{ .{ arc(at, r, r_line, begin, begin + 90), .orange }, .{ arc(at, r, r_line, begin + 180, begin + 270), .orange } };
}

/// A question mark as large as the sign: a bow that bends the other way at its end and so becomes the stem.
const question: []const Over = mark: {
    const at: Point = .{ 17.5, 15.8 };
    const r = 2.05;
    const end = 68;
    const angle = std.math.degreesToRadians(@as(f64, end));
    // As large as it has to be to come out in the middle.
    const back = r * @cos(angle) / (1 - @cos(angle));
    const below = at[1] + (r + back) * @sin(angle);
    break :mark &.{
        .{ arc(at, r, 0.65, 185, 360 + end), .white },
        .{ arc(.{ at[0] + back, below }, back, 0.65, 180, 180 + end), .white },
        .{ .{ .dot = .{ .at = .{ 17.5, 20.9 }, .r = 0.85 } }, .white },
    };
};

fn strokes(comptime r: f64, comptime paint: Paint, comptime lines: []const [2]Point) []const Over {
    var all: []const Over = &.{};
    for (lines) |l| all = all ++ [_]Over{.{ .{ .line = .{ .a = l[0], .b = l[1], .r = r } }, paint }};
    return all;
}

/// A round "no" sign, red on white.
fn no(comptime at: Point, comptime r: f64, comptime r_line: f64) []const Over {
    const far = (r - r_line) * 0.7071;
    return &.{
        .{ .{ .dot = .{ .at = at, .r = r - r_line } }, .white },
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
    } ++ strokes(0.6, .blue, lines) };
}

/// What one draws with points down to the left. A place on it: so far from the tip, and so far to the side.
const nib: Point = .{ 3, 21 };
fn held(far: f64, aside: f64) Point {
    const half = @sqrt(0.5);
    return .{ nib[0] + (far + aside) * half, nib[1] + (aside - far) * half };
}

pub fn shapeOf(kind: Kind, step: u32) Shape {
    return switch (kind) {
        .arrow => comptime arrow(&.{}, &.{}),
        .copy => comptime disc(.green, strokes(0.6, .white, &.{ .{ .{ 14.8, 17.5 }, .{ 20.2, 17.5 } }, .{ .{ 17.5, 14.8 }, .{ 17.5, 20.2 } } })),
        .link => comptime disc(.blue, strokes(0.6, .white, &.{ .{ .{ 15.3, 19.7 }, .{ 19.4, 15.6 } }, .{ .{ 15.9, 15.4 }, .{ 19.6, 15.4 } }, .{ .{ 19.6, 15.4 }, .{ 19.6, 19.1 } } })),
        .help => comptime disc(.blue, question),
        .busy => switch (step) {
            inline 0...turn_steps - 1 => |s| comptime arrow(&.{sign}, turning(sign_at, 3.2, 0.9, s)),
            else => unreachable,
        },
        .no_drop => comptime arrow(&.{sign}, no(sign_at, sign_r, 0.9)),
        .menu => comptime arrow(
            &.{.{ .corners = &.{ .{ 14, 13 }, .{ 22, 13 }, .{ 22, 22 }, .{ 14, 22 } } }},
            strokes(0.5, .orange, &.{.{ .{ 16, 15.5 }, .{ 20, 15.5 } }}) ++ strokes(0.5, .line, &.{ .{ .{ 16, 17.5 }, .{ 20, 17.5 } }, .{ .{ 16, 19.5 }, .{ 20, 19.5 } } }),
        ),
        .no => comptime .{ .tip = .{ 12.5, 12.5 }, .parts = &.{.{ .dot = .{ .at = .{ 12.5, 12.5 }, .r = 8 } }}, .over = no(.{ 12.5, 12.5 }, 8, 1.3) },
        .wait => switch (step) {
            inline 0...turn_steps - 1 => |s| comptime .{ .tip = .{ 12.5, 12.5 }, .side = 12, .parts = &.{.{ .dot = .{ .at = .{ 12.5, 12.5 }, .r = 8 } }}, .over = turning(.{ 12.5, 12.5 }, 5, 1.2, s) },
            else => unreachable,
        },
        .zoom_in => comptime glass(&.{ .{ .{ 7.5, 9.5 }, .{ 11.5, 9.5 } }, .{ .{ 9.5, 7.5 }, .{ 9.5, 11.5 } } }),
        .zoom_out => comptime glass(&.{.{ .{ 7.5, 9.5 }, .{ 11.5, 9.5 } }}),
        .cell => .{ .side = 10, .parts = &.{
            .{ .corners = &.{ .{ 10, 5 }, .{ 14, 5 }, .{ 14, 10 }, .{ 19, 10 }, .{ 19, 14 }, .{ 14, 14 }, .{ 14, 19 }, .{ 10, 19 }, .{ 10, 14 }, .{ 5, 14 }, .{ 5, 10 }, .{ 10, 10 } } },
        } },
        .column => divider,
        .row => comptime turned(divider, 2, .{ 12, 12 }),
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
        .side_text => comptime turned(ibeam, 2, .{ 12, 12 }),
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
            knob,
        }, .over = &.{.{ knob, .orange }} },
        .ew => pull,
        .ns => comptime turned(pull, 2, .{ 12, 12 }),
        .nesw => comptime turned(pull, 1, .{ 12, 12 }),
        .nwse => comptime turned(pull, -1, .{ 12, 12 }),
        .up => up,
        .down => comptime turned(up, 4, .{ 12, 22 }),
        .left => comptime turned(up, 2, .{ 2, 12 }),
        .right => comptime turned(up, -2, .{ 22, 12 }),
        .center => .{ .tip = .{ 12, 2 }, .parts = &.{
            .{ .corners = &.{ .{ 12, 2 }, .{ 5.6, 17 }, .{ 10.5, 15.2 }, .{ 10.5, 21 }, .{ 13.5, 21 }, .{ 13.5, 15.2 }, .{ 18.4, 17 } } },
        } },
        .right_arrow => right_arrow,
        .picker => comptime .{ .tip = nib, .parts = &.{
            .{ .corners = &.{ nib, held(2.5, -1.7), held(13.5, -1.7), held(13.5, 1.7), held(2.5, 1.7) } },
            .{ .line = .{ .a = held(14, -3.2), .b = held(14, 3.2), .r = 1.1 } },
            .{ .line = .{ .a = held(16, 0), .b = held(21, 0), .r = 2.4 } },
        }, .over = &.{.{ .{ .corners = &.{ held(1.6, 0), held(3, -0.8), held(8, -0.8), held(8, 0.8), held(3, 0.8) } }, .orange }} },
        .pencil => comptime .{ .tip = nib, .parts = &.{
            .{ .corners = &.{ nib, held(5.5, -2.2), held(23, -2.2), held(23, 2.2), held(5.5, 2.2) } },
        }, .over = &[_]Over{
            .{ .{ .corners = &.{ nib, held(2.2, -0.88), held(2.2, 0.88) } }, .line },
            .{ .{ .corners = &.{ held(19.6, -2.2), held(23, -2.2), held(23, 2.2), held(19.6, 2.2) } }, .orange },
        } ++ strokes(0.35, .line, &.{ .{ held(5.9, -1.8), held(5.9, 1.8) }, .{ held(19.4, -1.8), held(19.4, 1.8) } }) },
        .pen => comptime .{ .tip = nib, .parts = &.{
            .{ .corners = &.{ nib, held(7, -3.4), held(12, -4.6), held(17, -2.8), held(21, -2.8), held(21, 2.8), held(17, 2.8), held(12, 4.6), held(7, 3.4) } },
        }, .over = strokes(0.35, .line, &.{ .{ held(2, 0), held(9, 0) }, .{ held(17.2, -2.4), held(17.2, 2.4) } }) ++ &[_]Over{.{ .{ .dot = .{ .at = held(10.4, 0), .r = 1.3 } }, .line }} },
        .skull => comptime .{ .parts = &.{
            .{ .dot = .{ .at = .{ 12, 8.5 }, .r = 6 } },
            .{ .line = .{ .a = .{ 10.5, 14 }, .b = .{ 13.5, 14 }, .r = 1.8 } },
            .{ .line = .{ .a = .{ 5, 16.6 }, .b = .{ 19, 21.6 }, .r = 1 } },
            .{ .line = .{ .a = .{ 5, 21.6 }, .b = .{ 19, 16.6 }, .r = 1 } },
        }, .over = &[_]Over{
            .{ .{ .dot = .{ .at = .{ 9.6, 8.8 }, .r = 1.7 } }, .line },
            .{ .{ .dot = .{ .at = .{ 14.4, 8.8 }, .r = 1.7 } }, .line },
        } ++ strokes(0.35, .line, &.{ .{ .{ 12, 11.6 }, .{ 12, 12.2 } }, .{ .{ 11, 14.4 }, .{ 11, 15.4 } }, .{ .{ 13, 14.4 }, .{ 13, 15.4 } } }) },
    };
}
