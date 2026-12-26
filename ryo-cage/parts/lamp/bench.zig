//! What a slider's step costs until whoever asks knows it, with a monitor that is made up. `zig build bench-lamp
//! -Doptimize=safe`. A real one takes some fiftieths of a second for each, and nobody waits for it.

const std = @import("std");
const pretend = @import("pretend.zig");
const sys = @import("zui").os.sys;

pub fn main() !void {
    var all = [_]pretend.Monitor{.{ .wires = 10 }};
    var s: pretend.Stage = undefined;
    try s.init(&all);
    try s.plug("HDMI-A-1", &all[0]);
    try s.wire("10", pretend.card, "NVIDIA i2c adapter 7 at 1:00.0");
    try s.begin();
    defer s.deinit();
    var l: pretend.Listener = try .init(&s);
    defer l.deinit();
    try l.after(&s, 200);
    const n = 5000;
    const from = sys.monoNs();
    for (0..n) |i| try l.set(&s, "HDMI-A-1", @intCast(i % 100));
    std.debug.print("a step of the slider, there and back: {d} ns ({d} of {d} reached the monitor)\n", .{ (sys.monoNs() - from) / n, all[0].told, n });
}
