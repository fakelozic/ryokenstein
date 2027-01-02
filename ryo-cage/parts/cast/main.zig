//! ryo-cast: passes the film of the screen, or of one window, on to PipeWire. `ryo-cast [--pointer | --pointer-apart] [--mhz 60000]`

const std = @import("std");
const zui = @import("zui");
const cast = @import("cast");
const sys = zui.os.sys;

pub const std_options: std.Options = .{ .enable_segfault_handler = false, .allow_stack_tracing = false, .signal_stack_size = zui.os.signal_stack_size };

pub fn main(init: std.process.Init) u8 {
    const args = init.minimal.args.toSlice(init.arena.allocator()) catch return 2;
    const words = init.arena.allocator().alloc([]const u8, args.len -| 1) catch return 2;
    for (words, args[1..]) |*to, from| to.* = from;
    const options = cast.Options.parse(words) orelse {
        std.debug.print("ryo-cast [--pointer | --pointer-apart] [--mhz 60000]\n", .{});
        return 2;
    };
    zui.os.signals.ignorePipe();
    const conn = zui.wl.Conn.open(.of(init.minimal.environ)) catch |err| return sad(err);
    var c: cast.Cast = undefined;
    c.init(std.heap.c_allocator, conn, options) catch |err| return sad(err);
    defer c.deinit();
    c.run(0, 1);
    return if (c.over == null or c.over == .gone) 0 else 1;
}

fn sad(err: anyerror) u8 {
    std.debug.print("ryo-cast: {s}\n", .{sys.describe(err)});
    sys.writeAll(1, "over why=desktop\n") catch {};
    return 1;
}
