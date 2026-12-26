//! The colours only Settings has, beside those in ../look.zig: its rows, its links, and its two grounds.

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
    /// What is chosen in the list, and between choices.
    press: Color,
    plate: Color,
    content: Color,
    sidebar: Color,
    page: Color,
    /// What belongs together lies on this, over the page: a quiet step, not a card. And its edge.
    section: Color,
    section_edge: Color,
    /// The window's own edge: above, and at the sides.
    rim: Color,
    /// Where the list ends, on solid grounds.
    shade: Color,

    pub fn of(light: bool, accent: prefs.Accent) Tint {
        const p: look.Pal = .of(light, accent);
        // The page, and the list at the left. A window is solid: nothing of the wallpaper is in it.
        const page: Color = .hex(if (light) 0xffffff else 0x181b1d);
        const list: Color = .hex(if (light) 0xf2f4f5 else 0x1d2123);
        return .{
            .key = p.ink.mix(p.txt, 0.4),
            .link = p.cool,
            .rule = p.ink.withAlpha(if (light) 0.1 else 0.085),
            .press = p.ink.withAlpha(if (light) 0.09 else 0.1),
            .plate = if (light) .white else over(0xffffff, 0x18),
            .content = page,
            .sidebar = list,
            .page = page,
            .section = p.ink.withAlpha(if (light) 0.028 else 0.034),
            .section_edge = p.ink.withAlpha(if (light) 0.045 else 0.03),
            .rim = over(0xffffff, if (light) 0xa6 else 0x12),
            .shade = over(0, if (light) 0x05 else 0x12),
        };
    }
};

fn over(c: u24, a: u8) Color {
    return .hexAlpha(c, @as(f32, @floatFromInt(a)) / 255);
}

test "all words of a page can be read" {
    const contrast = zui.draw.color.contrast;
    for ([_]bool{ false, true }) |light| for (std.enums.values(prefs.Accent)) |s| {
        const t: Tint = .of(light, s);
        const p: look.Pal = .of(light, s);
        for ([_]Color{ t.page, t.sidebar, t.page.mix(t.section.withAlpha(1), t.section.a) }) |ground| {
            for ([_]Color{ t.key, p.txt, p.sub }) |c| try std.testing.expect(contrast(c, ground) > 5.5);
            for ([_]Color{ t.link, p.dim }) |c| try std.testing.expect(contrast(c, ground) >= 4.5);
        }
    };
}
