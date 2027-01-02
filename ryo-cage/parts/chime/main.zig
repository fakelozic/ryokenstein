//! ryo-chime: plays one short sound when it is asked to, and ends when nobody asks any more.

const std = @import("std");
const zui = @import("zui");
const chime = @import("chime");
const sys = zui.os.sys;
const linux = std.os.linux;

pub const std_options: std.Options = .{ .enable_segfault_handler = false, .allow_stack_tracing = false, .signal_stack_size = zui.os.signal_stack_size };

pub fn main(init: std.process.Init.Minimal) !void {
    const env: sys.Environ = .of(init.environ);
    var player: chime.Canberra = try .init(env);
    defer player.deinit();
    var part: chime.Part(chime.Canberra) = try .init(std.heap.c_allocator, env, &player);
    defer part.deinit();
    while (part.step(sys.monoNs())) |until| {
        var fds = [_]linux.pollfd{ .{ .fd = part.server.fd, .events = linux.POLL.IN, .revents = 0 }, .{ .fd = player.fd, .events = linux.POLL.IN, .revents = 0 } };
        sys.poll(&fds, until -| sys.monoNs()) catch {};
    }
}
