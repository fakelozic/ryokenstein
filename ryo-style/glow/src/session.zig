//! The session bus, as the panel uses it: what of the desktop's services only whoever draws it can answer. How all looks,
//! who keeps the screen on, who may see it, how far a download is. Each has a file of its own; here is the one connection
//! they share. Messages of apps are the part `notify`'s (mail.zig), and what was copied is the part `clipboard`'s.
//!
//! Anybody may send anything, as fast as they like. So nothing here waits for anybody, and one turn takes a few
//! thousandths of a second at most.

const std = @import("std");
const zui = @import("zui");
const looks = @import("looks_portal.zig");
const awake = @import("awake.zig");
const behind = @import("behind.zig");
const share = @import("share.zig");
const grabs = @import("grabs.zig");
const loads = @import("loads.zig");
const Link = @import("bus").Link;
const app_mod = @import("app.zig");
const App = app_mod.App;
const Name = app_mod.Name;
const dbus = zui.dbus;
const wire = dbus.wire;
const bus = dbus.bus;
const sys = zui.os.sys;
const eql = std.mem.eql;
const ms = std.time.ns_per_ms;

/// The desktop portal asks us here, for apps in a Flatpak and for browsers.
pub const portal = struct {
    pub const name = "org.freedesktop.impl.portal.desktop.ryo";
    pub const path = "/org/freedesktop/portal/desktop";
};

/// What we are called, for whoever looks for it.
const names = [_][]const u8{ portal.name, awake.screen_name, awake.power_name, loads.name };

/// The largest message that is read, and the largest that is sent.
const sizes: dbus.conn.Sizes = .{ .in = 4 << 20, .out = 64 << 10, .scratch = 64 << 10 };
/// So long one turn lasts at most.
const turn = 4 * ms;

const Tag = enum {
    /// Whether a name is ours.
    name,
    guid,
    /// Who the desktop portal is.
    front,
};

pub const Bus = struct {
    gpa: std.mem.Allocator,
    link: Link,
    app: *App = undefined,
    pending: bus.Pending(Tag, 64) = .{},
    count: u32 = 0,
    /// So many of our names the bus hasn't given us yet.
    missing: usize = 0,
    /// The desktop portal's own name on the bus.
    front: Name = .{},
    /// How all looked when it was told last. Null: nobody was told yet, whoever wants to know asks.
    looked: ?looks.Look = null,
    awake: awake.Awake = .{},
    behind: behind.Behind = .{},
    server: dbus.Server = undefined,
    objects: [4]*const dbus.Object = undefined,
    ours: dbus.Object = undefined,
    screens: [2]dbus.Object = undefined,
    power: dbus.Object = undefined,

    /// In place: it can't move afterwards.
    pub fn init(s: *Bus, gpa: std.mem.Allocator, env: sys.Environ) void {
        s.* = .{ .gpa = gpa, .link = .{ .gpa = gpa, .env = env, .sizes = sizes } };
        s.ours = .{ .path = portal.path, .interfaces = &.{ &looks.interface, &awake.for_portal, &behind.interface, &share.interface, &grabs.interface }, .ctx = s };
        for (&s.screens, awake.screen_paths) |*o, at| o.* = .{ .path = at, .interfaces = &.{&awake.screen}, .ctx = s };
        s.power = .{ .path = awake.power_path, .interfaces = &.{&awake.power}, .ctx = s };
        s.objects = .{ &s.ours, &s.screens[0], &s.screens[1], &s.power };
        s.server = .{ .objects = &s.objects };
    }

    pub fn deinit(s: *Bus) void {
        s.awake.deinit(s.gpa);
        s.link.deinit();
    }

    /// Says who we are. The calls wait in the buffer until the bus lets us in.
    pub fn begin(s: *Bus) void {
        const c = &s.link.conn;
        _ = s.pending.expectFromBus(c.call(bus.bus_name, bus.bus_path, bus.bus_name, "GetId", "", .{}), .guid);
        // Who leaves is known at once: what they wished for goes with them.
        _ = bus.addMatch(c, .{ .sender = bus.bus_name, .interface = bus.bus_name, .member = "NameOwnerChanged" });
        // Any app may say how far it is with something.
        _ = bus.addMatch(c, .{ .interface = loads.interface, .member = "Update" });
        _ = s.pending.expectFromBus(bus.getNameOwner(c, share.front), .front);
        s.missing = names.len;
        for (names) |name| _ = s.pending.expectFromBus(bus.requestName(c, name, 0), .name);
    }

    fn lost(s: *Bus, now: u64) void {
        s.link.lost(now);
        s.pending = .{};
        s.awake.clear(s.gpa);
        s.behind = .{};
        if (s.app.ask) |a| if (a.what == .share) s.app.answer(false);
        s.app.shares.clear(s.gpa);
        s.app.grabs.clear();
        s.app.loads.clear(s.app);
        s.front = .{};
    }

    /// Whoever asks for the desktop's services now finds them, or there is no bus to ask on.
    pub fn ready(s: *const Bus) bool {
        return if (s.link.works) s.missing == 0 else s.link.tries > 0;
    }

    pub fn step(s: *Bus, app: *App, loop: *zui.surface.Loop, slot: *?usize) void {
        s.app = app;
        const now = app.time;
        const l = &s.link;
        if (l.found(now)) s.begin();
        if (l.works) {
            var got: i16 = 0;
            if (slot.*) |i| {
                got = loop.ready(i);
                loop.remove(i);
                slot.* = null;
            }
            l.conn.pump(got) catch s.lost(now);
        }
        if (l.works) s.take(sys.monoNs() + turn) catch s.lost(now);
        if (l.works) {
            slot.* = loop.add(l.conn.fd, l.conn.pollEvents()) catch null;
            if (l.more) loop.wakeAt(now);
        }
        if (l.again) |at| loop.wakeAt(at);
        if (s.due()) |at| loop.wakeAt(at);
        s.flush();
    }
    pub fn flush(s: *Bus) void {
        if (s.link.works) s.link.conn.flush() catch s.lost(s.app.time);
    }

    /// Everything that came, but no longer than `until`.
    pub fn take(s: *Bus, until: u64) !void {
        while (try s.link.next(until)) |m| s.message(&m);
    }

    pub fn message(s: *Bus, m: *const wire.Message) void {
        if (m.kind == .call) {
            if (s.awake.closes(s, m) or s.app.shares.closes(s, m) or s.app.grabs.closes(s, m)) return;
            _ = s.server.handle(&s.link.conn, m);
            return;
        }
        if (bus.nameOwnerChanged(m)) |c| {
            if (eql(u8, c.name, share.front)) s.front = .of(c.new);
            if (c.new.len == 0 and c.name.len > 0 and c.name[0] == ':') s.left(c.name);
            return;
        }
        if (m.kind == .signal and m.is(loads.interface, "Update")) return s.app.loads.hear(s.app, m);
        const tag = s.pending.take(m) orelse return;
        const good = m.kind == .reply;
        var r = m.body();
        switch (tag) {
            .name => s.missing -|= 1,
            .guid => s.link.welcomed(),
            .front => if (good and eql(u8, m.signature, "s")) {
                s.front = .of(r.string() catch return);
            },
        }
    }

    /// Somebody left the bus.
    fn left(s: *Bus, unique: []const u8) void {
        s.awake.left(s, unique);
        s.app.shares.left(s.app, unique);
        s.app.loads.left(s.app, unique);
    }

    pub fn nextNumber(s: *Bus) u32 {
        s.count +%= 1;
        return s.count;
    }

    /// Tells what happened since the last time. When to come again.
    pub fn due(s: *Bus) ?u64 {
        const app = s.app;
        const shares = app.shares.due(s);
        app.grabs.due(s);
        s.awake.due(s);
        s.behind.due(s);
        const look: looks.Look = .of(app);
        if (s.looked) |old| if (s.link.works) looks.changed(s, old, look);
        s.looked = look;
        return shares;
    }
};
