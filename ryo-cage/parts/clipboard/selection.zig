//! The line to the clipboard: the window program tells us, and nobody else, what is copied, and takes
//! from us what is to be there. Which bytes that are is no business of this file.

const std = @import("std");
const zui = @import("zui");
const file = @import("file.zig");
const wire = @import("spoken");
const wl = zui.wl;
const sys = zui.os.sys;
const linux = std.os.linux;
const Manager = wire.ext_data_control_manager_v1;
const Device = wire.ext_data_control_device_v1;
const OfferLine = wire.ext_data_control_offer_v1;
const Source = wire.ext_data_control_source_v1;
const Keeper = wire.ryo_clipboard_v1;
const p = wl.protocol;

/// Password managers and browsers offer this beside a password, and it says "secret".
const hint = "x-kde-passwordManagerHint";
const mark_start = "application/x-ryo-kept-";

/// What an app offers.
pub const Offer = struct {
    id: u32 = 0,
    /// For each kind, which of its names; 255: not that kind.
    has: std.enums.EnumArray(file.Kind, u8) = .initFill(none),
    /// GTK writes every name in small letters, and wants it asked for like that.
    hint: enum { none, usual, small } = .none,
    /// It is what we put there.
    ours: bool = false,

    const none = 255;

    pub fn comes(o: *const Offer, k: file.Kind) bool {
        return o.has.get(k) != none;
    }
    fn take(o: *Offer, name: []const u8, mark: []const u8) void {
        if (std.ascii.eqlIgnoreCase(name, hint)) o.hint = if (std.mem.eql(u8, name, hint)) .usual else .small;
        if (std.mem.eql(u8, name, mark)) o.ours = true;
        const k = file.Kind.of(name) orelse return;
        for (k.names(), 0..) |n, i| if (std.mem.eql(u8, n, name) and i < o.has.get(k)) o.has.set(k, @intCast(i));
    }
};

pub const Event = union(enum) {
    /// An app copied something: it is in `Line.there`.
    there,
    /// What we put there is there now.
    ours,
    /// The clipboard is empty.
    nothing,
    /// An app wants what we put there. Who takes this closes the descriptor.
    send: struct { kind: file.Kind, fd: sys.fd_t },
    /// What we put there isn't there any more.
    cancelled,
    /// An app emptied it itself. Said just before `nothing`.
    emptied,
    /// A line to the shell. Who takes this closes it.
    shell: sys.fd_t,
    /// The window program has done all we asked for up to this number.
    done: u32,
};

pub const Line = struct {
    /// Null in tests: nobody is told.
    conn: ?*wl.Conn = null,
    manager: u32 = 0,
    device: u32 = 0,
    keeper: u32 = 0,
    offers: [4]Offer = @splat(.{}),
    there: Offer = .{},
    source: u32 = 0,
    /// The last question whether all is done.
    question: u32 = 0,
    mark: [mark_start.len + 16]u8 = undefined,

    pub const Error = wl.Error || error{NotTheKeeper};

    /// `conn` is the line the window program gave us when it started us: on any other there is none of this.
    pub fn init(conn: *wl.Conn) Error!Line {
        var globals: wl.Globals = .{};
        try globals.listen(conn);
        const Hear = struct {
            g: *wl.Globals,
            pub const HandleError = wl.Error;
            pub fn handle(h: *@This(), m: wl.Message) wl.Error!void {
                _ = try h.g.handle(m);
            }
        };
        var hear: Hear = .{ .g = &globals };
        try conn.roundtrip(&hear);
        var l: Line = .{};
        l.keeper = try globals.bind(conn, Keeper, 1) orelse return error.NotTheKeeper;
        l.manager = try globals.bind(conn, Manager, 1) orelse return error.NotTheKeeper;
        const seat = try globals.bind(conn, p.wl_seat, 1) orelse return error.NotTheKeeper;
        l.device = try Manager.get_data_device(conn, l.manager, seat);
        l.conn = conn;
        var random: u64 = undefined;
        _ = sys.check(linux.getrandom(std.mem.asBytes(&random), 8, 0)) catch return error.Failed;
        _ = std.fmt.bufPrint(&l.mark, "{s}{x:0>16}", .{ mark_start, random }) catch unreachable;
        return l;
    }

    pub fn handle(l: *Line, m: wl.Message) !?Event {
        const conn = l.conn orelse return null;
        if (try m.as(Keeper)) |e| return switch (e) {
            .emptied => .emptied,
            .shell => |q| .{ .shell = @backingInt(q.line) },
        };
        if (l.question != 0 and m.id == l.question) {
            l.question = 0;
            return .{ .done = m.id };
        }
        if (m.id == 0) return null;
        if (m.id == l.device) {
            switch (try m.decode(Device)) {
                .data_offer => |e| {
                    const free = for (&l.offers) |*o| {
                        if (o.id == 0) break o;
                    } else &l.offers[0];
                    if (free.id != 0) try OfferLine.destroy(conn, free.id);
                    free.* = .{ .id = e.id };
                },
                .selection => |e| {
                    if (l.there.id != 0) try OfferLine.destroy(conn, l.there.id);
                    l.there = .{};
                    for (&l.offers) |*o| if (o.id != 0 and o.id == e.id) {
                        l.there = o.*;
                        o.* = .{};
                    };
                    if (l.there.id == 0) return .nothing;
                    return if (l.there.ours) .ours else .there;
                },
                // What is only marked is nobody's business.
                .primary_selection => |e| for (&l.offers) |*o| if (o.id != 0 and o.id == e.id) {
                    try OfferLine.destroy(conn, o.id);
                    o.* = .{};
                },
                .finished => {
                    l.device = 0;
                    l.conn = null;
                },
            }
            return null;
        }
        if (l.source != 0 and m.id == l.source) switch (try m.decode(Source)) {
            .send => |e| {
                const fd = @backingInt(e.fd);
                if (file.Kind.of(e.mime_type)) |k| return .{ .send = .{ .kind = k, .fd = fd } };
                sys.close(fd);
            },
            .cancelled => {
                try Source.destroy(conn, l.source);
                l.source = 0;
                return .cancelled;
            },
        };
        for (&l.offers) |*o| if (o.id != 0 and o.id == m.id) switch (try m.decode(OfferLine)) {
            .offer => |e| o.take(e.mime_type, &l.mark),
        };
        return null;
    }

    /// Asks the app for one form of what is there. Our end of the pipe.
    pub fn ask(l: *Line, kind: file.Kind) !sys.fd_t {
        return l.receive(kind.names()[l.there.has.get(kind)]);
    }
    pub fn askHint(l: *Line) !sys.fd_t {
        var small: [hint.len]u8 = undefined;
        return l.receive(if (l.there.hint == .small) std.ascii.lowerString(&small, hint) else hint);
    }
    fn receive(l: *Line, name: []const u8) !sys.fd_t {
        const conn = l.conn orelse return error.NotFound;
        var ends: [2]sys.fd_t = undefined;
        _ = try sys.check(linux.pipe2(&ends, .{ .CLOEXEC = true }));
        errdefer sys.close(ends[0]);
        // Only ours: the app's end is a pipe as it expects one.
        sys.setNonblocking(ends[0], true) catch |e| {
            sys.close(ends[1]);
            return e;
        };
        // The connection closes the app's end once it is sent, or if it can't be.
        try OfferLine.receive(conn, l.there.id, name, @fromBackingInt(ends[1]));
        return ends[0];
    }

    /// Puts something there, in these forms, in place of what is there now, or only if nothing is: an app
    /// may have copied something that we haven't heard of yet, and that is newer.
    pub fn put(l: *Line, forms: []const file.Form, how: enum { instead, if_empty }) !void {
        const conn = l.conn orelse return;
        const new = try Manager.create_data_source(conn, l.manager);
        for (forms) |f| for (f.kind.names()) |n| try Source.offer(conn, new, n);
        try Source.offer(conn, new, &l.mark);
        if (how == .if_empty) try Keeper.filling(conn, l.keeper);
        try Device.set_selection(conn, l.device, new);
        if (l.source != 0) try Source.destroy(conn, l.source);
        l.source = new;
    }
    /// The number that `Event.done` comes with once all we said is done. Null: nobody does anything (tests).
    pub fn whenDone(l: *Line) !?u32 {
        const conn = l.conn orelse return null;
        l.question = try p.wl_display.sync(conn, 1);
        return l.question;
    }
    /// Takes away what we put there.
    pub fn clear(l: *Line) !void {
        if (l.source != 0) try l.empty();
    }
    /// Takes away whatever is there.
    pub fn empty(l: *Line) !void {
        const conn = l.conn orelse return;
        try Device.set_selection(conn, l.device, 0);
        if (l.source != 0) try Source.destroy(conn, l.source);
        l.source = 0;
    }
};

test "what an app offers: the best name of each kind, and the word that it is a secret, in any letters" {
    const t = std.testing;
    var o: Offer = .{};
    for ([_][]const u8{ "STRING", "text/plain", "text/plain;charset=utf-8", "UTF8_STRING", "chromium/x-source-url" }) |n| o.take(n, "mine");
    try t.expect(o.comes(.text) and !o.comes(.png) and !o.ours and o.hint == .none);
    try t.expectEqualStrings("text/plain;charset=utf-8", file.Kind.text.names()[o.has.get(.text)]);
    o.take("mine", "mine");
    try t.expect(o.ours);
    o.take("x-kde-passwordManagerHint", "mine");
    try t.expect(o.hint == .usual);
    o.take("x-kde-passwordmanagerhint", "mine");
    try t.expect(o.hint == .small);
}
