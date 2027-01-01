//! An app that wants a colour or a picture from the screen: the portal's calls, and what the app gets. The bus is a pretend one, and
//! what the window program would say is said here.

const std = @import("std");
const zui = @import("zui");
const Stage = @import("notify_tests.zig").Stage;
const share = @import("share.zig");
const shot = @import("shot.zig");
const portal = @import("notify_portal.zig");
const wire = zui.dbus.wire;
const private_file = zui.os.private_file;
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
fn asked(s: *Stage, way: shot.Way) !void {
    try t.expectEqual(.capture, s.app.desk.asked.what);
    try t.expectEqual(@backingInt(way), s.app.desk.asked.value);
}
fn answer(s: *Stage) !u32 {
    const m = try s.reply();
    if (m.kind != .reply or !eql(u8, m.signature, "ua{sv}")) return error.NoAnswer;
    var r = m.body();
    return r.uint32();
}

test "a drawing program gets a colour from the screen, and nothing is copied" {
    const s = try Stage.init(.{});
    defer s.deinit();
    const app = &s.app;
    // Nobody but the portal.
    try begin(s);
    try ask(s, .{ .from = ":1.51" });
    try t.expectEqual(.failure, (try s.reply()).kind);
    const notes = app.notes.all.items.len;
    try ask(s, .{});
    try asked(s, .colour);
    try t.expectEqual(0, s.answer_len);
    // A second one has to wait its turn.
    try ask(s, .{});
    try t.expectEqual(2, try answer(s));
    s.answer_len = 0;
    app.shots.told(app, .{ .way = .colour, .ready = true });
    try s.turn();
    app.shots.take(app, try shot.dot(0xff8000));
    app.shots.told(app, .{});
    try s.turn();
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
    try t.expect(app.clip.items.items.len == 0 and app.notes.all.items.len == notes);

    // The person doesn't want to.
    try ask(s, .{});
    app.shots.told(app, .{ .way = .colour, .ready = true });
    try s.turn();
    app.shots.told(app, .{});
    try s.turn();
    try t.expectEqual(1, try answer(s));
    // The app doesn't want it any more: the screen goes on.
    try ask(s, .{});
    app.shots.told(app, .{ .way = .colour, .ready = true });
    try s.turn();
    var serial: u32 = 0;
    var w = s.fake.callFrom(front, question, "org.freedesktop.impl.portal.Request", "Close", "", &serial);
    s.fake.send(&w);
    try s.turn();
    try asked(s, .none);
    app.shots.told(app, .{});
    try s.turn();
    try t.expect(app.grabs.now == null);
    // The screen doesn't freeze, because it is locked: the app hears so after a while.
    try ask(s, .{});
    s.p.now += 4 * std.time.ns_per_s;
    try s.turn();
    try t.expectEqual(2, try answer(s));
    // Afterwards the person's own colours are copied again.
    app.shots.told(app, .{ .way = .colour, .ready = true });
    app.shots.take(app, try shot.dot(0x010203));
    app.shots.told(app, .{});
    try t.expectEqualStrings("#010203", app.clip.items.items[0].words);
}

test "an app gets a picture of the screen as a file: chosen by the person, or all of it if that was allowed" {
    const s = try Stage.init(.{});
    defer s.deinit();
    const app = &s.app;
    const dir = try private_file.testing_dir.make("grab picture");
    defer private_file.testing_dir.removeTree(dir.slice()) catch {};
    app.shots.folder = try .join(&.{ dir.slice(), "Screenshots" });
    if (app.shots.done.fd < 0) try app.shots.start();
    try begin(s);
    // Nobody asked the person: it chooses, whatever the app says.
    for ([_]Asks{ .{ .interactive = true, .checked = true }, .{ .interactive = false }, .{}, .{ .interactive = false, .checked = true } }, 0..) |q, i| {
        var x = q;
        x.method = "Screenshot";
        try ask(s, x);
        const way: shot.Way = if (i == 3) .screen else .area;
        try asked(s, way);
        app.desk.asked = .{ .what = .none };
        app.shots.told(app, .{ .way = way, .ready = i == 3 });
        try t.expectEqual(i == 3, app.desk.asked.what == .take);
        try s.turn();
        app.shots.take(app, try shot.sent(30, 20, false));
        app.shots.told(app, .{});
        try s.turn();
        try shot.settle(app);
        try s.turn();
        const m = try s.reply();
        var r = m.body();
        try t.expectEqual(0, try r.uint32());
        _ = try r.arrayEnd(8);
        try r.alignTo(8);
        try t.expectEqualStrings("uri", try r.string());
        _ = try r.variant();
        const uri = try r.string();
        try t.expect(std.mem.startsWith(u8, uri, "file:///") and std.mem.find(u8, uri, "grab%20picture") != null and std.mem.endsWith(u8, uri, ".png"));
    }
    try t.expect(app.clip.items.items.len == 0 and app.notes.all.items.len == 0);
    // It asked for a colour, and the person went over to an area: that is the person's picture.
    try ask(s, .{});
    app.shots.told(app, .{ .way = .colour, .ready = true });
    app.shots.told(app, .{ .way = .area, .ready = true });
    app.shots.take(app, try shot.sent(30, 20, false));
    app.shots.told(app, .{});
    try s.turn();
    try t.expectEqual(1, try answer(s));
    try shot.settle(app);
    try t.expectEqual(1, app.clip.items.items.len);
}
