//! With the real PAM, but with rules of the test's own: nobody's real password or tries are touched.

const std = @import("std");
const zui = @import("zui");
const testing = std.testing;
const linux = std.os.linux;
const sys = zui.os.sys;
const password = @import("password.zig");
const Answer = password.Answer;

/// As long as it may be.
const full: [password.longest:0]u8 = @splat('x');

/// A folder with rules for PAM.
const Rules = struct {
    dir: testing.TmpDir,
    buf: [600]u8 = undefined,
    len: usize,

    fn init() !Rules {
        var r: Rules = .{ .dir = testing.tmpDir(.{}), .len = 0 };
        var link: [64]u8 = undefined;
        r.len = try sys.check(linux.readlink(try std.fmt.bufPrintSentinel(&link, "/proc/self/fd/{d}", .{r.dir.dir.handle}, 0), &r.buf, 500));
        r.buf[r.len] = 0;
        return r;
    }
    fn path(r: *const Rules) [:0]const u8 {
        return r.buf[0..r.len :0];
    }
    fn put(r: *Rules, name: [*:0]const u8, text: []const u8) !void {
        const fd: sys.fd_t = @intCast(try sys.check(linux.openat(r.dir.dir.handle, name, .{ .ACCMODE = .WRONLY, .CREAT = true, .TRUNC = true }, 0o700)));
        defer sys.close(fd);
        try sys.writeAll(fd, text);
    }
    fn expect(r: *Rules, want: Answer, words: []const u8, typed: [:0]const u8) !void {
        var said: password.Said = .{};
        const got = password.check(.{ .service = "try", .folder = r.path() }, "nobody", typed, &said);
        try testing.expectEqual(want, got);
        try testing.expectEqualStrings(words, said.text());
    }
};

test "right, wrong, and what PAM says of it" {
    var r: Rules = try .init();
    defer r.dir.cleanup();
    // It gets the password on its standard input, as it was typed, with a zero.
    try r.put("is", "#!/bin/sh\n[ \"$(tr -d '\\000')\" = 'gr\xc3\xbcn 1$\"' ]\n");
    var buf: [900]u8 = undefined;
    try r.put("try", try std.fmt.bufPrint(&buf, "auth [success=done default=ignore] pam_exec.so quiet expose_authtok {s}/is\nauth required pam_deny.so\n", .{r.path()}));
    try r.expect(.right, "", "gr\xc3\xbcn 1$\"");
    try r.expect(.wrong, "", "gr\xc3\xbcn 1$");
    try r.expect(.wrong, "", "");
    try r.expect(.wrong, "", &full);

    // Its words come along, one line each.
    try r.put("words", "Sit down first,\nplease\x07.\n");
    try r.put("try", try std.fmt.bufPrint(&buf, "auth optional pam_echo.so file={s}/words\nauth required pam_deny.so\n", .{r.path()}));
    try r.expect(.wrong, "Sit down first,\nplease .", "a");
    // Too often, as pam_faillock says it.
    try r.put("words", "The account is locked due to 3 failed logins.\n(10 minutes left to unlock)\n");
    try r.expect(.locked, "The account is locked due to 3 failed logins.\n(10 minutes left to unlock)", "a");
    // It said so and lets it pass all the same: that is a yes.
    try r.put("try", try std.fmt.bufPrint(&buf, "auth optional pam_echo.so file={s}/words\nauth required pam_permit.so\n", .{r.path()}));
    try r.expect(.right, "The account is locked due to 3 failed logins.\n(10 minutes left to unlock)", "a");
    // Too many words are cut.
    try r.put("words", &@as([1000]u8, @splat('y')));
    try r.put("try", try std.fmt.bufPrint(&buf, "auth optional pam_echo.so file={s}/words\nauth optional pam_echo.so file={s}/words\nauth required pam_deny.so\n", .{ r.path(), r.path() }));
    var said: password.Said = .{};
    try testing.expectEqual(Answer.wrong, password.check(.{ .service = "try", .folder = r.path() }, "nobody", "a", &said));
    try testing.expectEqual(@as(usize, 1024), said.len);
}

test "nothing that is missing or broken says yes" {
    var r: Rules = try .init();
    defer r.dir.cleanup();
    const no = struct {
        fn no(q: *Rules, typed: [:0]const u8) !void {
            var said: password.Said = .{};
            const got = password.check(.{ .service = "try", .folder = q.path() }, "nobody", typed, &said);
            errdefer std.debug.print("it says {t}\n", .{got});
            try testing.expect(got == .broken or got == .wrong);
        }
    }.no;
    // No rules, empty ones, nonsense, and a part of PAM that isn't installed.
    try no(&r, "a");
    for ([_][]const u8{ "", "\n\n# nothing\n", "auth\n", "what is this\n", "auth required pam_isnt_there.so\n", "auth required\n", "session required pam_permit.so\n", "auth include nowhere\n", "auth requisite pam_deny.so\nauth sufficient pam_permit.so\n" }) |text| {
        try r.put("try", text);
        no(&r, "a") catch |err| {
            std.debug.print("with \"{s}\"\n", .{text});
            return err;
        };
    }
    var said: password.Said = .{};
    try testing.expect(password.check(.{ .service = "try", .folder = "/nowhere/at/all" }, "nobody", "a", &said) != .right);
}

test "a second question isn't answered with the password" {
    var r: Rules = try .init();
    defer r.dir.cleanup();
    // The first one takes it; the other forgets it and asks again.
    var buf: [900]u8 = undefined;
    try r.put("is", "#!/bin/sh\nexit 1\n");
    try r.put("try", try std.fmt.bufPrint(&buf, "auth optional pam_exec.so quiet expose_authtok {s}/is\nauth required pam_unix.so\n", .{r.path()}));
    // pam_unix takes what the first one got, or asks for its own: either way nobody comes in.
    var said: password.Said = .{};
    const got = password.check(.{ .service = "try", .folder = r.path() }, "ryo-nobody-has-this-name", "a", &said);
    try testing.expect(got == .more or got == .wrong);
}

test "the password over the line: whole, or not at all" {
    var buf: [password.longest + 1]u8 = undefined;
    const Case = struct { []const u8, ?[]const u8 };
    for ([_]Case{
        .{ "abc\x00", "abc" },
        .{ "\x00", "" },
        .{ full ++ "\x00", &full },
        // No end, something after the end, too long.
        .{ "abc", null },
        .{ "", null },
        .{ "abc\x00d", null },
        .{ "abc\x00\x00", null },
        .{ full ++ "x\x00", null },
    }) |c| {
        var ends: [2]sys.fd_t = undefined;
        _ = try sys.check(linux.pipe2(&ends, .{ .CLOEXEC = true }));
        defer sys.close(ends[0]);
        try sys.writeAll(ends[1], c[0]);
        sys.close(ends[1]);
        const got = password.read(ends[0], &buf);
        try testing.expectEqual(c[1] == null, got == null);
        if (c[1]) |want| try testing.expectEqualStrings(want, got.?);
    }
    // It may come in pieces.
    var ends: [2]sys.fd_t = undefined;
    _ = try sys.check(linux.pipe2(&ends, .{ .CLOEXEC = true }));
    defer sys.close(ends[0]);
    const late = try std.Thread.spawn(.{}, struct {
        fn run(fd: sys.fd_t) void {
            for ("later\x00") |c| {
                sys.writeAll(fd, &.{c}) catch {};
                _ = linux.nanosleep(&.{ .sec = 0, .nsec = 1_000_000 }, null);
            }
        }
    }.run, .{ends[1]});
    try testing.expectEqualStrings("later", password.read(ends[0], &buf).?);
    late.join();
    sys.close(ends[1]);

    var out: [64]u8 = undefined;
    _ = try sys.check(linux.pipe2(&ends, .{ .CLOEXEC = true }));
    defer for (ends) |fd| sys.close(fd);
    try password.write(ends[1], .locked, "One\nTwo");
    try testing.expectEqualStrings("locked\nOne\nTwo", out[0..try sys.read(ends[0], &out)]);
}
