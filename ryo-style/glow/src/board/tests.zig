const std = @import("std");
const zui = @import("zui");
const state = @import("state.zig");
const view = @import("view.zig");
const Shelf = @import("shelf.zig").Shelf;
const Files = @import("files.zig").Files;
const App = @import("../app.zig").App;
const Board = state.Board;
const t = std.testing;
const sys = zui.os.sys;
const private_file = zui.os.private_file;

/// Without a Desktop folder: all stays where the list is.
fn bare(dir: sys.Path) Files {
    return .{ .gpa = t.allocator, .own = dir, .desktop = null, .trash = null };
}

fn board() !Board {
    var b: Board = .{ .gpa = t.allocator, .screen = .{ 1000, 600 } };
    errdefer b.deinit();
    try b.add(1, .png, .{ 200, 100 }, .{ 300, 200 });
    try b.add(2, .jpg, .{ 100, 100 }, .{ 380, 230 });
    return b;
}

test "a new one lies around the mouse, a large one is made smaller, and none hides another" {
    var b: Board = .{ .gpa = t.allocator, .screen = .{ 1000, 600 } };
    defer b.deinit();
    try b.add(1, .png, .{ 1000, 600 }, null);
    var n = b.notes.items[0];
    try t.expectEqual([4]f32{ 300, 180, 400, 240 }, .{ n.x, n.y, n.w, n.h });
    // The same once more, at the same place.
    try b.add(2, .png, .{ 1000, 600 }, null);
    try t.expectEqual(324, b.notes.items[1].x);
    try t.expectEqual(204, b.notes.items[1].y);
    // In a corner it stays whole.
    try b.add(3, .png, .{ 100, 50 }, .{ 1000, 0 });
    n = b.notes.items[2];
    try t.expectEqual([4]f32{ 892, 8, 100, 50 }, .{ n.x, n.y, n.w, n.h });
    // One dot is large enough to be taken hold of, and a line is no picture without height.
    try b.add(4, .png, .{ 1, 1 }, .{ 500, 500 });
    try t.expectEqual(32, b.notes.items[3].w);
    try b.add(5, .png, .{ 4000, 1 }, .{ 500, 500 });
    try t.expect(b.notes.items[4].h == 1 and b.notes.items[4].w == 400);
    try t.expectEqual(5, b.picked);
}

test "a click raises it, the mouse moves it, and a hand that shakes doesn't" {
    var b = try board();
    defer b.deinit();
    b.changed = false;
    // Where both are the upper one is meant.
    try t.expectEqual(1, b.hit(360, 210).?.at);
    try t.expect(!b.press(220, 200, 1000));
    try t.expect(b.picked == 1 and b.notes.items[1].number == 1 and b.changed);
    b.changed = false;
    b.drag(221, 202);
    b.release();
    try t.expect(b.notes.items[1].x == 200 and !b.changed);
    // Too late for a double click, and then one.
    try t.expect(!b.press(220, 200, 2000));
    b.release();
    try t.expect(b.press(220, 200, 2300));
    // A third one is no second.
    try t.expect(!b.press(220, 200, 2400));
    b.drag(270, 230);
    try t.expectEqual([2]f32{ 250, 180 }, .{ b.notes.items[1].x, b.notes.items[1].y });
    // A part of it stays in reach.
    b.drag(-900, 2000);
    try t.expectEqual([2]f32{ 32 - 200, 600 - 32 }, .{ b.notes.items[1].x, b.notes.items[1].y });
    b.release();
    try t.expect(b.changed);
    b.undo();
    try t.expectEqual([2]f32{ 200, 150 }, .{ b.notes.items[1].x, b.notes.items[1].y });
    // Beside them nothing is picked.
    try t.expect(!b.press(900, 500, 3000));
    try t.expect(b.picked == null and b.grip == null);
}

test "the corners change its size, and it keeps its shape" {
    var b = try board();
    defer b.deinit();
    // 200 x 100 at 200, 150. Each corner is pulled, and the one across from it stays.
    for ([_]struct { [2]f32, [2]f32 }{ .{ .{ 200, 150 }, .{ 400, 250 } }, .{ .{ 400, 150 }, .{ 200, 250 } }, .{ .{ 200, 250 }, .{ 400, 150 } }, .{ .{ 400, 250 }, .{ 200, 150 } } }, 0..) |p, i| {
        _ = b.press(200 + 20, 150 + 20, 0);
        b.release();
        const n = &b.notes.items[1];
        _ = b.press(p[0][0], p[0][1], 5000);
        try t.expectEqual(@as(?state.Corner, @intCast(i)), b.grip.?.corner);
        const out: [2]f32 = .{ if (i & 1 != 0) 1 else -1, if (i & 2 != 0) 1 else -1 };
        b.drag(p[0][0] + out[0] * 100, p[0][1] + out[1] * 50);
        try t.expectApproxEqAbs(300, n.w, 0.01);
        try t.expectApproxEqAbs(150, n.h, 0.01);
        try t.expectApproxEqAbs(p[1][0], if (i & 1 != 0) n.x else n.x + n.w, 0.01);
        try t.expectApproxEqAbs(p[1][1], if (i & 2 != 0) n.y else n.y + n.h, 0.01);
        // Neither turned inside out nor larger than the screen.
        b.drag(p[1][0] - out[0] * 500, p[1][1] - out[1] * 500);
        try t.expectApproxEqAbs(32, n.h, 0.01);
        b.drag(p[0][0] + out[0] * 9000, p[0][1] + out[1] * 9000);
        try t.expectApproxEqAbs(1000, n.w, 0.1);
        b.release();
        b.undo();
        try t.expectEqual(200, b.notes.items[1].w);
    }
}

test "what is taken away comes back, one step after the other" {
    var b = try board();
    defer b.deinit();
    b.pick(1);
    b.remove();
    try t.expect(b.notes.items.len == 1 and b.picked == null);
    b.remove();
    try t.expectEqual(1, b.notes.items.len);
    b.pick(2);
    b.remove();
    b.undo();
    b.undo();
    try t.expect(b.notes.items.len == 2 and b.notes.items[0].number == 1);
    // Those that were put there, too.
    b.undo();
    b.undo();
    try t.expectEqual(0, b.notes.items.len);
    b.undo();
    // Many changes: the oldest are forgotten.
    for (0..100) |i| try b.add(10 + i, .png, .{ 50, 50 }, null);
    for (0..100) |_| b.undo();
    try t.expectEqual(60, b.notes.items.len);
    // It goes while it is held.
    _ = b.press(b.notes.items[3].x + 20, b.notes.items[3].y + 20, 0);
    b.forget(b.picked.?);
    b.drag(500, 500);
    b.release();
    try t.expectEqual(59, b.notes.items.len);
}

test "it is there again after a restart, and what nobody can bring back is gone" {
    const dir = try private_file.testing_dir.make("ryo-board");
    defer private_file.testing_dir.removeTree(dir.slice()) catch {};
    var b = try board();
    defer b.deinit();
    var name: [32]u8 = undefined;
    for (b.notes.items) |*n| try private_file.replace((try sys.Path.join(&.{ dir.slice(), state.fileName(&name, n.number, n.kind) })).slice(), "x");
    for ([_][]const u8{ "3.png", "ff.webp", "notes.txt", "7.txt", "me.png" }) |f| try private_file.replace((try sys.Path.join(&.{ dir.slice(), f })).slice(), "x");
    var files = bare(dir);
    defer files.deinit();
    try b.save(dir, &files);
    try t.expect(!b.changed);
    var c: Board = .{ .gpa = t.allocator };
    defer c.deinit();
    c.load(dir, &files, 1);
    try t.expectEqualSlices(state.Note, b.notes.items, c.notes.items);
    try t.expect(!c.changed);
    for ([_]struct { []const u8, bool }{ .{ "1.png", true }, .{ "2.jpg", true }, .{ "3.png", false }, .{ "ff.webp", false }, .{ "notes.txt", true }, .{ "7.txt", true }, .{ "me.png", true }, .{ "board", true } }) |f| {
        try t.expectEqual(f[1], there(dir, f[0]));
    }
    // Lines that make no sense, and one that comes twice.
    for ([_][]const u8{ "a.png", "f.webp" }) |f| try private_file.replace((try sys.Path.join(&.{ dir.slice(), f })).slice(), "x");
    try private_file.replace((try sys.Path.join(&.{ dir.slice(), "board" })).slice(), "a png 1 2 30 40\n\nhello\nb gif 1 2 3 4\nc png nan 2 3 4\nd png 1 2 0 4\ne png 1 2 3\na png 9 9 9 9\nf webp -5 2e3 30 40\n");
    var d: Board = .{ .gpa = t.allocator, .screen = .{ 800, 600 } };
    defer d.deinit();
    d.load(dir, &files, 1);
    try t.expectEqual(2, d.notes.items.len);
    // From a larger screen: a part of it is in reach, and its place isn't forgotten.
    try t.expectEqual(568, d.shown(&d.notes.items[1]).y);
    try t.expectEqual(2000, d.notes.items[1].y);
}

test "a list that is damaged or gone costs no picture: they come back" {
    const dir = try private_file.testing_dir.make("ryo-board");
    defer private_file.testing_dir.removeTree(dir.slice()) catch {};
    const png = try zui.draw.png.encode(t.allocator, 2, 1, &.{ 1, 2, 3, 255, 4, 5, 6, 255 });
    defer t.allocator.free(png);
    const lists = [_]struct { ?[]const u8, usize }{
        .{ null, 0 },
        .{ "", 0 },
        .{ "\x00\x00\x00\x00", 0 },
        // Cut off between two lines, in the middle of one, and with one in the middle that makes no sense.
        .{ "1 png 5 6 70 80\n", 1 },
        .{ "1 png 5 6 70 80\n2 pn", 1 },
        .{ "1 png 5 6 70 80\n2 png ? 6 70 80\nend\n", 1 },
        .{ "1 png 5 6 70 80\nend\n2 png 5 6 70 80\n", 1 },
    };
    for (lists) |l| {
        const list = try sys.Path.join(&.{ dir.slice(), "board" });
        for ([_][]const u8{ "1.png", "2.png", "a.png" }) |f| try private_file.replace((try sys.Path.join(&.{ dir.slice(), f })).slice(), png);
        try private_file.replace((try sys.Path.join(&.{ dir.slice(), "b.jpg" })).slice(), "not a picture");
        if (l[0]) |words| try private_file.replace(list.slice(), words) else sys.removeIfThere(list.z()) catch {};
        var b: Board = .{ .gpa = t.allocator };
        defer b.deinit();
        var files = bare(dir);
        defer files.deinit();
        b.load(dir, &files, 1);
        try t.expectEqual(3, b.notes.items.len);
        try t.expect(b.whole and b.changed);
        // The one that is still in the list lies where it lay, the others follow, and none hides another.
        if (l[1] == 1) try t.expectEqual(5, b.notes.items[0].x);
        try t.expect(b.notes.items[1].x != b.notes.items[2].x);
        for ([_]u64{ 1, 2, 10 }, b.notes.items) |number, *n| try t.expectEqual(number, n.number);
        // What can't be read is no picture, but nothing throws it away.
        try t.expect(there(dir, "b.jpg.broken") and !there(dir, "b.jpg"));
        try b.save(dir, &files);
        // Now the list is whole again, and the next start changes nothing.
        var c: Board = .{ .gpa = t.allocator };
        defer c.deinit();
        c.load(dir, &files, 1);
        try t.expectEqual(3, c.notes.items.len);
        try t.expect(c.whole and !c.changed);
        try t.expect(there(dir, "2.png") and there(dir, "b.jpg.broken"));
    }
}

test "more pictures than there is room for: those that don't come back stay in the folder" {
    const dir = try private_file.testing_dir.make("ryo-board");
    defer private_file.testing_dir.removeTree(dir.slice()) catch {};
    const png = try zui.draw.png.encode(t.allocator, 1, 1, &.{ 1, 2, 3, 255 });
    defer t.allocator.free(png);
    var name: [32]u8 = undefined;
    for (1..203) |i| try private_file.replace((try sys.Path.join(&.{ dir.slice(), try std.fmt.bufPrint(&name, "{x}.png", .{i}) })).slice(), png);
    for (0..2) |_| {
        var b: Board = .{ .gpa = t.allocator };
        defer b.deinit();
        var files = bare(dir);
        defer files.deinit();
        b.load(dir, &files, 1);
        try t.expectEqual(200, b.notes.items.len);
        try t.expect(!b.whole);
        try b.save(dir, &files);
        try t.expect(there(dir, "ca.png") and there(dir, "1.png"));
    }
}

fn there(dir: sys.Path, name: []const u8) bool {
    return if (sys.stat((sys.Path.join(&.{ dir.slice(), name }) catch return false).z(), true)) |_| true else |_| false;
}

test "drawn: each once in its own size, with a ring around the picked one" {
    const dir = try private_file.testing_dir.make("ryo-board");
    defer private_file.testing_dir.removeTree(dir.slice()) catch {};
    const gpa = t.allocator;
    var app: App = try .init(gpa, .{ .block = &[_:null]?[*:0]const u8{} });
    defer app.deinit();
    var b: Board = .{ .gpa = gpa, .screen = .{ 400, 300 } };
    defer b.deinit();
    // One is solid, the other see-through at the left.
    for ([_]u8{ 255, 0 }, 1..) |a, i| {
        var rgba: [80 * 40 * 4]u8 = undefined;
        for (0..80 * 40) |k| rgba[k * 4 ..][0..4].* = .{ 200, 40, 40, if (k % 80 < 40) a else 255 };
        const file = try zui.draw.png.encode(gpa, 80, 40, &rgba);
        defer gpa.free(file);
        var name: [32]u8 = undefined;
        try b.add(i, .png, .{ 80, 40 }, .{ 100 * @as(f32, @floatFromInt(i)), 100 });
        try private_file.replace((try sys.Path.join(&.{ dir.slice(), state.fileName(&name, i, .png) })).slice(), file);
    }
    var files = bare(dir);
    defer files.deinit();
    for ([_]u64{ 1, 2 }) |n| try t.expect(try files.bring(n, .png));
    var shelf: Shelf = .{ .gpa = gpa, .files = &files };
    defer shelf.deinit();
    var fonts = @import("../lock/fonts.zig").own();
    var ui: zui.Ui = .init(gpa, .{ .fonts = &fonts, .theme = &zui.ui.Theme.dark });
    defer ui.deinit();
    const pixels = try gpa.alloc(u32, 800 * 600);
    defer gpa.free(pixels);
    for ([_]u32{ 120, 240 }) |scale| {
        for (0..4) |i| {
            ui.refresh();
            ui.beginFrame(.{ .size = .{ 400, 300 }, .scale = .{ .per120 = scale }, .now = 1000 + i });
            view.view(&ui, &app, &b, &shelf);
            _ = try ui.endFrame();
            shelf.end();
            // As many to read as there are, and then none.
            const left: usize = if (i < 2) 2 - i else 0;
            try t.expectEqual(left, shelf.wants.items.len);
            try t.expectEqual(left > 0, shelf.step() != null);
        }
        const k = scale / 120;
        try t.expect(shelf.have.items.len == 2 and shelf.have.items[0].image.width == 80 * k);
        const w = 400 * k;
        @memset(pixels, 0);
        var canvas: zui.draw.Canvas = .init(pixels[0 .. w * 300 * k], w, 300 * k, .argb8888, .{ .per120 = scale });
        zui.draw.replay(&canvas, &ui.list, &.{.whole(w, 300 * k)}, .{ .background = .transparent });
        const at = struct {
            fn at(p: []const u32, wide: usize, x: usize, y: usize) u32 {
                return p[y * wide + x];
            }
        }.at;
        try t.expectEqual(0xffc82828, at(pixels, w, 100 * k, 100 * k));
        // Nothing lies in the see-through half, and no shadow.
        try t.expectEqual(0, at(pixels, w, 180 * k, 100 * k));
        try t.expectEqual(0xffc82828, at(pixels, w, 220 * k, 100 * k));
        // The ring is around the second one.
        try t.expect(at(pixels, w, 200 * k, 78 * k) >> 24 > 200);
        try t.expectEqual(0, at(pixels, w, 300 * k, 200 * k));
    }
    // A file that is gone: it is told, so that it isn't asked for for ever.
    try b.add(9, .webp, .{ 50, 50 }, null);
    shelf.wants.clearRetainingCapacity();
    ui.beginFrame(.{ .size = .{ 400, 300 }, .scale = .{ .per120 = 240 }, .now = 5000 });
    view.view(&ui, &app, &b, &shelf);
    _ = try ui.endFrame();
    try t.expectEqual(9, shelf.step().?.broken);
}

/// A home with a Desktop folder, and what is in it.
const Home = struct {
    root: sys.Path,
    desktop: sys.Path,
    own: sys.Path,
    env: sys.Environ = undefined,
    home: [4200:0]u8 = undefined,
    all: [2:null]?[*:0]const u8 = undefined,
    png: []const u8,

    fn init(h: *Home) !void {
        h.root = try private_file.testing_dir.make("ryo-home");
        h.desktop = try .join(&.{ h.root.slice(), "Desktop" });
        h.own = try .join(&.{ h.root.slice(), ".local/share/ryo/board" });
        h.all = .{ (try std.fmt.bufPrintSentinel(&h.home, "HOME={s}", .{h.root.slice()}, 0)).ptr, null };
        h.env = .{ .block = h.all[0..1 :null] };
        h.png = try zui.draw.png.encode(t.allocator, 2, 1, &.{ 1, 2, 3, 255, 4, 5, 6, 255 });
        try sys.makePath(h.desktop.slice(), 0o755);
        try sys.makePath(h.own.slice(), 0o700);
    }
    fn deinit(h: *Home) void {
        t.allocator.free(h.png);
        private_file.testing_dir.removeTree(h.root.slice()) catch {};
    }
    fn put(h: *Home, folder: sys.Path, name: []const u8) !void {
        try private_file.replace((try sys.Path.join(&.{ folder.slice(), name })).slice(), h.png);
    }
    fn at(h: *const Home, name: []const u8) !sys.Path {
        return .join(&.{ h.desktop.slice(), name });
    }
};
const Dots = struct {
    seen: u64 = 0,
    pub fn again(d: *Dots, number: u64) void {
        d.seen = number;
    }
};

test "a picture on the desktop is a file in the Desktop folder; taken away it is in the trash, and comes back from there" {
    var h: Home = undefined;
    try h.init();
    defer h.deinit();
    var files: Files = .init(t.allocator, h.env, h.own);
    defer files.deinit();
    var b = try board();
    defer b.deinit();
    try h.put(h.desktop, "a cat.png");
    try files.put(1, .png, null, h.png);
    // Two of the same name: neither is written over.
    try files.put(2, .jpg, "a cat.png", h.png);
    try t.expect(std.mem.startsWith(u8, files.all.get(1).?.name.slice(), "Picture 1970-01-0"));
    try t.expect(there(h.desktop, "a cat.png") and there(h.desktop, "a cat-2.png"));
    b.pick(2);
    b.remove();
    files.settle(&b);
    try t.expect(there(h.desktop, "a cat.png") and !there(h.desktop, "a cat-2.png"));
    try t.expect(there(h.root, ".local/share/Trash/files/a cat-2.png"));
    const note = try private_file.readAlloc(t.allocator, (try sys.Path.join(&.{ h.root.slice(), ".local/share/Trash/info/a cat-2.png.trashinfo" })).z(), 4096, null);
    defer t.allocator.free(note);
    try t.expect(std.mem.startsWith(u8, note, "[Trash Info]\nPath=/") and std.mem.find(u8, note, "/Desktop/a%20cat-2.png\nDeletionDate=") != null);
    b.undo();
    files.settle(&b);
    try t.expect(there(h.desktop, "a cat-2.png") and !there(h.root, ".local/share/Trash/info/a cat-2.png.trashinfo"));
    try t.expectEqual(2, b.notes.items.len);
    // Somebody empties the trash before the "Undo": there is nothing left to show.
    b.pick(2);
    b.remove();
    files.settle(&b);
    try sys.unlink((try sys.Path.join(&.{ h.root.slice(), ".local/share/Trash/files/a cat-2.png" })).z());
    b.undo();
    files.settle(&b);
    try t.expectEqual(1, b.notes.items.len);
}

test "what others do in the Desktop folder is seen: thrown away, another name, something else in it" {
    var h: Home = undefined;
    try h.init();
    defer h.deinit();
    var files: Files = .init(t.allocator, h.env, h.own);
    defer files.deinit();
    var b = try board();
    defer b.deinit();
    try files.put(1, .png, "one.png", h.png);
    try files.put(2, .jpg, "two.jpg", h.png);
    try t.expect(files.heard());
    var dots: Dots = .{};
    files.look(&b, &dots);
    try t.expect(b.notes.items.len == 2 and dots.seen == 0);
    try sys.rename((try h.at("one.png")).z(), (try h.at("50% one.png")).z());
    try private_file.replace((try h.at("two.jpg")).slice(), "another one");
    try t.expect(files.heard());
    files.look(&b, &dots);
    try t.expect(b.notes.items.len == 2 and dots.seen == 2);
    try t.expectEqualStrings("50% one.png", files.all.get(1).?.name.slice());
    try t.expect(!files.heard());
    // The names are in the list, whatever is in them.
    try b.save(h.own, &files);
    var other: Files = .init(t.allocator, h.env, h.own);
    defer other.deinit();
    try sys.unlink((try h.at("two.jpg")).z());
    try t.expect(files.heard());
    files.look(&b, &dots);
    try t.expectEqual(1, b.notes.items.len);
    // And while nobody looked: the next start doesn't show it, and throws nothing else away.
    var c: Board = .{ .gpa = t.allocator };
    defer c.deinit();
    c.load(h.own, &other, 1);
    try t.expect(c.notes.items.len == 1 and c.changed and c.whole);
    other.settle(&c);
    try t.expect(there(h.desktop, "50% one.png"));
}

test "the pictures of before 2027 move to the Desktop folder, and lie where they lay" {
    var h: Home = undefined;
    try h.init();
    defer h.deinit();
    for ([_][]const u8{ "1.png", "2.png", "3.png" }) |n| try h.put(h.own, n);
    try private_file.replace((try sys.Path.join(&.{ h.own.slice(), "board" })).slice(), "1 png 5 6 70 80\n2 png 7 8 70 80\nend\n");
    for (0..2) |round| {
        var files: Files = .init(t.allocator, h.env, h.own);
        defer files.deinit();
        var b: Board = .{ .gpa = t.allocator };
        defer b.deinit();
        b.load(h.own, &files, 1);
        try t.expect(b.notes.items.len == 2 and b.notes.items[0].x == 5 and b.notes.items[1].y == 8);
        try t.expectEqual(round == 0, b.changed);
        for ([_]u64{ 1, 2 }) |n| try t.expect(files.all.get(n).?.at == .desktop and files.path(n) != null);
        files.settle(&b);
        try t.expectEqual(2, b.notes.items.len);
        // The third had been taken away.
        for ([_][]const u8{ "1.png", "2.png", "3.png" }) |n| try t.expect(!there(h.own, n));
        try b.save(h.own, &files);
    }
    // The list is lost: what came from here comes back, and no other file of the person's is touched.
    try sys.unlink((try sys.Path.join(&.{ h.own.slice(), "board" })).z());
    try h.put(h.desktop, "holiday.png");
    var files: Files = .init(t.allocator, h.env, h.own);
    defer files.deinit();
    var b: Board = .{ .gpa = t.allocator };
    defer b.deinit();
    b.load(h.own, &files, 1);
    try t.expectEqual(2, b.notes.items.len);
    files.settle(&b);
    try t.expect(there(h.desktop, "holiday.png"));
}
