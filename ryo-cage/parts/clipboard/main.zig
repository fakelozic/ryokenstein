//! ryo-clipboard: keeps what was copied. The window program starts it, and gives it a line of its own.

const std = @import("std");
const zui = @import("zui");
const clipboard = @import("clipboard");
const sys = zui.os.sys;

pub const std_options: std.Options = .{ .enable_segfault_handler = false, .allow_stack_tracing = false, .signal_stack_size = zui.os.signal_stack_size };

var part: clipboard.Part = undefined;

pub fn main(init: std.process.Init.Minimal) u8 {
    // The session ends: what isn't on the disk yet is written on the way out.
    const end = zui.os.signals.block() catch |e| return sad(e);
    zui.os.signals.ignorePipe();
    const env: sys.Environ = .of(init.environ);
    var conn = zui.wl.Conn.open(env) catch |e| return sad(e);
    defer conn.deinit();
    part.init(std.heap.c_allocator, env, &conn) catch |e| return sad(e);
    defer part.deinit();
    while (!part.over and zui.os.signals.take(end) == null) {
        part.wait(end, part.turn(sys.monoNs(), @intCast(@divFloor(sys.wallNs(), std.time.ns_per_s))));
    }
    return 0;
}

fn sad(e: anyerror) u8 {
    std.debug.print("ryo-clipboard: {s}\n", .{if (e == error.NotTheKeeper) "only the window program can start this, with a line of its own (ryo-cage --clipboard)" else sys.describe(e)});
    return 1;
}
