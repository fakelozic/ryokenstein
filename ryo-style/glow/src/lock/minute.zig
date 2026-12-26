//! Tells when the next minute begins on the wall's clock, or the next second. It also tells at once when the clock was
//! set, and when the computer wakes up: the time on the lock screen is the first thing one looks at then.

const std = @import("std");
const zui = @import("zui");
const sys = zui.os.sys;
const linux = std.os.linux;

pub const Minute = struct {
    /// -1: nobody tells us.
    fd: sys.fd_t = -1,

    pub fn init() Minute {
        const fd = sys.check(linux.timerfd_create(.REALTIME, .{ .NONBLOCK = true, .CLOEXEC = true })) catch return .{};
        return .{ .fd = @intCast(fd) };
    }
    pub fn deinit(m: *Minute) void {
        if (m.fd >= 0) sys.close(m.fd);
    }

    /// `now` in seconds since 1970, and every so many of them; 0: not any more.
    pub fn arm(m: *Minute, now: i64, every: i64) void {
        if (m.fd < 0) return;
        var said: [8]u8 = undefined;
        _ = sys.read(m.fd, &said) catch 0;
        const at: linux.itimerspec = .{ .it_interval = .{ .sec = 0, .nsec = 0 }, .it_value = .{ .sec = if (every == 0) 0 else @intCast(next(now, every)), .nsec = 0 } };
        _ = linux.timerfd_settime(m.fd, .{ .ABSTIME = true, .CANCEL_ON_SET = true }, &at, null);
    }
};

fn next(now: i64, every: i64) i64 {
    return now - @mod(now, every) + every;
}

test "it tells when the next one begins, and only then" {
    const t = std.testing;
    try t.expectEqual(120, next(60, 60));
    try t.expectEqual(120, next(119, 60));
    try t.expectEqual(8, next(7, 1));
    var m: Minute = .init();
    defer m.deinit();
    var fds = [_]linux.pollfd{.{ .fd = m.fd, .events = linux.POLL.IN, .revents = 0 }};
    const wall: i64 = @intCast(@divFloor(sys.wallNs(), std.time.ns_per_s));
    m.arm(wall + 3600, 60);
    try t.expectEqual(0, linux.poll(&fds, 1, 0));
    // One that is over already: at once. Armed again it is quiet.
    m.arm(wall - 3600, 60);
    try t.expectEqual(1, linux.poll(&fds, 1, 1000));
    m.arm(wall + 3600, 60);
    try t.expectEqual(0, linux.poll(&fds, 1, 0));
    // Not any more, though the last one was not heard yet.
    m.arm(wall - 3600, 60);
    try t.expectEqual(1, linux.poll(&fds, 1, 1000));
    m.arm(wall, 0);
    try t.expectEqual(0, linux.poll(&fds, 1, 0));
}
