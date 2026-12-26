//! How far apps are with something long, a download mostly: the thin line over an icon in the dock. They tell it on the
//! session bus, with the signal that Ubuntu's desktop once began with and that browsers and file managers still send to
//! all desktops (`com.canonical.Unity.LauncherEntry`). It lives as long as who sent it.

const std = @import("std");
const zui = @import("zui");
const app_mod = @import("app.zig");
const App = app_mod.App;
const Name = app_mod.Name;
const wire = zui.dbus.wire;
const eql = std.mem.eql;

pub const interface = "com.canonical.Unity.LauncherEntry";
/// Apps look whether somebody has this name, and stay silent otherwise.
pub const name = "com.canonical.Unity";
/// More than this at once is nobody's download.
const most = 16;

const Load = struct {
    sender: Name,
    /// The app as it calls itself: "firefox".
    app: Name,
    /// Per mille: finer than the line has pixels, so nothing is drawn for less.
    part: u16 = 0,
    seen: bool = false,
};

pub const Loads = struct {
    all: [most]Load = undefined,
    count: usize = 0,

    /// How far the app is, 0 to 1. Null: it has nothing to tell. Of two programs with one name it is the one behind.
    pub fn of(s: *const Loads, app: *const App, id: []const u8) ?f32 {
        var least: ?u16 = null;
        for (s.all[0..s.count]) |*l| {
            if (!l.seen) continue;
            const whose = if (app.apps.owner(l.app.slice())) |a| a.id else l.app.slice();
            if (!eql(u8, whose, id)) continue;
            least = @min(least orelse 1000, l.part);
        }
        return @as(f32, @floatFromInt(least orelse return null)) / 1000;
    }

    /// Something a program said. What makes no sense is left out.
    pub fn hear(s: *Loads, app: *App, m: *const wire.Message) void {
        if (m.sender.len == 0 or !eql(u8, m.signature, "sa{sv}")) return;
        const changed = s.read(m) catch return;
        if (changed) app.dock.version += 1;
    }
    fn read(s: *Loads, m: *const wire.Message) !bool {
        var r = m.body();
        const uri = try r.string();
        const start = "application://";
        if (!std.mem.startsWith(u8, uri, start)) return false;
        const file = uri[start.len..];
        const id = if (std.mem.endsWith(u8, file, ".desktop")) file[0 .. file.len - ".desktop".len] else file;
        const sender: Name = .of(m.sender);
        const own: Name = .of(id);
        if (id.len == 0 or !eql(u8, own.slice(), id)) return false;
        const at = for (s.all[0..s.count], 0..) |*l, i| {
            if (eql(u8, l.sender.slice(), sender.slice()) and eql(u8, l.app.slice(), id)) break i;
        } else null;
        const before: Load = if (at) |i| s.all[i] else .{ .sender = sender, .app = own };
        var now = before;
        const end = try r.arrayEnd(8);
        while (r.pos < end) {
            try r.alignTo(8);
            const key = try r.string();
            const sig = try r.variant();
            if (eql(u8, key, "progress") and eql(u8, sig, "d")) {
                const v = try r.double();
                // NaN isn't greater than anything.
                now.part = if (v > 0) @intFromFloat(@min(v, 1) * 1000) else 0;
            } else if (eql(u8, key, "progress-visible") and eql(u8, sig, "b")) {
                now.seen = try r.boolean();
            } else try r.skip(sig);
        }
        if (at) |i| {
            if (now.seen) s.all[i] = now else s.drop(i);
        } else {
            if (!now.seen or s.count == most) return false;
            s.all[s.count] = now;
            s.count += 1;
        }
        return now.seen != before.seen or now.seen and now.part != before.part;
    }

    /// A program is gone, and what it was at with it.
    pub fn left(s: *Loads, app: *App, sender: []const u8) void {
        var i = s.count;
        while (i > 0) {
            i -= 1;
            if (!eql(u8, s.all[i].sender.slice(), sender)) continue;
            s.drop(i);
            app.dock.version += 1;
        }
    }
    fn drop(s: *Loads, i: usize) void {
        s.count -= 1;
        s.all[i] = s.all[s.count];
    }
    pub fn clear(s: *Loads, app: *App) void {
        if (s.count > 0) app.dock.version += 1;
        s.count = 0;
    }
};
