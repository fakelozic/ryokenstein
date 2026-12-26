//! How bright the displays are. The part `lamp` of ryo-cage knows, and changes their real light; here is what it said
//! last, and what a person makes of it.

const std = @import("std");
const part = @import("lamp");

pub const One = part.One;

pub const Lamps = struct {
    /// Null in tests: what is wished for happens here only.
    line: ?*part.Client = null,
    all: [part.most]One = undefined,
    count: usize = 0,
    /// What the part is just saying, until it is done.
    coming: [part.most]One = undefined,
    came: usize = 0,
    /// Wishes since the line began.
    sent: u32 = 0,
    /// Since when somebody looks at them: which visit of the page.
    seen: ?u32 = null,

    pub fn find(s: *Lamps, screen: []const u8) ?*One {
        for (s.all[0..s.count]) |*o| if (std.mem.eql(u8, o.screen.slice(), screen)) return o;
        return null;
    }

    /// The page is looked at (which visit it is), or isn't. It may have been changed at a monitor's own buttons.
    pub fn look(s: *Lamps, visit: ?u32) void {
        if (s.seen == visit) return;
        s.seen = visit;
        if (visit != null) if (s.line) |l| {
            _ = l.ask(@as(part.Asked, .look));
        };
    }

    /// Here at once, and at the display soon after.
    pub fn set(s: *Lamps, screen: []const u8, to: u8) void {
        const o = s.find(screen) orelse return;
        if (o.how != .can or o.to == to) return;
        o.to = to;
        const l = s.line orelse return;
        s.sent +%= 1;
        // Nobody there: the next line tells how things are.
        if (!l.ask(part.Asked{ .set = .{ .screen = o.screen, .to = to, .n = s.sent } })) s.sent = 0;
    }

    /// Takes what the part said. True: something is different.
    pub fn take(s: *Lamps, now: u64) bool {
        const l = s.line orelse return false;
        var news = false;
        while (l.next(now)) |event| switch (event) {
            .began => {
                s.sent = 0;
                s.came = 0;
            },
            // What was known is shown until it is back, but can't be moved.
            .ended => {
                for (s.all[0..s.count]) |*o| if (o.how == .can) {
                    o.how = .looking;
                };
                news = true;
            },
            .said => |said| switch (said) {
                .one => |o| if (s.came < s.coming.len) {
                    s.coming[s.came] = o;
                    s.came += 1;
                },
                .done => |d| {
                    // What was wished for since is more right than an older answer.
                    if (d.heard == s.sent) {
                        s.count = s.came;
                        @memcpy(s.all[0..s.count], s.coming[0..s.came]);
                        news = true;
                    }
                    s.came = 0;
                },
            },
        };
        return news;
    }
};
