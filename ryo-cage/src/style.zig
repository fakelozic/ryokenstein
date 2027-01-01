//! The design, as plain data: colours, sizes and motion. It is read from a file, so another look
//! needs no other program. Whatever the file leaves out is as here. A file with a mistake in it
//! changes nothing; the old design stays, and `read` says what is wrong and where.

const std = @import("std");
const zui = @import("zui");
const Accent = @import("accent").Accent;
const Allocator = std.mem.Allocator;

pub const Style = struct {
    look: enum { night, day } = .night,
    corner: Corner = .{},
    bar: Bar = .{},
    shadow: Shadow = .{},
    glass: Glass = .{},
    motion: Motion = .{},
    keys: Keys = .{},
    night: Colors = .{},
    day: Day = .{},

    /// The corners of windows, in units. All of our own round things follow from it.
    pub const Corner = struct {
        radius: f32 = 12,
        /// 2 is a part of a circle, more bends earlier and softer. 3.3 is Apple's curve.
        exponent: f32 = 3.3,
    };

    /// What lies below apps that only ask for it to be soft. Their own colours are made for a plain blur, so it is
    /// made neither darker nor brighter.
    pub const Glass = struct {
        blur: f32 = 60,
        saturation: f32 = 1.4,
        /// What shines through the window of an app: the wallpaper, which is always calm, or what really lies behind it.
        from: @import("frost.zig").Glass.From = .desktop,
    };

    pub const Bar = struct {
        height: u8 = 36,
        text: f32 = 13,
    };

    pub const Shadow = struct {
        /// How far it reaches, and how far it hangs down, in units.
        size: f32 = 18,
        down: f32 = 6,
        /// 0 to 1.
        strength: f32 = 0.24,
        /// The fine line around windows, in the cool colour around the one in use.
        line: bool = true,
    };

    pub const Motion = struct {
        on: bool = true,
        /// How long opening and closing takes, and moving to a place, in thousandths of a second.
        open: u16 = 130,
        move: u16 = 170,
        /// The same for what opens from the panel.
        pop: u16 = 130,
        /// How long the lock's picture takes to fade once it is opened.
        unlock: u16 = 360,
        /// Without it windows open and close at once, and only the rest moves.
        appear: bool = true,
    };

    pub const Keys = struct {
        /// The keys go to the window under the mouse, after so many thousandths of a second. Without
        /// it only a click counts.
        follow_mouse: bool = true,
        after: u16 = 240,
        rest: u16 = 80,
    };

    /// Grey, with a trace of blue. The two colours in it are the accent, unless a design says others.
    pub const Colors = struct {
        paper: u24 = 0x1b2024,
        bar: u24 = 0x202427,
        bar_idle: u24 = 0x1a1e20,
        ink: u24 = 0xebedee,
        ink_idle: u24 = 0x8f979d,
        /// The fine line around windows, and what lies under a button with the mouse on it. Both
        /// are mostly see-through.
        hair: u24 = 0xffffff,
        /// Behind the windows to choose from.
        panel: u24 = 0x202427,
        cool: u24 = Accent.pond.cool(false),
        hot: u24 = Accent.pond.hot(false),
    };

    /// The same names with the day's own values: a file that changes one of them keeps the others.
    pub const Day = struct {
        paper: u24 = 0xf2f4f5,
        bar: u24 = 0xebeef0,
        bar_idle: u24 = 0xf4f6f7,
        ink: u24 = 0x1a1e20,
        ink_idle: u24 = 0x636b71,
        hair: u24 = 0x14181a,
        panel: u24 = 0xfbfcfd,
        cool: u24 = Accent.pond.cool(true),
        hot: u24 = Accent.pond.hot(true),
    };

    /// Takes the accent on, where the design left the built in one.
    pub fn wear(s: *Style, accent: Accent) void {
        inline for (.{ "cool", "hot" }) |name| {
            const its = @field(Accent, name);
            if (@field(s.night, name) == @field(Colors{}, name)) @field(s.night, name) = its(accent, false);
            if (@field(s.day, name) == @field(Day{}, name)) @field(s.day, name) = its(accent, true);
        }
        const of = accent.set() orelse return;
        const night = of.night orelse return;
        inline for (.{ "paper", "bar", "bar_idle", "panel" }, .{ "paper", "bar", "bar_idle", "pop" }) |name, in| {
            if (@field(s.night, name) == @field(Colors{}, name)) @field(s.night, name) = @field(night, in);
        }
    }

    pub fn colors(s: *const Style) Colors {
        if (s.look == .night) return s.night;
        var c: Colors = undefined;
        inline for (@typeInfo(Colors).@"struct".field_names) |name| @field(c, name) = @field(s.day, name);
        return c;
    }

    /// What is out of bounds, or null.
    fn wrong(s: *const Style) ?[]const u8 {
        const R = struct { f32, f32, f32, []const u8 };
        const all = [_]R{
            .{ s.corner.radius, 0, 40, "corner.radius must be 0 to 40" },
            .{ s.corner.exponent, 1, 20, "corner.exponent must be 1 to 20" },
            .{ @floatFromInt(s.bar.height), 20, 80, "bar.height must be 20 to 80" },
            .{ s.bar.text, 6, 40, "bar.text must be 6 to 40" },
            .{ s.shadow.size, 0, 120, "shadow.size must be 0 to 120" },
            .{ s.shadow.down, 0, 60, "shadow.down must be 0 to 60" },
            .{ s.shadow.strength, 0, 1, "shadow.strength must be 0 to 1" },
            .{ s.glass.blur, 1, 200, "glass.blur must be 1 to 200" },
            .{ s.glass.saturation, 0, 4, "glass.saturation must be 0 to 4" },
            .{ @floatFromInt(s.motion.open), 0, 2000, "motion.open must be 0 to 2000" },
            .{ @floatFromInt(s.motion.move), 0, 2000, "motion.move must be 0 to 2000" },
            .{ @floatFromInt(s.motion.pop), 0, 2000, "motion.pop must be 0 to 2000" },
            .{ @floatFromInt(s.keys.after), 0, 5000, "keys.after must be 0 to 5000" },
        };
        // Written so that NaN is wrong too.
        for (all) |r| if (!(r[0] >= r[1] and r[0] <= r[2])) return r[3];
        return null;
    }
};

/// Reads a design. `Bad`: `why` says what is wrong with it.
pub fn read(gpa: Allocator, text: [:0]const u8, why: *std.Io.Writer) error{ OutOfMemory, Bad }!Style {
    @setEvalBranchQuota(4000);
    if (!zui.os.zon.readable(text)) {
        why.writeAll("style.zon: not a design, or one that lies too deep in itself\n") catch {};
        return error.Bad;
    }
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    var notes: std.zon.parse.Diagnostics = undefined;
    const s = std.zon.parse.fromSliceNoAlloc(Style, .{ .gpa = gpa, .arena = arena.allocator(), .source = text, .diagnostics = &notes }) catch |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
        error.ParseZon => {
            why.print("{f}", .{notes.fmt("style.zon")}) catch {};
            return error.Bad;
        },
    };
    if (s.wrong()) |what| {
        why.print("style.zon: {s}\n", .{what}) catch {};
        return error.Bad;
    }
    return s;
}

test "a design is read, and what it leaves out stays" {
    const gpa = std.testing.allocator;
    var buf: [1000]u8 = undefined;
    var why: std.Io.Writer = .fixed(&buf);
    try std.testing.expectEqualDeep(Style{}, try read(gpa, ".{}", &why));
    const s = try read(gpa,
        \\// A comment.
        \\.{
        \\    .look = .day,
        \\    .corner = .{ .radius = 0 },
        \\    .motion = .{ .on = false },
        \\    .day = .{ .hot = 0x00ff00 },
        \\}
    , &why);
    try std.testing.expectEqual(@as(f32, 0), s.corner.radius);
    try std.testing.expectEqual((Style{}).corner.exponent, s.corner.exponent);
    try std.testing.expect(!s.motion.on);
    try std.testing.expectEqual(@as(u24, 0x00ff00), s.colors().hot);
    try std.testing.expectEqual((Style.Day{}).bar, s.colors().bar);
    // The example shows what is built in.
    try std.testing.expectEqualDeep(Style{}, try read(gpa, @embedFile("style.zon"), &why));
    try std.testing.expectEqualStrings("", why.buffered());
}

test "a design with a mistake is refused, with the place" {
    const gpa = std.testing.allocator;
    var buf: [1000]u8 = undefined;
    for ([_][:0]const u8{ "", ".{", ".{ .loook = .day }", ".{ .look = .dawn }", ".{\n .bar = .{ .height = 300 } }", ".{ .bar = .{ .height = 2 } }", ".{ .corner = .{ .radius = nan } }", ".{ .day = .{ .hot = 0x1000000 } }" }) |bad| {
        var why: std.Io.Writer = .fixed(&buf);
        try std.testing.expectError(error.Bad, read(gpa, bad, &why));
        try std.testing.expect(std.mem.startsWith(u8, why.buffered(), "style.zon"));
    }
}
