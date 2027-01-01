//! The files of the pictures on the desktop. Each is an ordinary file in the person's Desktop folder, so that Files and
//! every other program has it too, and what happens to it there happens here: thrown away it is gone from the desktop,
//! with another name it stays. Taken off the desktop it goes to the trash, and "Undo" brings it back from there.
//!
//! Nothing in here ever deletes a picture. Where the Desktop folder can't be written to, a picture stays in the folder of
//! the list (state.zig), as all of them did until 2027.

const std = @import("std");
const zui = @import("zui");
const dirs = @import("../dirs.zig");
const state = @import("state.zig");
const clock = @import("../clock.zig");
const sys = zui.os.sys;
const private_file = zui.os.private_file;
const linux = std.os.linux;
const Kind = state.Kind;

pub const Name = struct {
    buf: [255]u8 = undefined,
    len: u8 = 0,

    pub fn of(s: []const u8) error{NameTooLong}!Name {
        var n: Name = .{};
        if (s.len > n.buf.len) return error.NameTooLong;
        @memcpy(n.buf[0..s.len], s);
        n.len = @intCast(s.len);
        return n;
    }
    pub fn slice(n: *const Name) []const u8 {
        return n.buf[0..n.len];
    }
};

pub const File = struct {
    /// `own`: in the folder of the list, under its number.
    at: enum { own, desktop, trash },
    kind: Kind,
    /// What it is called in the Desktop folder.
    name: Name = .{},
    /// What it is called in the trash, while it is there.
    thrown: Name = .{},
    /// Which version of it is shown.
    seen: sys.Version = .unknown,
};

const first_words = "Picture ";
const most_tries = 1000;

pub const Files = struct {
    gpa: std.mem.Allocator,
    /// The folder of the list.
    own: sys.Path,
    /// Null: this person has none.
    desktop: ?sys.Path,
    trash: ?sys.Path,
    all: std.AutoArrayHashMapUnmanaged(u64, File) = .empty,
    /// Hears what happens in the Desktop folder. -1: nobody tells us, and the next start looks.
    fd: sys.fd_t = -1,
    watching: bool = false,

    pub fn init(gpa: std.mem.Allocator, env: sys.Environ, own: sys.Path) Files {
        var q: Files = .{ .gpa = gpa, .own = own, .desktop = dirs.of(gpa, env, .desktop), .trash = trashOf(env) };
        q.fd = @intCast(sys.check(linux.inotify_init1(linux.IN.NONBLOCK | linux.IN.CLOEXEC)) catch return q);
        q.watch();
        return q;
    }
    pub fn deinit(q: *Files) void {
        if (q.fd >= 0) sys.close(q.fd);
        q.all.deinit(q.gpa);
    }

    /// Where its file is now.
    pub fn path(q: *const Files, number: u64) ?sys.Path {
        const f = q.all.getPtr(number) orelse return null;
        return switch (f.at) {
            .own => ownPath(q.own, number, f.kind),
            .desktop => sys.Path.join(&.{ q.desktop.?.slice(), f.name.slice() }) catch null,
            .trash => null,
        };
    }

    /// A new one. `want`: what it was called where it came from; otherwise its name says when it came.
    pub fn put(q: *Files, number: u64, kind: Kind, want: ?[]const u8, bytes: []const u8) !void {
        try q.all.ensureUnusedCapacity(q.gpa, 1);
        const d = q.desktop orelse {
            try sys.makePath(q.own.slice(), 0o700);
            const at = ownPath(q.own, number, kind) orelse return error.NameTooLong;
            try private_file.replace(at.slice(), bytes);
            return q.all.putAssumeCapacity(number, .{ .at = .own, .kind = kind, .seen = sys.versionAt(at.z()) });
        };
        try sys.makePath(d.slice(), 0o755);
        q.watch();
        var buf: [64]u8 = undefined;
        const name = want orelse usual(&buf, number, kind);
        for (1..most_tries) |n| {
            const called = try numbered(name, n);
            const at = try sys.Path.join(&.{ d.slice(), called.slice() });
            const fd = sys.open(at.z(), .{ .ACCMODE = .WRONLY, .CREAT = true, .EXCL = true }, 0o644) catch |e| switch (e) {
                error.AlreadyExists => continue,
                else => return e,
            };
            defer sys.close(fd);
            // Half a picture is never left behind.
            sys.writeAll(fd, bytes) catch |e| {
                sys.unlink(at.z()) catch {};
                return e;
            };
            return q.all.putAssumeCapacity(number, .{ .at = .desktop, .kind = kind, .name = called, .seen = sys.versionAt(at.z()) });
        }
        return error.AlreadyExists;
    }

    /// One that lies in the Desktop folder already. False: there is no such file.
    pub fn know(q: *Files, number: u64, kind: Kind, name: []const u8) !bool {
        const d = q.desktop orelse return false;
        const at = try sys.Path.join(&.{ d.slice(), name });
        const seen = sys.versionAt(at.z());
        if (seen == .absent) return false;
        try q.all.put(q.gpa, number, .{ .at = .desktop, .kind = kind, .name = try .of(name), .seen = seen });
        return true;
    }
    /// The number of the one called `name` in the Desktop folder.
    pub fn numberOf(q: *const Files, name: []const u8) ?u64 {
        for (q.all.keys(), q.all.values()) |number, *f| if (f.at == .desktop and std.mem.eql(u8, f.name.slice(), name)) return number;
        return null;
    }
    /// One that lies in the folder of the list. It moves to the Desktop folder if it can. False: there is no such file.
    pub fn bring(q: *Files, number: u64, kind: Kind) !bool {
        const from = ownPath(q.own, number, kind) orelse return error.NameTooLong;
        const seen = sys.versionAt(from.z());
        if (seen == .absent) return false;
        try q.all.put(q.gpa, number, .{ .at = .own, .kind = kind, .seen = seen });
        const d = q.desktop orelse return true;
        sys.makePath(d.slice(), 0o755) catch return true;
        q.watch();
        var buf: [64]u8 = undefined;
        const name = move(from, d, usual(&buf, number, kind)) catch |e| {
            if (e != error.OtherDisk) return true;
            const bytes = private_file.readAlloc(q.gpa, from.z(), @import("pictures").photo.most_file, null) catch return true;
            defer q.gpa.free(bytes);
            q.put(number, kind, null, bytes) catch return true;
            sys.removeIfThere(from.z()) catch {};
            return true;
        };
        const at = try sys.Path.join(&.{ d.slice(), name.slice() });
        q.all.getPtr(number).?.* = .{ .at = .desktop, .kind = kind, .name = name, .seen = sys.versionAt(at.z()) };
        return true;
    }

    /// It can't be shown. What it is stays where the person can find it.
    pub fn leave(q: *Files, number: u64) void {
        const f = q.all.get(number) orelse return;
        if (f.at == .own) state.aside(q.own, number, f.kind);
        _ = q.all.orderedRemove(number);
    }

    /// Those that were taken off the desktop go to the trash, and those that came back come back from there.
    pub fn settle(q: *Files, b: *state.Board) void {
        for (q.all.keys(), q.all.values()) |number, *f| {
            const on = b.find(number) != null;
            if (f.at == .desktop and !on) q.throw(f) catch {};
            if (f.at == .trash and on) q.restore(f) catch {};
        }
        // Without a file there is nothing to show: somebody emptied the trash before the "Undo".
        var i: usize = b.notes.items.len;
        while (i > 0) {
            i -= 1;
            const number = b.notes.items[i].number;
            if (q.all.get(number)) |f| if (f.at != .trash) continue;
            b.forget(number);
        }
    }
    fn throw(q: *Files, f: *File) !void {
        const d = q.desktop.?;
        const to = q.trash orelse return error.NoTrash;
        const files = try sys.Path.join(&.{ to.slice(), "files" });
        const info = try sys.Path.join(&.{ to.slice(), "info" });
        try sys.makePath(files.slice(), 0o700);
        try sys.makePath(info.slice(), 0o700);
        const from = try sys.Path.join(&.{ d.slice(), f.name.slice() });
        var note: std.Io.Writer.Allocating = .init(q.gpa);
        defer note.deinit();
        try note.writer.writeAll("[Trash Info]\nPath=");
        try std.Uri.Component.percentEncode(&note.writer, from.slice(), plainInPath);
        const w = clock.local(@intCast(@divFloor(sys.wallNs(), std.time.ns_per_s)));
        try note.writer.print("\nDeletionDate={d:0>4}-{d:0>2}-{d:0>2}T{d:0>2}:{d:0>2}:{d:0>2}\n", .{ @as(u32, @intCast(@max(0, w.year))), w.month, w.day, w.hour, w.minute, w.second });
        for (1..most_tries) |n| {
            const name = try numbered(f.name.slice(), n);
            // The note comes first: it is what claims the name.
            const at = try noteOf(info, name.slice());
            const fd = sys.open(at.z(), .{ .ACCMODE = .WRONLY, .CREAT = true, .EXCL = true }, 0o600) catch |e| switch (e) {
                error.AlreadyExists => continue,
                else => return e,
            };
            defer sys.close(fd);
            errdefer sys.unlink(at.z()) catch {};
            try sys.writeAll(fd, note.written());
            rename(from, try sys.Path.join(&.{ files.slice(), name.slice() })) catch |e| switch (e) {
                error.AlreadyExists => {
                    sys.unlink(at.z()) catch {};
                    continue;
                },
                else => return e,
            };
            f.at = .trash;
            f.thrown = name;
            return;
        }
        return error.AlreadyExists;
    }
    fn restore(q: *Files, f: *File) !void {
        const d = q.desktop.?;
        const to = q.trash.?;
        const name = try move(try sys.Path.join(&.{ to.slice(), "files", f.thrown.slice() }), d, f.name.slice());
        sys.unlink((try noteOf(try sys.Path.join(&.{ to.slice(), "info" }), f.thrown.slice())).z()) catch {};
        f.at = .desktop;
        f.name = name;
        f.seen = sys.versionAt((try sys.Path.join(&.{ d.slice(), name.slice() })).z());
    }

    // ── what others do in the Desktop folder ─────────────────────────────────────────────────

    /// The folder may have come, gone or come again.
    fn watch(q: *Files) void {
        const d = q.desktop orelse return;
        if (q.watching or q.fd < 0) return;
        const I = linux.IN;
        q.watching = if (sys.check(linux.inotify_add_watch(q.fd, d.z(), I.MOVED_FROM | I.MOVED_TO | I.DELETE | I.CLOSE_WRITE | I.ONLYDIR))) |_| true else |_| false;
    }
    /// True: something happened there.
    pub fn heard(q: *Files) bool {
        var any = false;
        var buf: [4096]u8 align(@alignOf(linux.inotify_event)) = undefined;
        while (true) {
            const n = sys.read(q.fd, &buf) catch 0;
            if (n == 0) return any;
            any = true;
            var i: usize = 0;
            while (i < n) {
                const e: *const linux.inotify_event = @ptrCast(@alignCast(&buf[i]));
                if (e.mask & linux.IN.IGNORED != 0) q.watching = false;
                i += @sizeOf(linux.inotify_event) + e.len;
            }
        }
    }
    /// Looks at each of ours. `changed` hears of those with something else in them.
    pub fn look(q: *Files, b: *state.Board, changed: anytype) void {
        var i: usize = q.all.count();
        while (i > 0) {
            i -= 1;
            const number = q.all.keys()[i];
            const f = &q.all.values()[i];
            if (f.at != .desktop) continue;
            const now = sys.versionAt((q.path(number) orelse continue).z());
            switch (now) {
                .unknown => {},
                .absent => if (q.found(f)) {
                    b.changed = true;
                } else {
                    _ = q.all.orderedRemove(number);
                    b.forget(number);
                },
                .file => if (!now.same(f.seen)) {
                    f.seen = now;
                    changed.again(number);
                    b.version += 1;
                },
            }
        }
    }
    /// It may only have another name.
    fn found(q: *const Files, f: *File) bool {
        const ino = if (f.seen == .file) f.seen.file.ino else return false;
        var all: dirs.Lister = .open(q.desktop.?.z());
        defer all.close();
        while (all.next()) |e| if (e.ino == ino and q.numberOf(e.name) == null) {
            f.name = Name.of(e.name) catch return false;
            return true;
        };
        return false;
    }

    /// Those in the Desktop folder that came from here by their names, but aren't known: for a list that is lost.
    pub fn strays(q: *const Files, to: *std.ArrayList(Name)) !void {
        var all: dirs.Lister = .open((q.desktop orelse return).z());
        defer all.close();
        while (all.next()) |e| if (ours(e.name) and q.numberOf(e.name) == null) try to.append(q.gpa, try .of(e.name));
    }
};

fn ownPath(own: sys.Path, number: u64, kind: Kind) ?sys.Path {
    var b: [32]u8 = undefined;
    return sys.Path.join(&.{ own.slice(), state.fileName(&b, number, kind) }) catch null;
}
fn noteOf(info: sys.Path, name: []const u8) !sys.Path {
    var b: [300]u8 = undefined;
    return sys.Path.join(&.{ info.slice(), try std.fmt.bufPrint(&b, "{s}.trashinfo", .{name}) });
}
fn plainInPath(c: u8) bool {
    return std.ascii.isAlphanumeric(c) or std.mem.findScalar(u8, "/-._~", c) != null;
}

/// "Picture 2027-01-01 12-40-33.png": its number is the time it came, in milliseconds.
fn usual(b: *[64]u8, number: u64, kind: Kind) []const u8 {
    const w = clock.local(@intCast(@min(number / std.time.ms_per_s, 1 << 40)));
    return std.fmt.bufPrint(b, first_words ++ "{d:0>4}-{d:0>2}-{d:0>2} {d:0>2}-{d:0>2}-{d:0>2}.{t}", .{ @as(u32, @intCast(@max(0, w.year))), w.month, w.day, w.hour, w.minute, w.second, kind }) catch unreachable;
}
fn ours(name: []const u8) bool {
    const rest = std.mem.cutPrefix(u8, name, first_words) orelse return false;
    const form = "0000-00-00 00-00-00";
    if (rest.len <= form.len) return false;
    for (form, rest[0..form.len]) |want, c| if (if (want == '0') !std.ascii.isDigit(c) else c != want) return false;
    return true;
}
/// The same name with a number before its ending: "cat.png", "cat-2.png".
fn numbered(name: []const u8, n: usize) !Name {
    if (n == 1) return .of(name);
    const end = std.fs.path.extension(name);
    var b: [300]u8 = undefined;
    return .of(std.fmt.bufPrint(&b, "{s}-{d}{s}", .{ name[0 .. name.len - end.len], n, end }) catch return error.NameTooLong);
}

/// Never over another file.
fn rename(from: sys.Path, to: sys.Path) !void {
    const rc = linux.renameat2(linux.AT.FDCWD, from.z(), linux.AT.FDCWD, to.z(), .{ .NOREPLACE = true });
    if (linux.errno(rc) == .XDEV) return error.OtherDisk;
    _ = try sys.check(rc);
}
/// Into a folder, under `name` or one like it.
fn move(from: sys.Path, folder: sys.Path, name: []const u8) !Name {
    for (1..most_tries) |n| {
        const called = try numbered(name, n);
        rename(from, try sys.Path.join(&.{ folder.slice(), called.slice() })) catch |e| if (e == error.AlreadyExists) continue else return e;
        return called;
    }
    return error.AlreadyExists;
}

/// The trash every program here uses (freedesktop.org Trash spec 1.0).
fn trashOf(env: sys.Environ) ?sys.Path {
    if (env.folder("XDG_DATA_HOME")) |d| return sys.Path.join(&.{ d, "Trash" }) catch null;
    return sys.Path.join(&.{ env.folder("HOME") orelse return null, ".local/share/Trash" }) catch null;
}
