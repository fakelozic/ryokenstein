//! What a person chooses for all that has a colour: switches, links and the line at what is selected. One colour, or two
//! that go together. Everything else on the desktop is grey (ryo-style/DESIGN.md, "Colours"). The window program and the
//! shell read the same choice, so it is here.

const std = @import("std");

pub const Accent = enum {
    /// The one there is until somebody chooses another: a quiet blue, and yellow where one is.
    pond,
    blue,
    green,
    orange,
    pink,
    grey,
    blue_orange,
    blue_pink,

    /// Those of one colour, and those of two, as Settings shows them.
    pub const ones = [_]Accent{ .blue, .green, .orange, .pink, .grey };
    pub const twos = [_]Accent{ .pond, .blue_orange, .blue_pink };

    /// For people.
    pub fn title(a: Accent) []const u8 {
        return switch (a) {
            .pond => "Pond",
            .blue => "Blue",
            .green => "Green",
            .orange => "Orange",
            .pink => "Pink",
            .grey => "Grey",
            .blue_orange => "Blue & orange",
            .blue_pink => "Blue & pink",
        };
    }

    /// 0xRRGGBB, deep for a light desktop and pale for a dark one: the colour of links, signs and what is ready to be
    /// typed into. Words in it can be read on all our grounds, as the tests in ryo-style/glow/src/look.zig say.
    pub fn cool(a: Accent, light: bool) u24 {
        return switch (a) {
            .pond => if (light) 0x2a679f else 0x7db3e0,
            .blue => if (light) 0x1d63c4 else 0x74aaff,
            .green => if (light) 0x1f7a45 else 0x7fcf9a,
            .orange => if (light) 0xb04a12 else 0xffa066,
            .pink => if (light) 0xb8326f else 0xf291bd,
            .grey => if (light) 0x4a5157 else 0xd3d6da,
            .blue_orange, .blue_pink => if (light) 0x364ddc else 0x9caaff,
        };
    }
    /// The other one of two: what is switched on, and the line at what is selected. Of one colour it is the same.
    pub fn hot(a: Accent, light: bool) u24 {
        return switch (a) {
            .blue_orange => if (light) 0xbb3d0e else 0xff9560,
            .blue_pink => if (light) 0xc91262 else 0xff7ab8,
            else => a.cool(light),
        };
    }
    /// What it is known by in Settings: its two colours, or twice the one.
    pub fn shown(a: Accent, light: bool) [2]u24 {
        return .{ a.cool(light), if (a == .pond) 0xffcb47 else a.hot(light) };
    }
    /// Words and signs on a ground of `hot`.
    pub fn ink(light: bool) u24 {
        return if (light) 0xffffff else 0x101112;
    }
};

test "each is there once, with a name and colours of its own" {
    const all = Accent.ones ++ Accent.twos;
    try std.testing.expectEqual(std.enums.values(Accent).len, all.len);
    for (all, 0..) |a, i| {
        for (all[0..i]) |b| try std.testing.expect(a != b and !std.mem.eql(u8, a.title(), b.title()));
        for ([_]bool{ false, true }) |light| {
            const two = std.mem.findScalar(Accent, &Accent.twos, a) != null;
            const both = a.shown(light);
            try std.testing.expect((both[0] != both[1]) == two);
            for (all[0..i]) |b| try std.testing.expect(a.cool(light) != b.cool(light) or a.hot(light) != b.hot(light));
        }
        try std.testing.expect(a.cool(true) != a.cool(false) and a.hot(true) != a.hot(false));
    }
}
