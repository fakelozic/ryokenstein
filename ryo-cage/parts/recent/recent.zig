//! The files that were used lately with one app, for the menu of its icon.
//!
//! Somebody waits for that menu. A disk that sleeps, or a server that has gone, may take seconds to say whether a file is there, and
//! so it is asked in a thread, and not waited for longer than nobody notices.

const std = @import("std");
const zui = @import("zui");
pub const list = @import("list.zig");
const sys = zui.os.sys;
const sync = zui.os.sync;
const linux = std.os.linux;
const Allocator = std.mem.Allocator;

/// More than this isn't a list of files.
const most_text = 16 << 20;

/// The app they are wanted for.
pub const Who = struct {
    /// Its .desktop file's name without the ending.
    id: []const u8,
    name: []const u8,
    exec: []const u8,
};

/// Whether this program is that app. Each desktop writes something else for its name: GTK what the app calls itself, KDE the
/// .desktop file's name, others the program.
fn same(by: *const list.By, who: *const Who) bool {
    const eql = std.ascii.eqlIgnoreCase;
    if (by.name.len > 0 and (eql(by.name, who.id) or eql(by.name, who.name) or eql(by.name, last(who.id)))) return true;
    const theirs = std.mem.trim(u8, by.exec, " '\"");
    var words = std.mem.tokenizeScalar(u8, theirs, ' ');
    const first = std.fs.path.basename(words.next() orelse return false);
    // One program that starts many: what it starts is the app.
    for ([_][]const u8{ "flatpak", "env", "snap", "sh", "bash", "python", "python3", "java", "electron" }) |w| if (eql(first, w)) {
        while (words.next()) |x| if (std.mem.eql(u8, x, who.id)) return true;
        return false;
    };
    var ours = std.mem.tokenizeScalar(u8, who.exec, ' ');
    return eql(first, std.fs.path.basename(std.mem.trim(u8, ours.next() orelse return false, "\"")));
}
fn last(id: []const u8) []const u8 {
    return id[if (std.mem.findScalarLast(u8, id, '.')) |i| i + 1 else 0..];
}

fn read(a: Allocator, env: sys.Environ, who: *const Who, most: usize) ![]const [:0]const u8 {
    const at = try sys.appFolder(env, "XDG_DATA_HOME", ".local/share", "recently-used.xbel") orelse return &.{};
    const all = try list.parse(a, try zui.os.private_file.readAlloc(a, at.z(), most_text, null));
    var theirs: std.ArrayList(struct { path: [:0]const u8, when: i64 }) = .empty;
    for (all) |*e| if (!e.hidden) for (e.by) |*by| if (same(by, who)) {
        try theirs.append(a, .{ .path = e.path, .when = by.when });
        break;
    };
    const T = @TypeOf(theirs.items[0]);
    std.mem.sort(T, theirs.items, {}, struct {
        fn newer(_: void, x: T, y: T) bool {
            return x.when > y.when;
        }
    }.newer);
    var out: std.ArrayList([:0]const u8) = .empty;
    for (theirs.items) |e| {
        if (out.items.len == most) break;
        for (out.items) |o| {
            if (std.mem.eql(u8, o, e.path)) break;
        } else if (sys.stat(e.path, true)) |s| {
            if (s.kind == .file) try out.append(a, e.path);
        } else |_| {}
    }
    return out.items;
}

/// Shared by the two who look at it. The last one to leave puts out the light.
const Look = struct {
    arena: std.heap.ArenaAllocator,
    env: sys.Environ,
    who: Who,
    most: usize,
    got: []const [:0]const u8 = &.{},
    done: sync.Bell,
    left: u32 = 2,

    fn work(l: *Look) void {
        l.got = read(l.arena.allocator(), l.env, &l.who, l.most) catch &.{};
        l.done.ring();
        l.leave();
    }
    fn leave(l: *Look) void {
        if (@atomicRmw(u32, &l.left, .Sub, 1, .acq_rel) != 1) return;
        l.done.close();
        const gpa = l.arena.child_allocator;
        l.arena.deinit();
        gpa.destroy(l);
    }
};

/// The newest first, at most `most`, and only those that are there. In `a`. None, if that isn't known after `patience`
/// nanoseconds. `gpa` is used by two threads at once.
pub fn of(gpa: Allocator, a: Allocator, env: sys.Environ, who: Who, most: usize, patience: u64) []const [:0]const u8 {
    const l = gpa.create(Look) catch return &.{};
    l.* = .{ .arena = .init(gpa), .env = env, .who = undefined, .most = most, .done = undefined };
    l.done = sync.Bell.open() catch {
        gpa.destroy(l);
        return &.{};
    };
    const inside = l.arena.allocator();
    const thread = start: {
        // The list of apps may be another one before the thread is through.
        l.who = .{
            .id = inside.dupe(u8, who.id) catch break :start null,
            .name = inside.dupe(u8, who.name) catch break :start null,
            .exec = inside.dupe(u8, who.exec) catch break :start null,
        };
        break :start std.Thread.spawn(.{ .stack_size = 1 << 20 }, Look.work, .{l}) catch null;
    } orelse {
        l.left = 1;
        l.leave();
        return &.{};
    };
    thread.detach();
    defer l.leave();
    var fds = [1]std.os.linux.pollfd{.{ .fd = l.done.fd, .events = std.os.linux.POLL.IN, .revents = 0 }};
    sys.poll(&fds, patience) catch {};
    if (!l.done.take()) return &.{};
    const out = a.alloc([:0]const u8, l.got.len) catch return &.{};
    for (out, l.got) |*o, g| o.* = a.dupeSentinel(u8, g, 0) catch return &.{};
    return out;
}

/// Nothing is remembered any more, by any program: the list all of them share, and the links KDE's write beside it. False: it
/// can't be.
pub fn clear(env: sys.Environ) bool {
    const at = (sys.appFolder(env, "XDG_DATA_HOME", ".local/share", "recently-used.xbel") catch null) orelse return false;
    if (sys.stat(at.z(), false)) |_| zui.os.private_file.replace(at.slice(), list.head) catch return false else |_| {}
    const links = (sys.appFolder(env, "XDG_DATA_HOME", ".local/share", "RecentDocuments") catch null) orelse return false;
    const folder = sys.open(links.z(), .{ .DIRECTORY = true }, 0) catch return true;
    defer sys.close(folder);
    var all = true;
    var buf: [4096]u8 align(8) = undefined;
    while (true) {
        const n = sys.check(linux.getdents64(folder, &buf, buf.len)) catch return false;
        if (n == 0) return all;
        var i: usize = 0;
        while (i < n) {
            const e: *align(1) linux.dirent64 = @ptrCast(&buf[i]);
            const name = std.mem.sliceTo(@as([*:0]const u8, @ptrCast(&buf[i + @offsetOf(linux.dirent64, "name")])), 0);
            i += e.reclen;
            if (std.mem.endsWith(u8, name, ".desktop")) _ = sys.check(linux.unlinkat(folder, name.ptr, 0)) catch {
                all = false;
            };
        }
    }
}

const t = std.testing;

test {
    _ = list;
}

test "each desktop's way to name a program is understood" {
    const exec = "/usr/bin/flatpak run --branch=stable --command=x --file-forwarding app.zen_browser.zen @@u %u @@";
    for ([_]struct { []const u8, []const u8, Who, bool }{
        .{ "folio", "'folio %u'", .{ .id = "folio", .name = "Text Editor", .exec = "folio %F" }, true },
        .{ "Text Editor", "", .{ .id = "folio", .name = "Text Editor", .exec = "folio %F" }, true },
        .{ "dolphin", "'dolphin %u'", .{ .id = "org.kde.dolphin", .name = "Dolphin", .exec = "dolphin %u" }, true },
        .{ "VLC media player", "'/usr/bin/vlc %U'", .{ .id = "vlc", .name = "VLC", .exec = "/usr/bin/vlc --started-from-file %U" }, true },
        .{ "app.zen_browser.zen", exec, .{ .id = "app.zen_browser.zen", .name = "Zen", .exec = exec }, true },
        .{ "", exec, .{ .id = "app.zen_browser.zen", .name = "Zen", .exec = exec }, true },
        // Another app that flatpak starts too, and one nobody can tell.
        .{ "", exec, .{ .id = "org.telegram.desktop", .name = "Telegram", .exec = "/usr/bin/flatpak run org.telegram.desktop" }, false },
        .{ "", "", .{ .id = "x", .name = "", .exec = "" }, false },
        .{ "gedit", "'gedit %u'", .{ .id = "folio", .name = "Text Editor", .exec = "folio %F" }, false },
    }) |c| {
        errdefer std.debug.print("{s} {s}\n", .{ c[0], c[2].id });
        try t.expectEqual(c[3], same(&.{ .name = c[0], .exec = c[1], .when = 0 }, &c[2]));
    }
}

test "the newest of one app, those that are there, and a disk that doesn't answer isn't waited for" {
    const files = zui.os.private_file;
    const dirs = files.testing_dir;
    const dir = try dirs.make("ryo-recent");
    defer dirs.removeTree(dir.slice()) catch {};
    var arena: std.heap.ArenaAllocator = .init(t.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const block = [_:null]?[*:0]const u8{(try a.printSentinel("XDG_DATA_HOME={s}", .{dir.slice()}, 0)).ptr};
    const env: sys.Environ = .{ .block = &block };
    const me: Who = .{ .id = "folio", .name = "Text Editor", .exec = "folio %F" };
    const long = 5 * std.time.ns_per_s;
    try t.expectEqual(0, of(t.allocator, a, env, me, 5, long).len);
    var text: []const u8 = "";
    for (0..8) |i| {
        const path = (try sys.Path.join(&.{ dir.slice(), try a.print("{d}.txt", .{i}) })).slice();
        if (i != 6) try files.replace(path, "x");
        text = (try list.with(a, text, .{ .path = path, .app = if (i == 7) "gedit" else "folio", .exec = if (i == 7) "gedit" else "folio", .when = @intCast(i * std.time.us_per_hour) })).?;
    }
    try files.replace((try sys.Path.join(&.{ dir.slice(), "recently-used.xbel" })).slice(), text);
    const got = of(t.allocator, a, env, me, 3, long);
    try t.expectEqual(3, got.len);
    for (got, [_][]const u8{ "5.txt", "4.txt", "3.txt" }) |g, want| try t.expectEqualStrings(want, std.fs.path.basename(g));
    // Reading from a pipe nobody writes to takes for ever. Somebody writes at last, so that the thread ends.
    const at = try sys.Path.join(&.{ dir.slice(), "recently-used.xbel" });
    try sys.removeIfThere(at.z());
    _ = try sys.check(std.os.linux.mknod(at.z(), std.os.linux.S.IFIFO | 0o600, 0));
    const before = sys.monoNs();
    try t.expectEqual(0, of(std.heap.page_allocator, a, env, me, 3, 20 * std.time.ns_per_ms).len);
    try t.expect(sys.monoNs() - before < std.time.ns_per_s);
    const pipe = sys.open(at.z(), .{ .ACCMODE = .RDWR, .NONBLOCK = true }, 0) catch return;
    sys.close(pipe);
}

test "what was remembered is gone, and nothing else" {
    const files = zui.os.private_file;
    const dir = try files.testing_dir.make("ryo-recent-clear");
    defer files.testing_dir.removeTree(dir.slice()) catch {};
    var words: [300]u8 = undefined;
    const block = [_:null]?[*:0]const u8{(try std.fmt.bufPrintSentinel(&words, "XDG_DATA_HOME={s}", .{dir.slice()}, 0)).ptr};
    const env: sys.Environ = .{ .block = &block };
    // Nothing was ever remembered: no list is made for that.
    try t.expect(clear(env));
    const at: sys.Path = try .join(&.{ dir.slice(), "recently-used.xbel" });
    try t.expectError(error.NotFound, sys.stat(at.z(), true));
    var first: std.heap.ArenaAllocator = .init(t.allocator);
    defer first.deinit();
    try files.replace(at.slice(), (try list.with(first.allocator(), "", .{ .path = "/h/a.txt", .kind = "text/plain", .app = "folio", .exec = "folio", .when = 1 })) orelse unreachable);
    const links: sys.Path = try .join(&.{ dir.slice(), "RecentDocuments" });
    try sys.makePath(links.slice(), 0o700);
    for ([_][]const u8{ "a.txt.desktop", "mine.txt" }) |n| try files.replace((try sys.Path.join(&.{ links.slice(), n })).slice(), "x");
    try t.expect(clear(env));
    var arena: std.heap.ArenaAllocator = .init(t.allocator);
    defer arena.deinit();
    try t.expectEqual(0, (try list.parse(arena.allocator(), try files.readAlloc(arena.allocator(), at.z(), 1 << 20, null))).len);
    try t.expectError(error.NotFound, sys.stat((try sys.Path.join(&.{ links.slice(), "a.txt.desktop" })).z(), true));
    _ = try sys.stat((try sys.Path.join(&.{ links.slice(), "mine.txt" })).z(), true);
}
