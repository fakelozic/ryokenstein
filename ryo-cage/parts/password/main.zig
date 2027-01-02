//! ryo-password: whether the password of the person who runs it is right.
//!
//! The password comes in over standard input and ends with a zero. The answer goes to standard output: one word
//! (`password.Answer`), a new line, and PAM's own words. Only "right" together with the exit code 0 means yes.

const std = @import("std");
const zui = @import("zui");
const password = @import("password");
const linux = std.os.linux;

const Entry = extern struct { name: ?[*:0]const u8 };
extern "c" fn getpwuid(uid: linux.uid_t) ?*const Entry;

pub const std_options: std.Options = .{ .enable_segfault_handler = false, .allow_stack_tracing = false };

pub fn main() u8 {
    // Nobody looks into us, and nothing of us is written to the disk if we crash.
    _ = linux.prctl(@backingInt(linux.PR.SET_DUMPABLE), 0, 0, 0, 0);
    const none: linux.rlimit = .{ .cur = 0, .max = 0 };
    _ = linux.setrlimit(.CORE, &none);
    var buf: [password.longest + 1]u8 = undefined;
    _ = linux.mlock(&buf, buf.len);
    defer std.crypto.secureZero(u8, &buf);
    var said: password.Said = .{};
    const answer = ask(&buf, &said);
    password.write(1, answer, said.text()) catch return 2;
    return if (answer == .right) 0 else 1;
}

fn ask(buf: *[password.longest + 1]u8, said: *password.Said) password.Answer {
    // Always of who we are, whatever we are told.
    const user = (getpwuid(linux.getuid()) orelse return .broken).name orelse return .broken;
    const text = password.read(0, buf) orelse return .broken;
    return password.check(.{}, user, text, said);
}
