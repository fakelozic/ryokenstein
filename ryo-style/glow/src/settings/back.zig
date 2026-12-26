//! What RyOS can go back to: the list that ryo-back writes for everybody to read (os/BACK.md in RyOS).

const std = @import("std");
const Allocator = std.mem.Allocator;
const Name = @import("../app.zig").Name;
const read = @import("files.zig").read;

pub const list = "/run/ryo/back";

pub const Snapshot = struct {
    number: u32,
    /// Seconds since 1970.
    at: i64,
    words: Name,
    version: Name,
    /// The next start is this one.
    next: bool,
};

/// The newest first, for the caller to free. Null: this system has no way back.
pub fn look(gpa: Allocator) ?[]const Snapshot {
    const text = read(gpa, list) orelse return null;
    defer gpa.free(text);
    return parse(gpa, text) catch null;
}

fn parse(a: Allocator, text: []const u8) ![]const Snapshot {
    var out: std.ArrayList(Snapshot) = .empty;
    errdefer out.deinit(a);
    var lines = std.mem.tokenizeScalar(u8, text, '\n');
    while (lines.next()) |l| {
        var f = std.mem.splitScalar(u8, l, '\t');
        const number = std.fmt.parseInt(u32, f.first(), 10) catch continue;
        const at = std.fmt.parseInt(i64, f.next() orelse continue, 10) catch continue;
        const words = f.next() orelse continue;
        const version = f.next() orelse "";
        try out.append(a, .{ .number = number, .at = at, .words = .of(words), .version = .of(version), .next = std.mem.eql(u8, f.next() orelse "", "next") });
    }
    return out.toOwnedSlice(a);
}

test "what ryo-back writes" {
    const t = std.testing;
    var arena: std.heap.ArenaAllocator = .init(t.allocator);
    defer arena.deinit();
    const all = try parse(arena.allocator(), "12\t1798261200\tBefore an update\t0.1.302\tnext\n9\t1798174800\tBy hand\t\t\nnonsense\n7\tsoon\tBy hand\t\t\n");
    try t.expectEqual(2, all.len);
    try t.expect(all[0].number == 12 and all[0].at == 1798261200 and all[0].next and !all[1].next);
    try t.expectEqualStrings("Before an update", all[0].words.slice());
    try t.expectEqualStrings("0.1.302", all[0].version.slice());
    try t.expectEqual(0, all[1].version.len);
    try t.expectEqual(0, (try parse(arena.allocator(), "")).len);
}
