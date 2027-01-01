//! What a person chooses for all that has a colour: switches, links and the line at what is selected. One colour, or two
//! that go together, or a set of five. Everything else on the desktop is grey (ryo-style/DESIGN.md, "Colours"). The window program and the
//! shell read the same choice, so it is here.

const std = @import("std");

pub const Accent = enum {
    /// The one there is until somebody chooses another: a quiet blue, and yellow where one is.
    pond,
    blue,
    teal,
    green,
    yellow,
    orange,
    red,
    pink,
    purple,
    grey,
    blue_orange,
    blue_pink,
    // The sets, as `all_sets` has them.
    black_satin,
    sweep,
    light_river,
    sorbet,
    clear_wave,
    red_fan,
    dream_veil,
    ice_edge,
    violet_break,
    gold_edge,
    muted,

    /// Those of one colour, those of two, and the sets, as Settings shows them.
    pub const ones = [_]Accent{ .blue, .teal, .green, .yellow, .orange, .red, .pink, .purple, .grey };
    pub const twos = [_]Accent{ .pond, .blue_orange, .blue_pink };
    pub const sets = std.enums.values(Accent)[@backingInt(Accent.black_satin)..].*;

    /// Null: it is one colour, or two.
    pub fn set(a: Accent) ?*const Set {
        const first = @backingInt(Accent.black_satin);
        return if (@backingInt(a) < first) null else &all_sets[@backingInt(a) - first];
    }

    /// App icons, folders and files are quiet too.
    pub fn quiet(a: Accent) bool {
        return if (a.set()) |s| s.quiet else false;
    }

    /// For people.
    pub fn title(a: Accent) []const u8 {
        return switch (a) {
            .pond => "Pond",
            .blue => "Blue",
            .teal => "Teal",
            .green => "Green",
            .yellow => "Yellow",
            .orange => "Orange",
            .red => "Red",
            .pink => "Pink",
            .purple => "Purple",
            .grey => "Grey",
            .blue_orange => "Blue & orange",
            .blue_pink => "Blue & pink",
            else => a.set().?.name,
        };
    }

    /// 0xRRGGBB, deep for a light desktop and pale for a dark one: the colour of links, signs and what is ready to be
    /// typed into. Words in it can be read on all our grounds, as the tests in ryo-style/glow/src/look.zig say.
    pub fn cool(a: Accent, light: bool) u24 {
        return switch (a) {
            .pond => if (light) 0x2a679f else 0x7db3e0,
            .blue => if (light) 0x1d63c4 else 0x74aaff,
            .teal => if (light) 0x11737a else 0x6bcdca,
            .green => if (light) 0x1f7a45 else 0x7fcf9a,
            .yellow => if (light) 0x7f5f00 else 0xe6c453,
            .orange => if (light) 0xb04a12 else 0xffa066,
            .red => if (light) 0xbd2731 else 0xff8d87,
            .pink => if (light) 0xb8326f else 0xf291bd,
            .purple => if (light) 0x7a43c0 else 0xc3a0ff,
            .grey => if (light) 0x4a5157 else 0xd3d6da,
            .blue_orange, .blue_pink => if (light) 0x364ddc else 0x9caaff,
            else => a.set().?.cool[@intFromBool(light)],
        };
    }
    /// The other one of two: what is switched on, and the line at what is selected. Of one colour it is the same.
    pub fn hot(a: Accent, light: bool) u24 {
        return switch (a) {
            .blue_orange => if (light) 0xbb3d0e else 0xff9560,
            .blue_pink => if (light) 0xc91262 else 0xff7ab8,
            else => if (a.set()) |s| s.hot[@intFromBool(light)] else a.cool(light),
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

/// Five colours that belong together, and what is made of them. They were chosen by the person RyOS is made for, from
/// photographed light; no picture of it is in here. `cool` and `hot` have the hue of two of the five, as pale or as deep
/// as words need to be read (at least 5 to 1 on the grounds of the windows).
pub const Set = struct {
    name: []const u8,
    /// For a dark desktop, and for a light one.
    cool: [2]u24,
    hot: [2]u24,
    /// Where one is, right on the wallpaper: on a dark one, and on a bright one.
    seen: [2]u24,
    /// The one colour of a calm wallpaper: by night, and by day.
    still: [2]u24,
    /// From the palest to the deepest, as they lie beside each other in the light.
    five: [5]u24,
    /// The cool and the warm one as they are, for light that nobody has to read.
    light: [2]u24,
    /// Grounds of its own for a dark desktop. Without them they are the greys of all the others.
    night: ?Night = null,
    /// It reaches the icons too: app icons are shown with less colour, and folders and files come from the quiet half
    /// of Ember (ryos/icons).
    quiet: bool = false,
};
/// From the deepest to what lies highest.
pub const Night = struct { paper: u24, bar: u24, bar_idle: u24, page: u24, window: u24, pop: u24 };
/// What is left of an app icon's colour and light in a quiet set, in 256ths.
pub const quiet_colour = 72;
pub const quiet_light = 220;
const all_sets = [Accent.sets.len]Set{
    .{ .name = "Black Satin", .cool = .{ 0x9aa0b4, 0x63687b }, .hot = .{ 0xc9ccd4, 0x65686f }, .seen = .{ 0xdbdee6, 0x4d4f56 }, .still = .{ 0x33353e, 0x6f7381 }, .five = .{ 0x8e9097, 0x5d5f66, 0x3e3f46, 0x1f2029, 0x030304 }, .light = .{ 0x8088a0, 0xc9ccd4 } },
    .{ .name = "Sweep", .cool = .{ 0xd97afd, 0xa230c8 }, .hot = .{ 0xfe795d, 0xbd391d }, .seen = .{ 0xfed2c8, 0x982205 }, .still = .{ 0x273359, 0xa052bc }, .five = .{ 0xf4f2ed, 0xf76f52, 0xb141d7, 0x3343e6, 0x0c196b }, .light = .{ 0xb141d7, 0xf76f52 } },
    .{ .name = "Light River", .cool = .{ 0x66a8d6, 0x2b6e99 }, .hot = .{ 0x9ac44b, 0x537109 }, .seen = .{ 0xd2e7b5, 0x3f5705 }, .still = .{ 0x2b3a22, 0x4a7899 }, .five = .{ 0xe5f1f9, 0x9ac44b, 0x5fa1cf, 0x5e8647, 0x193924 }, .light = .{ 0x5fa1cf, 0x9ac44b } },
    .{ .name = "Sorbet", .cool = .{ 0x69c8fe, 0x086f9c }, .hot = .{ 0xfe71a0, 0xc71b68 }, .seen = .{ 0xffd0db, 0x9c074f }, .still = .{ 0x2c3159, 0x377a9f }, .five = .{ 0x69c8fe, 0xf44e8d, 0xd553dd, 0x636bfa, 0x7a65f8 }, .light = .{ 0x5ab4f6, 0xf44e8d } },
    .{ .name = "Clear Wave", .cool = .{ 0x9596fd, 0x6055d9 }, .hot = .{ 0x6fb1ff, 0x296ab3 }, .seen = .{ 0xc8e1fe, 0x044f95 }, .still = .{ 0x293259, 0x6a68c9 }, .five = .{ 0xf5f9fe, 0xbfd5fe, 0x9eb6fe, 0x839afe, 0x736bf1 }, .light = .{ 0x736bf1, 0x9eb6fe } },
    .{ .name = "Red Fan", .cool = .{ 0xd07ffe, 0x993ac9 }, .hot = .{ 0xff7869, 0xca241e }, .seen = .{ 0xffd2cb, 0xa30307 }, .still = .{ 0x542521, 0x9352b8 }, .five = .{ 0xe9caef, 0x9d3ecd, 0xb22a26, 0x860f13, 0x100607 }, .light = .{ 0x9d3ecd, 0xe0352c } },
    .{ .name = "Dream Veil", .cool = .{ 0xa691fe, 0x744cda }, .hot = .{ 0xfc7593, 0xb9385b }, .seen = .{ 0xffd0d7, 0x9a1543 }, .still = .{ 0x53242e, 0x7a63ca }, .five = .{ 0xfab2bf, 0xd86c7d, 0x8762f1, 0xe66180, 0x6e3932 }, .light = .{ 0x8762f1, 0xe66180 } },
    .{ .name = "Ice Edge", .cool = .{ 0x69a1fc, 0x0160e1 }, .hot = .{ 0x4fd6c0, 0x0c7667 }, .seen = .{ 0xabeee0, 0x055a4f }, .still = .{ 0x223459, 0x3771cf }, .five = .{ 0xe4eed2, 0x186ef0, 0x0e52ec, 0x0a3eb7, 0x01040b }, .light = .{ 0x186ef0, 0x4fd6c0 } },
    .{ .name = "Violet Break", .cool = .{ 0xb38cfe, 0x7e4cc9 }, .hot = .{ 0xe879d1, 0xa83e94 }, .seen = .{ 0xfdcdf0, 0x8b2079 }, .still = .{ 0x362e56, 0x7e5eb9 }, .five = .{ 0xefd8f2, 0x8352cf, 0x6430ba, 0x401888, 0x09070f }, .light = .{ 0x6430ba, 0xdd6fc6 } },
    .{ .name = "Gold Edge", .cool = .{ 0xfe7a40, 0xb44507 }, .hot = .{ 0xf0b03c, 0x8b6002 }, .seen = .{ 0xf8d9aa, 0x6b4901 }, .still = .{ 0x53271a, 0xb9562a }, .five = .{ 0xf0e8ce, 0xe95e14, 0xc7470e, 0x681d06, 0x050201 }, .light = .{ 0xc7470e, 0xf0b03c } },
    // All grey on a nearly black ground, with few colours and those dusty: olive, clay, moss, sea, and purple only where one is.
    .{
        .name = "Muted",
        .cool = .{ 0xa8a47a, 0x646035 },
        .hot = .{ 0xaa8fc2, 0x75568f },
        .seen = .{ 0xd6c6e4, 0x553a6c },
        .still = .{ 0x242627, 0x5e6264 },
        .five = .{ 0xb9b79c, 0x8a6ba6, 0x6b5a50, 0x3b3d3f, 0x111212 },
        .light = .{ 0x647a77, 0x8c6a57 },
        .night = .{ .paper = 0x0f1010, .bar = 0x141515, .bar_idle = 0x111212, .page = 0x111212, .window = 0x151616, .pop = 0x1a1b1b },
        .quiet = true,
    },
};

test "each is there once, with a name and colours of its own" {
    const all = Accent.ones ++ Accent.twos ++ Accent.sets;
    try std.testing.expectEqual(std.enums.values(Accent).len, all.len);
    for (all, 0..) |a, i| {
        for (all[0..i]) |b| try std.testing.expect(a != b and !std.mem.eql(u8, a.title(), b.title()));
        for ([_]bool{ false, true }) |light| {
            const two = std.mem.findScalar(Accent, &Accent.ones, a) == null;
            const both = a.shown(light);
            try std.testing.expect((both[0] != both[1]) == two);
            for (all[0..i]) |b| try std.testing.expect(a.cool(light) != b.cool(light) or a.hot(light) != b.hot(light));
        }
        try std.testing.expect((a.set() != null) == (std.mem.findScalar(Accent, &Accent.sets, a) != null));
        try std.testing.expect(a.cool(true) != a.cool(false) and a.hot(true) != a.hot(false));
    }
}
