//! ryo-notify: keeps the messages of apps until somebody is done with them.

const std = @import("std");
const zui = @import("zui");
const notify = @import("notify");
const sys = zui.os.sys;
const linux = std.os.linux;

pub const std_options: std.Options = .{ .enable_segfault_handler = false, .allow_stack_tracing = false, .signal_stack_size = zui.os.signal_stack_size };

var part: notify.Part = undefined;

pub fn main(init: std.process.Init.Minimal) !void {
    // The session ends: what isn't on the disk yet is written on the way out.
    const end = try zui.os.signals.block();
    try part.init(std.heap.c_allocator, .of(init.environ));
    defer part.deinit();
    const gate: sys.fd_t = @intCast(try sys.check(linux.epoll_create1(linux.EPOLL.CLOEXEC)));
    for ([_]sys.fd_t{ end, part.server.fd }) |fd| {
        var event: linux.epoll_event = .{ .events = linux.EPOLL.IN, .data = .{ .fd = fd } };
        _ = try sys.check(linux.epoll_ctl(gate, linux.EPOLL.CTL_ADD, fd, &event));
    }
    while (zui.os.signals.take(end) == null) part.turn(gate);
}
