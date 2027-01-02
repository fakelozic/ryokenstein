//! What the person's choices (the part `choices`, `~/.config/ryo/settings.zon`) make of our design and of the wallpaper.
//! Settings and the panel write that file, we only read it, and again whenever it changes.

const std = @import("std");
const Allocator = std.mem.Allocator;
const Style = @import("style.zig").Style;
const walls = @import("walls");
const Wish = @import("wallpaper.zig").Wish;
const Folder = @import("wallpaper.zig").Folder;
const choices = @import("choices");
const Choices = choices.Choices;
const Accent = choices.Accent;

/// The design with the person's wishes over it.
pub fn style(c: *const Choices, design: *const Style, hour: u5) Style {
    var s = design.*;
    if (c.mode) |mode| s.look = if (mode.bright(hour)) .day else .night;
    if (c.motion) |millis| {
        // All that moves keeps its pace to the rest. To a design that opens nearly at once there is no pace.
        const moved = if (s.motion.open < 40) s.motion.move else @as(u32, s.motion.move) * millis / s.motion.open;
        s.motion.open = millis;
        s.motion.pop = millis;
        s.motion.move = @intCast(@min(2000, moved));
        if (millis == 0) s.motion.on = false;
    }
    switch (c.open) {
        .quick => {},
        .smooth => s.motion.open = @min(2000, s.motion.open / 5 * 8),
        .instant => s.motion.appear = false,
    }
    if (c.through == .windows) s.glass.from = .below;
    if (c.focus) |f| s.keys.follow_mouse = f == .hover;
    s.wear(c.accent);
    return s;
}

/// The wallpaper, in this look.
pub fn wallpaper(c: *const Choices, light_look: bool) Wish {
    const first = walls.first(c.accent);
    const name = if (c.wall.name.len > 0) c.wall.name else @tagName(first);
    var w: Wish = .{ .name = walls.Name.of(name) orelse first, .look = .{
        .light = light_look,
        .accent = c.accent,
        .plain = walls.solid(name) orelse 0,
    } };
    for ([_]struct { []const u8, Folder }{ .{ "own:", .own }, .{ "ryo:", .ours } }) |m| {
        if (std.mem.startsWith(u8, name, m[0])) w.fileNamed(m[1], name[m[0].len..]);
    }
    return w;
}

/// What was read, and the words in it.
pub const Kept = struct {
    arena: std.heap.ArenaAllocator,
    now: Choices = .{},

    pub fn init(gpa: Allocator) Kept {
        return .{ .arena = .init(gpa) };
    }

    pub fn deinit(k: *Kept) void {
        k.arena.deinit();
    }

    /// Takes the choices in `text`. What isn't understood is told to `why`, and only that isn't chosen. `Broken`: nobody
    /// can read any of it, and the old ones stay.
    pub fn take(k: *Kept, text: [:0]const u8, why: *std.Io.Writer) error{ OutOfMemory, Broken }!void {
        var arena: std.heap.ArenaAllocator = .init(k.arena.child_allocator);
        errdefer arena.deinit();
        // The shell has choices of its own in there.
        const c = try choices.text.read(Choices, arena.allocator(), text, .{ .to = why, .name = choices.file_name, .shared = true });
        k.arena.deinit();
        k.arena = arena;
        k.now = c;
    }
};

const t = std.testing;

test "the file of Settings is read, what isn't ours is passed over, and a word of a newer version costs only itself" {
    var k: Kept = .init(t.allocator);
    defer k.deinit();
    var buf: [1000]u8 = undefined;
    var why: std.Io.Writer = .fixed(&buf);
    try k.take(
        \\.{
        \\    .mode = .light, .accent = .green, .windows = .glass, .motion = 9999, .panel = .{ .icons = 24 },
        \\    .pins = .{ "buzz", "folio" }, .favourites = null, .focus = .hover, .place = .middle,
        \\    .mouse = .{ .speed = 200, .double = 1 },
        \\    .displays = .{ .{ .name = "DP-1", .scale = 150 }, .{ .name = "HDMI-A-1", .width = 1920, .height = 1080, .rate = 60000, .scale = 900, .brightness = 0 } },
        \\    .trial = .{ .name = "DP-1", .scale = 125 },
        \\}
    , &why);
    try t.expectEqual(.hover, k.now.focus.?);
    try t.expectEqual(@as(u16, 1000), k.now.motion.?);
    try t.expectEqual(@as(u8, 100), k.now.mouse.speed);
    try t.expectEqual(@as(u16, 200), k.now.mouse.double);
    try t.expectEqualStrings("", k.now.keyboard.layout);
    try t.expectEqualStrings("", why.buffered());
    try t.expectEqual(@as(u16, 125), k.now.display("DP-1").?.scale);
    try t.expectEqual(@as(u16, 200), k.now.display("HDMI-A-1").?.scale);
    try t.expectEqual(null, k.now.display("DP-2"));
    // Lying so deep in itself, the parser would use up the stack on it.
    var deep = std.mem.zeroes([200_000:0]u8);
    for (&deep, 0..) |*c, i| c.* = ".{"[i % 2];
    for ([_][:0]const u8{ "", ".{", &deep }) |bad| {
        why.end = 0;
        try t.expectError(error.Broken, k.take(bad, &why));
        try t.expectEqual(.hover, k.now.focus.?);
        try t.expect(why.buffered().len > 20);
    }
    for ([_][:0]const u8{ ".{ .place = .middle, .focus = .wink }", ".{ .place = .middle, .motion = -1 }", ".{ .place = .middle, .accent = .violet }" }) |newer| {
        why.end = 0;
        try k.take(newer, &why);
        try t.expect(k.now.place == .middle and k.now.focus == null and k.now.motion == null and k.now.accent == .pond);
        try t.expect(std.mem.startsWith(u8, why.buffered(), "settings.zon:1:"));
    }
}

test "a wish goes over the design, and what nobody wished for stays the design's" {
    const plain: Style = .{ .motion = .{ .open = 200, .move = 300 } };
    try t.expectEqualDeep(plain, style(&.{}, &plain, 12));
    const c: Choices = .{ .mode = .auto, .motion = 100, .open = .smooth, .focus = .click, .accent = .green };
    const day = style(&c, &plain, 7);
    try t.expectEqual(.day, day.look);
    try t.expectEqual(.night, style(&c, &plain, 19).look);
    try t.expectEqual(@as(u16, 160), day.motion.open);
    try t.expectEqual(@as(u16, 150), day.motion.move);
    try t.expect(!day.keys.follow_mouse and day.motion.on and day.motion.appear);
    try t.expectEqual(Accent.green.cool(false), style(&c, &plain, 0).colors().hot);
    try t.expectEqual(Accent.green.cool(true), day.colors().cool);
    const two = style(&.{ .accent = .blue_orange }, &plain, 0).colors();
    try t.expect(two.cool == Accent.blue_orange.cool(false) and two.hot == Accent.blue_orange.hot(false));
    // A colour of somebody's own design counts more.
    try t.expectEqual(@as(u24, 0x123456), style(&c, &.{ .night = .{ .hot = 0x123456 } }, 0).colors().hot);
    try t.expect(!style(&.{ .motion = 0 }, &plain, 0).motion.on);
    try t.expect(!style(&.{ .open = .instant }, &plain, 0).motion.appear);
    try t.expectEqual(.desktop, style(&.{}, &plain, 0).glass.from);
    try t.expectEqual(.below, style(&.{ .through = .windows }, &plain, 0).glass.from);
}

test "a design that opens at once doesn't make every window glide for two seconds" {
    const c: Choices = .{ .motion = 130 };
    for ([_][3]u16{ .{ 130, 340, 340 }, .{ 65, 170, 340 }, .{ 40, 100, 325 }, .{ 10, 340, 340 }, .{ 0, 340, 340 } }) |q| {
        var design: Style = .{};
        design.motion.open = q[0];
        design.motion.move = q[1];
        try t.expectEqual(q[2], style(&c, &design, 12).motion.move);
    }
}

test "two colours bring their wallpaper, until another one is chosen" {
    var c: Choices = .{};
    try t.expectEqual(.still, wallpaper(&c, true).name);
    c.accent = .blue_pink;
    const w = wallpaper(&c, true);
    try t.expect(w.name == .afterglow and w.look.accent == .blue_pink);
    c.wall.name = "dawn";
    try t.expectEqual(.dawn, wallpaper(&c, true).name);
}

test "a wallpaper is painted, a photo of ours, or the person's own" {
    for ([_]struct { []const u8, walls.Name, Folder, []const u8 }{
        .{ "dawn", .dawn, .own, "" },
        .{ "", .still, .own, "" },
        .{ "gone", .still, .own, "" },
        .{ "#336698", .plain, .own, "" },
        .{ "own:a.png", .still, .own, "a.png" },
        .{ "ryo:02-landscape-Blue hour.png", .still, .ours, "02-landscape-Blue hour.png" },
        .{ "ryo:../a.png", .still, .ours, "" },
    }) |x| {
        const w = wallpaper(&.{ .wall = .{ .name = x[0] } }, true);
        try t.expectEqual(x[1], w.name);
        try t.expectEqual(x[2], w.from);
        try t.expectEqualStrings(x[3], std.mem.sliceTo(&w.file, 0));
        try t.expect(w.look.light);
        try t.expectEqual(@as(u24, if (w.name == .plain) 0x336698 else 0), w.look.plain);
    }
}
