//! An app that wants a colour or a picture from the screen: the portal's calls, and what the app gets. The bus is a pretend one, and
//! what the program for screenshots would say is said here.

const std = @import("std");
const zui = @import("zui");
const Stage = @import("notify_tests.zig").Stage;
const share = @import("share.zig");
const portal = @import("session.zig").portal;
const Way = @import("desk.zig").Way;
const wire = zui.dbus.wire;
const sys = zui.os.sys;
const t = std.testing;
const eql = std.mem.eql;

const its = "org.freedesktop.impl.portal.Screenshot";
const front = ":1.50";
const question = "/org/freedesktop/portal/desktop/request/1_70/a";

const Asks = struct { method: []const u8 = "PickColor", interactive: ?bool = null, checked: ?bool = null, from: []const u8 = front };

fn begin(s: *Stage) !void {
    var w = s.fake.signal("org.freedesktop.DBus", "/org/freedesktop/DBus", "org.freedesktop.DBus", "NameOwnerChanged", "sss");
    for ([_][]const u8{ share.front, "", front }) |v| w.string(v);
    s.fake.send(&w);
    try s.turn();
}
fn ask(s: *Stage, q: Asks) !void {
    var serial: u32 = 0;
    var w = s.fake.callFrom(q.from, portal.path, its, q.method, "ossa{sv}", &serial);
    for ([_][]const u8{ question, "org.gimp.GIMP", "wayland:x" }) |v| w.string(v);
    const a = w.beginArray(8);
    w.entry("modal", "b", true);
    w.entry("else", "s", "what");
    if (q.interactive) |v| w.entry("interactive", "b", v);
    if (q.checked) |v| w.entry("permission_store_checked", "b", v);
    w.endArray(a);
    s.fake.send(&w);
    s.answer_len = 0;
    s.app.desk.asked = .{ .what = .none };
    try s.turn();
}
fn asked(s: *Stage, way: Way, at_once: bool) !void {
    try t.expectEqual(.shoot, s.app.desk.asked.what);
    try t.expectEqual(@backingInt(way), s.app.desk.asked.value);
    try t.expectEqual(at_once, s.app.desk.asked.all == 1);
    try t.expect(s.app.grabs.now != null and s.answer_len == 0);
}
/// The program for screenshots says this, and ends.
fn said(s: *Stage, words: []const u8) !void {
    try sys.writeAll(s.app.desk.answer, words);
    ended(s);
    try s.turn();
}
fn ended(s: *Stage) void {
    sys.close(s.app.desk.answer);
    s.app.desk.answer = -1;
}
/// Whether it still wants it: a program sees that on its own end.
fn wanted(s: *Stage) !bool {
    var p = [_]std.os.linux.pollfd{.{ .fd = s.app.desk.answer, .events = 0, .revents = 0 }};
    _ = try sys.check(std.os.linux.poll(&p, 1, 0));
    return p[0].revents & std.os.linux.POLL.ERR == 0;
}
fn answer(s: *Stage) !u32 {
    const m = try s.reply();
    if (m.kind != .reply or !eql(u8, m.signature, "ua{sv}")) return error.NoAnswer;
    var r = m.body();
    return r.uint32();
}

test "a drawing program gets a colour from the screen" {
    const s = try Stage.init(.{});
    defer s.deinit();
    const app = &s.app;
    // Nobody but the portal.
    try begin(s);
    try ask(s, .{ .from = ":1.51" });
    try t.expectEqual(.failure, (try s.reply()).kind);
    try ask(s, .{});
    try asked(s, .colour, false);
    // A second one has to wait its turn.
    try ask(s, .{});
    try t.expectEqual(2, try answer(s));
    s.answer_len = 0;
    // A line can come in pieces.
    try sys.writeAll(app.desk.answer, "colour ff");
    try s.turn();
    try t.expectEqual(0, s.answer_len);
    try said(s, "8000\n");
    const m = try s.reply();
    var r = m.body();
    try t.expectEqual(0, try r.uint32());
    _ = try r.arrayEnd(8);
    try r.alignTo(8);
    try t.expectEqualStrings("color", try r.string());
    try t.expectEqualStrings("(ddd)", try r.variant());
    try r.alignTo(8);
    try t.expectEqual(1, try r.double());
    try t.expectApproxEqAbs(128.0 / 255.0, try r.double(), 1e-9);
    try t.expectEqual(0, try r.double());
    try t.expect(app.clip.items.items.len == 0 and app.notes.all.items.len == 0 and app.grabs.now == null);
}

test "an app gets a picture of the screen as a file: chosen by the person, or all of it if that was allowed" {
    const s = try Stage.init(.{});
    defer s.deinit();
    try begin(s);
    // Nobody asked the person: it chooses, whatever the app says.
    for ([_]Asks{ .{ .interactive = true, .checked = true }, .{ .interactive = false }, .{}, .{ .interactive = false, .checked = true } }, 0..) |q, i| {
        var x = q;
        x.method = "Screenshot";
        try ask(s, x);
        try asked(s, if (i == 3) .screen else .area, i == 3);
        try said(s, "file /home/me/Grab picture/100%.png\n");
        const m = try s.reply();
        var r = m.body();
        try t.expectEqual(0, try r.uint32());
        _ = try r.arrayEnd(8);
        try r.alignTo(8);
        try t.expectEqualStrings("uri", try r.string());
        _ = try r.variant();
        try t.expectEqualStrings("file:///home/me/Grab%20picture/100%25.png", try r.string());
    }
}

test "an app always hears what became of its question, whatever the program for screenshots does" {
    const s = try Stage.init(.{});
    defer s.deinit();
    try begin(s);
    const long = "file /" ++ @as([5000]u8, @splat('a'));
    for ([_]struct { []const u8, []const u8, u32 }{
        .{ "PickColor", "cancelled\n", 1 },
        // The screen is locked, the program isn't there, or it broke: nothing at all comes.
        .{ "PickColor", "", 2 },
        .{ "Screenshot", "failed\n", 2 },
        // The person went over to something else: the app doesn't get what it didn't ask for.
        .{ "PickColor", "file /a.png\n", 1 },
        .{ "Screenshot", "colour 102030\n", 1 },
        // Nonsense, and half a line.
        .{ "PickColor", "colour 12345\n", 2 },
        .{ "PickColor", "colour zzzzzz\n", 2 },
        .{ "PickColor", "colour 102030", 2 },
        .{ "Screenshot", "file a.png\n", 2 },
        .{ "Screenshot", "file \n", 2 },
        .{ "Screenshot", "\n", 2 },
        .{ "Screenshot", long, 2 },
    }) |q| {
        try ask(s, .{ .method = q[0] });
        try said(s, q[1]);
        try t.expectEqual(q[2], try answer(s));
        try t.expect(s.app.grabs.now == null);
    }
    // The app doesn't want it any more: the program hears so, and the app too.
    try ask(s, .{});
    try t.expect(try wanted(s));
    var serial: u32 = 0;
    var w = s.fake.callFrom(front, question, "org.freedesktop.impl.portal.Request", "Close", "", &serial);
    s.fake.send(&w);
    try s.turn();
    try t.expect(s.app.grabs.now == null and !try wanted(s));
    // The bus is gone in the middle of it.
    try ask(s, .{});
    try t.expect(try wanted(s));
    s.app.grabs.clear();
    try t.expect(!try wanted(s));
}
