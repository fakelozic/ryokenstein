//! An app that wants a colour from the screen, or a picture of it (`org.freedesktop.impl.portal.Screenshot`): a drawing program with
//! its pipette, a mail program with "Insert screenshot". The person chooses on the frozen screen, as with our own keys
//! (shot.zig), and only the app gets it: nothing is copied, and no message comes.
//!
//! All of the screen without choosing goes only to an app that the portal has asked the person about.

const std = @import("std");
const zui = @import("zui");
const App = @import("app.zig").App;
const Bus = @import("notify_bus.zig").Bus;
const Name = @import("app.zig").Name;
const shot = @import("shot.zig");
const share = @import("share.zig");
const links = @import("links.zig");
const dbus = zui.dbus;
const wire = dbus.wire;
const bus = dbus.bus;
const sys = zui.os.sys;
const eql = std.mem.eql;

const its = "org.freedesktop.impl.portal.Screenshot";
const request = "org.freedesktop.impl.portal.Request";
/// So long the screen has to freeze. It doesn't while it is locked, or something is in the hand.
const patience = 3 * std.time.ns_per_s;

pub const Wants = enum { colour, picture, all };
const Answer = enum(u32) { yes = 0, cancelled = 1, failed = 2 };

/// One at a time: there is one screen.
pub const Grabs = struct {
    /// Each question is another one: a picture that comes too late is for nobody.
    count: u32 = 0,
    now: ?struct {
        wants: Wants,
        caller: bus.Caller,
        question: Name,
        until: u64,
        /// The screen is frozen, or was.
        begun: bool = false,
        /// It was taken, and is on its way into a file.
        taken: bool = false,
    } = null,
    /// What came of it, until the bus tells it.
    got: union(enum) { nothing, colour: u24, file: sys.Path, cancelled, failed } = .nothing,

    /// The window program says how far the choosing is.
    pub fn told(k: *Grabs, app: *App, new: shot.Told) void {
        const q = if (k.now) |*q| q else return;
        if (new.way != .none) {
            const first = !q.begun;
            q.begun = true;
            if (q.wants == .all and first) app.desk.takePicture();
        } else if (q.begun and !q.taken and k.got == .nothing) k.got = .cancelled;
    }

    /// Something was taken, in that way. The number of the question it answers, or 0: it is for the person.
    pub fn takes(k: *Grabs, way: shot.Way) u32 {
        const q = if (k.now) |*q| q else return 0;
        if (q.taken or k.got != .nothing) return 0;
        // The person went over to something else with a key: that is theirs, and the app gets nothing.
        if ((q.wants == .colour) != (way == .colour)) {
            k.got = .cancelled;
            return 0;
        }
        q.taken = true;
        return k.count;
    }
    pub fn give(k: *Grabs, number: u32, what: @FieldType(Grabs, "got")) void {
        if (k.now != null and number == k.count) k.got = what;
    }

    /// The portal doesn't want it any more. True: it was this.
    pub fn closes(k: *Grabs, s: *Bus, m: *const wire.Message) bool {
        const q = if (k.now) |*q| q else return false;
        if (!m.is(request, "Close") or !eql(u8, m.sender, s.front.slice()) or !eql(u8, q.question.slice(), m.path)) return false;
        if (!q.taken) s.app.desk.capture(.none);
        k.got = .cancelled;
        if (m.wantsReply()) s.conn.replyEmpty(m);
        return true;
    }

    /// Nobody is there any more to tell.
    pub fn clear(k: *Grabs, app: *App) void {
        const q = k.now orelse return;
        if (!q.taken) app.desk.capture(.none);
        k.over();
    }
    fn over(k: *Grabs) void {
        k.now = null;
        k.got = .nothing;
    }

    /// Tells what came of it. When to come again.
    pub fn due(k: *Grabs, s: *Bus) ?u64 {
        const q = &(k.now orelse return null);
        if (k.got == .nothing and !q.begun and s.app.time >= q.until) {
            s.app.desk.capture(.none);
            k.got = .failed;
        }
        if (k.got == .nothing) return if (q.begun) null else q.until;
        if (s.works) {
            var w = q.caller.reply(&s.conn, "ua{sv}");
            w.uint32(@backingInt(@as(Answer, switch (k.got) {
                .nothing => unreachable,
                .colour, .file => .yes,
                .cancelled => .cancelled,
                .failed => .failed,
            })));
            const all = w.beginArray(8);
            switch (k.got) {
                .colour => |c| {
                    w.beginStruct();
                    w.string("color");
                    w.variant("(ddd)");
                    w.beginStruct();
                    for ([_]u5{ 16, 8, 0 }) |by| w.double(@as(f64, @floatFromInt(c >> by & 0xff)) / 255);
                },
                .file => |*path| {
                    var b: [3 * 4096 + 16]u8 = undefined;
                    var out: std.Io.Writer = .fixed(&b);
                    links.address(&out, path.slice()) catch unreachable;
                    w.entry("uri", "s", out.buffered());
                },
                else => {},
            }
            w.endArray(all);
            _ = s.conn.send(&w);
        }
        k.over();
        return null;
    }
};

pub const interface: dbus.Interface = .{
    .name = its,
    .methods = &.{
        .{ .name = "Screenshot", .in = "ossa{sv}", .out = "ua{sv}", .handler = picture },
        .{ .name = "PickColor", .in = "ossa{sv}", .out = "ua{sv}", .handler = colour },
    },
    .properties = &.{.{ .name = "version", .signature = "u" }},
    .get = property,
};
fn property(_: *anyopaque, _: usize, w: *wire.Writer) void {
    w.uint32(2);
}

fn picture(ctx: *anyopaque, call: *bus.Call) wire.Error!void {
    return begin(ctx, call, .all);
}
fn colour(ctx: *anyopaque, call: *bus.Call) wire.Error!void {
    return begin(ctx, call, .colour);
}
fn begin(ctx: *anyopaque, call: *bus.Call, what: Wants) wire.Error!void {
    const s: *Bus = @ptrCast(@alignCast(ctx));
    if (!share.known(s, call)) return;
    const handle = try call.args.objectPath();
    _ = try call.args.string();
    _ = try call.args.string();
    var chooses = false;
    var asked = false;
    const end = try call.args.arrayEnd(8);
    while (call.args.pos < end) {
        try call.args.alignTo(8);
        const key = try call.args.string();
        const sig = try call.args.variant();
        if (!eql(u8, sig, "b")) {
            try call.args.skip(sig);
            continue;
        }
        const v = try call.args.boolean();
        if (eql(u8, key, "interactive")) chooses = v else if (eql(u8, key, "permission_store_checked")) asked = v;
    }
    const app = s.app;
    const k = &app.grabs;
    if (k.now != null or app.shots.now.way != .none or handle.len > 256) return share.say(call, .failed);
    const wants: Wants = if (what == .colour) .colour else if (chooses or !asked) .picture else .all;
    k.over();
    k.count +%= 1;
    if (k.count == 0) k.count = 1;
    k.now = .{ .wants = wants, .caller = call.later(), .question = .of(handle), .until = app.time + patience };
    app.desk.capture(switch (wants) {
        .colour => .colour,
        .picture => .area,
        .all => .screen,
    });
}
