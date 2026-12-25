//! Whether this computer can sleep at all. Some can't: most virtual machines, some boards, and where whoever runs it turned
//! it off. The login service knows, and is asked as every desktop does. Where it can't, nobody is offered it.

const std = @import("std");
const zui = @import("zui");
const Job = @import("job.zig").Job;
const sys = zui.os.sys;

const question = [_][*:0]const u8{ "busctl", "--system", "--timeout=5", "call", "org.freedesktop.login1", "/org/freedesktop/login1", "org.freedesktop.login1.Manager", "CanSuspend" };

pub const Sleeps = struct {
    /// Until there is an answer it can: nearly all do.
    can: bool = true,
    asked: bool = false,
    job: Job = .{},

    pub fn deinit(q: *Sleeps, gpa: std.mem.Allocator) void {
        q.job.deinit(gpa);
    }

    /// Asks again: it can be another answer than the last time.
    pub fn ask(q: *Sleeps, env: sys.Environ, live: bool) void {
        q.asked = true;
        if (live and !q.job.runs() and !q.job.start(env, &question, "")) q.can = false;
    }
    /// True: it is another now.
    pub fn step(q: *Sleeps, gpa: std.mem.Allocator, env: sys.Environ, live: bool) bool {
        if (!q.asked) q.ask(env, live);
        const good = q.job.step(gpa) orelse return false;
        const now = good and told(q.job.said.items);
        defer q.can = now;
        return now != q.can;
    }
};

/// `s "yes"`. "challenge": with a password. "inhibited": it can, but something that runs keeps it from it for now, and that is
/// said when somebody tries. "na": the computer can't, "no": this person may not.
fn told(said: []const u8) bool {
    const word = std.mem.trim(u8, said, " \r\n");
    for ([_][]const u8{ "yes", "challenge", "inhibited" }) |w| {
        if (word.len == w.len + 4 and std.mem.startsWith(u8, word, "s \"") and std.mem.eql(u8, word[3..][0..w.len], w)) return true;
    }
    return false;
}

const t = std.testing;

test "what the login service says of sleep" {
    for ([_][]const u8{ "s \"yes\"\n", "s \"challenge\"\n", "s \"inhibited\"\n" }) |w| try t.expect(told(w));
    for ([_][]const u8{ "s \"na\"\n", "s \"no\"\n", "", "s", "s \"\"", "Call failed: yes", "b true" }) |w| try t.expect(!told(w));
    // In the tests nobody is asked, and without the program that asks there is nothing that could put it to sleep.
    var q: Sleeps = .{};
    defer q.deinit(t.allocator);
    try t.expect(!q.step(t.allocator, .{ .block = &.{null} }, false) and q.can);
    q.ask(.{ .block = &.{null} }, true);
    try t.expect(!q.can);
}
