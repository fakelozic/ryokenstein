//! The design's colours and sizes, as they were settled on 2026-12-24, and in one grey since 2026-12-26.

const std = @import("std");
const zui = @import("zui");
const Color = zui.draw.Color;
const Accent = @import("prefs.zig").Accent;
const walls = @import("walls");

/// How large the panel is: the bar at the top, or the one at the bottom with the apps in it.
pub const Bar = struct {
    high: f32,
    /// A button's ground, and from one sign to the next.
    button: f32,
    step: f32,
    sign: f32,
    /// Where the dot of what waits lies, from a sign's middle.
    dot: [2]f32,
    /// A workspace's ground, a square, and from one to the next.
    space: f32,
    spaces: f32,
    /// The same for dots, as even as the bar is high, or each would lie between two pixels. The one of the workspace
    /// one is on is as long as from one to the next.
    point: f32,
    points: f32,
    text: f32,
    clock: f32,
    /// The icon of an app that goes on in the background.
    tray: f32,
    /// From one app to the next at most, and the room of the ring before them.
    cell: f32,
    ring: f32,
    /// How wide the ring itself is: even as the bar is high, or it stands between two pixels.
    circle: f32,
    /// From the clock to the edge of the screen, and the strip in it that shows the desktop.
    end: f32,
    strip: f32,

    pub fn mid(b: *const Bar) f32 {
        return b.high / 2;
    }
    /// The ground of a button that begins at `x`.
    pub fn ground(b: *const Bar, x: f32, w: f32) zui.draw.Rect {
        return .{ .x = x, .y = (b.high - b.button) / 2, .w = w, .h = b.button };
    }
    /// That of a sign.
    pub fn place(b: *const Bar, x: f32) zui.draw.Rect {
        return b.ground(x, b.step - 2);
    }
    /// How large its signs are, of what they are drawn for.
    pub fn signs(b: *const Bar) f32 {
        return b.sign / 20;
    }
};
/// A workspace without windows is a dot of this size, among larger dots and among numbers alike, and so strong.
pub const empty = struct {
    pub const size = 4;
    pub const strength = 0.62;
};
pub const bar_top: Bar = .{ .high = 30, .button = 24, .step = 30, .sign = 18, .dot = .{ 7.5, -8 }, .space = 22, .spaces = 25, .point = 8, .points = 20, .text = 13, .clock = 13, .tray = 17, .cell = 36, .ring = 34, .circle = 18, .end = 10, .strip = 9 };
pub const bar_low: Bar = .{ .high = 36, .button = 30, .step = 32, .sign = 19, .dot = .{ 8, -8.5 }, .space = 24, .spaces = 27, .point = 8, .points = 20, .text = 14, .clock = 15, .tray = 20, .cell = 38, .ring = 36, .circle = 20, .end = 13, .strip = 10 };
pub const dock = struct {
    /// Between its edge and the cells, and how round it is.
    pub const pad = 5;
    pub const round = 16;
    /// Above and below the icons.
    pub const above = 10;
    pub const below = 11;
    /// The ring and its line, as parts of an icon.
    pub const ring = 22.0 / 28.0;
    pub const line = 2.0 / 28.0;
};
/// What opens from it keeps so far away, from it and from the screen's edges.
pub const gap = 8;
/// Around what opens: room for its shadow.
pub const margin = 56;
/// Every surface's corners, and those of all that lies in one.
pub const round = 11;
pub const inner = 5;
/// A window's own, as ryo-cage cuts them.
pub const window = 12;
/// The corners' shape, as every window has it: Apple's curve, to within a hundredth of the radius. It begins to bend
/// earlier than a circle's, so the same corner has a bigger radius here. DESIGN.md, "Corners".
pub const exponent = 3.3;

/// The kinds of menus. A place says which kind its menu is. A wish about one place changes that kind, or gives the place
/// a kind of its own; never the others.
pub const Menu = struct {
    /// How high a row is, and how large its words are.
    row: f32,
    words: f32,

    /// The right mouse button on something of ours. Small and calm: there is little to read, and the hand is already here.
    pub const ours: Menu = .{ .row = 24, .words = 13 };
    /// That of an app which goes on in the background.
    pub const app: Menu = .{ .row = 24, .words = 13 };
    /// Behind the arrow: those apps, by name.
    pub const behind: Menu = .{ .row = 24, .words = 13 };
    /// What turns the computer off, and what is about the person: in the app menu and on the lock screen.
    pub const ways: Menu = .{ .row = 24, .words = 13 };
};
/// The kinds of heads of what opens: how high, how large the name is, and how far in it begins.
pub const Head = struct {
    high: f32,
    words: f32 = 15,
    in: f32 = 16,

    pub const sound: Head = .{ .high = 38, .words = 14, .in = 14 };
    pub const bell: Head = .{ .high = 36, .words = 14, .in = 14 };
    pub const month: Head = .{ .high = 44 };
    /// Two lines.
    pub const net: Head = .{ .high = 56, .words = 13, .in = 14 };
};
/// The icon of an app that goes on in the background, on the panel: the largest it gets.
pub const waiting = 22;

/// What the window program does behind glass. Nothing below is darker than `least` or brighter than `most` in it: a
/// white window behind the dark menu would be a bright patch, however soft.
pub const Film = struct {
    blur: f32,
    saturation: f32,
    brightness: f32,
    least: f32 = 0,
    most: f32 = 1,

    /// What the window program makes of one even colour behind the glass, for the tests here: the sums are those of
    /// `glass_fragment` in ryo-cage's frost.zig.
    pub fn of(f: Film, c: Color) Color {
        const grey = 0.213 * c.r + 0.715 * c.g + 0.072 * c.b;
        var by: f32 = 1;
        var more: f32 = 0;
        if (f.most < 1) by = held(grey, f.most) / @max(grey, 0.0001);
        if (f.least > 0) more = 1 - held(1 - grey, 1 - f.least) - grey;
        var out = c;
        for ([_]*f32{ &out.r, &out.g, &out.b }) |v| v.* = @min(1, @min(1, std.math.clamp(grey + (v.* - grey) * f.saturation, 0, 1) * by + more) * f.brightness);
        return out;
    }
    fn held(v: f32, most: f32) f32 {
        const from = most * 0.55;
        const room = most - from;
        return if (v <= from) v else from + room * (1 - @exp((from - v) / room));
    }
    /// The hardest colour there can be behind words in `ink`: the least contrast they get with `tints` over the glass, one
    /// over the other.
    pub fn hardest(f: Film, ink: Color, tints: []const Color) f32 {
        var least: f32 = 99;
        for (0..9) |r| for (0..9) |g| for (0..9) |b| {
            var seen = f.of(.{ .r = @as(f32, @floatFromInt(r)) / 8, .g = @as(f32, @floatFromInt(g)) / 8, .b = @as(f32, @floatFromInt(b)) / 8, .a = 1 });
            for (tints) |t| seen = seen.mix(t.withAlpha(1), t.a);
            least = @min(least, zui.draw.color.contrast(ink, seen));
        };
        return least;
    }
};

pub const Pal = struct {
    light: bool,
    paper: Color,
    bar: Color,
    pop: Color,
    ink: Color,
    txt: Color,
    sub: Color,
    dim: Color,
    /// Over anything: a line, what is chosen, what the mouse is on, a field.
    hair: Color,
    on: Color,
    over: Color,
    flat: Color,
    hot: Color,
    hot_ink: Color,
    cool: Color,
    track: Color,
    /// A switch that is off: it is told from the ground, and its white knob from it.
    off: Color,
    good: Color,
    /// Something is wrong, or nearly: words, lines and signs.
    warn: Color,
    /// What waits: a dot, or a number in `note_ink` on it.
    note: Color,
    note_ink: Color,
    /// Where one is: the app in use, and what nobody may overlook.
    sun: Color,
    sun_ink: Color,
    /// The workspace one is on, and the ground under its number.
    mark: Color,
    mark_ground: Color,
    /// Under an app that is open, but not the one in use.
    seat: Color = undefined,
    shade: Color,
    /// Around what lies over something else: in the dark a menu and a page have almost the same colour.
    edge: Color,
    /// Messages that lie under another one, the upper first, and their edge. Light on light they are told apart by a
    /// darker tone; in the dark the edge does it.
    sheets: [2]Color = undefined,
    sheet_edge: Color = undefined,
    /// Over what glass shows: as little as words can be read on. With more of it nobody sees the difference between the
    /// see-through and the solid one.
    glass: Color,
    film: Film,
    /// So much of `bar` lies over the glass of the panel and the dock. The light ones need more, or they
    /// turn grey over a dark picture.
    bar_tint: f32,
    light_blue: Color,
    light_deep: Color,
    light_warm: Color,

    /// Cool grey, the same whatever the wallpaper and the accent are. What can be chosen and where one is have the
    /// accent, and only what waits is always orange.
    pub fn of(light: bool, accent: Accent) Pal {
        var p: Pal = if (light) .{
            .light = true,
            .paper = .hex(0xf2f4f5),
            .bar = .hex(0xf3f5f6),
            .pop = .hex(0xfbfcfd),
            .ink = .hex(0x1a1e20),
            .txt = .hex(0x353b3f),
            .sub = .hex(0x535a60),
            .dim = .hex(0x636b71),
            .hair = .hexAlpha(0x1a1e20, 0.12),
            .on = .hexAlpha(0x1a1e20, 0.12),
            .over = .hexAlpha(0x1a1e20, 0.06),
            .flat = .hexAlpha(0x1a1e20, 0.045),
            .hot = .hex(accent.hot(light)),
            .hot_ink = .hex(Accent.ink(true)),
            .cool = .hex(accent.cool(light)),
            .track = .hex(0xc5cbcf),
            .off = .hex(0x858d93),
            .good = .hex(0x2c7d37),
            .warn = .hex(0xa35200),
            .note = .hex(0xff9f43),
            .note_ink = .hex(0x2b1700),
            .sun = .hex(0xffcb47),
            .sun_ink = .hex(0x3a2a00),
            .mark = .hex(0x7a4e00),
            .mark_ground = .hexAlpha(0x1a1e20, 0.12),
            .shade = over(0x0d1216, 0x3d),
            .edge = .hexAlpha(0x1a1e20, 0.2),
            .glass = .hexAlpha(0xf9fafb, 0.72),
            .film = .{ .blur = 70, .saturation = 1.5, .brightness = 1.04, .least = 0.7 },
            .bar_tint = 0.86,
            .light_blue = .hex(0x79b0dc),
            .light_deep = .hex(0xb4d8f3),
            .light_warm = .hex(0xfff0c9),
        } else .{
            .light = false,
            .paper = .hex(0x131617),
            .bar = .hex(0x1a1e20),
            .pop = .hex(0x202427),
            .ink = .hex(0xebedee),
            .txt = .hex(0xcdd2d5),
            .sub = .hex(0xa6adb2),
            .dim = .hex(0x8f979d),
            .hair = over(0xffffff, 0x17),
            .on = over(0xffffff, 0x20),
            .over = over(0xffffff, 0x11),
            .flat = over(0xffffff, 0x0c),
            .hot = .hex(accent.hot(light)),
            .hot_ink = .hex(Accent.ink(false)),
            .cool = .hex(accent.cool(light)),
            .track = .hex(0x484f54),
            .off = .hex(0x585f65),
            .good = .hex(0x7fcf86),
            .warn = .hex(0xffa95a),
            .note = .hex(0xff9f43),
            .note_ink = .hex(0x2b1700),
            .sun = .hex(0xdfae42),
            .sun_ink = .hex(0x241900),
            .mark = .hex(0xedd199),
            .mark_ground = over(0xffffff, 0x20),
            .shade = over(0, 0x77),
            .edge = over(0xffffff, 0x21),
            .glass = .hexAlpha(0x1c2022, 0.6),
            .film = .{ .blur = 70, .saturation = 1.5, .brightness = 0.7, .most = 0.25 },
            .bar_tint = 0.62,
            .light_blue = .hex(0x6d9fca),
            .light_deep = .hex(0x33618a),
            .light_warm = .hex(0xc9d6de),
        };
        if (!light) if (accent.set()) |s| if (s.night) |n| {
            p.paper = .hex(n.paper);
            p.bar = .hex(n.bar);
            p.pop = .hex(n.pop);
            p.glass = Color.hex(n.bar).withAlpha(p.glass.a);
        };
        // Pond has yellow for where one is, all others their own colour.
        if (accent != .pond) {
            p.sun = p.hot;
            p.sun_ink = p.hot_ink;
            p.mark = p.ink;
            p.mark_ground = p.on;
        }
        // The light has both of two colours.
        const warm: ?u24 = switch (accent) {
            .blue_orange => 0xff541e,
            .blue_pink => if (light) 0xf6207c else 0xff388f,
            else => null,
        };
        if (warm) |w| {
            p.light_blue = .hex(if (light) 0x2639d7 else 0x384bff);
            p.light_deep = .hex(if (light) 0x0d0f3e else 0x120d46);
            p.light_warm = .hex(w);
        } else if (accent.set()) |s| {
            p.light_blue = .hex(s.light[0]);
            p.light_deep = Color.hex(s.still[0]).mix(.black, if (light) 0 else 0.35);
            p.light_warm = .hex(s.light[1]);
        } else if (accent != .pond) {
            // Of one colour it is all made from that: in the dark it glows, and on a pale window it is like ink in water.
            const c = p.cool;
            p.light_blue = if (light) c.mix(.white, 0.38) else c.mix(.black, 0.16);
            p.light_deep = if (light) c.mix(.white, 0.68) else c.mix(.black, 0.6);
            p.light_warm = if (light) c else c.mix(.white, 0.55);
        }
        p.seat = p.ink.withAlpha(0.5);
        p.sheets = if (light) .{ p.pop.mix(p.ink, 0.09), p.pop.mix(p.ink, 0.15) } else .{ p.pop, p.pop };
        p.sheet_edge = if (light) p.ink.withAlpha(0.17) else p.hair;
        return p;
    }

    /// For what stands right on the desktop's picture: white, or dark where it is bright. Where one is has the warm
    /// colour, pale on a dark picture and deep on a bright one.
    pub fn bare(light: bool, accent: Accent, bright: bool) Pal {
        var p: Pal = .of(light, accent);
        const note = p.note;
        const note_ink = p.note_ink;
        const base: u24 = if (bright) 0x1a1e20 else 0xffffff;
        p.light = bright;
        p.ink = .hex(base);
        p.txt = p.ink;
        p.sub = p.ink.withAlpha(if (bright) 0.85 else 0.94);
        p.dim = p.ink.withAlpha(if (bright) 0.75 else 0.8);
        p.hair = p.ink.withAlpha(0.22);
        p.on = p.ink.withAlpha(if (bright) 0.14 else 0.2);
        p.over = p.ink.withAlpha(if (bright) 0.08 else 0.12);
        p.flat = p.ink.withAlpha(0.08);
        p.track = p.ink.withAlpha(if (bright) 0.24 else 0.27);
        p.cool = p.ink;
        const seen: [2]u24 = switch (accent) {
            .pond => .{ 0x7a4e00, 0xffcb47 },
            .blue => .{ 0x174a92, 0xc4dbff },
            .teal => .{ 0x0d565c, 0xa8e6e3 },
            .green => .{ 0x155c33, 0xa6e3bb },
            .yellow => .{ 0x624800, 0xf7dc8a },
            .red => .{ 0x96142a, 0xffc9c4 },
            .purple => .{ 0x5c2b9c, 0xe8d9ff },
            .orange, .blue_orange => .{ 0x9c3408, 0xffd0b8 },
            .pink, .blue_pink => .{ 0xa50f50, 0xffc4e1 },
            .grey => .{ 0x3a4046, 0xe6e8ea },
            else => .{ accent.set().?.seen[1], accent.set().?.seen[0] },
        };
        p.sun = .hex(seen[@intFromBool(!bright)]);
        p.sun_ink = if (bright) .white else .hex(0x241206);
        p.hot = p.sun;
        p.hot_ink = p.sun_ink;
        p.warn = p.sun;
        p.mark = if (bright) p.sun else p.sun.mix(.white, 0.42);
        p.mark_ground = if (bright) Color.white.withAlpha(0.58) else Color.white.withAlpha(0.2);
        p.seat = p.ink.withAlpha(if (bright) 0.72 else 0.82);
        p.note = note;
        p.note_ink = note_ink;
        return p;
    }
    /// A switch on its way from off, 0, to on, 1: its ground, and its knob. The knob is white, or in the dark design dark
    /// once it lies on the bright ground of one that is on.
    pub fn switched(p: *const Pal, t: f32) [2]Color {
        return .{ p.off.mix(p.hot, t), Color.white.mix(p.hot_ink, t) };
    }
};

fn over(c: u24, a: u8) Color {
    return .hexAlpha(c, @as(f32, @floatFromInt(a)) / 255);
}

/// The panel's own glass, and the dock's.
pub fn barFilm(light: bool) Film {
    return .{ .blur = 28, .saturation = 1.35, .brightness = 1, .least = if (light) 0.55 else 0, .most = if (light) 1 else 0.36 };
}
/// The shadow of what lies over something else: small and close, so that its edge stays sharp on a bright desktop too.
/// The desktop around it is left as it is.
pub const Lift = struct { blur: f32, down: f32 };
/// A menu, a message, the dock.
pub const near: Lift = .{ .blur = 14, .down = 3 };
/// What opens from the panel, and questions.
pub const far: Lift = .{ .blur = 22, .down = 7 };

/// The way everything here moves: quick away, soft arrival. The curve (.2, .8, .2, 1).
pub const settle: zui.motion.Curve = .{ .custom = .{ .value = settled, .slope = slope } };

fn bezier(a: f64, b: f64, u: f64) f64 {
    const v = 1 - u;
    return 3 * v * v * u * a + 3 * v * u * u * b + u * u * u;
}
fn along(t: f64) f64 {
    var low: f64 = 0;
    var top: f64 = 1;
    for (0..30) |_| {
        const mid = (low + top) / 2;
        if (bezier(0.2, 0.2, mid) < t) low = mid else top = mid;
    }
    return (low + top) / 2;
}
fn settled(t: f64) f64 {
    return bezier(0.8, 1, along(t));
}
fn slope(t: f64) f64 {
    const h = 1e-4;
    return (settled(@min(1, t + h)) - settled(@max(0, t - h))) / (@min(1, t + h) - @max(0, t - h));
}

/// The colours our own apps hear of (looks_portal.zig): what is chosen, and the light many of them have at their foot.
pub fn told(light: bool, accent: Accent) zui.dbus.portal.Colors {
    const p: Pal = .of(light, accent);
    // The light's body, its depth, and the colour low in it: as in our own windows, but for Pond's yellow, which is pale there.
    const warm: Color = if (accent == .pond) .hex(accent.shown(light)[1]) else p.light_warm;
    return .{ .hot = rgb(p.hot), .hot_ink = rgb(p.hot_ink), .cool = rgb(p.cool), .blue = rgb(p.light_blue), .deep = rgb(p.light_deep), .warm = rgb(warm) };
}

fn rgb(c: Color) u24 {
    return @truncate(c.pixel());
}

test "every colour our apps hear can be read on their windows" {
    const contrast = zui.draw.color.contrast;
    for (std.enums.values(Accent)) |accent| for ([_]bool{ false, true }) |light| {
        const c = told(light, accent);
        const w = zui.draw.glow.with(!light, .from(c));
        errdefer std.debug.print("{s}, light {}\n", .{ accent.title(), light });
        for ([_]Color{ w.bg, w.pop }) |under| for ([_]Color{ w.hot, w.cool }) |word| try std.testing.expect(contrast(word, under) >= 4.5);
        try std.testing.expect(contrast(w.hot_ink, w.hot) >= 4.5);
        // The light has a colour low in it that is not its own.
        try std.testing.expect(c.warm != c.blue and c.deep != c.blue);
    };
}

test "the light in our windows has the colour that was chosen" {
    for (Accent.ones) |accent| for ([_]bool{ false, true }) |light| {
        const p: Pal = .of(light, accent);
        errdefer std.debug.print("{s}, light {}\n", .{ accent.title(), light });
        // Whichever of red, green and blue is the most in the colour is the most in its light.
        for ([_]Color{ p.light_blue, p.light_deep, p.light_warm }) |c| try std.testing.expectEqual(strongest(p.cool), strongest(c));
    };
}
fn strongest(c: Color) usize {
    return std.mem.findMax(f32, &.{ c.r, c.g, c.b });
}

test "the curve is the design's" {
    const t = std.testing;
    // Worked out apart from this: cubic-bezier(.2,.8,.2,1).
    for ([_][2]f64{ .{ 0.1, 0.3967 }, .{ 0.25, 0.7673 }, .{ 0.5, 0.9461 }, .{ 0.75, 0.9911 } }) |c| try t.expectApproxEqAbs(c[1], settle.at(c[0]), 0.0002);
    try t.expect(settle.at(1) == 1 and settle.at(0) == 0);
}

/// `c` on `ground` differs from it by at least so much, and says which doesn't.
fn enough(what: []const u8, c: Color, ground: Color, least: f32) bool {
    const is = zui.draw.color.contrast(ground.mix(c.withAlpha(1), c.a), ground);
    if (is >= least) return true;
    std.debug.print("{s}: {d:.2} of {d:.1}\n", .{ what, is, least });
    return false;
}

test "all words can be read" {
    var good = true;
    for ([_]bool{ false, true }) |light| for (std.enums.values(Accent)) |s| {
        const p: Pal = .of(light, s);
        for ([_]Color{ p.bar, p.pop }) |ground| {
            var b: [60]u8 = undefined;
            inline for (.{ "ink", "txt", "sub", "dim", "hot", "warn" }, 0..) |name, i| good = enough(std.fmt.bufPrint(&b, "{t}, light {}: {s}", .{ s, light, name }) catch unreachable, @field(p, name), ground, if (i < 3) 5.5 else 4.5) and good;
        }
        for ([_][2]Color{ .{ p.hot_ink, p.hot }, .{ p.note_ink, p.note }, .{ p.sun_ink, p.sun } }, [_][]const u8{ "hot_ink", "note_ink", "sun_ink" }) |q, name| good = enough(name, q[0], q[1], 4.5) and good;
        // Glass over the hardest there can be behind it, also under the mouse.
        const bar = p.bar.withAlpha(p.bar_tint);
        const f = barFilm(light);
        for ([_]f32{ p.film.hardest(p.ink, &.{p.glass}), p.film.hardest(p.txt, &.{ p.glass, p.over }), p.film.hardest(p.sub, &.{p.glass}), p.film.hardest(p.sub, &.{ p.glass, p.over }), f.hardest(p.txt, &.{bar}), f.hardest(p.sub, &.{bar}), p.film.hardest(p.dim, &.{p.glass}), p.film.hardest(p.hot, &.{p.glass}), p.film.hardest(p.warn, &.{p.glass}) }, [_]f32{ 7, 6, 5, 4.5, 6, 4.5, 3.8, 3.8, 3.8 }, [_][]const u8{ "ink", "txt, mouse", "sub", "sub, mouse", "bar txt", "bar sub", "dim", "hot", "warn" }) |is, least, name| {
            if (is >= least) continue;
            std.debug.print("{t}, light {}: {s} on glass: {d:.2} of {d:.1}\n", .{ s, light, name, is, least });
            good = false;
        }
    };
    try std.testing.expect(good);
}

test "what stands right on the desktop can be read" {
    var good = true;
    // By itself where the picture is well on one side; in the middle it has a shadow of its own.
    for (std.enums.values(Accent)) |s| for ([_]bool{ false, true }) |light| for ([_]bool{ false, true }) |bright| {
        const p: Pal = .bare(light, s, bright);
        const ground: Color = if (bright) .hex(0xb9cfff) else .hex(walls.still(false, s));
        var b: [60]u8 = undefined;
        inline for (.{ "ink", "sub", "dim", "sun", "mark" }) |name| good = enough(std.fmt.bufPrint(&b, "bare {t}, bright {}: {s}", .{ s, bright, name }) catch unreachable, @field(p, name), ground, 4.5) and good;
        good = enough("mark on its ground", p.mark, ground.mix(p.mark_ground.withAlpha(1), p.mark_ground.a), 4.5) and good;
        good = enough("bare sun_ink", p.sun_ink, p.sun, 4.5) and good;
    };
    // And on every "Still".
    for ([_]bool{ false, true }) |light| for (std.enums.values(Accent)) |s| {
        const ground: Color = .hex(walls.still(light, s));
        const p: Pal = .bare(light, s, false);
        var b: [60]u8 = undefined;
        inline for (.{ "ink", "mark", "sun" }) |name| good = enough(std.fmt.bufPrint(&b, "still {t}, light {}: {s}", .{ s, light, name }) catch unreachable, @field(p, name), ground, if (name.len == 3 and name[0] == 'i') 4.5 else 3) and good;
    };
    try std.testing.expect(good);
}

test "a switch shows how it is, and what lies over something else has an edge" {
    const contrast = zui.draw.color.contrast;
    for ([_]bool{ false, true }) |light| for (std.enums.values(Accent)) |s| {
        const p: Pal = .of(light, s);
        for ([_]f32{ 0, 1 }) |t| {
            const ground, const knob = p.switched(t);
            try std.testing.expect(contrast(knob, ground) >= 3);
            // One of the two is told from the page.
            try std.testing.expect(@max(contrast(ground, p.pop), contrast(knob, p.pop)) >= 3);
        }
        try std.testing.expect(contrast(p.pop.mix(p.edge.withAlpha(1), p.edge.a), p.pop) > 1.25);
    };
}
