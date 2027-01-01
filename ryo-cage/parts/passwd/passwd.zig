//! Changes the password of whoever runs it, through `passwd`: the one program that may, on every Linux. It asks PAM, so
//! what is set up there (how long one must be, which are too easy) counts here too.
//!
//! Without a terminal it asks in words and reads lines: the one there is now, the new one, the new one again.

const std = @import("std");
const zui = @import("zui");
const password = @import("password");
const sys = zui.os.sys;
const spawn = zui.os.spawn;
const linux = std.os.linux;
pub const Said = password.Said;
pub const longest = password.longest;

pub const Answer = enum {
    /// It is changed.
    right,
    /// The one there is now isn't that.
    wrong,
    /// The new one isn't taken: too short, too easy, the same again. The words are in `said`.
    refused,
    broken,
};

/// `env` is asked for one thing, where the person's session keeps its sockets: behind one of them is the safe with what
/// apps keep secret. It opens with the login password, and PAM gives it the new one there.
pub fn change(program: [*:0]const u8, env: sys.Environ, now: []const u8, new: []const u8, said: *Said) Answer {
    // A line each: nothing in them may end one.
    for ([_][]const u8{ now, new }) |p| if (p.len == 0 or std.mem.findScalar(u8, p, '\n') != null) return .broken;
    var lines: [3 * (longest + 1)]u8 = undefined;
    defer std.crypto.secureZero(u8, &lines);
    const all = std.fmt.bufPrint(&lines, "{s}\n{s}\n{s}\n", .{ now, new, new }) catch return .broken;
    const pair = sys.socketPair() catch return .broken;
    defer sys.close(pair[0]);
    // In English, so that its words can be told apart, and nothing else of ours around it.
    const set = [_]spawn.Var{ .{ .name = "LC_ALL", .value = "C" }, .{ .name = "PATH", .value = "/usr/bin:/bin" }, .{ .name = session, .value = env.get(session) orelse "" } };
    const pid = blk: {
        defer sys.close(pair[1]);
        break :blk spawn.spawn(program, &.{"passwd"}, .{ .environ = .{ .block = &.{null} }, .set = if (env.get(session) != null) &set else set[0..2], .stdin = pair[1], .stdout = pair[1], .stderr = pair[1], .own_session = true }) catch return .broken;
    };
    sys.writeAll(pair[0], all) catch {};
    _ = linux.shutdown(pair[0], linux.SHUT.WR);
    var buf: [4096]u8 = undefined;
    var len: usize = 0;
    while (true) {
        var spare: [256]u8 = undefined;
        const n = sys.read(pair[0], if (len < buf.len) buf[len..] else &spare) catch break;
        if (n == 0) break;
        len = @min(buf.len, len + n);
    }
    const end = spawn.wait(pid) catch return .broken;
    if (end.success()) return .right;
    return because(buf[0..len], said);
}

const session = "XDG_RUNTIME_DIR";

/// What it says when it doesn't: `passwd` itself, and PAM's modules for it.
fn because(text: []const u8, said: *Said) Answer {
    // Whichever of its lines says it; the questions stand before some of them.
    for (refusals) |words| if (std.mem.find(u8, text, words)) |at| {
        const rest = text[at..];
        said.add(rest[0 .. std.mem.findScalar(u8, rest, '\n') orelse rest.len]);
        return .refused;
    };
    said.add(text);
    // The one there is now is asked for first. If it never came to a new one, that was wrong.
    const failed = std.mem.find(u8, text, "Authentication failure") != null or std.mem.find(u8, text, "manipulation error") != null;
    return if (failed and std.mem.find(u8, text, "New password") == null) .wrong else .broken;
}
const refusals = [_][]const u8{ "BAD PASSWORD", "You must choose a", "Password has been already used", "Password unchanged", "The password has not been changed", "Bad: new" };

const t = std.testing;

/// A pretend `passwd`: it asks and answers as the one of Arch does (shadow 4.20, seen on 2026-12-25), which takes even one
/// letter unless PAM is told more; the pretend one is stricter.
const pretend =
    \\#!/bin/bash
    \\[ "$LC_ALL" = C ] && [ -z "$HOME" ] && [ "$XDG_RUNTIME_DIR" = /run/user/7 ] || exit 9
    \\echo "Changing password for ann." >&2
    \\printf 'Current password: ' >&2; read -r now
    \\[ "$now" = "old one" ] || { echo >&2; echo 'passwd: Authentication failure' >&2; echo 'passwd: password unchanged' >&2; exit 10; }
    \\printf 'New password: ' >&2; read -r new
    \\[ "$new" = "$now" ] && { echo 'The password has not been changed.' >&2; echo 'New password: Password change has been aborted.' >&2; echo 'passwd: password unchanged' >&2; exit 10; }
    \\[ ${#new} -ge 6 ] || { echo 'You must choose a longer password.' >&2; echo 'passwd: Authentication token manipulation error' >&2; exit 10; }
    \\printf 'Retype new password: ' >&2; read -r again
    \\[ "$new" = "$again" ] || exit 11
    \\[ "$new" = 'a b"$x\' ] || { echo 'passwd: the disk is full' >&2; exit 1; }
    \\read -r more && exit 12
    \\echo 'passwd: password updated successfully' >&2
;

test "a new password, one that isn't taken, and a wrong one before it" {
    const Dir = zui.os.private_file.testing_dir;
    const dir = try Dir.make("ryo-passwd");
    defer Dir.removeTree(dir.slice()) catch {};
    const at = try sys.Path.join(&.{ dir.slice(), "passwd" });
    try zui.os.private_file.replace(at.slice(), pretend);
    _ = try sys.check(linux.chmod(at.z(), 0o700));
    const env: sys.Environ = .{ .block = &[_:null]?[*:0]const u8{ "HOME=/home/ann", "XDG_RUNTIME_DIR=/run/user/7" } };
    for ([_]struct { []const u8, []const u8, Answer, []const u8 }{
        .{ "old one", "a b\"$x\\", .right, "" },
        .{ "old", "a b\"$x\\", .wrong, "Authentication failure" },
        .{ "old one", "short", .refused, "You must choose a longer password." },
        .{ "old one", "old one", .refused, "The password has not been changed." },
        .{ "old one", "long enough", .broken, "the disk is full" },
        .{ "", "long enough", .broken, "" },
        .{ "old one", "two\nlines", .broken, "" },
    }) |c| {
        var said: Said = .{};
        try t.expectEqual(c[2], change(at.z(), env, c[0], c[1], &said));
        try t.expect(std.mem.find(u8, said.text(), c[3]) != null);
        // Nothing that was typed is ever said again.
        try t.expect(std.mem.find(u8, said.text(), "old one") == null);
    }
    var said: Said = .{};
    try t.expectEqual(.broken, change(at.z(), .{ .block = &.{null} }, "old one", "long enough", &said));
    try t.expectEqual(.broken, change("/nowhere/passwd", env, "a", "b", &said));
}
