//! Dragging things from one app to another (`wl_data_device.start_drag`). The app they come from starts it while a
//! button is down on it, and says what kinds of data there are, as for a copy (share.zig). From then on the mouse is
//! ours: the app under it is shown an offer, says which kind it would take and what it would do with it, and hears when
//! the button goes up. Then it asks for the data and says when it is done.
//!
//! What is done with it is agreed between the two: copy, move, or ask. Ctrl asks for a copy, Shift for a move. The
//! pointer shows it, and shows when nobody there would take it. Escape calls it off.
//!
//! Between X11 apps and all others it goes the same way: x11_drag.zig is the app towards us, and the other way round.

const std = @import("std");
const zui = @import("zui");
const p = zui.wl.protocol;
const Client = @import("client.zig").Client;
const Server = @import("server.zig").Server;
const Surface = @import("surface.zig").Surface;
const Source = @import("share.zig").Source;
const paint = @import("paint.zig");
const cursor = @import("pointer");
const shortcuts = @import("shortcuts.zig");
const D = p.wl_data_device;
const O = p.wl_data_offer;

/// What can be done with it, as the protocol numbers it.
pub const copy = 1;
pub const move = 2;
pub const ask = 4;
const all = copy | move | ask;

/// What was agreed about something that is dragged. It lives with its source, longer than the hand holds it: the app
/// that got it still has to fetch it.
pub const Deal = struct {
    phase: enum { held, dropped, over } = .held,
    /// What its app allows. 1 and 2: it has no say in this, so it is a copy.
    can: u32 = copy,
    /// The app it is over now, or was given to, and its offers: one for each of its data devices.
    to: ?*Client = null,
    offers: [most]u32 = @splat(0),
    count: usize = 0,
    /// It would take one of the kinds.
    takes: bool = false,
    /// What that app would do, and which of it first.
    wants: u32 = 0,
    first: u32 = 0,
    /// What will be done. 0: nothing.
    does: u32 = 0,
    /// What the keys asked for as it was dropped: it still counts while the app there says again what it can do, as GTK
    /// does at every step. 0: they asked for nothing, or for a question, whose answer is that app's.
    keys: u32 = 0,

    const most = 4;

    /// Whether this offer is one of those that count now.
    pub fn has(d: *const Deal, c: *const Client, id: u32) bool {
        return d.to == c and std.mem.findScalar(u32, d.offers[0..d.count], id) != null;
    }

    fn tellOffers(d: *const Deal, does: u32) void {
        const c = d.to orelse return;
        for (d.offers[0..d.count]) |id| c.conn.send(O, id, .{ .action = .{ .dnd_action = does } });
    }

    fn nobody(d: *Deal) void {
        d.to = null;
        d.count = 0;
        d.takes = false;
        d.wants = 0;
        d.first = 0;
    }

    /// Of what both can do, what the keys ask for, or else what that app likes best, or else the gentlest.
    fn agree(d: *const Deal, keys: u32) u32 {
        const both = d.can & d.wants;
        if (both & keys != 0) return keys;
        if (both & d.first != 0) return d.first;
        return both & (~both +% 1);
    }
};

/// Something in the hand.
pub const Haul = struct {
    /// Null: only its own app knows what it is, and only that app hears of it.
    source: ?*Source,
    /// Where it comes from.
    from: *Client,
    /// Its picture, hanging at the mouse, and where from there.
    icon: ?*Surface,
    at: [2]i32 = .{ 0, 0 },
    /// Letting this button go lets it fall.
    button: u32,
    /// The surface under it whose app was told, and where on it.
    over: ?*Surface = null,
    spot: [2]f64 = .{ 0, 0 },
    /// What the keys ask for.
    keys: u32 = 0,
    /// An X11 app drags it. That one keeps the mouse, draws the pointer, and says when it falls.
    theirs: bool = false,

    pub fn begin(v: *Server, from: *Client, source: ?*Source, icon: ?*Surface, code: u32) void {
        const f = &v.focus;
        if (source) |s| {
            s.refs += 1;
            const can = if (s.actions) |a| a else copy;
            s.deal = .{ .can = can };
        }
        f.haul = .{ .source = source, .from = from, .icon = icon, .button = code };
        // Its app has no mouse from here on, and hears of no button.
        f.takeMouse(v);
        f.haul.?.press(v, f.heldMods());
        f.haul.?.aim(v, v.time);
        f.haul.?.point(v);
        v.changed();
    }

    fn deal(h: *Haul) ?*Deal {
        return if (h.source) |s| if (s.deal) |*d| d else null else null;
    }

    /// The mouse went somewhere, or something else came under it.
    pub fn aim(h: *Haul, v: *Server, time: u32) void {
        const at = v.pointerUnits();
        const hit = v.pick(at[0], at[1]);
        const to = if (hit) |x| if (if (h.theirs) x.surface.client.who != .x11 else h.source != null or x.surface.client == h.from) x.surface else null else null;
        if (to != h.over) {
            h.leave(v);
            if (to) |s| h.enter(v, s, .{ hit.?.x, hit.?.y });
            return h.point(v);
        }
        const s = to orelse return;
        const spot = [2]f64{ hit.?.x, hit.?.y };
        if (std.meta.eql(spot, h.spot)) return;
        h.spot = spot;
        const per = s.client.per();
        for (s.client.data_devices.items) |id| s.client.conn.send(D, id, .{ .motion = .{ .time = time, .x = .fromFloat(spot[0] * per), .y = .fromFloat(spot[1] * per) } });
    }

    fn enter(h: *Haul, v: *Server, s: *Surface, spot: [2]f64) void {
        const c = s.client;
        const conn = &c.conn;
        h.over = s;
        h.spot = spot;
        const serial = v.nextSerial();
        if (h.deal()) |d| {
            d.nobody();
            d.to = c;
        }
        for (c.data_devices.items) |id| {
            var offer: u32 = 0;
            if (h.source) |source| {
                const d = h.deal().?;
                if (d.count == Deal.most) break;
                const version = (conn.get(id) orelse continue).version;
                offer = conn.create(&O.interface, version, .{ .source = source }) orelse continue;
                source.refs += 1;
                d.offers[d.count] = offer;
                d.count += 1;
                // An older app has no words for what it does: it copies.
                if (version < 3) d.wants |= copy;
                conn.send(D, id, .{ .data_offer = .{ .id = offer } });
                for (source.kinds.items) |name| conn.send(O, offer, .{ .offer = .{ .mime_type = name } });
                if (version >= 3) conn.send(O, offer, .{ .source_actions = .{ .source_actions = d.can } });
            }
            const per = c.per();
            conn.send(D, id, .{ .enter = .{ .serial = serial, .surface = s.id, .x = .fromFloat(spot[0] * per), .y = .fromFloat(spot[1] * per), .id = offer } });
        }
        h.settle(v);
    }

    pub fn leave(h: *Haul, v: *Server) void {
        const s = h.over orelse return;
        h.over = null;
        for (s.client.data_devices.items) |id| s.client.conn.send(D, id, .{ .leave = .{} });
        const d = h.deal() orelse return;
        d.nobody();
        h.source.?.tellTarget(null);
        h.settle(v);
    }

    /// One of them changed its mind, or the keys did.
    fn settle(h: *Haul, v: *Server) void {
        const d = h.deal() orelse return;
        const does = d.agree(h.keys);
        if (does != d.does) {
            d.does = does;
            h.source.?.tellAction(does);
            d.tellOffers(does);
        }
        h.point(v);
    }

    /// What an app that keeps the mouse allows now, and what of it it would rather do.
    pub fn wish(h: *Haul, v: *Server, can: u32, keys: u32) void {
        const d = h.deal() orelse return;
        if (d.can != can) {
            d.can = can;
            if (d.to) |c| for (d.offers[0..d.count]) |id| c.conn.send(O, id, .{ .source_actions = .{ .source_actions = can } });
        }
        h.keys = keys;
        h.settle(v);
    }

    /// Ctrl and Shift.
    pub fn press(h: *Haul, v: *Server, keys: shortcuts.Mods) void {
        const now: u32 = if (keys.ctrl and !keys.shift) copy else if (keys.shift and !keys.ctrl) move else 0;
        if (now == h.keys) return;
        h.keys = now;
        h.settle(v);
    }

    /// What the pointer says.
    fn point(h: *Haul, v: *Server) void {
        if (h.theirs) return;
        const kind: cursor.Kind = if (h.deal()) |d| (if (!d.takes) .no_drop else switch (d.does) {
            0 => .no_drop,
            move => .fist,
            ask => .help,
            else => .copy,
        }) else if (h.over == null) .no_drop else .fist;
        v.focus.setCursor(v, .{ .kind = kind });
    }

    /// The button went up: whoever is there gets it, if it wants it.
    pub fn drop(v: *Server) void {
        var h = v.focus.haul orelse return;
        if (!h.give(v)) return end(v);
        h.put(v);
    }

    /// It falls where it is. False: nobody there wants it.
    pub fn give(h: *Haul, v: *Server) bool {
        const s = h.over orelse return false;
        if (h.deal()) |d| if (!d.takes or d.does == 0) return false;
        if (s.client.who == .x11 and h.source != null) {
            const m = v.x11 orelse return false;
            if (!m.drag.drop(m)) return false;
        } else for (s.client.data_devices.items) |id| s.client.conn.send(D, id, .{ .drop = .{} });
        if (h.deal()) |d| {
            d.phase = .dropped;
            d.keys = if (h.keys == ask) 0 else h.keys;
            h.source.?.tellDropped();
        }
        return true;
    }

    /// The one that this hangs in.
    fn of(v: *Server, s: *const Source) ?*Haul {
        if (v.focus.haul) |*h| if (h.source == s) return h;
        if (v.x11) |m| if (m.drag.in) |*in| if (in.haul) |*h| if (h.source == s) return h;
        return null;
    }

    /// Nobody gets it.
    pub fn end(v: *Server) void {
        if (v.x11) |m| m.drag.endIn(m);
        const h = &(v.focus.haul orelse return);
        h.leave(v);
        if (h.source) |s| {
            if (s.deal) |*d| d.phase = .over;
            s.cancel();
        }
        h.put(v);
    }

    /// The hand is empty again.
    fn put(h: *Haul, v: *Server) void {
        const source = h.source;
        v.focus.haul = null;
        v.focus.setCursor(v, .{ .kind = .arrow });
        v.changed();
        if (source) |s| s.unref();
    }

    /// A surface is about to end.
    pub fn forget(h: *Haul, v: *Server, s: *const Surface) void {
        if (h.icon == s) h.icon = null;
        if (h.over != s) return;
        h.over = null;
        const d = h.deal() orelse return h.point(v);
        d.nobody();
        h.source.?.tellTarget(null);
        h.settle(v);
    }

    pub fn collect(h: *const Haul, v: *Server, list: *paint.List) !void {
        const s = h.icon orelse return;
        const at = v.pointerUnits();
        const x: i32 = @intFromFloat(@round(std.math.clamp(at[0], -1e6, 1e6)));
        const y: i32 = @intFromFloat(@round(std.math.clamp(at[1], -1e6, 1e6)));
        try s.collect(list, x +| h.at[0], y +| h.at[1]);
    }
};

// ── what the two apps say ────────────────────────────────────────────────────────────────────

/// An app's word about something it is offered: which kind it would take. Null: none.
pub fn accept(v: *Server, s: *Source, kind: ?[]const u8) void {
    const d = &s.deal.?;
    if (d.phase != .held) return;
    const taken = if (kind) |k| if (s.has(k)) k else null else null;
    s.tellTarget(taken);
    if (d.takes == (taken != null)) return;
    d.takes = taken != null;
    if (Haul.of(v, s)) |h| h.point(v);
}

/// Whether these are things that can be done, and `first` at most one of them.
pub fn good(wants: u32, first: u32) bool {
    return (wants | first) & ~@as(u32, all) == 0 and @popCount(first) <= 1;
}
/// What it can do with it, and what it would rather do.
pub fn actions(v: *Server, s: *Source, wants: u32, first: u32) void {
    const d = &s.deal.?;
    if (d.phase == .over) return;
    d.wants = wants;
    d.first = first;
    if (Haul.of(v, s)) |h| return h.settle(v);
    // It is dropped: this is the answer to a question, or the same said once more.
    const does = d.agree(d.keys);
    if (does != d.does) {
        d.does = does;
        s.tellAction(does);
        d.tellOffers(does);
    }
}

/// It has all it wanted. False: it has no right to say so.
pub fn finish(s: *Source) bool {
    const d = &s.deal.?;
    if (d.phase != .dropped or !d.takes or d.does == 0 or d.does == ask) return false;
    d.phase = .over;
    s.tellFinished();
    return true;
}

/// An offer ends. If the drop was never finished, its app hears that it came to nothing.
pub fn letGo(c: *Client, s: *Source, id: u32) void {
    const d = if (s.deal) |*x| x else return;
    const i = if (d.to == c) std.mem.findScalar(u32, d.offers[0..d.count], id) orelse return else return;
    d.count -= 1;
    d.offers[i] = d.offers[d.count];
    if (d.count > 0 or d.phase != .dropped) return;
    d.phase = .over;
    // Before version 3 there is no word for being done.
    if (s.speaks(3) or s.from == .other) s.cancel();
}
