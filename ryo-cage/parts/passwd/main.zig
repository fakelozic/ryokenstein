//! ryo-passwd: changes the password of the person who runs it.
//!
//! Two come in over standard input, each ending with a zero: the one there is now, and the new one. The answer goes to
//! standard output: one word (`passwd.Answer`), a new line, and what `passwd` said. Only "right" with the exit code 0
//! means that it is changed.

const std = @import("std");
const zui = @import("zui");
const passwd = @import("passwd");
const sys = zui.os.sys;
const linux = std.os.linux;

pub const std_options: std.Options = .{ .enable_segfault_handler = false, .allow_stack_tracing = false };

pub fn main(init: std.process.Init.Minimal) u8 {
    // Nobody looks into us, and nothing of us is written to the disk if we crash.
    _ = linux.prctl(@backingInt(linux.PR.SET_DUMPABLE), 0, 0, 0, 0);
    _ = linux.setrlimit(.CORE, &.{ .cur = 0, .max = 0 });
    var buf: [2 * (passwd.longest + 1)]u8 = undefined;
    _ = linux.mlock(&buf, buf.len);
    defer std.crypto.secureZero(u8, &buf);
    var said: passwd.Said = .{};
    const answer = if (read(&buf)) |two| passwd.change("/usr/bin/passwd", .of(init.environ), two[0], two[1], &said) else .broken;
    var out: [1100]u8 = undefined;
    sys.writeAll(1, std.fmt.bufPrint(&out, "{t}\n{s}", .{ answer, said.text() }) catch return 2) catch return 2;
    return if (answer == .right) 0 else 1;
}

/// Both, or nothing: exactly two zeros, the second one last.
fn read(buf: []u8) ?[2][]const u8 {
    var len: usize = 0;
    while (len < buf.len) {
        const n = sys.read(0, buf[len..]) catch return null;
        if (n == 0) break;
        len += n;
    }
    const all = buf[0..len];
    const first = std.mem.findScalar(u8, all, 0) orelse return null;
    const second = std.mem.findScalarPos(u8, all, first + 1, 0) orelse return null;
    if (second != all.len - 1 or first > passwd.longest or second - first - 1 > passwd.longest) return null;
    return .{ all[0..first], all[first + 1 .. second] };
}
