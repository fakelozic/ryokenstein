//! What reading a month of faults costs. `zig build bench-faults -Doptimize=safe`

const std = @import("std");
const zui = @import("zui");
const faults = @import("faults");
const sys = zui.os.sys;

const n = 20_000;

pub fn main() !void {
    const gpa = std.heap.c_allocator;
    var log: std.Io.Writer.Allocating = .init(gpa);
    defer log.deinit();
    for (0..n) |i| try log.writer.print(
        "{{\"__CURSOR\":\"s=0;i={d};b=0\",\"__REALTIME_TIMESTAMP\":\"{d}\",\"_PID\":\"{d}\",\"_COMM\":\"ryo-panel\",\"_EXE\":\"/usr/bin/ryo-panel\",\"PRIORITY\":\"6\",\"MESSAGE\":\"ryo-panel: picture {d} of \\\"a name\\\" in /home/me/x can't be read\"}}\n",
        .{ i, i * 1000, i % 50, i },
    );
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    var one: std.heap.ArenaAllocator = .init(gpa);
    defer one.deinit();
    var s: faults.Sum = .{ .a = arena.allocator(), .now = 0 };
    var r: std.Io.Reader = .fixed(log.written());
    const from = sys.monoNs();
    try faults.take(&r, &one, &s);
    std.debug.print("{d} lines of the log read and summed up: {d} ms, {d} KB kept ({d} fault)\n", .{ n, (sys.monoNs() - from) / std.time.ns_per_ms, arena.queryCapacity() >> 10, s.faults.count() });
}
