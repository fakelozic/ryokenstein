//! Who is logged in: what they are called, and whether they can use sudo.

const std = @import("std");
const zui = @import("zui");
const Name = @import("app.zig").Name;
const nameOf = @import("lock/state.zig").nameOf;
const linux = std.os.linux;

pub const Who = struct {
    login: Name = .of("you"),
    name: Name = .of("You"),
    sudo: bool = false,

    /// As the system has it now: a name can change while somebody is logged in.
    pub fn look() Who {
        var q: Who = .{ .sudo = trusted() };
        const one = std.c.getpwuid(linux.getuid()) orelse return q;
        q.login = .of(std.mem.span(one.name orelse return q));
        q.name = nameOf(if (one.gecos) |g| std.mem.span(g) else "", q.login.slice());
        return q;
    }
    /// Whoever is in "wheel" may, here and on most Linuxes.
    fn trusted() bool {
        const wheel = (std.c.getgrnam("wheel") orelse return false).gid;
        var all: [256]linux.gid_t = undefined;
        const n = linux.getgroups(all.len, &all);
        if (linux.errno(n) != .SUCCESS) return false;
        return std.mem.findScalar(linux.gid_t, all[0..n], wheel) != null;
    }
};

test "whoever runs this has a name" {
    const q: Who = .look();
    try std.testing.expect(q.login.len > 0 and q.name.len > 0);
}
