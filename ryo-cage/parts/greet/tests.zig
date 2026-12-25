//! With a pretend greetd: it answers from a list, and writes down what it was asked.

const std = @import("std");
const zui = @import("zui");
const greet = @import("greet.zig");
const testing = std.testing;
const sys = zui.os.sys;
const linux = std.os.linux;
const Answer = greet.Answer;

const Pretend = struct {
    dir: testing.TmpDir,
    path_buf: [600]u8 = undefined,
    path: []const u8 = "",
    fd: sys.fd_t = -1,
    /// After the first "cancel_session", which is always a success.
    replies: []const []const u8,
    heard: std.ArrayList(u8) = .empty,
    /// A reply comes in pieces of this size.
    piece: usize = 1 << 20,

    fn listen(p: *Pretend) !void {
        var link: [64]u8 = undefined;
        const n = try sys.check(linux.readlink(try std.fmt.bufPrintSentinel(&link, "/proc/self/fd/{d}", .{p.dir.dir.handle}, 0), &p.path_buf, 500));
        @memcpy(p.path_buf[n..][0..2], "/g");
        p.path = p.path_buf[0 .. n + 2];
        const address = try sys.unixAddress(p.path);
        p.fd = @intCast(try sys.check(linux.socket(linux.AF.UNIX, linux.SOCK.STREAM | linux.SOCK.CLOEXEC, 0)));
        _ = try sys.check(linux.bind(p.fd, @ptrCast(&address), @sizeOf(linux.sockaddr.un)));
        _ = try sys.check(linux.listen(p.fd, 1));
    }
    fn close(p: *Pretend) void {
        sys.close(p.fd);
        p.heard.deinit(testing.allocator);
        p.dir.cleanup();
    }
    fn serve(p: *Pretend) void {
        const c: sys.fd_t = @intCast(sys.check(linux.accept4(p.fd, null, null, linux.SOCK.CLOEXEC)) catch return);
        defer sys.close(c);
        p.answers(c) catch {};
    }
    fn answers(p: *Pretend, c: sys.fd_t) !void {
        for (0..p.replies.len + 1) |i| {
            var head: [4]u8 = undefined;
            try fill(c, &head);
            var buf: [9000]u8 = undefined;
            const body = buf[0..std.mem.readInt(u32, &head, .native)];
            try fill(c, body);
            try p.heard.appendSlice(testing.allocator, body);
            try p.heard.append(testing.allocator, '\n');
            const reply = if (i == 0) ok else p.replies[i - 1];
            // Nothing: it hangs up.
            if (reply.len == 0) return;
            std.mem.writeInt(u32, &head, @intCast(reply.len), .native);
            try sys.writeAll(c, &head);
            var rest = reply;
            while (rest.len > 0) {
                const some = @min(rest.len, p.piece);
                try sys.writeAll(c, rest[0..some]);
                rest = rest[some..];
            }
        }
    }
    fn fill(c: sys.fd_t, buf: []u8) !void {
        var n: usize = 0;
        while (n < buf.len) {
            const got = try sys.read(c, buf[n..]);
            if (got == 0) return error.Ended;
            n += got;
        }
    }
};

const ok = "{\"type\":\"success\"}";
const asks = "{\"type\":\"auth_message\",\"auth_message_type\":\"secret\",\"auth_message\":\"Password: \"}";
const no = "{\"type\":\"error\",\"error_type\":\"auth_error\",\"description\":\"pam_authenticate: AUTH_ERR\"}";
const cancel = "{\"type\":\"cancel_session\"}\n";
const create = "{\"type\":\"create_session\",\"username\":\"ann\"}\n";
const start = "{\"type\":\"start_session\",\"cmd\":[\"/usr/lib/ryo/session\"],\"env\":[\"XDG_SESSION_TYPE=wayland\"]}\n";

fn expect(want: Answer, words: []const u8, typed: []const u8, replies: []const []const u8, heard: ?[]const u8) !void {
    for ([_]usize{ 1 << 20, 1 }) |piece| {
        var p: Pretend = .{ .dir = testing.tmpDir(.{}), .replies = replies, .piece = piece };
        try p.listen();
        defer p.close();
        const thread = try std.Thread.spawn(.{}, Pretend.serve, .{&p});
        var said: greet.Said = .{};
        const got = greet.login(p.path, &.{ .user = "ann", .command = "/usr/lib/ryo/session", .environ = &.{"XDG_SESSION_TYPE=wayland"} }, typed, &said);
        thread.join();
        errdefer std.debug.print("asked:\n{s}", .{p.heard.items});
        try testing.expectEqual(want, got);
        try testing.expectEqualStrings(words, said.text());
        if (heard) |h| try testing.expectEqualStrings(h, p.heard.items);
    }
}
fn gives(comptime response: []const u8) []const u8 {
    return "{\"type\":\"post_auth_message_response\"" ++ response ++ "}\n";
}

test "right: only then something is started" {
    try expect(.right, "", "gr\xc3\xbcn \"1\\\n", &.{ asks, ok, ok }, cancel ++ create ++ comptime gives(",\"response\":\"gr\xc3\xbcn \\\"1\\\\\\n\"") ++ start);
    // One without a password isn't asked.
    try expect(.right, "", "x", &.{ ok, ok }, cancel ++ create ++ start);
    // PAM has something to say in between.
    try expect(.right, "Welcome.", "x", &.{ "{\"type\":\"auth_message\",\"auth_message_type\":\"info\",\"auth_message\":\"Welcome.\"}", asks, ok, ok }, cancel ++ create ++ comptime (gives("") ++ gives(",\"response\":\"x\"")) ++ start);
}

test "anything else starts nothing, and leaves nothing half way" {
    const response = comptime gives(",\"response\":\"x\"");
    try expect(.wrong, "", "x", &.{ asks, no, ok }, cancel ++ create ++ response ++ cancel);
    const locked = "{\"type\":\"auth_message\",\"auth_message_type\":\"error\",\"auth_message\":\"The account is locked due to 3 failed logins.\"}";
    try expect(.locked, "The account is locked due to 3 failed logins.", "x", &.{ asks, locked, no, ok }, cancel ++ create ++ response ++ comptime gives("") ++ cancel);
    // A number from a phone, a second password.
    try expect(.more, "", "x", &.{ "{\"type\":\"auth_message\",\"auth_message_type\":\"visible\",\"auth_message\":\"Code: \"}", ok }, cancel ++ create ++ cancel);
    try expect(.more, "", "x", &.{ asks, asks, ok }, cancel ++ create ++ response ++ cancel);
    try expect(.broken, "no such user", "x", &.{ "{\"type\":\"error\",\"error_type\":\"error\",\"description\":\"no such user\"}", ok }, cancel ++ create ++ cancel);
    // The password was right, and then it can't start anything.
    try expect(.broken, "no room", "x", &.{ asks, ok, "{\"type\":\"error\",\"error_type\":\"error\",\"description\":\"no room\"}" }, cancel ++ create ++ response ++ start);
}

test "a greetd that talks nonsense, or none, never says yes" {
    for ([_][]const u8{ "", "{}", "[]", "yes", "{\"type\":\"right\"}", "{\"type\":\"succ", "\"success\"", "{\"type\":null}" }) |odd| {
        try expect(.broken, "", "x", &.{odd}, null);
        try expect(.broken, "", "x", &.{ asks, odd }, null);
        try expect(.broken, "", "x", &.{ asks, ok, odd }, null);
    }
    // It never comes to an end.
    const info: [100][]const u8 = @splat("{\"type\":\"auth_message\",\"auth_message_type\":\"info\",\"auth_message\":\"\",\"new\":[1,{}]}");
    try expect(.broken, "", "x", &info, null);
    var said: greet.Said = .{};
    try testing.expectEqual(Answer.broken, greet.login("/nowhere/at/all", &.{ .user = "a", .command = "b" }, "c", &said));
    try testing.expectEqual(Answer.broken, greet.login(&@as([300]u8, @splat('/')), &.{ .user = "a", .command = "b" }, "c", &said));
    // What isn't text isn't sent as something else.
    try expect(.broken, "", "\xff\xfe", &.{asks}, cancel ++ create);
}
