//! The colours only Settings has, beside those in ../look.zig: its rows, its links, and its one pane of
//! glass, or the two solid grounds.

const std = @import("std");
const zui = @import("zui");
const look = @import("../look.zig");
const prefs = @import("../prefs.zig");
const Color = zui.draw.Color;

/// Along the top, above everything.
pub const head = 36;
/// How wide the list at the left is.
pub const rail = 252;
/// Where a page begins and ends across. All rows lie between.
pub const left = 290;
pub const right = 1041;
/// The corners of what lies in a page: a row's ground, a button, a picture.
pub const button = 5;
pub const card = 9;

pub const Tint = struct {
    /// What a row is called.
    key: Color,
    link: Color,
    /// Lines, and round what can be pressed.
    rule: Color,
    /// Where one types, on the glass.
    well: Color = undefined,
    /// What is chosen in the list, and between choices.
    press: Color,
    plate: Color,
    content: Color,
    sidebar: Color,
    page: Color,
    /// What belongs together lies on this, over the page: a quiet step, not a card. And its edge.
    section: Color = undefined,
    section_edge: Color = undefined,
    /// Over the glass, at the list and at the page.
    thin: Color,
    thick: Color,
    film: look.Film,
    /// The window's own edge: above, and at the sides.
    rim: Color,
    /// Where the list ends, on solid grounds.
    shade: Color,

    pub fn of(light: bool, scheme: prefs.Scheme) Tint {
        var t: Tint = if (light) .{
            .key = .hex(0x262935),
            .link = .hex(0x3049bd),
            .rule = over(0x152137, 0x1c),
            .press = over(0x0e1423, 0x1a),
            .plate = .hex(0xffffff),
            .content = .hex(0xfbfbfe),
            .sidebar = .hex(0xf6f8fd),
            .page = .hex(0xfbfcff),
            .thin = .rgba(236, 240, 251, 0.8),
            .thick = .rgba(251, 252, 255, 0.88),
            .film = .{ .blur = 84, .saturation = 1.8, .brightness = 1.05, .least = 0.55 },
            .rim = over(0xffffff, 0xa6),
            .shade = .rgba(30, 41, 99, 0.018),
        } else .{
            .key = .hex(0xe8e9f3),
            .link = .hex(0xb2c0ff),
            .rule = over(0xffffff, 0x14),
            .press = over(0xffffff, 0x18),
            .plate = over(0xffffff, 0x18),
            .content = .hex(0x16192c),
            .sidebar = .hex(0x181c2f),
            .page = .hex(0x16192c),
            .thin = .rgba(24, 28, 47, 0.83),
            .thick = .rgba(22, 25, 44, 0.89),
            .film = .{ .blur = 84, .saturation = 1.6, .brightness = 0.75, .most = 0.38 },
            .rim = over(0xffffff, 0x12),
            .shade = .rgba(8, 9, 26, 0.07),
        };
        t.well = if (light) over(0xffffff, 0x8c) else over(0, 0x33);
        const tone: u24 = if (!light) 0xffffff else switch (scheme) {
            .orange, .pink => 0x0e1423,
            .mint => 0x0a3525,
            .pond => 0x1a252e,
        };
        t.section = .hexAlpha(tone, if (light) 0.026 else 0.032);
        t.section_edge = .hexAlpha(tone, if (light) 0.045 else 0.03);
        switch (scheme) {
            .orange => {},
            .mint => t.mint(light),
            .pink => if (!light) {
                t.key = .hex(0xebe9ed);
                t.content = .hex(0x1c1920);
                t.sidebar = .hex(0x1f1c23);
                t.page = .hex(0x1c1920);
                t.thin = .rgba(31, 28, 35, 0.83);
                t.thick = .rgba(28, 25, 32, 0.89);
            },
            .pond => {
                t.key = .hex(if (light) 0x24313b else 0xe4ebf1);
                t.link = .hex(if (light) 0x205a90 else 0x9ccaf0);
                t.rule = if (light) over(0x1a252e, 0x1a) else over(0xffffff, 0x14);
                t.press = if (light) over(0x1a252e, 0x19) else over(0xffffff, 0x1a);
                t.content = .hex(if (light) 0xffffff else 0x131b21);
                t.sidebar = .hex(if (light) 0xf1f4f7 else 0x151d24);
                t.page = t.content;
                t.thin = if (light) .rgba(238, 242, 246, 0.8) else .rgba(21, 29, 36, 0.83);
                t.thick = if (light) .rgba(252, 253, 254, 0.88) else .rgba(19, 27, 33, 0.89);
                t.film.saturation = 1.5;
            },
        }
        return t;
    }
    fn mint(t: *Tint, light: bool) void {
        if (light) {
            t.key = .hex(0x22362d);
            t.link = .hex(0x007a55);
            t.rule = over(0x0a3525, 0x1c);
            t.press = over(0x0a3525, 0x1a);
            t.content = .hex(0xf8fdfa);
            t.sidebar = .hex(0xf4faf7);
            t.page = .hex(0xfafefc);
            t.thin = .rgba(230, 243, 236, 0.8);
            t.thick = .rgba(250, 254, 252, 0.88);
        } else {
            t.key = .hex(0xeaedec);
            t.link = .hex(0x7fe0bb);
            t.content = .hex(0x191b1a);
            t.sidebar = .hex(0x1c1d1d);
            t.page = .hex(0x191b1a);
            t.thin = .rgba(28, 29, 29, 0.83);
            t.thick = .rgba(25, 27, 26, 0.89);
        }
    }
};

fn over(c: u24, a: u8) Color {
    return .hexAlpha(c, @as(f32, @floatFromInt(a)) / 255);
}

test "all words of a page can be read" {
    const contrast = zui.draw.color.contrast;
    for ([_]bool{ false, true }) |light| for (std.enums.values(prefs.Scheme)) |s| {
        const t: Tint = .of(light, s);
        const p: look.Pal = .of(light, s);
        for ([_]Color{ t.page, t.sidebar, t.page.mix(t.section.withAlpha(1), t.section.a) }) |ground| {
            for ([_]Color{ t.key, p.txt, p.sub }) |c| try std.testing.expect(contrast(c, ground) > 5.5);
            for ([_]Color{ t.link, p.dim }) |c| try std.testing.expect(contrast(c, ground) >= 4.5);
        }
        // Glass over the hardest wallpaper.
        for ([_][]const Color{ &.{t.thin}, &.{t.thick}, &.{ t.thick, t.section } }) |tints| try std.testing.expect(t.film.hardest(t.key, tints) > 7 and t.film.hardest(p.sub, tints) >= 4.5);
    };
}
