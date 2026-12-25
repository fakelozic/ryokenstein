//! Apps that lie together among the favourites: what becomes of the lists when one is put in or taken out, or when a
//! folder is taken apart. How they look is in fold.zig.

const std = @import("std");
const prefs = @import("prefs.zig");
const Allocator = std.mem.Allocator;
pub const Folder = prefs.Prefs.Folder;
pub const Kind = @import("apps").Kind;

/// A folder stands among the favourites by a name no app has.
const mark = "folder:";
/// So many letters its name may have.
pub const longest = 24;

pub fn is(id: []const u8) bool {
    return std.mem.startsWith(u8, id, mark);
}
pub fn find(list: []const Folder, id: []const u8) ?*const Folder {
    for (list) |*f| if (std.mem.eql(u8, f.id, id)) return f;
    return null;
}
/// The one an app lies in.
pub fn holding(list: []const Folder, app: []const u8) ?*const Folder {
    for (list) |*f| if (placeOf(f.apps, app) != null) return f;
    return null;
}
fn placeOf(list: []const []const u8, id: []const u8) ?usize {
    for (list, 0..) |i, k| if (std.mem.eql(u8, i, id)) return k;
    return null;
}

/// The favourites and the folders, while something in them is changed. All that is new lies in `a`, an arena.
pub const Change = struct {
    a: Allocator,
    favourites: []const []const u8,
    folders: []const Folder,

    const Error = Allocator.Error;

    /// Out of the folder it is in. One app alone needs no folder: it stands in its place.
    pub fn take(c: *Change, app: []const u8) Error!void {
        const f = (holding(c.folders, app) orelse return).*;
        const left = try cut(c.a, f.apps, app);
        if (left.len > 1) return c.put(.{ .id = f.id, .name = f.name, .apps = left });
        try c.replace(f.id, left);
        try c.drop(f.id);
    }

    /// Neither a favourite nor in a folder any more.
    pub fn without(c: *Change, app: []const u8) Error!void {
        try c.take(app);
        c.favourites = try cut(c.a, c.favourites, app);
    }

    /// At this place among the favourites, wherever it was before: an app, or a folder.
    pub fn place(c: *Change, id: []const u8, k: usize) Error!void {
        try c.without(id);
        const at = @min(k, c.favourites.len);
        c.favourites = try std.mem.concat(c.a, []const u8, &.{ c.favourites[0..at], &.{id}, c.favourites[at..] });
    }

    /// Together with `onto`: into the folder that is, or into a new one in the place of that app. Gives back the
    /// folder's id.
    pub fn join(c: *Change, app: []const u8, onto: []const u8, name: []const u8) Error![]const u8 {
        if (holding(c.folders, app)) |f| if (std.mem.eql(u8, f.id, onto)) return f.id;
        try c.without(app);
        if (find(c.folders, onto)) |f| {
            try c.put(.{ .id = f.id, .name = f.name, .apps = try std.mem.concat(c.a, []const u8, &.{ f.apps, &.{app} }) });
            return onto;
        }
        const id = try c.fresh();
        try c.replace(onto, &.{id});
        c.folders = try std.mem.concat(c.a, Folder, &.{ c.folders, &.{.{ .id = id, .name = name, .apps = try c.a.dupe([]const u8, &.{ onto, app }) }} });
        return id;
    }

    /// Its apps stand in its place again.
    pub fn apart(c: *Change, id: []const u8) Error!void {
        const f = (find(c.folders, id) orelse return).*;
        try c.replace(id, f.apps);
        try c.drop(id);
    }

    pub fn rename(c: *Change, id: []const u8, name: []const u8) Error!void {
        const f = find(c.folders, id) orelse return;
        try c.put(.{ .id = f.id, .name = name, .apps = f.apps });
    }

    fn fresh(c: *Change) Error![]const u8 {
        var n: usize = 1;
        while (true) : (n += 1) {
            const id = try std.fmt.allocPrint(c.a, mark ++ "{d}", .{n});
            if (find(c.folders, id) == null and placeOf(c.favourites, id) == null) return id;
        }
    }
    fn put(c: *Change, folder: Folder) Error!void {
        const all = try c.a.dupe(Folder, c.folders);
        for (all) |*f| if (std.mem.eql(u8, f.id, folder.id)) {
            f.* = folder;
        };
        c.folders = all;
    }
    fn drop(c: *Change, id: []const u8) Error!void {
        var all: std.ArrayList(Folder) = .empty;
        for (c.folders) |f| if (!std.mem.eql(u8, f.id, id)) try all.append(c.a, f);
        c.folders = all.items;
    }
    fn replace(c: *Change, id: []const u8, with: []const []const u8) Error!void {
        const k = placeOf(c.favourites, id) orelse return;
        c.favourites = try std.mem.concat(c.a, []const u8, &.{ c.favourites[0..k], with, c.favourites[k + 1 ..] });
    }
    fn cut(a: Allocator, list: []const []const u8, id: []const u8) Error![]const []const u8 {
        var out: std.ArrayList([]const u8) = .empty;
        for (list) |i| if (!std.mem.eql(u8, i, id)) try out.append(a, i);
        return out.items;
    }
};

fn called(k: Kind) []const u8 {
    return switch (k) {
        .games => "Games",
        .chat => "Chat",
        .internet => "Internet",
        .media => "Media",
        .graphics => "Graphics",
        .office => "Office",
        .development => "Development",
        .tools => "Tools",
        .other => "Folder",
    };
}

/// The name a folder gets by itself: what most in it are.
pub fn nameFor(kinds: []const Kind) []const u8 {
    var best: Kind = .other;
    var most: usize = 0;
    for (std.enums.values(Kind)) |k| {
        if (k == .other) continue;
        var n: usize = 0;
        for (kinds) |q| n += @intFromBool(q == k);
        if (n > most) {
            most = n;
            best = k;
        }
    }
    return called(best);
}

const t = std.testing;

fn sayAll(a: Allocator, c: *const Change) ![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    for (c.favourites) |id| {
        if (out.items.len > 0) try out.append(a, ' ');
        const f = find(c.folders, id) orelse {
            try out.appendSlice(a, id);
            continue;
        };
        try out.print(a, "{s}(", .{f.name});
        for (f.apps, 0..) |i, k| try out.print(a, "{s}{s}", .{ if (k > 0) " " else "", i });
        try out.append(a, ')');
    }
    return out.items;
}

test "into a folder, out of it, and the last one alone needs none" {
    var arena: std.heap.ArenaAllocator = .init(t.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var c: Change = .{ .a = a, .favourites = &.{ "a", "b", "c", "d" }, .folders = &.{} };
    // The folder stands where the app was that lay still.
    const id = try c.join("d", "b", "New");
    try t.expect(is(id) and !is("d"));
    try t.expectEqualStrings("a New(b d) c", try sayAll(a, &c));
    // One that was no favourite.
    try t.expectEqualStrings(id, try c.join("x", id, "nobody asks"));
    try t.expectEqualStrings("a New(b d x) c", try sayAll(a, &c));
    // A second one has another id; an app is only in one of them.
    const other = try c.join("x", "a", "Two");
    try t.expect(!std.mem.eql(u8, id, other));
    try t.expectEqualStrings("Two(a x) New(b d) c", try sayAll(a, &c));
    try t.expectEqualStrings(other, try c.join("x", other, ""));
    // Out, to a place of its own: what is left stands where the folder was.
    try c.place("d", 0);
    try t.expectEqualStrings("d Two(a x) b c", try sayAll(a, &c));
    try t.expectEqual(1, c.folders.len);
    // A folder moves as an app does, with all that is in it.
    try c.place(other, 9);
    try t.expectEqualStrings("d b c Two(a x)", try sayAll(a, &c));
    try c.rename(other, "Mine");
    try c.apart(other);
    try t.expectEqualStrings("d b c a x", try sayAll(a, &c));
    try t.expectEqual(0, c.folders.len);
    // From one folder with two into another: the first is gone.
    _ = try c.join("d", "b", "One");
    const last = try c.join("a", "x", "Two");
    _ = try c.join("d", last, "");
    try t.expectEqualStrings("b c Two(x a d)", try sayAll(a, &c));
    try c.without("x");
    try c.without("c");
    try c.without("nobody");
    try t.expectEqualStrings("b Two(a d)", try sayAll(a, &c));
}

test "a folder is called what most in it are" {
    try t.expectEqualStrings("Games", nameFor(&.{ .games, .tools, .games }));
    try t.expectEqualStrings("Folder", nameFor(&.{ .other, .other }));
    try t.expectEqualStrings("Chat", nameFor(&.{ .other, .chat }));
}
