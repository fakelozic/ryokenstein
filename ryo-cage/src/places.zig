//! Where the windows of each app were last, and how large, so a new one opens like that: `~/.local/state/ryo/places.zon`.
//! It is read when a window opens and written when one closes somewhere else than before; nothing is
//! kept in memory. So whoever deletes the file (Settings, "Forget all") makes us forget.

const std = @import("std");
const zui = @import("zui");
const sys = zui.os.sys;
const private_file = zui.os.private_file;
const Allocator = std.mem.Allocator;

pub const Place = struct {
    app: []const u8,
    x: i32,
    y: i32,
    w: i32 = 0,
    h: i32 = 0,
    /// How large its app made it. By that it is known again: a new one comes in that size, whatever became of the last
    /// one. Nothing in a file from before this was kept.
    from: ?[2]i32 = null,
    /// It filled the screen.
    full: bool = false,

    fn born(a: Place) [2]i32 {
        return a.from orelse .{ a.w, a.h };
    }
    /// Another window of the same app, such as a small one with details, has its own place.
    fn alike(a: Place, b: Place) bool {
        return std.mem.eql(u8, a.app, b.app) and (near(a.w, b.w) and near(a.h, b.h) or near(a.born()[0], b.born()[0]) and near(a.born()[1], b.born()[1]));
    }
    fn same(a: Place, b: Place) bool {
        return a.x == b.x and a.y == b.y and a.w == b.w and a.h == b.h and a.full == b.full and std.meta.eql(a.born(), b.born());
    }

    fn near(a: i32, b: i32) bool {
        const most: i64 = @max(a, b);
        return (most - @min(a, b)) * 4 <= most;
    }
};

/// What a new window gets. `size`: null is as large as its app made it.
pub const Last = struct { at: [2]i32, size: ?[2]i32 = null, full: bool = false };

pub const Places = struct {
    path: sys.Path,

    /// The apps used last. The others are forgotten.
    const most = 200;
    const most_bytes = 64 << 10;

    /// Null: this person has no folder for such things.
    pub fn find(env: sys.Environ) ?Places {
        const folder = (sys.appFolder(env, "XDG_STATE_HOME", ".local/state", "ryo") catch return null) orelse return null;
        return .{ .path = sys.Path.join(&.{ folder.slice(), "places.zon" }) catch return null };
    }

    /// The last window of this app that began exactly so large: this one becomes as it was. Otherwise only the left upper
    /// corner, of one that was about so large, or of any, if there was only one. In units.
    ///
    /// Exactly, because the size says which window it is. An app that remembers the size itself comes with that, and is
    /// left alone. A picture's own window is as large as the picture: the next picture has another size.
    pub fn of(p: *const Places, gpa: Allocator, app: []const u8, size: [2]i32) ?Last {
        if (app.len == 0) return null;
        var arena: std.heap.ArenaAllocator = .init(gpa);
        defer arena.deinit();
        const new: Place = .{ .app = app, .x = 0, .y = 0, .w = size[0], .h = size[1] };
        var only: ?Place = null;
        var count: usize = 0;
        const all = p.read(arena.allocator());
        for (all) |one| if (std.mem.eql(u8, one.app, app) and std.meta.eql(one.born(), size))
            return .{ .at = .{ one.x, one.y }, .size = if (one.w > 0 and one.h > 0) .{ one.w, one.h } else null, .full = one.full };
        for (all) |one| {
            if (new.alike(one)) return .{ .at = .{ one.x, one.y } };
            if (!std.mem.eql(u8, one.app, app)) continue;
            only = one;
            count += 1;
        }
        return if (count == 1) .{ .at = .{ only.?.x, only.?.y } } else null;
    }

    pub fn keep(p: *const Places, gpa: Allocator, new: Place) void {
        if (new.app.len == 0 or new.app.len > 200) return;
        var arena: std.heap.ArenaAllocator = .init(gpa);
        defer arena.deinit();
        p.add(arena.allocator(), new) catch {};
    }

    fn add(p: *const Places, a: Allocator, new: Place) !void {
        var list: std.ArrayList(Place) = .empty;
        for (p.read(a)) |one| {
            // Nothing new: nothing to write.
            if (one.same(new) and std.mem.eql(u8, one.app, new.app)) return;
            if (!one.alike(new)) try list.append(a, one);
        }
        try list.append(a, new);
        var out: std.Io.Writer.Allocating = .init(a);
        try std.zon.stringify.serialize(list.items[list.items.len -| most..], .{}, &out.writer);
        const text = out.written();
        const name = p.path.slice();
        try sys.makePath(name[0..std.mem.findScalarLast(u8, name, '/').?], 0o700);
        try private_file.replace(name, text);
    }

    /// Lies in `a`. A file that can't be read is an empty one.
    fn read(p: *const Places, a: Allocator) []const Place {
        const text = private_file.readAlloc(a, p.path.z(), most_bytes, null) catch return &.{};
        const whole = a.dupeSentinel(u8, text, 0) catch return &.{};
        if (!zui.os.zon.readable(whole)) return &.{};
        var wrong: std.zon.parse.Diagnostics = undefined;
        return std.zon.parse.fromSlice([]const Place, .{ .gpa = a, .arena = a, .source = whole, .diagnostics = &wrong }) catch &.{};
    }
};

test "a place is kept, the newest counts, and a deleted file is forgotten" {
    const t = std.testing;
    const dir = try private_file.testing_dir.make("ryo-places");
    defer private_file.testing_dir.removeTree(dir.slice()) catch {};
    const p: Places = .{ .path = try .join(&.{ dir.slice(), "state/places.zon" }) };
    const a = t.allocator;
    const To = struct {
        var places: *const Places = undefined;
        fn keep(app: []const u8, at: [2]i32, size: [2]i32) void {
            places.keep(t.allocator, .{ .app = app, .x = at[0], .y = at[1], .w = size[0], .h = size[1] });
        }
    };
    To.places = &p;
    const keep = To.keep;
    const large = [2]i32{ 900, 600 };
    const small = [2]i32{ 300, 400 };
    try t.expectEqual(null, p.of(a, "buzz", large));
    keep("buzz", .{ 10, -20 }, large);
    keep("a \"b\"\n", .{ 1, 2 }, small);
    keep("buzz", .{ 30, 40 }, .{ 1000, 650 });
    keep("", .{ 5, 5 }, small);
    try t.expectEqual([2]i32{ 30, 40 }, p.of(a, "buzz", large).?.at);
    try t.expectEqual([2]i32{ 1, 2 }, p.of(a, "a \"b\"\n", small).?.at);
    // Its first small window has no better place; from then on each kind has its own.
    try t.expectEqual([2]i32{ 30, 40 }, p.of(a, "buzz", small).?.at);
    keep("buzz", .{ 500, 100 }, small);
    try t.expectEqual([2]i32{ 500, 100 }, p.of(a, "buzz", small).?.at);
    try t.expectEqual([2]i32{ 30, 40 }, p.of(a, "buzz", large).?.at);
    try t.expectEqual(null, p.of(a, "buzz", .{ 100, 100 }));
    var name: [32]u8 = undefined;
    for (0..Places.most) |i| keep(try std.fmt.bufPrint(&name, "app{d}", .{i}), .{ @intCast(i), 0 }, small);
    try t.expectEqual(null, p.of(a, "buzz", small));
    try t.expectEqual([2]i32{ 0, 0 }, p.of(a, "app0", small).?.at);
    // Settings empties it.
    for ([_][]const u8{ "not zon", ".{}" }) |text| {
        try private_file.replace(p.path.slice(), text);
        try t.expectEqual(null, p.of(a, "app1", small));
        keep("app1", .{ 7, 7 }, small);
        try t.expectEqual([2]i32{ 7, 7 }, p.of(a, "app1", small).?.at);
    }
    // Closed where it already was: nothing is written.
    const mine = ".{.{ .app = \"app1\", .x = 7, .y = 7, .w = 300, .h = 400 }} // as I left it";
    try private_file.replace(p.path.slice(), mine);
    keep("app1", .{ 7, 7 }, small);
    const still = try private_file.readAlloc(a, p.path.z(), 1000, null);
    defer a.free(still);
    try t.expectEqualStrings(mine, still);
}

test "a window is known again by the size its app made it" {
    const t = std.testing;
    const dir = try private_file.testing_dir.make("ryo-sizes");
    defer private_file.testing_dir.removeTree(dir.slice()) catch {};
    const p: Places = .{ .path = try .join(&.{ dir.slice(), "places.zon" }) };
    const a = t.allocator;
    p.keep(a, .{ .app = "buzz", .x = 10, .y = 20, .w = 1400, .h = 900, .from = .{ 900, 600 } });
    try t.expectEqual(Last{ .at = .{ 10, 20 }, .size = .{ 1400, 900 } }, p.of(a, "buzz", .{ 900, 600 }).?);
    // Its small window with details: only the place, and from then on its own.
    try t.expectEqual(null, p.of(a, "buzz", .{ 300, 400 }).?.size);
    p.keep(a, .{ .app = "buzz", .x = 5, .y = 6, .w = 300, .h = 400, .from = .{ 300, 400 } });
    try t.expectEqual([2]i32{ 1400, 900 }, p.of(a, "buzz", .{ 900, 600 }).?.size.?);
    // It filled the screen. What it goes back to is kept too.
    p.keep(a, .{ .app = "buzz", .x = 10, .y = 20, .w = 1400, .h = 900, .from = .{ 900, 600 }, .full = true });
    try t.expectEqual(Last{ .at = .{ 10, 20 }, .size = .{ 1400, 900 }, .full = true }, p.of(a, "buzz", .{ 900, 600 }).?);
    // An app that remembers by itself comes as large as it was, and then a little larger: one line for it, not two.
    for ([_]i32{ 1000, 1040, 1100 }) |wide| p.keep(a, .{ .app = "folio", .x = 1, .y = 1, .w = wide, .h = 700, .from = .{ wide, 700 } });
    try t.expectEqual(null, p.of(a, "folio", .{ 1000, 700 }).?.size);
    // A file from before sizes were kept is read, and what was in it stays.
    try private_file.replace(p.path.slice(), ".{.{ .app = \"tally\", .x = 7, .y = 8, .w = 300, .h = 400 }}");
    try t.expectEqual(Last{ .at = .{ 7, 8 }, .size = .{ 300, 400 } }, p.of(a, "tally", .{ 300, 400 }).?);
}
