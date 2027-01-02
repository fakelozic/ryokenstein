//! How long it takes to read what a person chose, and to change one thing in it: both happen while somebody looks.

const std = @import("std");
const choices = @import("choices");
const sys = @import("zui").os.sys;

/// As long as that of somebody who changed a lot.
const words: [:0]const u8 =
    \\.{
    \\    .mode = .auto, .accent = .green, .motion = 200, .open = .smooth, .focus = .click,
    \\    .panel = .{ .side = .dock, .icons = 24, .seconds = true }, .pins = .{ "a", "b", "c", "d", "e", "f", "g", "h" },
    \\    .wall = .{ .name = "own:beach.png", .used = .{ "own:beach.png", "still", "dawn", "#336698" } },
    \\    .mouse = .{ .speed = 62, .scroll = 30, .natural = true, .double = 350 },
    \\    .keyboard = .{ .layout = "de", .short = .{ .{ .from = "brb", .to = "be right back" }, .{ .from = "omw", .to = "on my way" } } },
    \\    .displays = .{ .{ .name = "DP-1", .width = 2560, .height = 1440, .rate = 144000, .scale = 125 }, .{ .name = "HDMI-A-1", .scale = 90 } },
    \\    .text = .{ .font = "Noto Sans", .size = .large }, .night = .{ .on = true, .warmth = 40 },
    \\}
;

pub fn main(init: std.process.Init) !void {
    const gpa = init.gpa;
    const rounds = 2000;
    const took = try gpa.alloc(u64, rounds);
    defer gpa.free(took);
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const a = arena.allocator();
    for ([_]bool{ false, true }) |changes| {
        for (took) |*one| {
            _ = arena.reset(.retain_capacity);
            const from = sys.monoNs();
            const now = try choices.text.read(choices.Choices, a, words, null);
            if (changes) {
                var next = now;
                next.mouse.speed = 10;
                std.mem.doNotOptimizeAway(try choices.text.change(choices.Choices, a, words, &now, &next));
            }
            std.mem.doNotOptimizeAway(&now);
            one.* = sys.monoNs() - from;
        }
        std.mem.sort(u64, took, {}, std.sort.asc(u64));
        std.debug.print("{s}: {d} µs usually, {d} µs for 95 of 100, {d} µs at worst; lower is better\n", .{
            if (changes) "read, and one changed" else "read",
            took[rounds / 2] / 1000,
            took[rounds * 95 / 100] / 1000,
            took[rounds - 1] / 1000,
        });
    }
}
