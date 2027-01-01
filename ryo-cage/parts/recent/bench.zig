//! How long the menu of an icon waits for the files used with its app: a list of 500, as long as it gets.

const std = @import("std");
const zui = @import("zui");
const recent = @import("recent");
const sys = zui.os.sys;

pub fn main() !void {
    const gpa = std.heap.smp_allocator;
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const a = arena.allocator();
    const files = zui.os.private_file;
    const dir = try files.testing_dir.make("ryo-recent-bench");
    defer files.testing_dir.removeTree(dir.slice()) catch {};
    const block = [_:null]?[*:0]const u8{(try a.printSentinel("XDG_DATA_HOME={s}", .{dir.slice()}, 0)).ptr};
    var text: []const u8 = "";
    for (0..recent.list.most) |i| {
        const path = (try sys.Path.join(&.{ dir.slice(), try a.print("{d}.txt", .{i}) })).slice();
        try files.replace(path, "x");
        text = (try recent.list.with(a, text, .{ .path = path, .app = "folio", .exec = "folio", .when = @intCast(i * std.time.us_per_hour) })).?;
    }
    try files.replace((try sys.Path.join(&.{ dir.slice(), "recently-used.xbel" })).slice(), text);
    var took: [500]u64 = undefined;
    for (&took) |*t| {
        const from = sys.monoNs();
        const got = recent.of(gpa, a, .{ .block = &block }, .{ .id = "folio", .name = "Text Editor", .exec = "folio %F" }, 5, std.time.ns_per_s);
        t.* = sys.monoNs() - from;
        if (got.len != 5) return error.Lost;
    }
    std.mem.sort(u64, &took, {}, std.sort.asc(u64));
    var b: [200]u8 = undefined;
    try sys.writeAll(1, try std.fmt.bufPrint(&b, "500 files in the list, {d} KB. Lower is better: usual {d} us, 95 of 100 under {d} us, worst {d} us\n", .{ text.len >> 10, took[took.len / 2] / 1000, took[took.len * 95 / 100] / 1000, took[took.len - 1] / 1000 }));
}
