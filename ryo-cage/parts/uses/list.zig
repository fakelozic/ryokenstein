//! The list of who used what, and the two ways it is written down: ours, and that of WirePlumber's script (ryo/uses.lua).

const std = @import("std");
const words = @import("words.zig");
const line = @import("line");
const One = words.One;
const Device = words.Device;
const eql = std.mem.eql;

pub const List = struct {
    all: [words.most]One = undefined,
    len: usize = 0,

    pub fn items(l: *List) []One {
        return l.all[0..l.len];
    }
    pub fn find(l: *List, device: Device, app: []const u8) ?*One {
        for (l.items()) |*o| if (o.device == device and eql(u8, o.app.slice(), app)) return o;
        return null;
    }
    /// The one of this name, made if it isn't there. Null: all that are kept are in use.
    pub fn get(l: *List, device: Device, app: []const u8) ?*One {
        if (l.find(device, app)) |o| return o;
        const at = if (l.len < l.all.len) &l.all[l.len] else l.oldest() orelse return null;
        if (l.len < l.all.len) l.len += 1;
        at.* = .{ .device = device, .app = .of(app) };
        return at;
    }
    fn oldest(l: *List) ?*One {
        var got: ?*One = null;
        for (l.items()) |*o| if (!o.now and (got == null or o.last < got.?.last)) {
            got = o;
        };
        return got;
    }

    /// Ours: "camera 1767340000 obs" is a line. What can't be understood is left out.
    pub fn read(l: *List, text: []const u8) void {
        var lines = std.mem.splitScalar(u8, text, '\n');
        while (lines.next()) |one| {
            const device, const rest = std.mem.cutScalar(u8, one, ' ') orelse continue;
            const last, const app = std.mem.cutScalar(u8, rest, ' ') orelse continue;
            l.put(device, app, std.fmt.parseInt(i64, last, 10) catch continue, false);
        }
    }
    pub fn write(l: *List, w: *std.Io.Writer) std.Io.Writer.Error!void {
        for (l.items()) |*o| try w.print("{t} {d} {s}\n", .{ o.device, o.last, o.app.slice() });
    }

    /// WirePlumber's: "camera/obs=1767340000", and "now 1767340000" while it lasts.
    pub fn told(l: *List, text: []const u8) void {
        l.len = 0;
        var lines = std.mem.splitScalar(u8, text, '\n');
        while (lines.next()) |one| {
            const key, const value = std.mem.cutScalar(u8, one, '=') orelse continue;
            const device, const written = std.mem.cutScalar(u8, key, '/') orelse continue;
            var buf: [256]u8 = undefined;
            const app = unescape(written, &buf);
            const since = std.mem.cutPrefix(u8, value, "now ");
            l.put(device, app, std.fmt.parseInt(i64, since orelse value, 10) catch continue, since != null);
        }
    }
    fn put(l: *List, device: []const u8, app: []const u8, last: i64, now: bool) void {
        if (app.len == 0 or last < 0 or !std.unicode.utf8ValidateSlice(app)) return;
        const o = l.get(std.meta.stringToEnum(Device, device) orelse return, app) orelse return;
        o.last = @max(o.last, last);
        o.now = now;
    }
};

/// Letters that mean something in its file are written as others there (wp_state_save).
fn unescape(written: []const u8, buf: *[256]u8) []const u8 {
    var n: usize = 0;
    var i: usize = 0;
    while (i < written.len and n < buf.len) : (n += 1) {
        const pair = if (written[i] == '\\' and i + 1 < written.len) written[i + 1] else 0;
        buf[n] = switch (pair) {
            's' => ' ',
            'e' => '=',
            'o' => '[',
            'c' => ']',
            '\\' => '\\',
            else => written[i],
        };
        i += if (pair != 0 and buf[n] != written[i] or pair == '\\') 2 else 1;
    }
    return buf[0..n];
}

const t = std.testing;

test "ours comes back as it was written, and nonsense in it is left out" {
    var l: List = .{};
    l.read("camera 12 obs\nmicrophone 7 my app\ncamera x y\nlamp 3 a\ncamera 5\n\ncamera -4 b\ncamera 11 obs\ncamera 9 \xff\n");
    try t.expectEqual(2, l.len);
    try t.expectEqual(12, l.find(.camera, "obs").?.last);
    var buf: [200]u8 = undefined;
    var w: std.Io.Writer = .fixed(&buf);
    try l.write(&w);
    try t.expectEqualStrings("camera 12 obs\nmicrophone 7 my app\n", w.buffered());
}

test "what WirePlumber's script wrote is read" {
    var l: List = .{};
    l.told("[ryo-uses]\nmicrophone/brave=now 50\nmicrophone/org.x.Y=40\ncamera/a\\sb\\e\\oc\\c\\\\=30\ncamera/=3\nnonsense\n");
    try t.expectEqual(3, l.len);
    try t.expect(l.find(.microphone, "brave").?.now and !l.find(.microphone, "org.x.Y").?.now);
    try t.expectEqual(30, l.find(.camera, "a b=[c]\\").?.last);
    // What isn't in it any more is gone here too.
    l.told("");
    try t.expectEqual(0, l.len);
}

test "the one that used something longest ago makes room, and never one in use" {
    var l: List = .{};
    var buf: [8]u8 = undefined;
    for (0..words.most) |i| l.get(.camera, try std.fmt.bufPrint(&buf, "a{d}", .{i})).?.* = .{ .device = .camera, .app = .of(try std.fmt.bufPrint(&buf, "a{d}", .{i})), .now = i == 0, .last = @intCast(i) };
    _ = l.get(.camera, "new").?;
    try t.expectEqual(words.most, l.len);
    try t.expect(l.find(.camera, "a0") != null and l.find(.camera, "a1") == null and l.find(.camera, "new") != null);
    for (l.items()) |*o| o.now = true;
    try t.expect(l.get(.camera, "newer") == null);
}
