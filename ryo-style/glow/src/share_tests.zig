//! An app that wants to show the screen: the portal's calls, the question, what the app gets, and how it ends. The bus is
//! a pretend one, and nobody films: what ryo-cast would say is said here.

const std = @import("std");
const zui = @import("zui");
const Stage = @import("notify_tests.zig").Stage;
const share = @import("share.zig");
const portal = @import("session.zig").portal;
const wire = zui.dbus.wire;
const t = std.testing;
const eql = std.mem.eql;

const its = "org.freedesktop.impl.portal.ScreenCast";
const session_name = "org.freedesktop.impl.portal.Session";
const request_name = "org.freedesktop.impl.portal.Request";
const front = ":1.50";
const base = "/org/freedesktop/portal/desktop/";
const question = base ++ "request/1_70/a";

const Data = struct { number: u32, whole: bool, app: []const u8 = "", title: []const u8 = "" };
const Wants = struct { types: u32 = 3, cursor: u32 = 2, persist: u32 = 0, data: ?Data = null, from: []const u8 = front };

/// The portal is there.
fn begin(s: *Stage) !void {
    var w = s.fake.signal("org.freedesktop.DBus", "/org/freedesktop/DBus", "org.freedesktop.DBus", "NameOwnerChanged", "sss");
    for ([_][]const u8{ share.front, "", front }) |v| w.string(v);
    s.fake.send(&w);
    try s.turn();
    s.told.clearRetainingCapacity();
}
fn open(s: *Stage, path: []const u8, app: []const u8, from: []const u8) !wire.Message {
    var serial: u32 = 0;
    var w = s.fake.callFrom(from, portal.path, its, "CreateSession", "oosa{sv}", &serial);
    for ([_][]const u8{ question, path, app }) |v| w.string(v);
    w.endArray(w.beginArray(8));
    s.fake.send(&w);
    s.answer_len = 0;
    try s.turn();
    return s.reply();
}
fn select(s: *Stage, path: []const u8, app: []const u8, q: Wants) !wire.Message {
    var serial: u32 = 0;
    var w = s.fake.callFrom(q.from, portal.path, its, "SelectSources", "oosa{sv}", &serial);
    for ([_][]const u8{ question, path, app }) |v| w.string(v);
    const a = w.beginArray(8);
    w.entry("types", "u", q.types);
    w.entry("multiple", "b", true);
    w.entry("cursor_mode", "u", q.cursor);
    w.entry("persist_mode", "u", q.persist);
    if (q.data) |d| {
        w.beginStruct();
        w.string("restore_data");
        w.variant("(suv)");
        w.beginStruct();
        w.string("ryo");
        w.uint32(1);
        w.variant("(ubss)");
        w.beginStruct();
        w.uint32(d.number);
        w.boolean(d.whole);
        w.string(d.app);
        w.string(d.title);
    }
    w.endArray(a);
    s.fake.send(&w);
    s.answer_len = 0;
    try s.turn();
    return s.reply();
}
/// Its answer comes later, or never.
fn start(s: *Stage, path: []const u8, app: []const u8) !void {
    var serial: u32 = 0;
    var w = s.fake.callFrom(front, portal.path, its, "Start", "oossa{sv}", &serial);
    for ([_][]const u8{ question, path, app, "" }) |v| w.string(v);
    w.endArray(w.beginArray(8));
    s.fake.send(&w);
    s.answer_len = 0;
    try s.turn();
}
/// All three, for one app.
fn wants(s: *Stage, path: []const u8, app: []const u8, q: Wants) !*share.Share {
    try t.expectEqual(0, try number(try open(s, path, app, front)));
    try t.expectEqual(0, try number(try select(s, path, app, q)));
    try start(s, path, app);
    const all = s.app.shares.all.items;
    return all[all.len - 1];
}
fn number(m: wire.Message) !u32 {
    if (m.kind != .reply or !eql(u8, m.signature, "ua{sv}")) return error.NoAnswer;
    var r = m.body();
    return r.uint32();
}
fn usedAt(s: *Stage, window: u32) u64 {
    for (s.app.desk.windows.items) |*w| if (w.number == window) return w.used;
    return 0;
}
/// What ryo-cast says.
fn said(s: *Stage, q: *share.Share, words: []const u8) !void {
    try q.job.said.appendSlice(s.app.gpa, words);
    s.answer_len = 0;
    try s.turn();
}

const Film = struct { node: u32 = 0, serial: u64 = 0, kind: u32 = 0, size: [2]i32 = .{ 0, 0 }, at: ?[2]i32 = null, persist: u32 = 9, data: ?Data = null };
/// What the app got.
fn film(m: wire.Message) !Film {
    try t.expectEqual(0, try number(m));
    var f: Film = .{};
    var r = m.body();
    _ = try r.uint32();
    const end = try r.arrayEnd(8);
    while (r.pos < end) {
        try r.alignTo(8);
        const key = try r.string();
        const sig = try r.variant();
        if (eql(u8, key, "persist_mode")) f.persist = try r.uint32() else if (eql(u8, key, "restore_data")) {
            try t.expectEqualStrings("(suv)", sig);
            try r.alignTo(8);
            try t.expectEqualStrings("ryo", try r.string());
            try t.expectEqual(1, try r.uint32());
            try t.expectEqualStrings("(ubss)", try r.variant());
            try r.alignTo(8);
            f.data = .{ .number = try r.uint32(), .whole = try r.boolean(), .app = try r.string(), .title = try r.string() };
        } else {
            try t.expectEqualStrings("streams", key);
            try t.expectEqualStrings("a(ua{sv})", sig);
            const streams = try r.arrayEnd(8);
            try r.alignTo(8);
            f.node = try r.uint32();
            const more = try r.arrayEnd(8);
            while (r.pos < more) {
                try r.alignTo(8);
                const name = try r.string();
                const kind = try r.variant();
                if (eql(u8, name, "source_type")) f.kind = try r.uint32() else if (eql(u8, name, "pipewire-serial")) f.serial = try r.uint64() else {
                    try t.expectEqualStrings("(ii)", kind);
                    try r.alignTo(8);
                    const v = [2]i32{ try r.int32(), try r.int32() };
                    if (eql(u8, name, "size")) f.size = v else if (eql(u8, name, "position")) f.at = v else return error.Unknown;
                }
            }
            // Only one.
            try t.expectEqual(streams, r.pos);
        }
    }
    return f;
}

test "an app shows a window: asked, seen in the panel, and stopped there" {
    const s = try Stage.init(.{});
    defer s.deinit();
    const app = &s.app;
    const p = &s.p;
    // Nobody but the portal, and nobody before it is there.
    try t.expectEqual(.failure, (try open(s, base ++ "session/1_70/x", "slack", front)).kind);
    try begin(s);
    try t.expectEqual(.failure, (try open(s, base ++ "session/1_70/x", "slack", ":1.51")).kind);
    const path = base ++ "session/1_70/a";
    const q = try wants(s, path, "slack", .{ .persist = 1 });
    try p.wait(300);
    const a = app.ask.?;
    try t.expect(a.what == .share and s.answer_len == 0 and q.pointer == .in);
    // The screen, then the windows, the last one in use first.
    try t.expectEqual(app.desk.windows.items.len + 1, a.choose.len);
    try t.expect(a.choose.list[0] == 0 and a.choose.pick == null);
    for (a.choose.list[1 .. a.choose.len - 1], a.choose.list[2..a.choose.len]) |one, next| try t.expect(usedAt(s, one) > usedAt(s, next));
    // Nothing is chosen for the person: Enter does nothing yet, nor do letters.
    try p.key(.enter);
    try p.type_("a");
    try s.turn();
    try t.expect(app.ask != null and s.answer_len == 0);
    // The keys go over the list and stop at its ends.
    try p.key(.up);
    try t.expectEqual(a.choose.list[a.choose.len - 1], a.choose.pick.?);
    try p.key(.down);
    try t.expectEqual(a.choose.list[a.choose.len - 1], a.choose.pick.?);
    for (0..20) |_| try p.key(.up);
    try t.expectEqual(0, a.choose.pick.?);
    // A window that goes meanwhile goes from the list, and one that comes is its last.
    const gone = a.choose.list[2];
    try p.click(try p.whereN(.ask, "see", gone));
    try t.expectEqual(gone, a.choose.pick.?);
    app.desk.drop(gone);
    try app.desk.take(40, 0, .{}, "firefox", "A new one");
    try app.desk.take(41, 0, .{ .dialog = true }, "firefox", "Save?");
    app.stir();
    try p.wait(100);
    try t.expect(a.choose.pick == null and a.choose.list[a.choose.len - 1] == 40);
    try p.click(try p.whereN(.ask, "see", 40));
    try s.click(try p.where(.ask, "go"));
    try t.expect(app.ask == null and q.state == .begins and q.window == 40 and s.answer_len == 0 and app.shares.running() == 0);

    try said(s, q, "ready node=71 serial=9000000000 width=800 hei");
    try t.expectEqual(0, s.answer_len);
    try said(s, q, "ght=600\n");
    var f = try film(try s.reply());
    try t.expect(f.node == 71 and f.serial == 9_000_000_000 and f.kind == 2 and f.at == null and f.persist == 1);
    try t.expectEqual([2]i32{ 800, 600 }, f.size);
    try t.expect(f.data.?.number != 0 and !f.data.?.whole);
    const data: Data = .{ .number = f.data.?.number, .whole = false, .app = "firefox", .title = "A new one" };
    // The screen stays on, but messages still come: nobody sees them.
    try t.expect(app.desk.asked.what == .keep_awake and app.desk.asked.value == 1 and !app.notes.hushed(app));

    // The same app asks once more, as browsers do: it is not asked again. Not so another one, nor for something else.
    const again = try wants(s, base ++ "session/1_70/b", "slack", .{ .persist = 1, .data = data });
    try t.expect(again.state == .begins and again.window == 40 and app.ask == null);
    try said(s, again, "ready node=72 serial=2 width=800 height=600\n");
    f = try film(try s.reply());
    try t.expectEqual(data.number, f.data.?.number);
    try t.expectEqual(2, app.shares.running());
    for ([_]struct { []const u8, u32 }{ .{ "firefox", 3 }, .{ "slack", 1 } }) |other| {
        const o = try wants(s, base ++ "session/1_70/c", other[0], .{ .persist = 1, .types = other[1], .data = data });
        try t.expect(o.state == .asks and app.ask.?.number == o.number);
        // Escape.
        try p.key(.escape);
        try s.turn();
        try t.expectEqual(1, try number(try s.reply()));
        // It may ask again, and is heard.
        try start(s, base ++ "session/1_70/c", other[0]);
        try t.expect(app.ask != null and s.answer_len == 0);
        _ = try s.call(front, base ++ "session/1_70/c", session_name, "Close", "", .{});
        try t.expect(app.ask == null and app.shares.all.items.len == 2);
    }

    // In the panel, both can be stopped.
    s.told.clearRetainingCapacity();
    try p.click(try p.where(.bar, "sharing"));
    try p.wait(300);
    try t.expect(app.open == .sharing);
    try s.click(try p.whereN(.pop, "stop", q.number));
    try s.expect(front ++ " Closed\n");
    try t.expect(app.shares.running() == 1 and app.open == .sharing);
    try s.click(try p.whereN(.pop, "stop", again.number));
    try p.wait(300);
    try t.expect(app.shares.all.items.len == 0 and app.open == .none and p.sheets.get(.pop) == null);
    try t.expect(p.sheets.get(.bar).?.h.ui.find(.handle, "sharing") == null);
    try s.turn();
    try t.expect(app.desk.asked.what == .keep_awake and app.desk.asked.value == 0);
    // Then what was allowed before doesn't count any more.
    const third = try wants(s, base ++ "session/1_70/d", "slack", .{ .persist = 1, .data = data });
    try t.expect(third.state == .asks);
    // The portal takes the question back.
    const m = try s.call(front, question, request_name, "Close", "", .{});
    try t.expect(m.kind == .reply and app.ask == null and third.state == .idle);
    // What ended by itself is closed all the same.
    try t.expectEqual(.reply, (try s.call(front, path, session_name, "Close", "", .{})).kind);
    try t.expectEqual(.failure, (try s.call(":1.51", path, session_name, "Close", "", .{})).kind);
}

test "all of the screen: no messages over it, for good if that was wanted, and why it didn't work" {
    const s = try Stage.init(.{});
    defer s.deinit();
    const app = &s.app;
    const p = &s.p;
    try begin(s);
    // Only the screen: nothing to choose.
    var q = try wants(s, base ++ "session/1/a", "com.obsproject.Studio", .{ .types = 1, .cursor = 1, .persist = 2 });
    try p.wait(300);
    try t.expect(app.ask.?.choose.keep == false and q.pointer == .hidden);
    try p.click(try p.where(.ask, "keep"));
    try p.wait(300);
    try p.key(.enter);
    try s.turn();
    try said(s, q, "ready node=5 serial=6 width=1920 height=1080\n");
    var f = try film(try s.reply());
    try t.expect(f.kind == 1 and f.persist == 2 and f.data.?.whole and f.data.?.number == 0);
    try t.expectEqual([2]i32{ 0, 0 }, f.at.?);
    try t.expectEqual([2]i32{ @intFromFloat(app.screen[0]), @intFromFloat(app.screen[1]) }, f.size);
    try t.expect(app.notes.hushed(app));
    // Somebody may want them all the same, for this once.
    app.notes.setQuiet(app, false);
    try s.turn();
    try t.expect(!app.notes.hushed(app) and app.shares.loud);
    app.notes.setQuiet(app, true);
    try t.expect(app.notes.hushed(app));
    app.notes.setQuiet(app, false);
    // PipeWire ends: the app hears it, and the person.
    s.told.clearRetainingCapacity();
    try said(s, q, "over why=pipewire\n");
    try s.expect(front ++ " Closed\n");
    try t.expect(app.shares.all.items.len == 0 and !app.shares.loud);
    try t.expectEqualStrings("Screen sharing stopped", app.notes.all.items[0].title.text);

    // The next time it isn't asked.
    q = try wants(s, base ++ "session/1/b", "com.obsproject.Studio", .{ .types = 1, .persist = 2, .data = .{ .number = 0, .whole = true } });
    try t.expect(q.state == .begins and q.persist == .for_good);
    // Nothing comes for a long time.
    p.now += 11 * std.time.ns_per_s;
    try s.turn();
    try t.expectEqual(2, try number(try s.reply()));
    try t.expect(q.state == .idle);
    try t.expectEqualStrings("Couldn’t share your screen", app.notes.all.items[0].title.text);
    // A window for good is known by its app and its title; if there is none like it, it is asked.
    try app.desk.take(50, 0, .{}, "gimp", "Untitled");
    for ([_][]const u8{ "Untitled", "Another" }) |title| {
        q = try wants(s, base ++ "session/1/c", "com.obsproject.Studio", .{ .types = 2, .persist = 2, .data = .{ .number = 0, .whole = false, .app = "gimp", .title = title } });
        try t.expect(if (title[0] == 'U') q.state == .begins and q.window == 50 else q.state == .asks);
        _ = try s.call(front, base ++ "session/1/c", session_name, "Close", "", .{});
    }
    // What was allowed for as long as the app runs can't be made more by asking for more.
    q = try wants(s, base ++ "session/1/d", "slack", .{ .types = 1, .persist = 1 });
    try p.key(.enter);
    try s.turn();
    try said(s, q, "ready node=5 serial=6 width=1920 height=1080\n");
    f = try film(try s.reply());
    q = try wants(s, base ++ "session/1/e", "slack", .{ .types = 1, .persist = 2, .data = .{ .number = f.data.?.number, .whole = true } });
    try t.expect(q.state == .begins and q.persist == .while_it_runs);
    // "Don’t ask again" left as it is means no.
    q = try wants(s, base ++ "session/1/f", "slack", .{ .types = 1, .persist = 2 });
    try p.key(.enter);
    try s.turn();
    try t.expect(q.state == .begins and q.persist == .while_it_runs);

    // The portal ends, and nobody sees anything any more.
    try s.leaves(front);
    try t.expectEqual(0, app.shares.all.items.len);
}

test "one question at a time, and nobody fills the list" {
    const s = try Stage.init(.{});
    defer s.deinit();
    const app = &s.app;
    try begin(s);
    // Another question waits for its answer: this one comes after it.
    const a = try app.gpa.create(@import("app.zig").Ask);
    a.* = .{ .app = .of("tape") };
    app.ask = a;
    const one = try wants(s, base ++ "session/2/a", "slack", .{});
    const two = try wants(s, base ++ "session/2/b", "", .{});
    try t.expect(app.ask == a and one.state == .asks);
    app.answer(false);
    try s.turn();
    try t.expectEqual(one.number, app.ask.?.number);
    app.answer(false);
    try s.turn();
    try s.turn();
    try t.expect(one.state == .idle and app.ask.?.number == two.number);
    // Without windows, and without a screen, there is nothing to take.
    _ = try s.call(front, base ++ "session/2/b", session_name, "Close", "", .{});
    while (app.desk.windows.items.len > 0) app.desk.drop(app.desk.windows.items[0].number);
    _ = try wants(s, base ++ "session/2/c", "", .{ .types = 2 });
    try s.wait(200);
    try s.p.key(.down);
    try s.p.key(.enter);
    try s.turn();
    try t.expect(app.ask != null and app.ask.?.choose.len == 0);
    // Nonsense.
    try t.expectEqual(2, try number(try select(s, base ++ "session/2/a", "slack", .{ .types = 4 })));
    try t.expectEqual(2, try number(try select(s, base ++ "session/2/none", "slack", .{})));
    try t.expectEqual(2, try number(try open(s, base ++ "session/2/a", "slack", front)));
    try t.expectEqual(2, try number(try open(s, base ++ "session/" ++ @as([300]u8, @splat('x')), "slack", front)));
    var good: usize = 0;
    for (0..60) |i| {
        var b: [80]u8 = undefined;
        good += @intFromBool(try number(try open(s, try std.fmt.bufPrint(&b, base ++ "session/3/n{d}", .{i}), "slack", front)) == 0);
    }
    try t.expect(good < 40 and app.shares.all.items.len <= 32);
}

test "what opens at login waits until the services of the desktop answer, and not for ever without a bus" {
    const s: *Stage = try .init(.{});
    defer s.deinit();
    // The pretend bus has given all names by now.
    try t.expect(s.bus.ready());
    s.bus.missing = 1;
    try t.expect(!s.bus.ready());
    s.bus.missing = 0;
    const was = s.bus.link.tries;
    defer s.bus.link.tries, s.bus.link.works = .{ was, true };
    s.bus.link.works = false;
    s.bus.link.tries = 0;
    try t.expect(!s.bus.ready());
    s.bus.link.tries = 1;
    try t.expect(s.bus.ready());
}
