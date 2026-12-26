//! What is said to a monitor over the cable its picture comes through (DDC/CI, by VESA): how bright it is, and how
//! bright it should be. Only the bytes; who carries them is wires.zig.

const std = @import("std");

/// Where a monitor listens on its wires, and where it says who it is (EDID).
pub const address = 0x37;
pub const about = 0x50;
/// The number of the light's setting. Every monitor has the same for it.
pub const light = 0x10;

pub const Level = struct { now: u32, most: u32 };

/// How long a monitor needs until its answer can be read, and until it hears again after a change, by the standard.
pub const thinks_ms = 40;
pub const rests_ms = 50;

const host = 0x51;
const written = 0x6e;
const answered = 0x50;

pub const Ask = [5]u8;
pub const Tell = [7]u8;
pub const Answer = [11]u8;

pub fn ask(code: u8) Ask {
    return sealed(5, .{ host, 0x82, 0x01, code });
}
pub fn tell(code: u8, to: u16) Tell {
    return sealed(7, .{ host, 0x84, 0x03, code, @intCast(to >> 8), @intCast(to & 0xff) });
}
/// The last byte is a sum over the others and the address they go to.
fn sealed(comptime n: usize, bytes: [n - 1]u8) [n]u8 {
    return bytes ++ .{sum(written, &bytes)};
}
fn sum(start: u8, bytes: []const u8) u8 {
    var s = start;
    for (bytes) |b| s ^= b;
    return s;
}

/// `NotYet`: it says that it has nothing to say. `Unknown`: it doesn't have this setting.
pub const Error = error{ NotYet, Garbled, Unknown };

pub fn read(bytes: *const Answer, code: u8) Error!Level {
    if (bytes[0] != written) return error.Garbled;
    if (bytes[1] == 0x80) return error.NotYet;
    if (sum(answered, bytes[0..10]) != bytes[10]) return error.Garbled;
    if (bytes[1] != 0x88 or bytes[2] != 0x02 or bytes[4] != code) return error.Garbled;
    if (bytes[3] != 0) return error.Unknown;
    const top = std.mem.readInt(u16, bytes[6..8], .big);
    if (top == 0) return error.Unknown;
    return .{ .now = @min(std.mem.readInt(u16, bytes[8..10], .big), top), .most = top };
}

/// What a monitor would answer, for tests.
pub fn answer(code: u8, now: u16, top: u16) Answer {
    var a: Answer = .{ written, 0x88, 0x02, 0, code, 0, @intCast(top >> 8), @intCast(top & 0xff), @intCast(now >> 8), @intCast(now & 0xff), 0 };
    a[10] = sum(answered, a[0..10]);
    return a;
}
pub const nothing: Answer = .{ written, 0x80, 0xbe } ++ @as([8]u8, @splat(0));

/// Those that say yes and then do something else. By their maker's three letters and their name; both were found by KDE.
const liars = [_]struct { []const u8, []const u8 }{ .{ "SAM", "Odyssey G5" }, .{ "SAM", "LS24D60xU" } };

/// Whether this monitor, by what it says of itself, is better left alone.
pub fn lies(edid: *const [128]u8) bool {
    const maker = std.mem.readInt(u16, edid[8..10], .big);
    var letters: [3]u8 = undefined;
    for (&letters, [_]u4{ 10, 5, 0 }) |*l, by| l.* = '@' + @as(u8, @intCast(maker >> by & 31));
    const name = nameOf(edid);
    for (liars) |l| if (std.mem.eql(u8, l[0], &letters) and std.mem.eql(u8, l[1], name)) return true;
    return false;
}
/// "BenQ GW2480L". Empty: it doesn't say.
pub fn nameOf(edid: *const [128]u8) []const u8 {
    var at: usize = 54;
    while (at + 18 <= 126) : (at += 18) {
        const d = edid[at..][0..18];
        if (d[0] != 0 or d[1] != 0 or d[2] != 0 or d[3] != 0xfc) continue;
        const text = d[5..];
        return std.mem.trimEnd(u8, text[0 .. std.mem.findScalar(u8, text, '\n') orelse text.len], " ");
    }
    return "";
}

const t = std.testing;

test "the bytes are those of the standard" {
    // As ddcutil sends them, seen on the wire.
    try t.expectEqualSlices(u8, &.{ 0x51, 0x82, 0x01, 0x10, 0xac }, &ask(light));
    try t.expectEqualSlices(u8, &.{ 0x51, 0x84, 0x03, 0x10, 0x00, 0x32, 0x9a }, &tell(light, 50));
    try t.expectEqualSlices(u8, &.{ 0x51, 0x84, 0x03, 0x10, 0x01, 0x02, 0xab }, &tell(light, 258));
}

test "an answer is read, and what isn't one is refused" {
    const good = [_]u8{ 0x6e, 0x88, 0x02, 0x00, 0x10, 0x00, 0x00, 0x64, 0x00, 0x39, 0xf9 };
    try t.expectEqual(Level{ .now = 57, .most = 100 }, try read(&good, light));
    try t.expectEqualSlices(u8, &good, &answer(light, 57, 100));
    try t.expectError(error.NotYet, read(&nothing, light));
    try t.expectError(error.Garbled, read(&@as(Answer, @splat(0)), light));
    try t.expectError(error.Garbled, read(&@as(Answer, @splat(0xff)), light));
    // The answer to another question.
    try t.expectError(error.Garbled, read(&answer(0x12, 1, 2), light));
    // One that goes to nothing can't be changed. One that is brighter than it can be is as bright as it can be.
    try t.expectError(error.Unknown, read(&answer(light, 0, 0), light));
    try t.expectEqual(Level{ .now = 80, .most = 80 }, try read(&answer(light, 200, 80), light));
    var no = good;
    no[3] = 1;
    no[10] ^= 1;
    try t.expectError(error.Unknown, read(&no, light));
    // Any one wrong bit is found.
    for (0..good.len * 8) |i| {
        var bad = good;
        bad[i / 8] ^= @as(u8, 1) << @intCast(i % 8);
        try t.expect(std.meta.isError(read(&bad, light)));
    }
}

test "who a monitor is" {
    var edid: [128]u8 = @splat(0);
    try t.expectEqualStrings("", nameOf(&edid));
    edid[8..10].* = .{ 0x4c, 0x2d };
    edid[72..90].* = [_]u8{ 0, 0, 0, 0xfc, 0 } ++ "Odyssey G5\n  ".*;
    try t.expectEqualStrings("Odyssey G5", nameOf(&edid));
    try t.expect(lies(&edid));
    edid[8] = 0x09;
    try t.expect(!lies(&edid));
}
