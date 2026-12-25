const std = @import("std");
const zui = @import("zui");
const host = @import("host.zig");
const words = @import("words.zig");
const pretend = @import("pretend.zig");
const Player = pretend.Player;
const Stage = pretend.Stage;
const Listener = pretend.Listener;
const t = std.testing;

test "what plays is told, also when it changes, stops and goes on" {
    var all = [_]Player{
        .{ .name = "spotify", .owner = ":1.7", .called = "Spotify", .status = "Playing", .title = "Night Drive", .artists = &.{ "One", "Two" }, .art = "file:///tmp/a%20cover.png" },
        .{ .name = "vlc.instance12", .owner = ":1.8", .status = "Paused", .title = "A film" },
    };
    var s: Stage = undefined;
    try s.init(&all);
    defer s.deinit();
    var l: Listener = try .init(&s);
    defer l.deinit();
    try l.expect(&s, "Spotify: Night Drive by One, Two");
    try t.expectEqualStrings("/tmp/a cover.png", l.song.?.art.slice());
    // Nothing is new: nothing is said, and nobody is asked.
    const times = l.times;
    const asked = s.asked;
    try s.wait(10_000);
    try s.says(&all[0]);
    try l.hear(&s);
    try t.expectEqual(times, l.times);
    try t.expectEqual(asked + 1, s.asked);
    // Many words at once are one question.
    for (0..50) |_| {
        var w = s.fake.signal(":1.7", host.path, zui.dbus.bus.properties_interface, "PropertiesChanged", "sa{sv}as");
        w.string(host.interface);
        w.endArray(w.beginArray(8));
        w.endArray(w.beginArray(4));
        s.fake.send(&w);
    }
    all[0].title = "Next One";
    all[0].next = false;
    try s.wait(200);
    try s.wait(200);
    try t.expect(s.asked <= asked + 3);
    try l.expect(&s, "Spotify: Next One by One, Two, the last");
    // It is stopped, from anywhere: it stays, to go on.
    all[0].status = "Paused";
    try s.says(&all[0]);
    try l.expect(&s, "Spotify: Next One by One, Two, stopped, the last");
    // Whoever comes later isn't told of what had stopped before.
    l.deinit();
    try s.still();
    l = try .init(&s);
    try l.expect(&s, "nothing");
    all[0].status = "Playing";
    try s.says(&all[0]);
    try l.expect(&s, "Spotify: Next One by One, Two, the last");
}

test "of several the one that began last is meant" {
    var all = [_]Player{
        .{ .name = "a", .owner = ":1.7", .called = "A", .status = "Playing", .title = "one" },
        .{ .name = "vlc.instance12", .owner = ":1.8", .status = "Stopped", .title = "film" },
        .{ .name = "c", .owner = ":1.9", .called = "C", .there = false, .status = "Playing", .title = "three" },
    };
    var s: Stage = undefined;
    try s.init(&all);
    defer s.deinit();
    var l: Listener = try .init(&s);
    defer l.deinit();
    try l.expect(&s, "A: one by ");
    // It didn't say how it is called.
    all[1].status = "Playing";
    try s.says(&all[1]);
    try l.expect(&s, "vlc: film by ");
    // One that plays and says something new isn't one that began.
    all[0].title = "two";
    try s.says(&all[0]);
    try l.expect(&s, "vlc: film by ");
    try s.comes(&all[2], true);
    try l.expect(&s, "C: three by ");
    // It leaves, and then the film stops: what still plays is meant.
    try s.comes(&all[2], false);
    try l.expect(&s, "vlc: film by ");
    all[1].status = "Paused";
    try s.says(&all[1]);
    try l.expect(&s, "A: two by ");
    // It has come to its end, or is gone: there is nothing.
    all[0].status = "Stopped";
    all[0].title = "";
    try s.says(&all[0]);
    try l.expect(&s, "nothing");
    all[1].status = "Playing";
    try s.says(&all[1]);
    try l.expect(&s, "vlc: film by ");
    try s.comes(&all[1], false);
    try l.expect(&s, "nothing");
}

test "what is asked goes to the one that is meant, if it can" {
    var all = [_]Player{
        .{ .name = "a", .owner = ":1.7", .called = "A", .status = "Paused", .title = "one" },
        .{ .name = "b", .owner = ":1.8", .called = "B", .status = "Playing", .title = "two", .next = false },
    };
    var s: Stage = undefined;
    try s.init(&all);
    defer s.deinit();
    var l: Listener = try .init(&s);
    defer l.deinit();
    try l.expect(&s, "B: two by , the last");
    for ([_]words.Asked{ .toggle, .next }) |a| try t.expect(l.client.ask(a));
    try l.hear(&s);
    try t.expectEqualStrings("b PlayPause\n", s.told.items);
    s.told.clearRetainingCapacity();
    // One that lets nobody.
    all[1].control = false;
    all[1].next = true;
    try s.says(&all[1]);
    try l.expect(&s, "B: two by , as it is, the last");
    for ([_]words.Asked{ .toggle, .next }) |a| _ = l.client.ask(a);
    try l.hear(&s);
    // And none at all.
    try s.comes(&all[1], false);
    for ([_]words.Asked{ .toggle, .next }) |a| _ = l.client.ask(a);
    try l.hear(&s);
    try t.expectEqualStrings("", s.told.items);
    all[0].status = "Playing";
    try s.says(&all[0]);
    try l.expect(&s, "A: one by ");
    _ = l.client.ask(@as(words.Asked, .next));
    try l.hear(&s);
    try t.expectEqualStrings("a Next\n", s.told.items);
}

test "one that hangs, too many, a bus that breaks, and nobody who asks" {
    var names: [40][8]u8 = undefined;
    var all: [40]Player = undefined;
    for (&all, &names, 0..) |*q, *n, i| q.* = .{ .name = try std.fmt.bufPrint(n, "p{d}", .{i}), .owner = ":1.7", .there = false };
    all[0] = .{ .name = "hangs", .owner = ":1.6", .status = "Playing", .title = "x", .mute = true };
    all[1] = .{ .name = "good", .owner = ":1.5", .status = "Playing", .title = "y" };
    var s: Stage = undefined;
    try s.init(&all);
    defer s.deinit();
    {
        var l: Listener = try .init(&s);
        defer l.deinit();
        try l.expect(&s, "good: y by ");
        // It is asked once more when it says something, and not before.
        try s.wait(6000);
        try s.wait(60_000);
        all[0].mute = false;
        try s.wait(60_000);
        try l.expect(&s, "good: y by ");
        for (all[2..]) |*q| try s.comes(q, true);
        try t.expectEqual(host.most, s.part.players.items.len);
        try l.expect(&s, "good: y by ");
        // The bus is gone, and there again.
        s.fake.stop(&s.part.link.conn);
        s.part.lost();
        try s.connect();
        for (all[2..]) |*q| q.there = false;
        try s.wait(200);
        try l.expect(&s, "good: y by ");
    }
    // Nobody listens any more: it ends, but not at once.
    try s.still();
    try t.expect(s.part.work(s.now) != null);
    try t.expect(s.part.work(s.now + host.linger - 1) != null);
    try t.expect(s.part.work(s.now + host.linger) == null);
}

test "whatever a player says, nothing breaks" {
    var all = [_]Player{.{ .name = "a", .owner = ":1.7", .called = again(200, "A"), .status = "Playing", .title = again(300, "\u{1f600}"), .artists = &.{ " ", again(100, "\u{1f600}"), "b" }, .art = "file://%zz" }};
    var s: Stage = undefined;
    try s.init(&all);
    defer s.deinit();
    var l: Listener = try .init(&s);
    defer l.deinit();
    for ([_][]const u8{ l.song.?.title.slice(), l.song.?.artist.slice(), l.song.?.player.slice() }) |w| try t.expect(w.len > 0 and std.unicode.utf8ValidateSlice(w));
    try t.expectEqual(0, l.song.?.art.len);
    var random: std.Random.DefaultPrng = .init(11);
    s.spoils = random.random();
    for (0..3000) |i| {
        all[0].title = if (i % 2 == 0) "one" else "two";
        try s.says(&all[0]);
        try l.hear(&s);
    }
    s.spoils = null;
    all[0].title = "whole";
    all[0].artists = &.{};
    try s.says(&all[0]);
    try l.hear(&s);
    try t.expectEqualStrings("whole", l.song.?.title.slice());
}

test "only a file on this computer is a picture" {
    for ([_][2][]const u8{
        .{ "file:///a/b.png", "/a/b.png" },
        .{ "file://localhost/a%20b%C3%A4.png", "/a b\u{e4}.png" },
        .{ "https://x.org/a.png", "" },
        .{ "file://other/a.png", "" },
        .{ "file://", "" },
        .{ "file:///a%2", "" },
        .{ "file:///a%00b", "" },
        .{ "/a.png", "" },
        .{ "file:///" ++ comptime again(2000, "x"), "" },
    }) |q| try t.expectEqualStrings(q[1], host.fileOf(q[0]).slice());
}

fn again(comptime n: usize, comptime what: []const u8) []const u8 {
    return std.mem.asBytes(comptime &@as([n][what.len]u8, @splat(what[0..what.len].*)));
}
