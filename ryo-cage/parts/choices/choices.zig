//! What a person chose, as it is written in `~/.config/ryo/settings.zon`: what it is called, what it is until somebody
//! chooses, and between which numbers it may be. Settings writes it; the window program does it, the shell shows it, and
//! any other shell would. So it is said here once.
//!
//! A shell has choices of its own in the same file, such as where its dock is. Its struct has the names of `Choices` and
//! more, and `agrees` makes sure of that while it is built.

const std = @import("std");
pub const text = @import("text.zig");
pub const File = @import("file.zig").File;
pub const Store = @import("store.zig").Store;
pub const Accent = @import("accent").Accent;
const t = std.testing;

/// The name of the file, in the folder `ryo` of a person's settings.
pub const file_name = "settings.zon";

pub const Mode = enum {
    dark,
    light,
    auto,

    /// From seven in the morning until seven in the evening it is day.
    const day = [2]u8{ 7, 19 };

    /// Whether all is light, at this hour.
    pub fn bright(m: Mode, hour: u8) bool {
        return switch (m) {
            .dark => false,
            .light => true,
            .auto => hour >= day[0] and hour < day[1],
        };
    }
};

/// How windows open: slowly growing, at once but softly, or without any motion.
pub const Open = enum { smooth, quick, instant };
/// Where a new window goes: where it was the last time, or into the middle.
pub const Place = enum { last, middle };
/// What is seen through an app that asks for glass, such as a terminal: the wallpaper, or what really lies behind it.
pub const Through = enum { wallpaper, windows };
/// What gives a window the keys.
pub const Focus = enum { click, hover };

/// The longest that things may need to open, in thousandths of a second.
pub const slowest = 1000;

/// What the window program does. Null: nobody chose, and its design (`style.zon`) says.
pub const Choices = struct {
    mode: ?Mode = null,
    accent: Accent = .pond,
    /// Thousandths of a second that things need to open. 0: nothing moves.
    motion: ?u16 = null,
    open: Open = .quick,
    wall: Wall = .{},
    place: Place = .last,
    through: Through = .wallpaper,
    focus: ?Focus = null,
    /// A window dragged to a side of the screen fills half of it.
    snap: bool = true,
    overview: Overview = .{},
    mouse: Mouse = .{},
    touchpad: Touchpad = .{},
    keyboard: Keyboard = .{},
    keys: Keys = .{},
    rest: Rest = .{},
    lock: Lock = .{},
    night: Night = .{},
    /// The screens that were changed; others are as they like it best.
    displays: []const Display = &.{},
    /// Tried out for a moment: it counts more than the one with its name in `displays`.
    trial: ?Display = null,
    text: Text = .{},

    pub fn sane(c: *Choices) void {
        if (c.motion) |*m| m.* = @min(m.*, slowest);
    }

    /// The screen of this name, or null: nobody changed it.
    pub fn display(c: *const Choices, name: []const u8) ?Display {
        if (c.trial) |d| if (std.mem.eql(u8, d.name, name)) return d;
        for (c.displays) |d| if (std.mem.eql(u8, d.name, name)) return d;
        return null;
    }
};

/// The wallpaper.
pub const Wall = struct {
    /// One that is painted (the part `walls`), a solid colour ("#336698"), or a picture: "ryo:" and its name for one that
    /// comes with RyOS, "own:" for one of the person's own. Empty: the one that comes with the colours.
    name: []const u8 = "",
};

/// The key that shows all windows side by side: whether there is such, and whether those of the other workspaces are
/// among them.
pub const Overview = struct { on: bool = true, all: bool = false };

pub const Mouse = struct {
    /// Which button is the first one.
    main: enum { left, right } = .left,
    /// What the pointer is made of; the line around it is the other one.
    pointer: enum { white, black } = .white,
    /// 0 to 100. 50: as the mouse says.
    speed: u8 = 50,
    /// The pointer goes as far as the hand, however fast that is.
    constant: bool = true,
    /// Thousandths of a second between two clicks that count as one double click.
    double: u16 = 400,
    /// 0 to 100. 40: as the mouse says.
    scroll: u8 = as_it_says,
    /// What is seen moves with the fingers.
    natural: bool = false,
    /// Shaking it makes the pointer large for a moment.
    find: bool = true,

    pub const doubles = [2]u16{ 200, 800 };
    const as_it_says = 40;
    /// How much less or more the wheel can do.
    const turn = [2]f64{ 0.25, 2.5 };

    /// The speed from -1 to 1, as libinput wants it.
    pub fn wish(m: *const Mouse) f64 {
        return (@as(f64, @floatFromInt(m.speed)) - 50) / 50;
    }

    /// The same at a constant speed: a quarter as far to four times as far.
    pub fn factor(m: *const Mouse) f64 {
        return std.math.pow(f64, 4, m.wish());
    }

    /// How much further the wheel goes.
    pub fn turns(m: *const Mouse) f64 {
        const s: f64 = @floatFromInt(m.scroll);
        return if (m.scroll < as_it_says) std.math.lerp(turn[0], 1, s / as_it_says) else std.math.lerp(1, turn[1], (s - as_it_says) / (100 - as_it_says));
    }

    pub fn sane(m: *Mouse) void {
        m.speed = @min(m.speed, 100);
        m.scroll = @min(m.scroll, 100);
        m.double = std.math.clamp(m.double, doubles[0], doubles[1]);
    }
};

pub const Touchpad = struct {
    tap: bool = true,
    /// It is quiet while somebody types.
    typing: bool = true,
};

pub const Keyboard = struct {
    /// The name XKB knows it by: "us", "de", "us(intl)". Empty: the one of this computer.
    layout: []const u8 = "",
    /// Thousandths of a second a key is held before it counts again.
    delay: u16 = 250,
    /// So often a second from then on.
    rate: u8 = 35,
    /// Words that become longer ones once they are typed.
    short: []const Short = &.{},

    pub const delays = [2]u16{ 150, 600 };
    pub const rates = [2]u8{ 10, 60 };

    pub fn sane(k: *Keyboard) void {
        k.delay = std.math.clamp(k.delay, delays[0], delays[1]);
        k.rate = std.math.clamp(k.rate, rates[0], rates[1]);
    }
};

/// A short word, and what it becomes.
pub const Short = struct {
    from: []const u8,
    to: []const u8,

    /// In letters.
    pub const longest = 32;
    pub const longest_to = 500;
};

/// "Super + Shift + S". Empty: none.
pub const Keys = struct {
    search: []const u8 = "Super + Space",
    desktop: []const u8 = "Super + D",
    settings: []const u8 = "Super + I",
    clipboard: []const u8 = "Super + V",
    capture: []const u8 = "Super + Shift + S",
    lock: []const u8 = "Super + L",
    close: []const u8 = "Super + Q",
    fullscreen: []const u8 = "Super + Shift + F",
    maximize: []const u8 = "Super + F",
    minimize: []const u8 = "Super + Page Down",
    files: []const u8 = "Super + E",
    browser: []const u8 = "Super + B",
    terminal: []const u8 = "Super + Enter",
    overview: []const u8 = "Super + W",
    colour: []const u8 = "Super + Shift + C",
};

/// When nobody is there, in minutes. 0: never.
pub const Rest = struct {
    dark: u16 = 10,
    sleep: u16 = 30,
    /// What the button on the computer does.
    button: enum { sleep, off, nothing } = .sleep,
};

/// When it locks by itself.
pub const Lock = struct {
    /// So many minutes after the screen went dark. Null: never.
    dark: ?u16 = 0,
    /// Before the computer sleeps.
    sleep: bool = true,
};

/// The night light: a warmer picture.
pub const Night = struct {
    on: bool = false,
    /// 0 to 100.
    warmth: u8 = 50,

    /// How warm the picture is, 0 to 1.
    pub fn warm(n: *const Night) f32 {
        return if (n.on) @as(f32, @floatFromInt(n.warmth)) / 100 else 0;
    }

    pub fn sane(n: *Night) void {
        n.warmth = @min(n.warmth, 100);
    }
};

pub const Display = struct {
    /// What the screen is called: "DP-1".
    name: []const u8,
    /// Its dots. 0: as many as it likes best.
    width: u16 = 0,
    height: u16 = 0,
    /// Pictures in a thousand seconds: 59940. 0: as it likes best.
    rate: u32 = 0,
    /// In hundredths: one of `scales`.
    scale: u16 = 100,

    /// Below 100 more has room. 90 and 75 are whole numbers in the 120ths the desktop is measured in, as all others.
    pub const scales = [_]u16{ 75, 90, 100, 125, 150, 175, 200 };

    /// What a list of them says, and which of them this one is.
    pub const scale_names = names: {
        var all: [scales.len][]const u8 = undefined;
        for (&all, scales) |*n, x| n.* = std.fmt.comptimePrint("{d}%", .{x});
        break :names all;
    };
    pub fn scaleAt(d: *const Display) usize {
        return std.mem.findScalar(u16, &scales, d.scale) orelse std.mem.findScalar(u16, &scales, 100).?;
    }

    /// Whether the screen would look the same.
    pub fn same(a: Display, b: Display) bool {
        return a.width == b.width and a.height == b.height and a.rate == b.rate and a.scale == b.scale;
    }

    /// The nearest scale there is.
    pub fn sane(d: *Display) void {
        var best = scales[0];
        for (scales) |x| if (@max(x, d.scale) - @min(x, d.scale) < @max(best, d.scale) - @min(best, d.scale)) {
            best = x;
        };
        d.scale = best;
    }
};

/// How words look.
pub const Text = struct {
    /// The family for words.
    font: []const u8 = words,
    size: Size = .normal,

    pub const words = "Inter";
    /// Longer names than this no program here can hold.
    pub const most = 64;

    pub const Size = enum {
        small,
        normal,
        large,

        /// How much larger words are than they were designed: what is 14 high is 13, or 16.
        pub fn factor(s: Size) f32 {
            return switch (s) {
                .small => 13.0 / 14.0,
                .normal => 1,
                .large => 16.0 / 14.0,
            };
        }
    };

    pub fn sane(x: *Text) void {
        if (!family(x.font)) x.font = words;
    }

    /// It is told to other programs, so it is a name and nothing else.
    pub fn family(name: []const u8) bool {
        if (name.len == 0 or name.len > most or !std.unicode.utf8ValidateSlice(name)) return false;
        for (name) |c| if (c < ' ' or c == '\'' or c == '"' or c == '\\' or c == 0x7f) return false;
        return true;
    }
};

/// Checks while it is built that `T`, a shell's own struct for the same file, has all that `Choices` has, by the same
/// names, and that they are the same until somebody chooses. What may be null here has to be there.
pub fn agrees(comptime T: type) void {
    comptime compare(T, Choices, "");
}

fn compare(comptime T: type, comptime C: type, comptime at: []const u8) void {
    @setEvalBranchQuota(20_000);
    const info = @typeInfo(C).@"struct";
    for (info.field_names, info.field_types) |name, F| {
        if (!@hasField(T, name)) @compileError(@typeName(T) ++ " lacks " ++ at ++ name);
        const Its = @FieldType(T, name);
        if (Its == F) {
            if (@typeInfo(F) == .@"struct") continue;
            if (!text.same(F, @field(T{}, name), @field(C{}, name))) @compileError(at ++ name ++ " begins as something else in " ++ @typeName(T));
        } else if (@typeInfo(F) == .@"struct" and @typeInfo(Its) == .@"struct") {
            compare(Its, F, at ++ name ++ ".");
        } else if (@typeInfo(F) != .optional or @typeInfo(F).optional.child != Its) {
            @compileError(at ++ name ++ " is of another kind in " ++ @typeName(T));
        }
    }
}

test "the sliders begin at what the mouse says" {
    try t.expectEqual(1, (Mouse{}).factor());
    try t.expectEqual(1, (Mouse{}).turns());
    try t.expectEqual(0.25, (Mouse{ .speed = 0 }).factor());
    try t.expectEqual(4, (Mouse{ .speed = 100 }).factor());
    try t.expectEqual(0.25, (Mouse{ .scroll = 0 }).turns());
    try t.expectEqual(2.5, (Mouse{ .scroll = 100 }).turns());
}

test "a scale is the nearest there is" {
    for ([_][2]u16{ .{ 0, 75 }, .{ 80, 75 }, .{ 85, 90 }, .{ 94, 90 }, .{ 97, 100 }, .{ 130, 125 }, .{ 65535, 200 } }) |q| {
        var d: Display = .{ .name = "A", .scale = q[0] };
        d.sane();
        try t.expectEqual(q[1], d.scale);
    }
}

test "a font is a name and nothing else, or it is ours" {
    const long = @as([Text.most + 1]u8, @splat('x'));
    for ([_][]const u8{ "", "a'b", "a\"b", "a\\b", "a\nb", "\xff", &long }) |bad| {
        var x: Text = .{ .font = bad };
        x.sane();
        try t.expectEqualStrings(Text.words, x.font);
    }
    for ([_][]const u8{ "Noto Sans", long[1..] }) |good| {
        var x: Text = .{ .font = good };
        x.sane();
        try t.expectEqualStrings(good, x.font);
    }
}

test "what is tried out counts before what was chosen" {
    const c: Choices = .{
        .displays = &.{ .{ .name = "DP-1", .scale = 150 }, .{ .name = "HDMI-A-1", .scale = 200 } },
        .trial = .{ .name = "DP-1", .scale = 125 },
    };
    try t.expectEqual(125, c.display("DP-1").?.scale);
    try t.expectEqual(200, c.display("HDMI-A-1").?.scale);
    try t.expectEqual(null, c.display("DP-2"));
}

test {
    _ = text;
    _ = File;
    _ = @import("store.zig");
}
