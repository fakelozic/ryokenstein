//! Apps that show the screen, or one window, to others: calls and recorders. They ask the portal, and the portal asks
//! here (`org.freedesktop.impl.portal.ScreenCast`). The person says what may be seen (share_view.zig); then ryo-cast is
//! started for this one film, with a line to the window program that offers nothing else.
//!
//! What is shown stands in the panel for as long as it is, and can be stopped there.

const std = @import("std");
const zui = @import("zui");
const line = @import("line");
const Say = @import("cast_words").Say;
const app_mod = @import("app.zig");
const job_mod = @import("job.zig");
const portal = @import("session.zig").portal;
const Bus = @import("session.zig").Bus;
const Job = job_mod.Job;
const App = app_mod.App;
const Name = app_mod.Name;
const dbus = zui.dbus;
const wire = dbus.wire;
const bus = dbus.bus;
const sys = zui.os.sys;
const linux = std.os.linux;
const eql = std.mem.eql;
const second = std.time.ns_per_s;

const its = "org.freedesktop.impl.portal.ScreenCast";
const request = "org.freedesktop.impl.portal.Request";
const session = "org.freedesktop.impl.portal.Session";
/// Only the portal may ask: whoever else could would get what a person allowed once without a question.
pub const front = "org.freedesktop.portal.Desktop";

/// So many sessions at most, and so many answers that count again.
const most = 32;
/// So long a film has until it is there.
const patience = 10 * second;

pub const Types = packed struct(u32) { screen: bool = false, window: bool = false, _: u30 = 0 };
/// How the portal counts them in what it is told.
const monitor_type = 1;
const window_type = 2;

/// How long an answer counts.
const Persist = enum(u32) { once = 0, while_it_runs = 1, for_good = 2 };

/// The mouse pointer isn't there, is in the picture, or the app gets it by itself and draws it.
const Mouse = enum(u32) { hidden = 1, in = 2, apart = 4 };

const Answer = enum(u32) { yes = 0, cancelled = 1, failed = 2 };

/// What one app shows, or wants to.
pub const Share = struct {
    number: u32,
    /// The portal's name for it, and the portal's on the bus.
    path: Name,
    sender: Name,
    /// The app, as we know it.
    app: Name = .{},
    types: Types = .{ .screen = true },
    pointer: Mouse = .hidden,
    persist: Persist = .once,
    /// It was allowed before: 0 the screen, else a window.
    again: ?u32 = null,
    state: enum { idle, asks, begins, runs } = .idle,
    /// Who waits for the answer, and the portal's name for the question.
    caller: bus.Caller = .{},
    question: Name = .{},
    /// 0: the whole screen. And the window's title, for when it is gone.
    window: u32 = 0,
    title: Name = .{},
    until: u64 = 0,
    job: Job = .{},
    /// So much of what it said was read.
    read: usize = 0,
    /// The person has enough of it.
    stopped: bool = false,

    fn free(q: *Share, gpa: std.mem.Allocator) void {
        q.job.deinit(gpa);
        gpa.destroy(q);
    }
};

/// Something a person allowed, for as long as the app runs: the portal gives the number back.
const Grant = struct { number: u32, app: Name, window: u32 };

pub const Shares = struct {
    all: std.ArrayList(*Share) = .empty,
    grants: std.ArrayList(Grant) = .empty,
    count: u32 = 0,
    /// The question that was put up last.
    asked: u32 = 0,
    /// Where the loop hears that ryo-cast said something. -1: in tests.
    helpers: sys.fd_t = -1,
    scroll: @import("kit.zig").Scroll = .{},
    /// The person wants messages all the same, until nothing is shown any more.
    loud: bool = false,

    pub fn deinit(k: *Shares, gpa: std.mem.Allocator) void {
        k.clear(gpa);
        k.all.deinit(gpa);
        k.grants.deinit(gpa);
    }
    pub fn clear(k: *Shares, gpa: std.mem.Allocator) void {
        for (k.all.items) |q| q.free(gpa);
        k.all.clearRetainingCapacity();
        k.grants.clearRetainingCapacity();
    }

    /// So many are seen by somebody.
    pub fn running(k: *const Shares) usize {
        var n: usize = 0;
        for (k.all.items) |q| n += @intFromBool(q.state == .runs);
        return n;
    }
    /// All of the screen is.
    pub fn wholeScreen(k: *const Shares) bool {
        for (k.all.items) |q| if (q.state == .runs and q.window == 0) return true;
        return false;
    }

    pub fn new(k: *Shares, gpa: std.mem.Allocator) error{OutOfMemory}!*Share {
        const q = try gpa.create(Share);
        errdefer gpa.destroy(q);
        k.count +%= 1;
        q.* = .{ .number = k.count, .path = .{}, .sender = .{} };
        try k.all.append(gpa, q);
        return q;
    }
    fn find(k: *const Shares, path: []const u8, sender: []const u8) ?*Share {
        for (k.all.items) |q| if (eql(u8, q.path.slice(), path) and eql(u8, q.sender.slice(), sender)) return q;
        return null;
    }
    fn drop(k: *Shares, app: *App, q: *Share) void {
        unask(app, q);
        if (q.state == .runs) app.stir();
        for (k.all.items, 0..) |x, i| if (x == q) {
            _ = k.all.orderedRemove(i);
            break;
        };
        q.free(app.gpa);
    }
    /// The question goes away, if it is there.
    fn unask(app: *App, q: *const Share) void {
        if (app.ask) |a| if (a.what == .share and a.number == q.number) app.answer(false);
    }

    /// Whoever left the bus shows nothing any more.
    pub fn left(k: *Shares, app: *App, unique: []const u8) void {
        var i = k.all.items.len;
        while (i > 0) {
            i -= 1;
            if (eql(u8, k.all.items[i].sender.slice(), unique)) k.drop(app, k.all.items[i]);
        }
    }

    /// The portal takes something back: a call to an object that only lives so long. True: it was that.
    pub fn closes(k: *Shares, s: *Bus, m: *const wire.Message) bool {
        const whole = m.is(session, "Close");
        if (!whole and !m.is(request, "Close")) return false;
        if (!eql(u8, m.sender, s.front.slice())) return false;
        for (k.all.items) |q| {
            if (!eql(u8, q.sender.slice(), m.sender)) continue;
            if (whole and eql(u8, q.path.slice(), m.path)) {
                k.drop(s.app, q);
                break;
            }
            if (!whole and q.question.len > 0 and eql(u8, q.question.slice(), m.path)) {
                s.app.shares.settle(s, q, .cancelled);
                break;
            }
        } else if (!whole) return false;
        // One that ended by itself is closed all the same.
        if (m.wantsReply()) s.link.conn.replyEmpty(m);
        return true;
    }

    // ── what is allowed ──────────────────────────────────────────────────────────────────────

    const Before = struct { window: u32, lasts: bool };
    /// What came back from an earlier time, if it still is what it was.
    fn restored(k: *const Shares, app: *App, who: []const u8, r: *wire.Reader) wire.Error!?Before {
        try r.alignTo(8);
        const vendor = try r.string();
        const version_ = try r.uint32();
        const sig = try r.variant();
        if (!eql(u8, vendor, "ryo") or version_ != 1 or !eql(u8, sig, "(ubss)")) {
            try r.skip(sig);
            return null;
        }
        try r.alignTo(8);
        const number = try r.uint32();
        const whole = try r.boolean();
        const owner = try r.string();
        const title = try r.string();
        if (number != 0) {
            for (k.grants.items) |g| if (g.number == number and eql(u8, g.app.slice(), who)) {
                return if (g.window == 0 or titleOf(app, g.window) != null) .{ .window = g.window, .lasts = false } else null;
            };
            return null;
        }
        if (whole) return .{ .window = 0, .lasts = true };
        for (app.desk.windows.items) |*w| if (eql(u8, w.app, owner) and eql(u8, Name.of(w.title).slice(), title)) return .{ .window = w.number, .lasts = true };
        return null;
    }
    fn grant(k: *Shares, gpa: std.mem.Allocator, q: *const Share) u32 {
        for (k.grants.items) |g| if (g.window == q.window and eql(u8, g.app.slice(), q.app.slice())) return g.number;
        if (k.grants.items.len == most) _ = k.grants.orderedRemove(0);
        k.count +%= 1;
        if (k.count == 0) k.count = 1;
        k.grants.append(gpa, .{ .number = k.count, .app = q.app, .window = q.window }) catch return 0;
        return k.count;
    }

    // ── one after the other ──────────────────────────────────────────────────────────────────

    /// Does what there is to do. When to come again.
    pub fn due(k: *Shares, s: *Bus) ?u64 {
        const app = s.app;
        var next: ?u64 = null;
        var i: usize = 0;
        while (i < k.all.items.len) {
            const q = k.all.items[i];
            k.work(s, q);
            // It may be gone, and another one in its place.
            if (i >= k.all.items.len or k.all.items[i] != q) continue;
            if (q.state == .begins) next = @min(next orelse q.until, q.until);
            i += 1;
        }
        if (k.running() == 0) {
            k.loud = false;
            if (app.open == .sharing) app.close();
        }
        return next;
    }

    fn work(k: *Shares, s: *Bus, q: *Share) void {
        const app = s.app;
        switch (q.state) {
            .idle => {},
            .asks => k.ask(s, q),
            .begins, .runs => {
                if (q.stopped) {
                    // From now on it is asked again.
                    var i = k.grants.items.len;
                    while (i > 0) {
                        i -= 1;
                        if (eql(u8, k.grants.items[i].app.slice(), q.app.slice())) _ = k.grants.orderedRemove(i);
                    }
                    return k.end(s, q);
                }
                const over = q.job.step(app.gpa) != null;
                while (std.mem.findScalarPos(u8, q.job.said.items, q.read, '\n')) |at| {
                    const words = q.job.said.items[q.read..at];
                    q.read = at + 1;
                    switch (line.read(Say, words) catch continue) {
                        .ready => |r| if (q.state == .begins) {
                            q.state = .runs;
                            k.tell(s, q, r.node, r.serial, .{ r.width, r.height });
                            app.stir();
                        },
                        .over => |o| return k.fail(s, q, o.why == .gone, o.why == .pipewire),
                    }
                }
                // What was read isn't kept.
                std.mem.copyForwards(u8, q.job.said.items, q.job.said.items[q.read..]);
                q.job.said.shrinkRetainingCapacity(q.job.said.items.len - q.read);
                q.read = 0;
                if (over or q.state == .begins and app.time >= q.until) k.fail(s, q, false, false);
            },
        }
    }

    /// Puts the question up, and hears what came of it.
    fn ask(k: *Shares, s: *Bus, q: *Share) void {
        const app = s.app;
        const a = app.ask orelse {
            // It was there, and the person closed it.
            if (k.asked == q.number) return k.settle(s, q, .cancelled);
            // Something else waits for them first.
            if (!app.waits() or app.held != null or app.away) return;
            app.close();
            const a = app.gpa.create(app_mod.Ask) catch return k.settle(s, q, .failed);
            a.* = .{ .what = .share, .app = q.app, .number = q.number };
            a.choose.types = q.types;
            _ = a.choose.settle(app);
            if (q.persist == .for_good) a.choose.keep = false;
            k.asked = q.number;
            app.ask = a;
            return app.stir();
        };
        if (a.what != .share or a.number != q.number) {
            if (k.asked == q.number) k.settle(s, q, .cancelled);
            return;
        }
        if (a.state != .trying) return;
        q.window = a.choose.pick orelse 0;
        if (q.persist == .for_good and a.choose.keep != true) q.persist = .while_it_runs;
        app.answer(false);
        k.begin(s, q);
    }

    /// The question is over, without a film.
    fn settle(k: *Shares, s: *Bus, q: *Share, what: Answer) void {
        _ = k;
        unask(s.app, q);
        q.job.stop();
        q.state = .idle;
        q.question = .{};
        if (!s.link.works) return;
        var w = q.caller.reply(&s.link.conn, "ua{sv}");
        w.uint32(@backingInt(what));
        w.endArray(w.beginArray(8));
        _ = s.link.conn.send(&w);
        q.caller = .{};
    }

    /// It is allowed: the film is let in, and ryo-cast started for it.
    fn begin(k: *Shares, s: *Bus, q: *Share) void {
        const app = s.app;
        q.title = .of(titleOf(app, q.window) orelse "");
        q.state = .begins;
        q.until = app.time + patience;
        q.read = 0;
        app.note("share", if (q.window == 0) "screen" else q.title.slice());
        if (!app.live) return;
        k.start(app, q) catch k.fail(s, q, false, false);
    }
    fn start(k: *Shares, app: *App, q: *Share) !void {
        const path = job_mod.ours(app.env, "ryo-cast") orelse return error.Missing;
        const pair = try sys.socketPair();
        defer sys.close(pair[0]);
        // Its other end belongs to the line from here on.
        if (!app.desk.film(pair[1], q.window)) {
            sys.close(pair[1]);
            return error.TooOld;
        }
        var number: [16]u8 = undefined;
        const set = [_]zui.os.spawn.Var{.{ .name = "WAYLAND_SOCKET", .value = std.fmt.bufPrint(&number, "{d}", .{pair[0]}) catch unreachable }};
        const args: []const [*:0]const u8 = switch (q.pointer) {
            .hidden => &.{path.z()},
            .in => &.{ path.z(), "--pointer" },
            .apart => &.{ path.z(), "--pointer-apart" },
        };
        if (!q.job.startWith(app.env, args, "", &set, &.{pair[0]})) return error.CantStart;
        if (k.helpers < 0) return;
        var event: linux.epoll_event = .{ .events = linux.EPOLL.IN, .data = .{ .fd = q.job.fd } };
        _ = try sys.check(linux.epoll_ctl(k.helpers, linux.EPOLL.CTL_ADD, q.job.fd, &event));
    }

    /// The app hears where its film is.
    fn tell(k: *Shares, s: *Bus, q: *Share, node: u32, serial: u64, px: [2]u32) void {
        const app = s.app;
        q.question = .{};
        if (!s.link.works) return;
        var w = q.caller.reply(&s.link.conn, "ua{sv}");
        w.uint32(@backingInt(Answer.yes));
        const all = w.beginArray(8);
        w.beginStruct();
        w.string("streams");
        w.variant("a(ua{sv})");
        const streams = w.beginArray(8);
        w.beginStruct();
        w.uint32(node);
        const more = w.beginArray(8);
        const size: [2]f32 = if (q.window == 0) app.screen else .{ @as(f32, @floatFromInt(px[0])) / app.scale, @as(f32, @floatFromInt(px[1])) / app.scale };
        if (q.window == 0) pairOf(&w, "position", .{ 0, 0 });
        pairOf(&w, "size", .{ @intFromFloat(@round(size[0])), @intFromFloat(@round(size[1])) });
        w.entry("source_type", "u", @as(u32, if (q.window == 0) monitor_type else window_type));
        w.entry("pipewire-serial", "t", serial);
        w.endArray(more);
        w.endArray(streams);
        w.entry("persist_mode", "u", @backingInt(q.persist));
        if (q.persist != .once) {
            const by = for (app.desk.windows.items) |*x| {
                if (x.number == q.window) break x.app;
            } else "";
            w.beginStruct();
            w.string("restore_data");
            w.variant("(suv)");
            w.beginStruct();
            w.string("ryo");
            w.uint32(1);
            w.variant("(ubss)");
            w.beginStruct();
            // For good: what it is, for there is nobody left who knows the number.
            w.uint32(if (q.persist == .for_good) 0 else k.grant(app.gpa, q));
            w.boolean(q.window == 0);
            w.string(by);
            w.string(q.title.slice());
        }
        w.endArray(all);
        _ = s.link.conn.send(&w);
        q.caller = .{};
    }
    fn pairOf(w: *wire.Writer, key: []const u8, v: [2]i32) void {
        w.beginStruct();
        w.string(key);
        w.variant("(ii)");
        w.beginStruct();
        w.int32(v[0]);
        w.int32(v[1]);
    }

    /// The film ended, or never began. `gone`: its window was closed, which nobody has to be told.
    fn fail(k: *Shares, s: *Bus, q: *Share, gone: bool, pipewire: bool) void {
        if (!gone) s.app.tell(.screen, if (q.state == .runs) "Screen sharing stopped" else "Couldn’t share your screen", if (pipewire) "PipeWire isn’t running." else "");
        if (q.state == .begins) return k.settle(s, q, .failed);
        k.end(s, q);
    }
    /// The app is told that it is over.
    fn end(k: *Shares, s: *Bus, q: *Share) void {
        if (q.state == .begins) k.settle(s, q, .cancelled);
        if (s.link.works) {
            var w = s.link.conn.signalTo(q.sender.slice(), q.path.slice(), session, "Closed", "");
            _ = s.link.conn.send(&w);
        }
        k.drop(s.app, q);
    }
};

/// What a window is called. Null: it isn't there any more.
pub fn titleOf(app: *const App, window: u32) ?[]const u8 {
    for (app.desk.windows.items) |*w| if (w.number == window) return w.title;
    return null;
}

// ── what the portal asks ─────────────────────────────────────────────────────────────────────

pub const interface: dbus.Interface = .{
    .name = its,
    .methods = &.{
        .{ .name = "CreateSession", .in = "oosa{sv}", .out = "ua{sv}", .handler = create },
        .{ .name = "SelectSources", .in = "oosa{sv}", .out = "ua{sv}", .handler = select },
        .{ .name = "Start", .in = "oossa{sv}", .out = "ua{sv}", .handler = start_ },
    },
    .properties = &.{ .{ .name = "AvailableSourceTypes", .signature = "u" }, .{ .name = "AvailableCursorModes", .signature = "u" }, .{ .name = "version", .signature = "u" } },
    .get = property,
};
fn property(_: *anyopaque, index: usize, w: *wire.Writer) void {
    w.uint32(switch (index) {
        0 => monitor_type | window_type,
        1 => @as(u32, @backingInt(Mouse.hidden)) | @backingInt(Mouse.in) | @backingInt(Mouse.apart),
        else => 6,
    });
}
fn of(ctx: *anyopaque) *Bus {
    return @ptrCast(@alignCast(ctx));
}
pub fn say(call: *bus.Call, what: Answer) void {
    var w = call.reply("ua{sv}");
    w.uint32(@backingInt(what));
    w.endArray(w.beginArray(8));
    _ = call.send(&w);
}
/// Null: it was told no.
pub fn known(s: *Bus, call: *bus.Call) bool {
    if (s.front.len > 0 and eql(u8, call.message.sender, s.front.slice())) return true;
    call.fail("org.freedesktop.DBus.Error.AccessDenied", "only the desktop portal may ask");
    return false;
}

fn create(ctx: *anyopaque, call: *bus.Call) wire.Error!void {
    const s = of(ctx);
    if (!known(s, call)) return;
    _ = try call.args.objectPath();
    const path = try call.args.objectPath();
    const who = try call.args.string();
    const k = &s.app.shares;
    const sender = call.message.sender;
    if (path.len > 256 or k.all.items.len == most or k.find(path, sender) != null) return say(call, .failed);
    const q = k.new(s.gpa) catch return say(call, .failed);
    q.path = .of(path);
    q.sender = .of(sender);
    q.app = .of(who);
    var w = call.reply("ua{sv}");
    w.uint32(@backingInt(Answer.yes));
    const a = w.beginArray(8);
    w.entry("session_id", "s", path);
    w.endArray(a);
    _ = call.send(&w);
}

fn select(ctx: *anyopaque, call: *bus.Call) wire.Error!void {
    const s = of(ctx);
    if (!known(s, call)) return;
    _ = try call.args.objectPath();
    const k = &s.app.shares;
    const q = k.find(try call.args.objectPath(), call.message.sender);
    _ = try call.args.string();
    if (q == null or q.?.state != .idle) return say(call, .failed);
    var types: Types = .{ .screen = true };
    var pointer: Mouse = .hidden;
    var persist: Persist = .once;
    var again: ?Shares.Before = null;
    const r = &call.args;
    const end = try r.arrayEnd(8);
    while (r.pos < end) {
        try r.alignTo(8);
        const key = try r.string();
        const sig = try r.variant();
        if (eql(u8, sig, "u") and !eql(u8, key, "restore_data")) {
            const v = try r.uint32();
            if (eql(u8, key, "types")) types = @bitCast(v & 3) else if (eql(u8, key, "cursor_mode")) pointer = std.enums.fromInt(Mouse, v) orelse .hidden else if (eql(u8, key, "persist_mode")) persist = std.enums.fromInt(Persist, v) orelse .once;
        } else if (eql(u8, key, "restore_data") and eql(u8, sig, "(suv)")) {
            again = try k.restored(s.app, q.?.app.slice(), r);
        } else try r.skip(sig);
    }
    if (types == Types{}) return say(call, .failed);
    q.?.types = types;
    q.?.pointer = pointer;
    q.?.persist = persist;
    q.?.again = null;
    // Only what it asks for now, and no longer than was allowed.
    if (again) |a| if (if (a.window == 0) types.screen else types.window) {
        q.?.again = a.window;
        if (persist == .for_good and !a.lasts) q.?.persist = .while_it_runs;
    };
    say(call, .yes);
}

fn start_(ctx: *anyopaque, call: *bus.Call) wire.Error!void {
    const s = of(ctx);
    if (!known(s, call)) return;
    const handle = try call.args.objectPath();
    const k = &s.app.shares;
    const q = k.find(try call.args.objectPath(), call.message.sender) orelse return say(call, .failed);
    if (q.state != .idle or handle.len > 256) return say(call, .failed);
    q.question = .of(handle);
    q.caller = call.later();
    if (q.again) |w| {
        q.window = w;
        return k.begin(s, q);
    }
    // Each question is another one.
    k.count +%= 1;
    q.number = k.count;
    q.state = .asks;
}
