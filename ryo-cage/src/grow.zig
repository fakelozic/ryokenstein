//! Short words that grow while they are typed: "addr" and a space, and the address stands there.
//!
//! Here is what was typed since the last space, and what it grows into; `focus.zig` presses the keys. It lives in the
//! window program because the keys pass through here on their way to every app, old X11 ones and terminals too, and
//! so nobody else has to hear them. Never more than one word is held, only in memory, and none at all as long as a
//! person has no short words.
//!
//! What stands before the caret isn't known, only what was typed. Where that no longer says it (a letter was held
//! until it repeated, Backspace went back past the beginning), nothing grows until the next space.

const std = @import("std");

pub const Short = struct {
    from: []const u8,
    to: []const u8,

    /// In letters.
    pub const longest = 32;
    pub const longest_to = 500;
};

pub const Grow = struct {
    short: []const Short = &.{},
    /// Which they are.
    key: u64 = 0,
    word: [room]u21 = undefined,
    len: usize = 0,
    /// Nothing stands before the first letter of `word`, as far as anybody knows.
    whole: bool = true,
    /// The letter that is held, and since when.
    held: ?struct { code: u32, at: u32 } = null,

    /// One more than the longest, to see what is before it.
    const room = Short.longest + 1;

    /// The mouse, an arrow or a shortcut: a new word begins.
    pub fn begin(g: *Grow) void {
        g.len = 0;
        g.whole = true;
        g.held = null;
    }
    pub fn lose(g: *Grow) void {
        g.len = 0;
        g.whole = false;
        g.held = null;
    }

    pub fn letter(g: *Grow, sign: u21) void {
        if (sign == ' ') return g.begin();
        if (g.len == room) {
            std.mem.copyForwards(u21, g.word[0 .. room - 1], g.word[1..]);
            g.len -= 1;
            g.whole = false;
        }
        g.word[g.len] = sign;
        g.len += 1;
    }
    pub fn back(g: *Grow) void {
        if (g.len == 0) g.whole = false else g.len -= 1;
    }

    /// What the word becomes, now that it is over.
    pub const Found = struct {
        /// So many letters go.
        take: usize,
        to: []const u8,
        /// It was written with a capital, so the long one begins with one.
        capital: bool,
    };
    pub fn found(g: *const Grow) ?Found {
        for ([_]bool{ false, true }) |capital| for (g.short) |s| if (g.ends(s.from, capital)) |n| return .{ .take = n, .to = s.to, .capital = capital };
        return null;
    }
    /// How many letters, if the word ends with it and nothing that belongs to it is before.
    fn ends(g: *const Grow, from: []const u8, capital: bool) ?usize {
        const word = g.word[0..g.len];
        const n = std.unicode.utf8CountCodepoints(from) catch return null;
        if (n == 0 or n > word.len or n > Short.longest) return null;
        const start = word.len - n;
        if (if (start == 0) !g.whole else !opens(word[start - 1])) return null;
        var it = (std.unicode.Utf8View.init(from) catch return null).iterator();
        var i = start;
        while (it.nextCodepoint()) |c| : (i += 1) {
            const wanted = if (capital and i == start) upper(c) else c;
            // One that has no capital was looked for already.
            if (capital and i == start and wanted == c) return null;
            if (word[i] != wanted) return null;
        }
        return n;
    }

    /// The signs of `to`, as they are to be typed. Null: it is empty, too long or broken.
    pub fn signs(f: *const Found, out: *[Short.longest_to]u21) ?[]const u21 {
        var it = (std.unicode.Utf8View.init(f.to) catch return null).iterator();
        var n: usize = 0;
        while (it.nextCodepoint()) |c| {
            if (n == out.len or c < 0x20 or c == 0x7f) return null;
            out[n] = if (n == 0 and f.capital) upper(c) else c;
            n += 1;
        }
        return if (n == 0) null else out[0..n];
    }
};

/// After these a word is over.
pub fn closes(sign: u21) bool {
    return switch (sign) {
        ' ', '.', ',', ';', ':', '!', '?', ')', ']', '}', '"', '\'', 0xbb, 0x2019, 0x201d, 0x2026 => true,
        else => false,
    };
}
/// A word may begin right after these. Not after "/" or "@": that is the middle of something.
fn opens(sign: u21) bool {
    return switch (sign) {
        '(', '[', '{', '"', '\'', ',', ';', 0xa1, 0xab, 0xbf, 0x2018, 0x201c, 0x201e => true,
        else => false,
    };
}

extern fn xkb_utf32_to_keysym(sign: u32) u32;
extern fn xkb_keysym_to_utf32(sym: u32) u32;
extern fn xkb_keysym_to_upper(sym: u32) u32;
fn upper(c: u21) u21 {
    const u = xkb_keysym_to_utf32(xkb_keysym_to_upper(xkb_utf32_to_keysym(c)));
    return if (u == 0 or u > 0x10ffff) c else @intCast(u);
}

const t = std.testing;

fn typed(g: *Grow, words: []const u8) !void {
    var it = (try std.unicode.Utf8View.init(words)).iterator();
    while (it.nextCodepoint()) |c| g.letter(c);
}

test "a short word is found at its end, and only as a word of its own" {
    const all = [_]Short{ .{ .from = "addr", .to = "12 Long Road" }, .{ .from = "Addr", .to = "the other" }, .{ .from = ";m", .to = "me" }, .{ .from = "öl", .to = "über" }, .{ .from = "", .to = "never" } };
    for ([_]struct { []const u8, ?[]const u8, bool }{
        .{ "addr", "12 Long Road", false },
        .{ "so addr", "12 Long Road", false },
        .{ "(addr", "12 Long Road", false },
        .{ "Addr", "the other", false },
        .{ "ADDR", null, false },
        .{ "xaddr", null, false },
        .{ "x.org/addr", null, false },
        .{ "me@addr", null, false },
        .{ "addre", null, false },
        .{ ";m", "me", false },
        .{ "Öl", "über", true },
        .{ "", null, false },
        // Longer than what is kept.
        .{ "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaddr", null, false },
    }) |x| {
        var g: Grow = .{ .short = &all };
        try typed(&g, x[0]);
        const f = g.found();
        errdefer std.debug.print("{s}\n", .{x[0]});
        if (x[1]) |to| {
            try t.expectEqualStrings(to, f.?.to);
            try t.expectEqual(x[2], f.?.capital);
        } else try t.expectEqual(null, f);
    }
}

test "what isn't known for sure doesn't grow, until the next space" {
    var g: Grow = .{ .short = &.{.{ .from = "my", .to = "my own" }} };
    try typed(&g, "myx");
    g.back();
    try t.expect(g.found() != null);
    for (0..3) |_| g.back();
    try typed(&g, "my");
    try t.expectEqual(null, g.found());
    try typed(&g, " my");
    try t.expect(g.found() != null);
    g.lose();
    try typed(&g, "my");
    try t.expectEqual(null, g.found());
    g.begin();
    try typed(&g, "my");
    try t.expect(g.found() != null);
}

test "a text that can't be typed is none" {
    var room: [Short.longest_to]u21 = undefined;
    for ([_][]const u8{ "", "two\nlines", "\xff", "a\x00", &@as([501]u8, @splat('a')) }) |bad| try t.expectEqual(null, Grow.signs(&.{ .take = 1, .to = bad, .capital = false }, &room));
    try t.expectEqualSlices(u21, &.{ 0xdc, 'b', 0x2192 }, Grow.signs(&.{ .take = 1, .to = "üb→", .capital = true }, &room).?);
}
