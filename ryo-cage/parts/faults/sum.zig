//! What the log comes to: each fault once, with how often it was, since when, and in which RyOS.

const std = @import("std");
const entry = @import("entry.zig");
const words = @import("words.zig");
const Allocator = std.mem.Allocator;
const Entry = entry.Entry;
const t = std.testing;

const week = std.time.us_per_week;
/// Of two crashes in the same place only this many places are compared: what called it may differ.
const same_places = 2;
/// So many programs that said their last words are waited for.
const most_last = 64;

pub const Fault = struct {
    program: []const u8,
    kind: words.Kind,
    ours: bool,
    count: u32 = 0,
    /// Microseconds since 1970.
    first: i64,
    last: i64,
    by_week: [words.weeks]u32 = @splat(0),
    since: []const u8,
    release: []const u8,
    text: []const u8,
    where: []const u8,
};

/// What a program said before it ended itself (Zig: "thread 12 panic: index out of bounds").
const Last = struct { pid: u32, at: i64, program: []const u8, text: []const u8 };

pub const Sum = struct {
    /// Everything that stays.
    a: Allocator,
    now: i64,
    /// The names of our programs. Beside them everything that begins with "ryo-" is ours.
    ours: []const []const u8 = &.{},
    faults: std.array_hash_map.String(Fault) = .empty,
    more: u32 = 0,
    release: []const u8 = "",
    last: std.ArrayList(Last) = .empty,
    /// Written over with each line.
    text: std.ArrayList(u8) = .empty,
    with_signal: std.ArrayList(u8) = .empty,
    key: std.ArrayList(u8) = .empty,

    /// In the order of the log. `e` needn't stay.
    pub fn add(s: *Sum, e: Entry) Allocator.Error!void {
        switch (e.what) {
            .release => |r| s.release = try s.a.dupe(u8, r),
            .said => |says| {
                if (!s.isOurs(e.program)) return;
                // After its last words come the places where it was, a line each. The crash says them better.
                for (s.last.items) |l| if (l.pid == e.pid) return;
                if (lastWords(says)) |w| {
                    try entry.clean(&s.text, s.a, e.program, w);
                    if (s.last.items.len == most_last) try s.crash(s.last.orderedRemove(0), "", "");
                    return s.last.append(s.a, .{ .pid = e.pid, .at = e.at, .program = try s.a.dupe(u8, e.program), .text = try s.a.dupe(u8, s.text.items) });
                }
                try entry.clean(&s.text, s.a, e.program, says);
                if (s.text.items.len > 0) try s.count(.said, e.program, e.at, s.text.items, "");
            },
            .crash => |c| {
                for (s.last.items, 0..) |l, i| if (l.pid == e.pid and std.mem.eql(u8, l.program, e.program)) {
                    return s.crash(s.last.orderedRemove(i), c.signal, c.where);
                };
                try s.crash(.{ .pid = e.pid, .at = e.at, .program = e.program, .text = "" }, c.signal, c.where);
            },
        }
    }

    /// That was the log. Who said its last words and is in no crash, broke all the same: the system keeps none then.
    pub fn end(s: *Sum) Allocator.Error!void {
        for (s.last.items) |l| try s.crash(l, "", "");
        s.last.clearRetainingCapacity();
        const By = struct {
            all: []const Fault,
            pub fn lessThan(by: @This(), x: usize, y: usize) bool {
                const a, const b = .{ &by.all[x], &by.all[y] };
                if (a.ours != b.ours) return a.ours;
                return a.last > b.last;
            }
        };
        s.faults.sort(By{ .all = s.faults.values() });
    }

    fn isOurs(s: *const Sum, program: []const u8) bool {
        if (std.mem.startsWith(u8, program, "ryo-")) return true;
        for (s.ours) |name| if (std.mem.eql(u8, name, program)) return true;
        return false;
    }

    fn crash(s: *Sum, l: Last, signal: []const u8, where: []const u8) Allocator.Error!void {
        // Of a program that isn't ours nobody needs more than that it broke.
        if (!s.isOurs(l.program)) return s.count(.crash, l.program, l.at, signal, "");
        if (l.text.len == 0 or signal.len == 0) return s.count(.crash, l.program, l.at, if (l.text.len == 0) signal else l.text, where);
        s.with_signal.clearRetainingCapacity();
        try s.with_signal.print(s.a, "{s}: {s}", .{ signal, l.text });
        try s.count(.crash, l.program, l.at, s.with_signal.items, where);
    }

    fn count(s: *Sum, kind: words.Kind, program: []const u8, at: i64, text: []const u8, where: []const u8) Allocator.Error!void {
        s.key.clearRetainingCapacity();
        try s.key.print(s.a, "{t} {s} {s} ", .{ kind, program, firstPlaces(where) });
        try entry.alike(&s.key, s.a, text);
        if (!s.faults.contains(s.key.items)) {
            if (s.faults.count() >= words.most) {
                s.more +|= 1;
                return;
            }
            try s.faults.put(s.a, try s.a.dupe(u8, s.key.items), .{
                .program = try s.a.dupe(u8, program),
                .kind = kind,
                .ours = s.isOurs(program),
                .first = at,
                .last = at,
                .since = s.release,
                .release = s.release,
                .text = try s.a.dupe(u8, text),
                .where = try s.a.dupe(u8, where),
            });
        }
        const f = s.faults.getPtr(s.key.items).?;
        f.count +|= 1;
        f.first = @min(f.first, at);
        if (at >= f.last) {
            f.last = at;
            f.release = s.release;
        }
        const ago: u64 = @intCast(@max(0, s.now -| at));
        f.by_week[@min(words.weeks - 1, ago / week)] +|= 1;
    }
};

/// Null: it goes on.
fn lastWords(says: []const u8) ?[]const u8 {
    if (std.mem.startsWith(u8, says, "panic: ")) return says["panic: ".len..];
    // What Zig's own handler says: no crash is without one of them.
    if (std.mem.startsWith(u8, says, "Segmentation fault at") or std.mem.startsWith(u8, says, "Illegal instruction at") or
        std.mem.startsWith(u8, says, "Bus error at") or std.mem.startsWith(u8, says, "Arithmetic exception at")) return says[0..std.mem.findScalar(u8, says, ' ').?];
    const rest = std.mem.cutPrefix(u8, says, "thread ") orelse return null;
    const number, const text = std.mem.cut(u8, rest, " panic: ") orelse return null;
    for (number) |c| if (!std.ascii.isDigit(c)) return null;
    return text;
}

fn firstPlaces(where: []const u8) []const u8 {
    var at: usize = 0;
    for (0..same_places) |_| at = (std.mem.findPos(u8, where, at, ", ") orelse return where) + 2;
    return where[0 .. at - 2];
}

// ── tests ────────────────────────────────────────────────────────────────────────────────────

const day = std.time.us_per_day;

fn said(at: i64, pid: u32, program: []const u8, text: []const u8) Entry {
    return .{ .at = at, .pid = pid, .program = program, .what = .{ .said = text } };
}
fn broke(at: i64, pid: u32, program: []const u8, where: []const u8) Entry {
    return .{ .at = at, .pid = pid, .program = program, .what = .{ .crash = .{ .signal = "SIGABRT", .where = where } } };
}

test "a fault that comes again is one, with when, how often and in which RyOS" {
    var arena: std.heap.ArenaAllocator = .init(t.allocator);
    defer arena.deinit();
    var s: Sum = .{ .a = arena.allocator(), .now = 100 * day, .ours = &.{"buzz"} };
    try s.add(said(71 * day, 1, "buzz", "buzz: the disk \"A\" has 12 faults"));
    try s.add(.{ .at = 80 * day, .pid = 9, .program = "x", .what = .{ .release = "0.1.457" } });
    try s.add(said(92 * day, 2, "buzz", "buzz: the disk \"B\" has 7 faults"));
    try s.add(said(99 * day, 2, "buzz", "buzz: the disk \"B\" has 9 faults"));
    try s.add(said(99 * day, 3, "firefox", "secret"));
    try s.end();
    try t.expectEqual(1, s.faults.count());
    const f = s.faults.values()[0];
    try t.expectEqual(3, f.count);
    try t.expectEqualSlices(u32, &.{ 1, 1, 0, 1 }, &f.by_week);
    try t.expectEqualStrings("", f.since);
    try t.expectEqualStrings("0.1.457", f.release);
    try t.expectEqualStrings("the disk “…” has 12 faults", f.text);
}

test "its last words belong to the crash, and the places after them are left out" {
    var arena: std.heap.ArenaAllocator = .init(t.allocator);
    defer arena.deinit();
    var s: Sum = .{ .a = arena.allocator(), .now = 100 * day };
    for ([_]u32{ 5, 6 }) |pid| {
        try s.add(said(99 * day, pid, "ryo-panel", "thread 77 panic: index out of bounds: index 4, len 4"));
        try s.add(said(99 * day, pid, "ryo-panel", "???:?:?: 0x1f2a0 in ??? (ryo-panel)"));
        try s.add(broke(99 * day, pid, "ryo-panel", if (pid == 5) "a+0x1, b+0x2, c+0x3" else "a+0x1, b+0x2, d+0x4"));
    }
    // The same place, but it is another one of other people's programs.
    try s.add(broke(98 * day, 8, "firefox", "a+0x1, b+0x2, c+0x3"));
    // No crash was kept of this one.
    try s.add(said(97 * day, 7, "ryo-tray", "thread 1 panic: reached unreachable code"));
    try s.end();
    const all = s.faults.values();
    try t.expectEqual(3, all.len);
    try t.expectEqualStrings("ryo-panel", all[0].program);
    try t.expectEqual(2, all[0].count);
    try t.expectEqual(.crash, all[0].kind);
    try t.expectEqualStrings("SIGABRT: index out of bounds: index 4, len 4", all[0].text);
    try t.expectEqualStrings("ryo-tray", all[1].program);
    try t.expectEqual(.crash, all[1].kind);
    try t.expectEqualStrings("firefox", all[2].program);
    try t.expect(!all[2].ours);
    try t.expectEqualStrings("", all[2].where);
}

test "a program that complains without end costs a list of its length and no more" {
    var arena: std.heap.ArenaAllocator = .init(t.allocator);
    defer arena.deinit();
    var s: Sum = .{ .a = arena.allocator(), .now = 0 };
    for (0..words.most + 50) |i| {
        // Words that differ in letters, so none is like another; some from a clock that runs ahead.
        var buf: [32]u8 = undefined;
        var n = i;
        var w: std.Io.Writer = .fixed(&buf);
        while (n > 0) : (n /= 26) w.writeByte('a' + @as(u8, @intCast(n % 26))) catch unreachable;
        try s.add(said(@intCast(i), 1, "ryo-x", w.buffered()));
    }
    for (0..200) |i| try s.add(said(0, @intCast(i + 10), "ryo-x", "panic: no"));
    try s.end();
    try t.expectEqual(words.most, s.faults.count());
    try t.expect(s.more >= 49);
}
