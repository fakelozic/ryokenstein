//! An app that hangs can't close its window, and nothing would happen for whoever presses the X. So with that press the
//! app is asked whether it is still there. If it doesn't answer for a while, the window counts as stuck: the panel is told
//! (shell.zig) and asks whether to end the app. An answer that comes late takes that back.
//!
//! One that answers and stays open has a reason, such as a question about unsaved work. It isn't stuck.

const std = @import("std");

pub const Closing = struct {
    /// What it was asked with. Null: nothing, or it has answered.
    number: ?u32 = null,
    /// Until when it has time, in the server's milliseconds.
    until: u32 = 0,
    stuck: bool = false,

    /// As long as KDE and GNOME wait. An app that saves or loads much is silent for a second or two.
    const patience = 5000;
    /// It hung a moment ago, and somebody pressed the X again.
    const less = 1000;

    pub fn ask(c: *Closing, number: u32, now: u32) void {
        // Pressed again while it has time: that doesn't give it more. Any answer counts, also one to the first question.
        if (c.number != null and !c.stuck) return;
        c.* = .{ .number = number, .until = now +% @as(u32, if (c.stuck) less else patience) };
    }
    pub fn answered(c: *Closing, number: u32) void {
        // Answers come in the order of the questions: one to a later question counts as well.
        const n = c.number orelse return;
        if (number -% n < 1 << 31) c.* = .{};
    }
    /// How long until it counts as stuck, in milliseconds.
    pub fn due(c: *const Closing, now: u32) ?u32 {
        if (c.number == null or c.stuck) return null;
        const left = c.until -% now;
        return if (left > 1 << 31) 0 else left;
    }
    pub fn look(c: *Closing, now: u32) void {
        if (c.due(now) == 0) c.stuck = true;
    }
};

test "it has five seconds, a late answer counts, and a second press doesn't give it more" {
    const t = std.testing;
    var c: Closing = .{};
    // The clock turns over in between.
    const now: u32 = std.math.maxInt(u32) - 100;
    c.look(now);
    try t.expect(c.due(now) == null and !c.stuck);
    c.ask(7, now);
    c.ask(9, now +% 3000);
    try t.expectEqual(2000, c.due(now +% 3000));
    c.look(now +% 4999);
    try t.expect(!c.stuck);
    c.look(now +% 5000);
    try t.expect(c.stuck and c.due(now +% 5000) == null);
    // Once more: it is asked anew, and has less time.
    c.ask(12, now +% 9000);
    try t.expect(!c.stuck and c.due(now +% 9000) == 1000);
    c.answered(9);
    c.look(now +% 10000);
    try t.expect(c.stuck);
    c.answered(12);
    try t.expect(!c.stuck and c.number == null);
}
