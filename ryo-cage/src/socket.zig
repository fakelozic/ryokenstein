//! The door apps knock on: a socket in the runtime folder, with a lock file beside it so two
//! window programs never share a name.

const std = @import("std");
const zui = @import("zui");
const sys = zui.os.sys;
const linux = std.os.linux;

pub const Socket = struct {
    fd: sys.fd_t,
    lock: sys.fd_t,
    path: sys.Path,
    lock_path: sys.Path,
    name_buf: [16]u8 = undefined,
    name_len: usize = 0,

    /// Opens the first free name, "ryo-0" and up.
    pub fn open(folder: []const u8) !Socket {
        for (0..32) |n| {
            var s: Socket = undefined;
            const text = std.fmt.bufPrint(&s.name_buf, "ryo-{d}", .{n}) catch unreachable;
            s.name_len = text.len;
            const addr = try sys.unixAddressIn(folder, text);
            s.path = try sys.Path.join(&.{ folder, text });
            var lock_name: [24]u8 = undefined;
            s.lock_path = try sys.Path.join(&.{ folder, std.fmt.bufPrint(&lock_name, "{s}.lock", .{text}) catch unreachable });
            s.lock = try sys.open(s.lock_path.z(), .{ .ACCMODE = .RDWR, .CREAT = true }, 0o600);
            if (!try sys.tryLock(s.lock)) {
                sys.close(s.lock);
                continue;
            }
            errdefer sys.close(s.lock);
            // The lock is ours, so a socket that is still there is a dead one.
            try sys.removeIfThere(s.path.z());
            s.fd = @intCast(try sys.check(linux.socket(linux.AF.UNIX, linux.SOCK.STREAM | linux.SOCK.CLOEXEC | linux.SOCK.NONBLOCK, 0)));
            errdefer sys.close(s.fd);
            _ = try sys.check(linux.bind(s.fd, @ptrCast(&addr), @sizeOf(linux.sockaddr.un)));
            _ = try sys.check(linux.listen(s.fd, 128));
            return s;
        }
        return error.NoFreeName;
    }

    pub fn name(s: *const Socket) []const u8 {
        return s.name_buf[0..s.name_len];
    }

    pub fn close(s: *Socket) void {
        sys.close(s.fd);
        sys.removeIfThere(s.path.z()) catch {};
        sys.removeIfThere(s.lock_path.z()) catch {};
        sys.close(s.lock);
    }

    /// The next app at the door, or null.
    pub fn accept(s: *Socket) error{Full}!?sys.fd_t {
        return knocked(s.fd);
    }
};

/// The next one who knocks at a socket that listens, or null. `Full`: somebody is there, but the system lets us open
/// nothing more. Then `Pause` it: the socket stays readable, and waiting for it would be over at once, again and again.
pub fn knocked(at: sys.fd_t) error{Full}!?sys.fd_t {
    while (true) {
        const got = linux.accept4(at, null, null, linux.SOCK.CLOEXEC | linux.SOCK.NONBLOCK);
        switch (linux.errno(got)) {
            .SUCCESS => return @intCast(got),
            // The second one knocked and left again.
            .INTR, .CONNABORTED => continue,
            .AGAIN => return null,
            else => return error.Full,
        }
    }
}

/// Nobody is let in for a moment, as there was no room. Those who knock wait at the socket, and come in afterwards.
pub const Pause = struct {
    until: u64 = 0,
    /// It was said already, and nobody came in since.
    told: bool = false,

    const length = std.time.ns_per_s;

    /// True the first time: worth a line in the log.
    pub fn begin(q: *Pause, now: u64) bool {
        q.until = now + length;
        defer q.told = true;
        return !q.told;
    }
    pub fn on(q: *const Pause, now: u64) bool {
        return now < q.until;
    }
    /// What to wait for: nothing while it lasts.
    pub fn door(q: *const Pause, now: u64, fd: sys.fd_t) sys.fd_t {
        return if (q.on(now)) -1 else fd;
    }
};
