//! What it costs to find who has a camera open, on this computer as it is, and until whoever asks knows what WirePlumber wrote.
//! `zig build bench-uses -Doptimize=safe`

const std = @import("std");
const Stage = @import("tests.zig").Stage;
const holders = @import("holders.zig");
const sys = @import("zui").os.sys;

pub fn main() !void {
    var s: Stage = undefined;
    try s.init(std.heap.c_allocator);
    defer s.deinit();
    const n = 50;
    var from = sys.monoNs();
    for (0..n) |_| _ = holders.of("/dev", &.{.of("video0")});
    std.debug.print("who has a camera open, lower is better: {d} µs\n", .{(sys.monoNs() - from) / n / 1000});
    const at: sys.Path = try .join(&.{ s.places.pipes.?.slice(), "ryo-uses" });
    from = sys.monoNs();
    for (0..n) |i| {
        try @import("zui").os.private_file.replaceQuick(at.slice(), if (i % 2 == 0) "microphone/a=now 5\n" else "microphone/a=6\n");
        s.turn();
    }
    std.debug.print("an app begins with the microphone, until it is told: {d} µs ({d} told)\n", .{ (sys.monoNs() - from) / n / 1000, s.heard });
}
