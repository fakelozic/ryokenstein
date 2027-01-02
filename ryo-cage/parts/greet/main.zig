//! ryo-greet USER COMMAND [NAME=value…]: logs USER in through greetd, and has it start COMMAND afterwards.
//!
//! The password comes in over standard input and ends with a zero. The answer goes to standard output, in the same words
//! as `ryo-password`: only "right" together with the exit code 0 means yes.

const std = @import("std");
const zui = @import("zui");
const password = @import("password");
const greet = @import("greet");
const sys = zui.os.sys;
const linux = std.os.linux;

pub const std_options: std.Options = .{ .enable_segfault_handler = false, .allow_stack_tracing = false };

pub fn main(init: std.process.Init.Minimal) u8 {
    // Nobody looks into us, and nothing of us is written to the disk if we crash.
    _ = linux.prctl(@backingInt(linux.PR.SET_DUMPABLE), 0, 0, 0, 0);
    _ = linux.setrlimit(.CORE, &.{ .cur = 0, .max = 0 });
    var buf: [password.longest + 1]u8 = undefined;
    _ = linux.mlock(&buf, buf.len);
    defer std.crypto.secureZero(u8, &buf);
    var said: greet.Said = .{};
    const answer = ask(init, &buf, &said);
    password.write(1, answer, said.text()) catch return 2;
    return if (answer == .right) 0 else 1;
}

fn ask(init: std.process.Init.Minimal, buf: *[password.longest + 1]u8, said: *greet.Said) greet.Answer {
    var words: [32][]const u8 = undefined;
    var n: usize = 0;
    var args = init.args.iterate();
    _ = args.next();
    while (args.next()) |word| {
        if (n == words.len) return .broken;
        words[n] = word;
        n += 1;
    }
    if (n < 2) return .broken;
    const typed = password.read(0, buf) orelse return .broken;
    const socket = sys.Environ.of(init.environ).get("GREETD_SOCK") orelse return .broken;
    return greet.login(socket, &.{ .user = words[0], .command = words[1], .environ = words[2..n] }, typed, said);
}
