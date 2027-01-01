//! A Windows icon, as websites have them ("favicon.ico"): several sizes of one picture in a file. The largest is taken. It is
//! a PNG, or rows of dots from the bottom up; the kinds with few colours, from before 2001, are left out.

const std = @import("std");
const png = @import("png.zig");

pub const head = "\x00\x00\x01\x00";

/// `side`: how wide and high it may be at most.
pub fn decode(gpa: std.mem.Allocator, data: []const u8, side: u32) png.Error!png.Picture {
    if (data.len < 6 or !std.mem.startsWith(u8, data, head)) return error.Corrupt;
    var best: ?[]const u8 = null;
    var wide: u32 = 0;
    for (0..std.mem.readInt(u16, data[4..6], .little)) |i| {
        const at = 6 + 16 * i;
        if (at + 16 > data.len) break;
        const e = data[at..][0..16];
        // 256 has no room in a byte: it is 0.
        const w: u32 = if (e[0] == 0) 256 else e[0];
        const len = std.mem.readInt(u32, e[8..12], .little);
        const from = std.mem.readInt(u32, e[12..16], .little);
        if (from > data.len or len > data.len - from or w <= wide) continue;
        const one = data[from..][0..len];
        if (!std.mem.startsWith(u8, one, "\x89PNG") and bitmap(one) == null) continue;
        best = one;
        wide = w;
    }
    const one = best orelse return error.Corrupt;
    if (std.mem.startsWith(u8, one, "\x89PNG")) return png.decodeUpTo(gpa, one, side);
    const size = bitmap(one).?;
    if (size[0] > side or size[1] > side) return error.TooLarge;
    const row = @as(usize, size[0]) * 4;
    const rgba = try gpa.alloc(u8, row * size[1]);
    var shown = false;
    for (0..size[1]) |y| for (0..size[0]) |x| {
        const p = one[start + (size[1] - 1 - y) * row + x * 4 ..][0..4];
        rgba[y * row + x * 4 ..][0..4].* = .{ p[2], p[1], p[0], p[3] };
        shown = shown or p[3] != 0;
    };
    // Some never say how see-through a dot is, and mean that none is.
    if (!shown) for (0..rgba.len / 4) |i| {
        rgba[i * 4 + 3] = 255;
    };
    return .{ .width = size[0], .height = size[1], .rgba = rgba };
}

const start = 40;
/// How wide and high, if it is one with four bytes for each dot. Its height counts twice: a mask follows, which these don't need.
fn bitmap(one: []const u8) ?[2]u32 {
    if (one.len < start or std.mem.readInt(u32, one[0..4], .little) != start) return null;
    const w = std.mem.readInt(u32, one[4..8], .little);
    const h = std.mem.readInt(u32, one[8..12], .little) / 2;
    if (std.mem.readInt(u16, one[14..16], .little) != 32 or std.mem.readInt(u32, one[16..20], .little) != 0) return null;
    if (w == 0 or h == 0 or w > 1024 or h > 1024 or one.len - start < @as(usize, w) * h * 4) return null;
    return .{ w, h };
}

const t = std.testing;

/// An icon with one picture of `w` × 2 dots: the lower row red, the upper one see-through and blue.
fn sample(out: []u8, w: u8) []u8 {
    @memset(out, 0);
    const len = start + @as(usize, w) * 8;
    out[2] = 1;
    out[4] = 1;
    out[6] = w;
    out[7] = 2;
    std.mem.writeInt(u32, out[14..18], @intCast(len), .little);
    std.mem.writeInt(u32, out[18..22], 22, .little);
    const b = out[22..];
    std.mem.writeInt(u32, b[0..4], start, .little);
    std.mem.writeInt(u32, b[4..8], w, .little);
    std.mem.writeInt(u32, b[8..12], 4, .little);
    std.mem.writeInt(u16, b[14..16], 32, .little);
    for (0..w) |x| {
        b[start + x * 4 ..][0..4].* = .{ 0, 0, 255, 255 };
        b[start + (w + x) * 4 ..][0..4].* = .{ 255, 0, 0, 7 };
    }
    return out[0 .. 22 + len];
}

test "the picture in an icon stands the right way up, and half an icon is none" {
    var b: [200]u8 = undefined;
    const all = sample(&b, 3);
    const p = try decode(t.allocator, all, 256);
    defer t.allocator.free(p.rgba);
    try t.expectEqual(3, p.width);
    try t.expectEqual(2, p.height);
    try t.expectEqualSlices(u8, &.{ 0, 0, 255, 7 }, p.rgba[0..4]);
    try t.expectEqualSlices(u8, &.{ 255, 0, 0, 255 }, p.rgba[12..16]);
    for (0..all.len) |n| try t.expectError(error.Corrupt, decode(t.allocator, all[0..n], 256));
    try t.expectError(error.TooLarge, decode(t.allocator, all, 2));
    // Nonsense in any one place: never more than a wrong picture.
    for (0..all.len) |i| for ([_]u8{ 0, 1, 127, 255 }) |v| {
        const was = all[i];
        all[i] = v;
        defer all[i] = was;
        if (decode(t.allocator, all, 256)) |q| t.allocator.free(q.rgba) else |_| {}
    };
}
