//! Doors for apps in a sandbox (`wp_security_context_v1`, the standard for it). A sandbox, Flatpak above all, hands us a
//! socket that only its app can reach. Whoever comes in there gets nothing that reaches over the
//! whole desktop (`kept`): no lock, no panels, and no doors of its own.
//!
//! A door is open as long as its sandbox runs, not as long as the program that asked for it.

const std = @import("std");
const zui = @import("zui");
const sys = zui.os.sys;
const wl = zui.wl;
const p = wl.protocol;
const more = @import("more");
const linux = std.os.linux;
const Allocator = std.mem.Allocator;
const Client = @import("client.zig").Client;
const Server = @import("server.zig").Server;
const Request = @import("wire.zig").Request;
const op = @import("wire.zig").op;
const knocked = @import("socket.zig").knocked;
const Pause = @import("socket.zig").Pause;

const M = more.wp_security_context_manager_v1;
const C = more.wp_security_context_v1;

/// The most doors at once: far more than anybody has apps.
const most = 512;
/// So many may come in by one door before the others get their turn.
const at_once = 16;

/// What apps in a sandbox don't get. For taking a picture of the screen and the like they ask the portal, which asks
/// the person.
pub fn kept(interface: *const wl.Interface) bool {
    for ([_]*const wl.Interface{ &M.interface, &p.zwlr_layer_shell_v1.interface, &p.ext_session_lock_manager_v1.interface }) |i| if (interface == i) return true;
    return false;
}

pub const Door = struct {
    /// Where its apps knock.
    fd: sys.fd_t,
    /// The other end of it closes with the sandbox.
    end: sys.fd_t,
    /// What was said of it so far.
    said: struct { engine: bool = false, app: bool = false, instance: bool = false } = .{},

    pub fn close(d: *const Door) void {
        sys.close(d.fd);
        sys.close(d.end);
    }

    pub fn destroy(d: *Door, gpa: Allocator) void {
        d.close();
        gpa.destroy(d);
    }
};

/// Those that are open.
pub const Doors = struct {
    all: std.ArrayList(Door) = .empty,

    pub fn deinit(q: *Doors, gpa: Allocator) void {
        for (q.all.items) |*d| d.close();
        q.all.deinit(gpa);
    }

    /// Two files to wait for each.
    pub fn polls(q: *const Doors, gpa: Allocator, pause: *const Pause, now: u64, into: *std.ArrayList(linux.pollfd)) Allocator.Error!void {
        for (q.all.items) |d| try into.appendSlice(gpa, &.{
            .{ .fd = pause.door(now, d.fd), .events = linux.POLL.IN, .revents = 0 },
            .{ .fd = d.end, .events = linux.POLL.IN, .revents = 0 },
        });
    }

    /// Lets in who knocked. `fds`: those of `polls`, after waiting.
    pub fn work(q: *Doors, v: *Server, fds: []const linux.pollfd) void {
        var i = fds.len / 2;
        while (i > 0) {
            i -= 1;
            const d = q.all.items[i];
            if (fds[2 * i].revents & linux.POLL.IN != 0) for (0..at_once) |_| {
                const fd = (knocked(d.fd) catch {
                    v.full();
                    break;
                }) orelse break;
                v.pause.told = false;
                const c = v.connect(fd) catch continue;
                c.boxed = true;
            };
            // Whoever is in stays in.
            if (fds[2 * i + 1].revents != 0 or fds[2 * i].revents & ~@as(i16, linux.POLL.IN) != 0) q.all.orderedRemove(i).close();
        }
    }
};

pub fn onManager(c: *Client, r: *Request) Allocator.Error!void {
    if (r.opcode != op(M, "create_listener")) return;
    const id = r.newId(0);
    const d = try c.gpa().create(Door);
    d.* = .{ .fd = r.takeFd(1), .end = r.takeFd(2) };
    c.conn.setData(id, .{ .door = d });
    if (!listens(d.fd)) return c.conn.fail(r.id, M.Error.invalid_listen_fd, "that isn't a socket that listens", .{});
    // Somebody may knock and be gone again before we look. That must not hold us up.
    sys.setNonblocking(d.fd, true) catch return c.conn.fail(r.id, M.Error.invalid_listen_fd, "that socket can't be used", .{});
}

pub fn onDoor(c: *Client, r: *Request) Allocator.Error!void {
    if (r.opcode == op(C, "destroy")) {
        if (r.data == .door) r.data.door.destroy(c.gpa());
        return;
    }
    // After "commit" it stands for nothing any more.
    const d = if (r.data == .door) r.data.door else return c.conn.fail(r.id, C.Error.already_used, "it was committed already", .{});
    const twice = switch (r.opcode) {
        op(C, "set_sandbox_engine") => set(&d.said.engine),
        op(C, "set_app_id") => set(&d.said.app),
        op(C, "set_instance_id") => set(&d.said.instance),
        op(C, "commit") => {
            if (!d.said.engine) return c.conn.fail(r.id, C.Error.invalid_metadata, "it doesn't say what kind of sandbox it is", .{});
            const doors = &c.server.doors;
            if (doors.all.items.len == most) return c.conn.outOfMemory();
            try doors.all.append(c.gpa(), d.*);
            c.gpa().destroy(d);
            c.conn.setData(r.id, .none);
            return;
        },
        else => return,
    };
    if (twice) c.conn.fail(r.id, C.Error.already_set, "that was said before", .{});
}

/// True: it was already.
fn set(flag: *bool) bool {
    defer flag.* = true;
    return flag.*;
}

fn listens(fd: sys.fd_t) bool {
    return option(fd, linux.SO.ACCEPTCONN) == 1 and option(fd, linux.SO.DOMAIN) == linux.AF.UNIX;
}
fn option(fd: sys.fd_t, which: u32) ?u32 {
    var value: u32 = 0;
    var len: u32 = @sizeOf(u32);
    _ = sys.check(linux.getsockopt(fd, linux.SOL.SOCKET, which, @ptrCast(&value), &len)) catch return null;
    return value;
}
