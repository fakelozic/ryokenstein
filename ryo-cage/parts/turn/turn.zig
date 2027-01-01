//! The next wallpaper out of a folder: which one it is, and when it is time for it.
//!
//! Every picture in the folder has its turn once before the first one comes again, in an order that looks like chance. Nothing is
//! written down for that: the pictures stand in the order of a number made from their names, and the one that is there now
//! has its number in the name of its own copy. So pictures may come and go in the folder meanwhile.

const std = @import("std");
const zui = @import("zui");
const pictures = @import("pictures");
const keep = pictures.keep;
const sys = zui.os.sys;
const linux = std.os.linux;
const Allocator = std.mem.Allocator;
const private = zui.os.private_file;

/// How a copy is called, before its number: "turn-0123456789abcdef-Name.png".
pub const mark = "turn-";
const digits = 16;
/// More than this nobody goes through. They are all in the memory at once.
const most = 20_000;
/// So many that can't be read are passed by, before it is left for another time.
const tries = 8;
/// A folder of photos has folders for its years and months, and hardly more below those.
const deepest = 6;

pub const Every = enum { hour, day, login };

/// Whether it is time. All in seconds since 1970; `last` is when the copy was made, 0 without one, and `offset` is added for the time
/// of day here. `began`: this is the first look since the person logged in.
pub fn due(every: Every, last: i64, now: i64, offset: i64, began: bool) bool {
    // The clock was set back: it isn't waited for until it has caught up.
    if (last == 0 or last > now + std.time.s_per_hour) return true;
    return switch (every) {
        .hour => now - last >= std.time.s_per_hour,
        .day => @divFloor(now + offset, std.time.s_per_day) != @divFloor(last + offset, std.time.s_per_day),
        .login => began,
    };
}

fn numberOf(name: []const u8) u64 {
    return std.hash.Wyhash.hash(0x7275_726e, name);
}
/// The number in the name of a copy. Null: it is none.
pub fn copied(name: []const u8) ?u64 {
    const rest = std.mem.cutPrefix(u8, name, mark) orelse return null;
    if (rest.len < digits or (rest.len > digits and rest[digits] != '-' and rest[digits] != '.')) return null;
    return std.fmt.parseInt(u64, rest[0..digits], 16) catch null;
}

/// The one whose number comes after `now`, and after the last one the first. Null: there is none.
pub fn after(names: []const []const u8, now: ?u64) ?[]const u8 {
    var first: ?[]const u8 = null;
    var later: ?[]const u8 = null;
    for (names) |n| {
        const at = numberOf(n);
        if (first == null or at < numberOf(first.?)) first = n;
        if (now) |x| if (at > x and (later == null or at < numberOf(later.?))) {
            later = n;
        };
    }
    return later orelse first;
}

fn picture(name: []const u8) bool {
    if (name.len == 0 or name[0] == '.') return false;
    for ([_][]const u8{ ".png", ".jpg", ".jpeg", ".webp" }) |end| if (std.ascii.endsWithIgnoreCase(name, end)) return true;
    return false;
}

const Walk = struct {
    a: Allocator,
    wants: *const fn ([]const u8) bool,
    /// Ends with the first one.
    one: bool = false,
    /// How many folders down it goes.
    down: u8 = 0,
    out: std.ArrayList([]const u8) = .empty,
    seen: usize = 0,

    /// Enough was seen: somebody may choose a whole disk.
    fn over(w: *const Walk) bool {
        return w.out.items.len == most or w.seen >= 20 * most or (w.one and w.out.items.len > 0);
    }
    fn go(w: *Walk, top: []const u8, inside: []const u8, deep: u8) anyerror!void {
        const at = try if (inside.len == 0) sys.Path.from(top) else sys.Path.join(&.{ top, inside });
        const dir = try sys.open(at.z(), .{ .ACCMODE = .RDONLY, .DIRECTORY = true, .CLOEXEC = true }, 0);
        defer sys.close(dir);
        var buf: [16384]u8 align(@alignOf(linux.dirent64)) = undefined;
        while (!w.over()) {
            const n = try sys.check(linux.getdents64(dir, &buf, buf.len));
            if (n == 0) return;
            var i: usize = 0;
            while (i < n and !w.over()) {
                const e: *align(1) const linux.dirent64 = @ptrCast(&buf[i]);
                const name = std.mem.sliceTo(@as([*:0]const u8, @ptrCast(&buf[i + @offsetOf(linux.dirent64, "name")])), 0);
                i += e.reclen;
                w.seen += 1;
                if (name.len == 0 or name[0] == '.') continue;
                const folder = w.down > deep and sys.entryKind(dir, name.ptr, e.type) == .directory;
                if (!folder and !w.wants(name)) continue;
                const whole = if (inside.len == 0) try w.a.dupe(u8, name) else try std.mem.concat(w.a, u8, &.{ inside, "/", name });
                // One that can't be looked into has nothing for us.
                if (folder) w.go(top, whole, deep + 1) catch |e_| switch (e_) {
                    error.OutOfMemory => return e_,
                    else => {},
                } else try w.out.append(w.a, whole);
            }
        }
    }
};
/// The pictures of a folder and of those in it, by where they are in it.
fn all(a: Allocator, folder: sys.Path) ![]const []const u8 {
    var w: Walk = .{ .a = a, .wants = picture, .down = deepest };
    try w.go(folder.slice(), "", 0);
    return w.out.items;
}
/// Whether there is any picture in it. Null: the folder isn't there.
pub fn any(gpa: Allocator, folder: sys.Path) ?bool {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    var w: Walk = .{ .a = arena.allocator(), .wants = picture, .down = deepest, .one = true };
    w.go(folder.slice(), "", 0) catch return null;
    return w.out.items.len > 0;
}
fn copies(a: Allocator, folder: sys.Path) []const []const u8 {
    var w: Walk = .{ .a = a, .wants = isCopy };
    w.go(folder.slice(), "", 0) catch {};
    return w.out.items;
}
fn isCopy(name: []const u8) bool {
    return copied(name) != null;
}

/// Copies the next picture of `from` into `to`, the folder of the wallpapers that are the person's own, and gives back what the copy is
/// called. Copies from before go, but for those in `used`, which are seen somewhere still.
pub fn next(gpa: Allocator, a: Allocator, from: sys.Path, to: sys.Path, used: []const []const u8) ![]const u8 {
    const names = try all(a, from);
    const before = copies(a, to);
    const last = newest(to, before);
    var now = if (last) |n| copied(n) else null;
    for (0..@min(tries, names.len)) |_| {
        const name = after(names, now) orelse break;
        const same = now == numberOf(name);
        now = numberOf(name);
        // It is the only one, and it is there: nothing is written, but that it had its turn.
        if (same) {
            _ = linux.utimensat(linux.AT.FDCWD, (try sys.Path.join(&.{ to.slice(), last.? })).z(), null, 0);
            return last.?;
        }
        const file = sys.Path.join(&.{ from.slice(), name }) catch continue;
        var b: [64]u8 = undefined;
        const copy = keep.wallpaper(gpa, file, to, std.fmt.bufPrint(&b, "{s}{x:0>16}", .{ mark, now.? }) catch unreachable) catch continue;
        const called = try a.dupe(u8, copy.slice());
        for (before) |old| {
            // The small one goes with its large one.
            const stem = old[0 .. std.mem.find(u8, old, ".small.png") orelse std.mem.findLast(u8, old, ".png") orelse continue];
            if (std.mem.startsWith(u8, called, stem)) continue;
            for (used) |u| {
                if (std.mem.startsWith(u8, u, stem)) break;
            } else sys.removeIfThere((sys.Path.join(&.{ to.slice(), old }) catch continue).z()) catch {};
        }
        return called;
    }
    return error.NoPicture;
}
/// The copy that was made last.
fn newest(to: sys.Path, names: []const []const u8) ?[]const u8 {
    var best: ?[]const u8 = null;
    var at: i128 = 0;
    for (names) |n| {
        if (std.mem.endsWith(u8, n, pictures.keep.small_end)) continue;
        const made = madeAt(sys.Path.join(&.{ to.slice(), n }) catch continue) orelse continue;
        if (best != null and made <= at) continue;
        at = made;
        best = n;
    }
    return best;
}
/// When the file there was written last, in nanoseconds since 1970. Null: there is none.
pub fn madeAt(path: sys.Path) ?i128 {
    return switch (sys.versionAt(path.z())) {
        .file => |f| f.mtime_ns,
        else => null,
    };
}

const t = std.testing;

test "each one has its turn once before the first comes again, whatever comes and goes" {
    const names = [_][]const u8{ "a.png", "b.jpg", "c.webp", "d.png", "e.png" };
    var seen: [names.len]u8 = @splat(0);
    var now: ?u64 = null;
    for (0..2 * names.len) |_| {
        const n = after(&names, now).?;
        for (names, &seen) |x, *s| if (std.mem.eql(u8, x, n)) {
            s.* += 1;
        };
        now = numberOf(n);
    }
    for (seen) |s| try t.expectEqual(2, s);
    // The one that is there now is gone from the folder: it goes on behind it.
    const gone = after(&names, null).?;
    const second = after(&names, numberOf(gone)).?;
    var rest: [names.len - 1][]const u8 = undefined;
    var k: usize = 0;
    for (names) |x| if (!std.mem.eql(u8, x, gone)) {
        rest[k] = x;
        k += 1;
    };
    try t.expectEqualStrings(second, after(&rest, numberOf(gone)).?);
    try t.expectEqual(null, after(&.{}, 3));
    try t.expectEqualStrings("a.png", after(names[0..1], numberOf("a.png")).?);
}

test "when it is time" {
    const h = std.time.s_per_hour;
    const d = std.time.s_per_day;
    const noon = 20_000 * d + 12 * h;
    for ([_]struct { Every, i64, i64, i64, bool, bool }{
        .{ .hour, noon, noon + h - 1, 0, true, false },
        .{ .hour, noon, noon + h, 0, false, true },
        .{ .day, noon, noon + 11 * h, 0, true, false },
        .{ .day, noon, noon + 12 * h, 0, false, true },
        // Midnight is where the person is.
        .{ .day, noon, noon + 11 * h, 2 * h, false, true },
        .{ .day, noon, noon + 13 * h, -2 * h, false, false },
        .{ .login, noon, noon + 90 * d, 0, false, false },
        .{ .login, noon, noon + 1, 0, true, true },
        // There was none yet, and the clock went back a year.
        .{ .login, 0, noon, 0, false, true },
        .{ .hour, noon + 365 * d, noon, 0, false, true },
        .{ .day, noon + 60, noon, 0, false, false },
    }) |c| try t.expectEqual(c[5], due(c[0], c[1], c[2], c[3], c[4]));
}

test "what a copy is called, and what is none" {
    try t.expectEqual(0x1f, copied("turn-000000000000001f-My cat.png"));
    try t.expectEqual(0x1f, copied("turn-000000000000001f.small.png"));
    for ([_][]const u8{ "turn-", "turn-1f-x.png", "turn-000000000000001fx.png", "turn-00000000000000zz-a.png", "1766590000-turn.png", "" }) |x| try t.expectEqual(null, copied(x));
}

test "a folder is gone through for real: copies are made, old ones go, and what isn't a picture is passed by" {
    const dirs = private.testing_dir;
    const dir = try dirs.make("ryo-turn");
    defer dirs.removeTree(dir.slice()) catch {};
    const from: sys.Path = try .join(&.{ dir.slice(), "photos" });
    const to: sys.Path = try .join(&.{ dir.slice(), "walls" });
    try sys.makePath(from.slice(), 0o700);
    var arena: std.heap.ArenaAllocator = .init(t.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    try t.expectError(error.NoPicture, next(t.allocator, a, from, to, &.{}));
    try t.expectEqual(false, any(t.allocator, from));
    try t.expectEqual(null, any(t.allocator, to));
    for ([_]u8{ 10, 20, 30 }, [_][]const u8{ "one.png", "two.PNG", "three.png" }) |v, n| {
        const rgba: [4 * 4 * 4]u8 = @splat(v);
        const file = try zui.draw.png.encode(t.allocator, 4, 4, &rgba);
        defer t.allocator.free(file);
        try private.replace((try sys.Path.join(&.{ from.slice(), n })).slice(), file);
    }
    // One of them is a folder further down. Hidden ones aren't looked into.
    for ([_][]const u8{ "2024/May", ".thumbs" }) |n| try sys.makePath((try sys.Path.join(&.{ from.slice(), n })).slice(), 0o700);
    try sys.rename((try sys.Path.join(&.{ from.slice(), "three.png" })).z(), (try sys.Path.join(&.{ from.slice(), "2024/May/three.png" })).z());
    for ([_][]const u8{ "broken.jpg", "words.txt", ".hidden.png", ".thumbs/small.png" }) |n| try private.replace((try sys.Path.join(&.{ from.slice(), n })).slice(), "no picture");
    // One of the person's own, which is none of our business.
    try sys.makePath(to.slice(), 0o700);
    try private.replace((try sys.Path.join(&.{ to.slice(), "1766590000-mine.png" })).slice(), "mine");

    var seen: std.StringHashMapUnmanaged(void) = .empty;
    var last: []const u8 = "";
    const kept = try next(t.allocator, a, from, to, &.{});
    try seen.put(a, kept, {});
    for (0..2) |_| {
        // The times of files are only so fine.
        sys.sleepNs(12 * std.time.ns_per_ms);
        last = try next(t.allocator, a, from, to, &.{kept});
        try t.expect(copied(last) != null and !seen.contains(last));
        try seen.put(a, last, {});
    }
    try t.expectEqual(3, seen.count());
    // The lock screen has the first one still; of the others only the newest is left, each with its small one.
    const there = copies(a, to);
    try t.expectEqual(4, there.len);
    for ([_][]const u8{ kept, last, "1766590000-mine.png" }) |n| _ = try sys.stat((try sys.Path.join(&.{ to.slice(), n })).z(), true);
    sys.sleepNs(12 * std.time.ns_per_ms);
    try t.expectEqualStrings(kept, try next(t.allocator, a, from, to, &.{}));
    try t.expectEqual(2, copies(a, to).len);
    // All but one are gone: it stays as it is, and nothing is written again.
    try sys.removeIfThere((try sys.Path.join(&.{ from.slice(), "broken.jpg" })).z());
    for ([_][]const u8{ "one.png", "two.PNG", "2024/May/three.png" }) |n| {
        if (std.ascii.eqlIgnoreCase(std.fs.path.stem(n), kept[mark.len + digits + 1 .. kept.len - 4])) continue;
        try sys.removeIfThere((try sys.Path.join(&.{ from.slice(), n })).z());
    }
    try t.expectEqual(true, any(t.allocator, from));
    const at: sys.Path = try .join(&.{ to.slice(), kept });
    try private.replace(at.slice(), "as it was");
    try t.expectEqualStrings(kept, try next(t.allocator, a, from, to, &.{}));
    try t.expectEqual(9, (try sys.stat(at.z(), true)).size);
}
