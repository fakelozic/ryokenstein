//! What the search of the desktop is told of Settings, so that it finds a switch without starting Settings: share/ryo-settings.things,
//! one line for each row that is there on every computer. What each part of a line is, is said where it is read (scout, engine/things.zig).
//!
//! The file is made from the pages themselves. A test says when it is no longer what they are:
//!
//!     zig build test-settings -Dmeant=things       writes it again
//!
//! A place is what Settings is started with: "mouse" is a page, "mouse/shake" a row on it, "shortcuts/keys.3" one of many of a kind.

const std = @import("std");
const pages = @import("pages.zig");
const search = @import("search.zig");
const state = @import("state.zig");
const Settings = state.Settings;
const Id = state.Id;
const Row = pages.Row;
const Allocator = std.mem.Allocator;

pub const Place = struct { page: pages.Page, row: ?Id = null };

pub fn placeOf(words: []const u8) ?Place {
    const at, const row = std.mem.cutScalar(u8, words, '/') orelse return .{ .page = std.meta.stringToEnum(pages.Page, words) orelse return null };
    const page = std.meta.stringToEnum(pages.Page, at) orelse return null;
    const what, const n = std.mem.cutScalar(u8, row, '.') orelse .{ row, "0" };
    return .{ .page = page, .row = .{ .what = std.meta.stringToEnum(pages.What, what) orelse return null, .n = std.fmt.parseInt(u64, n, 10) catch return null } };
}

/// Whether a row is on every computer. Devices, networks, apps and people are only on this one.
fn everywhere(r: *const Row) bool {
    if (r.label.len == 0 or r.app != null or r.face != null) return false;
    return switch (r.kind) {
        .head, .note, .network, .device, .value, .fixed => false,
        .keys => true,
        else => r.id.n == 0 and r.id.what != .site_add and r.id.what != .short_add,
    };
}

pub fn write(s: *Settings, a: Allocator, out: *std.Io.Writer) !void {
    for (std.enums.values(pages.Page)) |page| {
        const title = pages.title(page);
        const over = if (pages.parent(page)) |p| pages.title(p) else "";
        try line(out, .{ @tagName(page), title, over, "" });
        // The other words for it stand where a row leads there.
        const from = if (pages.parent(page)) |p| try pages.of(s, a, p) else &.{};
        for (from) |g| for (g.rows) |r| if (r.kind == .jump and r.kind.jump.page == page) try out.print("{s} ", .{r.words});
        try out.writeByte('\n');
        for (try pages.of(s, a, page)) |g| for (g.rows) |*r| {
            if (!everywhere(r)) continue;
            var b: [100]u8 = undefined;
            const with = if (r.id.n == 0 and r.kind != .keys) try std.fmt.bufPrint(&b, "{t}/{t}", .{ page, r.id.what }) else try std.fmt.bufPrint(&b, "{t}/{t}.{d}", .{ page, r.id.what, r.id.n });
            try line(out, .{ with, r.alone(), title, r.words });
            if (g.name.len > 0) try out.print(" {s}", .{g.name});
            switch (r.kind) {
                .choice => |c| for (c.names) |n| try out.print(" {s}", .{n}),
                .minis => |c| for (c.names) |n| try out.print(" {s}", .{n}),
                else => {},
            }
            try out.writeByte('\n');
        };
    }
}
fn line(out: *std.Io.Writer, parts: [4][]const u8) !void {
    for (parts, 0..) |p, i| {
        if (i > 0) try out.writeByte('\t');
        try out.writeAll(p);
    }
}
