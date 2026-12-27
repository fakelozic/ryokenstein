//! Files and folders kept on the panel or in the dock, beside the apps there. Only where they are is written down: a file
//! that is dropped here stays where it lies, and one that is taken away from here does too.

const std = @import("std");
const zui = @import("zui");
const prefs = @import("prefs.zig");
const Allocator = std.mem.Allocator;
const sys = zui.os.sys;
const linux = std.os.linux;
pub const File = prefs.Prefs.File;

/// A file stands among the apps by a name none of them has.
const mark = "file:";
/// What another app holds over the panel, until it is let go.
pub const coming = mark ++ "new";
/// So many may be dropped at once: with a whole folder's files the panel would have room for nothing else.
pub const most = 12;

pub fn is(id: []const u8) bool {
    return std.mem.startsWith(u8, id, mark);
}
pub fn find(list: []const File, id: []const u8) ?*const File {
    for (list) |*f| if (std.mem.eql(u8, f.id, id)) return f;
    return null;
}

/// The files at `paths` are kept at place `k` too, or go there from where they were. All that is new lies in `a`, an
/// arena. Gives back what the first of them is called.
pub fn keep(a: Allocator, next: *prefs.Prefs, paths: []const []const u8, k: usize) Allocator.Error![]const u8 {
    var pins: std.ArrayList([]const u8) = .empty;
    try pins.appendSlice(a, next.pins);
    var files: std.ArrayList(File) = .empty;
    try files.appendSlice(a, next.files);
    var place = @min(k, pins.items.len);
    var first: []const u8 = "";
    for (paths) |path| {
        const id = for (files.items) |*f| {
            if (std.mem.eql(u8, f.path, path)) break f.id;
        } else id: {
            const new = try fresh(a, files.items, pins.items);
            try files.append(a, .{ .id = new, .path = path });
            break :id new;
        };
        if (first.len == 0) first = id;
        for (pins.items, 0..) |p, i| if (std.mem.eql(u8, p, id)) {
            _ = pins.orderedRemove(i);
            if (i < place) place -= 1;
            break;
        };
        try pins.insert(a, place, id);
        place += 1;
    }
    next.pins = pins.items;
    next.files = files.items;
    return first;
}
fn fresh(a: Allocator, files: []const File, pins: []const []const u8) Allocator.Error![]const u8 {
    var n: usize = 1;
    search: while (true) : (n += 1) {
        const id = try std.fmt.allocPrint(a, mark ++ "{d}", .{n});
        if (find(files, id) != null) continue;
        for (pins) |p| if (std.mem.eql(u8, p, id)) continue :search;
        return id;
    }
}

/// Without those that aren't kept any more.
pub fn used(a: Allocator, files: []const File, pins: []const []const u8) Allocator.Error![]const File {
    var out: std.ArrayList(File) = .empty;
    for (files) |f| for (pins) |p| if (std.mem.eql(u8, p, f.id)) {
        try out.append(a, f);
        break;
    };
    return out.items;
}

/// The files of a list as apps drag them (text/uri-list): those on this computer, once each.
pub fn pathsOf(a: Allocator, list: []const u8) Allocator.Error![]const []const u8 {
    var out: std.ArrayList([]const u8) = .empty;
    var lines = std.mem.tokenizeAny(u8, list, "\r\n");
    next: while (lines.next()) |line| {
        // "#" begins a remark there.
        if (line[0] == '#') continue;
        var rest = std.mem.cutPrefix(u8, line, "file://") orelse continue;
        rest = std.mem.cutPrefix(u8, rest, "localhost") orelse rest;
        if (rest.len == 0 or rest[0] != '/') continue;
        const long = std.Uri.percentDecodeInPlace(try a.dupe(u8, rest));
        const path = if (long.len > 1) std.mem.trimEnd(u8, long, "/") else long;
        if (path.len == 0 or path.len >= linux.PATH_MAX or std.mem.findScalar(u8, path, 0) != null or !std.unicode.utf8ValidateSlice(path)) continue;
        for (out.items) |p| if (std.mem.eql(u8, p, path)) continue :next;
        try out.append(a, path);
    }
    return out.items;
}

/// Its address, as files are given to other apps.
pub fn address(w: *std.Io.Writer, path: []const u8) std.Io.Writer.Error!void {
    try w.writeAll("file://");
    // As Files and KDE write it: the name of a file's small picture is counted from it.
    for (path) |c| {
        if (std.ascii.isAlphanumeric(c) or std.mem.findScalar(u8, "/-._~!$&'()*+,;=:@", c) != null) try w.writeByte(c) else try w.print("%{X:0>2}", .{c});
    }
}

/// How the files that are kept look: found out once, when others are kept.
pub const Shelf = struct {
    arena: ?std.heap.ArenaAllocator = null,
    all: []One = &.{},
    is: u64 = 0,

    pub const One = struct {
        id: []const u8,
        path: [:0]const u8,
        name: []const u8,
        folder: bool,
        /// The names its picture may have, the closest first.
        icons: []const []const u8,
    };

    pub fn deinit(s: *Shelf) void {
        if (s.arena) |*a| a.deinit();
        s.* = .{};
    }

    pub fn find(s: *const Shelf, id: []const u8) ?*const One {
        for (s.all) |*o| if (std.mem.eql(u8, o.id, id)) return o;
        return null;
    }

    /// Looks at the files if they are others now.
    pub fn look(s: *Shelf, gpa: Allocator, env: sys.Environ, files: []const File) void {
        var h: std.hash.Wyhash = .init(files.len);
        for (files) |f| for ([_][]const u8{ f.id, f.path }) |w| {
            h.update(std.mem.asBytes(&w.len));
            h.update(w);
        };
        const sum = h.final() | 1;
        if (s.is == sum) return;
        s.deinit();
        s.is = sum;
        s.arena = .init(gpa);
        s.all = made(s.arena.?.allocator(), env, files) catch &.{};
    }

    fn made(a: Allocator, env: sys.Environ, files: []const File) Allocator.Error![]One {
        if (files.len == 0) return &.{};
        const kinds: Kinds = .load(a);
        const out = try a.alloc(One, files.len);
        for (files, out) |f, *o| {
            const path = try a.dupeSentinel(u8, f.path, 0);
            const folder = isFolder(path);
            o.* = .{
                .id = try a.dupe(u8, f.id),
                .path = path,
                .name = if (path.len > 1) std.fs.path.basename(path) else path,
                .folder = folder,
                .icons = if (folder) try folderIcons(a, env, path) else try icons(a, env, &kinds, path),
            };
        }
        return out;
    }

    fn folderIcons(a: Allocator, env: sys.Environ, path: []const u8) Allocator.Error![]const []const u8 {
        // Those everybody has at home, with a sign of their own.
        const own = [_][2][]const u8{ .{ "Documents", "folder-documents" }, .{ "Downloads", "folder-download" }, .{ "Music", "folder-music" }, .{ "Pictures", "folder-pictures" }, .{ "Videos", "folder-videos" }, .{ "Desktop", "user-desktop" } };
        const home = env.folder("HOME") orelse "";
        if (home.len > 0 and std.mem.eql(u8, path, home)) return a.dupe([]const u8, &.{ "user-home", "folder" });
        if (std.mem.eql(u8, std.fs.path.dirname(path) orelse "", home)) for (own) |q| {
            if (std.mem.eql(u8, std.fs.path.basename(path), q[0])) return a.dupe([]const u8, &.{ q[1], "folder" });
        };
        return a.dupe([]const u8, &.{ "folder", "inode-directory" });
    }

    fn icons(a: Allocator, env: sys.Environ, kinds: *const Kinds, path: [:0]const u8) Allocator.Error![]const []const u8 {
        var out: std.ArrayList([]const u8) = .empty;
        if (try small(a, env, path)) |p| try out.append(a, p);
        if (kinds.of(std.fs.path.basename(path))) |kind| {
            const own = try a.dupe(u8, kind);
            std.mem.replaceScalar(u8, own, '/', '-');
            try out.append(a, own);
            if (kinds.wider(kind)) |w| try out.append(a, w);
            try out.append(a, try std.fmt.allocPrint(a, "{s}-x-generic", .{std.mem.sliceTo(kind, '/')}));
        }
        try out.append(a, "text-x-generic");
        return out.items;
    }

    /// The small picture of what is in it, if Files or another app has made one since the file was changed.
    fn small(a: Allocator, env: sys.Environ, path: [:0]const u8) Allocator.Error!?[]const u8 {
        const folder = (sys.appFolder(env, "XDG_CACHE_HOME", ".cache", "thumbnails") catch return null) orelse return null;
        const of = switch (sys.versionAt(path)) {
            .file => |f| f.mtime_ns,
            else => return null,
        };
        var w: std.Io.Writer.Allocating = .init(a);
        address(&w.writer, path) catch return error.OutOfMemory;
        var sum: [16]u8 = undefined;
        std.crypto.hash.Md5.hash(w.written(), &sum, .{});
        for ([_][]const u8{ "large", "x-large", "normal" }) |size| {
            const at = try std.fmt.allocPrintSentinel(a, "{s}/{s}/{x}.png", .{ folder.slice(), size, sum }, 0);
            switch (sys.versionAt(at)) {
                .file => |f| if (f.mtime_ns >= of) return at,
                else => {},
            }
        }
        return null;
    }
};

pub fn isFolder(path: [:0]const u8) bool {
    return kindAt(path) == linux.S.IFDIR;
}
/// It is still where it was.
pub fn there(path: [:0]const u8) bool {
    return kindAt(path) != 0;
}
/// What the kernel knows of it: a server that has gone silent isn't waited for.
fn kindAt(path: [:0]const u8) u32 {
    var st: linux.Statx = undefined;
    _ = sys.check(linux.statx(linux.AT.FDCWD, path, linux.AT.STATX_DONT_SYNC | linux.AT.NO_AUTOMOUNT, .{ .TYPE = true }, &st)) catch return 0;
    return st.mode & linux.S.IFMT;
}

/// What kind of file a name says it is, from the system's list.
const Kinds = struct {
    /// Lines of "50:image/png:*.png", and of "application/pdf:x-office-document".
    globs: []const u8 = "",
    generic: []const u8 = "",

    fn load(a: Allocator) Kinds {
        return .{ .globs = read(a, "/usr/share/mime/globs2"), .generic = read(a, "/usr/share/mime/generic-icons") };
    }
    fn read(a: Allocator, path: [:0]const u8) []const u8 {
        return zui.os.private_file.readAlloc(a, path, 4 << 20, null) catch "";
    }

    /// The longest ending counts: ".tar.gz" before ".gz".
    fn of(k: *const Kinds, name: []const u8) ?[]const u8 {
        var best: ?[]const u8 = null;
        var long: usize = 0;
        var lines = std.mem.tokenizeScalar(u8, k.globs, '\n');
        while (lines.next()) |line| {
            var parts = std.mem.splitScalar(u8, line, ':');
            _ = parts.next();
            const kind = parts.next() orelse continue;
            const glob = parts.next() orelse continue;
            const same = if (glob.len > 1 and glob[0] == '*') std.ascii.endsWithIgnoreCase(name, glob[1..]) and name.len >= glob.len else std.ascii.eqlIgnoreCase(name, glob);
            if (!same or glob.len <= long or std.mem.findAny(u8, glob[1..], "*?[") != null) continue;
            best = kind;
            long = glob.len;
        }
        return best;
    }
    fn wider(k: *const Kinds, kind: []const u8) ?[]const u8 {
        var lines = std.mem.tokenizeScalar(u8, k.generic, '\n');
        while (lines.next()) |line| if (std.mem.cutScalar(u8, line, ':')) |kv| if (std.mem.eql(u8, kv[0], kind)) return kv[1];
        return null;
    }
};

const t = std.testing;

test "files come among the apps where they are let go, once each, and go again" {
    var arena: std.heap.ArenaAllocator = .init(t.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var c: prefs.Prefs = .{ .pins = &.{ "buzz", "folio", "tally" } };
    try t.expectEqualStrings("file:1", try keep(a, &c, &.{ "/a/one.pdf", "/a/two.pdf" }, 1));
    const both = [_][]const u8{ "buzz", "file:1", "file:2", "folio", "tally" };
    try t.expectEqualDeep(@as([]const []const u8, &both), c.pins);
    try t.expectEqualStrings("/a/two.pdf", find(c.files, "file:2").?.path);
    // One that is there already only goes to another place.
    try t.expectEqualStrings("file:1", try keep(a, &c, &.{"/a/one.pdf"}, 9));
    const moved = [_][]const u8{ "buzz", "file:2", "folio", "tally", "file:1" };
    try t.expectEqualDeep(@as([]const []const u8, &moved), c.pins);
    try t.expectEqual(2, c.files.len);
    // Without the first, its number is free again.
    c.pins = c.pins[0..4];
    c.files = try used(a, c.files, c.pins);
    try t.expectEqual(1, c.files.len);
    try t.expectEqualStrings("file:1", try keep(a, &c, &.{"/b"}, 0));
}

test "a list of files as apps give it: only what is on this computer" {
    var arena: std.heap.ArenaAllocator = .init(t.allocator);
    defer arena.deinit();
    const got = try pathsOf(arena.allocator(), "# made by hand\r\nfile:///a/B%20C.txt\r\nhttps://x.org/y\r\nfile://localhost/a/Music/\r\nfile://elsewhere/x\r\nfile:///a/B%20C.txt\r\nfile:///nul%00\r\nfile:///%ff%fe\r\nfile:///\r\nrubbish");
    const want = [_][]const u8{ "/a/B C.txt", "/a/Music", "/" };
    try t.expectEqualDeep(@as([]const []const u8, &want), got);
    var b: [64]u8 = undefined;
    var w: std.Io.Writer = .fixed(&b);
    try address(&w, "/a/B C#ü.txt");
    try t.expectEqualStrings("file:///a/B%20C%23%C3%BC.txt", w.buffered());
}

test "a file has the picture of its kind, and a folder that of a folder" {
    var s: Shelf = .{};
    defer s.deinit();
    const home = [_:null]?[*:0]const u8{"HOME=/usr"};
    const env: sys.Environ = .{ .block = &home };
    const files = [_]File{ .{ .id = "file:1", .path = "/nowhere/Report.PDF" }, .{ .id = "file:2", .path = "/usr/share" }, .{ .id = "file:3", .path = "/nowhere/what" } };
    s.look(t.allocator, env, &files);
    try t.expectEqual(3, s.all.len);
    try t.expect(s.find("file:2").?.folder and !s.find("file:1").?.folder);
    try t.expectEqualStrings("folder", s.find("file:2").?.icons[0]);
    try t.expectEqualStrings("Report.PDF", s.find("file:1").?.name);
    try t.expectEqualStrings("text-x-generic", s.find("file:3").?.icons[0]);
    // The names of kinds are the system's.
    const kinds: Kinds = .load(s.arena.?.allocator());
    if (kinds.globs.len > 0) {
        try t.expectEqualStrings("application-pdf", s.find("file:1").?.icons[0]);
        try t.expectEqualStrings("application/x-compressed-tar", kinds.of("a.tar.gz").?);
        try t.expectEqual(null, kinds.of("no ending"));
    }
    s.look(t.allocator, env, &.{});
    try t.expectEqual(0, s.all.len);
}
