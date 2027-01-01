//! Addresses of websites: what somebody typed, where a page's own links lead, and what a browser calls its window for one.

const std = @import("std");
const Allocator = std.mem.Allocator;

pub const longest = 2000;

/// A website's address, as a browser gets it: nothing in it that a .desktop file or a shell would take for its own.
pub const Address = struct {
    /// "https://example.com/news?page=1"
    all: []const u8,
    /// "example.com", without a port.
    host: []const u8,
    /// "/news"
    path: []const u8,
    /// Where the host, and its port, ends in `all`.
    root: usize,

    /// What is shown of it: "example.com/news".
    pub fn short(x: *const Address) []const u8 {
        const start = std.mem.find(u8, x.all, "://").? + 3;
        const s = std.mem.trimEnd(u8, x.all[start..], "/");
        return std.mem.cutPrefix(u8, s, "www.") orelse s;
    }
};

/// What somebody typed: "youtube.com" is enough. Null: it isn't the address of a website.
pub fn typed(a: Allocator, words: []const u8) Allocator.Error!?Address {
    const s = std.mem.trim(u8, words, " \t\r\n");
    if (std.mem.find(u8, s, "://") != null) return read(a, s);
    // A server on this computer seldom has a certificate.
    const own = std.ascii.startsWithIgnoreCase(s, "localhost") or std.mem.startsWith(u8, s, "127.");
    return read(a, try std.mem.concat(a, u8, &.{ if (own) "http://" else "https://", s }));
}

pub fn read(a: Allocator, s: []const u8) Allocator.Error!?Address {
    if (s.len > longest) return null;
    const way = for ([_][]const u8{ "https://", "http://" }) |w| {
        if (std.ascii.startsWithIgnoreCase(s, w)) break w;
    } else return null;
    const rest = s[way.len..];
    const end = std.mem.findAny(u8, rest, "/?#") orelse rest.len;
    // No name and password in front of it: nobody sees any more where such an address leads.
    const host, const port = std.mem.cutScalar(u8, rest[0..end], ':') orelse .{ rest[0..end], "" };
    if (host.len == 0 or host.len > 253 or host[0] == '.' or host[0] == '-') return null;
    var dots: usize = 0;
    for (host) |c| switch (c) {
        'a'...'z', 'A'...'Z', '0'...'9', '-' => {},
        '.' => dots += 1,
        else => return null,
    };
    // One word alone is a word, not a website.
    if (dots == 0 and !std.ascii.eqlIgnoreCase(host, "localhost")) return null;
    if (std.mem.find(u8, host, "..") != null) return null;
    for (port) |c| if (!std.ascii.isDigit(c)) return null;
    if (port.len > 5) return null;
    var out: std.ArrayList(u8) = .empty;
    try out.appendSlice(a, way);
    for (host) |c| try out.append(a, std.ascii.toLower(c));
    if (port.len > 0) {
        try out.append(a, ':');
        try out.appendSlice(a, port);
    }
    const root = out.items.len;
    if (end == rest.len or rest[end] != '/') try out.append(a, '/');
    for (rest[end..]) |c| switch (c) {
        'a'...'z', 'A'...'Z', '0'...'9', '-', '.', '_', '~', '/', '?', '#', '&', '=', '+', ',', ';', ':', '@', '!', '*', '%' => try out.append(a, c),
        else => try out.print(a, "%{X:0>2}", .{c}),
    };
    const all = out.items;
    const stop = std.mem.findAnyPos(u8, all, root, "?#") orelse all.len;
    return .{ .all = all, .host = all[way.len..][0..host.len], .path = all[root..stop], .root = root };
}

/// Where `link` on the page `from` leads. Null: nowhere on the web.
pub fn follow(a: Allocator, from: *const Address, link: []const u8) Allocator.Error!?Address {
    const s = std.mem.trim(u8, link, " \t\r\n");
    if (s.len == 0 or s.len > longest) return null;
    const colon = std.mem.findScalar(u8, s, ':') orelse s.len;
    if (colon < (std.mem.findAny(u8, s, "/?#") orelse s.len)) return read(a, s);
    if (std.mem.startsWith(u8, s, "//")) return read(a, try std.mem.concat(a, u8, &.{ from.all[0..std.mem.findScalar(u8, from.all, '/').?], s }));
    if (s[0] == '/') return read(a, try std.mem.concat(a, u8, &.{ from.all[0..from.root], s }));
    // Beside the page. curl takes "./" and "../" out.
    const folder = from.root + std.mem.findScalarLast(u8, from.path, '/').? + 1;
    return read(a, try std.mem.concat(a, u8, &.{ from.all[0..folder], s }));
}

/// What a browser made from Chromium calls the window of a website: its own short name, host and path, and the profile.
/// Seen with Chromium 159, Brave 1.101, Chrome 156 and Helium 0.23 on 2027-01-01.
pub fn windowName(a: Allocator, browser: []const u8, x: *const Address) Allocator.Error![]const u8 {
    const name = try std.mem.concat(a, u8, &.{ x.host, "_", x.path });
    for (name, 0..) |*c, i| switch (c.*) {
        '/', ':', '*' => c.* = '_',
        '.' => if (i == name.len - 1) {
            c.* = '_';
        },
        else => {},
    };
    return std.mem.concat(a, u8, &.{ browser, "-", name, "-Default" });
}

const t = std.testing;

test "what somebody types is an address, or it isn't" {
    var arena: std.heap.ArenaAllocator = .init(t.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    for ([_][2][]const u8{
        .{ " youtube.com ", "https://youtube.com/" },
        .{ "HTTP://Example.COM", "http://example.com/" },
        .{ "https://example.com/A b?x=$1", "https://example.com/A%20b?x=%241" },
        .{ "example.com?q=`a`\"\\", "https://example.com/?q=%60a%60%22%5C" },
        .{ "localhost:3000", "http://localhost:3000/" },
        .{ "127.0.0.1:8080/x", "http://127.0.0.1:8080/x" },
        .{ "example.com/ü", "https://example.com/%C3%BC" },
    }) |c| try t.expectEqualStrings(c[1], (try typed(a, c[0])).?.all);
    for ([_][]const u8{ "", "youtube", "file:///etc/passwd", "javascript://x.y/", "me:secret@example.com", "a b.com", "-x.com", "x..com", "example.com:http", "exa\nmple.com", "münchen.de", "https://" }) |s| try t.expectEqual(null, try typed(a, s));
    try t.expectEqualStrings("youtube.com/feed", (try typed(a, "https://www.youtube.com/feed/")).?.short());
}

test "where the links of a page lead" {
    var arena: std.heap.ArenaAllocator = .init(t.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const from = (try typed(a, "https://a.com:8/x/y.html?z=/q/")).?;
    for ([_][2][]const u8{
        .{ "/i.png", "https://a.com:8/i.png" },
        .{ "i.png?v=a:b", "https://a.com:8/x/i.png?v=a:b" },
        .{ "//cdn.b.com/i.png", "https://cdn.b.com/i.png" },
        .{ "http://b.com/i.png", "http://b.com/i.png" },
    }) |c| try t.expectEqualStrings(c[1], (try follow(a, &from, c[0])).?.all);
    for ([_][]const u8{ "", "data:image/png;base64,AAAA", "file:///etc/hostname" }) |s| try t.expectEqual(null, try follow(a, &from, s));
}

test "the window has the name that the browser gives it" {
    var arena: std.heap.ArenaAllocator = .init(t.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    // All of them as Chromium gave them.
    for ([_][2][]const u8{
        .{ "https://example.com", "chrome-example.com__-Default" },
        .{ "https://example.com/a/b%20c/?x=1#y", "chrome-example.com__a_b%20c_-Default" },
        .{ "http://example.com:8080/", "chrome-example.com__-Default" },
        .{ "https://docs.example.com/~me/x.html", "chrome-docs.example.com__~me_x.html-Default" },
        .{ "https://example.com/a:b*c", "chrome-example.com__a_b_c-Default" },
    }) |c| try t.expectEqualStrings(c[1], try windowName(a, "chrome", &(try typed(a, c[0])).?));
}
