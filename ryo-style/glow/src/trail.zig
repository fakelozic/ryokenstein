//! Follows the files and folders that are kept on the panel or in the dock (links.zig): one that gets another name, or goes to
//! another folder, takes its place there along.
//!
//! The kernel does the finding. A file that is held open knows its own path, whatever happened to it or to the folders above it
//! (`/proc/self/fd`), and it says when it moved (inotify). It is held only by its name (O_PATH): nothing of it is read, and it may be
//! one that we aren't allowed to read.
//!
//! What isn't followed, and stays as it was:
//! - what went into the trash. Taken out again, it is where its icon says.
//! - a file on a stick or another drive. Held open, it would keep that from being taken out.
//! - one that went to another drive: that is a copy there, and the old one is deleted.

const std = @import("std");
const zui = @import("zui");
const Allocator = std.mem.Allocator;
const sys = zui.os.sys;
const linux = std.os.linux;
const File = @import("links.zig").File;

/// Many editors save a file by putting another one in its place, and some move the old one away first. So it is looked at
/// only when things are quiet again.
const calm = std.time.ns_per_s;

pub const Trail = struct {
    gpa: Allocator,
    /// The folder of everything that is ours: what is on the same drive is followed.
    home: ?sys.Path,
    /// Says when one of them moved. -1: nobody does, and it is found out when somebody wants the file.
    fd: sys.fd_t = -1,
    all: std.ArrayList(One) = .empty,
    /// Then they are looked at.
    at: ?u64 = null,

    const One = struct {
        id: []u8,
        path: [:0]u8,
        /// -1: it isn't followed, or it is gone.
        file: sys.fd_t = -1,

        fn deinit(o: *One, gpa: Allocator) void {
            if (o.file >= 0) sys.close(o.file);
            gpa.free(o.id);
            gpa.free(o.path);
        }
    };

    pub fn init(gpa: Allocator, env: sys.Environ) Trail {
        var t: Trail = .{ .gpa = gpa, .home = if (env.folder("HOME")) |h| sys.Path.from(h) catch null else null };
        t.fd = @intCast(sys.check(linux.inotify_init1(linux.IN.NONBLOCK | linux.IN.CLOEXEC)) catch return t);
        return t;
    }
    pub fn deinit(t: *Trail) void {
        for (t.all.items) |*o| o.deinit(t.gpa);
        t.all.deinit(t.gpa);
        if (t.fd >= 0) sys.close(t.fd);
    }

    /// These are kept now.
    pub fn keep(t: *Trail, files: []const File) void {
        var i: usize = t.all.items.len;
        while (i > 0) {
            i -= 1;
            const o = &t.all.items[i];
            const f = find(files, o.id);
            if (f != null and std.mem.eql(u8, f.?.path, o.path)) continue;
            // It is followed by its new path: the same file most often.
            o.deinit(t.gpa);
            _ = t.all.orderedRemove(i);
        }
        for (files) |f| {
            for (t.all.items) |*o| {
                if (std.mem.eql(u8, o.id, f.id)) break;
            } else t.add(f) catch return;
        }
    }
    fn find(files: []const File, id: []const u8) ?*const File {
        for (files) |*f| if (std.mem.eql(u8, f.id, id)) return f;
        return null;
    }
    fn add(t: *Trail, f: File) Allocator.Error!void {
        const id = try t.gpa.dupe(u8, f.id);
        errdefer t.gpa.free(id);
        const path = try t.gpa.dupeSentinel(u8, f.path, 0);
        errdefer t.gpa.free(path);
        try t.all.append(t.gpa, .{ .id = id, .path = path });
        t.hold(&t.all.items[t.all.items.len - 1]);
    }

    /// Takes hold of what is at its path now.
    fn hold(t: *Trail, o: *One) void {
        if (o.file >= 0) sys.close(o.file);
        o.file = -1;
        const is = whatAt(linux.AT.FDCWD, o.path) orelse return;
        const home = whatAt(linux.AT.FDCWD, std.mem.span((t.home orelse return).z())) orelse return;
        const root = whatAt(linux.AT.FDCWD, "/") orelse return;
        if (is.mount != home.mount and is.mount != root.mount) return;
        o.file = sys.open(o.path, .{ .PATH = true, .NOFOLLOW = true, .CLOEXEC = true }, 0) catch return;
        // The same file again is the same watch. One that ended is taken out by the kernel.
        if (t.fd >= 0) _ = linux.inotify_add_watch(t.fd, o.path, linux.IN.MOVE_SELF | linux.IN.ATTRIB | linux.IN.DONT_FOLLOW);
    }

    /// Something happened to one of them, perhaps.
    pub fn heard(t: *Trail, now: u64) void {
        var buf: [4096]u8 align(@alignOf(linux.inotify_event)) = undefined;
        while ((sys.read(t.fd, &buf) catch 0) > 0) t.at = now + calm;
    }

    /// Looks where they are. True: some are elsewhere, and `path` says it.
    pub fn look(t: *Trail) bool {
        t.at = null;
        var any = false;
        for (t.all.items) |*o| {
            const there = whatAt(linux.AT.FDCWD, o.path);
            if (o.file < 0) {
                // It may have come back.
                if (there != null) t.hold(o);
                continue;
            }
            const is = whatAt(o.file, "");
            if (there) |q| {
                // The file, or another one that was put in its place.
                if (is == null or !q.same(is.?)) t.hold(o);
                continue;
            }
            // Deleted: held any longer, it would only take up room on the disk.
            if (is == null or is.?.names == 0) {
                sys.close(o.file);
                o.file = -1;
                continue;
            }
            var buf: [linux.PATH_MAX]u8 = undefined;
            const now = pathOf(o.file, &buf) orelse continue;
            if (inTrash(now)) continue;
            const q = whatAt(linux.AT.FDCWD, now) orelse continue;
            if (!q.same(is.?)) continue;
            const path = t.gpa.dupeSentinel(u8, now, 0) catch continue;
            t.gpa.free(o.path);
            o.path = path;
            any = true;
        }
        return any;
    }

    /// `files` with the paths they have now, in `a`.
    pub fn told(t: *const Trail, a: Allocator, files: []const File) Allocator.Error![]const File {
        const out = try a.dupe(File, files);
        for (out) |*f| for (t.all.items) |*o| if (std.mem.eql(u8, o.id, f.id)) {
            f.path = try a.dupe(u8, o.path);
        };
        return out;
    }

    fn pathOf(file: sys.fd_t, buf: *[linux.PATH_MAX]u8) ?[:0]const u8 {
        var link: [40]u8 = undefined;
        const at = std.fmt.bufPrintSentinel(&link, "/proc/self/fd/{d}", .{file}, 0) catch return null;
        const n = sys.check(linux.readlink(at, buf, buf.len - 1)) catch return null;
        const path = buf[0..n];
        // The choices are written as text.
        if (n == 0 or path[0] != '/' or !std.unicode.utf8ValidateSlice(path)) return null;
        buf[n] = 0;
        return buf[0..n :0];
    }
    /// That of home, and those that other drives have.
    fn inTrash(path: []const u8) bool {
        return std.mem.find(u8, path, "/Trash/files/") != null or std.mem.find(u8, path, "/.Trash") != null;
    }

    /// Which file it is, and on which drive.
    const What = struct {
        number: u64,
        drive: [2]u32,
        mount: u64,
        names: u32,

        fn same(a: What, b: What) bool {
            return a.number == b.number and std.meta.eql(a.drive, b.drive);
        }
    };
    /// The link itself, if it is one. A server that has gone silent isn't waited for.
    fn whatAt(dir: i32, path: [:0]const u8) ?What {
        var s: linux.Statx = undefined;
        const how = linux.AT.STATX_DONT_SYNC | linux.AT.NO_AUTOMOUNT | linux.AT.SYMLINK_NOFOLLOW | @as(u32, if (path.len == 0) linux.AT.EMPTY_PATH else 0);
        _ = sys.check(linux.statx(dir, path, how, .{ .TYPE = true, .INO = true, .NLINK = true, .MNT_ID = true }, &s)) catch return null;
        return .{ .number = s.ino, .drive = .{ s.dev_major, s.dev_minor }, .mount = s.mnt_id, .names = s.nlink };
    }
};

const tt = std.testing;
const private_file = zui.os.private_file;

const Try = struct {
    dir: sys.Path,
    t: Trail,

    fn init() !Try {
        const dir = try private_file.testing_dir.make("glow-trail");
        var q: Try = .{ .dir = dir, .t = .init(tt.allocator, .{ .block = &.{} }) };
        q.t.home = dir;
        try tt.expect(q.t.fd >= 0);
        return q;
    }
    fn deinit(q: *Try) void {
        q.t.deinit();
        private_file.testing_dir.removeTree(q.dir.slice()) catch {};
    }
    fn at(q: *const Try, leaf: []const u8) !sys.Path {
        return .join(&.{ q.dir.slice(), leaf });
    }
    fn write(q: *const Try, leaf: []const u8) !void {
        try private_file.replace((try q.at(leaf)).slice(), leaf);
    }
    fn folder(q: *const Try, leaf: []const u8) !void {
        try sys.makePath((try q.at(leaf)).slice(), 0o700);
    }
    fn move(q: *const Try, from: []const u8, to: []const u8) !void {
        const a = try q.at(from);
        const b = try q.at(to);
        _ = try sys.check(linux.renameat(linux.AT.FDCWD, a.z(), linux.AT.FDCWD, b.z()));
    }
    fn keep(q: *Try, leaf: []const u8) !void {
        const p = try q.at(leaf);
        q.t.keep(&.{.{ .id = "file:1", .path = p.slice() }});
    }
    /// A second after it was told.
    fn expect(q: *Try, told: bool, moved: bool, leaf: []const u8) !void {
        q.t.at = null;
        q.t.heard(5);
        try tt.expectEqual(@as(?u64, if (told) 5 + calm else null), q.t.at);
        try tt.expectEqual(moved, q.t.look());
        const p = try q.at(leaf);
        try tt.expectEqualStrings(p.slice(), q.t.all.items[0].path);
    }
};

test "a file that gets another name or another folder is followed, and so is one whose folder moved" {
    var q: Try = try .init();
    defer q.deinit();
    try q.write("a.pdf");
    try q.folder("in");
    try q.keep("a.pdf");
    try q.expect(false, false, "a.pdf");
    try q.move("a.pdf", "b.pdf");
    try q.expect(true, true, "b.pdf");
    try q.move("b.pdf", "in/b.pdf");
    try q.expect(true, true, "in/b.pdf");
    // Nobody says so: it is found out when somebody wants the file.
    try q.move("in", "out");
    try q.expect(false, true, "out/b.pdf");
    var arena: std.heap.ArenaAllocator = .init(tt.allocator);
    defer arena.deinit();
    const now = try q.t.told(arena.allocator(), &.{ .{ .id = "file:1", .path = "/old" }, .{ .id = "file:2", .path = "/other" } });
    try tt.expectEqualStrings((try q.at("out/b.pdf")).slice(), now[0].path);
    try tt.expectEqualStrings("/other", now[1].path);
    // Kept with its new path, it is followed on. And a folder is as good as a file.
    try q.keep("out/b.pdf");
    try q.move("out/b.pdf", "c.pdf");
    try q.expect(true, true, "c.pdf");
    try q.keep("out");
    try q.move("out", "on");
    try q.expect(true, true, "on");
}

test "an editor that saves, the trash, and a file that is deleted" {
    var q: Try = try .init();
    defer q.deinit();
    try q.write("a.md");
    try q.keep("a.md");
    // Another file in its place. It stays where it was, and the new one is followed.
    try q.write("a.md");
    try q.expect(true, false, "a.md");
    // The old one is moved away first.
    try q.move("a.md", "a.md~");
    try q.write("a.md");
    try q.expect(true, false, "a.md");
    try q.move("a.md", "b.md");
    try q.expect(true, true, "b.md");
    // Into the trash and back, and somewhere else.
    try q.folder("Trash/files");
    try q.move("b.md", "Trash/files/b.md");
    try q.expect(true, false, "b.md");
    try q.move("Trash/files/b.md", "b.md");
    try q.expect(true, false, "b.md");
    try q.move("b.md", "Trash/files/b.md");
    _ = q.t.look();
    try q.move("Trash/files/b.md", "c.md");
    try q.expect(true, true, "c.md");
    // Gone. It is let go of, and one that comes later is followed again.
    sys.unlink((try q.at("c.md")).z()) catch return error.Kept;
    try q.expect(true, false, "c.md");
    try tt.expectEqual(-1, q.t.all.items[0].file);
    try q.write("c.md");
    try tt.expect(!q.t.look());
    try q.move("c.md", "d.md");
    try q.expect(true, true, "d.md");
}

test "what is on another drive isn't held, and what isn't there is no trouble" {
    var q: Try = try .init();
    defer q.deinit();
    q.t.keep(&.{ .{ .id = "file:1", .path = "/proc/version" }, .{ .id = "file:2", .path = "/nowhere/x" }, .{ .id = "file:3", .path = "" } });
    for (q.t.all.items) |*o| try tt.expectEqual(-1, o.file);
    try tt.expect(!q.t.look());
    // A link is followed itself, not what it leads to.
    try q.write("real");
    const link = try q.at("link");
    _ = try sys.check(linux.symlinkat("real", linux.AT.FDCWD, link.z()));
    try q.keep("link");
    try tt.expectEqual(1, q.t.all.items.len);
    try q.move("real", "really");
    try q.expect(false, false, "link");
    try q.move("link", "chain");
    try q.expect(true, true, "chain");
    q.t.keep(&.{});
    try tt.expectEqual(0, q.t.all.items.len);
}
