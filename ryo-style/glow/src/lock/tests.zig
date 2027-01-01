//! A fault never opens it: each way in which asking can go wrong, and what a person or a cat on the keyboard can do.

const std = @import("std");
const zui = @import("zui");
const scenes = @import("scenes.zig");
const state = @import("state.zig");
const sky = @import("sky.zig");
const Play = scenes.Play;
const t = std.testing;
const sys = zui.os.sys;
const second = std.time.ns_per_s;

fn play(p: *Play) !void {
    try p.init(t.allocator, .{ 1280, 720 }, .one, .{});
}
fn tryIt(p: *Play, script: []const u8, words: []const u8) !void {
    try p.asker(script);
    try p.write(words);
    try p.press(.enter, .{});
    try p.answered();
    try p.wait(400);
}
/// Knows one password, and gets it with a zero at its end.
const one = "#!/bin/bash\nIFS= read -r -d '' got || exit 1\n[ \"$got\" = 'let me in' ] && { echo right; exit 0; }\necho wrong; exit 1\n";

test "the right password opens it, and is nowhere any more" {
    var p: Play = undefined;
    try play(&p);
    defer p.deinit();
    try t.expect(!p.open);
    try tryIt(&p, one, "let me in");
    try t.expect(p.open);
    for (p.l.ask.secret.buf) |b| try t.expectEqual(0, b);
}

test "a wrong one doesn't, and the next one can be typed at once" {
    var p: Play = undefined;
    try play(&p);
    defer p.deinit();
    try tryIt(&p, one, "let me im");
    try t.expect(!p.open and p.l.ask.state == .wrong and p.l.ask.secret.len == 0);
    for (p.l.ask.secret.buf) |b| try t.expectEqual(0, b);
    // The light went down, and comes up again.
    try t.expect(p.l.light.target == 0.5);
    try p.wait(1000);
    try t.expect(p.l.light.target == 0.78);
    try p.write("let me in");
    try t.expect(p.l.ask.state == .waits);
    try p.press(.enter, .{});
    try p.answered();
    try p.wait(400);
    try t.expect(p.open);
}

test "nothing else opens it, whatever the one who asks says or does" {
    for ([_][]const u8{
        "#!/bin/sh\necho right; exit 1\n",
        "#!/bin/sh\nexit 0\n",
        "#!/bin/sh\nprintf right; exit 0\n",
        "#!/bin/sh\necho right too; exit 0\n",
        "#!/bin/sh\necho; echo right; exit 0\n",
        "#!/bin/sh\necho RIGHT; exit 0\n",
        "#!/bin/sh\necho wrong; exit 0\n",
        "#!/bin/sh\necho locked; echo right; exit 0\n",
        "#!/bin/sh\necho right; kill -SEGV $$\n",
        "#!/bin/sh\necho right; kill -KILL $$\n",
        "#!/bin/sh\nhead -c 300000 /dev/zero; exit 0\n",
        "#!/not/there\n",
        "",
    }) |script| {
        var p: Play = undefined;
        try play(&p);
        defer p.deinit();
        try tryIt(&p, script, "x");
        try t.expect(!p.open and p.l.until == null);
        try t.expect(p.l.ask.state == .wrong and p.l.ask.secret.len == 0);
        try p.wait(3000);
        try t.expect(!p.open);
        // It can be tried again.
        try tryIt(&p, one, "let me in");
        try t.expect(p.open);
    }
}

test "without one who asks, or with one who never answers, it says so" {
    var p: Play = undefined;
    try play(&p);
    defer p.deinit();
    p.l.asker = null;
    try p.write("x");
    try p.press(.enter, .{});
    try p.wait(400);
    try t.expect(!p.open and p.l.ask.state == .wrong and p.l.ask.fault == .unchecked);
    p.l.asker = try .from("/not/there/ryo-password");
    try p.write("x");
    try p.press(.enter, .{});
    try p.answered();
    try t.expect(!p.open and p.l.ask.state == .wrong);
    try p.asker("#!/bin/sh\nsleep 100; echo right\n");
    try p.write("x");
    try p.press(.enter, .{});
    try t.expect(p.l.job.runs() and p.l.ask.state == .trying);
    // Nothing that is pressed meanwhile counts, and it doesn't go to rest.
    try p.write("abc");
    try p.press(.enter, .{});
    p.h.advance(30 * second);
    try p.frame();
    try t.expect(p.l.job.runs() and p.l.ask.state == .trying and p.l.awake);
    // Escape puts the clock back alone. It is still being asked.
    try p.press(.escape, .{});
    try t.expect(p.l.job.runs() and p.l.ask.state == .trying and !p.l.awake);
    p.h.advance(16 * second);
    try p.frame();
    try t.expect(!p.l.job.runs() and !p.open and p.l.ask.state == .wrong);
}

test "too many: it has to be waited, and then the right one still opens it" {
    var p: Play = undefined;
    try play(&p);
    defer p.deinit();
    var tries: usize = 0;
    while (p.l.ask.until == 0) : (tries += 1) {
        try t.expect(tries < 20);
        try tryIt(&p, one, "no");
        try p.wait(1000);
    }
    // Also not after a rest.
    try p.press(.escape, .{});
    try p.press(.enter, .{});
    try p.write("let me in");
    try p.press(.enter, .{});
    try t.expect(!p.l.job.runs() and p.l.ask.secret.len == 0);
    p.h.advance(300 * second);
    try p.frame();
    try t.expect(p.l.ask.until == 0);
    try tryIt(&p, one, "let me in");
    try t.expect(p.open);
}

test "a locked account says for how long" {
    var p: Play = undefined;
    try play(&p);
    defer p.deinit();
    try tryIt(&p, "#!/bin/sh\nprintf 'locked\\nThe account is locked due to 3 failed logins.\\n(10 minutes left to unlock)'\nexit 1\n", "x");
    try t.expect(!p.open and p.l.ask.fault == .locked);
    try t.expect(std.mem.find(u8, p.l.ask.why.slice(), "10 minutes") != null);
}

test "nobody is there any more: what was typed goes" {
    var p: Play = undefined;
    try play(&p);
    defer p.deinit();
    try p.write("secret");
    try t.expect(p.l.awake and p.l.open and p.l.ask.secret.count() == 6);
    p.h.advance(14 * second);
    try p.frame();
    try t.expect(p.l.awake);
    p.h.advance(2 * second);
    try p.frame();
    try t.expect(!p.l.awake and !p.l.open);
    for (p.l.ask.secret.buf) |b| try t.expectEqual(0, b);
    // The same with Escape.
    try p.write("secret");
    try p.press(.escape, .{});
    try t.expect(!p.l.awake and p.l.ask.secret.len == 0);
}

test "a bump against the table wakes nobody, a hand on the mouse does" {
    var p: Play = undefined;
    try play(&p);
    defer p.deinit();
    p.l.moved(8, p.h.now);
    p.h.advance(second);
    p.l.moved(8, p.h.now);
    try t.expect(!p.l.awake);
    p.l.moved(8, p.h.now);
    try t.expect(p.l.awake and !p.l.open);
    try p.wait(400);
    try p.click("man");
    try t.expect(p.l.open);
}

test "keys: space only wakes, held ones and shortcuts type nothing" {
    var p: Play = undefined;
    try play(&p);
    defer p.deinit();
    try p.write(" ");
    try t.expect(p.l.awake and p.l.open and p.l.ask.secret.len == 0);
    try p.write("a b");
    try t.expectEqual(3, p.l.ask.secret.count());
    try p.press(.backspace, .{});
    try t.expectEqual(2, p.l.ask.secret.count());
    try p.press(.backspace, .{ .ctrl = true });
    try t.expectEqual(0, p.l.ask.secret.count());
    // Enter alone tries nothing.
    try p.asker(one);
    try p.press(.enter, .{});
    try t.expect(!p.l.job.runs());
    // The mouse woke it, and no field is there yet: space opens that, and is no letter of the password either.
    p.l.rest();
    p.l.wake(p.h.now);
    try p.write(" ");
    try t.expect(p.l.open and p.l.ask.secret.len == 0);
    try p.press(.left_shift, .{ .shift = true });
    var e: zui.input.KeyEvent = .{ .key = .c, .state = .pressed, .mods = .{ .ctrl = true }, .text_len = 1 };
    e.text_buf[0] = 'c';
    p.l.key(&e, p.h.now);
    e.mods = .{ .super = true };
    p.l.key(&e, p.h.now);
    try t.expectEqual(0, p.l.ask.secret.len);
    // The one that opened it isn't tried again and again while it is held.
    try p.write("x");
    p.l.key(&.{ .key = .enter, .state = .repeated }, p.h.now);
    try t.expect(!p.l.job.runs());
}

test "a cat on the keyboard: hundreds of letters, and all is drawn" {
    var p: Play = undefined;
    try play(&p);
    defer p.deinit();
    for (0..40) |_| try p.write("ü漢🐈ab");
    try p.wait(400);
    try t.expect(p.l.ask.secret.len <= p.l.ask.secret.buf.len - 1);
    try t.expectEqual(0, p.l.ask.secret.buf[p.l.ask.secret.len]);
    try t.expect(std.unicode.utf8ValidateSlice(p.l.ask.secret.buf[0..p.l.ask.secret.len]));
    // With the eye open too.
    p.l.ask.shown = true;
    p.l.app.stir();
    try p.wait(200);
    // What was typed is what is asked.
    try tryIt(&p, "#!/bin/bash\nIFS= read -r -d '' got || exit 1\n[ ${#got} -gt 100 ] && { echo right; exit 0; }\necho wrong; exit 1\n", "z");
    try t.expect(p.open);
}

test "restart and shut down ask first, and never open it" {
    var p: Play = undefined;
    try play(&p);
    defer p.deinit();
    p.l.moved(100, p.h.now);
    try p.wait(400);
    try p.click("power");
    try t.expect(p.l.menu == .power);
    try p.wait(400);
    try p.press(.escape, .{});
    try t.expect(p.l.menu == .none and p.l.awake);
    // The first of three is sleep. Where the computer can't, it is Restart.
    p.l.app.end.sleeps.can = false;
    try p.click("power");
    try p.wait(400);
    const at = p.drawn("way", 0).?;
    try p.clickAt(at.x + 70, at.y + 18);
    try p.wait(400);
    try t.expect(p.l.app.ask.?.what == .restart);
    p.l.app.answer(false);
    p.l.app.end.sleeps.can = true;
    try p.wait(400);
    p.l.power(.off);
    try p.wait(400);
    try t.expect(p.l.app.ask != null);
    // Letters don't go into the password behind it.
    try p.write("abc");
    try t.expectEqual(0, p.l.ask.secret.len);
    try p.press(.escape, .{});
    try p.wait(400);
    try t.expect(p.l.app.ask == null and p.l.awake and !p.open);
    p.l.power(.restart);
    try p.press(.enter, .{});
    try p.wait(400);
    try t.expect(!p.open);
}

test "names: with a room number, without any, and very long ones" {
    try t.expectEqualStrings("Ada L", state.nameOf("Ada L,Room 1,555", "ada").slice());
    try t.expectEqualStrings("ada", state.nameOf("", "ada").slice());
    try t.expectEqualStrings("ada", state.nameOf(" ,,", "ada").slice());
    try t.expectEqualStrings("ada", state.nameOf("\xff\xfe", "ada").slice());
    const long: [100]u8 = @splat('W');
    for ([_][]const u8{ &long, "", "漢字", "x1y22z", "7", "é" }) |name| {
        var p: Play = undefined;
        try play(&p);
        defer p.deinit();
        p.l.name = .of(name);
        try p.write("a");
        try p.wait(300);
    }
    // Letters and digits are of two sizes, and stand on one line.
    var p: Play = undefined;
    try play(&p);
    defer p.deinit();
    p.l.name = .of("xq1yz22");
    p.l.app.stir();
    try p.wait(300);
    var lines: [4]?f32 = @splat(null);
    const list = &p.h.ui.list;
    for (list.commands.items) |*c| switch (c.*) {
        .text => |*one_| for ([_][]const u8{ "xq", "1", "yz", "22" }, &lines) |words, *line| {
            if (std.mem.eql(u8, list.textOf(one_), words)) line.* = one_.baseline;
        },
        else => {},
    };
    for (lines) |line| try t.expectApproxEqAbs(lines[0].?, line orelse return error.NotDrawn, 0.51);
}

test "beside the name: their picture, or the letter if they have none" {
    var p: Play = undefined;
    try play(&p);
    defer p.deinit();
    const Look = struct {
        /// How it is beside the name, near the edge, where no letter is.
        fn red(q: *Play) !u32 {
            const r = q.drawn("man", null) orelse return error.NotDrawn;
            const x: usize = @intFromFloat(r.x + 13);
            const y: usize = @intFromFloat(r.y + r.h / 2 - 9);
            return q.h.pixels[y * 1280 + x] >> 16 & 255;
        }
    };
    p.l.moved(40, p.h.now);
    try p.wait(1200);
    const letter = try Look.red(&p);
    try p.bringFace(0xff0000);
    try p.wait(100);
    const picture = try Look.red(&p);
    try t.expect(picture > 170 and picture > letter + 80);
    // The letter again: the picture stays where it is, for another day.
    var c = p.l.app.choices().*;
    c.me.letter = true;
    p.l.app.store.set(c);
    p.l.app.stir();
    try p.wait(100);
    try t.expectEqual(letter, try Look.red(&p));
}

test "every scene is drawn, and only what changed is drawn again, and all looks as it did" {
    const looks = @import("../looks.zig");
    var all: looks.Looks = .init(t.allocator);
    defer all.deinit();
    for (&scenes.scenes) |*s| {
        var names: looks.Names = undefined;
        all.listen(&names);
        defer names.deinit();
        var p: Play = undefined;
        try p.init(t.allocator, s.size, s.scale, s.choices);
        defer p.deinit();
        p.h.check_every_frame = true;
        try s.run(&p);
        try t.expect(!p.open);
        try all.add(s.name, "", &p.h.ui.list, s.scale);
    }
    try all.check("lock.txt");
}

test "at rest nothing is drawn, and only the light is waited for" {
    var p: Play = undefined;
    try p.init(t.allocator, .{ 1280, 720 }, .one, .{});
    defer p.deinit();
    try p.wait(1000);
    try t.expect(p.l.next() == null);
    try t.expect(!p.h.ui.needsFrameAt(p.h.now) and p.h.ui.deadline() == null);
    try t.expectEqual(p.h.now + 100 * std.time.ns_per_ms, p.l.brighter(p.h.now).?);
    // Who wants no motion has none at all.
    var c = p.l.app.choices().*;
    c.motion = 0;
    p.l.app.store.set(c);
    p.l.dress();
    try p.wait(100);
    try t.expect(p.l.brighter(p.h.now) == null);
}

test "what waits has its room, and never lies over anything else" {
    const Layout = @FieldType(@import("../prefs.zig").Prefs.Lock, "layout");
    const Rect = zui.draw.Rect;
    var told: usize = 0;
    var counted: usize = 0;
    var sung: usize = 0;
    for ([_][2]u32{ .{ 1920, 1080 }, .{ 2560, 1440 }, .{ 1280, 720 }, .{ 1024, 600 }, .{ 1024, 420 }, .{ 800, 1280 }, .{ 640, 360 } }) |size| for (std.enums.values(Layout)) |layout| for ([_]bool{ false, true }) |words| {
        var p: Play = undefined;
        try p.init(t.allocator, size, .one, .{ .lock = .{ .layout = layout, .seconds = true } });
        defer p.deinit();
        p.waits(words);
        // Longer than there is room for.
        p.plays(true);
        p.l.song.now.?.title = .of("A song with a name that is much longer than there ever is room for");
        // Awake, with the field for the password open: all of it is there.
        try p.write("x");
        try p.wait(1200);
        var all: [16]Rect = undefined;
        var n: usize = 0;
        for ([_][]const u8{ "time", "seconds", "date", "man", "field" }) |name| {
            all[n] = p.drawn(name, null) orelse return error.NotFound;
            n += 1;
        }
        // Digits this large may paint far over and under what is seen of them.
        const at: @import("places.zig").Places = .of(layout, @floatFromInt(size[0]), @floatFromInt(size[1]));
        for (all[0..2]) |*r| {
            r.y = at.time;
            r.h = 0.8 * at.big;
        }
        const fixed = n;
        for (0..3) |i| {
            if (p.drawn("message", i)) |r| {
                all[n] = r;
                n += 1;
                told += 1;
            }
            if (p.drawn("waits", i)) |r| {
                all[n] = r;
                n += 1;
                counted += 1;
            }
        }
        for ([_][]const u8{ "song", "toggle song", "next song" }) |name| if (p.drawn(name, null)) |r| {
            all[n] = r;
            n += 1;
            sung += 1;
        };
        if (p.drawn("more messages", null)) |r| {
            all[n] = r;
            n += 1;
        }
        const screen: Rect = .{ .x = 0, .y = 0, .w = @floatFromInt(size[0]), .h = @floatFromInt(size[1]) };
        errdefer std.debug.print("{any}, {t}, words {}: {any}\n", .{ size, layout, words, all[0..n] });
        for (all[fixed..n], fixed..) |a, i| {
            try t.expect(a.x >= screen.x and a.y >= screen.y and a.right() <= screen.right() and a.bottom() <= screen.bottom());
            for (all[0..i]) |b| try t.expect(a.right() <= b.x or b.right() <= a.x or a.bottom() <= b.y or b.bottom() <= a.y);
        }
        // The usual screens have room for all of it.
        if (size[0] >= 1920) try t.expectEqual(@as(usize, if (words) 4 else 3) + 3, n - fixed);
    };
    try t.expect(told > 20 and counted > 20 and sung > 40);
}

test "what waits comes, and goes when it is gone" {
    var p: Play = undefined;
    try play(&p);
    defer p.deinit();
    try p.wait(100);
    try t.expect(p.drawn("waits", 0) == null);
    p.waits(false);
    try p.wait(400);
    try t.expect(p.drawn("waits", 2) != null);
    // More than a hundred, and a long name without a picture.
    p.l.waits.now.apps[0].count = 100;
    p.l.app.stir();
    try p.wait(100);
    const hundred = p.drawn("waits", 0).?.w;
    p.l.waits.now.apps[0].count = 4000;
    p.l.app.stir();
    try p.wait(100);
    try t.expectEqual(hundred, p.drawn("waits", 0).?.w);
    p.l.waits.now = .{};
    p.l.app.stir();
    try p.wait(400);
    try t.expect(p.drawn("waits", 0) == null);
}

test "the song: its buttons, one without a name, one that can't be stopped, and none" {
    const music = @import("music");
    const talk = @import("line");
    var room: talk.place.Room = undefined;
    try room.init();
    defer room.deinit();
    var server: talk.Server(music.Asked, struct {}) = try .init(t.allocator, room.env(), music.name);
    defer server.deinit();
    var client: music.Client = try .init(t.allocator, room.env(), music.name);
    defer client.deinit();
    var p: Play = undefined;
    try play(&p);
    defer p.deinit();
    p.l.song.line = &client;
    _ = p.l.song.take(0);
    const guest = server.next().?.came;
    guest.say(music.Said{ .song = .{ .player = .of("Tape"), .title = .of("Night Drive"), .playing = true, .can = true, .next = true } });
    guest.say(@as(music.Said, .done));
    server.flush();
    try t.expect(p.l.song.take(0));
    p.l.app.stir();
    try p.wait(800);
    // Without anybody there are no buttons, and it stands at the edge.
    const at_rest = p.drawn("song", null).?;
    try t.expect(p.drawn("toggle song", null) == null);
    try p.clickAt(5, 5);
    try p.wait(800);
    try t.expect(p.drawn("song", null).?.x < at_rest.x - 50);
    try p.click("toggle song");
    try p.click("next song");
    var asked: [2]music.Asked = undefined;
    var n: usize = 0;
    while (server.next()) |e| if (e == .asked) {
        asked[n] = e.asked.what;
        n += 1;
    };
    try t.expect(n == 2 and asked[0] == .toggle and asked[1] == .next);
    // Pressing them isn't asking for the password.
    try t.expect(!p.l.open);
    p.l.song.now = .{ .player = .of("Film"), .playing = true };
    p.l.app.stir();
    try p.wait(200);
    try t.expect(p.drawn("song", null) != null and p.drawn("toggle song", null) == null and p.drawn("next song", null) == null);
    // Whoever said it ended.
    guest.wire.close();
    server.flush();
    try t.expect(p.l.song.take(1) and p.l.song.now == null);
    p.l.app.stir();
    try p.wait(200);
    try t.expect(p.drawn("song", null) == null);
}

test "logging in: who, with what, and only a yes ends it" {
    var p: Play = undefined;
    try play(&p);
    defer p.deinit();
    // It writes down what it is told, and lets "yes" in.
    try p.asker("#!/bin/sh\nd=$(dirname \"$0\"); for a; do printf '%s|' \"$a\"; done > \"$d/told\"\nw=$(tr -d '\\000')\n[ \"$w\" = yes ] && { echo right; exit 0; }\necho wrong; exit 1\n");
    p.login(3);
    const l = &p.l;
    const q = &p.people;
    const told = struct {
        fn told(s: *Play, b: []u8) ![]const u8 {
            const at = try sys.Path.join(&.{ s.dir.slice(), "told" });
            const fd = try sys.open(at.z(), .{}, 0);
            defer sys.close(fd);
            return b[0..try sys.read(fd, b)];
        }
    }.told;
    var b: [600]u8 = undefined;
    try p.wait(50);
    // The one who was there last: letters are the password at once.
    try p.write("no");
    try p.press(.enter, .{});
    try p.answered();
    try t.expect(!p.open and l.ask.state == .wrong);
    try t.expectEqualStrings("ann|/usr/lib/ryo/session|XDG_SESSION_TYPE=wayland|XDG_SESSION_DESKTOP=ryokenstein|XDG_CURRENT_DESKTOP=Ryokenstein|", try told(&p, &b));
    // Somebody else: nothing of the first one's is left.
    try p.write("ye");
    try p.click("who");
    try t.expect(l.chooses() and l.ask.secret.len == 0 and !l.open and l.ask.state == .waits);
    try p.wait(600);
    try t.expect(p.drawn("man", null) == null and p.drawn("person", 2) != null);
    try p.press(.left, .{});
    try t.expectEqual(2, q.at);
    try p.press(.right, .{});
    try p.press(.right, .{});
    try p.press(.enter, .{});
    try t.expect(q.who == 1 and l.open);
    try t.expectEqualStrings("Ben", l.name.slice());
    try p.wait(400);
    // Escape is back to all of them, and a click is another way.
    try p.press(.escape, .{});
    try t.expect(l.chooses());
    l.wake(p.h.now);
    try p.wait(400);
    const at = p.drawn("person", 2).?;
    try p.clickAt(at.x + 20, at.y + 20);
    try t.expectEqualStrings("guest", l.name.slice());
    try p.wait(400);
    // With only a text screen.
    try p.click("desktop");
    try p.wait(400);
    const last = p.drawn("session", 1).?;
    try p.clickAt(last.x + 40, last.y + last.h / 2);
    try t.expect(l.menu == .none and q.desktop == 1);
    try p.write("yes");
    try p.press(.enter, .{});
    // While it is tried nobody else can be chosen.
    l.list();
    try t.expect(!l.chooses());
    try p.answered();
    try t.expectEqualStrings("guest|exec \"${SHELL:-/bin/sh}\" -l|XDG_SESSION_TYPE=tty|", try told(&p, &b));
    try p.wait(400);
    try t.expect(p.open);
    // And next time it is them.
    q.who = 0;
    q.remember();
    try t.expect(q.who == 2 and q.desktop == 0);
}

test "the desktops are a list: by hand and by key, and typing goes on behind it" {
    const Layout = @FieldType(@import("../prefs.zig").Prefs.Lock, "layout");
    for ([_][2]u32{ .{ 1920, 1080 }, .{ 1280, 720 }, .{ 1024, 600 } }) |size| for (std.enums.values(Layout)) |layout| {
        var p: Play = undefined;
        try p.init(t.allocator, size, .one, .{ .lock = .{ .layout = layout } });
        defer p.deinit();
        const l = &p.l;
        const q = &p.people;
        p.login(2);
        for ([_][]const u8{ "GNOME", "i3", "A desktop with a name that goes on for much longer than any list is wide" }) |name| {
            var b: [200]u8 = undefined;
            q.offer(name[0..2], try std.fmt.bufPrint(&b, "[Desktop Entry]\nName={s}\nExec=x\n", .{name}), null);
        }
        try p.press(.enter, .{});
        try p.wait(400);
        try p.click("desktop");
        try p.wait(400);
        try t.expect(l.menu == .desktops and q.count == 5);
        // All of them are on the screen, each on a line of its own.
        var under: f32 = 0;
        for (0..q.count) |i| {
            const r = p.drawn("session", i) orelse return error.NotDrawn;
            try t.expect(r.x >= 0 and r.y > under and r.right() <= @as(f32, @floatFromInt(size[0])) and r.bottom() <= @as(f32, @floatFromInt(size[1])));
            under = r.y;
        }
        // Escape leaves only the list, and so does a press beside it.
        try p.press(.escape, .{});
        try t.expect(l.menu == .none and l.open and q.desktop == 0);
        try p.click("desktop");
        try p.clickAt(4, 4);
        try t.expect(l.menu == .none and l.open);
        // Up from the first is the last.
        try p.click("desktop");
        try p.press(.up, .{});
        try p.press(.up, .{});
        try t.expect(l.pick == 3 and q.desktop == 0);
        try p.press(.enter, .{});
        try t.expect(l.menu == .none and q.desktop == 3 and !l.job.runs());
        // Letters are the password, whatever is open.
        try p.click("desktop");
        try p.write("abc");
        try t.expect(l.menu == .none and l.ask.secret.count() == 3);
        // The other menu takes its place.
        try p.click("desktop");
        try p.click("power");
        try t.expect(l.menu == .power);
    };
}

test "a password has a caret behind it, and the mouse over it is one too" {
    var p: Play = undefined;
    try play(&p);
    defer p.deinit();
    const Look = struct {
        /// The first place of a line across the field, from the left, that has the caret's colour in all its height.
        fn caret(q: *Play) !?usize {
            const r = q.drawn("field", null) orelse return error.NotDrawn;
            const want = q.l.app.pal.hot;
            const mid: usize = @intFromFloat(r.y + r.h / 2);
            for (@intFromFloat(r.x + 8)..@intFromFloat(r.right() - 90)) |x| {
                for (mid - 8..mid + 8) |y| {
                    const c = q.h.pixels[y * 1280 + x];
                    const off = for ([3]f32{ want.r, want.g, want.b }, [_]u5{ 16, 8, 0 }) |a, s| {
                        if (@abs(a * 255 - @as(f32, @floatFromInt(c >> s & 255))) > 6) break true;
                    } else false;
                    if (off) break;
                } else return x;
            }
            return null;
        }
    };
    try p.press(.enter, .{});
    try p.wait(900);
    const empty = (try Look.caret(&p)) orelse return error.NoCaret;
    const at = p.drawn("field", null).?;
    p.h.move(at.x + 60, at.y + at.h / 2);
    try p.wait(100);
    try t.expect(p.l.over_words);
    p.h.move(5, 5);
    try p.wait(100);
    try t.expect(!p.l.over_words);
    try p.write("abc");
    try p.wait(600);
    const three = (try Look.caret(&p)) orelse return error.NoCaret;
    try t.expect(three > empty + 30);
    // All of it is picked: the next letter goes in its place, not behind it.
    try p.press(.a, .{ .ctrl = true });
    try p.wait(100);
    try t.expectEqual(null, try Look.caret(&p));
}

test "a name has the face they chose, before somebody is in and when the screen is locked" {
    for ([_]bool{ true, false }) |before| try chosenFace(before);
}
fn chosenFace(before: bool) !void {
    var p: Play = undefined;
    try play(&p);
    defer p.deinit();
    if (before) p.login(1);
    p.l.wake(p.h.now);
    var seen: [2]u32 = undefined;
    for (&seen, [_]u8{ 1, 3 }) |*s, hue| {
        var c = p.l.app.choices().*;
        c.me.hue = hue;
        p.l.app.store.set(c);
        p.l.app.stir();
        try p.wait(1200);
        const r = p.drawn("man", null) orelse return error.NotDrawn;
        s.* = p.h.pixels[@as(usize, @intFromFloat(r.bottom() - 4)) * 1280 + @as(usize, @intFromFloat(r.x + 13))];
    }
    try t.expect(seen[0] != seen[1]);
}

test "the login screen looks as it does for whoever is chosen" {
    var p: Play = undefined;
    try play(&p);
    defer p.deinit();
    p.login(2);
    const l = &p.l;
    var b: [16]u8 = undefined;
    const at = try sys.Path.join(&.{ p.dir.slice(), try std.fmt.bufPrint(&b, "{d}", .{std.os.linux.getuid()}) });
    try sys.makePath(at.slice(), 0o755);
    try zui.os.private_file.replace((try sys.Path.join(&.{ at.slice(), "settings.zon" })).slice(), ".{ .mode = .light, .accent = .blue_orange, .keyboard = .{ .layout = \"de\" }, .displays = .{ .{ .name = \"DP-1\", .scale = 150 } } }");
    l.wear(true);
    const c = @TypeOf(l.app).choices;
    try t.expect(l.app.pal.light and c(&l.app).accent == .blue_orange and c(&l.app).displays.len == 1);
    // The window program reads the keyboard from our own choices.
    const text = try zui.os.private_file.readAlloc(t.allocator, (try sys.Path.join(&.{ p.dir.slice(), ".config/ryo/settings.zon" })).z(), 10_000, null);
    defer t.allocator.free(text);
    try t.expect(std.mem.find(u8, text, "\"de\"") != null);
    // Ben shared nothing. The screens stay as they are while somebody looks at them.
    l.choose(1);
    try t.expect(!l.app.pal.light and c(&l.app).accent == .pond and c(&l.app).displays.len == 1);
    try t.expectEqualStrings("", c(&l.app).keyboard.layout);
    l.choose(0);
    try t.expect(l.app.pal.light);
}

test "the people have their room, however many there are, and nobody at all is no way in" {
    const Rect = zui.draw.Rect;
    const Layout = @FieldType(@import("../prefs.zig").Prefs.Lock, "layout");
    for ([_][2]u32{ .{ 1920, 1080 }, .{ 1280, 720 }, .{ 1024, 600 } }) |size| for (std.enums.values(Layout)) |layout| for ([_]usize{ 1, 2, 6, 9 }) |many| {
        var p: Play = undefined;
        try p.init(t.allocator, size, .one, .{ .lock = .{ .layout = layout } });
        defer p.deinit();
        p.login(many);
        p.l.list();
        try p.wait(600);
        var all: [people_most]Rect = undefined;
        for (0..many) |i| {
            const r = p.drawn("person", i) orelse return error.NotFound;
            errdefer std.debug.print("{any}, {t}, {d} of {d}: {any}\n", .{ size, layout, i, many, r });
            try t.expect(r.x >= 0 and r.y >= 0 and r.right() <= @as(f32, @floatFromInt(size[0])) and r.bottom() <= @as(f32, @floatFromInt(size[1])) - 32);
            for (all[0..i]) |o| try t.expect(r.x >= o.right() or o.x >= r.right() or r.y >= o.bottom() or o.y >= r.bottom());
            all[i] = r;
        }
        // One alone has nobody to change with.
        p.l.choose(0);
        try p.wait(400);
        try t.expectEqual(many > 1, p.drawn("who", null) != null);
        try t.expect(p.drawn("desktop", null) != null);
    };
    var p: Play = undefined;
    try play(&p);
    defer p.deinit();
    try p.asker("#!/bin/sh\necho right\n");
    p.login(0);
    for ([_]zui.input.Key{ .enter, .left, .right, .tab, .enter }) |k| try p.press(k, .{});
    try p.write("abc");
    try p.press(.enter, .{});
    try p.wait(400);
    try t.expect(!p.open and !p.l.job.runs());
}
const people_most = @import("people.zig").most;

test "which letters the keys give is said as it is: the person's choice, or the keyboard of the computer" {
    var p: Play = undefined;
    try play(&p);
    defer p.deinit();
    const Said = struct {
        fn here(q: *Play, words: []const u8) !bool {
            q.l.app.stir();
            try q.wait(200);
            for (q.h.ui.list.commands.items) |*c| switch (c.*) {
                .text => |*text| if (std.mem.eql(u8, q.h.ui.list.textOf(text), words)) return true,
                else => {},
            };
            return false;
        }
    };
    p.l.app.own_layout = .of("de");
    p.l.wake(p.h.now);
    try t.expect(try Said.here(&p, "DE"));
    var c = p.l.app.choices().*;
    c.keyboard.layout = "us";
    p.l.app.store.set(c);
    try t.expect(try Said.here(&p, "US"));
}
