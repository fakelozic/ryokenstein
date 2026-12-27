//! Pictures of the person's own as files: PNG, JPEG and WebP. The last two are read by the system's libraries, which are
//! only looked for once there is such a picture.

const std = @import("std");
const zui = @import("zui");
const png = @import("pictures").png;
const Allocator = std.mem.Allocator;

/// Its dots, from the top left corner on: red, green, blue, and how solid, not multiplied into the others.
pub const Raw = struct { width: u32, height: u32, rgba: []u8 };
/// More dots than any camera makes.
const most_dots = 120_000_000;

const turbo = zui.os.load.Library(struct {
    tjInitDecompress: *const fn () callconv(.c) ?*anyopaque,
    tjDecompressHeader3: *const fn (*anyopaque, [*]const u8, c_ulong, *c_int, *c_int, *c_int, *c_int) callconv(.c) c_int,
    tjDecompress2: *const fn (*anyopaque, [*]const u8, c_ulong, [*]u8, c_int, c_int, c_int, c_int, c_int) callconv(.c) c_int,
    tjGetErrorCode: *const fn (*anyopaque) callconv(.c) c_int,
    tjDestroy: *const fn (*anyopaque) callconv(.c) c_int,
}, "libturbojpeg.so.0");

const webp = zui.os.load.Library(struct {
    WebPGetInfo: *const fn ([*]const u8, usize, *c_int, *c_int) callconv(.c) c_int,
    WebPDecodeRGBAInto: *const fn ([*]const u8, usize, [*]u8, usize, c_int) callconv(.c) ?[*]u8,
}, "libwebp.so.7");

/// The largest file that is taken.
pub const most_file = 96 << 20;

pub const Kind = enum { png, jpg, webp };
/// Seen in the file itself: its name may say anything. Null: none of these.
pub fn kindOf(data: []const u8) ?Kind {
    if (std.mem.startsWith(u8, data, "\x89PNG")) return .png;
    if (std.mem.startsWith(u8, data, "\xff\xd8")) return .jpg;
    if (data.len > 12 and std.mem.eql(u8, data[0..4], "RIFF") and std.mem.eql(u8, data[8..12], "WEBP")) return .webp;
    return null;
}

pub fn decode(gpa: Allocator, data: []const u8) !Raw {
    const kind = kindOf(data) orelse return error.Unknown;
    if (kind == .png) {
        // Icons have a small limit of their own. A person's picture may be as large as one of the other kinds.
        const size = png.sizeOf(data) orelse return error.Corrupt;
        if (@as(u64, size[0]) * size[1] > most_dots) return error.TooLarge;
        const p = try png.decodeUpTo(gpa, data, @max(size[0], size[1]));
        return .{ .width = p.width, .height = p.height, .rgba = p.rgba };
    }
    var w: c_int = 0;
    var h: c_int = 0;
    if (kind == .jpg) {
        const l = try turbo.get();
        const t = l.tjInitDecompress() orelse return error.OutOfMemory;
        defer _ = l.tjDestroy(t);
        var a: c_int = 0;
        var b: c_int = 0;
        if (l.tjDecompressHeader3(t, data.ptr, data.len, &w, &h, &a, &b) != 0) return error.Corrupt;
        const out = try room(gpa, w, h);
        errdefer gpa.free(out);
        const as_rgba = 7;
        // A file with a small mistake still gives a picture: only a real stop counts.
        const only_warned = 0;
        if (l.tjDecompress2(t, data.ptr, data.len, out.ptr, w, 0, h, as_rgba, 0) != 0 and l.tjGetErrorCode(t) != only_warned) return error.Corrupt;
        return turned(gpa, .{ .width = @intCast(w), .height = @intCast(h), .rgba = out }, orientation(data));
    }
    const l = try webp.get();
    if (l.WebPGetInfo(data.ptr, data.len, &w, &h) == 0) return error.Corrupt;
    const out = try room(gpa, w, h);
    errdefer gpa.free(out);
    if (l.WebPDecodeRGBAInto(data.ptr, data.len, out.ptr, out.len, w * 4) == null) return error.Corrupt;
    return .{ .width = @intCast(w), .height = @intCast(h), .rgba = out };
}
fn room(gpa: Allocator, w: c_int, h: c_int) ![]u8 {
    if (w <= 0 or h <= 0 or @as(i64, w) * h > most_dots) return error.TooLarge;
    return gpa.alloc(u8, @as(usize, @intCast(w)) * @as(usize, @intCast(h)) * 4);
}

/// How the camera was held, 1 to 8 as EXIF counts. 1: upright.
fn orientation(data: []const u8) u8 {
    var i: usize = 2;
    while (i + 4 <= data.len and data[i] == 0xff) {
        const len = std.mem.readInt(u16, data[i + 2 ..][0..2], .big);
        const end = @min(data.len, i + 2 + len);
        if (data[i + 1] == 0xda) return 1;
        const p = data[@min(end, i + 4)..end];
        i = end;
        if (p.len < 14 or !std.mem.startsWith(u8, p, "Exif\x00\x00")) continue;
        const x = p[6..];
        const order: std.lang.Endian = if (x[0] == 'I') .little else .big;
        const at = std.mem.readInt(u32, x[4..8], order);
        if (at > x.len or x.len - at < 2) return 1;
        const n = std.mem.readInt(u16, x[at..][0..2], order);
        for (0..n) |k| {
            const e = at + 2 + k * 12;
            if (e + 12 > x.len) return 1;
            if (std.mem.readInt(u16, x[e..][0..2], order) != 0x112) continue;
            const v = std.mem.readInt(u16, x[e + 8 ..][0..2], order);
            return if (v >= 1 and v <= 8) @intCast(v) else 1;
        }
        return 1;
    }
    return 1;
}
fn turned(gpa: Allocator, p: Raw, how: u8) !Raw {
    if (how == 1) return p;
    errdefer gpa.free(p.rgba);
    const side = how >= 5;
    const w = if (side) p.height else p.width;
    const h = if (side) p.width else p.height;
    const out = try gpa.alloc(u8, p.rgba.len);
    for (0..h) |y| for (0..w) |x| {
        const mx = p.width - 1;
        const my = p.height - 1;
        const from: [2]usize = switch (how) {
            2 => .{ mx - x, y },
            3 => .{ mx - x, my - y },
            4 => .{ x, my - y },
            5 => .{ y, x },
            6 => .{ y, my - x },
            7 => .{ mx - y, my - x },
            8 => .{ mx - y, x },
            else => .{ x, y },
        };
        @memcpy(out[(y * w + x) * 4 ..][0..4], p.rgba[(from[1] * p.width + from[0]) * 4 ..][0..4]);
    };
    gpa.free(p.rgba);
    return .{ .width = w, .height = h, .rgba = out };
}

const t_ = std.testing;

test "a photo whose end is missing is taken, one without a picture in it isn't" {
    const hex =
        "ffd8ffe000104a46494600010100000100010000ffdb00430050373c463c32504641465a55505f78c882786e6e78f5afb991c8ffffffff" ++
        "ffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffc0000b080020002001011100ffc4001800000301" ++
        "010000000000000000000000000103040205ffc4001f10000201030501000000000000000000000001021321310304113281a1ffda0008" ++
        "010100003f0096361f1b0e8d87c6c73a9b96380d452c26594dcb1c06a2961325ebe8";
    var buf: [hex.len / 2]u8 = undefined;
    const data = try std.fmt.hexToBytes(&buf, hex);
    _ = turbo.get() catch return error.SkipZigTest;
    const p = try decode(t_.allocator, data);
    defer t_.allocator.free(p.rgba);
    try t_.expect(p.width == 32 and p.height == 32);
    try t_.expectError(error.Corrupt, decode(t_.allocator, data[0..80]));
}

test "a PNG may be wider than an icon ever is, but not without end" {
    const w = 5118;
    const rgba = try t_.allocator.alloc(u8, w * 3 * 4);
    defer t_.allocator.free(rgba);
    @memset(rgba, 200);
    const file = try @import("pictures").write.encode(t_.allocator, t_.allocator, w, 3, rgba, false);
    defer t_.allocator.free(file);
    const p = try decode(t_.allocator, file);
    defer t_.allocator.free(p.rgba);
    try t_.expect(p.width == w and p.height == 3 and p.rgba[p.rgba.len - 1] == 200);
    // It only says that it is huge: refused before any room is made for it.
    std.mem.writeInt(u32, file[16..20], 200_000, .big);
    std.mem.writeInt(u32, file[20..24], 200_000, .big);
    try t_.expectError(error.TooLarge, decode(t_.allocator, file));
    try t_.expectError(error.Corrupt, decode(t_.allocator, file[0..20]));
}

test "a photo is turned the way it was taken" {
    const tiff = "II*\x00\x08\x00\x00\x00\x01\x00\x12\x01\x03\x00\x01\x00\x00\x00\x06\x00\x00\x00\x00\x00\x00\x00";
    try t_.expectEqual(6, orientation("\xff\xd8\xff\xe1\x00\x22Exif\x00\x00" ++ tiff ++ "\xff\xda\x00\x02"));
    try t_.expectEqual(1, orientation("\xff\xd8\xff\xda\x00\x02"));
    try t_.expectEqual(1, orientation("\xff\xd8\xff\xe1\x00\x10Exif\x00\x00II*\x00"));
    // Two dots beside each other, taken with the camera on its side: now above each other.
    const p: Raw = .{ .width = 2, .height = 1, .rgba = try t_.allocator.dupe(u8, &.{ 1, 1, 1, 1, 2, 2, 2, 2 }) };
    const q = try turned(t_.allocator, p, 6);
    defer t_.allocator.free(q.rgba);
    try t_.expect(q.width == 1 and q.height == 2 and q.rgba[0] == 1 and q.rgba[4] == 2);
    const r = try turned(t_.allocator, .{ .width = 2, .height = 1, .rgba = try t_.allocator.dupe(u8, &.{ 1, 1, 1, 1, 2, 2, 2, 2 }) }, 8);
    defer t_.allocator.free(r.rgba);
    try t_.expect(r.rgba[0] == 2);
}
