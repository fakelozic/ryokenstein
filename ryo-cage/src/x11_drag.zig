//! Dragging between X11 apps and all others. Among themselves X11 apps do it with messages from window to window
//! (XDND, version 5), and the data goes the way of a copy, as a third selection (x11_share.zig).
//!
//! **Out**: what hangs at our mouse (haul.zig) is over an X11 window. Towards that we are the app it comes from: we say
//! what it is, where the mouse is and what shall be done with it, one place at a time, each after the answer to the last.
//!
//! **In**: an X11 app drags something. It keeps the mouse, as the button went down on it, and looks itself for the
//! window under it. Of other apps' windows it finds nothing, or an X11 window that lies behind them. So while the mouse is on
//! one of those, a window of ours lies over everything in the X11 server, to be seen by nobody (the catcher). What that one
//! is told goes on to the app that is really there.
//!
//! From one X11 window to another it all goes past us.
//!
//! Nothing here waits for an app: one that doesn't answer gets nothing more, and everything else goes on.

const std = @import("std");
const Allocator = std.mem.Allocator;
const x11 = @import("x11.zig");
const op = x11.op;
const two = x11.two;
const Bytes = x11.Bytes;
const Property = x11.Property;
const haul = @import("haul.zig");
const Haul = haul.Haul;
const Source = @import("share.zig").Source;
const Surface = @import("surface.zig").Surface;
const Server = @import("server.zig").Server;
const wm = @import("x11_wm.zig");
const Manager = wm.Manager;
const XWin = wm.XWin;
const sys = @import("zui").os.sys;

/// The newest there is. Before the third there was no word for when something happened.
const newest = 5;
const oldest = 3;
/// An app whose button went up says within so long, in milliseconds, that it let it fall.
const patience = 1000;
/// The most kinds of data of one thing that are looked at.
const most_kinds = 64;

pub const Ask = union(enum) {
    /// Whether this window takes what is dragged.
    aware: struct { window: u32, number: u32 },
    /// All kinds of what an X11 app drags: they didn't fit into the message.
    kinds: u32,
    /// The catcher lies where it was sent by now.
    lies,
};

/// Something of another app over an X11 window, or dropped there.
const Out = struct {
    /// We hold a reference.
    source: *Source,
    window: u32,
    phase: enum {
        /// We ask whether it takes anything.
        asking,
        /// It does, and the names of the kinds are being found out.
        naming,
        inside,
        dropped,
        /// It takes nothing.
        deaf,
    } = .asking,
    version: u32 = 0,
    /// What it was told last, and that it hasn't answered.
    said: ?Word = null,
    waits: bool = false,

    /// Where the mouse is, in the server's pixels, and what shall be done.
    const Word = struct { at: u32, action: u32 };
};

/// Something an X11 app drags.
const In = struct {
    /// Its window that owns the data, and the one that talks to us.
    owner: u32,
    window: u32 = 0,
    /// Letting this button go lets it fall.
    button: u32,
    phase: enum { held, let_go, dropped } = .held,
    until: u32 = 0,
    /// The catcher is there.
    caught: bool = false,
    /// It thinks that it is over the catcher.
    inside: bool = false,
    /// Counts the lists of kinds, so that a late answer is told from a new one.
    turn: u32 = 0,
    /// Known with its kinds. We hold a reference, and the haul one more.
    source: ?*Source = null,
    haul: ?Haul = null,
    /// What its app would do, and when that said so, in the server's time.
    wish: u32 = haul.copy,
    time: u32 = 0,
    /// It waits for an answer, and the last one it got.
    waits: bool = false,
    told: ?Answer = null,
    /// The app that got it has all it wanted, or came to nothing.
    done: ?bool = null,

    const Answer = struct { takes: bool, does: u32 };
};

pub const Drag = struct {
    out: ?Out = null,
    in: ?In = null,
    /// Lies over everything in the X11 server while something from there is over other apps.
    catcher: u32 = 0,
    turns: u32 = 0,

    pub fn begin(g: *Drag, m: *Manager) void {
        const c = &m.conn;
        g.catcher = c.newId();
        // It only takes the mouse, asks nobody, and its messages come to us.
        c.request(op.create_window, 0, &.{ g.catcher, c.root, 0, two(0x7fff, 0x7fff), two(0, 2), 0, 1 << 9 | 1 << 11, 1, 0 });
        c.setProperty(g.catcher, m.a(.XdndAware), x11.atom.atom, &.{newest});
    }

    pub fn deinit(g: *Drag, m: *Manager) void {
        // The X11 server is gone. Who gave something hears that it came to nothing.
        if (g.out) |o| if (o.phase == .dropped) g.settled(m, false) else {
            o.source.unref();
            g.out = null;
        };
        g.endIn(m);
    }

    /// The end of a turn: both sides hear what changed.
    pub fn settle(g: *Drag, m: *Manager) void {
        g.follow(m) catch return m.outOfMemory();
        g.steer(m);
    }

    pub fn due(g: *const Drag, now: u32) ?u32 {
        const in = g.in orelse return null;
        return if (in.phase == .let_go) left(in.until, now) else null;
    }

    fn left(until: u32, now: u32) u32 {
        const n = until -% now;
        return if (n > 1 << 31) 0 else n;
    }

    fn atomOf(m: *const Manager, does: u32) u32 {
        return switch (does) {
            haul.copy => m.a(.XdndActionCopy),
            haul.move => m.a(.XdndActionMove),
            haul.ask => m.a(.XdndActionAsk),
            else => 0,
        };
    }
    /// What it doesn't know, such as a link, is a copy.
    fn actionOf(m: *const Manager, atom: u32) u32 {
        return if (atom == 0) 0 else if (atom == m.a(.XdndActionMove)) haul.move else if (atom == m.a(.XdndActionAsk)) haul.ask else haul.copy;
    }

    // ── to an X11 window ─────────────────────────────────────────────────────────────────────

    fn say(g: *const Drag, m: *Manager, name: wm.Name, data: [4]u32) void {
        const to = g.out.?.window;
        m.conn.message(to, 0, to, m.a(name), .{ m.share.window, data[0], data[1], data[2], data[3] });
    }

    /// The X11 window that our mouse is over with something in the hand.
    fn target(v: *Server) ?struct { *Haul, *XWin } {
        const h = if (v.focus.haul) |*h| h else return null;
        if (h.source == null) return null;
        const s = h.over orelse return null;
        if (s.client.who != .x11) return null;
        const w = s.topWindow() orelse return null;
        return .{ h, w.xwin orelse return null };
    }

    fn follow(g: *Drag, m: *Manager) Allocator.Error!void {
        const now = target(m.server);
        if (g.out) |*o| if (o.phase != .dropped and (now == null or now.?[1].id != o.window or now.?[0].source.? != o.source)) g.leave(m);
        const h, const x = now orelse {
            // Nobody has to find it any more.
            if (g.out == null and m.server.focus.haul == null) m.share.disown(m, .dragged);
            return;
        };
        if (g.out) |*o| {
            if (o.phase == .dropped) g.settled(m, false);
        }
        if (g.out == null) {
            const s = h.source.?;
            s.refs += 1;
            g.out = .{ .source = s, .window = x.id };
            m.conn.askProperty(x.id, m.a(.XdndAware), 1, false, .{ .drag = .{ .aware = .{ .window = x.id, .number = x.number } } });
        }
        const o = &g.out.?;
        if (o.phase == .naming) if (m.share.namesKnown(.dragged)) {
            var list: [most_kinds]u32 = undefined;
            const n = m.share.names(m, .dragged, &list).len;
            if (n == 0) {
                o.phase = .deaf;
                return;
            }
            for (list[n..@max(n, 3)]) |*one| one.* = 0;
            if (n > 3) m.conn.setProperty(m.share.window, m.a(.XdndTypeList), x11.atom.atom, list[0..n]);
            o.phase = .inside;
            g.say(m, .XdndEnter, .{ o.version << 24 | @intFromBool(n > 3), list[0], list[1], list[2] });
        };
        if (o.phase == .inside and !o.waits) g.tell(m, h, x);
    }

    /// Where it is now, and what shall be done with it.
    fn tell(g: *Drag, m: *Manager, h: *const Haul, x: *const XWin) void {
        const o = &g.out.?;
        const can = o.source.deal.?.can & (haul.copy | haul.move);
        const action = atomOf(m, if (h.keys & can != 0) h.keys else can & (~can +% 1));
        const per = h.over.?.client.per();
        var at = x.at;
        for (&at, h.spot) |*n, spot| n.* +|= std.math.lossyCast(i32, @floor(spot * per));
        const word: Out.Word = .{ .at = two(at[1], at[0]), .action = action };
        if (std.meta.eql(o.said, word)) return;
        o.said = word;
        o.waits = true;
        g.say(m, .XdndPosition, .{ 0, word.at, m.server.time, action });
    }

    fn leave(g: *Drag, m: *Manager) void {
        if (g.out.?.phase == .inside) g.say(m, .XdndLeave, .{ 0, 0, 0, 0 });
        g.out.?.source.unref();
        g.out = null;
    }

    /// The button went up over it. False: it hears of nothing.
    pub fn drop(g: *Drag, m: *Manager) bool {
        const o = if (g.out) |*o| o else return false;
        const h, const x = target(m.server) orelse return false;
        if (o.phase != .inside or o.window != x.id or o.source != h.source.?) return false;
        // It may not have been told the very last place.
        g.tell(m, h, x);
        o.phase = .dropped;
        g.say(m, .XdndDrop, .{ 0, m.server.time, 0, 0 });
        return true;
    }

    /// It has all it wanted, or it came to nothing.
    fn settled(g: *Drag, m: *Manager, good: bool) void {
        const s = g.out.?.source;
        g.out = null;
        s.deal.?.phase = .over;
        if (good) s.tellFinished() else s.cancel();
        s.unref();
        if (m.server.focus.haul == null) m.share.disown(m, .dragged);
    }

    /// Whether this window may have what is dragged: only the app it is shown to.
    pub fn mayAsk(g: *const Drag, m: *const Manager, window: u32) bool {
        const o = g.out orelse return false;
        return (o.phase == .inside or o.phase == .dropped) and m.conn.sameApp(window, o.window);
    }

    /// A window ended.
    pub fn gone(g: *Drag, m: *Manager, window: u32) void {
        const o = g.out orelse return;
        if (o.window != window) return;
        if (o.phase == .dropped) return g.settled(m, false);
        o.source.unref();
        g.out = null;
    }

    // ── from an X11 app ──────────────────────────────────────────────────────────────────────

    /// An X11 app has something that may be dragged. 0: none has.
    pub fn began(g: *Drag, m: *Manager, owner: u32) void {
        g.endIn(m);
        if (owner == 0) return;
        // Only with the button down on it: then it has the mouse.
        const f = &m.server.focus;
        const s = f.under orelse return;
        if (f.button_count == 0 or s.client.who != .x11 or f.click.client != s.client) return;
        const x = (s.topWindow() orelse return).xwin orelse return;
        if (!m.conn.sameApp(x.id, owner)) return;
        g.in = .{ .owner = owner, .button = f.click.code };
    }

    /// Our part of it each turn: the catcher comes and goes, and the app under the mouse hears of it.
    fn steer(g: *Drag, m: *Manager) void {
        const v = m.server;
        const in = if (g.in) |*in| in else return;
        switch (in.phase) {
            .dropped => {
                // It may forget what it gave only when that has arrived.
                if (in.done != null and !m.share.fetches(.dragged)) g.endIn(m);
                return;
            },
            .let_go => if (!in.caught or left(in.until, v.time) == 0) return g.endIn(m),
            .held => {
                if (v.lock.on or v.still.holds()) return g.endIn(m);
                const at = v.pointerUnits();
                const on_x11 = if (v.pick(at[0], at[1])) |hit| hit.surface.client.who == .x11 else false;
                g.cover(m, !on_x11);
                if (in.haul) |*h| if (in.inside) h.aim(v, v.time);
            },
        }
        if (in.inside) g.answer(m);
    }

    fn cover(g: *Drag, m: *Manager, on: bool) void {
        const in = &g.in.?;
        if (in.caught == on) return;
        in.caught = on;
        const c = &m.conn;
        if (!on) return c.request(op.unmap_window, 0, &.{g.catcher});
        c.request(op.configure_window, 0, &.{ g.catcher, 64, 0 });
        c.request(op.map_window, 0, &.{g.catcher});
        // The mouse goes another way to the server, so its last step may have come first.
        c.request(op.get_input_focus, 0, &.{});
        c.expect(.{ .drag = .lies });
    }

    /// What became of it under the mouse, when it asked or when that changed.
    fn answer(g: *Drag, m: *Manager) void {
        const in = &g.in.?;
        const is: In.Answer = if (in.source) |s| of: {
            const d = &s.deal.?;
            break :of .{ .takes = d.takes and d.does != 0, .does = d.does };
        } else .{ .takes = false, .does = 0 };
        if (!in.waits and std.meta.eql(in.told, is)) return;
        in.waits = false;
        in.told = is;
        // It is to say every step.
        m.conn.message(in.window, 0, in.window, m.a(.XdndStatus), .{ g.catcher, @as(u32, @intFromBool(is.takes)) | 2, 0, 0, if (is.takes) atomOf(m, is.does) else 0 });
    }

    /// The button it is dragged with went up. Its app says what that means.
    pub fn letGo(g: *Drag, v: *Server, code: u32) void {
        const in = if (g.in) |*in| in else return;
        if (in.phase != .held or in.button != code) return;
        in.phase = .let_go;
        in.until = v.time +% patience;
    }

    /// A surface is about to end.
    pub fn forget(g: *Drag, v: *Server, s: *const Surface) void {
        if (g.in) |*in| if (in.haul) |*h| h.forget(v, s);
    }

    /// It is in nobody's hand any more, whatever its app thinks.
    pub fn endIn(g: *Drag, m: *Manager) void {
        const in = if (g.in) |*in| in else return;
        if (in.caught) g.cover(m, false);
        if (in.phase == .dropped) g.finished(m, in.done orelse false);
        if (in.haul) |*h| {
            h.leave(m.server);
            h.source.?.unref();
        }
        if (in.source) |s| {
            s.deal.?.phase = .over;
            s.from = .nobody;
            s.unref();
        }
        g.in = null;
    }

    fn finished(g: *Drag, m: *Manager, good: bool) void {
        const in = &g.in.?;
        const does = if (in.source) |s| s.deal.?.does else 0;
        // It was moved: the app it comes from removes its own when it is asked to, and that comes first. The answer
        // goes to a window that looks at none.
        if (good and does == haul.move) m.conn.request(op.convert_selection, 0, &.{ m.share.window, m.a(.XdndSelection), m.a(.DELETE), m.a(._RYO_CAGE_COPIED), in.time });
        m.conn.message(in.window, 0, in.window, m.a(.XdndFinished), .{ g.catcher, @intFromBool(good), if (good) atomOf(m, does) else 0, 0, 0 });
    }

    /// All its kinds are known.
    pub fn known(g: *Drag, m: *Manager, kinds: anytype) Allocator.Error!void {
        const in = if (g.in) |*in| in else return;
        if (in.source != null or kinds.len == 0) return;
        const from = m.client orelse return;
        const s: *Source = try .create(m.server.gpa, .{ .other = .{ .data = m, .ask = &ask, .cancel = &cancelled, .finished = &taken } }, .copied);
        errdefer s.unref();
        for (kinds) |k| try s.add(k.name);
        s.deal = .{ .can = in.wish | haul.copy };
        s.refs += 1;
        in.source = s;
        in.haul = .{ .source = s, .from = from, .icon = null, .button = in.button, .theirs = true, .keys = in.wish };
    }

    fn ask(data: *anyopaque, kind: []const u8, fd: sys.fd_t) void {
        const m: *Manager = @ptrCast(@alignCast(data));
        m.share.fetchDragged(m, kind, fd, if (m.drag.in) |in| in.time else 0);
    }
    fn cancelled(data: *anyopaque) void {
        over(@ptrCast(@alignCast(data)), false);
    }
    fn taken(data: *anyopaque) void {
        over(@ptrCast(@alignCast(data)), true);
    }
    fn over(m: *Manager, good: bool) void {
        const in = if (m.drag.in) |*in| in else return;
        if (in.phase != .dropped) return;
        in.done = good;
        m.server.changed();
    }

    // ── what the X11 server says ─────────────────────────────────────────────────────────────

    pub fn answered(g: *Drag, m: *Manager, what: Ask, b: ?Bytes) Allocator.Error!void {
        const q: Property = if (b) |it| .of(it) else .{};
        switch (what) {
            .aware => |w| {
                const o = if (g.out) |*o| o else return;
                if (o.phase != .asking or o.window != w.window) return;
                const x = m.windows.get(w.window) orelse return;
                if (x.number != w.number) return;
                o.version = @min(newest, q.word(0) orelse 0);
                o.phase = .deaf;
                if (o.version < oldest or o.source.deal.?.can & (haul.copy | haul.move) == 0) return;
                try m.share.own(m, .dragged, o.source);
                o.phase = .naming;
            },
            .kinds => |turn| {
                const in = if (g.in) |*in| in else return;
                if (in.turn != turn) return;
                var list: [most_kinds]u32 = undefined;
                const n = @min(q.count(), list.len);
                for (list[0..n], 0..) |*to, i| to.* = q.word(i).?;
                try m.share.learn(m, .dragged, list[0..n]);
            },
            .lies => if (g.in) |in| if (in.caught and in.phase == .held) m.server.focus.sayAgain(m.server.time),
        }
    }

    /// A message from an app. True: it was about this.
    pub fn heard(g: *Drag, m: *Manager, b: Bytes) Allocator.Error!bool {
        const window = b.word(4);
        const about = b.word(8);
        const from = b.word(12);
        if (window == m.share.window) {
            const o = if (g.out) |*o| o else return true;
            if (o.window != from) return true;
            if (about == m.a(.XdndStatus)) g.status(m, b.word(16) & 1 != 0, actionOf(m, b.word(28))) else if (about == m.a(.XdndFinished)) {
                if (o.phase != .dropped) return true;
                // Before the fifth there was no word for a failure, nor for what was done.
                const d = &o.source.deal.?;
                const did = if (o.version < 5) d.does else actionOf(m, b.word(20)) & d.can;
                if (did != 0 and did != d.does) {
                    d.does = did;
                    o.source.tellAction(did);
                }
                g.settled(m, o.version < 5 or b.word(16) & 1 != 0);
            }
            return true;
        }
        if (window != g.catcher) return false;
        const in = if (g.in) |*in| in else {
            // It is over, and it didn't hear of that. It must not wait.
            if (about == m.a(.XdndPosition)) m.conn.message(from, 0, from, m.a(.XdndStatus), .{ g.catcher, 0, 0, 0, 0 });
            if (about == m.a(.XdndDrop)) m.conn.message(from, 0, from, m.a(.XdndFinished), .{ g.catcher, 0, 0, 0, 0 });
            return true;
        };
        if (!m.conn.sameApp(from, in.owner) or in.phase == .dropped) return true;
        if (about == m.a(.XdndEnter)) {
            in.window = from;
            in.inside = true;
            in.told = null;
            if (in.source != null) return true;
            g.turns +%= 1;
            in.turn = g.turns;
            if (b.word(16) & 1 != 0) {
                m.conn.askProperty(from, m.a(.XdndTypeList), most_kinds, false, .{ .drag = .{ .kinds = in.turn } });
            } else try m.share.learn(m, .dragged, &.{ b.word(20), b.word(24), b.word(28) });
        } else if (!in.inside or from != in.window) {
            // Nothing it says counts before it came.
        } else if (about == m.a(.XdndPosition)) {
            in.waits = true;
            in.time = b.word(24);
            const wish = actionOf(m, b.word(28));
            in.wish = if (wish == 0) haul.copy else wish;
            if (in.haul) |*h| h.wish(m.server, if (in.wish == haul.ask) haul.ask | haul.copy | haul.move else in.wish | haul.copy, in.wish);
        } else if (about == m.a(.XdndLeave)) {
            in.inside = false;
            if (in.haul) |*h| h.leave(m.server);
            if (in.phase == .let_go) g.endIn(m);
        } else if (about == m.a(.XdndDrop)) {
            if (b.word(20) != 0) in.time = b.word(20);
            const given = if (in.haul) |*h| h.give(m.server) else false;
            in.phase = .dropped;
            if (!given) {
                g.endIn(m);
                return true;
            }
            in.haul = null;
            in.source.?.unref();
            g.cover(m, false);
        }
        return true;
    }

    fn status(g: *Drag, m: *Manager, takes: bool, does: u32) void {
        const o = &g.out.?;
        if (o.phase != .inside) return;
        o.waits = false;
        const s = o.source;
        // Which of the kinds it will take it doesn't say.
        if (takes != s.deal.?.takes) haul.accept(m.server, s, if (takes and s.kinds.items.len > 0) s.kinds.items[0] else null);
        const can = if (!takes) 0 else if (does == 0) haul.copy else does;
        haul.actions(m.server, s, can, can);
    }
};
