//! The person's own folders: where pictures go, and what lies on the desktop. They may have other names
//! (`user-dirs.dirs`, which xdg-user-dirs writes and every file manager reads).

const std = @import("std");
const zui = @import("zui");
const sys = zui.os.sys;
const linux = std.os.linux;

pub const Which = enum {
    desktop,
    pictures,

    fn key(w: Which) []const u8 {
        return switch (w) {
            .desktop => "XDG_DESKTOP_DIR=\"",
            .pictures => "XDG_PICTURES_DIR=\"",
        };
    }
    fn usual(w: Which) []const u8 {
        return switch (w) {
            .desktop => "Desktop",
            .pictures => "Pictures",
        };
    }
};

/// The names in a folder; none if it can't be read.
pub const Lister = struct {
    fd: sys.fd_t,
    buf: [4096]u8 align(8) = undefined,
    at: usize = 0,
    end: usize = 0,

    pub fn open(folder: [*:0]const u8) Lister {
        return .{ .fd = sys.open(folder, .{ .ACCMODE = .RDONLY, .DIRECTORY = true }, 0) catch -1 };
    }
    pub fn close(l: *Lister) void {
        if (l.fd >= 0) sys.close(l.fd);
    }
    pub fn next(l: *Lister) ?struct { name: []const u8, ino: u64 } {
        if (l.fd < 0) return null;
        if (l.at == l.end) {
            l.end = sys.check(linux.getdents64(l.fd, &l.buf, l.buf.len)) catch 0;
            l.at = 0;
            if (l.end == 0) return null;
        }
        const e: *align(1) linux.dirent64 = @ptrCast(&l.buf[l.at]);
        const name = std.mem.sliceTo(@as([*:0]const u8, @ptrCast(&l.buf[l.at + @offsetOf(linux.dirent64, "name")])), 0);
        l.at += e.reclen;
        return .{ .name = name, .ino = e.ino };
    }
};

pub fn of(gpa: std.mem.Allocator, env: sys.Environ, which: Which) ?sys.Path {
    const home = env.folder("HOME") orelse return null;
    const said: ?sys.Path = blk: {
        const file = (sys.appFolder(env, "XDG_CONFIG_HOME", ".config", "user-dirs.dirs") catch break :blk null) orelse break :blk null;
        const bytes = zui.os.private_file.readAlloc(gpa, file.z(), 64 << 10, null) catch break :blk null;
        defer gpa.free(bytes);
        break :blk in(bytes, which, home);
    };
    return said orelse sys.Path.join(&.{ home, which.usual() }) catch null;
}

/// What the file says of it. Null: nothing, or the home folder, which means that there is none.
fn in(bytes: []const u8, which: Which, home: []const u8) ?sys.Path {
    var lines = std.mem.splitScalar(u8, bytes, '\n');
    var got: ?sys.Path = null;
    while (lines.next()) |l| {
        const line = std.mem.trim(u8, l, " \t\r");
        const key = which.key();
        if (!std.mem.startsWith(u8, line, key) or line.len < key.len + 1 or line[line.len - 1] != '"') continue;
        const said = std.mem.trimEnd(u8, line[key.len .. line.len - 1], "/");
        got = if (std.mem.startsWith(u8, said, "$HOME/"))
            sys.Path.join(&.{ home, said[6..] }) catch null
        else if (std.mem.startsWith(u8, said, "/") and !std.mem.eql(u8, said, std.mem.trimEnd(u8, home, "/")))
            sys.Path.from(said) catch null
        else
            null;
    }
    return got;
}

const t = std.testing;

test "the person's folder for pictures" {
    const Case = struct { []const u8, ?[]const u8 };
    for ([_]Case{
        .{ "XDG_PICTURES_DIR=\"$HOME/Pictures\"", "/home/a/Pictures" },
        .{ "# x\nXDG_MUSIC_DIR=\"$HOME/Music\"\n XDG_PICTURES_DIR=\"$HOME/Bilder/\"\n", "/home/a/Bilder" },
        .{ "XDG_PICTURES_DIR=\"/data/pictures\"", "/data/pictures" },
        .{ "XDG_PICTURES_DIR=\"$HOME/\"", null },
        .{ "XDG_PICTURES_DIR=\"/home/a\"", null },
        .{ "XDG_PICTURES_DIR=\"", null },
        .{ "XDG_PICTURES_DIR=\"relative\"", null },
        .{ "XDG_DESKTOP_DIR=\"$HOME/Tisch\"", null },
        .{ "", null },
    }) |c| {
        const got = in(c[0], .pictures, "/home/a");
        if (c[1]) |want| try t.expectEqualStrings(want, got.?.slice()) else try t.expect(got == null);
    }
    try t.expectEqualStrings("/home/a/Tisch", in("XDG_DESKTOP_DIR=\"$HOME/Tisch\"", .desktop, "/home/a").?.slice());
}
