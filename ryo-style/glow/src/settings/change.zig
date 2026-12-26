//! Another password for whoever is logged in, in three steps: the one there is now, the new one, and that once more.
//! The first is tried at once (ryo-password), so nobody thinks of a new one for nothing. The last has it changed
//! (ryo-passwd), by the program every Linux has for that. None of them is ever shown or kept longer than this takes.

const std = @import("std");
const zui = @import("zui");
const app_mod = @import("../app.zig");
const fault = @import("../fault.zig");
const Job = @import("../job.zig").Job;
const Secret = @import("../admin.zig").Secret;
const sys = zui.os.sys;

pub const Change = struct {
    step: Step = .now,
    now: Secret = .{},
    new: Secret = .{},
    job: Job = .{},
    /// These try the one there is, and change it. Null: they aren't here.
    asker: ?sys.Path = null,
    changer: ?sys.Path = null,
    /// What is wrong, if it isn't the password there is now, and what then.
    wrong: []const u8 = "",
    then: []const u8 = "",

    pub const Step = enum { now, new, again };
    pub const Words = struct { title: []const u8, words: []const u8, yes: []const u8, hint: []const u8 };

    pub fn words(q: *const Change) Words {
        return switch (q.step) {
            .now => .{ .title = "Change your password", .words = "Enter your current password.", .yes = "Next", .hint = "Current password" },
            .new => .{ .title = "Choose a new password", .words = "", .yes = "Next", .hint = "New password" },
            .again => .{ .title = "Confirm your new password", .words = "", .yes = "Change password", .hint = "Repeat new password" },
        };
    }

    /// All of it is forgotten.
    pub fn end(q: *Change) void {
        q.job.stop();
        q.now.wipe();
        q.new.wipe();
        q.step = .now;
        q.wrong = "";
        q.then = "";
    }

    /// What was typed counts. `a`: the field it is in.
    pub fn enter(q: *Change, env: sys.Environ, a: *app_mod.Ask, time: u64) void {
        if (!a.can() or q.job.runs()) return;
        const typed = &a.secret;
        switch (q.step) {
            .now => {
                a.state = .trying;
                a.all = false;
                // It ends with a zero: the byte behind the last letter always is one.
                const at = &(q.asker orelse return a.failed(.{ .fault = .unchecked }, time));
                if (!q.job.start(env, &.{at.z()}, typed.buf[0 .. typed.len + 1])) a.failed(.{ .fault = .unchecked }, time);
            },
            .new => {
                if (same(typed, &q.now)) return q.back(a, time, "Same as your current password", "Choose a different password.");
                q.new = typed.*;
                q.go(.again, a);
            },
            .again => {
                if (!same(typed, &q.new)) return q.back(a, time, "The passwords don’t match", "Enter your new password again.");
                a.state = .trying;
                a.all = false;
                var both: [2 * 256]u8 = undefined;
                defer std.crypto.secureZero(u8, &both);
                const n = q.now.len + 1;
                @memcpy(both[0..n], q.now.buf[0..n]);
                @memcpy(both[n..][0 .. q.new.len + 1], q.new.buf[0 .. q.new.len + 1]);
                const at = &(q.changer orelse return q.back(a, time, broken, ""));
                if (!q.job.start(env, &.{at.z()}, both[0 .. n + q.new.len + 1])) q.back(a, time, broken, "");
            },
        }
    }
    const broken = "Couldn’t change the password";

    fn go(q: *Change, to: Step, a: *app_mod.Ask) void {
        q.step = to;
        q.wrong = "";
        q.then = "";
        a.secret.wipe();
        const moves = a.moves;
        a.* = .{ .what = .admin, .moves = moves };
    }
    /// To the new one again, with what was wrong.
    fn back(q: *Change, a: *app_mod.Ask, time: u64, wrong: []const u8, then: []const u8) void {
        q.new.wipe();
        q.go(.new, a);
        q.wrong = wrong;
        q.then = then;
        a.failed(.{ .fault = .broken, .why = then }, time);
    }

    /// True: it is changed.
    pub fn stepped(q: *Change, gpa: std.mem.Allocator, a: *app_mod.Ask, time: u64) enum { nothing, something, changed } {
        const good = q.job.step(gpa) orelse return .nothing;
        const said = q.job.said.items;
        const word = said[0 .. std.mem.findScalar(u8, said, '\n') orelse 0];
        const is = std.mem.eql;
        if (q.step == .now) {
            if (good and is(u8, word, "right")) {
                q.now = a.secret;
                q.go(.new, a);
                return .something;
            }
            var b: [80]u8 = undefined;
            a.failed(if (is(u8, word, "wrong"))
                .{ .fault = .password }
            else if (is(u8, word, "locked"))
                fault.locked(&b, said) orelse .{ .fault = .locked, .why = "Try again later." }
            else
                .{ .fault = .unchecked }, time);
            return .something;
        }
        if (good and is(u8, word, "right")) return .changed;
        if (!is(u8, word, "refused")) {
            q.back(a, time, broken, "");
        } else if (std.mem.find(u8, said, "longer") != null or std.mem.find(u8, said, "too short") != null or std.mem.find(u8, said, "shorter than") != null) {
            q.back(a, time, "Password too short", "Choose a longer password.");
        } else if (std.mem.find(u8, said, "already used") != null or std.mem.find(u8, said, "unchanged") != null or std.mem.find(u8, said, "not been changed") != null) {
            q.back(a, time, "Password used before", "Choose a different password.");
        } else q.back(a, time, "Password not accepted", "Choose a different password.");
        return .something;
    }

    fn same(a: *const Secret, b: *const Secret) bool {
        return a.len == b.len and std.mem.eql(u8, a.buf[0..a.len], b.buf[0..b.len]);
    }
};

const t = std.testing;

test "another password: the old one is tried first, and only the same one twice is taken" {
    const Dir = zui.os.private_file.testing_dir;
    const dir = try Dir.make("ryo-change");
    defer Dir.removeTree(dir.slice()) catch {};
    const env: sys.Environ = .{ .block = &[_:null]?[*:0]const u8{"PATH=/usr/bin:/bin"} };
    var q: Change = .{};
    defer q.job.deinit(t.allocator);
    const S = struct {
        fn put(at: sys.Path, name: []const u8, text: []const u8) !sys.Path {
            const file = try sys.Path.join(&.{ at.slice(), name });
            try zui.os.private_file.replace(file.slice(), text);
            _ = try sys.check(std.os.linux.chmod(file.z(), 0o700));
            return file;
        }
        fn say(c: *Change, a: *app_mod.Ask, e: sys.Environ, w: []const u8) !@typeInfo(@TypeOf(Change.stepped)).@"fn".return_type.? {
            a.add(w);
            c.enter(e, a, 0);
            for (0..5000) |_| {
                if (!c.job.runs()) return .nothing;
                const end = c.stepped(t.allocator, a, 0);
                if (end != .nothing) return end;
                sys.sleepNs(std.time.ns_per_ms);
            }
            return error.TooLong;
        }
    };
    q.asker = try S.put(dir, "ask", "#!/bin/sh\n[ \"$(tr -d '\\000')\" = old ] && { echo right; exit 0; }\necho wrong; exit 1\n");
    q.changer = try S.put(dir, "change", "#!/bin/sh\nw=$(tr '\\000' '|')\ncase $w in 'old|new one|') echo right; exit 0;; 'old|abc|') echo refused; echo 'You must choose a longer password.';; 'old|word|') echo refused; echo 'BAD PASSWORD: it is in a dictionary';; *) echo broken;; esac\nexit 1\n");
    var a: app_mod.Ask = .{ .what = .admin };
    try t.expectEqual(.something, try S.say(&q, &a, env, "older"));
    try t.expect(q.step == .now and a.state == .wrong and a.fault == .password and a.secret.len == 0);
    try t.expectEqual(.something, try S.say(&q, &a, env, "old"));
    try t.expect(q.step == .new and a.state == .waits and a.secret.len == 0);
    _ = try S.say(&q, &a, env, "old");
    try t.expect(q.step == .new and a.state == .wrong);
    try t.expectEqualStrings("Same as your current password", q.wrong);
    for ([_]struct { [2][]const u8, []const u8 }{
        .{ .{ "one", "two" }, "The passwords don’t match" },
        .{ .{ "abc", "abc" }, "Password too short" },
        .{ .{ "word", "word" }, "Password not accepted" },
        .{ .{ "else", "else" }, "Couldn’t change the password" },
    }) |c| {
        _ = try S.say(&q, &a, env, c[0][0]);
        try t.expectEqual(.again, q.step);
        _ = try S.say(&q, &a, env, c[0][1]);
        try t.expect(q.step == .new and q.new.len == 0 and a.secret.len == 0);
        try t.expectEqualStrings(c[1], q.wrong);
    }
    _ = try S.say(&q, &a, env, "new one");
    try t.expectEqual(.changed, try S.say(&q, &a, env, "new one"));
    q.end();
    a.secret.wipe();
    for ([_]*const Secret{ &q.now, &q.new }) |s| for (s.buf) |c| try t.expectEqual(0, c);
    // Without the programs nothing is said to be wrong with what was typed.
    q.asker = null;
    a = .{ .what = .admin };
    _ = try S.say(&q, &a, env, "old");
    try t.expect(a.fault == .unchecked and q.step == .now);
}
