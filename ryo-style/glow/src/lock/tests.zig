//! A fault never opens it: each way in which asking can go wrong, and what a person or a cat on the keyboard can do.

const std = @import("std");
const zui = @import("zui");
const scenes = @import("scenes.zig");
const state = @import("state.zig");
const sky = @import("sky.zig");
const Play = scenes.Play;
const t = std.testing;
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
    try t.expect(p.l.menu);
    try p.wait(400);
    try p.press(.escape, .{});
    try t.expect(!p.l.menu and p.l.awake);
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

test "every scene is drawn, and only what changed is drawn again" {
    for (&scenes.scenes) |*s| {
        var p: Play = undefined;
        try p.init(t.allocator, s.size, s.scale, s.choices);
        defer p.deinit();
        p.h.check_every_frame = true;
        try s.run(&p);
        try t.expect(!p.open);
    }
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
