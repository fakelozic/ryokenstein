//! The design's colours and sizes, as they were settled on 2026-12-24.

const std = @import("std");
const zui = @import("zui");
const Color = zui.draw.Color;
const prefs = @import("prefs.zig");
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
    pub const ways: Menu = .{ .row = 36, .words = 15 };
};
/// The kinds of heads of what opens: how high, how large the name is, and how far in it begins.
pub const Head = struct {
    high: f32,
    words: f32 = 15,
    in: f32 = 16,

    pub const sound: Head = .{ .high = 38, .words = 14, .in = 14 };
    pub const bell: Head = .{ .high = 44 };
    pub const month: Head = .{ .high = 44 };
    /// Two lines.
    pub const net: Head = .{ .high = 56, .words = 13.5, .in = 14 };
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
    warn: Color = undefined,
    /// What waits: a dot, or a number in `note_ink` on it.
    note: Color = undefined,
    note_ink: Color = undefined,
    /// Where one is: the app in use, and what nobody may overlook.
    sun: Color = undefined,
    sun_ink: Color = undefined,
    /// The workspace one is on, and the ground under its number.
    mark: Color = undefined,
    mark_ground: Color = undefined,
    /// Under an app that is open, but not the one in use.
    seat: Color = undefined,
    shade: Color,
    /// Around what lies over something else: in the dark a menu and a page have almost the same colour.
    edge: Color,
    /// Messages that lie under another one, the upper first, and their edge. Light on light they are told apart by a
    /// darker tone; in the dark the edge does it.
    sheets: [2]Color = undefined,
    sheet_edge: Color = undefined,
    /// Over what glass shows.
    glass: Color,
    film: Film,
    /// So much of `bar` lies over the glass of the panel and the dock. The light ones need more, or they
    /// turn grey over a dark picture.
    bar_tint: f32,
    light_blue: Color,
    light_deep: Color,
    light_warm: Color,

    pub fn of(light: bool, scheme: prefs.Scheme) Pal {
        if (scheme == .pond) return pond(light);
        var p: Pal = if (light) .{
            .light = true,
            .paper = .hex(0xe9ecf5),
            .bar = .hex(0xf7f8fc),
            .pop = .hex(0xfafbfe),
            .ink = .hex(0x151720),
            .txt = .hex(0x353945),
            .sub = .hex(0x525a6d),
            .dim = .hex(0x606879),
            .hair = over(0x101632, 0x21),
            .on = over(0x101632, 0x1f),
            .over = over(0x101632, 0x0f),
            .flat = over(0x101632, 0x0b),
            .hot = .hex(0xbb3d0e),
            .hot_ink = .hex(0xffffff),
            .cool = .hex(0x364ddc),
            .track = .hex(0xc4cbd9),
            .off = .hex(0x8790a5),
            .good = .hex(0x007657),
            .shade = over(0x101632, 0x30),
            .edge = over(0x101632, 0x21),
            .glass = .rgba(248, 250, 255, 0.8),
            .film = .{ .blur = 110, .saturation = 1.9, .brightness = 1.04, .least = 0.7 },
            .bar_tint = 0.86,
            .light_blue = .rgba(38, 57, 215, 1),
            .light_deep = .rgba(13, 15, 62, 1),
            .light_warm = .rgba(255, 84, 30, 1),
        } else .{
            .light = false,
            .paper = .hex(0x13152b),
            .bar = .hex(0x191d32),
            .pop = .hex(0x1c1f34),
            .ink = .hex(0xe8e9f3),
            .txt = .hex(0xcccedd),
            .sub = .hex(0xacb0c3),
            .dim = .hex(0x989cb1),
            .hair = over(0xffffff, 0x17),
            .on = over(0xffffff, 0x21),
            .over = over(0xffffff, 0x12),
            .flat = over(0xffffff, 0x0c),
            .hot = .hex(0xff9560),
            .hot_ink = .hex(0x16100c),
            .cool = .hex(0x9caaff),
            .track = .hex(0x485079),
            .off = .hex(0x485079),
            .good = .hex(0x62d5ac),
            .shade = over(0x08091a, 0x73),
            .edge = over(0xffffff, 0x1f),
            .glass = .rgba(28, 31, 52, 0.89),
            .film = .{ .blur = 110, .saturation = 1.6, .brightness = 0.75, .most = 0.25 },
            .bar_tint = 0.7,
            .light_blue = .rgba(56, 75, 255, 1),
            .light_deep = .rgba(18, 13, 70, 1),
            .light_warm = .rgba(255, 84, 30, 1),
        };
        switch (scheme) {
            .orange, .pond => {},
            .pink => {
                p.hot = if (light) .hex(0xdb146d) else .hex(0xff7ab8);
                // By night grey with a little plum in it.
                if (!light) {
                    p.paper = .hex(0x181624);
                    p.bar = .hex(0x201d25);
                    p.pop = .hex(0x231f28);
                    p.ink = .hex(0xebe9ed);
                    p.txt = .hex(0xd1ced4);
                    p.sub = .hex(0xb4b0b7);
                    p.dim = .hex(0x9f9ba4);
                    p.hot_ink = .hex(0x1c0b14);
                    p.track = .hex(0x575060);
                    p.off = p.track;
                    p.shade = over(0x0a080e, 0x73);
                    p.glass = .rgba(35, 31, 40, 0.89);
                }
                p.light_warm = if (light) .rgba(246, 32, 124, 1) else .rgba(255, 56, 143, 1);
            },
            .mint => if (light) {
                p.paper = .hex(0xe4f0ea);
                p.bar = .hex(0xf4fbf7);
                p.pop = .hex(0xf8fdfa);
                p.ink = .hex(0x10201a);
                p.txt = .hex(0x2e4038);
                p.sub = .hex(0x4a5f55);
                p.dim = .hex(0x5e7368);
                p.hair = over(0x0a3525, 0x21);
                p.on = over(0x0a3525, 0x1f);
                p.over = over(0x0a3525, 0x0f);
                p.flat = over(0x0a3525, 0x0b);
                p.hot = .hex(0x007a55);
                p.cool = .hex(0x0c776c);
                p.track = .hex(0xbccfc5);
                p.off = .hex(0x7c9287);
                p.good = .hex(0x007a55);
                p.shade = over(0x0a3525, 0x30);
                p.edge = p.hair;
                p.glass = .rgba(247, 252, 249, 0.8);
                p.light_blue = .rgba(10, 135, 96, 1);
                p.light_deep = .rgba(4, 62, 46, 1);
                p.light_warm = .rgba(60, 214, 152, 1);
            } else {
                p.paper = .hex(0x111816);
                p.bar = .hex(0x1d1f1e);
                p.pop = .hex(0x1f2121);
                p.ink = .hex(0xeaedec);
                p.txt = .hex(0xcfd4d2);
                p.sub = .hex(0xacb2b0);
                p.dim = .hex(0x979e9c);
                p.hot = .hex(0x5fe4ad);
                p.hot_ink = .hex(0x04140d);
                p.cool = .hex(0x74d6c3);
                p.track = .hex(0x4f5553);
                p.off = p.track;
                p.shade = over(0x080c0a, 0x73);
                p.glass = .rgba(31, 33, 33, 0.89);
                p.light_blue = .rgba(20, 158, 112, 1);
                p.light_deep = .rgba(5, 48, 37, 1);
                p.light_warm = .rgba(132, 255, 204, 1);
            },
        }
        p.warn = p.hot;
        p.note = p.hot;
        p.note_ink = p.hot_ink;
        p.sun = p.hot;
        p.sun_ink = p.hot_ink;
        p.mark = p.ink;
        p.mark_ground = p.on;
        p.under();
        return p;
    }
    fn under(p: *Pal) void {
        p.seat = p.ink.withAlpha(0.5);
        p.sheets = if (p.light) .{ p.pop.mix(p.ink, 0.09), p.pop.mix(p.ink, 0.15) } else .{ p.pop, p.pop };
        p.sheet_edge = if (p.light) p.ink.withAlpha(0.17) else p.hair;
    }

    /// Quiet blue greys. All that can be chosen is blue; yellow is only where one is, and orange only
    /// what waits.
    fn pond(light: bool) Pal {
        var p: Pal = if (light) .{
            .light = true,
            .paper = .hex(0xf1f4f7),
            .bar = .hex(0xf2f5f8),
            .pop = .hex(0xfafbfd),
            .ink = .hex(0x1a252e),
            .txt = .hex(0x33414d),
            .sub = .hex(0x50606d),
            .dim = .hex(0x616f7c),
            .hair = over(0x1a252e, 0x1f),
            .on = over(0x1a252e, 0x1f),
            .over = over(0x1a252e, 0x0f),
            .flat = over(0x1a252e, 0x0b),
            .hot = .hex(0x2a679f),
            .hot_ink = .hex(0xffffff),
            .cool = .hex(0x2a679f),
            .track = .hex(0xc3ccd3),
            .off = .hex(0x80909d),
            .good = .hex(0x2c7d37),
            .warn = .hex(0xa35200),
            .note = .hex(0xff9f43),
            .note_ink = .hex(0x2b1700),
            .sun = .hex(0xffcb47),
            .sun_ink = .hex(0x3a2a00),
            .mark = .hex(0x7a4e00),
            .mark_ground = over(0x1a252e, 0x1f),
            .shade = over(0x0b1a2a, 0x3d),
            .edge = over(0x0c1c2c, 0x42),
            .glass = .rgba(248, 250, 252, 0.84),
            .film = .{ .blur = 110, .saturation = 1.5, .brightness = 1.04, .least = 0.7 },
            .bar_tint = 0.86,
            .light_blue = .hex(0x79b0dc),
            .light_deep = .hex(0xb4d8f3),
            .light_warm = .hex(0xfff0c9),
        } else .{
            .light = false,
            .paper = .hex(0x131b21),
            .bar = .hex(0x161f26),
            .pop = .hex(0x182129),
            .ink = .hex(0xe4ebf1),
            .txt = .hex(0xc6d1da),
            .sub = .hex(0xa0afbb),
            .dim = .hex(0x8e9eab),
            .hair = over(0xffffff, 0x17),
            .on = over(0xffffff, 0x20),
            .over = over(0xffffff, 0x11),
            .flat = over(0xffffff, 0x0c),
            .hot = .hex(0x7db3e0),
            .hot_ink = .hex(0x0b1a26),
            .cool = .hex(0x7db3e0),
            .track = .hex(0x435463),
            .off = .hex(0x4f6171),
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
            .glass = .rgba(22, 29, 36, 0.83),
            .film = .{ .blur = 110, .saturation = 1.5, .brightness = 0.7, .most = 0.25 },
            .bar_tint = 0.7,
            .light_blue = .hex(0x6d9fca),
            .light_deep = .hex(0x33618a),
            .light_warm = .hex(0xc9d6de),
        };
        p.under();
        return p;
    }

    /// For what stands right on the desktop's picture: white, or dark where it is bright. Where one is has the warm
    /// colour, pale on a dark picture and deep on a bright one.
    pub fn bare(light: bool, scheme: prefs.Scheme, bright: bool) Pal {
        var p: Pal = .of(light, scheme);
        const note = p.note;
        const note_ink = p.note_ink;
        const base: u24 = if (bright) 0x1a252e else 0xffffff;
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
        p.sun = .hex(if (bright) @as(u24, switch (scheme) {
            .orange => 0x9c3408,
            .pink => 0xa50f50,
            .mint => 0x006546,
            .pond => 0x7a4e00,
        }) else switch (scheme) {
            .orange => 0xffc0a0,
            .pink => 0xffb0d7,
            .mint => 0x7de8bd,
            .pond => 0xffcb47,
        });
        p.sun_ink = if (bright) .white else .hex(0x241206);
        p.hot = p.sun;
        p.hot_ink = p.sun_ink;
        p.warn = p.sun;
        p.mark = if (bright) p.sun else p.sun.mix(.white, 0.42);
        p.mark_ground = if (bright) Color.white.withAlpha(0.58) else over(0x04152e, 0x3d);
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
    for ([_]bool{ false, true }) |light| for (std.enums.values(prefs.Scheme)) |s| {
        const p: Pal = .of(light, s);
        for ([_]Color{ p.bar, p.pop }) |ground| {
            var b: [60]u8 = undefined;
            inline for (.{ "ink", "txt", "sub", "dim", "hot", "warn" }, 0..) |name, i| good = enough(std.fmt.bufPrint(&b, "{t}, light {}: {s}", .{ s, light, name }) catch unreachable, @field(p, name), ground, if (i < 3) 5.5 else 4.5) and good;
        }
        for ([_][2]Color{ .{ p.hot_ink, p.hot }, .{ p.note_ink, p.note }, .{ p.sun_ink, p.sun } }, [_][]const u8{ "hot_ink", "note_ink", "sun_ink" }) |q, name| good = enough(name, q[0], q[1], 4.5) and good;
        // Glass over the hardest there can be behind it, also under the mouse.
        const bar = p.bar.withAlpha(p.bar_tint);
        const f = barFilm(light);
        for ([_]f32{ p.film.hardest(p.ink, &.{p.glass}), p.film.hardest(p.txt, &.{ p.glass, p.over }), p.film.hardest(p.sub, &.{p.glass}), p.film.hardest(p.sub, &.{ p.glass, p.over }), f.hardest(p.txt, &.{bar}), f.hardest(p.sub, &.{bar}) }, [_]f32{ 7, 6, 5, 4.5, 6, 4.5 }, [_][]const u8{ "ink", "txt, mouse", "sub", "sub, mouse", "bar txt", "bar sub" }) |is, least, name| {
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
    for (std.enums.values(prefs.Scheme)) |s| for ([_]bool{ false, true }) |light| for ([_]bool{ false, true }) |bright| {
        const p: Pal = .bare(light, s, bright);
        const ground: Color = if (bright) .hex(0xb9cfff) else .hex(walls.still(false, s));
        var b: [60]u8 = undefined;
        inline for (.{ "ink", "sub", "dim", "sun", "mark" }) |name| good = enough(std.fmt.bufPrint(&b, "bare {t}, bright {}: {s}", .{ s, bright, name }) catch unreachable, @field(p, name), ground, 4.5) and good;
        good = enough("mark on its ground", p.mark, ground.mix(p.mark_ground.withAlpha(1), p.mark_ground.a), 4.5) and good;
        good = enough("bare sun_ink", p.sun_ink, p.sun, 4.5) and good;
    };
    // And on every "Still".
    for ([_]bool{ false, true }) |light| for (std.enums.values(prefs.Scheme)) |s| {
        const ground: Color = .hex(walls.still(light, s));
        const p: Pal = .bare(light, s, false);
        var b: [60]u8 = undefined;
        inline for (.{ "ink", "mark", "sun" }) |name| good = enough(std.fmt.bufPrint(&b, "still {t}, light {}: {s}", .{ s, light, name }) catch unreachable, @field(p, name), ground, if (name.len == 3 and name[0] == 'i') 4.5 else 3) and good;
    };
    try std.testing.expect(good);
}

test "a switch shows how it is, and what lies over something else has an edge" {
    const contrast = zui.draw.color.contrast;
    for ([_]bool{ false, true }) |light| for (std.enums.values(prefs.Scheme)) |s| {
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
