//! The time as the lock screen writes it, and where its parts are. The lock screen asks here, and so do its small
//! pictures in Settings: what is chosen there is seen in them, exactly as it will be.

const std = @import("std");
const zui = @import("zui");
const kit = @import("../kit.zig");
const clock = @import("../clock.zig");
const text = zui.text;

pub const Time = struct {
    all: [8]u8 = undefined,
    /// Hours and minutes; what comes after them are the seconds, quieter.
    main: u8 = 0,
    len: u8 = 0,

    /// How strong the seconds are.
    pub const quiet = 0.42;

    pub fn of(now: *const clock.Local, twelve: bool, with_seconds: bool) Time {
        var t: Time = .{};
        const hour = if (twelve) (now.hour + 11) % 12 + 1 else now.hour;
        // "9:41" of twelve, "09:41" of twenty-four.
        const got = if (twelve) std.fmt.bufPrint(&t.all, "{d}:{d:0>2}", .{ hour, now.minute }) else std.fmt.bufPrint(&t.all, "{d:0>2}:{d:0>2}", .{ hour, now.minute });
        t.main = @intCast((got catch unreachable).len);
        t.len = t.main;
        if (with_seconds) t.len += @intCast((std.fmt.bufPrint(t.all[t.main..], ":{d:0>2}", .{now.second}) catch unreachable).len);
        return t;
    }
    pub fn words(t: *const Time) []const u8 {
        return t.all[0..t.main];
    }
    pub fn seconds(t: *const Time) []const u8 {
        return t.all[t.main..t.len];
    }

    pub const Lay = struct {
        /// Where the line begins, where the seconds do, and where what is seen of it ends.
        x: f32,
        seconds: f32,
        end: f32,
        ink: text.Ink,
    };
    /// `at` is the left edge of what is seen of it, or its middle: digits this large have much air beside them.
    pub fn lay(t: *const Time, fonts: *const text.Fonts, face: text.Style, second: text.Style, at: f32, middle: bool) ?Lay {
        const ink = text.ink(fonts, kit.sized(face), t.words()) orelse return null;
        const after = kit.measure(fonts, face, t.words());
        // The same for every second, or all of it would shake.
        const right = if (t.len > t.main) after + (text.ink(fonts, kit.sized(second), ":00") orelse return null).right else ink.right;
        const x = if (middle) at - (ink.left + right) / 2 else at - ink.left;
        return .{ .x = x, .seconds = x + after, .end = x + right, .ink = ink };
    }
};

test "the hours in both ways, and the seconds only when they are wanted" {
    const t = std.testing;
    var now: clock.Local = .{ .year = 2026, .month = 12, .day = 26, .weekday = 5, .hour = 21, .minute = 5, .second = 9 };
    for ([_]struct { u8, bool, bool, []const u8, []const u8 }{
        .{ 21, false, false, "21:05", "" },  .{ 21, true, true, "9:05", ":09" }, .{ 0, true, false, "12:05", "" },
        .{ 0, false, true, "00:05", ":09" }, .{ 12, true, false, "12:05", "" },  .{ 9, false, true, "09:05", ":09" },
    }) |q| {
        now.hour = q[0];
        const got: Time = .of(&now, q[1], q[2]);
        try t.expectEqualStrings(q[3], got.words());
        try t.expectEqualStrings(q[4], got.seconds());
    }
}
