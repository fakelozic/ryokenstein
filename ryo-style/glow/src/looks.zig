//! How everything looks, so that nothing changes unnoticed. Each scene of the tests is a list of named parts
//! (`kit.element`). What each one looks like, and where it is, is kept as a number in looks/*.txt. A part that looks
//! different makes the tests fail, and they say which it is and where it is seen. If that was meant, it is named:
//!
//!     zig build test -Dmeant=gear,menu       those two may be different, and nothing else
//!     zig build test -Dmeant=@sound          everything in this scene (a new one, for example)
//!     zig build test -Dmeant=all
//!
//! It knows what was asked to be drawn, not how: that zui draws it well is for zui's own tests.

const std = @import("std");
const zui = @import("zui");
const sys = zui.os.sys;
const Allocator = std.mem.Allocator;
const List = zui.draw.list.List;
const Command = zui.draw.list.Command;

/// The names behind the keys of the list, while a scene is looked at.
pub const Names = struct {
    arena: std.heap.ArenaAllocator,
    all: std.AutoHashMapUnmanaged(u64, []const u8) = .empty,

    pub fn deinit(q: *Names) void {
        names = null;
        q.arena.deinit();
    }
    pub fn note(q: *Names, key: u64, name: []const u8, n: ?u64) void {
        const gpa = q.arena.allocator();
        const got = q.all.getOrPut(gpa, key) catch return;
        if (got.found_existing) return;
        // A large one is made of something else, such as a file's place, and may be another one each time.
        const own = (if (n != null and n.? < 100_000) std.fmt.allocPrint(gpa, "{s}#{d}", .{ name, n.? }) else gpa.dupe(u8, name)) catch {
            _ = q.all.remove(key);
            return;
        };
        // One word in the file.
        std.mem.replaceScalar(u8, own, ' ', '-');
        got.value_ptr.* = own;
    }
};
pub threadlocal var names: ?*Names = null;

const Part = struct {
    scene: []const u8,
    name: []const u8,
    /// Left, top, right and bottom, in pixels.
    box: [4]i32,
    look: u32,

    fn before(_: void, a: Part, b: Part) bool {
        const by_name = std.mem.order(u8, a.name, b.name);
        if (by_name != .eq) return by_name == .lt;
        const by_scene = std.mem.order(u8, a.scene, b.scene);
        if (by_scene != .eq) return by_scene == .lt;
        const by_box = std.mem.order(i32, &a.box, &b.box);
        if (by_box != .eq) return by_box == .lt;
        // Two of one name may lie on the same spot. The file has them in its own order, so this has to be said too.
        return a.look < b.look;
    }
    fn same(a: *const Part, b: *const Part) bool {
        return a.look == b.look and std.mem.eql(i32, &a.box, &b.box);
    }
    /// "gear" of "pop/gear#3".
    fn plain(q: *const Part) []const u8 {
        const from = if (std.mem.findScalar(u8, q.name, '/')) |i| i + 1 else 0;
        const rest = q.name[from..];
        return rest[0 .. std.mem.findScalar(u8, rest, '#') orelse rest.len];
    }
};

pub const Looks = struct {
    /// All of it lives as long as this.
    arena: std.heap.ArenaAllocator,
    lock: std.atomic.Mutex = .unlocked,
    parts: std.ArrayList(Part) = .empty,

    pub fn init(gpa: Allocator) Looks {
        return .{ .arena = .init(gpa) };
    }
    /// From here on this thread's names are known, for `add`.
    pub fn listen(q: *Looks, own: *Names) void {
        own.* = .{ .arena = .init(q.arena.child_allocator) };
        names = own;
    }
    pub fn deinit(q: *Looks) void {
        q.arena.deinit();
    }

    /// Takes down what a surface shows. `where` stands before the names: which surface it is.
    pub fn add(q: *Looks, scene: []const u8, where: []const u8, list: *const List, scale: zui.draw.Scale) !void {
        const known = names.?;
        while (!q.lock.tryLock()) std.atomic.spinLoopHint();
        defer q.lock.unlock();
        const a = q.arena.allocator();
        const kept = try a.dupe(u8, scene);
        var groups = list.groups();
        while (groups.next()) |g| {
            if (g.first == g.end) continue;
            var look: u64 = 0;
            var box: zui.draw.DeviceRect = .{};
            for (list.commands.items[g.first..g.end]) |*c| {
                look = hashOf(list, c, look);
                box = box.join(zui.draw.list.paintBounds(c, scale));
            }
            const name = known.all.get(g.key) orelse if (g.key == zui.draw.list.Groups.lead_key) "ground" else "unnamed";
            try q.parts.append(a, .{
                .scene = kept,
                .name = if (where.len > 0) try std.fmt.allocPrint(a, "{s}/{s}", .{ where, name }) else try a.dupe(u8, name),
                .box = .{ @intCast(box.x0), @intCast(box.y0), @intCast(box.x1), @intCast(box.y1) },
                .look = @truncate(look),
            });
        }
    }

    /// Compares with what is kept in `file`, and keeps what was meant to be different.
    pub fn check(q: *Looks, file: []const u8) !void {
        const a = q.arena.allocator();
        const folder = @import("options").looks;
        const meant = sys.Environ.of(std.testing.environ).get("RYO_MEANT") orelse "";
        const path = try sys.Path.join(&.{ folder, file });
        // Whatever is in it, "all" makes it anew.
        const before: []const Part = if (std.mem.eql(u8, meant, "all")) &.{} else before: {
            const old = zui.os.private_file.readAlloc(a, path.z(), 32 << 20, null) catch |e| break :before try broken(file, e);
            break :before read(a, old) catch |e| try broken(file, e);
        };
        std.mem.sort(Part, q.parts.items, {}, Part.before);
        var out: std.ArrayList(Part) = .empty;
        var bad: std.ArrayList(Different) = .empty;
        var i: usize = 0;
        var j: usize = 0;
        while (i < before.len or j < q.parts.items.len) {
            const was: ?*const Part = if (i < before.len) &before[i] else null;
            const is: ?*const Part = if (j < q.parts.items.len) &q.parts.items[j] else null;
            const order = if (was == null) std.math.Order.gt else if (is == null) std.math.Order.lt else sameSpot(was.?, is.?);
            if (order != .gt) i += 1;
            if (order != .lt) j += 1;
            const d: Different = .{ .was = if (order != .gt) was else null, .is = if (order != .lt) is else null };
            if (d.was != null and d.is != null and d.was.?.same(d.is.?)) {
                try out.append(a, d.is.?.*);
            } else if (d.isMeant(meant)) {
                if (d.is) |p| try out.append(a, p.*);
            } else {
                try bad.append(a, d);
                if (d.was) |p| try out.append(a, p.*);
            }
        }
        if (meant.len > 0) try write(a, path, out.items);
        if (bad.items.len == 0) return;
        try tell(a, bad.items, file);
        return error.LooksDifferent;
    }

    fn sameSpot(x: *const Part, y: *const Part) std.math.Order {
        const by_name = std.mem.order(u8, x.name, y.name);
        return if (by_name != .eq) by_name else std.mem.order(u8, x.scene, y.scene);
    }
};

fn broken(file: []const u8, e: anyerror) ![]const Part {
    std.debug.print("\nlooks/{s} can't be read ({t}). Take the last good one from git.\n", .{ file, e });
    return e;
}

const Different = struct {
    was: ?*const Part,
    is: ?*const Part,

    fn any(d: *const Different) *const Part {
        return d.is orelse d.was.?;
    }
    fn isMeant(d: *const Different, meant: []const u8) bool {
        var it = std.mem.tokenizeAny(u8, meant, ", ");
        while (it.next()) |w| {
            if (std.mem.eql(u8, w, "all")) return true;
            if (w[0] == '@') {
                if (std.mem.eql(u8, w[1..], d.any().scene)) return true;
            } else if (std.mem.eql(u8, w, d.any().plain()) or std.mem.eql(u8, w, d.any().name)) return true;
        }
        return false;
    }
    fn how(d: *const Different, b: []u8) []const u8 {
        const was = d.was orelse return "new";
        const is = d.is orelse return "gone";
        const wide = is.box[2] - is.box[0] - (was.box[2] - was.box[0]);
        const high = is.box[3] - is.box[1] - (was.box[3] - was.box[1]);
        if (wide != 0 or high != 0) return std.fmt.bufPrint(b, "size {d:>2}, {d:>2}", .{ wide, high }) catch "size";
        const x = is.box[0] - was.box[0];
        const y = is.box[1] - was.box[1];
        if (x != 0 or y != 0) return std.fmt.bufPrint(b, "moved {d}, {d}", .{ x, y }) catch "moved";
        return "drawn differently";
    }
};

/// Each part once, how it is different, and where that is seen.
fn tell(a: Allocator, all: []const Different, file: []const u8) !void {
    const Place = struct { how: []const u8, scenes: std.ArrayList(u8) = .empty, many: usize = 0 };
    var places: std.array_hash_map.String(Place) = .empty;
    var plain: std.array_hash_map.String(void) = .empty;
    for (all) |*d| {
        var b: [60]u8 = undefined;
        const name = d.any().name;
        const got = try places.getOrPut(a, name[0 .. std.mem.findScalar(u8, name, '#') orelse name.len]);
        if (!got.found_existing) got.value_ptr.* = .{ .how = try a.dupe(u8, d.how(&b)) };
        const p = got.value_ptr;
        p.many += 1;
        if (p.many <= 6) try p.scenes.print(a, "{s}{s}", .{ if (p.many > 1) ", " else "", d.any().scene });
        try plain.put(a, d.any().plain(), {});
    }
    std.debug.print("\n{s}: {d} parts look different:\n", .{ file, places.count() });
    for (places.keys(), places.values()) |name, *p| {
        std.debug.print("  {s:<28} {s:<20} {s}", .{ name, p.how, p.scenes.items });
        if (p.many > 6) std.debug.print(" and {d} more", .{p.many - 6});
        std.debug.print("\n", .{});
    }
    std.debug.print("If all of that is meant, name it: -Dmeant=", .{});
    for (plain.keys(), 0..) |name, i| std.debug.print("{s}{s}", .{ if (i > 0) "," else "", name });
    std.debug.print("\n", .{});
}

/// What a command looks like. A picture is known by its dots: where they lie and its number are others each time.
fn hashOf(list: *const List, c: *const Command, seed: u64) u64 {
    if (c.* != .image) return zui.draw.list.hashCommand(list, c, seed);
    var own = c.*;
    const image = &own.image.image;
    const dots = std.hash.Wyhash.hash(seed, std.mem.sliceAsBytes(image.pixels));
    const nothing = [_]u32{};
    image.pixels = &nothing;
    image.pixels.ptr = @ptrFromInt(@alignOf(u32));
    image.id = 0;
    return zui.draw.list.hashCommand(list, &own, dots);
}

// ── the file ─────────────────────────────────────────────────────────────────────────────────

/// A line for each look of a part, and after it the scenes it has that look in. Parts are in order, and so are scenes.
fn write(a: Allocator, path: sys.Path, parts: []const Part) !void {
    var text: std.ArrayList(u8) = .empty;
    var from: usize = 0;
    while (from < parts.len) {
        var to = from;
        while (to < parts.len and std.mem.eql(u8, parts[to].name, parts[from].name)) to += 1;
        const one = parts[from..to];
        for (one, 0..) |*p, i| {
            const first = for (one[0..i]) |*q| {
                if (q.same(p)) break false;
            } else true;
            if (!first) continue;
            try text.print(a, "{s} {d},{d},{d},{d} {x:0>8}", .{ p.name, p.box[0], p.box[1], p.box[2], p.box[3], p.look });
            for (one[i..]) |*q| if (q.same(p)) try text.print(a, " {s}", .{q.scene});
            try text.append(a, '\n');
        }
        from = to;
    }
    try zui.os.private_file.replace(path.slice(), text.items);
}

fn read(a: Allocator, text: []const u8) ![]Part {
    var out: std.ArrayList(Part) = .empty;
    var lines = std.mem.tokenizeScalar(u8, text, '\n');
    while (lines.next()) |line| {
        var words = std.mem.tokenizeScalar(u8, line, ' ');
        const name = words.next() orelse continue;
        var box: [4]i32 = undefined;
        var numbers = std.mem.splitScalar(u8, words.next() orelse return error.Broken, ',');
        for (&box) |*n| n.* = try std.fmt.parseInt(i32, numbers.next() orelse return error.Broken, 10);
        const look = try std.fmt.parseInt(u32, words.next() orelse return error.Broken, 16);
        while (words.next()) |scene| try out.append(a, .{ .scene = scene, .name = name, .box = box, .look = look });
    }
    std.mem.sort(Part, out.items, {}, Part.before);
    return out.items;
}

test "two parts of one name on the same spot are in one order, whoever comes first" {
    const box: [4]i32 = .{ 0, 0, 9, 9 };
    const one: Part = .{ .scene = "s@dark", .name = "page", .box = box, .look = 1 };
    const two: Part = .{ .scene = "s@dark", .name = "page", .box = box, .look = 2 };
    for ([_][2]Part{ .{ one, two }, .{ two, one } }) |from| {
        var parts = from;
        std.mem.sort(Part, &parts, {}, Part.before);
        try std.testing.expect(parts[0].look == 1 and parts[1].look == 2);
    }
}
