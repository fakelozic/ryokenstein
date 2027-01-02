//! Apps in a sandbox that go on without a window, or want to start when the person logs in. They ask the portal
//! (`org.freedesktop.portal.Background`), which writes the entry in `~/.config/autostart` itself: the same file that Settings
//! shows under "Open at login". Of us it only wants to know which apps have a window.
//!
//! An app without one goes on. Nobody is asked about it: what goes on is on the panel, and is ended there.

const std = @import("std");
const zui = @import("zui");
const Bus = @import("session.zig").Bus;
const portal = @import("session.zig").portal;
const App = @import("app.zig").App;
const wire = zui.dbus.wire;
const bus = zui.dbus.bus;

const its = "org.freedesktop.impl.portal.Background";

/// What an app is doing. One that isn't told of has no window.
const Doing = enum(u32) { open = 1, in_use = 2 };
/// What the person said about an app without a window: this time it may, and nothing is written down.
const this_time = 2;

/// Every app that has a window, once.
const Open = struct {
    app: *const App,
    at: usize = 0,

    fn next(q: *Open) ?struct { id: []const u8, doing: Doing } {
        const all = q.app.desk.windows.items;
        while (q.at < all.len) {
            const id = q.app.ownerOf(&all[q.at]);
            const before = all[0..q.at];
            q.at += 1;
            for (before) |*w| {
                if (std.mem.eql(u8, q.app.ownerOf(w), id)) break;
            } else {
                for (all[before.len..]) |*w| if (w.state.active and std.mem.eql(u8, q.app.ownerOf(w), id)) return .{ .id = id, .doing = .in_use };
                return .{ .id = id, .doing = .open };
            }
        }
        return null;
    }
    /// The same for the same apps, in whatever order.
    fn sum(app: *const App) u64 {
        var n: u64 = 0;
        var q: Open = .{ .app = app };
        while (q.next()) |one| n +%= std.hash.Wyhash.hash(0, one.id);
        return n;
    }
};

pub const Behind = struct {
    /// Which apps had a window when the portal asked last. Null: it never did.
    told: ?u64 = null,

    /// Says when that is different. Which window is in use changes all the time, and is no news.
    pub fn due(b: *Behind, s: *Bus) void {
        const old = b.told orelse return;
        const now = Open.sum(s.app);
        if (now == old or !s.link.works) return;
        b.told = now;
        var w = s.link.conn.signal(portal.path, its, "RunningApplicationsChanged", "");
        _ = s.link.conn.send(&w);
    }
};

fn states(ctx: *anyopaque, call: *bus.Call) wire.Error!void {
    const s: *Bus = @ptrCast(@alignCast(ctx));
    s.behind.told = Open.sum(s.app);
    var w = call.reply("a{sv}");
    const a = w.beginArray(8);
    var q: Open = .{ .app = s.app };
    while (q.next()) |one| w.entry(one.id, "u", @backingInt(one.doing));
    w.endArray(a);
    _ = call.send(&w);
}

fn goesOn(_: *anyopaque, call: *bus.Call) wire.Error!void {
    var w = call.reply("ua{sv}");
    w.uint32(0);
    const a = w.beginArray(8);
    w.entry("result", "u", @as(u32, this_time));
    w.endArray(a);
    _ = call.send(&w);
}

pub const interface: zui.dbus.Interface = .{
    .name = its,
    .methods = &.{
        .{ .name = "GetAppState", .out = "a{sv}", .handler = states },
        .{ .name = "NotifyBackground", .in = "oss", .out = "ua{sv}", .handler = goesOn },
    },
    .signals = &.{.{ .name = "RunningApplicationsChanged" }},
};
