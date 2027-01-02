//! What broke, and when. It reads the log that Linux keeps anyway (systemd's journal), so nothing of ours writes a second
//! one: no program has to know of it, and one that breaks needn't do anything for it. `words` is what it says to others.

const std = @import("std");
const entry = @import("entry.zig");
const sum = @import("sum.zig");
const show = @import("show.zig");
const Allocator = std.mem.Allocator;
const Io = std.Io;
const t = std.testing;

pub const words = @import("words.zig");
pub const Sum = sum.Sum;
pub const people = show.people;
pub const lines = show.lines;

/// The names of our programs, one in each line. Packing RyOS writes it (os/pack.sh).
pub const ours_file = "/usr/lib/ryo/ours";
/// Nobody's log is read further back than this many lines.
const most_lines = "200000";
/// A line that is longer is left out. systemd's own limit for one message is 48 KB.
pub const longest_line = 256 << 10;

pub const usage =
    \\usage: ryo-faults            what broke in the last month, the newest first
    \\       ryo-faults PROGRAM    only what broke in PROGRAM
    \\       ryo-faults --lines    the same for programs to read
    \\       ryo-faults --help
    \\It reads the log of the system. File names and words in quotation marks are left out.
    \\
;

pub const Todo = union(enum) {
    help,
    lines,
    /// Empty: all.
    people: []const u8,
};

pub fn arguments(args: []const [:0]const u8) ?Todo {
    if (args.len == 0) return .{ .people = "" };
    if (args.len > 1 or args[0].len == 0) return null;
    if (std.mem.eql(u8, args[0], "--help") or std.mem.eql(u8, args[0], "-h")) return .help;
    if (std.mem.eql(u8, args[0], "--lines")) return .lines;
    return if (args[0][0] == '-') null else .{ .people = args[0] };
}

pub fn names(a: Allocator, text: []const u8) Allocator.Error![]const []const u8 {
    var out: std.ArrayList([]const u8) = .empty;
    var each = std.mem.tokenizeAny(u8, text, " \r\n");
    while (each.next()) |name| try out.append(a, name);
    return out.items;
}

/// What the system is asked: what our programs said, what broke of anybody, and which RyOS it was.
pub fn question(a: Allocator, ours: []const []const u8) Allocator.Error![]const []const u8 {
    var out: std.ArrayList([]const u8) = .empty;
    try out.appendSlice(a, &.{
        "journalctl",                                             "--quiet",                          "--no-pager",
        "--output=json",                                          "--output-fields=" ++ entry.fields, "--lines=" ++ most_lines,
        std.fmt.comptimePrint("--since=-{d}days", .{words.days}), "MESSAGE_ID=" ++ entry.crash_id,    "+",
        "SYSLOG_IDENTIFIER=" ++ entry.release_name,
    });
    // Linux keeps 15 letters of a program's name.
    for (ours, 0..) |name, i| {
        if (i == 0) try out.append(a, "+");
        try out.append(a, try std.fmt.allocPrint(a, "_COMM={s}", .{name[0..@min(name.len, 15)]}));
    }
    return out.items;
}

/// Everything there is to read, into `s`. `line_arena` is only for one line.
pub fn take(r: *Io.Reader, line_arena: *std.heap.ArenaAllocator, s: *Sum) (Allocator.Error || error{ReadFailed})!void {
    while (true) {
        const l = r.takeDelimiter('\n') catch |err| switch (err) {
            error.ReadFailed => |e| return e,
            error.StreamTooLong => {
                _ = r.discardDelimiterInclusive('\n') catch |e| switch (e) {
                    error.EndOfStream => break,
                    error.ReadFailed => |f| return f,
                };
                continue;
            },
        } orelse break;
        _ = line_arena.reset(.{ .retain_with_limit = longest_line });
        try s.add(entry.read(line_arena.allocator(), l) orelse continue);
    }
    try s.end();
}

test "the log is read to its end, also past a line that is too long or cut off" {
    var arena: std.heap.ArenaAllocator = .init(t.allocator);
    defer arena.deinit();
    var one: std.heap.ArenaAllocator = .init(t.allocator);
    defer one.deinit();
    const good = "{\"__REALTIME_TIMESTAMP\":\"5\",\"_PID\":\"8\",\"_COMM\":\"ryo-x\",\"MESSAGE\":\"no\"}\n";
    const text = good ++ "{\"a\":\"" ++ @as([2000]u8, @splat('y')) ++ "\"}\n" ++ good ++ "\n{\"__REAL";
    var from: std.testing.Reader = undefined;
    var buf: [300]u8 = undefined;
    from = .init(&buf, &.{.{ .buffer = text }});
    var s: Sum = .{ .a = arena.allocator(), .now = 10 };
    try take(&from.interface, &one, &s);
    try t.expectEqual(1, s.faults.count());
    try t.expectEqual(2, s.faults.values()[0].count);
}

test "what it is asked for" {
    try t.expect(arguments(&.{}).?.people.len == 0);
    try t.expectEqualStrings("buzz", arguments(&.{"buzz"}).?.people);
    try t.expect(arguments(&.{"--lines"}).? == .lines);
    try t.expect(arguments(&.{"--line"}) == null);
    try t.expect(arguments(&.{ "a", "b" }) == null);
    var arena: std.heap.ArenaAllocator = .init(t.allocator);
    defer arena.deinit();
    const q = try question(arena.allocator(), try names(arena.allocator(), "buzz\n\na-very-long-program-name\n"));
    try t.expectEqualStrings("_COMM=a-very-long-pro", q[q.len - 1]);
}

test {
    _ = entry;
    _ = sum;
    _ = show;
}
