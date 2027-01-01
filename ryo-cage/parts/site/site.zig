//! A website as an app: a .desktop file that opens it in a window of its own, and its picture. Browsers made from Chromium
//! can do that (`--app`), and they do the rest: this is no browser. What we write are the files they would write
//! themselves ("Install page as app"), so every menu and dock knows such an app, on other desktops too.

const std = @import("std");
const zui = @import("zui");
const apps = @import("apps");
const pictures = @import("pictures");
pub const address = @import("address.zig");
pub const page = @import("page.zig");
const sys = zui.os.sys;
const spawn = zui.os.spawn;
const linux = std.os.linux;
const Allocator = std.mem.Allocator;
const Address = address.Address;

/// Every app made here begins with this.
pub const mark = "ryo-site-";

/// The browsers that can, and the short name each gives its windows. The first ones are taken before the others.
const browsers = [_][2][]const u8{
    .{ "chromium", "chrome" },      .{ "org.chromium.Chromium", "chrome" },
    .{ "google-chrome", "chrome" }, .{ "com.google.Chrome", "chrome" },
    .{ "brave-browser", "brave" },  .{ "com.brave.Browser", "brave" },
    .{ "helium", "chrome" },
};
pub const Browser = struct { app: *const apps.App, calls: []const u8 };

/// The one somebody chose for the web if it can, or else the first that is there.
pub fn browserOf(all: *const apps.Apps, chosen: []const u8) ?Browser {
    for ([_]bool{ true, false }) |own| for (browsers) |b| {
        if (own and !std.mem.eql(u8, b[0], chosen)) continue;
        if (all.find(b[0])) |x| return .{ .app = x, .calls = b[1] };
    };
    return null;
}

pub const Made = struct { id: []const u8, name: []const u8 };
pub const Error = error{ NoAddress, NoBrowser, NotThere, NoFolder, NameTooLong } || Allocator.Error || sys.Error;

/// Makes the app, or makes it anew. `chosen`: the browser for links.
pub fn add(a: Allocator, env: sys.Environ, all: *const apps.Apps, words: []const u8, chosen: []const u8) Error!Made {
    const at = try address.typed(a, words) orelse return error.NoAddress;
    const browser = browserOf(all, chosen) orelse return error.NoBrowser;
    // A page that is refused to us, a browser may still get. Only where nobody answers there is no website.
    const got = try fetch(a, env, &at) orelse return error.NotThere;
    var p: page.Page = if (got.good) try page.read(a, &got.at, got.body) else .{};
    if (p.more) |*more| if (try fetch(a, env, more)) |m| if (m.good) try page.readMore(a, &p, &m.at, m.body);
    const name = try page.name(a, &p, &at);
    const id = try idOf(a, &at);
    const icon = try iconFile(env, id);
    const picture = try pictureOf(a, env, &p, &got.at, &at);
    if (picture) |png| {
        try sys.makePath(std.fs.path.dirname(icon.slice()).?, 0o755);
        try zui.os.private_file.replace(icon.slice(), png);
        _ = linux.chmod(icon.z(), 0o644);
    } else _ = linux.unlink(icon.z());
    const file = try entryFile(env, id);
    try sys.makePath(std.fs.path.dirname(file.slice()).?, 0o755);
    try zui.os.private_file.replace(file.slice(), try entry(a, env, &at, name, id, browser));
    _ = linux.chmod(file.z(), 0o644);
    return .{ .id = id, .name = name };
}

/// Takes the app away. What the browser keeps of the website stays with the browser.
pub fn remove(env: sys.Environ, id: []const u8) Error!void {
    if (!ours(id)) return error.NotThere;
    const file = try entryFile(env, id);
    _ = linux.unlink((try iconFile(env, id)).z());
    _ = sys.check(linux.unlink(file.z())) catch |err| return if (err == error.NotFound) error.NotThere else err;
}

pub fn ours(id: []const u8) bool {
    if (!std.mem.startsWith(u8, id, mark) or id.len == mark.len) return false;
    for (id) |c| if (!std.ascii.isAlphanumeric(c) and c != '-' and c != '.' and c != '_') return false;
    return std.mem.find(u8, id, "..") == null;
}

fn idOf(a: Allocator, at: *const Address) ![]const u8 {
    const words = at.short();
    var out: std.ArrayList(u8) = .empty;
    try out.appendSlice(a, mark);
    for (words[0..@min(words.len, 80)]) |c| try out.append(a, if (std.ascii.isAlphanumeric(c) or c == '-' or c == '.' and out.items[out.items.len - 1] != '.') c else '_');
    // Two pages that look the same by then are still two.
    if (words.len > 80 or std.mem.findAny(u8, words, "?%#&=:") != null) try out.print(a, "-{x:0>8}", .{@as(u32, @truncate(std.hash.Wyhash.hash(0, at.all)))});
    return out.items;
}
fn entryFile(env: sys.Environ, id: []const u8) Error!sys.Path {
    const folder = try sys.appFolder(env, "XDG_DATA_HOME", ".local/share", "applications") orelse return error.NoFolder;
    var b: [256]u8 = undefined;
    return sys.Path.join(&.{ folder.slice(), std.fmt.bufPrint(&b, "{s}.desktop", .{id}) catch return error.NameTooLong });
}
fn iconFile(env: sys.Environ, id: []const u8) Error!sys.Path {
    const folder = try sys.appFolder(env, "XDG_DATA_HOME", ".local/share", std.fmt.comptimePrint("icons/hicolor/{0d}x{0d}/apps", .{px})) orelse return error.NoFolder;
    var b: [256]u8 = undefined;
    return sys.Path.join(&.{ folder.slice(), std.fmt.bufPrint(&b, "{s}.png", .{id}) catch return error.NameTooLong });
}

fn entry(a: Allocator, env: sys.Environ, at: *const Address, name: []const u8, id: []const u8, browser: Browser) Error![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    try out.print(a, "[Desktop Entry]\nType=Application\nName={s}\nComment={s}\nExec=", .{ try escaped(a, name), at.short() });
    for (apps.command(a, env, browser.app) orelse return error.NoBrowser) |w| {
        const word = std.mem.span(w);
        // Flatpak's marks around the files it would be given.
        if (std.mem.startsWith(u8, word, "@@")) continue;
        try quoted(a, &out, word);
        try out.append(a, ' ');
    }
    try out.appendSlice(a, "--profile-directory=Default ");
    try quoted(a, &out, try std.mem.concat(a, u8, &.{ "--app=", at.all }));
    try out.print(a, "\nIcon={s}\nStartupWMClass={s}\nCategories=Network;\nX-Ryo-Site={s}\n", .{ id, try escaped(a, try address.windowName(a, browser.calls, at)), at.all });
    return out.items;
}
/// One word of `Exec`: in quotes, and what means something in there or in the file made plain.
fn quoted(a: Allocator, out: *std.ArrayList(u8), word: []const u8) !void {
    try out.append(a, '"');
    for (word) |c| switch (c) {
        '\\' => try out.appendSlice(a, "\\\\\\\\"),
        '"', '`', '$' => try out.print(a, "\\\\{c}", .{c}),
        '%' => try out.appendSlice(a, "%%"),
        0...31 => {},
        else => try out.append(a, c),
    };
    try out.append(a, '"');
}
fn escaped(a: Allocator, s: []const u8) ![]const u8 {
    return std.mem.replaceOwned(u8, a, s, "\\", "\\\\");
}

// ── from the web ─────────────────────────────────────────────────────────────────────────────

const Got = struct { body: []const u8, at: Address, good: bool };
/// No page and no picture of use is larger.
const most = 6 << 20;

/// Null: nobody answers there. `at` is where it was in the end.
fn fetch(a: Allocator, env: sys.Environ, at: *const Address) Error!?Got {
    const curl = spawn.onPath(env, "curl") orelse return error.NotThere;
    const pair = try sys.socketPair();
    defer sys.close(pair[0]);
    const url = try a.dupeSentinel(u8, at.all, 0);
    const pid = blk: {
        defer sys.close(pair[1]);
        // -q: without what somebody wrote into their own .curlrc. Only ever over the web, wherever it is sent on to.
        const argv = [_][*:0]const u8{ "curl", "-q", "-s", "-g", "-L", "--max-redirs", "10", "--proto", "=http,https", "--compressed", "--connect-timeout", "8", "--max-time", "20", "--max-filesize", std.fmt.comptimePrint("{d}", .{most}), "-A", "Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/140.0.0.0 Safari/537.36", "-w", "\n%{http_code} %{url_effective}", "--url", url };
        break :blk spawn.spawn(curl.z(), &argv, .{ .environ = env, .stdout = pair[1] }) catch return error.NotThere;
    };
    var out: std.ArrayList(u8) = .empty;
    var buf: [1 << 16]u8 = undefined;
    while (true) {
        const n = sys.read(pair[0], &buf) catch break;
        if (n == 0) break;
        if (out.items.len + n > most + 2 * address.longest) {
            _ = linux.kill(pid, .KILL);
            break;
        }
        try out.appendSlice(a, buf[0..n]);
    }
    const end = spawn.wait(pid) catch return null;
    const body, const line = std.mem.cutScalarLast(u8, out.items, '\n') orelse return null;
    const code, const where = std.mem.cutScalar(u8, line, ' ') orelse return null;
    if (std.mem.eql(u8, code, "000")) return null;
    return .{ .body = body, .at = try address.read(a, where) orelse at.*, .good = end.success() and code[0] == '2' };
}

// ── its picture ──────────────────────────────────────────────────────────────────────────────

const px: u32 = 256;
/// A smaller one would be a blur in the dock. Then the desktop's letter on a tile looks better.
const least = 48;

/// The best picture that can be read, as a PNG. Null: there is none of use. `at`: where the page was, which is somewhere else
/// than what was `typed` if one has to log in first.
fn pictureOf(a: Allocator, env: sys.Environ, p: *page.Page, at: *const Address, typed: *const Address) Error!?[]const u8 {
    // Where they lie when a page doesn't say.
    for ([_]*const Address{ at, typed }) |x| for ([_][]const u8{ "/apple-touch-icon.png", "/favicon.ico" }) |usual| try p.pictures.append(a, .{ .at = (try address.follow(a, x, usual)).?, .wide = 1 });
    std.mem.sort(page.Picture, p.pictures.items, {}, struct {
        fn better(_: void, x: page.Picture, y: page.Picture) bool {
            return worth(x.wide) > worth(y.wide);
        }
        /// Enough dots, and not many more than that. One that doesn't say comes before those that are too small.
        fn worth(wide: u32) u32 {
            if (wide == page.Picture.any) return 3 * px;
            if (wide >= px) return 4 * px - @min(px, (wide - px) / 8);
            if (wide == 0) return least;
            return wide;
        }
    }.better);
    for (p.pictures.items[0..@min(8, p.pictures.items.len)]) |*one| {
        const got = try fetch(a, env, &one.at) orelse continue;
        if (!got.good) continue;
        if (pictures.named.sizeOf(a, got.body)) |size| if (@min(size[0], size[1]) < least) continue;
        const out = try a.alloc(u32, px * px);
        if (!pictures.named.decodeAny(a, got.body, px, out)) continue;
        return try zui.draw.png.encode(a, px, px, try shaped(a, out));
    }
    return null;
}

/// One that fills its square to the corners is made for a phone, which rounds them. So do we.
fn shaped(a: Allocator, dots: []const u32) Allocator.Error![]u8 {
    const full = for ([_]usize{ 0, px - 1, px * (px - 1), px * px - 1 }) |i| {
        if (dots[i] >> 24 < 250) break false;
    } else true;
    const out = try a.alloc(u8, px * px * 4);
    for (dots, 0..) |d, i| {
        const alpha = d >> 24;
        var c: [4]u8 = .{ 0, 0, 0, @intCast(alpha) };
        // Its colours have the see-through part taken in; a PNG wants them without.
        if (alpha > 0) for (c[0..3], [_]u5{ 16, 8, 0 }) |*o, by| {
            o.* = @intCast(@min(255, ((d >> by & 0xff) * 255 + alpha / 2) / alpha));
        };
        if (full) c[3] = @intFromFloat(@round(@as(f32, @floatFromInt(alpha)) * inside(@floatFromInt(i % px), @floatFromInt(i / px))));
        out[i * 4 ..][0..4].* = c;
    }
    return out;
}
/// How much of a dot lies within the shape of an app's picture: our own corner, a little larger than a button's.
fn inside(x: f32, y: f32) f32 {
    const wide: f32 = px;
    const r = wide * 0.24;
    const dx = @max(0, @abs(x + 0.5 - wide / 2) - (wide / 2 - r)) / r;
    const dy = @max(0, @abs(y + 0.5 - wide / 2) - (wide / 2 - r)) / r;
    const far = std.math.pow(f32, std.math.pow(f32, dx, 3.3) + std.math.pow(f32, dy, 3.3), 1.0 / 3.3);
    return std.math.clamp((1 - far) * r + 0.5, 0, 1);
}

// ── tests ────────────────────────────────────────────────────────────────────────────────────

const t = std.testing;
test {
    _ = address;
    _ = page;
}

const Box = struct {
    dir: sys.Path,
    block: [4:null]?[*:0]const u8,
    words: [4][4200]u8 = undefined,

    /// A home of its own, a browser, and a `curl` that has one website.
    fn init(b: *Box) !void {
        b.dir = try zui.os.private_file.testing_dir.make("ryo-site");
        const d = b.dir.slice();
        b.words = undefined;
        b.block = .{
            (try std.fmt.bufPrintSentinel(&b.words[0], "HOME={s}", .{d}, 0)).ptr,
            (try std.fmt.bufPrintSentinel(&b.words[1], "PATH={s}:/usr/bin:/bin", .{d}, 0)).ptr,
            (try std.fmt.bufPrintSentinel(&b.words[2], "XDG_DATA_DIRS={s}/sys", .{d}, 0)).ptr,
            (try std.fmt.bufPrintSentinel(&b.words[3], "SITE={s}", .{d}, 0)).ptr,
        };
        try b.put("sys/applications/chromium.desktop", "[Desktop Entry]\nType=Application\nName=Chromium\nExec=sh \"a \\\\$ b\" %U\n");
        try b.put("curl",
            \\#!/bin/sh
            \\for u; do :; done
            \\case $u in
            \\  https://paper.com/) printf '<title>x</title><link rel=manifest href=/m.json><link rel=icon href=/small.png sizes=16x16>\n200 https://www.paper.com/' ;;
            \\  https://www.paper.com/m.json) printf '{"short_name":"The \\\\ Paper","icons":[{"src":"/big.png","sizes":"512x512"}]}\n200 %s' "$u" ;;
            \\  https://www.paper.com/big.png) cat "$SITE/big.png"; printf '\n200 %s' "$u" ;;
            \\  https://shut.com/) printf 'Go away\n403 %s' "$u" ;;
            \\  *.com/*) printf 'nothing\n404 %s' "$u" ;;
            \\  *) printf '\n000 %s' "$u"; exit 6 ;;
            \\esac
        );
        _ = try sys.check(linux.chmod((try sys.Path.join(&.{ d, "curl" })).z(), 0o700));
    }
    fn deinit(b: *Box) void {
        zui.os.private_file.testing_dir.removeTree(b.dir.slice()) catch {};
    }
    fn env(b: *const Box) sys.Environ {
        return .{ .block = &b.block };
    }
    fn put(b: *Box, name: []const u8, bytes: []const u8) !void {
        const at = try sys.Path.join(&.{ b.dir.slice(), name });
        try sys.makePath(std.fs.path.dirname(at.slice()).?, 0o700);
        try zui.os.private_file.replace(at.slice(), bytes);
    }
    fn get(b: *Box, a: Allocator, name: []const u8) ![]const u8 {
        return zui.os.private_file.readAlloc(a, (try sys.Path.join(&.{ b.dir.slice(), name })).z(), 1 << 20, null);
    }
};

test "a website becomes an app with its own name, picture and window, and goes again" {
    var arena: std.heap.ArenaAllocator = .init(t.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var b: Box = undefined;
    try b.init();
    defer b.deinit();
    const red = try a.alloc(u8, 64 * 64 * 4);
    for (red, 0..) |*c, i| c.* = if (i % 4 == 0 or i % 4 == 3) 255 else 0;
    try b.put("big.png", try zui.draw.png.encode(a, 64, 64, red));
    var all: apps.Apps = try .init(t.allocator, b.env());
    defer all.deinit();

    const made = try add(a, b.env(), &all, "paper.com", "firefox");
    try t.expectEqualStrings("The \\ Paper", made.name);
    try t.expectEqualStrings("ryo-site-paper.com", made.id);
    // The menu reads what we wrote: the same words come out that went in.
    all.load();
    const x = all.find(made.id).?;
    try t.expectEqualStrings("The \\ Paper", x.name);
    try t.expectEqualStrings("chrome-paper.com__-Default", x.class);
    try t.expectEqual(x, all.owner("chrome-paper.com__-Default").?);
    const argv = apps.command(a, b.env(), x).?;
    for ([_][]const u8{ "sh", "a $ b", "--profile-directory=Default", "--app=https://paper.com/" }, argv) |want, got| try t.expectEqualStrings(want, std.mem.span(got));
    // Its picture is large, and round at the corners.
    var png = try pictures.png.decodeUpTo(a, try b.get(a, ".local/share/icons/hicolor/256x256/apps/ryo-site-paper.com.png"), 256);
    try t.expectEqual(256, png.width);
    try t.expectEqual(0, png.rgba[3]);
    try t.expectEqualSlices(u8, &.{ 255, 0, 0, 255 }, png.rgba[(128 * 256 + 128) * 4 ..][0..4]);
    png.deinit(a);

    try remove(b.env(), made.id);
    try t.expectError(error.NotFound, b.get(a, ".local/share/applications/ryo-site-paper.com.desktop"));
    try t.expectError(error.NotFound, b.get(a, ".local/share/icons/hicolor/256x256/apps/ryo-site-paper.com.png"));
    try t.expectError(error.NotThere, remove(b.env(), made.id));
    // Nobody else's app goes this way.
    for ([_][]const u8{ "chromium", "ryo-site-", "ryo-site-../../x", "ryo-site-a/b" }) |id| try t.expectError(error.NotThere, remove(b.env(), id));
}

test "one that is refused to us is an app all the same, one that isn't there is none" {
    var arena: std.heap.ArenaAllocator = .init(t.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var b: Box = undefined;
    try b.init();
    defer b.deinit();
    var all: apps.Apps = try .init(t.allocator, b.env());
    defer all.deinit();
    try t.expectEqualStrings("Shut", (try add(a, b.env(), &all, "shut.com", "")).name);
    try t.expectError(error.NotFound, b.get(a, ".local/share/icons/hicolor/256x256/apps/ryo-site-shut.com.png"));
    try t.expectError(error.NotThere, add(a, b.env(), &all, "nowhere.zzz", ""));
    try t.expectError(error.NoAddress, add(a, b.env(), &all, "youtube", ""));
    // Two searches on one website are two apps.
    const one = try add(a, b.env(), &all, "shut.com/?q=1", "");
    try t.expect(!std.mem.eql(u8, one.id, (try add(a, b.env(), &all, "shut.com/?q=2", "")).id));
    try t.expect(ours(one.id));
    try b.put("sys/applications/chromium.desktop", "");
    all.load();
    try t.expectError(error.NoBrowser, add(a, b.env(), &all, "shut.com", ""));
}

test "the browser for links comes first, if it can" {
    var b: Box = undefined;
    try b.init();
    defer b.deinit();
    try b.put("sys/applications/brave-browser.desktop", "[Desktop Entry]\nType=Application\nName=Brave\nExec=sh %U\n");
    var all: apps.Apps = try .init(t.allocator, b.env());
    defer all.deinit();
    try t.expectEqualStrings("brave", browserOf(&all, "brave-browser").?.calls);
    try t.expectEqualStrings("chrome", browserOf(&all, "firefox").?.calls);
}
