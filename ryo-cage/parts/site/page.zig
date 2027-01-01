//! What a page says of itself: what it is called, and where its pictures are. It is read as it comes, never run, and a page
//! that says nonsense is one that says nothing.

const std = @import("std");
const Allocator = std.mem.Allocator;
const address = @import("address.zig");
const Address = address.Address;

pub const Picture = struct {
    at: Address,
    /// How wide it says it is. 0: it doesn't say; `any`: it fits every size.
    wide: u32,
    pub const any = std.math.maxInt(u32);
};

pub const Page = struct {
    /// The website's name, in its own words, and the page's title.
    site: []const u8 = "",
    title: []const u8 = "",
    /// The file with more about it (a "web app manifest").
    more: ?Address = null,
    pictures: std.ArrayList(Picture) = .empty,
};

/// More pictures than this nobody needs.
const most = 32;

pub fn read(a: Allocator, from: *const Address, html: []const u8) Allocator.Error!Page {
    var p: Page = .{};
    var app_name: []const u8 = "";
    var i: usize = 0;
    while (std.mem.findScalarPos(u8, html, i, '<')) |start| {
        i = start + 1;
        const rest = html[i..];
        if (std.mem.startsWith(u8, rest, "!--")) {
            i = (std.mem.findPos(u8, html, i, "-->") orelse return p) + 3;
        } else if (is(rest, "script") or is(rest, "style")) {
            // What lies in them isn't the page.
            const close = if (is(rest, "script")) "</script" else "</style";
            i = std.ascii.findIgnoreCasePos(html, i, close) orelse break;
        } else if (is(rest, "title")) {
            const from_ = (std.mem.findScalarPos(u8, html, i, '>') orelse break) + 1;
            const to = std.mem.findScalarPos(u8, html, from_, '<') orelse break;
            // Drawings inside a page have titles too.
            if (p.title.len == 0) p.title = try plain(a, html[from_..to]);
            i = to;
        } else if (is(rest, "meta")) {
            const g: Tag = .of(rest);
            const about = g.get("property") orelse g.get("name") orelse continue;
            const words = g.get("content") orelse continue;
            if (std.ascii.eqlIgnoreCase(about, "og:site_name")) p.site = try plain(a, words);
            if (std.ascii.eqlIgnoreCase(about, "application-name") or std.ascii.eqlIgnoreCase(about, "apple-mobile-web-app-title")) app_name = try plain(a, words);
        } else if (is(rest, "link")) {
            const g: Tag = .of(rest);
            const rel = g.get("rel") orelse continue;
            const at = try address.follow(a, from, try plain(a, g.get("href") orelse continue)) orelse continue;
            if (has(rel, "manifest")) p.more = at;
            const apple = has(rel, "apple-touch-icon") or has(rel, "apple-touch-icon-precomposed");
            if ((apple or has(rel, "icon")) and p.pictures.items.len < most) {
                const wide = widest(g.get("sizes") orelse "");
                const drawing = std.mem.endsWith(u8, at.path, ".svg");
                // Apple's is 180 wide unless it says otherwise.
                try p.pictures.append(a, .{ .at = at, .wide = if (drawing) Picture.any else if (apple and wide == 0) 180 else wide });
            }
        }
    }
    if (app_name.len > 0) p.site = app_name;
    return p;
}

/// The manifest: a name that is meant for an app, and pictures that are. What it says counts more than the page.
pub fn readMore(a: Allocator, p: *Page, from: *const Address, text: []const u8) Allocator.Error!void {
    const all = std.json.parseFromSliceLeaky(std.json.Value, a, std.mem.cutPrefix(u8, text, "\xef\xbb\xbf") orelse text, .{}) catch |err| return if (err == error.OutOfMemory) error.OutOfMemory else {};
    if (all != .object) return;
    for ([_][]const u8{ "short_name", "name" }) |key| {
        const s = try plain(a, string(all.object.get(key)) orelse continue);
        // The long one only if it has room below an icon.
        if (s.len > 0 and (s.len <= 20 or std.mem.eql(u8, key, "short_name"))) p.site = s;
    }
    const icons = all.object.get("icons") orelse return;
    if (icons != .array) return;
    for (icons.array.items) |x| {
        if (x != .object or p.pictures.items.len >= most) continue;
        // Others are only a shape in one colour, or have room around them for a phone to cut off.
        if (string(x.object.get("purpose"))) |purpose| if (!has(purpose, "any")) continue;
        const at = try address.follow(a, from, string(x.object.get("src")) orelse continue) orelse continue;
        try p.pictures.append(a, .{ .at = at, .wide = if (std.mem.endsWith(u8, at.path, ".svg")) Picture.any else widest(string(x.object.get("sizes")) orelse "") });
    }
}

/// What it is called in a menu.
pub fn name(a: Allocator, p: *const Page, at: *const Address) Allocator.Error![]const u8 {
    if (p.site.len > 0) return short(p.site);
    // "Front page | The Paper": the part with the website's own name in it, or the first.
    const own = ownName(at.host);
    var rest = p.title;
    var first: []const u8 = "";
    while (rest.len > 0) {
        var end = rest.len;
        var skip: usize = 0;
        for ([_][]const u8{ " | ", " - ", " – ", " — ", " · ", " • ", ": " }) |between| if (std.mem.find(u8, rest, between)) |k| if (k < end) {
            end = k;
            skip = between.len;
        };
        const part = std.mem.trim(u8, rest[0..end], " ");
        if (first.len == 0) first = part;
        if (part.len > 0 and std.ascii.findIgnoreCase(try without(a, part, ' '), own) != null) return short(part);
        rest = rest[end + skip ..];
    }
    if (first.len > 0) return short(first);
    const out = try a.dupe(u8, own);
    out[0] = std.ascii.toUpper(out[0]);
    return out;
}

/// "example" of "www.example.co.uk".
fn ownName(host: []const u8) []const u8 {
    const h = std.mem.cutPrefix(u8, host, "www.") orelse host;
    var longest: []const u8 = "";
    var parts = std.mem.splitScalar(u8, h, '.');
    while (parts.next()) |part| if (parts.rest().len > 0 and part.len > longest.len) {
        longest = part;
    };
    return if (longest.len > 0) longest else h;
}
fn short(s: []const u8) []const u8 {
    if (s.len <= 48) return s;
    var n: usize = 48;
    while (n > 0 and s[n] & 0xc0 == 0x80) n -= 1;
    return std.mem.trimEnd(u8, s[0..n], " ");
}
fn without(a: Allocator, s: []const u8, c: u8) Allocator.Error![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    for (s) |x| if (x != c) try out.append(a, x);
    return out.items;
}

fn string(v: ?std.json.Value) ?[]const u8 {
    return if (v) |x| if (x == .string) x.string else null else null;
}
/// Whether `tag` starts here.
fn is(rest: []const u8, tag: []const u8) bool {
    return rest.len > tag.len and std.ascii.startsWithIgnoreCase(rest, tag) and (std.ascii.isWhitespace(rest[tag.len]) or rest[tag.len] == '>' or rest[tag.len] == '/');
}
/// One of the words in `all`.
fn has(all: []const u8, word: []const u8) bool {
    var words = std.mem.tokenizeAny(u8, all, " \t\r\n");
    while (words.next()) |w| if (std.ascii.eqlIgnoreCase(w, word)) return true;
    return false;
}
/// "48x48 96x96" is 96, "any" is every size.
fn widest(sizes: []const u8) u32 {
    var out: u32 = 0;
    var words = std.mem.tokenizeAny(u8, sizes, " \t\r\n");
    while (words.next()) |w| {
        if (std.ascii.eqlIgnoreCase(w, "any")) return Picture.any;
        const n = std.fmt.parseInt(u16, w[0 .. std.mem.findAny(u8, w, "xX") orelse continue], 10) catch continue;
        out = @max(out, n);
    }
    return out;
}

/// The words in a tag, one `name="value"` after the other.
const Tag = struct {
    text: []const u8,

    /// `rest`: from the tag's name on, as far as the page goes. It ends at the first ">" that isn't in quotes.
    fn of(rest: []const u8) Tag {
        var in: u8 = 0;
        for (rest, 0..) |c, n| if (in != 0) {
            if (c == in) in = 0;
        } else switch (c) {
            '"', '\'' => in = c,
            '>' => return .{ .text = rest[0..n] },
            else => {},
        };
        return .{ .text = "" };
    }
    fn get(g: Tag, key: []const u8) ?[]const u8 {
        const s = g.text;
        var i = std.mem.findAny(u8, s, " \t\r\n/") orelse return null;
        while (i < s.len) {
            while (i < s.len and (std.ascii.isWhitespace(s[i]) or s[i] == '/')) i += 1;
            const from = i;
            while (i < s.len and !std.ascii.isWhitespace(s[i]) and s[i] != '=' and s[i] != '/') i += 1;
            const its = s[from..i];
            while (i < s.len and std.ascii.isWhitespace(s[i])) i += 1;
            var value: []const u8 = "";
            if (i < s.len and s[i] == '=') {
                i += 1;
                while (i < s.len and std.ascii.isWhitespace(s[i])) i += 1;
                if (i < s.len and (s[i] == '"' or s[i] == '\'')) {
                    const to = std.mem.findScalarPos(u8, s, i + 1, s[i]) orelse s.len;
                    value = s[i + 1 .. to];
                    i = @min(s.len, to + 1);
                } else {
                    const at = i;
                    while (i < s.len and !std.ascii.isWhitespace(s[i])) i += 1;
                    value = s[at..i];
                }
            }
            if (its.len == 0) i += 1 else if (std.ascii.eqlIgnoreCase(its, key)) return value;
        }
        return null;
    }
};

/// Words as they are shown: in one line, with the signs that HTML writes in another way. Empty if they can't be.
pub fn plain(a: Allocator, s: []const u8) Allocator.Error![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    var i: usize = 0;
    while (i < s.len) {
        var sign: u21 = s[i];
        var long: usize = 1;
        if (s[i] == '&') if (std.mem.findScalarPos(u8, s, i, ';')) |end| if (end - i <= 9) if (signOf(s[i + 1 .. end])) |x| {
            sign = x;
            long = end + 1 - i;
        };
        if (long == 1 and s[i] >= 0x80) {
            try out.append(a, s[i]);
        } else if (sign <= ' ' or sign == 0x7f or sign == 0xa0) {
            if (out.items.len > 0 and out.items[out.items.len - 1] != ' ') try out.append(a, ' ');
        } else {
            var b: [4]u8 = undefined;
            try out.appendSlice(a, b[0 .. std.unicode.utf8Encode(sign, &b) catch 0]);
        }
        i += long;
    }
    const words = std.mem.trim(u8, out.items, " ");
    if (!std.unicode.utf8ValidateSlice(words)) return "";
    // Nothing that turns a line around or hides in it.
    var signs: std.unicode.Utf8Iterator = .{ .bytes = words, .i = 0 };
    while (signs.nextCodepoint()) |c| switch (c) {
        0x80...0x9f, 0x200b...0x200f, 0x2028...0x202e, 0x2060...0x2069, 0xfeff => return "",
        else => {},
    };
    return words;
}
fn signOf(s: []const u8) ?u21 {
    const named = [_]struct { []const u8, u21 }{ .{ "amp", '&' }, .{ "lt", '<' }, .{ "gt", '>' }, .{ "quot", '"' }, .{ "apos", '\'' }, .{ "nbsp", ' ' }, .{ "middot", '·' }, .{ "ndash", '–' }, .{ "mdash", '—' } };
    for (named) |n| if (std.mem.eql(u8, n[0], s)) return n[1];
    if (s.len < 2 or s[0] != '#') return null;
    return if (s[1] == 'x' or s[1] == 'X') std.fmt.parseInt(u21, s[2..], 16) catch null else std.fmt.parseInt(u21, s[1..], 10) catch null;
}

const t = std.testing;

test "a page's name and pictures, also from one that is written badly" {
    var arena: std.heap.ArenaAllocator = .init(t.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const at = (try address.typed(a, "www.paper.co.uk/news/")).?;
    const p = try read(a, &at,
        \\<!doctype html><head><!-- <title>no</title> --><script>"<title>no</title>"</script>
        \\<TITLE>Today &amp; tomorrow
        \\ | The Paper</TITLE><svg><title>A star</title></svg>
        \\<link rel="shortcut icon" href=/f.ico sizes="16x16 48x48"><link href='big.png?a=1&amp;b=2' rel='apple-touch-icon'>
        \\<link rel=icon href="//cdn.x.com/i.svg"><link rel="stylesheet" href="x.css"><link rel="manifest" href="/m.json"/>
        \\<link rel="icon" href="data:image/png;base64,AAAA"><meta name=description content="a > b"><link rel="icon
    );
    try t.expectEqualStrings("Today & tomorrow | The Paper", p.title);
    try t.expectEqualStrings("The Paper", try name(a, &p, &at));
    try t.expectEqualStrings("https://www.paper.co.uk/m.json", p.more.?.all);
    try t.expectEqual(3, p.pictures.items.len);
    try t.expectEqual(48, p.pictures.items[0].wide);
    try t.expectEqualStrings("https://www.paper.co.uk/news/big.png?a=1&b=2", p.pictures.items[1].at.all);
    try t.expectEqual(Picture.any, p.pictures.items[2].wide);
    // One that says nothing goes by its address.
    try t.expectEqualStrings("Paper", try name(a, &.{}, &at));
    // The website's own word for itself counts first.
    const q = try read(a, &at, "<meta property='og:site_name' content='Paper&#8217;s'><title>x</title>");
    try t.expectEqualStrings("Paper’s", try name(a, &q, &at));
    for ([_][]const u8{ "", "<", "<link", "<link rel", "<meta name='x", "<title>", "<script>", "<!--", "<link rel= href= >", "<title>\xff</title>", "<title>a\xe2\x80\xaeb</title>" }) |bad| {
        const b = try read(a, &at, bad);
        try t.expectEqualStrings("Paper", try name(a, &b, &at));
    }
}

test "the manifest's name and pictures, and one that is nonsense" {
    var arena: std.heap.ArenaAllocator = .init(t.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const at = (try address.typed(a, "x.com/m/site.json")).?;
    var p: Page = .{ .site = "X of the page" };
    try readMore(a, &p, &at, "{\"name\":\"X, all there is to say and more\",\"short_name\":\"X\",\"icons\":[{\"src\":\"a.png\",\"sizes\":\"192x192\"},{\"src\":\"b.png\",\"sizes\":\"512x512\",\"purpose\":\"maskable\"},{\"src\":5},7,{\"src\":\"c.svg\",\"purpose\":\"any maskable\"}]}");
    try t.expectEqualStrings("X", p.site);
    try t.expectEqual(2, p.pictures.items.len);
    try t.expectEqualStrings("https://x.com/m/a.png", p.pictures.items[0].at.all);
    for ([_][]const u8{ "", "[]", "{", "{\"icons\":1,\"name\":{}}", "nothing" }) |bad| try readMore(a, &p, &at, bad);
    try t.expectEqualStrings("X", p.site);
}
