//! The wallpapers that are ours: painted, not files. The window program paints the one that is chosen,
//! Settings all of them, small.

const std = @import("std");
const Accent = @import("accent").Accent;

pub const Name = enum {
    afterglow,
    horizon,
    fold,
    rim,
    glow,
    dawn,
    side,
    two,
    deep,
    still,
    plain,

    /// For people.
    pub fn title(name: Name) []const u8 {
        return switch (name) {
            .afterglow => "Afterglow",
            .horizon => "Horizon",
            .fold => "Fold",
            .rim => "Rim",
            .glow => "Glow",
            .dawn => "Dawn",
            .side => "Side light",
            .two => "Two lights",
            .deep => "Deep",
            .still => "Still",
            .plain => "Solid colour",
        };
    }
    /// Null: a file. A colour is `plain`, and which one `solid` tells.
    pub fn of(words: []const u8) ?Name {
        if (solid(words) != null) return .plain;
        const name = std.meta.stringToEnum(Name, words) orelse return null;
        return if (name == .plain) null else name;
    }
};

/// The solid colours that Settings shows, as they are called in the choices. Any other can be chosen too.
pub const solids = [_]struct { []const u8, []const u8 }{
    .{ "#336698", "Haiku blue" },
    .{ "#222634", "Ink" },
    .{ "#0c0d13", "Night" },
    .{ "#2b3a67", "Navy" },
    .{ "#1f4d43", "Forest" },
    .{ "#5a2a3c", "Wine" },
    .{ "#6b4a2b", "Walnut" },
    .{ "#8d93a6", "Slate" },
    .{ "#e4e7f0", "Mist" },
};
/// "#336698": that colour.
pub fn solid(words: []const u8) ?u24 {
    if (words.len != 7 or words[0] != '#') return null;
    for (words[1..]) |c| if (!std.ascii.isHex(c)) return null;
    return std.fmt.parseInt(u24, words[1..], 16) catch null;
}
/// What a colour is called for people.
pub fn solidTitle(words: []const u8) []const u8 {
    for (solids) |one| if (std.ascii.eqlIgnoreCase(one[0], words)) return one[1];
    return words;
}

/// The light in the painted ones: quiet blues, the two colours a person chose, or those of a set.
const Tone = enum {
    pond,
    orange,
    pink,
    set,

    fn of(accent: Accent) Tone {
        return switch (accent) {
            .blue_orange => .orange,
            .blue_pink => .pink,
            else => if (accent.set() != null) .set else .pond,
        };
    }
};

/// The one colour of "Still": a calm one by day and a deep one by night. White words can be read on all of them.
pub fn still(day: bool, accent: Accent) u24 {
    return switch (Tone.of(accent)) {
        .pond => if (day) 0x3c7ab3 else 0x203c59,
        .orange => if (day) 0x4f6bd0 else 0x2d3567,
        .pink => if (day) 0x8a55b0 else 0x3d3654,
        .set => accent.set().?.still[@intFromBool(day)],
    };
}
/// The wallpaper that is there until somebody chooses another one. Two colours are to be seen, so they bring their light,
/// and a set the one it comes from.
pub fn first(accent: Accent) Name {
    return switch (Tone.of(accent)) {
        .pond => .still,
        .orange, .pink => .afterglow,
        .set => .rim,
    };
}

pub const Look = struct {
    light: bool = false,
    accent: Accent = .pond,
    /// The colour of `plain`.
    plain: u24 = 0x222634,
    /// How far up its light reaches. The lock screen's breathes.
    reach: f32 = 1,
};

/// The colours a wallpaper takes from the design: they change with it. The others are its own.
const Ink = union(enum) { warm, warm_half, blue, deep, paper, clear, own: u24 };
const Stop = struct { f32, Ink };

/// As in CSS, in hundredths of the picture: how far it reaches, and where its middle is.
const Layer = union(enum) {
    round: struct { [2]f32, [2]f32, []const Stop },
    /// Which way it goes, in degrees: 180 is down.
    straight: struct { f32, []const Stop },
    flat: Ink,
};

fn own(c: u24) Ink {
    return .{ .own = c };
}

/// The uppermost first. The light rests at the edge of the desktop, away from the work.
const lights = struct {
    const afterglow_day = [_]Layer{
        .{ .round = .{ .{ 44, 32 }, .{ 17, 105 }, &.{ .{ 0, .warm }, .{ 94, .clear } } } },
        .{ .round = .{ .{ 79, 58 }, .{ 39, 115 }, &.{ .{ 10, own(0x7767ed) }, .{ 45, own(0x708fff) }, .{ 98, .clear } } } },
        .{ .straight = .{ 160, &.{ .{ 0, own(0xfaf8ff) }, .{ 100, own(0xb9cfff) } } } },
    };
    const afterglow_day_pond = [_]Layer{
        .{ .round = .{ .{ 44, 32 }, .{ 17, 105 }, &.{ .{ 0, own(0xffd97a) }, .{ 94, .clear } } } },
        .{ .round = .{ .{ 79, 58 }, .{ 39, 115 }, &.{ .{ 10, own(0x5d9fd3) }, .{ 45, own(0x86bbe2) }, .{ 98, .clear } } } },
        .{ .straight = .{ 160, &.{ .{ 0, own(0xf7fafc) }, .{ 100, own(0xb9d8ee) } } } },
    };
    // By night: a deep evening sky, not black.
    const afterglow = [_]Layer{
        .{ .round = .{ .{ 44, 32 }, .{ 17, 105 }, &.{ .{ 0, .warm }, .{ 94, .clear } } } },
        .{ .round = .{ .{ 79, 58 }, .{ 39, 115 }, &.{ .{ 10, own(0x7172ea) }, .{ 45, .blue }, .{ 98, .clear } } } },
        .{ .straight = .{ 160, &.{ .{ 0, own(0x171a37) }, .{ 100, own(0x2d3177) } } } },
    };
    const afterglow_pink = [_]Layer{
        .{ .round = .{ .{ 44, 32 }, .{ 17, 105 }, &.{ .{ 0, .warm }, .{ 94, .clear } } } },
        .{ .round = .{ .{ 79, 58 }, .{ 39, 115 }, &.{ .{ 10, own(0x716ef5) }, .{ 45, .blue }, .{ 98, .clear } } } },
        .{ .straight = .{ 160, &.{ .{ 0, own(0x1e1c2e) }, .{ 100, own(0x333163) } } } },
    };
    const afterglow_pond = [_]Layer{
        .{ .round = .{ .{ 44, 32 }, .{ 17, 105 }, &.{ .{ 0, .warm }, .{ 94, .clear } } } },
        .{ .round = .{ .{ 79, 58 }, .{ 39, 115 }, &.{ .{ 10, own(0x7aa7cd) }, .{ 45, .blue }, .{ 98, .clear } } } },
        .{ .straight = .{ 160, &.{ .{ 0, own(0x19314a) }, .{ 100, own(0x2e567c) } } } },
    };
    const afterglow_set = [_]Layer{
        .{ .round = .{ .{ 44, 32 }, .{ 17, 105 }, &.{ .{ 0, .warm }, .{ 94, .clear } } } },
        .{ .round = .{ .{ 79, 58 }, .{ 39, 115 }, &.{ .{ 10, .blue }, .{ 98, .clear } } } },
        .{ .straight = .{ 160, &.{ .{ 0, .paper }, .{ 100, .deep } } } },
    };
    const glow = [_]Layer{
        .{ .round = .{ .{ 47, 39 }, .{ 24, 104 }, &.{ .{ 0, .warm }, .{ 45, .warm_half }, .{ 72, .clear } } } },
        .{ .round = .{ .{ 78, 74 }, .{ 34, 112 }, &.{ .{ 0, .blue }, .{ 52, .deep }, .{ 88, .clear } } } },
        .{ .flat = .paper },
    };
    const dawn = [_]Layer{
        .{ .round = .{ .{ 70, 34 }, .{ 50, 106 }, &.{ .{ 0, .warm }, .{ 78, .clear } } } },
        .{ .round = .{ .{ 110, 80 }, .{ 50, 116 }, &.{ .{ 0, .blue }, .{ 52, .deep }, .{ 86, .clear } } } },
        .{ .flat = .paper },
    };
    const side = [_]Layer{
        .{ .round = .{ .{ 26, 62 }, .{ 102, 78 }, &.{ .{ 0, .warm }, .{ 80, .clear } } } },
        .{ .round = .{ .{ 58, 110 }, .{ 106, 74 }, &.{ .{ 0, .blue }, .{ 54, .deep }, .{ 88, .clear } } } },
        .{ .flat = .paper },
    };
    const two = [_]Layer{
        .{ .round = .{ .{ 44, 46 }, .{ 2, 104 }, &.{ .{ 0, .warm }, .{ 78, .clear } } } },
        .{ .round = .{ .{ 60, 72 }, .{ 98, -6 }, &.{ .{ 0, .blue }, .{ 54, .deep }, .{ 90, .clear } } } },
        .{ .flat = .paper },
    };
    const deep = [_]Layer{
        .{ .round = .{ .{ 90, 90 }, .{ 50, 120 }, &.{ .{ 0, .blue }, .{ 58, .deep }, .{ 92, .clear } } } },
        .{ .flat = .paper },
    };
};
fn layersOf(name: Name, look: *const Look) []const Layer {
    return switch (name) {
        .afterglow => if (look.light) switch (Tone.of(look.accent)) {
            .orange, .pink => &lights.afterglow_day,
            .pond => &lights.afterglow_day_pond,
            .set => &lights.afterglow_set,
        } else switch (Tone.of(look.accent)) {
            .orange => &lights.afterglow,
            .pink => &lights.afterglow_pink,
            .pond => &lights.afterglow_pond,
            .set => &lights.afterglow_set,
        },
        inline .glow, .dawn, .side, .two, .deep => |k| &@field(lights, @tagName(k)),
        .plain, .still, .horizon, .fold, .rim => unreachable,
    };
}

/// Red, green, blue and how much of it, all multiplied with that, up to 255.
fn colorOf(ink: Ink, look: *const Look) [4]f32 {
    const its = colorsOf(look);
    const c: u24 = switch (ink) {
        .clear => return @splat(0),
        .own => |c| c,
        .warm, .warm_half => its.warm,
        .blue => its.blue,
        .deep => its.deep,
        .paper => its.paper,
    };
    const p = parts(c);
    const a: f32 = if (ink == .warm_half) 0.5 else 1;
    return .{ p[0] * a, p[1] * a, p[2] * a, a };
}
const Colors = struct { warm: u24, blue: u24, deep: u24, paper: u24 };
fn colorsOf(look: *const Look) Colors {
    return if (look.light) switch (Tone.of(look.accent)) {
        .orange => .{ .warm = 0xff541e, .blue = 0x4a5cff, .deep = 0xaab6ff, .paper = 0xe9ecf5 },
        .pink => .{ .warm = 0xf6207c, .blue = 0x4a5cff, .deep = 0xaab6ff, .paper = 0xe9ecf5 },
        .pond => .{ .warm = 0xfff0c9, .blue = 0xb4d8f3, .deep = 0x79b0dc, .paper = 0x3c7ab3 },
        .set => ofSet(look),
    } else switch (Tone.of(look.accent)) {
        .orange => .{ .warm = 0xff7440, .blue = 0x5868ff, .deep = 0x33378c, .paper = 0x1e2143 },
        .pink => .{ .warm = 0xf573ad, .blue = 0x5868ff, .deep = 0x383674, .paper = 0x262338 },
        .pond => .{ .warm = 0xc9d6de, .blue = 0x6d9fca, .deep = 0x33618a, .paper = 0x203c59 },
        .set => ofSet(look),
    };
}
fn ofSet(look: *const Look) Colors {
    const c = look.accent.set().?;
    return if (look.light)
        .{ .warm = c.light[1], .blue = c.light[0], .deep = mixed(c.light[0], 0xffffff, 0.55), .paper = mixed(c.light[0], 0xf4f5f7, 0.9) }
    else
        .{ .warm = c.light[1], .blue = c.light[0], .deep = mixed(c.still[0], c.light[0], 0.25), .paper = mixed(c.still[0], 0x101216, 0.45) };
}
/// `to` is 1: all of the second.
fn mixed(a: u24, b: u24, to: f32) u24 {
    var out: u24 = 0;
    for (parts(a), parts(b)) |x, y| out = out << 8 | @as(u24, @intFromFloat(@round(x + (y - x) * to)));
    return out;
}
fn parts(c: u24) [3]f32 {
    return .{ @floatFromInt(c >> 16), @floatFromInt(c >> 8 & 0xff), @floatFromInt(c & 0xff) };
}

/// Paints `width` × `height` solid pixels.
pub fn paint(pixels: []u32, width: u32, height: u32, name: Name, look: *const Look) void {
    std.debug.assert(pixels.len >= @as(usize, width) * height);
    switch (name) {
        .plain, .still => @memset(pixels[0 .. @as(usize, width) * height], 0xff000000 | @as(u32, if (name == .still) still(look.light, look.accent) else look.plain)),
        .horizon => horizon(pixels, width, height, look),
        .fold => fold(pixels, width, height),
        .rim => rim(pixels, width, height, look),
        else => light(pixels, width, height, layersOf(name, look), look),
    }
}

const n = 8;
const V = @Vector(n, f32);
const U = @Vector(n, u32);
const I = @Vector(n, i32);

fn s(v: f32) V {
    return @splat(v);
}

// ── lights over each other ───────────────────────────────────────────────────────────────────

const fineness = 1024;
/// The colours from a layer's beginning to its end.
const Ramp = [fineness + 1][4]f32;

fn rampOf(stops: []const Stop, look: *const Look, out: *Ramp) void {
    for (out, 0..) |*o, i| {
        const at = @as(f32, @floatFromInt(i)) * (100.0 / @as(f32, fineness));
        var k: usize = 0;
        while (k + 1 < stops.len and at > stops[k + 1][0]) k += 1;
        const a = colorOf(stops[k][1], look);
        if (k + 1 == stops.len or at <= stops[k][0]) {
            o.* = a;
            continue;
        }
        const b = colorOf(stops[k + 1][1], look);
        const f = (at - stops[k][0]) / (stops[k + 1][0] - stops[k][0]);
        for (o, a, b) |*v, x, y| v.* = x + (y - x) * f;
    }
}

fn light(pixels: []u32, width: u32, height: u32, layers: []const Layer, look: *const Look) void {
    const w: f32 = @floatFromInt(width);
    const h: f32 = @floatFromInt(height);
    const most = 5;
    var ramps: [most]Ramp = undefined;
    for (layers, ramps[0..layers.len]) |layer, *r| switch (layer) {
        .round => |g| rampOf(g[2], look, r),
        .straight => |g| rampOf(g[1], look, r),
        .flat => |c| @memset(r, colorOf(c, look)),
    };
    const steps: V = @floatFromInt(std.simd.iota(i32, n));
    for (0..height) |py| {
        const y = @as(f32, @floatFromInt(py)) + 0.5;
        const row = pixels[py * width ..][0..width];
        var px: usize = 0;
        while (px < width) : (px += n) {
            const x = s(@as(f32, @floatFromInt(px)) + 0.5) + steps;
            const many = @min(n, width - px);
            var sum: [n][3]f32 = @splat(@splat(0));
            var i = layers.len;
            while (i > 0) {
                i -= 1;
                const at: V = switch (layers[i]) {
                    .round => |g| at: {
                        const dx = (x - s(g[1][0] / 100 * w)) / s(g[0][0] / 100 * w);
                        const dy = (y - g[1][1] / 100 * h) / (g[0][1] / 100 * h * look.reach);
                        break :at @sqrt(dx * dx + s(dy * dy));
                    },
                    .straight => |g| at: {
                        const angle = g[0] * std.math.pi / 180;
                        const way = [2]f32{ @sin(angle), -@cos(angle) };
                        const long = @abs(w * way[0]) + @abs(h * way[1]);
                        break :at ((x - s(w / 2)) * s(way[0]) + s((y - h / 2) * way[1])) / s(long) + s(0.5);
                    },
                    .flat => s(0),
                };
                const place: [n]u32 = @as(U, @intCast(@as(I, @intFromFloat(@min(s(fineness), @max(s(0), at * s(fineness) + s(0.5)))))));
                for (0..many) |k| {
                    const c = &ramps[i][place[k]];
                    for (&sum[k], c[0..3]) |*o, v| o.* = o.* * (1 - c[3]) + v;
                }
            }
            // A soft light would show steps: a little noise, less than anybody sees, hides them.
            const grain: [n]f32 = noise(@intCast(px), @intCast(py));
            for (0..many) |k| row[px + k] = pack(sum[k], grain[k]);
        }
    }
}

fn pack(c: [3]f32, grain: f32) u32 {
    var out: u32 = 0xff;
    for (c) |v| out = out << 8 | @as(u32, @intFromFloat(std.math.clamp(v + grain, 0, 255)));
    return out;
}

// ── cloth ────────────────────────────────────────────────────────────────────────────────────

const Cloth = struct {
    /// Its upper edge: a curve from the left to the right. Below it, all is cloth.
    edge: [4][2]f32,
    /// Where its colours begin and end, in parts of its own width and height.
    from: [2]f32,
    to: [2]f32,
    stops: []const Stop,
};
const sea = [_]Stop{ .{ 0, own(0x080f25) }, .{ 42, own(0x131940) }, .{ 66, own(0x443994) }, .{ 100, own(0x080d24) } };
const cloths = [_]Cloth{
    .{ .edge = .{ .{ 0, 0 }, .{ 533, 0 }, .{ 1067, 0 }, .{ 1600, 0 } }, .from = .{ 0, 0 }, .to = .{ 0.75, 1 }, .stops = &sea },
    .{ .edge = .{ .{ -50, 180 }, .{ 650, 780 }, .{ 870, 58 }, .{ 1700, 0 } }, .from = .{ 0.05, 0.1 }, .to = .{ 0.86, 0.58 }, .stops = &.{ .{ 0, own(0x232465) }, .{ 35, own(0x5654d5) }, .{ 61, own(0xae96fd) }, .{ 79, own(0xf4c2c1) }, .{ 100, own(0xff8556) } } },
    .{ .edge = .{ .{ -50, 205 }, .{ 650, 783 }, .{ 910, 80 }, .{ 1700, 240 } }, .from = .{ 0.1, 0.23 }, .to = .{ 0.8, 0.73 }, .stops = &.{ .{ 0, own(0x0c153a) }, .{ 40, own(0x232882) }, .{ 74, own(0x6767fb) }, .{ 100, own(0xdfb9f8) } } },
    .{ .edge = .{ .{ -50, 215 }, .{ 670, 808 }, .{ 805, 202 }, .{ 1700, 450 } }, .from = .{ 0.3, 1 }, .to = .{ 0.85, 0.12 }, .stops = &.{ .{ 0, own(0x080c26) }, .{ 45, own(0x151c57) }, .{ 75, own(0x3c4adc) }, .{ 100, own(0x707fff) } } },
    .{ .edge = .{ .{ -50, 245 }, .{ 700, 835 }, .{ 740, 337 }, .{ 1700, 730 } }, .from = .{ 0, 0 }, .to = .{ 0.75, 1 }, .stops = &sea },
};
/// The picture they were drawn in. The screen is filled with it, what doesn't fit is cut.
const cloth_size = [2]f32{ 1600, 960 };
const cloth_end = 1050;

fn bezier(p: *const [4][2]f32, at: f32, k: usize) f32 {
    const u = 1 - at;
    return u * u * u * p[0][k] + 3 * u * u * at * p[1][k] + 3 * u * at * at * p[2][k] + at * at * at * p[3][k];
}
/// How high the edge is over `x`, and how steep.
fn edgeAt(c: *const Cloth, x: f32) [2]f32 {
    var low: f32 = 0;
    var top: f32 = 1;
    for (0..20) |_| {
        const mid = (low + top) / 2;
        if (bezier(&c.edge, mid, 0) < x) low = mid else top = mid;
    }
    const at = (low + top) / 2;
    const d = 0.001;
    const a = [2]f32{ @max(0, at - d), @min(1, at + d) };
    return .{ bezier(&c.edge, at, 1), (bezier(&c.edge, a[1], 1) - bezier(&c.edge, a[0], 1)) / (bezier(&c.edge, a[1], 0) - bezier(&c.edge, a[0], 0)) };
}

fn fold(pixels: []u32, width: u32, height: u32) void {
    const w: f32 = @floatFromInt(width);
    const h: f32 = @floatFromInt(height);
    const k = @max(w / cloth_size[0], h / cloth_size[1]);
    var ramps: [cloths.len]Ramp = undefined;
    var tops: [cloths.len]f32 = undefined;
    for (&cloths, &ramps, &tops) |*c, *r, *top| {
        rampOf(c.stops, &.{}, r);
        top.* = c.edge[0][1];
        for (0..257) |i| top.* = @min(top.*, bezier(&c.edge, @as(f32, @floatFromInt(i)) / 256, 1));
    }
    for (0..width) |px| {
        const x = (@as(f32, @floatFromInt(px)) + 0.5 - w / 2) / k + cloth_size[0] / 2;
        var edges: [cloths.len][2]f32 = undefined;
        for (&cloths, &edges) |*c, *e| {
            const at = edgeAt(c, x);
            e.* = .{ at[0], k / @sqrt(1 + at[1] * at[1]) };
        }
        edges[0] = .{ -1e6, 1 };
        for (0..height) |py| {
            const y = (@as(f32, @floatFromInt(py)) + 0.5 - h / 2) / k + cloth_size[1] / 2;
            var sum: [3]f32 = @splat(0);
            for (&cloths, &edges, &ramps, tops, 0..) |*c, e, *r, top, i| {
                const much = std.math.clamp((y - e[0]) * e[1] + 0.5, 0, 1);
                if (much == 0) continue;
                const left: f32 = if (i == 0) 0 else -50;
                const wide: f32 = if (i == 0) 1600 else 1750;
                const high: f32 = if (i == 0) 960 else cloth_end - top;
                const p = [2]f32{ (x - left) / wide - c.from[0], (y - top) / high - c.from[1] };
                const d = [2]f32{ c.to[0] - c.from[0], c.to[1] - c.from[1] };
                const at = (p[0] * d[0] + p[1] * d[1]) / (d[0] * d[0] + d[1] * d[1]);
                const color = &r[@intFromFloat(std.math.clamp(at, 0, 1) * fineness + 0.5)];
                for (&sum, color[0..3]) |*o, v| o.* += (v - o.*) * much;
            }
            pixels[py * width + px] = pack(sum, noise(@intCast(px), @intCast(py))[0]);
        }
    }
}

// ── light behind a rim ───────────────────────────────────────────────────────────────────────

/// Something large and dark stands before the light: along its rim it is palest, and away from it, it goes through the
/// colours into the deep. By day the light is a band on pale paper: deep at the rim, and it fades upwards.
fn rim(pixels: []u32, width: u32, height: u32, look: *const Look) void {
    const w: f32 = @floatFromInt(width);
    const h: f32 = @floatFromInt(height);
    const day = look.light;
    const its = colorsOf(look);
    const five: [5]u24 = if (look.accent.set()) |c| c.five else .{ mixed(its.warm, 0xffffff, 0.5), its.warm, its.blue, its.deep, its.paper };
    const paper: u24 = mixed(five[0], 0xf5f6f8, 0.8);
    const stops: [7]Stop = if (day) .{
        .{ 0, own(five[4]) },
        .{ 9, own(five[3]) },
        .{ 24, own(five[2]) },
        .{ 42, own(five[1]) },
        .{ 60, own(mixed(five[1], paper, 0.62)) },
        .{ 84, own(paper) },
        .{ 100, own(paper) },
    } else .{
        .{ 0, own(mixed(five[0], 0xffffff, 0.35)) },
        .{ 5, own(five[0]) },
        .{ 16, own(five[1]) },
        .{ 36, own(five[2]) },
        .{ 66, own(five[3]) },
        .{ 100, own(mixed(five[3], five[4], 0.6)) },
        .{ 100, own(mixed(five[3], five[4], 0.6)) },
    };
    var ramp: Ramp = undefined;
    rampOf(&stops, look, &ramp);
    // What stands before it: nearly black in the set's deepest colour, or paper with a trace of the light on it.
    const body = parts(if (day) mixed(five[0], 0xf7f8fa, 0.72) else mixed(five[4], 0x08090c, 0.6));
    const lit = parts(if (day) mixed(five[1], paper, 0.75) else mixed(five[3], five[4], 0.35));
    // Its rim is part of a circle far wider than the screen, whose middle lies below at the right.
    const long = @max(w, h * 1.6);
    const middle = [2]f32{ w * 0.5 + long * 0.34, h * 0.60 + long * 0.98 };
    const radius = long * 1.02;
    const steps: V = @floatFromInt(std.simd.iota(i32, n));
    for (0..height) |py| {
        const dy = @as(f32, @floatFromInt(py)) + 0.5 - middle[1];
        const row = pixels[py * width ..][0..width];
        var px: usize = 0;
        while (px < width) : (px += n) {
            const dx = s(@as(f32, @floatFromInt(px)) + 0.5 - middle[0]) + steps;
            // How far outside the rim, in pixels. The light is wider at the left, as if it stood there.
            const far = @sqrt(dx * dx + s(dy * dy)) - s(radius);
            const wide = s(h * @as(f32, if (day) 0.50 else 0.74)) * (s(1) + s(0.35) * clamp(s(0.5) - (dx + s(middle[0])) / s(w)));
            const place: [n]u32 = @as(U, @intCast(@as(I, @intFromFloat(clamp(far / wide) * s(fineness) + s(0.5)))));
            // A sharp rim, but no steps in it.
            const cover: [n]f32 = clamp(s(0.5) - far / s(@max(1, h * 0.0022)));
            const near: [n]f32 = exp(@min(s(0), far) / s(h * @as(f32, if (day) 0.10 else 0.045)));
            const grain: [n]f32 = noise(@intCast(px), @intCast(py));
            for (0..@min(n, width - px)) |k| {
                var sum = ramp[place[k]][0..3].*;
                for (&sum, body, lit) |*o, b, l| o.* += (b + (l - b) * near[k] * 0.8 - o.*) * cover[k];
                row[px + k] = pack(sum, grain[k]);
            }
        }
    }
}

// ── Watchtower's light ───────────────────────────────────────────────────────────────────────

/// A wide soft arc from blue to a warm ember, that breaks into fine grain. The first wallpaper of
/// ryo-cage, whose code this is.
fn horizon(pixels: []u32, width: u32, height: u32, look: *const Look) void {
    const w: f32 = @floatFromInt(width);
    const h: f32 = @floatFromInt(height);
    const day = look.light;
    const its = colorsOf(look);
    const paper = parts(if (day) switch (Tone.of(look.accent)) {
        .orange, .pink => 0xf1f3f8,
        .pond => 0xf1f4f7,
        .set => its.paper,
    } else its.paper);
    const cool = parts(switch (Tone.of(look.accent)) {
        .orange, .pink => if (day) 0x2639d7 else its.blue,
        .pond => if (day) 0x3c7ab3 else its.blue,
        .set => its.blue,
    });
    const deep = parts(switch (Tone.of(look.accent)) {
        .orange, .pink => if (day) 0x0d0f3e else its.deep,
        .pond => if (day) 0x1c3754 else its.deep,
        .set => if (day) look.accent.set().?.still[0] else its.deep,
    });
    const hot = parts(switch (Tone.of(look.accent)) {
        .orange, .pink => its.warm,
        .pond => if (day) 0xffd97a else its.warm,
        .set => its.warm,
    });
    const strong: f32 = if (day) 0.96 else 1;
    const steps: V = @floatFromInt(std.simd.iota(i32, n));
    for (0..height) |py| {
        const y = s((@as(f32, @floatFromInt(py)) + 0.5) / h);
        const row = pixels[py * width ..][0..width];
        var px: usize = 0;
        while (px < width) : (px += n) {
            const x = (s(@as(f32, @floatFromInt(px)) + 0.5) + steps) / s(w);
            // Low at the left, higher towards the right, with a slow swell.
            const u = x - s(0.66);
            const top = s(0.80) - s(0.36) * exp(-u * u * s(5.2)) + s(0.035) * swell(x * s(1.7) + s(0.2));
            const above = (top - y) / s(0.235);
            const below = @max(s(0), y - top);
            const sky = exp(-(@max(s(0), above) * @max(s(0), above)) * s(1.9));
            const floor = clamp(s(1) - below * s(0.16));
            const ends = smooth(clamp((x + s(0.10)) / s(0.55))) * smooth(clamp((s(1.18) - x) / s(0.34)));
            const raw = sky * floor * ends;
            const alpha = raw * raw * (s(3) - raw - raw) * s(strong);

            // Warm where it is deepest, blue above, and a dark seam between them.
            const v = x - s(0.70);
            const heart = s(0.30) * exp(-v * v * s(9.5));
            const d = (below - (s(0.52) - heart)) / s(0.085);
            const warm = clamp(s(1) / (s(1) + exp(-d)));
            const seam = exp(-(d + s(1.7)) * (d + s(1.7)) * s(0.16)) * s(if (day) 0.55 else 0.72);
            const pale = clamp(above) * s(if (day) 0.30 else 0.16);

            const grain = noise(@intCast(px), @intCast(py));
            // Dense light is whole, thin light falls apart into dots.
            const thin = clamp((alpha * s(1.42) - grain) / s(0.42));
            const much = s(0.42) * alpha + s(0.58) * thin * clamp(alpha * s(1.25));
            const jitter = (grain - s(0.5)) * s(if (day) 20 else 26) * much;
            var out: U = @splat(0xff);
            inline for (0..3) |k| {
                var c = s(cool[k]) + (s(hot[k]) - s(cool[k])) * warm;
                c += (s(deep[k]) - c) * seam;
                c += (s(255) - c) * pale;
                const page = s(paper[k]);
                const fits = @min(s(255), @max(s(0), page + (c - page) * much + jitter + s(0.5)));
                out = out << @splat(8) | @as(U, @intCast(@as(I, @intFromFloat(fits))));
            }
            const left = width - px;
            if (left >= n) row[px..][0..n].* = out else for (row[px..], 0..) |*pixel, i| {
                pixel.* = @as([n]u32, out)[i];
            }
        }
    }
}

fn clamp(v: V) V {
    return @min(s(1), @max(s(0), v));
}
fn smooth(v: V) V {
    return v * v * (s(3) - v - v);
}
/// A slow wave, from -1 to 1, one for each whole number.
fn swell(v: V) V {
    const half = (v - @floor(v)) * s(2) - s(1);
    return s(4) * half * (s(1) - @abs(half));
}
fn exp(v: V) V {
    const x = @max(s(-80), @min(s(80), v)) * s(std.math.log2e);
    const whole = @floor(x);
    const part = x - whole;
    const p = s(1) + part * (s(0.695556) + part * (s(0.226173) + part * s(0.0781455)));
    const bits: U = @intCast(@as(I, @intFromFloat(whole)) + @as(I, @splat(127)));
    return p * @as(V, @bitCast(bits << @splat(23)));
}
/// From 0 to 1, a different one for each pixel, and always the same one.
fn noise(x: u32, y: u32) V {
    const steps: U = std.simd.iota(u32, n);
    var v = (@as(U, @splat(x)) +% steps) *% @as(U, @splat(0x9e3779b1)) +% @as(U, @splat(y *% 0x85ebca77));
    v ^= v >> @splat(15);
    v *%= @splat(0x2c1b3c6d);
    v ^= v >> @splat(12);
    v *%= @splat(0x297a2d39);
    v ^= v >> @splat(15);
    return @as(V, @floatFromInt(@as(I, @intCast(v >> @splat(8))))) * s(1.0 / 16777216.0);
}

const t = std.testing;

/// The parts of the desktop's edges where a panel may stand right on the picture, and whether they are bright.
pub const Bright = packed struct(u8) {
    top_left: bool = false,
    top: bool = false,
    top_right: bool = false,
    bottom_left: bool = false,
    bottom: bool = false,
    bottom_right: bool = false,
    left: bool = false,
    right: bool = false,

    /// From here on dark words are easier to read than white ones, as people see it: by the sums alone it would be
    /// earlier, but on colours of middling light white looks better.
    const from = 0.28;

    pub fn of(pixels: []const u32, width: u32, height: u32) Bright {
        // A panel at the top is about so high, and a dock at the bottom.
        const high = [2]u32{ @max(1, height / 32), @max(1, height / 16) };
        var bits: u8 = 0;
        for (0..6) |i| {
            const low = i >= 3;
            const rows = high[@intFromBool(low)];
            const y = if (low) height - rows else 0;
            const x = ([3]u32{ 0, width / 4, @min(width - 1, width - width / 4) })[i % 3];
            const to = ([3]u32{ @max(1, width / 4), @max(width / 4 + 1, width - width / 4), width })[i % 3];
            if (amount(pixels, width, .{ x, y, @min(to, width), y + rows }) > from) bits |= @as(u8, 1) << @intCast(i);
        }
        // And one at a side, along its middle half.
        const wide = @max(1, width / 28);
        for ([2]u32{ 0, width - wide }, 6..) |x, i| {
            if (amount(pixels, width, .{ x, height / 4, x + wide, @max(height / 4 + 1, height - height / 4) }) > from) bits |= @as(u8, 1) << @intCast(i);
        }
        return @bitCast(bits);
    }
    /// How much light there is on average, from 0 to 1. Every fourth pixel is enough.
    fn amount(pixels: []const u32, width: u32, q: [4]u32) f32 {
        var sum: f64 = 0;
        var many: f64 = 0;
        var y = q[1];
        while (y < q[3]) : (y += 4) {
            var x = q[0];
            while (x < q[2]) : (x += 4) {
                sum += luminance(pixels[@as(usize, y) * width + x]);
                many += 1;
            }
        }
        return @floatCast(sum / @max(1, many));
    }
    /// How bright people see a colour, from 0 to 1.
    fn luminance(p: u32) f32 {
        var sum: f32 = 0;
        for (parts(@truncate(p)), [3]f32{ 0.2126, 0.7152, 0.0722 }) |v, much| {
            const c = v / 255;
            sum += much * if (c <= 0.04045) c / 12.92 else std.math.pow(f32, (c + 0.055) / 1.055, 2.4);
        }
        return sum;
    }
};

test "the bright parts of a picture's edges are known" {
    var pixels: [320 * 180]u32 = @splat(0xff102030);
    try t.expectEqual(Bright{}, Bright.of(&pixels, 320, 180));
    // Bright at the top right, and along all of the lower edge.
    for (0..180) |y| for (0..320) |x| if (y >= 160 or y < 10 and x >= 240) {
        pixels[y * 320 + x] = 0xffe8ecf0;
    };
    try t.expectEqual(Bright{ .top_right = true, .bottom_left = true, .bottom = true, .bottom_right = true }, Bright.of(&pixels, 320, 180));
    var one: [1]u32 = .{0xffffffff};
    for (45..135) |y| @memset(pixels[y * 320 ..][300..320], 0xffe8ecf0);
    try t.expect(Bright.of(&pixels, 320, 180).right and !Bright.of(&pixels, 320, 180).left);
    try t.expectEqual(@as(u8, 255), @as(u8, @bitCast(Bright.of(&one, 1, 1))));
}

test "every one is solid at any width, and each design has its own" {
    const gpa = t.allocator;
    for (std.enums.values(Name)) |name| for ([_]u32{ 1, 7, 8, 333 }) |w| {
        const pixels = try gpa.alloc(u32, w * 90);
        defer gpa.free(pixels);
        var seen: [4]u64 = undefined;
        for ([_]Look{ .{}, .{ .light = true }, .{ .accent = .blue_orange }, .{ .accent = .blue_pink } }, &seen) |look, *print| {
            @memset(pixels, 0);
            paint(pixels, w, 90, name, &look);
            for (pixels) |p| try t.expectEqual(@as(u32, 0xff), p >> 24);
            print.* = std.hash.Wyhash.hash(0, std.mem.sliceAsBytes(pixels));
        }
        if (w == 333 and name != .plain and name != .fold) {
            for (seen, 0..) |a, i| for (seen[0..i]) |b| try t.expect(a != b);
        }
    };
}

test "a colour is called by its number" {
    for (solids) |one| {
        try t.expectEqual(Name.plain, Name.of(one[0]).?);
        try t.expectEqualStrings(one[1], solidTitle(one[0]));
    }
    try t.expectEqual(@as(u24, 0x336698), solid("#336698").?);
    try t.expectEqualStrings("#12ab9F", solidTitle("#12ab9F"));
    for ([_][]const u8{ "plain", "#12345", "#1234567", "#12_456", "#+12345", "336698x", "" }) |no| try t.expectEqual(null, Name.of(no));
}

test "colours lie where the design has them" {
    const w = 482;
    var pixels: [w * 236]u32 = undefined;
    const day: Look = .{ .light = true, .accent = .blue_orange };
    const orange: Look = .{ .accent = .blue_orange };
    const pink: Look = .{ .accent = .blue_pink };
    // Read from the design's own pictures of this size.
    const places = [3][2]u32{ .{ 100, 225 }, .{ 240, 150 }, .{ 440, 60 } };
    for ([_]struct { Name, Look, [3]u24 }{
        .{ .afterglow, orange, .{ 0xc9707e, 0x2b3175, 0x222658 } },
        .{ .afterglow, pink, .{ 0xc370c8, 0x313268, 0x292749 } },
        .{ .afterglow, .{ .accent = .grey }, .{ 0xacc4d8, 0x305476, 0x234464 } },
        .{ .afterglow, .{ .light = true }, .{ 0xd6ce9b, 0xc6dff1, 0xd5e7f4 } },
        .{ .glow, pink, .{ 0xc969af, 0x302d59, 0x262338 } },
        .{ .dawn, day, .{ 0xb484b3, 0xc2cbfb, 0xe9ecf5 } },
        .{ .two, day, .{ 0xf2af9f, 0xe9ecf5, 0x9aa7ff } },
        .{ .deep, orange, .{ 0x3d44ab, 0x303482, 0x1e2143 } },
        .{ .fold, orange, .{ 0x332e77, 0x24245e, 0x5253d5 } },
        .{ .two, .{ .light = true }, .{ 0x8aaabc, 0x3c7ab3, 0x82b6df } },
        .{ .still, .{ .accent = .grey }, @splat(0x203c59) },
        .{ .plain, .{ .plain = 0x123456 }, @splat(0x123456) },
    }) |c| {
        paint(&pixels, w, 236, c[0], &c[1]);
        for (places, c[2]) |p, want| for (parts(want), parts(@truncate(pixels[p[1] * w + p[0]]))) |x, y| try t.expectApproxEqAbs(x, y, 2);
    }
}
