//! Messages from apps on a pretend bus to whoever shows them, and back.

const std = @import("std");
const zui = @import("zui");
const line = @import("line");
const markup = @import("markup");
const notify = @import("notify.zig");
const words = @import("words.zig");
const file = @import("file.zig");
const standard = @import("standard.zig");
const portal = @import("portal.zig");
const wordsOf = @import("note.zig").wordsOf;
const pretend = @import("pretend.zig");
const Stage = pretend.Stage;
const Sent = Stage.Sent;
const wire = zui.dbus.wire;
const sys = zui.os.sys;
const eql = std.mem.eql;
const t = std.testing;
const second = std.time.ns_per_s;

const installed = [_]pretend.App{ .{ .id = "slack", .name = "Slack", .icon = "slack" }, .{ .id = "com.discordapp.Discord", .name = "Discord" } };

/// A shell that only listens, and writes down what it hears.
const Shell = struct {
    line: notify.Client,
    said: std.ArrayList(u8) = .empty,
    /// The numbers there are, the newest first, and how often a message was told.
    ids: [words.most]u32 = undefined,
    count: usize = 0,
    coming: usize = 0,
    notes: usize = 0,
    pictures: usize = 0,
    hushes: u16 = 0,
    longest: usize = 0,

    fn init(q: *Shell, s: *Stage, px: ?u16) !void {
        q.* = .{ .line = try .init(t.allocator, s.env(), notify.name) };
        try t.expect(q.line.next(0).? == .began);
        if (px) |v| q.ask(.{ .hear = .{ .px = v } });
        try q.listen(s);
    }
    fn deinit(q: *Shell) void {
        q.line.deinit();
        q.said.deinit(t.allocator);
    }
    fn ask(q: *Shell, a: notify.Asked) void {
        _ = q.line.ask(a);
    }
    fn listen(q: *Shell, s: *Stage) !void {
        var quiet: usize = 0;
        while (quiet < 3) {
            if (try s.turn()) quiet = 0 else quiet += 1;
            while (q.line.next(0)) |e| {
                quiet = 0;
                switch (e) {
                    .began => {},
                    .ended => return error.Ended,
                    .said => |x| try q.hear(x),
                }
            }
        }
    }
    fn hear(q: *Shell, x: notify.Said) !void {
        switch (x) {
            .note => |n| {
                q.notes += 1;
                q.longest = @max(q.longest, n.title.len + n.body.len);
                try q.said.print(t.allocator, "{d} {s}/{s}: {s} {s}{s}{s}{s}{s}\n", .{ n.id, n.app, n.name, n.title, n.body, if (n.fresh) " fresh" else "", if (n.up) " up" else "", if (!n.unread) " seen" else "", if (n.picture) " picture" else "" });
            },
            .picture => |p| {
                q.pictures += 1;
                try t.expectEqual(@as(usize, p.px) * p.px * 4, try std.base64.standard.Decoder.calcSizeForSlice(p.points));
            },
            .there => |h| {
                q.ids[q.coming] = h.id;
                q.coming += 1;
            },
            .hush => |h| q.hushes = h.apps,
            .done => {
                q.count = q.coming;
                q.coming = 0;
            },
            .nobody => |n| try q.said.print(t.allocator, "nobody {s}\n", .{n.app}),
        }
    }
    fn expect(q: *Shell, what: []const u8) !void {
        try t.expectEqualStrings(what, q.said.items);
        q.said.clearRetainingCapacity();
    }
};

test "a message is told once, and its app hears what was done with it" {
    var s: Stage = undefined;
    try s.init(&installed);
    defer s.deinit();
    var q: Shell = undefined;
    try q.init(&s, 36);
    defer q.deinit();
    const a = try s.send(.{ .hint = "slack", .title = "One", .body = "<b>two</b> & 3", .actions = &.{ "default", "Open", "later", "Later", "never", "Never" } });
    try q.listen(&s);
    try q.expect("1 slack/Slack: One two & 3 fresh\n");
    try t.expectEqualSlices(u32, &.{a}, q.ids[0..q.count]);
    q.ask(.{ .press = .{ .id = a, .button = 1, .go = false, .token = "ticket" } });
    q.ask(.{ .close = .{ .id = a, .why = .dismissed } });
    try q.listen(&s);
    // In this order: the app has the ticket before it is asked to do something with it.
    try s.expect(":1.20 ActivationToken 1 ticket\n:1.20 ActionInvoked 1 never\n:1.20 NotificationClosed 1 2\n");
    try t.expectEqual(0, q.count);
    // A second one, and only that is told.
    const b = try s.send(.{ .title = "Two", .actions = &.{ "default", "", "inline-reply", "Reply" } });
    const c = try s.send(.{ .title = "Three" });
    try q.listen(&s);
    try q.expect("2 Pretend/Pretend: Two  fresh\n3 Pretend/Pretend: Three  fresh\n");
    try t.expectEqualSlices(u32, &.{ c, b }, q.ids[0..q.count]);
    q.ask(.{ .reply = .{ .id = b, .words = "On my way" } });
    q.ask(.{ .press = .{ .id = b, .button = null, .go = true, .token = null } });
    // Nothing of this kind is there.
    q.ask(.{ .press = .{ .id = b, .button = 0, .go = true, .token = null } });
    q.ask(.{ .press = .{ .id = c, .button = null, .go = true, .token = null } });
    q.ask(.{ .reply = .{ .id = c, .words = "x" } });
    q.ask(.{ .press = .{ .id = 99, .button = 0, .go = true, .token = null } });
    try q.listen(&s);
    try s.expect(":1.20 NotificationReplied 2 On my way\n:1.20 ActionInvoked 2 default\n");
    // Its app takes it back, and another takes the place of the first.
    _ = try s.call(":1.20", standard.path, standard.name, "CloseNotification", "u", .{b});
    try t.expectEqual(c, try s.send(.{ .title = "Four", .replaces = c }));
    try t.expect(c != try s.send(.{ .name = "Other", .title = "Five", .replaces = c }));
    try q.listen(&s);
    try s.expect(":1.20 NotificationClosed 2 3\n");
    try q.expect("3 Pretend/Pretend: Four  fresh\n4 Other/Other: Five  fresh\n");
    try t.expectEqual(2, q.count);
}

test "who only connects is told nothing: messages are private" {
    var s: Stage = undefined;
    try s.init(&installed);
    defer s.deinit();
    _ = try s.send(.{ .title = "a secret" });
    var q: Shell = undefined;
    try q.init(&s, null);
    defer q.deinit();
    _ = try s.send(.{ .title = "another" });
    try q.listen(&s);
    try t.expect(q.said.items.len == 0 and q.count == 0 and q.notes == 0);
    q.ask(.{ .hear = .{ .px = 1 } });
    try q.listen(&s);
    try t.expectEqual(2, q.notes);
}

test "a shell that begins anew hears of all there is: what it never saw, and what was waiting at the edge" {
    var s: Stage = undefined;
    try s.init(&installed);
    defer s.deinit();
    {
        var q: Shell = undefined;
        try q.init(&s, 36);
        defer q.deinit();
        _ = try s.send(.{ .title = "Waits", .urgency = 2 });
        _ = try s.send(.{ .title = "Read" });
        try q.listen(&s);
        q.ask(.{ .shown = .{ .id = 1, .up = true } });
        q.ask(.{ .shown = .{ .id = 2, .up = true } });
        q.ask(.{ .shown = .{ .id = 2, .up = false } });
        q.ask(.{ .seen = .{ .id = 2 } });
        q.ask(.{ .quiet = .{ .on = true } });
        try q.listen(&s);
        try t.expect(s.part.hushed);
    }
    _ = try s.send(.{ .title = "Meanwhile" });
    // One for the moment isn't kept for somebody who comes much later.
    _ = try s.send(.{ .title = "Briefly", .transient = true });
    try s.wait(9000);
    try t.expectEqual(4, s.part.kept.all.items.len);
    try s.wait(2000);
    try t.expectEqual(3, s.part.kept.all.items.len);
    try s.expect(":1.20 NotificationClosed 4 1\n");
    // Nor does the one that is gone keep it quiet.
    try t.expect(!s.part.hushed);
    var q: Shell = undefined;
    try q.init(&s, 36);
    defer q.deinit();
    try q.expect("1 Pretend/Pretend: Waits  up\n2 Pretend/Pretend: Read  seen\n3 Pretend/Pretend: Meanwhile  fresh\n");
}

test "the part begins anew: all is there again, with its buttons, and no number means another message" {
    var s: Stage = undefined;
    try s.init(&installed);
    defer s.deinit();
    {
        var q: Shell = undefined;
        try q.init(&s, 36);
        defer q.deinit();
        _ = try s.send(.{ .title = "Battery", .body = "<b>5</b> % <a href=\"https://x.org\">more</a>", .urgency = 2, .actions = &.{ "default", "", "sleep", "Sleep" } });
        _ = try s.send(.{ .hint = "slack", .title = "News", .expire = 0 });
        _ = try s.send(.{ .title = "Gone", .transient = true });
        try q.listen(&s);
        q.ask(.{ .shown = .{ .id = 1, .up = true } });
        try q.listen(&s);
    }
    // Not at once: the disk is spared. After a second it is there.
    try s.wait(900);
    try t.expectError(error.NotFound, sys.open((try sys.Path.join(&.{ s.room.dir.slice(), "state/ryo", file.list_leaf })).z(), .{}, 0));
    try s.wait(200);
    s.crash();
    try s.start();
    var q: Shell = undefined;
    try q.init(&s, 36);
    try q.expect("1 Pretend/Pretend: Battery 5 % more up\n2 slack/Slack: News \n");
    try t.expectEqual(1004, try s.send(.{ .title = "x" }));
    q.ask(.{ .press = .{ .id = 1, .button = 0, .go = false, .token = null } });
    try q.listen(&s);
    try s.expect(":1.20 ActionInvoked 1 sleep\n");
    // On another bus that sender is a stranger: nothing waits for it, and nobody is told.
    q.deinit();
    s.stop();
    s.guid = "another";
    try s.start();
    try q.init(&s, 36);
    defer q.deinit();
    try t.expectEqual(3, q.count);
    q.said.clearRetainingCapacity();
    q.ask(.{ .press = .{ .id = 1, .button = 0, .go = false, .token = null } });
    q.ask(.{ .close = .{ .id = 1, .why = .dismissed } });
    q.ask(.{ .press = .{ .id = 2, .button = null, .go = true, .token = null } });
    try q.listen(&s);
    try s.expect("");
    try t.expectEqual(2, q.count);
}

test "only what is new is said again, however many there are" {
    var s: Stage = undefined;
    try s.init(&installed);
    defer s.deinit();
    var q: Shell = undefined;
    try q.init(&s, 36);
    defer q.deinit();
    for (0..130) |_| {
        _ = try s.send(.{});
        try s.wait(150);
    }
    try q.listen(&s);
    // Never more than are kept.
    try t.expect(q.notes == 130 and q.count == words.most);
    _ = try s.send(.{ .name = "Quiet one" });
    try q.listen(&s);
    try t.expect(q.notes == 131 and q.count == words.most);
    // The app with the most loses.
    try t.expect(s.part.kept.find(131) != null);
}

test "the largest there can be reach a shell that reads slowly, all of them" {
    var s: Stage = undefined;
    try s.init(&installed);
    defer s.deinit();
    s.part.px = words.most_px;
    const quotes: [3000]u8 = @splat('"');
    var body: std.ArrayList(u8) = .empty;
    defer body.deinit(t.allocator);
    // As many looks and links as there may be, and letters that take the most room in a line.
    for (0..70) |i| try body.print(t.allocator, "<b>\"</b>\"{s}", .{if (i < 16) "<a href=\"https://example.org/a/long/way/to/somewhere/else/and/further/and/further\">\"\"</a>" else ""});
    try body.appendSlice(t.allocator, &quotes);
    for (0..words.most) |_| {
        _ = try s.send(.{ .title = &quotes, .body = body.items, .name = &quotes, .icon = quotes[0..1000], .actions = &.{ "a", quotes[0..200], "b", quotes[0..200], "c", quotes[0..200], "d", quotes[0..200], "e", quotes[0..200], "f", quotes[0..200], "g", quotes[0..200], "h", quotes[0..200], "inline-reply", "Answer" }, .picture = .{ 64, 64, 256, 1, 8, 4 }, .picture_bytes = 64 * 64 * 4 });
        try s.wait(200);
    }
    var q: Shell = undefined;
    try q.init(&s, words.most_px);
    defer q.deinit();
    try t.expect(q.notes == words.most and q.pictures == words.most and q.count == words.most);
    // Title and text as long as they may be, each with its "…".
    try t.expectEqual(standard.most_title + standard.most_body + 2 * "…".len, q.longest);
    for (s.part.server.guests.items) |g| try t.expect(!g.wire.closed);
}

test "quiet: who asks for it, who takes it back, and who is told" {
    var s: Stage = undefined;
    try s.init(&installed);
    defer s.deinit();
    var q: Shell = undefined;
    try q.init(&s, 36);
    defer q.deinit();
    const m = try s.call(":1.40", standard.path, standard.name, "Inhibit", "ssa{sv}", .{ @as([]const u8, "vlc"), @as([]const u8, "a film") });
    var r = m.body();
    const number = try r.uint32();
    try q.listen(&s);
    try t.expectEqual(1, q.hushes);
    // Somebody else can't end that.
    _ = try s.call(":1.41", standard.path, standard.name, "UnInhibit", "u", .{number});
    try q.listen(&s);
    try t.expectEqual(1, q.hushes);
    const held = struct {
        fn of(x: *Stage) !bool {
            const got = try x.call(":1.42", standard.path, zui.dbus.bus.properties_interface, "Get", "ss", .{ @as([]const u8, standard.name), @as([]const u8, "Inhibited") });
            var v = got.body();
            try t.expectEqualStrings("b", try v.variant());
            return v.boolean();
        }
    }.of;
    try t.expect(try held(&s));
    try s.leaves(":1.40");
    try q.listen(&s);
    try t.expect(q.hushes == 0 and !try held(&s));
    for (0..40) |_| _ = try s.call(":1.43", standard.path, standard.name, "Inhibit", "ssa{sv}", .{ @as([]const u8, "x"), @as([]const u8, "") });
    try q.listen(&s);
    try t.expectEqual(32, q.hushes);
    // The person wants to hear of things again.
    q.ask(.loud);
    try q.listen(&s);
    try t.expect(q.hushes == 0 and !try held(&s));
    q.ask(.{ .quiet = .{ .on = true } });
    try q.listen(&s);
    try t.expect(try held(&s));
}

test "an app that is gone can't be told, and one a silent bus says nothing about is" {
    var s: Stage = undefined;
    try s.init(&installed);
    defer s.deinit();
    var q: Shell = undefined;
    try q.init(&s, 36);
    defer q.deinit();
    const a = try s.send(.{ .hint = "slack", .actions = &.{ "default", "", "x", "Next" } });
    try q.listen(&s);
    q.said.clearRetainingCapacity();
    s.mute = true;
    q.ask(.{ .press = .{ .id = a, .button = 0, .go = false, .token = null } });
    q.ask(.{ .close = .{ .id = a, .why = .dismissed } });
    try q.listen(&s);
    try s.expect("");
    try s.wait(400);
    try s.expect(":1.20 ActionInvoked 1 x\n:1.20 NotificationClosed 1 2\n");
    s.mute = false;
    // `zui`'s pretend bus says that only those it knows are there.
    const b = try s.send(.{ .from = "nobody.there", .hint = "slack", .actions = &.{ "default", "", "x", "Next" } });
    try q.listen(&s);
    q.said.clearRetainingCapacity();
    q.ask(.{ .press = .{ .id = b, .button = 0, .go = false, .token = null } });
    q.ask(.{ .press = .{ .id = b, .button = null, .go = true, .token = null } });
    try q.listen(&s);
    try q.expect("nobody slack\n");
    try s.expect("");
}

test "messages through the portal" {
    var s: Stage = undefined;
    try s.init(&installed);
    defer s.deinit();
    var q: Shell = undefined;
    try q.init(&s, 36);
    defer q.deinit();
    // An app that has a name on the bus is asked itself, for any other the portal hears of it.
    for ([_][3][]const u8{
        .{ "com.discordapp.Discord", "Discord", "com.discordapp.Discord ActivateAction open\n" },
        .{ "slack", "Slack", " ActionInvoked slack mine app.open\n" },
    }, 1..) |c, i| {
        try s.portalSends(c[0], "mine", "Hello", "a <b>b", "app.open", &.{});
        try q.listen(&s);
        // Here nothing is a mark.
        var b: [200]u8 = undefined;
        try q.expect(try std.fmt.bufPrint(&b, "{d} {s}/{s}: Hello a <b>b fresh\n", .{ i, c[0], c[1] }));
        q.ask(.{ .press = .{ .id = @intCast(i), .button = null, .go = true, .token = null } });
        try q.listen(&s);
        try s.expect(c[2]);
        // The same one says something else, and is taken back.
        try s.portalSends(c[0], "mine", "Hello again", "", "", &.{});
        try q.listen(&s);
        try t.expectEqual(1, q.count);
        try t.expectEqual(i, q.ids[0]);
        q.said.clearRetainingCapacity();
        try s.portalRemoves(c[0], "mine");
        try q.listen(&s);
        try t.expectEqual(0, q.count);
    }
    try s.expect("");
}

test "a shell's own message is kept among the others, and only that shell knows its number for it" {
    var s: Stage = undefined;
    try s.init(&installed);
    defer s.deinit();
    const Own = struct {
        fn of(q: *Shell, x: *Stage) !struct { u32, u32 } {
            _ = q.line.next(0);
            _ = try x.turn();
            var out: struct { u32, u32 } = .{ 0, 0 };
            for (0..10) |_| {
                _ = try x.turn();
                while (q.line.next(0)) |e| if (e == .said and e.said == .note and eql(u8, e.said.note.sign, "moon")) {
                    out = .{ e.said.note.id, e.said.note.mine };
                };
            }
            return out;
        }
    };
    {
        var q: Shell = undefined;
        try q.init(&s, 36);
        defer q.deinit();
        q.ask(.{ .post = .{ .mine = 0x8000_0007, .app = "System", .sign = "moon", .title = "Couldn’t go to sleep", .body = "Another program is still working.", .answers = true } });
        try t.expectEqual(.{ 1, 0x8000_0007 }, try Own.of(&q, &s));
    }
    try s.still();
    var q: Shell = undefined;
    q = .{ .line = try .init(t.allocator, s.env(), notify.name) };
    defer q.deinit();
    _ = q.line.next(0);
    q.ask(.{ .hear = .{ .px = 36 } });
    try t.expectEqual(.{ 1, 0 }, try Own.of(&q, &s));
    // It isn't an app that sends messages. One of the shell's that is only for a moment can be turned off, though.
    try t.expectEqual(0, s.part.kept.heard.items.len);
    for (0..2) |_| q.ask(.{ .sent = .{ .app = "System" } });
    try s.still();
    try t.expectEqual(1, s.part.kept.heard.items.len);
    try t.expectEqual(1, s.part.kept.all.items.len);
}

test "a flood is refused, and pictures that lie about themselves are none" {
    var s: Stage = undefined;
    try s.init(&installed);
    defer s.deinit();
    var refused: usize = 0;
    for (0..400) |i| {
        if (s.send(.{ .title = "again", .from = if (i % 4 == 0) ":1.21" else ":1.20" })) |_| {} else |_| refused += 1;
    }
    try t.expect(refused > 300 and s.part.kept.all.items.len < 100);
    try s.wait(2000);
    _ = try s.send(.{ .title = "fine" });
    try s.wait(20_000);
    for ([_]struct { [6]i32, usize, bool }{
        .{ .{ 4, 4, 16, 1, 8, 4 }, 64, true },
        .{ .{ 4, 4, 12, 0, 8, 3 }, 48, true },
        .{ .{ 4, 4, 16, 1, 8, 4 }, 10, false },
        .{ .{ 0, 4, 16, 1, 8, 4 }, 64, false },
        .{ .{ -4, -4, -16, 1, 8, 4 }, 64, false },
        .{ .{ std.math.maxInt(i32), std.math.maxInt(i32), std.math.maxInt(i32), 1, 8, 4 }, 64, false },
        .{ .{ 4, 4, 1, 1, 8, 4 }, 64, false },
        .{ .{ 4, 4, 16, 1, 16, 4 }, 64, false },
        .{ .{ 4, 4, 16, 1, 8, 9 }, 64, false },
        .{ .{ 1, 1000, 4, 1, 8, 4 }, 4000, true },
    }) |c| {
        const id = try s.send(.{ .picture = c[0], .picture_bytes = c[1] });
        try t.expectEqual(c[2], s.part.kept.find(id).?.picture != null);
        try s.wait(200);
    }
    const m = try s.call(":1.20", standard.path, standard.name, "Notify", "s", .{@as([]const u8, "x")});
    try t.expectEqualStrings("org.freedesktop.DBus.Error.InvalidArgs", m.error_name);
}

test "whatever apps and guests send, the part lives, and a good guest hears the rest" {
    var s: Stage = undefined;
    try s.init(&installed);
    defer s.deinit();
    var q: Shell = undefined;
    try q.init(&s, 36);
    defer q.deinit();
    var random: std.Random.DefaultPrng = .init(t.random_seed);
    errdefer std.debug.print("seed {d}\n", .{t.random_seed});
    const r = random.random();
    const long: [20_000]u8 = @splat('w');
    for ([_]Sent{ .{ .title = &long, .body = &long, .name = &long }, .{ .title = "", .body = "", .name = "" }, .{ .title = "\n\n", .body = "<<<<b>&&&#x;&#99999999;</a></b>" }, .{ .hint = "../../etc/passwd", .icon = "../../x", .actions = &.{ "a", "b", "c" } }, .{ .icon = "file:///%zz%", .actions = &.{""} } }) |x| _ = try s.send(x);
    for (0..1500) |i| {
        // A good message with a few bytes changed.
        var serial: u32 = 0;
        const first = i % 2 == 0;
        var w = if (first) s.fake.callFrom(":1.20", standard.path, standard.name, "Notify", standard.signature, &serial) else s.fake.callFrom(":1.20", portal.path, portal.interface, "AddNotification", "ssa{sv}", &serial);
        const from = w.len;
        if (first) {
            w.string("Pretend");
            w.uint32(0);
            for ([_][]const u8{ "icon", "title", "some <b>words</b> &amp; more" }) |x| w.string(x);
            const a = w.beginArray(4);
            for ([_][]const u8{ "default", "Open" }) |x| w.string(x);
            w.endArray(a);
        } else for ([_][]const u8{ "slack", "id" }) |x| w.string(x);
        const h = w.beginArray(8);
        w.entry("urgency", "y", @as(u8, 1));
        w.entry("title", "s", @as([]const u8, "words"));
        w.entry("image-path", "s", @as([]const u8, "x"));
        w.endArray(h);
        if (first) w.int32(-1);
        for (0..r.uintLessThan(usize, 4)) |_| w.buf[from + r.uintLessThan(usize, w.len - from)] = r.int(u8);
        // A real bus lets only whole ones through.
        wire.finish(&w);
        const m = wire.parse(w.buf[0..w.len]) catch continue;
        var body = m.body();
        if (body.skip(m.signature)) |_| {} else |_| continue;
        try s.fake.writeAll(w.buf[0..w.len]);
        try s.wait(60);
        // And a guest that says anything.
        const any: u32 = if (r.boolean()) r.uintLessThan(u32, 200) else r.int(u32);
        q.ask(switch (r.uintLessThan(u8, 8)) {
            0 => .{ .hear = .{ .px = r.int(u16) } },
            1 => .{ .shown = .{ .id = any, .up = r.boolean() } },
            2 => .{ .seen = .{ .id = any } },
            3 => .{ .press = .{ .id = any, .button = r.int(u8), .go = r.boolean(), .token = "\x00\n" } },
            4 => .{ .reply = .{ .id = any, .words = "\xff" } },
            5 => .{ .close = .{ .id = any, .why = r.enumValue(words.Why) } },
            6 => .{ .post = .{ .mine = any, .app = if (r.boolean()) "" else "System", .sign = "\n", .title = "\xff\x00", .body = long[0..4000] } },
            else => .{ .quiet = .{ .on = r.boolean() } },
        });
        try q.listen(&s);
    }
    q.said.clearRetainingCapacity();
    try s.wait(20_000);
    _ = try s.send(.{ .title = "after all that" });
    try q.listen(&s);
    try t.expect(std.mem.find(u8, q.said.items, "after all that") != null);
    try t.expectEqual(s.part.kept.all.items.len, q.count);
}

test "a file somebody wrote by hand is believed only where it makes sense" {
    var s: Stage = undefined;
    try s.init(&installed);
    defer s.deinit();
    for ([_][]const u8{ "", ".{", ".{ .notes = .{ .{ .id = 1, .app = \"x\", .body = \"ab\", .runs = .{ .{ 9, 1 } } } } }", ".{ .notes = .{ .{ .id = 5, .app = \"x\", .links = .{ \"file:///x\" } } } }", ".{ .notes = .{ .{ .id = 2147483649, .app = \"x\" } } }", ".{ .notes = .{ .{ .id = 5, .app = \"x\", .actions = .{ .{ .key = \"a\", .label = \"b\\nc\" } } } } }" }) |bad| {
        s.stop();
        const dir = try sys.Path.join(&.{ s.room.dir.slice(), "state/ryo" });
        try sys.makePath(dir.slice(), 0o700);
        try zui.os.private_file.replace((try sys.Path.join(&.{ dir.slice(), file.list_leaf })).slice(), bad);
        try s.start();
        try t.expectEqual(0, s.part.kept.all.items.len);
    }
    s.stop();
    try zui.os.private_file.replace((try sys.Path.join(&.{ s.room.dir.slice(), "state/ryo", file.list_leaf })).slice(), ".{ .next = 5, .notes = .{ .{ .id = 3, .app = \"x\", .title = \"good\" }, .{ .id = 3, .app = \"y\" } } }");
    try s.start();
    try t.expect(s.part.kept.all.items.len == 1 and s.part.kept.next == 1005);
}

test "an app that got its own name isn't among those heard of twice" {
    var s: Stage = undefined;
    try s.init(&installed);
    defer s.deinit();
    for ([_][]const u8{ "Slack", "Other" }) |was| try s.part.kept.learn(was);
    _ = try s.send(.{ .title = "One", .hint = "slack" });
    _ = try s.send(.{ .title = "Two", .hint = "slack" });
    const heard = s.part.kept.heard.items;
    try t.expectEqual(2, heard.len);
    try t.expectEqualStrings("Other", heard[0]);
    try t.expectEqualStrings("slack", heard[1]);
}

test "marks and links come out of the line as they went in, and broken ones leave the words plain" {
    var arena: std.heap.ArenaAllocator = .init(t.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const was = try markup.read(a, "a <b>bold <i>both</i></b> <a href=\"https://x.org/?a=1,2:3\">x</a> and <a href=\"mailto:a@b.c\">y</a>", 2000);
    var n: @import("note.zig").Note = .{ .arena = .init(t.allocator), .body = was };
    defer n.arena.deinit();
    const told = try n.told(a, 0);
    try t.expectEqualDeep(was, try wordsOf(a, told.body, told.marks, told.links));
    for ([_][2][]const u8{ .{ "99:1", "" }, .{ "3:1,2:0", "" }, .{ "3", "" }, .{ "x:1", "" }, .{ "3:999", "" }, .{ "3:255", "" }, .{ "", "file:///etc/passwd" } }) |bad| {
        const w = try wordsOf(a, "some words", bad[0], bad[1]);
        try t.expect(w.runs.len == 0 and w.links.len == 0 and eql(u8, w.text, "some words"));
    }
}
