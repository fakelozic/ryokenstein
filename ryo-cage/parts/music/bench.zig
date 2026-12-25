//! What a word of a player costs until whoever asks knows the new song. `zig build bench-music -Doptimize=safe`

const std = @import("std");
const pretend = @import("pretend.zig");
const sys = @import("zui").os.sys;

pub fn main() !void {
    var all = [_]pretend.Player{.{ .name = "a", .owner = ":1.7", .called = "A", .status = "Playing", .title = "one", .artists = &.{"b"} }};
    var s: pretend.Stage = undefined;
    try s.init(&all);
    defer s.deinit();
    var l: pretend.Listener = try .init(&s);
    defer l.deinit();
    const n = 5000;
    const from = sys.monoNs();
    for (0..n) |i| {
        all[0].title = if (i % 2 == 0) "two" else "one";
        try s.says(&all[0]);
        try l.hear(&s);
    }
    std.debug.print("a new song, from the player to whoever asks: {d} ns ({d} of {d} told)\n", .{ (sys.monoNs() - from) / n, l.times, n });
}
