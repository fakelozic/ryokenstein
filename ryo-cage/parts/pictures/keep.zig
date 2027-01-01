//! Pictures of a person's own that are kept: a wallpaper as a copy no larger than a large screen needs, with a small one beside it to
//! look at, and a person's own picture as a small square. What it was made from stays as it is.

const std = @import("std");
const zui = @import("zui");
const png = @import("png.zig");
const quick = @import("write.zig");
const photo = @import("photo.zig");
const sys = zui.os.sys;
const private_file = zui.os.private_file;
const Allocator = std.mem.Allocator;

pub const small_end = ".small.png";
pub const small: [2]u32 = .{ 512, 320 };
pub const largest: [2]u32 = .{ 3840, 2400 };
/// A person's picture is kept square, with so many dots each way: more than it is ever shown with, and few enough for the
/// service that hands it on, which takes a megabyte.
pub const face_side = 384;

/// Copies a picture into the folder `to` as "BEFORE-its name.png", and gives that back.
pub fn wallpaper(gpa: Allocator, from: sys.Path, to: sys.Path, before: []const u8) !sys.Path {
    var p = try read(gpa, from);
    defer gpa.free(p.rgba);
    try sys.makePath(to.slice(), 0o700);
    const base = std.fs.path.stem(from.slice());
    var short = base[0..@min(base.len, 120)];
    while (short.len > 0 and !std.unicode.utf8ValidateSlice(short)) short = short[0 .. short.len - 1];
    var b: [220]u8 = undefined;
    const name = try std.fmt.bufPrint(&b, "{s}-{s}", .{ before, short });
    // The small one first: whoever finds the large one finds both.
    try write(gpa, &p, small, to, name, small_end, true);
    try write(gpa, &p, largest, to, name, ".png", false);
    var out: [230]u8 = undefined;
    return .from(try std.fmt.bufPrint(&out, "{s}.png", .{name}));
}
/// The same for a person's own picture, which has no other name.
pub fn face(gpa: Allocator, from: sys.Path, to: sys.Path, name: []const u8) !sys.Path {
    var p = try read(gpa, from);
    defer gpa.free(p.rgba);
    try sys.makePath(to.slice(), 0o700);
    try write(gpa, &p, .{ face_side, face_side }, to, name, ".png", true);
    var out: [230]u8 = undefined;
    return .from(try std.fmt.bufPrint(&out, "{s}.png", .{name}));
}
fn read(gpa: Allocator, from: sys.Path) !photo.Raw {
    const data = try private_file.readAlloc(gpa, from.z(), photo.most_file, null);
    defer gpa.free(data);
    return photo.decode(gpa, data);
}

fn write(gpa: Allocator, p: *const photo.Raw, most: [2]u32, to: sys.Path, name: []const u8, end: []const u8, fill: bool) !void {
    var w = p.width;
    var h = p.height;
    if (fill) {
        w = most[0];
        h = most[1];
    } else if (w > most[0] or h > most[1]) {
        // Large enough to fill the largest screen, and no larger.
        const k = @max(@as(f64, @floatFromInt(most[0])) / @as(f64, @floatFromInt(w)), @as(f64, @floatFromInt(most[1])) / @as(f64, @floatFromInt(h)));
        if (k < 1) {
            w = @max(1, @as(u32, @intFromFloat(@round(@as(f64, @floatFromInt(w)) * k))));
            h = @max(1, @as(u32, @intFromFloat(@round(@as(f64, @floatFromInt(h)) * k))));
        }
    }
    // A very wide one loses its ends: png.zig reads no more than this.
    w = @min(w, 4096);
    h = @min(h, 4096);
    const pixels = try gpa.alloc(u32, @as(usize, w) * h);
    defer gpa.free(pixels);
    cover(p.rgba, p.width, p.height, pixels, w, h);
    // From how pictures are drawn to how PNG has them.
    for (pixels) |*q| q.* = std.mem.nativeToBig(u32, q.* << 8 | 0xff);
    // The writer for pictures of the screen: a tenth of a second for the largest, and hardly larger than what zui's own
    // makes of it in ten.
    const file = try quick.encode(gpa, gpa, w, h, std.mem.sliceAsBytes(pixels), true);
    defer gpa.free(file);
    var b: [260]u8 = undefined;
    const at = try sys.Path.join(&.{ to.slice(), try std.fmt.bufPrint(&b, "{s}{s}", .{ name, end }) });
    try private_file.replace(at.slice(), file);
}

/// Fills `out` with the middle of a picture, each dot the mean of what lies under it.
pub fn cover(rgba: []const u8, sw: u32, sh: u32, out: []u32, w: u32, h: u32) void {
    const f = struct {
        fn of(v: anytype) f64 {
            return @floatFromInt(v);
        }
    }.of;
    const step = @min(f(sw) / f(w), f(sh) / f(h));
    const x0 = (f(sw) - step * f(w)) / 2;
    const y0 = (f(sh) - step * f(h)) / 2;
    for (0..h) |y| {
        const top = y0 + step * f(y);
        const y1: usize = @min(sh - 1, @as(usize, @intFromFloat(@max(0, top))));
        const y2: usize = @min(sh, @max(y1 + 1, @as(usize, @intFromFloat(@max(0, top + step)))));
        for (0..w) |x| {
            const from = x0 + step * f(x);
            const x1: usize = @min(sw - 1, @as(usize, @intFromFloat(@max(0, from))));
            const x2: usize = @min(sw, @max(x1 + 1, @as(usize, @intFromFloat(@max(0, from + step)))));
            var sum: [3]u64 = .{ 0, 0, 0 };
            for (y1..y2) |j| for (x1..x2) |i| {
                const p = rgba[(j * sw + i) * 4 ..][0..4];
                // What is clear in it lies over black.
                for (&sum, p[0..3]) |*s, c| s.* += @as(u32, c) * p[3] / 255;
            };
            const n = (y2 - y1) * (x2 - x1);
            var v: u32 = 0xff;
            for (sum) |s| v = v << 8 | @as(u32, @intCast((s + n / 2) / n));
            out[y * w + x] = v;
        }
    }
}

const t_ = std.testing;

test "a copy is no larger than a large screen, has a small one beside it, and its name can be read" {
    const dirs = private_file.testing_dir;
    const dir = try dirs.make("ryo-keep");
    defer dirs.removeTree(dir.slice()) catch {};
    var long: [200]u8 = undefined;
    const many: [64][2]u8 = @splat("ö".*);
    const to = try sys.Path.join(&.{ dir.slice(), "kept" });
    // So wide that its name, cut in the middle of a letter, would be the harder part.
    const w = 4800;
    const h = 3000;
    const rgba = try t_.allocator.alloc(u8, w * h * 4);
    defer t_.allocator.free(rgba);
    @memset(rgba, 90);
    const file = try quick.encode(t_.allocator, t_.allocator, w, h, rgba, true);
    defer t_.allocator.free(file);
    const from = try sys.Path.join(&.{ dir.slice(), try std.fmt.bufPrint(&long, "x{s}.png", .{std.mem.asBytes(&many)}) });
    try private_file.replace(from.slice(), file);
    const name = try wallpaper(t_.allocator, from, to, "7");
    try t_.expect(std.mem.startsWith(u8, name.slice(), "7-xö") and std.unicode.utf8ValidateSlice(name.slice()) and name.slice().len <= 2 + 120 + 4);
    for ([_][]const u8{ ".png", small_end }, [_][2]u32{ largest, small }) |end, size| {
        var b: [300]u8 = undefined;
        const at = try sys.Path.join(&.{ to.slice(), try std.fmt.bufPrint(&b, "{s}{s}", .{ name.slice()[0 .. name.slice().len - 4], end }) });
        const data = try private_file.readAlloc(t_.allocator, at.z(), 1 << 24, null);
        defer t_.allocator.free(data);
        var got = try png.decode(t_.allocator, data);
        defer got.deinit(t_.allocator);
        try t_.expectEqual(size, [2]u32{ got.width, got.height });
    }
    try t_.expectEqualStrings("12.png", (try face(t_.allocator, from, to, "12")).slice());
    try private_file.replace(from.slice(), "no picture");
    try t_.expectError(error.Unknown, wallpaper(t_.allocator, from, to, "8"));
}
