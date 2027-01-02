//! An app that wants a colour from the screen, or a picture of it (`org.freedesktop.impl.portal.Screenshot`): a drawing program with
//! its pipette, a mail program with "Insert screenshot". The person chooses on the frozen screen, as with our own keys, and only
//! the app gets it: nothing is copied, and no message comes.
//!
//! The screen and its pictures aren't the panel's. The window program starts the program for screenshots, and that one answers
//! with one line into a pipe (ryo-desk-v1.xml, `shoot`). Whatever goes wrong there, the pipe ends, and the app hears so.
//!
//! All of the screen without choosing goes only to an app that the portal has asked the person about.

const std = @import("std");
const zui = @import("zui");
const Bus = @import("session.zig").Bus;
const Name = @import("app.zig").Name;
const share = @import("share.zig");
const links = @import("links.zig");
const dbus = zui.dbus;
const wire = dbus.wire;
const bus = dbus.bus;
const sys = zui.os.sys;
const linux = std.os.linux;
const eql = std.mem.eql;

const its = "org.freedesktop.impl.portal.Screenshot";
const request = "org.freedesktop.impl.portal.Request";

/// What Linux takes.
const most_path = 4096;

const Wants = enum { colour, picture };
const Answer = enum(u32) { yes = 0, cancelled = 1, failed = 2 };

/// One at a time: there is one screen.
pub const Grabs = struct {
    /// The panel's loop waits for what is in here too. -1: there is no loop.
    helpers: sys.fd_t = -1,
    now: ?struct {
        wants: Wants,
        caller: bus.Caller,
        question: Name,
        /// The answer comes here. Who closes it doesn't want it any more.
        pipe: sys.fd_t,
        line: [most_path + 16]u8 = undefined,
        len: usize = 0,
    } = null,

    /// The portal doesn't want it any more. True: it was this.
    pub fn closes(k: *Grabs, s: *Bus, m: *const wire.Message) bool {
        const q = if (k.now) |*q| q else return false;
        if (!m.is(request, "Close") or !eql(u8, m.sender, s.front.slice()) or !eql(u8, q.question.slice(), m.path)) return false;
        k.tell(s, .cancelled);
        if (m.wantsReply()) s.link.conn.replyEmpty(m);
        return true;
    }

    /// Nobody is there any more to tell.
    pub fn clear(k: *Grabs) void {
        const q = k.now orelse return;
        sys.close(q.pipe);
        k.now = null;
    }

    /// Reads what has come of the answer.
    pub fn due(k: *Grabs, s: *Bus) void {
        const q = if (k.now) |*q| q else return;
        while (q.len < q.line.len) {
            const n = sys.read(q.pipe, q.line[q.len..]) catch |err| switch (err) {
                error.WouldBlock, error.Interrupted => return,
                else => return k.tell(s, .failed),
            };
            if (n == 0) return k.tell(s, .failed);
            const at = q.len;
            q.len += n;
            if (std.mem.findScalar(u8, q.line[at..q.len], '\n')) |end| return k.tell(s, .read(q.line[0 .. at + end], q.wants));
        }
        k.tell(s, .failed);
    }

    fn tell(k: *Grabs, s: *Bus, got: Got) void {
        const q = &k.now.?;
        defer k.clear();
        if (!s.link.works) return;
        var w = q.caller.reply(&s.link.conn, "ua{sv}");
        w.uint32(@backingInt(@as(Answer, switch (got) {
            .colour, .file => .yes,
            .cancelled => .cancelled,
            .failed => .failed,
        })));
        const all = w.beginArray(8);
        switch (got) {
            .colour => |c| {
                w.beginStruct();
                w.string("color");
                w.variant("(ddd)");
                w.beginStruct();
                for ([_]u5{ 16, 8, 0 }) |by| w.double(@as(f64, @floatFromInt(c >> by & 0xff)) / 255);
            },
            .file => |path| {
                var b: [3 * most_path + 16]u8 = undefined;
                var out: std.Io.Writer = .fixed(&b);
                links.address(&out, path) catch unreachable;
                w.entry("uri", "s", out.buffered());
            },
            .cancelled, .failed => {},
        }
        w.endArray(all);
        _ = s.link.conn.send(&w);
    }
};

/// What came of it.
const Got = union(enum) {
    colour: u24,
    file: []const u8,
    cancelled,
    failed,

    fn read(line: []const u8, wants: Wants) Got {
        if (eql(u8, line, "cancelled")) return .cancelled;
        // The person went over to something else with a key: the app didn't ask for that, and doesn't get it.
        if (std.mem.cutPrefix(u8, line, "file ")) |path| {
            if (path.len < 2 or path[0] != '/' or path.len > most_path) return .failed;
            return if (wants == .picture) .{ .file = path } else .cancelled;
        }
        if (std.mem.cutPrefix(u8, line, "colour ")) |c| {
            if (c.len != 6) return .failed;
            const number = std.fmt.parseInt(u24, c, 16) catch return .failed;
            return if (wants == .colour) .{ .colour = number } else .cancelled;
        }
        return .failed;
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
    return begin(ctx, call, .picture);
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
    const k = &s.app.grabs;
    if (k.now != null or handle.len > 256) return share.say(call, .failed);
    var ends: [2]sys.fd_t = undefined;
    _ = sys.check(linux.pipe2(&ends, .{ .CLOEXEC = true, .NONBLOCK = true })) catch return share.say(call, .failed);
    const at_once = what == .picture and !chooses and asked;
    if (!s.app.desk.shoot(if (what == .colour) .colour else if (at_once) .screen else .area, at_once, ends[1])) {
        for (ends) |fd| sys.close(fd);
        return share.say(call, .failed);
    }
    k.now = .{ .wants = what, .caller = call.later(), .question = .of(handle), .pipe = ends[0] };
    if (k.helpers < 0) return;
    var event: linux.epoll_event = .{ .events = linux.EPOLL.IN, .data = .{ .fd = ends[0] } };
    _ = sys.check(linux.epoll_ctl(k.helpers, linux.EPOLL.CTL_ADD, ends[0], &event)) catch return k.tell(s, .failed);
}
