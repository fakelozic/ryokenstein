//! Apps in a sandbox: what they are offered, and how long they can come in.

const std = @import("std");
const zui = @import("zui");
const p = zui.wl.protocol;
const wl = zui.wl;
const more = @import("more");
const sys = zui.os.sys;
const linux = std.os.linux;
const testing = std.testing;
const t = @import("tests.zig");
const Desk = t.Desk;
const App = t.App;
const Files = @import("objects.zig").Files;
const Pool = @import("objects.zig").Pool;
const M = more.wp_security_context_manager_v1;
const C = more.wp_security_context_v1;

/// A socket that listens, at a name the kernel made up.
pub fn listener() !sys.fd_t {
    const fd: sys.fd_t = @intCast(try sys.check(linux.socket(linux.AF.UNIX, linux.SOCK.STREAM | linux.SOCK.CLOEXEC, 0)));
    errdefer sys.close(fd);
    const family: u16 = linux.AF.UNIX;
    _ = try sys.check(linux.bind(fd, @ptrCast(&family), 2));
    _ = try sys.check(linux.listen(fd, 8));
    return fd;
}
fn knock(at: sys.fd_t) !sys.fd_t {
    var addr: linux.sockaddr.un = undefined;
    var len: u32 = @sizeOf(linux.sockaddr.un);
    _ = try sys.check(linux.getsockname(at, @ptrCast(&addr), &len));
    const fd: sys.fd_t = @intCast(try sys.check(linux.socket(linux.AF.UNIX, linux.SOCK.STREAM | linux.SOCK.CLOEXEC, 0)));
    errdefer sys.close(fd);
    _ = try sys.check(linux.connect(fd, @ptrCast(&addr), len));
    return fd;
}
fn dup(fd: sys.fd_t) !wl.Fd {
    return @fromBackingInt(@as(sys.fd_t, @intCast(try sys.check(linux.fcntl(fd, linux.F.DUPFD_CLOEXEC, 3)))));
}

/// As `main` does it: look who is there, and let them in.
fn look(d: *Desk) !void {
    var fds: std.ArrayList(linux.pollfd) = .empty;
    defer fds.deinit(testing.allocator);
    try d.server.doors.polls(testing.allocator, &d.server.pause, sys.monoNs(), &fds);
    try sys.poll(fds.items, 0);
    d.server.doors.work(&d.server, fds.items);
}
/// What somebody new hears of: whether the three that are kept from sandboxes are among it, and how much else.
fn hears(d: *Desk, fd: sys.fd_t) !struct { kept: usize, others: usize } {
    var conn: wl.Conn = try .fromFd(fd, .client);
    defer conn.deinit();
    _ = try p.wl_display.get_registry(&conn, 1);
    try conn.flush();
    d.turn();
    var kept: usize = 0;
    var others: usize = 0;
    while (try conn.next()) |m| if (try m.as(p.wl_registry)) |e| {
        if (e != .global) continue;
        const secret = for ([_][]const u8{ "wp_security_context_manager_v1", "zwlr_layer_shell_v1", "ext_session_lock_manager_v1" }) |name| {
            if (std.mem.eql(u8, name, e.global.interface)) break true;
        } else false;
        if (secret) kept += 1 else others += 1;
    };
    return .{ .kept = kept, .others = others };
}

test "an app in a sandbox gets all it needs, but nothing over the whole desktop" {
    var d: Desk = try .init(testing.allocator, 100, 80, 120);
    defer d.deinit();
    const at = try listener();
    defer sys.close(at);
    var end: [2]sys.fd_t = undefined;
    _ = try sys.check(linux.pipe2(&end, .{ .CLOEXEC = true }));
    var there = true;
    defer if (there) sys.close(end[1]);
    {
        defer sys.close(end[0]);
        var flatpak: App = try .init(&d);
        defer flatpak.deinit();
        const it = try M.create_listener(&flatpak.conn, try flatpak.bind(M, 1), try dup(at), try dup(end[0]));
        try C.set_sandbox_engine(&flatpak.conn, it, "org.flatpak");
        try C.set_app_id(&flatpak.conn, it, "org.example.App");
        try C.set_instance_id(&flatpak.conn, it, "1");
        try flatpak.sync(&d);
        // It isn't open before all is said.
        try testing.expectEqual(0, d.server.doors.all.items.len);
        try C.commit(&flatpak.conn, it);
        try C.destroy(&flatpak.conn, it);
        try flatpak.sync(&d);
        try testing.expectEqualStrings("", t.reason_buf[0..t.reason_len]);
        try testing.expectEqual(1, d.server.doors.all.items.len);
        // Nobody knocked.
        try look(&d);
        try testing.expectEqual(1, d.server.clients.items.len);
    }
    // Flatpak itself goes at once, and the door stays.
    d.turn();
    try testing.expectEqual(0, d.server.clients.items.len);
    const first = try knock(at);
    const second = try knock(at);
    defer sys.close(second);
    try look(&d);
    try testing.expectEqual(2, d.server.clients.items.len);
    for (d.server.clients.items) |c| try testing.expect(c.boxed);
    const inside = try hears(&d, first);
    // Somebody who came by the front door.
    const pair = try sys.socketPair();
    _ = try d.server.connect(pair[1]);
    const outside = try hears(&d, pair[0]);
    try testing.expectEqual(0, inside.kept);
    try testing.expectEqual(3, outside.kept);
    try testing.expectEqual(outside.others, inside.others);
    try testing.expect(inside.others > 20);

    // Knowing its number doesn't help: that ends the app.
    d.turn();
    var a: App = try .init(&d);
    defer a.deinit();
    a.client.boxed = true;
    _ = try a.bind(p.zwlr_layer_shell_v1, 3);
    try a.sync(&d);
    try testing.expect(std.mem.find(u8, t.reason_buf[0..t.reason_len], "no global") != null);

    // The sandbox ends: nobody comes in any more, and whoever is in may stay.
    there = false;
    sys.close(end[1]);
    const before = d.server.clients.items.len;
    try look(&d);
    try testing.expectEqual(0, d.server.doors.all.items.len);
    try testing.expectEqual(before, d.server.clients.items.len);
}

test "a door that was left open closes with us, and a wrong one is no door" {
    const Wrong = enum { file, plain, twice, late, nameless };
    for (std.enums.values(Wrong)) |wrong| {
        var d: Desk = try .init(testing.allocator, 100, 80, 120);
        defer d.deinit();
        var a: App = try .init(&d);
        defer a.deinit();
        const at = switch (wrong) {
            .file => try sys.sharedMemory("no socket", 4096),
            .plain => plain: {
                const pair = try sys.socketPair();
                sys.close(pair[1]);
                break :plain pair[0];
            },
            else => try listener(),
        };
        defer sys.close(at);
        const end = try sys.socketPair();
        defer for (end) |fd| sys.close(fd);
        const it = try M.create_listener(&a.conn, try a.bind(M, 1), try dup(at), try dup(end[0]));
        if (wrong != .nameless) try C.set_sandbox_engine(&a.conn, it, "org.flatpak");
        if (wrong == .twice) try C.set_sandbox_engine(&a.conn, it, "org.flatpak");
        try C.commit(&a.conn, it);
        if (wrong == .late) try C.set_app_id(&a.conn, it, "org.example.App");
        try a.sync(&d);
        try testing.expect(t.reason_len > 0);
        try testing.expectEqual(0, d.server.clients.items.len);
        // One that was committed is a door, whatever came after.
        try testing.expectEqual(@intFromBool(wrong == .late), d.server.doors.all.items.len);
    }
}

test "one app can't use up the files that all of them need" {
    var d: Desk = try .init(testing.allocator, 100, 80, 120);
    defer d.deinit();
    var a: App = try .init(&d);
    defer a.deinit();
    const files = a.client.files;
    const fd = try sys.sharedMemory("x", 4096);
    defer sys.close(fd);
    const before = files.open;
    for (0..40) |_| _ = try p.wl_shm.create_pool(&a.conn, a.shm, try dup(fd), 4096);
    try a.sync(&d);
    try testing.expectEqual(before + 40, files.open);
    // So many, without opening them.
    files.open = Files.most;
    _ = try p.wl_shm.create_pool(&a.conn, a.shm, try dup(fd), 4096);
    a.sync(&d) catch {};
    try testing.expectEqualStrings("out of memory", t.reason_buf[0..t.reason_len]);
    // The made-up ones are closed again.
    files.give(Files.most - before - 40);
}

test "files of an app are counted until the last of them is closed, also after its end" {
    const gpa = testing.allocator;
    const files = try Files.create(gpa);
    const pool = try gpa.create(Pool);
    try testing.expect(files.take());
    pool.* = .{ .gpa = gpa, .fd = try sys.sharedMemory("x", 4096), .size = 4096, .files = files };
    files.leave();
    // Frees both; the allocator of the tests would tell.
    pool.unref();
}

test "without room for one more file nobody is let in, and nothing runs in circles; later they come in" {
    var d: Desk = try .init(testing.allocator, 100, 80, 120);
    defer d.deinit();
    const at = try listener();
    const end = try sys.socketPair();
    defer sys.close(end[1]);
    try d.server.doors.all.append(testing.allocator, .{ .fd = at, .end = end[0] });
    try sys.setNonblocking(at, true);
    const fd = try knock(at);

    var usual: linux.rlimit = undefined;
    _ = try sys.check(linux.getrlimit(.NOFILE, &usual));
    {
        const next = @backingInt(try dup(at));
        sys.close(next);
        const tight: linux.rlimit = .{ .cur = @intCast(next), .max = usual.max };
        _ = try sys.check(linux.setrlimit(.NOFILE, &tight));
        defer _ = linux.setrlimit(.NOFILE, &usual);
        try look(&d);
    }
    try testing.expectEqual(0, d.server.clients.items.len);
    const until = d.server.pause.until;
    try testing.expect(d.server.pause.on(until - 1) and !d.server.pause.on(until));
    // Nothing to wait for while it lasts.
    var fds: std.ArrayList(linux.pollfd) = .empty;
    defer fds.deinit(testing.allocator);
    try d.server.doors.polls(testing.allocator, &d.server.pause, until - 1, &fds);
    try testing.expectEqual(0, try sys.check(linux.poll(fds.items.ptr, fds.items.len, 0)));
    d.server.pause.until = 0;
    try look(&d);
    try testing.expectEqual(1, d.server.clients.items.len);
    try testing.expect(!d.server.pause.told);
    const it = try hears(&d, fd);
    try testing.expect(it.kept == 0 and it.others > 20);
}
