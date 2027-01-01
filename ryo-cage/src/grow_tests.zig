//! Short words that grow, as an app sees them: it gets keys, and what it makes of them is compared.

const std = @import("std");
const testing = std.testing;
const t = @import("tests.zig");
const Desk = t.Desk;
const it = @import("input_tests.zig");
const Person = it.Person;
const wt = @import("window_tests.zig");
const key = wt.key;
const Choices = @import("choices.zig").Choices;
const Short = @import("grow.zig").Short;
const Keyboard = @import("keyboard.zig").Keyboard;

const space = 57;
const dot = 52;
const altgr = 100;

/// An app with one line of text.
const Writer = struct {
    d: Desk,
    k: Person,
    line: [1000]u8 = undefined,
    len: usize = 0,
    /// It reads keys by the layout it was given, and by itself.
    own: Keyboard,

    fn init(w: *Writer, short: []const Short) !void {
        w.d = try .init(testing.allocator, 400, 300, 120);
        try w.k.init(&w.d, 0, 0, 200, 100, 0);
        w.len = 0;
        w.own = try w.d.server.focus.keyboard.with(@splat(0));
        try w.choose(short);
    }
    fn deinit(w: *Writer) void {
        w.own.deinit();
        w.k.deinit();
        w.d.deinit();
    }
    fn choose(w: *Writer, short: []const Short) !void {
        w.d.server.choose(&.{ .keyboard = .{ .short = short } }, &.{}, 12);
        w.d.turn();
        try w.again();
    }
    fn again(w: *Writer) !void {
        const now = &w.d.server.focus.keyboard;
        const new = try now.with(now.signs);
        w.own.deinit();
        w.own = new;
        try w.k.hands.forget(&w.d);
    }
    /// A key after the other, each let go before the next.
    fn types(w: *Writer, words: []const u8) !void {
        for (words) |c| {
            const can = w.own.strokes();
            const q = can.of(c).?;
            if (q.shift) wt.hold(&w.d, key.shift);
            if (q.altgr) wt.hold(&w.d, altgr);
            wt.press(&w.d, &.{q.code});
            if (q.altgr) wt.let(&w.d, altgr);
            if (q.shift) wt.let(&w.d, key.shift);
        }
    }
    /// What the app has by now.
    fn expect(w: *Writer, want: []const u8) !void {
        try w.k.app.sync(&w.d);
        const h = &w.k.hands;
        var words = std.mem.tokenizeScalar(u8, h.buf[0..h.len], ' ');
        while (words.next()) |s| for ([_][]const u8{ "down", "up" }, 0..) |which, up| if (std.mem.startsWith(u8, s, which)) {
            const code = try std.fmt.parseInt(u32, s[which.len..], 10);
            if (up == 0) w.writes(code);
            _ = w.own.press(code, up == 0);
        };
        h.len = 0;
        try testing.expectEqualStrings(want, w.line[0..w.len]);
        // Nothing stays down for the app that no finger is on.
        if (w.d.server.focus.down_count == 0) try testing.expectEqual(0, w.own.mods().down);
        w.len = 0;
    }
    fn writes(w: *Writer, code: u32) void {
        if (code == key.backspace) {
            while (w.len > 0) {
                w.len -= 1;
                if (w.line[w.len] & 0xc0 != 0x80) break;
            }
            return;
        }
        const sign = w.own.writes(code);
        if (sign == '\r') return w.add('\n');
        if (sign >= 0x20 and sign != 0x7f) w.add(sign);
    }
    fn add(w: *Writer, sign: u21) void {
        w.len += std.unicode.utf8Encode(sign, w.line[w.len..]) catch unreachable;
    }
};

const all = [_]Short{
    .{ .from = "addr", .to = "12 Long Road, 8000 Town" },
    .{ .from = "sig", .to = "Best, me@paper.com!" },
    .{ .from = "go", .to = "→ ünder 😀" },
};

test "a short word grows at a space, a sign and Enter, in the middle of other words" {
    var w: Writer = undefined;
    try w.init(&all);
    defer w.deinit();
    try w.types("to addr now");
    try w.expect("to 12 Long Road, 8000 Town now");
    try w.types(" (sig) Addr! addrs xaddr ");
    try w.expect(" (Best, me@paper.com!) 12 Long Road, 8000 Town! addrs xaddr ");
    try w.types("addr");
    wt.press(&w.d, &.{key.enter});
    try w.expect("12 Long Road, 8000 Town\n");
}

test "signs the keyboard doesn't have are typed too, and nothing is added when nothing is missing" {
    var w: Writer = undefined;
    try w.init(&all);
    defer w.deinit();
    try w.types("go Go ");
    try w.expect("→ ünder 😀 → ünder 😀 ");
    const big = w.k.hands.keymap.?.size;
    try w.choose(all[0..2]);
    try testing.expect(w.k.hands.keymap.?.size < big);
    // The same ones again tell no app anything.
    w.d.server.choose(&.{ .keyboard = .{ .short = all[0..2] } }, &.{}, 12);
    try w.k.hands.expect(&w.d, "", .{});
    // They come along to another layout.
    try w.choose(&all);
    w.d.server.focus.setKeyboard(&w.d.server, try .init(.{ .layout = "de" }));
    try w.again();
    try w.types("go ");
    try w.expect("→ ünder 😀 ");
    // There these two need AltGr and Shift, and the last key is held with Shift.
    try w.types("sig!");
    try w.expect("Best, me@paper.com!!");
}

test "who types fast holds two keys at once, and the app gets each of them once" {
    var w: Writer = undefined;
    try w.init(&.{.{ .from = "ab", .to = "bb" }});
    defer w.deinit();
    const a = 30;
    const b = 48;
    wt.press(&w.d, &.{a});
    wt.hold(&w.d, b);
    wt.hold(&w.d, space);
    wt.let(&w.d, b);
    wt.let(&w.d, space);
    try w.k.hands.expect(&w.d, "down30 up30 down48 up48 down14 up14 down14 up14 down48 up48 down48 up48 down57 up57", .{});
    try w.types("ab");
    // The sign needs Shift, and the long word doesn't.
    wt.hold(&w.d, key.shift);
    wt.hold(&w.d, 2);
    wt.let(&w.d, 2);
    wt.let(&w.d, key.shift);
    try w.expect("bb!");
    // Caps Lock doesn't turn the long word around.
    wt.press(&w.d, &.{58});
    try w.expect("");
    try w.types("AB ");
    try w.expect("AB ");
    wt.press(&w.d, &.{ key.shift, a });
    wt.press(&w.d, &.{ key.shift, b });
    wt.press(&w.d, &.{space});
    try w.expect("bb ");
}

test "where the caret may be elsewhere, or a key is a command, nothing grows" {
    var w: Writer = undefined;
    try w.init(&all);
    defer w.deinit();
    const f = &w.d.server.focus;
    // A click, an arrow or a shortcut in between: what was typed before is no beginning.
    for (0..3) |n| {
        try w.types("ad");
        switch (n) {
            0 => {
                it.go(&w.d, 50, 50);
                it.click(&w.d);
            },
            1 => wt.press(&w.d, &.{key.left}),
            else => wt.press(&w.d, &.{ key.ctrl, 30 }),
        }
        try w.types("dr ");
        try w.k.hands.forget(&w.d);
        try w.again();
    }
    // Held so long that the app wrote it more than once.
    try w.types("add");
    wt.hold(&w.d, 19);
    w.d.server.time +%= 400;
    wt.let(&w.d, 19);
    try w.types(" ");
    try w.expect("addr ");
    // Back past the beginning.
    for (0..2) |_| wt.press(&w.d, &.{key.backspace});
    try w.types("addr ");
    try w.expect("addr ");
    try w.types("addr ");
    try w.expect("12 Long Road, 8000 Town ");
    // Shift+Tab goes back to the field before.
    try w.types("addr");
    wt.press(&w.d, &.{ key.shift, key.tab });
    try w.expect("addr");
    // Ctrl+Space and the like.
    try w.types("addr");
    wt.press(&w.d, &.{ key.ctrl, space });
    try w.expect("addr");
    try testing.expectEqual(0, f.down_count);
}

test "without short words nobody listens, and what is too long or broken never grows" {
    var w: Writer = undefined;
    try w.init(&.{});
    defer w.deinit();
    try w.types("addr ");
    try w.expect("addr ");
    try testing.expectEqual(0, w.d.server.focus.grow.len);
    try w.choose(&.{ .{ .from = "addr", .to = "" }, .{ .from = "b", .to = "two\nlines" }, .{ .from = "c", .to = &@as([501]u8, @splat('x')) }, .{ .from = "d", .to = "\xff" } });
    try w.types("addr b c d ");
    try w.expect("addr b c d ");
    try testing.expect(!w.k.app.broken);
}
