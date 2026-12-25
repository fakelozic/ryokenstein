//! Whether a password is right, by PAM: the way every Linux system asks that, so what is set up there counts here too.
//!
//! One try, then the program ends. Only `right` means yes. Whatever goes wrong on the way is something else, so a fault
//! can't open anything.

const std = @import("std");
const zui = @import("zui");
const sys = zui.os.sys;
const linux = std.os.linux;

/// Longer ones PAM doesn't take either.
pub const longest = 511;

/// What came of it.
pub const Answer = enum {
    right,
    wrong,
    /// Too often wrong: it has to wait. What PAM says of it is in `said`.
    locked,
    /// PAM wants more than a password, such as a second one or a number from a phone.
    more,
    /// PAM couldn't even ask.
    broken,
};

/// PAM's own words, one line each, cut when they get long.
pub const Said = struct {
    buf: [1024]u8 = undefined,
    len: usize = 0,

    pub fn text(s: *const Said) []const u8 {
        return s.buf[0..s.len];
    }
    pub fn add(s: *Said, words: []const u8) void {
        const more = std.mem.trim(u8, words, " \t\r\n");
        if (more.len == 0) return;
        if (s.len > 0 and s.len < s.buf.len) {
            s.buf[s.len] = '\n';
            s.len += 1;
        }
        for (more) |c| {
            if (s.len == s.buf.len) return;
            // Lines are kept. Anything else that isn't a letter can't be shown.
            s.buf[s.len] = if (c == '\n' or c >= ' ' and c != 0x7f) c else ' ';
            s.len += 1;
        }
    }
};

pub const Where = struct {
    /// The file with this name says what PAM asks for.
    service: [*:0]const u8 = "ryo-lock",
    /// The folder with it. Null: /etc/pam.d and the like.
    folder: ?[*:0]const u8 = null,
};

/// Asks PAM once. This may take seconds: a wrong password is answered slowly on purpose.
pub fn check(where: Where, user: [*:0]const u8, password: [:0]const u8, said: *Said) Answer {
    var talk: Talk = .{ .password = password, .said = said };
    const conv: Conv = .{ .ask = Talk.ask, .data = &talk };
    var handle: ?*Handle = null;
    const began = if (where.folder) |folder| pam_start_confdir(where.service, user, &conv, folder, &handle) else pam_start(where.service, user, &conv, &handle);
    if (began != success) return .broken;
    const h = handle orelse return .broken;
    var last = pam_authenticate(h, disallow_null);
    // Tickets and keys that came with the login are renewed as well. If that fails, the password was right all the same.
    if (last == success) last = blk: {
        _ = pam_setcred(h, reinitialize);
        break :blk success;
    };
    _ = pam_end(h, last);
    return switch (last) {
        success => if (talk.broken) .broken else .right,
        // Some give out nothing but the words when it is too often.
        auth_err, user_unknown, cred_insufficient, perm_denied => if (talk.more) .more else if (isLocked(said.text())) .locked else .wrong,
        maxtries => .locked,
        else => if (talk.more) .more else .broken,
    };
}

pub fn isLocked(said: []const u8) bool {
    return std.mem.find(u8, said, "account is locked") != null;
}

const Talk = struct {
    password: [:0]const u8,
    said: *Said,
    given: bool = false,
    more: bool = false,
    broken: bool = false,

    fn ask(count: c_int, messages: [*]const *const Message, out: *?[*]Response, data: ?*anyopaque) callconv(.c) c_int {
        const t: *Talk = @ptrCast(@alignCast(data.?));
        if (count <= 0 or count > 32) return conv_err;
        const n: usize = @intCast(count);
        const answers: [*]Response = @ptrCast(@alignCast(calloc(n, @sizeOf(Response)) orelse return buf_err));
        for (messages[0..n], answers[0..n]) |m, *a| switch (m.style) {
            prompt_hidden, prompt_seen => {
                // The one thing we know is the password, and it answers one question.
                if (t.given or m.style == prompt_seen) {
                    t.more = true;
                    drop(answers[0..n]);
                    return conv_err;
                }
                t.given = true;
                a.text = strdup(t.password.ptr) orelse {
                    t.broken = true;
                    drop(answers[0..n]);
                    return buf_err;
                };
            },
            error_text, info_text => if (m.text) |words| t.said.add(std.mem.span(words)),
            else => {
                drop(answers[0..n]);
                return conv_err;
            },
        };
        out.* = answers;
        return success;
    }

    /// PAM gets nothing, so nothing is left behind.
    fn drop(answers: []Response) void {
        for (answers) |a| if (a.text) |x| {
            std.crypto.secureZero(u8, std.mem.span(x));
            free(x);
        };
        free(answers.ptr);
    }
};

// ── PAM ──────────────────────────────────────────────────────────────────────────────────────────
// Its numbers on Linux, from security/_pam_types.h. They never change: programs are built with them.

const Handle = opaque {};
const Message = extern struct { style: c_int, text: ?[*:0]const u8 };
const Response = extern struct { text: ?[*:0]u8, code: c_int };
const Conv = extern struct { ask: *const fn (c_int, [*]const *const Message, *?[*]Response, ?*anyopaque) callconv(.c) c_int, data: ?*anyopaque };

const success = 0;
const buf_err = 5;
const perm_denied = 6;
const auth_err = 7;
const cred_insufficient = 8;
const user_unknown = 10;
const maxtries = 11;
const conv_err = 19;

const prompt_hidden = 1;
const prompt_seen = 2;
const error_text = 3;
const info_text = 4;

const disallow_null = 0x1;
const reinitialize = 0x8;

extern "pam" fn pam_start(service: [*:0]const u8, user: [*:0]const u8, conv: *const Conv, out: *?*Handle) c_int;
extern "pam" fn pam_start_confdir(service: [*:0]const u8, user: [*:0]const u8, conv: *const Conv, folder: [*:0]const u8, out: *?*Handle) c_int;
extern "pam" fn pam_authenticate(h: *Handle, flags: c_int) c_int;
extern "pam" fn pam_setcred(h: *Handle, flags: c_int) c_int;
extern "pam" fn pam_end(h: *Handle, status: c_int) c_int;
extern "c" fn calloc(n: usize, size: usize) ?*anyopaque;
extern "c" fn free(p: ?*anyopaque) void;
extern "c" fn strdup(s: [*:0]const u8) ?[*:0]u8;

// ── the line to whoever asks ─────────────────────────────────────────────────────────────────────

/// Reads the password up to its end, a zero. Null: it is too long, or the line broke first.
pub fn read(from: sys.fd_t, buf: *[longest + 1]u8) ?[:0]const u8 {
    var len: usize = 0;
    while (len < buf.len) {
        const n = sys.read(from, buf[len..]) catch return null;
        if (n == 0) return null;
        if (std.mem.findScalar(u8, buf[len..][0..n], 0)) |at| {
            // Nothing may come after it: then it isn't what was typed.
            return if (len + at + 1 == len + n) buf[0 .. len + at :0] else null;
        }
        len += n;
    }
    return null;
}

/// One word, then PAM's own ones, to the end of the line.
pub fn write(to: sys.fd_t, answer: Answer, said: []const u8) !void {
    var buf: [1100]u8 = undefined;
    const text = try std.fmt.bufPrint(&buf, "{t}\n{s}", .{ answer, said });
    try sys.writeAll(to, text);
}

test {
    _ = @import("tests.zig");
}
