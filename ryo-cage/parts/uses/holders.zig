//! Which apps have a camera open. Linux says of each process which files it has, for those of the same person.

const std = @import("std");
const zui = @import("zui");
const line = @import("line");
const Process = @import("apps").who.Process;
const sys = zui.os.sys;
const linux = std.os.linux;
const eql = std.mem.eql;

/// More apps than can use cameras at the same time.
pub const most = 16;
pub const Apps = struct {
    all: [most]line.Name = undefined,
    len: usize = 0,

    pub fn items(a: *const Apps) []const line.Name {
        return a.all[0..a.len];
    }
    pub fn has(a: *const Apps, name: []const u8) bool {
        for (a.items()) |*n| if (eql(u8, n.slice(), name)) return true;
        return false;
    }
    fn add(a: *Apps, name: []const u8) void {
        if (name.len == 0 or a.len == most or a.has(name)) return;
        a.all[a.len] = .of(name);
        a.len += 1;
    }
};

/// The apps that have a file of `dev` open whose name is one of `cameras`.
pub fn of(dev: []const u8, cameras: []const line.Short(32)) Apps {
    var got: Apps = .{};
    if (cameras.len == 0) return got;
    var processes: Folder = .open("/proc");
    defer processes.close();
    while (processes.next()) |name| {
        const pid = std.fmt.parseInt(u31, name, 10) catch continue;
        if (!holds(pid, dev, cameras)) continue;
        const p: Process = .look(pid);
        // PipeWire opens it for others, and WirePlumber knows for whom (ryo/uses.lua).
        if (eql(u8, p.program.slice(), "pipewire") or eql(u8, p.program.slice(), "wireplumber")) continue;
        // What was typed in a terminal is in the terminal's group, and isn't the terminal.
        got.add(if (p.group.len > 0 and (p.sandboxed or !p.typed)) p.group.slice() else p.program.slice());
    }
    return got;
}

fn holds(pid: u31, dev: []const u8, cameras: []const line.Short(32)) bool {
    var at: [64]u8 = undefined;
    var files: Folder = .open(std.fmt.bufPrintSentinel(&at, "/proc/{d}/fd", .{pid}, 0) catch return false);
    defer files.close();
    while (files.next()) |name| {
        var buf: [4096]u8 = undefined;
        const n = sys.check(linux.readlinkat(files.fd orelse return false, name.ptr, &buf, buf.len)) catch continue;
        const rest = std.mem.cutPrefix(u8, buf[0..n], dev) orelse continue;
        if (rest.len < 2 or rest[0] != '/') continue;
        for (cameras) |*c| if (eql(u8, rest[1..], c.slice())) return true;
    }
    return false;
}

/// The names in a folder. One that isn't there, or that we may not read, has none.
/// AFTER ZUI 0.5.0: lamp/screens.zig, part/part.zig and others go through a folder the same way; that belongs into zui.os once.
pub const Folder = struct {
    fd: ?sys.fd_t,
    buf: [4096]u8 align(8) = undefined,
    at: usize = 0,
    end: usize = 0,

    pub fn open(path: [*:0]const u8) Folder {
        return .{ .fd = sys.open(path, .{ .DIRECTORY = true }, 0) catch null };
    }
    pub fn close(f: *Folder) void {
        if (f.fd) |fd| sys.close(fd);
    }
    pub fn next(f: *Folder) ?[:0]const u8 {
        const fd = f.fd orelse return null;
        if (f.at >= f.end) {
            f.at = 0;
            f.end = sys.check(linux.getdents64(fd, &f.buf, f.buf.len)) catch 0;
            if (f.end == 0) return null;
        }
        const e: *align(1) linux.dirent64 = @ptrCast(&f.buf[f.at]);
        const name = std.mem.sliceTo(@as([*:0]const u8, @ptrCast(&f.buf[f.at + @offsetOf(linux.dirent64, "name")])), 0);
        f.at += e.reclen;
        return name;
    }
};
