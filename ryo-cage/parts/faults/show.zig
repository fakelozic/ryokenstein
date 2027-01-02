//! The list of faults, for people and for programs.

const std = @import("std");
const line = @import("line");
const sum = @import("sum.zig");
const words = @import("words.zig");
const Writer = std.Io.Writer;
const Sum = sum.Sum;
const Fault = sum.Fault;
const t = std.testing;

const Tm = extern struct { sec: c_int, min: c_int, hour: c_int, mday: c_int, mon: c_int, year: c_int, wday: c_int, yday: c_int, isdst: c_int, gmtoff: c_long, zone: ?[*:0]const u8 };
extern "c" fn localtime_r(at: *const i64, out: *Tm) ?*Tm;

const months = [_][]const u8{ "January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December" };

/// "2 January 14:03", where this computer is.
const When = struct {
    at: i64,
    hour: bool = true,
    pub fn format(it: When, w: *Writer) Writer.Error!void {
        var tm: Tm = undefined;
        if (localtime_r(&@divFloor(it.at, std.time.us_per_s), &tm) == null) return w.writeAll("once");
        try w.print("{d} {s}", .{ tm.mday, months[@intCast(@mod(tm.mon, 12))] });
        if (it.hour) try w.print(" {d:0>2}:{d:0>2}", .{ @as(u32, @intCast(tm.hour)), @as(u32, @intCast(tm.min)) });
    }
};

pub fn lines(w: *Writer, s: *const Sum, from: i64) Writer.Error!void {
    try line.write(w, words.Said{ .from = .{ .at = @divFloor(from, std.time.us_per_s) } });
    for (s.faults.values()) |f| {
        var buf: [words.weeks * 11]u8 = undefined;
        var by_week: Writer = .fixed(&buf);
        for (f.by_week, 0..) |n, i| by_week.print("{s}{d}", .{ if (i == 0) "" else ",", n }) catch unreachable;
        try line.write(w, words.Said{ .fault = .{
            .program = f.program,
            .kind = f.kind,
            .ours = f.ours,
            .count = f.count,
            .first = @divFloor(f.first, std.time.us_per_s),
            .last = @divFloor(f.last, std.time.us_per_s),
            .by_week = by_week.buffered(),
            .since = f.since,
            .release = f.release,
            .text = f.text,
            .where = f.where,
        } });
    }
    if (s.more > 0) try line.write(w, words.Said{ .more = .{ .count = s.more } });
    try line.write(w, words.Said{ .done = {} });
}

/// `only`: one program. Empty: all.
pub fn people(w: *Writer, s: *const Sum, from: i64, only: []const u8) Writer.Error!void {
    var shown: u32 = 0;
    for (s.faults.values()) |f| {
        if (only.len > 0 and !std.mem.eql(u8, f.program, only)) continue;
        shown += 1;
        try one(w, &f);
    }
    if (shown == 0) try w.writeAll("Nothing broke");
    if (shown == 0 and only.len > 0) try w.print(" in {s}", .{only});
    if (shown > 0) try w.print("{d} {s}", .{ shown, if (shown == 1) "fault" else "different faults" });
    try w.print(" since {f}.\n", .{When{ .at = from, .hour = false }});
    if (s.more > 0) try w.print("{d} more messages are left out: there were too many kinds of them.\n", .{s.more});
}

fn one(w: *Writer, f: *const Fault) Writer.Error!void {
    try w.print("{s} {s}", .{ f.program, if (f.kind == .crash) "crashed" else "complained" });
    if (f.count > 1) try w.print(" {d} times, the last time", .{f.count});
    try w.print(" {f}", .{When{ .at = f.last }});
    if (!f.ours) try w.writeAll(" (not a program of RyOS)");
    try w.writeByte('\n');
    if (f.text.len > 0) try w.print("  {s}\n", .{f.text});
    if (f.where.len > 0) try w.print("  in {s}\n", .{f.where});
    if (f.count > 1) {
        try w.print("  since {f}; by week, the last one first:", .{When{ .at = f.first }});
        for (f.by_week) |n| try w.print(" {d}", .{n});
        try w.writeByte('\n');
    }
    if (f.release.len > 0) {
        try w.print("  RyOS {s}", .{f.release});
        if (f.since.len > 0 and !std.mem.eql(u8, f.since, f.release)) try w.print(", first in {s}", .{f.since});
        try w.writeByte('\n');
    }
    try w.writeByte('\n');
}

test "a program reads back what is said, whatever is in it" {
    var arena: std.heap.ArenaAllocator = .init(t.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var s: Sum = .{ .a = a, .now = 50 * std.time.us_per_day };
    try s.add(.{ .at = 49 * std.time.us_per_day, .pid = 3, .program = "ryo-x", .what = .{ .said = "no = \"a b\" \\ done ö" } });
    try s.add(.{ .at = 49 * std.time.us_per_day, .pid = 3, .program = "ryo-x", .what = .{ .crash = .{ .signal = "SIGSEGV", .where = "ryo-x+0x1, f (ryo-x+0x2)" } } });
    try s.end();
    s.more = 2;
    var out: Writer.Allocating = .init(a);
    try lines(&out.writer, &s, 19 * std.time.us_per_day);
    var each = std.mem.splitScalar(u8, std.mem.trimEnd(u8, out.written(), "\n"), '\n');
    var faults: usize = 0;
    var last: words.Said = .done;
    while (each.next()) |l| {
        last = try line.read(words.Said, @constCast(l));
        if (last != .fault) continue;
        faults += 1;
        try t.expectEqualStrings("1,0,0,0", last.fault.by_week);
        try t.expectEqual(49 * std.time.s_per_day, last.fault.last);
        try t.expectEqualStrings(if (last.fault.kind == .said) "no = “…” \\ done ö" else "SIGSEGV", last.fault.text);
    }
    try t.expectEqual(2, faults);
    try t.expect(last == .done);

    out.clearRetainingCapacity();
    try people(&out.writer, &s, 19 * std.time.us_per_day, "ryo-y");
    try t.expect(std.mem.startsWith(u8, out.written(), "Nothing broke in ryo-y since 20 January."));
}
