//! Logs somebody in, through greetd: it asks PAM, and once our login screen has ended it starts their desktop. What it
//! is asked goes over a socket, each message its length and then JSON (greetd-ipc(7)).
//!
//! One try, then the program ends. Only `right` means yes: the password was right, and the desktop is about to start.

const std = @import("std");
const zui = @import("zui");
const password = @import("password");
const sys = zui.os.sys;
const linux = std.os.linux;
pub const Answer = password.Answer;
pub const Said = password.Said;

/// What greetd says at once is shorter than this.
const longest_reply = 16 << 10;
/// PAM says as much as it likes. One that goes on longer never ends.
const most_messages = 64;

pub const Try = struct {
    /// Who, as they are called when logging in.
    user: []const u8,
    /// What is started then, as a shell reads it, and what it finds in its environment ("NAME=value").
    command: []const u8,
    environ: []const []const u8 = &.{},
};

const Request = union(enum) {
    create_session: struct { username: []const u8 },
    post_auth_message_response: struct { response: ?[]const u8 = null },
    start_session: struct { cmd: []const []const u8, env: []const []const u8 },
    cancel_session: struct {},
};
const Reply = struct {
    type: enum { success, @"error", auth_message },
    error_type: enum { auth_error, @"error" } = .@"error",
    description: []const u8 = "",
    auth_message_type: enum { visible, secret, info, @"error" } = .info,
    auth_message: []const u8 = "",
};

/// `socket`: where greetd listens. It says so in GREETD_SOCK.
pub fn login(socket: []const u8, what: *const Try, typed: []const u8, said: *Said) Answer {
    var line = Line.open(socket) catch return .broken;
    defer line.close();
    return line.login(what, typed, said) catch .broken;
}

const Line = struct {
    fd: sys.fd_t,
    /// What was read last. The words of a reply lie in here.
    in: [longest_reply]u8 = undefined,
    room: [longest_reply]u8 = undefined,

    fn open(socket: []const u8) !Line {
        const address = try sys.unixAddress(socket);
        const fd: sys.fd_t = @intCast(try sys.check(linux.socket(linux.AF.UNIX, linux.SOCK.STREAM | linux.SOCK.CLOEXEC, 0)));
        errdefer sys.close(fd);
        _ = try sys.check(linux.connect(fd, &address, @sizeOf(linux.sockaddr.un)));
        return .{ .fd = fd };
    }
    fn close(l: *Line) void {
        sys.close(l.fd);
    }

    fn login(l: *Line, what: *const Try, typed: []const u8, said: *Said) !Answer {
        // One of us may have been stopped half way, and what it began would be in the way.
        _ = try l.ask(.{ .cancel_session = .{} });
        const answer = try l.prove(what, typed, said);
        if (answer != .right) {
            _ = try l.ask(.{ .cancel_session = .{} });
            return answer;
        }
        const began = try l.ask(.{ .start_session = .{ .cmd = &.{what.command}, .env = what.environ } });
        if (began.type == .success) return .right;
        said.add(began.description);
        return .broken;
    }

    fn prove(l: *Line, what: *const Try, typed: []const u8, said: *Said) !Answer {
        var given = false;
        var r = try l.ask(.{ .create_session = .{ .username = what.user } });
        for (0..most_messages) |_| {
            switch (r.type) {
                .success => return .right,
                .@"error" => {
                    if (r.error_type != .auth_error) {
                        said.add(r.description);
                        return .broken;
                    }
                    return if (password.isLocked(said.text())) .locked else .wrong;
                },
                .auth_message => {},
            }
            r = switch (r.auth_message_type) {
                .secret => blk: {
                    // The one thing we know is the password, and it answers one question.
                    if (given) return .more;
                    given = true;
                    break :blk try l.ask(.{ .post_auth_message_response = .{ .response = typed } });
                },
                .visible => return .more,
                .info, .@"error" => blk: {
                    said.add(r.auth_message);
                    break :blk try l.ask(.{ .post_auth_message_response = .{} });
                },
            };
        }
        return .broken;
    }

    fn ask(l: *Line, request: Request) !Reply {
        try l.say(request);
        return l.hear();
    }
    fn say(l: *Line, request: Request) !void {
        // Each byte of a password can become six. Nothing of it stays behind.
        var buf: [4 + 8 * 1024]u8 = undefined;
        defer std.crypto.secureZero(u8, &buf);
        var w: std.Io.Writer = .fixed(buf[4..]);
        var json: std.json.Stringify = .{ .writer = &w };
        try json.beginObject();
        try json.objectField("type");
        try json.write(@tagName(request));
        switch (request) {
            inline else => |r| inline for (@typeInfo(@TypeOf(r)).@"struct".field_names) |name| {
                const v = @field(r, name);
                if (@TypeOf(v) != ?[]const u8 or v != null) {
                    try json.objectField(name);
                    try words(&json, v);
                }
            },
        }
        try json.endObject();
        std.mem.writeInt(u32, buf[0..4], @intCast(w.end), .native);
        try sys.writeAll(l.fd, buf[0 .. 4 + w.end]);
    }
    /// What isn't text would become a list of numbers.
    fn words(json: *std.json.Stringify, v: anytype) !void {
        switch (@TypeOf(v)) {
            []const u8 => {
                if (!std.unicode.utf8ValidateSlice(v)) return error.NotText;
                try json.write(v);
            },
            ?[]const u8 => try words(json, v.?),
            []const []const u8 => {
                try json.beginArray();
                for (v) |one| try words(json, one);
                try json.endArray();
            },
            else => comptime unreachable,
        }
    }

    fn hear(l: *Line) !Reply {
        var head: [4]u8 = undefined;
        try l.fill(&head);
        const len = std.mem.readInt(u32, &head, .native);
        if (len > l.in.len) return error.TooLong;
        try l.fill(l.in[0..len]);
        var room: std.heap.FixedBufferAllocator = .init(&l.room);
        return std.json.parseFromSliceLeaky(Reply, room.allocator(), l.in[0..len], .{ .ignore_unknown_fields = true });
    }
    fn fill(l: *Line, buf: []u8) !void {
        var n: usize = 0;
        while (n < buf.len) {
            const got = sys.read(l.fd, buf[n..]) catch |e| if (e == error.Interrupted) continue else return e;
            if (got == 0) return error.Ended;
            n += got;
        }
    }
};

test {
    _ = @import("tests.zig");
}
