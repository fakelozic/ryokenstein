//! The keys for brightness. The part `lamp` is asked only while they are in use: the first press calls it, and counts
//! once it has said how bright the displays are.

const std = @import("std");
const Lamps = @import("lamps.zig").Lamps;
const One = @import("lamps.zig").One;

const ms = std.time.ns_per_ms;

pub const Lights = struct {
    lamps: Lamps = .{},
    /// By how much, for as long as that can't be done yet.
    wish: i32 = 0,
    /// Displays that haven't answered by then are left out.
    patience: u64 = 0,
    /// Nobody pressed one for so long: the part may go.
    until: u64 = 0,
    /// What is shown: how bright one is now, or null when none can be changed.
    now: ?u8 = null,

    const step = 5;
    const patient = 2500 * ms;
    const linger = 20_000 * ms;

    /// One was pressed, or is held.
    pub fn press(s: *Lights, up: bool, now: u64) void {
        if (s.wish == 0) s.patience = now + patient;
        s.until = now + linger;
        s.wish = std.math.clamp(s.wish + @as(i32, if (up) step else -step), -100, 100);
    }
    pub fn wanted(s: *const Lights, now: u64) bool {
        return s.wish != 0 or now < s.until;
    }

    /// Does what was wished for, on every display alike. True: there is something to show.
    pub fn act(s: *Lights, now: u64) bool {
        if (s.wish == 0) return false;
        const all = s.lamps.all[0..s.lamps.count];
        if (now < s.patience) {
            if (all.len == 0) return false;
            for (all) |*o| if (o.how == .looking) return false;
        }
        const by = s.wish;
        s.wish = 0;
        s.now = null;
        // Of several the one that changed is shown, for another may be at its end already.
        var changed = false;
        for (all) |*o| if (o.how == .can) {
            const to: u8 = @intCast(std.math.clamp(@as(i32, o.to) + by, 0, 100));
            if (s.now == null or (!changed and to != o.to)) s.now = to;
            changed = changed or to != o.to;
            s.lamps.set(o.screen.slice(), to);
        };
        return true;
    }

    /// When it has to be looked at again.
    pub fn deadline(s: *const Lights) ?u64 {
        return if (s.wish != 0) s.patience else if (s.until > 0) s.until else null;
    }
};

const t = std.testing;

test "the first press waits until it is known how bright they are, and then all change alike" {
    var s: Lights = .{};
    try t.expect(!s.wanted(10) and !s.act(10) and s.deadline() == null);
    s.press(true, 10);
    s.press(true, 20);
    try t.expect(s.wanted(20) and !s.act(20));
    s.lamps.count = 3;
    s.lamps.all[0..3].* = .{ .{ .screen = .of("DP-1"), .how = .can, .to = 100 }, .{ .screen = .of("DP-2"), .how = .looking }, .{ .screen = .of("DP-3"), .how = .none } };
    try t.expect(!s.act(30));
    s.lamps.all[1] = .{ .screen = .of("DP-2"), .how = .can, .to = 50 };
    try t.expect(s.act(40) and s.now == 60);
    try t.expect(s.lamps.all[0].to == 100 and s.lamps.all[1].to == 60 and !s.act(50));
    for (0..30) |_| s.press(false, 60);
    try t.expect(s.act(60) and s.now == 0 and s.lamps.all[1].to == 0);
    try t.expect(!s.wanted(60 + Lights.linger));
}

test "one that never answers holds nobody up for long, and where none can be changed that is said" {
    var s: Lights = .{};
    s.press(false, 0);
    s.lamps.count = 2;
    s.lamps.all[0..2].* = .{ .{ .screen = .of("DP-1"), .how = .can, .to = 40 }, .{ .screen = .of("DP-2"), .how = .looking } };
    try t.expect(!s.act(1) and s.act(s.deadline().?) and s.now == 35);
    s.lamps.count = 0;
    s.press(false, 0);
    try t.expect(!s.act(1) and s.act(s.deadline().?) and s.now == null);
}
