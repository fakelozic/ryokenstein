//! ryo-uses: which app uses a camera or the microphone, for whoever asks.

const std = @import("std");
const zui = @import("zui");
const uses = @import("uses");
const sys = zui.os.sys;

pub const std_options: std.Options = .{ .enable_segfault_handler = false, .allow_stack_tracing = false, .signal_stack_size = zui.os.signal_stack_size };

var part: uses.Part = undefined;

pub fn main(init: std.process.Init.Minimal) u8 {
    // The session ends: what is in use then was used until now.
    const end = zui.os.signals.block() catch |e| return sad(e);
    zui.os.signals.ignorePipe();
    const env: sys.Environ = .of(init.environ);
    const gpa = std.heap.c_allocator;
    const server = uses.Server.init(gpa, env, uses.name) catch |e| return sad(e);
    part = uses.Part.init(gpa, server, .of(env)) catch |e| return sad(e);
    defer part.deinit();
    while (zui.os.signals.take(end) == null) {
        part.turn(sys.monoNs(), @intCast(@divFloor(sys.wallNs(), std.time.ns_per_s)));
        part.wait(end);
    }
    return 0;
}

fn sad(e: anyerror) u8 {
    std.debug.print("ryo-uses: {s}\n", .{sys.describe(e)});
    return 1;
}
