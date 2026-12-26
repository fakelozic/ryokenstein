//! Which displays there are, and by which way each one's light is changed. The kernel says it in /sys.
//!
//! A built-in display has its light in /sys/class/backlight. A monitor is talked to over wires of the graphics card
//! (wires.zig). Most drivers say which wires belong to which plug. NVIDIA's doesn't: there each monitor is asked who it
//! is, and compared with what the plug says is connected to it.

const std = @import("std");
const zui = @import("zui");
const line = @import("line");
const ddc = @import("ddc.zig");
const sys = zui.os.sys;
const linux = std.os.linux;

pub const Way = union(enum) {
    none,
    forbidden,
    /// The number of its wires.
    wires: u16,
    /// Its folder in /sys/class/backlight.
    built_in: line.Short(64),

    pub fn same(a: Way, b: Way) bool {
        return switch (a) {
            .none, .forbidden => std.meta.activeTag(a) == std.meta.activeTag(b),
            .wires => |n| b == .wires and b.wires == n,
            .built_in => |*n| b == .built_in and std.mem.eql(u8, b.built_in.slice(), n.slice()),
        };
    }
};
pub const Found = struct {
    name: line.Name,
    way: Way,
    /// To know it by when it comes back. 0: it says nothing of itself.
    who: u64,
};

/// More wires than one card has.
const most_wires = 32;

/// `root` is before /sys: nothing, but in tests. How many displays are connected.
pub fn find(root: []const u8, wires: anytype, out: []Found) usize {
    var n: usize = 0;
    var taken: [most_wires]u16 = undefined;
    var used: usize = 0;
    var plugs: Folder = .init(root, "/sys/class/drm");
    defer plugs.deinit();
    while (plugs.next()) |entry| {
        if (n == out.len) break;
        // "card1-HDMI-A-2". What the card is called itself has no dash.
        if (!std.mem.startsWith(u8, entry, "card")) continue;
        const dash = std.mem.findScalar(u8, entry, '-') orelse continue;
        const plug = sys.Path.join(&.{ plugs.path.slice(), entry }) catch continue;
        var buf: [256]u8 = undefined;
        if (!std.mem.eql(u8, text(plug.slice(), "status", &buf), "connected")) continue;
        const name = entry[dash + 1 ..];
        var edid: [128]u8 = undefined;
        const says = bytes(plug.slice(), "edid", &edid).len == 128;
        const way: Way = if (internal(name)) builtIn(root, plug.slice()) else if (says and ddc.lies(&edid)) .none else way: {
            const w = wiresOf(root, wires, plug.slice(), if (says) &edid else null, taken[0..used]);
            if (w == .wires and used < taken.len) {
                taken[used] = w.wires;
                used += 1;
            }
            break :way w;
        };
        out[n] = .{ .name = .of(name), .way = way, .who = if (says) std.hash.Wyhash.hash(1, &edid) else 0 };
        n += 1;
    }
    // The folder has no order of its own, and nobody should see one that changes.
    std.mem.sort(Found, out[0..n], {}, struct {
        fn less(_: void, a: Found, b: Found) bool {
            return std.mem.lessThan(u8, a.name.slice(), b.name.slice());
        }
    }.less);
    return n;
}

fn internal(name: []const u8) bool {
    for ([_][]const u8{ "eDP-", "LVDS-", "DSI-" }) |kind| if (std.mem.startsWith(u8, name, kind)) return true;
    return false;
}

/// The kernel may know several ways to one light. Its own documentation says which one is best: the computer's own
/// (firmware), then the maker's (platform), then the graphics card's (raw).
fn builtIn(root: []const u8, plug: []const u8) Way {
    var best: ?line.Short(64) = null;
    var how: u8 = 0;
    var real: [4096]u8 = undefined;
    const mine = realPath(plug, &real) orelse plug;
    var all: Folder = .init(root, "/sys/class/backlight");
    defer all.deinit();
    while (all.next()) |entry| {
        if (entry.len > 64) continue;
        const path = sys.Path.join(&.{ all.path.slice(), entry }) catch continue;
        var buf: [256]u8 = undefined;
        const kind = text(path.slice(), "type", &buf);
        var good: u8 = if (std.mem.eql(u8, kind, "firmware")) 6 else if (std.mem.eql(u8, kind, "platform")) 4 else if (std.mem.eql(u8, kind, "raw")) 1 else continue;
        // Of two cards' lights, the one of the card the display hangs at.
        if (good == 1) {
            var other: [4096]u8 = undefined;
            const its = realPath(path.slice(), &other) orelse "";
            if (within(its, mine)) good += 2 else if (cardOf(its)) |a| if (cardOf(mine)) |b| if (std.mem.eql(u8, a, b)) {
                good += 1;
            };
        }
        if (good > how) {
            how = good;
            best = .of(entry);
        }
    }
    return if (best) |b| .{ .built_in = b } else .none;
}

fn wiresOf(root: []const u8, wires: anytype, plug: []const u8, edid: ?*const [128]u8, taken: []const u16) Way {
    // What the driver says is so, though the monitor may say nothing of itself.
    var buf: [4096]u8 = undefined;
    if (sys.Path.join(&.{ plug, "ddc" })) |link| {
        if (realPath(link.slice(), &buf)) |its| if (numberOf(std.fs.path.basename(its))) |n| return .{ .wires = n };
    } else |_| {}
    {
        var inside: Folder = .init(plug, "");
        defer inside.deinit();
        while (inside.next()) |entry| if (numberOf(entry)) |n| return .{ .wires = n };
    }
    const wanted = edid orelse return .none;
    const card = cardOf(realPath(plug, &buf) orelse return .none) orelse return .none;
    var numbers: [most_wires]u16 = undefined;
    var count: usize = 0;
    var all: Folder = .init(root, "/sys/bus/i2c/devices");
    defer all.deinit();
    while (all.next()) |entry| {
        const n = numberOf(entry) orelse continue;
        const path = sys.Path.join(&.{ all.path.slice(), entry }) catch continue;
        var other: [4096]u8 = undefined;
        // Never the wires of the mainboard: memory and fans hang there. Nor those inside the card.
        if (!within(realPath(path.slice(), &other) orelse continue, card)) continue;
        var called: [256]u8 = undefined;
        const name = text(path.slice(), "name", &called);
        if (std.ascii.findIgnoreCase(name, "smu") != null or std.ascii.findIgnoreCase(name, "smbus") != null) continue;
        if (count == numbers.len) break;
        numbers[count] = n;
        count += 1;
    }
    std.mem.sort(u16, numbers[0..count], {}, std.sort.asc(u16));
    var forbidden = false;
    for (numbers[0..count]) |n| {
        // Two of the same kind without a number of their own can't be told apart. The driver has the wires in the order
        // of the plugs.
        if (std.mem.findScalar(u16, taken, n) != null) continue;
        var its: [128]u8 = undefined;
        wires.who(n, &its) catch |err| {
            if (err == error.NotAllowed) forbidden = true;
            continue;
        };
        if (std.mem.eql(u8, &its, wanted)) return .{ .wires = n };
    }
    return if (forbidden) .forbidden else .none;
}

/// "i2c-10": 10.
fn numberOf(name: []const u8) ?u16 {
    if (!std.mem.startsWith(u8, name, "i2c-")) return null;
    return std.fmt.parseInt(u16, name[4..], 10) catch null;
}
/// The graphics card a plug belongs to: all before "/drm/".
fn cardOf(path: []const u8) ?[]const u8 {
    return path[0 .. std.mem.find(u8, path, "/drm/") orelse return null];
}
fn within(path: []const u8, folder: []const u8) bool {
    return path.len > folder.len and std.mem.startsWith(u8, path, folder) and path[folder.len] == '/';
}
fn realPath(path: []const u8, buf: *[4096]u8) ?[]const u8 {
    const p = sys.Path.from(path) catch return null;
    const fd = sys.open(p.z(), .{ .PATH = true }, 0) catch return null;
    defer sys.close(fd);
    return sys.pathOf(fd, buf) catch null;
}

pub fn bytes(dir: []const u8, name: []const u8, buf: []u8) []const u8 {
    const p = sys.Path.join(&.{ dir, name }) catch return "";
    const fd = sys.open(p.z(), .{}, 0) catch return "";
    defer sys.close(fd);
    var n: usize = 0;
    while (n < buf.len) {
        const more = sys.read(fd, buf[n..]) catch return "";
        if (more == 0) break;
        n += more;
    }
    return buf[0..n];
}
pub fn text(dir: []const u8, name: []const u8, buf: []u8) []const u8 {
    return std.mem.trim(u8, bytes(dir, name, buf), " \n");
}

/// The names in a folder. One that isn't there has none.
const Folder = struct {
    path: sys.Path,
    fd: ?sys.fd_t,
    buf: [4096]u8 align(8) = undefined,
    at: usize = 0,
    end: usize = 0,

    fn init(root: []const u8, path: []const u8) Folder {
        var whole: [4096]u8 = undefined;
        const p = sys.Path.from(std.fmt.bufPrint(&whole, "{s}{s}", .{ root, path }) catch "") catch sys.Path{};
        return .{ .path = p, .fd = if (p.len == 0) null else sys.open(p.z(), .{ .DIRECTORY = true }, 0) catch null };
    }
    fn deinit(f: *Folder) void {
        if (f.fd) |fd| sys.close(fd);
    }
    fn next(f: *Folder) ?[]const u8 {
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
