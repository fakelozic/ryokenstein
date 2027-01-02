//! Who gets the mouse and the keys (`wl_seat`).
//!
//! The mouse belongs to the surface under it; while a button is down it stays with the surface it
//! was pressed on. The keys belong to the window in use, or to its open menu. A click brings a
//! window to the front. A click beside an open menu closes it, and does nothing else.
//!
//! A game may hold the mouse still or inside its window (hold.zig). How far the hand moved is told
//! beside that, to those who ask (`zwp_relative_pointer_v1`).
//!
//! No clock and no devices in here: `real.zig` hands in what happened, the tests too.

const std = @import("std");
const zui = @import("zui");
const wl = zui.wl;
const p = wl.protocol;
const more = @import("more");
const Allocator = std.mem.Allocator;
const Client = @import("client.zig").Client;
const Server = @import("server.zig").Server;
const server_mod = @import("server.zig");
const Surface = @import("surface.zig").Surface;
const Window = @import("window.zig").Window;
const Want = @import("window.zig").Want;
const Keyboard = @import("keyboard.zig").Keyboard;
const Mods = @import("keyboard.zig").Mods;
const keyboard_mod = @import("keyboard.zig");
const cursor_mod = @import("pointer");
const Hold = @import("hold.zig").Hold;
const Row = @import("row.zig").Row;
const arrange = @import("arrange.zig");
const Edges = arrange.Edges;
const Rect = @import("region.zig").Rect;
const shortcuts = @import("shortcuts.zig");
const Ours = server_mod.Ours;
const trim = @import("trim.zig");
const Haul = @import("haul.zig").Haul;
const grow_mod = @import("grow.zig");

/// A surface under the mouse, and where on it, in its units.
pub const Hit = struct { surface: *Surface, x: f64, y: f64 };

pub const Scroll = struct {
    source: enum { wheel, finger, continuous },
    /// Sideways, down.
    axes: [2]?Axis = .{ null, null },

    pub const Axis = struct {
        /// In units. 0 from a finger: it was lifted.
        value: f64,
        /// 120 for each notch of a wheel, or 0.
        v120: i32 = 0,
        inverted: bool = false,
    };
};

pub const Cursor = union(enum) {
    kind: cursor_mod.Kind,
    hidden,
    /// An app's own picture, and which point of it clicks.
    surface: struct { surface: *Surface, tip: [2]i32 },
};

const Button = struct {
    code: u32,
    /// The app under the mouse heard of the press, so it must hear of the release.
    sent: bool,
};

const Key = struct {
    code: u32,
    /// It was for us: no app hears of it.
    ours: bool,
};

/// A window on its way: moved, or pulled at some sides.
const Drag = struct {
    window: *Window,
    /// Where the mouse was, and the window, when it began.
    from: [2]f64,
    start: Rect,
    want: Want,
    /// Where it returns to when it is let go at an edge.
    back: ?Rect,
    how: union(enum) {
        /// Where the mouse holds it, from its corner, and what letting go means now.
        move: struct { grip: [2]f64, drop: ?arrange.Drop = null },
        /// `split`: the line between two halves.
        pull: struct { sides: Edges, split: bool },
    },
};

/// The windows to choose from while Alt is held, the one used last first.
const Walk = struct {
    windows: [most]*Window = undefined,
    count: usize = 0,
    at: usize = 0,
    /// Which key holds it open.
    meta: bool,
    /// No key does: all windows are shown until one is taken.
    stays: bool = false,
    /// Nothing is shown before then: a quick change of windows needs no picture.
    show_at: u32,
    shown: bool = false,
    /// Where the mouse was when a key moved on. It chooses once a hand moves it from there.
    rest: [2]f64 = .{ 0, 0 },
    /// A button went down here on the one that is now. Let go at the same place it is taken, moved on it comes along.
    hand: ?[2]f64 = null,

    const most = 64;

    /// The one that would be taken now. A workspace may have none.
    pub fn now(w: *const Walk) ?*Window {
        return if (w.at < w.count) w.windows[w.at] else null;
    }
    /// A hand that only lies on the mouse moves it less than this.
    const still = 3;

    fn find(w: *const Walk, one: *const Window) ?usize {
        return std.mem.findScalar(*const Window, w.windows[0..w.count], one);
    }
    /// Which of them is at this place, in units.
    fn under(w: *const Walk, v: *const Server, at: [2]f64) ?usize {
        if (w.stays) return w.find(v.scene.spread.pick(at[0], at[1]) orelse return null);
        const i = v.scene.cards.pick(at[0], at[1]) orelse return null;
        return if (i < w.count) i else null;
    }
    fn onShut(w: *const Walk, v: *Server, at: [2]f64) bool {
        return w.stays and v.scene.spread.onShut(w.now() orelse return false, at[0], at[1]);
    }
};

pub const most_shown = Walk.most;

/// The keys for pasting that a window is to get.
const Pasting = struct {
    window: *Window,
    shift: bool,
    /// Too late after this.
    until: u32,
    /// What its app was asked, to know that it saw the keyboard arrive.
    asked: ?u32 = null,
    /// When the keys are pressed.
    at: ?u32 = null,
};

/// A length on a surface, as its app counts.
fn own(s: *const Surface, units: f64) wl.Fixed {
    return .fromFloat(units * s.client.per());
}

/// So far a window must be pulled before it leaves the edge it snapped to, in units.
const loose = 4;
/// A second click so near makes it a double one.
const double_near = 5;
/// The windows to choose from are shown after so many milliseconds.
const walk_after = 90;
/// The Windows key alone, held no longer than this, in milliseconds, opens the launcher.
const tap_within = 500;
/// The keyboard is back so soon after a choice in the panel, in milliseconds, or nothing is pasted.
const paste_within = 1000;
/// Its app has looked at the keyboard it got. So many milliseconds later it is ready for shortcuts:
/// Qt first makes its window the one in use, and until then a shortcut does nothing.
const paste_rest = 25;
/// Between two letters of a word it takes no longer, in milliseconds.
const pause = 600;
const super_left = 0xffeb;
const super_right = 0xffec;
const shift_left = 0xffe1;
const shift_right = 0xffe2;
const left_button = 0x110;
const right_button = 0x111;

pub const Focus = struct {
    keyboard: Keyboard,

    /// The surface with the mouse.
    under: ?*Surface = null,
    /// Where on it the app thinks the mouse is.
    spot: [2]f64 = .{ 0, 0 },
    enter_serial: u32 = 0,
    buttons: [max_down]Button = undefined,
    button_count: usize = 0,
    /// Parts of wheel notches, for apps that only know whole ones.
    notches: [2]i32 = .{ 0, 0 },
    /// The part of ours under the mouse.
    ours: ?Ours = null,
    /// The button of a title bar that is held down.
    pressing: ?struct { window: *Window, button: trim.Button } = null,
    /// The last click on a title bar.
    clicked: ?struct { window: *Window, at: u32, spot: [2]f64 } = null,
    /// The hold in force.
    holding: ?*Hold = null,
    /// The app heard of something that ends with a `frame`.
    frame_due: bool = false,
    cursor: Cursor = .{ .kind = .arrow },
    /// Counts the changes of the cursor's picture.
    cursor_version: u64 = 0,
    /// Which of its pictures it is, for a cursor that turns, and when the next one is due.
    cursor_step: u32 = 0,
    cursor_next: u32 = 0,

    /// The surface with the keys.
    keys_on: ?*Surface = null,
    down: [max_down]Key = undefined,
    down_count: usize = 0,
    mods: Mods = .{},
    /// The Windows key went down then, and nothing else happened since.
    tap: ?u32 = null,

    /// Open menus that asked to be alone, the newest last.
    menus: std.ArrayList(*Window) = .empty,
    drag: ?Drag = null,
    /// Something an app gives to another one, in the hand.
    haul: ?Haul = null,
    walking: ?Walk = null,
    /// The keys follow the mouse from window to window, a little later. Null: only a click counts.
    follow_after: ?u32 = 240,
    /// Sooner when the mouse rests that long: then it isn't only on its way across.
    follow_rest: u32 = 80,
    /// A second click within so many milliseconds is a double one.
    double_after: u32 = 400,
    /// A key that is held repeats so many times a second, after so many milliseconds.
    repeat: struct { rate: i32 = 35, delay: i32 = 250 } = .{},
    /// A window dragged to the edge of the screen fills a part of it.
    snaps: bool = true,
    /// The keys that are ours.
    own: shortcuts.Own = .{},
    /// All windows side by side are those of all workspaces.
    shows_all: bool = false,
    /// The window that gets the keys if the mouse is still on it then, in milliseconds.
    follow: ?struct { window: *Window, at: u32, last: u32 } = null,
    /// A window that is pulled is asked for its next size then, if its app stays silent.
    ask_again: ?u32 = null,
    /// The next click ends an app.
    killing: bool = false,
    /// A window that gets the keys for pasting, once it has the keyboard back.
    pasting: ?Pasting = null,
    /// The last letter of a text that went into a window. Null again with whatever may be meant to open something.
    typed: ?struct {
        window: *Window,
        at: u32,
        letter: u32,
        /// So many came quickly one after the other, each unlike the one before: words, not a key that means something
        /// to the app.
        run: u8,
    } = null,
    /// Short words that become long ones.
    grow: grow_mod.Grow = .{},
    /// The last press an app heard of: what it may answer with a menu or a copy.
    press: struct { serial: u32 = 0, client: ?*Client = null } = .{},
    /// The last button an app heard go down: what it may start to drag something with.
    click: struct { serial: u32 = 0, client: ?*Client = null, code: u32 = 0 } = .{},

    const max_down = 32;

    pub fn deinit(f: *Focus, gpa: Allocator) void {
        f.menus.deinit(gpa);
        f.keyboard.deinit();
    }

    pub fn keyClient(f: *const Focus) ?*Client {
        const s = f.keys_on orelse return null;
        // A lock has the keys, but no business with the clipboard.
        if (s.topWindow()) |w| if (w.kind == .lock) return null;
        return s.client;
    }

    // ── the mouse ────────────────────────────────────────────────────────────────────────────

    /// The mouse went somewhere (`Server.pointer` is new), or the windows under it changed.
    pub fn aim(f: *Focus, v: *Server, time: u32) void {
        const at = v.pointerUnits();
        if (f.drag != null) return f.dragTo(v);
        if (f.haul) |*h| return h.aim(v, time);
        if (f.killing or f.walking != null) {
            f.setOurs(v, null);
            f.leave(v);
            if (f.walking) |*w| if (w.shown) {
                const desk = if (w.stays) Row.pick(v, at[0], at[1]) else null;
                const row = &v.scene.spread.row;
                if (row.over != desk) {
                    row.over = desk;
                    v.changed();
                }
                if (w.hand) |from| if (v.scene.spread.lifted != null or @abs(at[0] - from[0]) >= loose or @abs(at[1] - from[1]) >= loose) if (w.now()) |one| {
                    v.scene.spread.lift(one, at);
                    v.changed();
                };
                f.setCursor(v, .{ .kind = if (desk != null or w.hand != null or w.under(v, at) != null or w.onShut(v, at)) .hand else .arrow });
            };
            return;
        }
        if (f.pressing != null) return f.setOurs(v, f.oursAt(v, at));
        if (f.button_count > 0) {
            // It stays with the surface it was pressed on, also outside of it.
            const s = f.under orelse return;
            const corner = s.corner() orelse return;
            return f.stay(at[0] - @as(f64, @floatFromInt(corner[0])), at[1] - @as(f64, @floatFromInt(corner[1])), time);
        }
        const hit = f.allowed(v.pick(at[0], at[1]));
        f.setOurs(v, if (hit == null) f.oursAt(v, at) else null);
        const to = if (hit) |h| h.surface else null;
        if (to == f.under and hit != null) return f.stay(hit.?.x, hit.?.y, time);
        f.leave(v);
        const h = hit orelse {
            const o = f.ours orelse return f.setCursor(v, .{ .kind = .arrow });
            return f.setCursor(v, .{ .kind = if (o.part == .side) shapeOf(o.part.side) else .arrow });
        };
        // Another app's picture means nothing here; most apps set their own at once.
        const old = f.cursor;
        if (old == .hidden or (old == .surface and old.surface.surface.client != h.surface.client)) f.setCursor(v, .{ .kind = .arrow });
        f.under = h.surface;
        f.spot = .{ h.x, h.y };
        f.enter_serial = v.nextSerial();
        f.toPointers(.{ .enter = .{ .serial = f.enter_serial, .surface = h.surface.id, .surface_x = own(h.surface, h.x), .surface_y = own(h.surface, h.y) } });
        f.frame();
    }

    fn oursAt(f: *const Focus, v: *Server, at: [2]f64) ?Ours {
        // While a menu is open the rest is out of reach.
        if (f.menus.items.len > 0 or v.still.holds()) return null;
        return switch (v.under(at[0], at[1]) orelse return null) {
            .ours => |o| o,
            .app => null,
        };
    }

    fn setOurs(f: *Focus, v: *Server, to: ?Ours) void {
        if (std.meta.eql(f.ours, to)) return;
        f.ours = to;
        v.changed();
    }

    fn shapeOf(sides: Edges) cursor_mod.Kind {
        return if (!sides.top and !sides.bottom) .ew else if (!sides.left and !sides.right) .ns else if (sides.top == sides.left) .nwse else .nesw;
    }

    /// The window under the mouse, whoever drew what is there.
    fn window(f: *const Focus) ?*Window {
        if (f.under) |s| {
            const w = s.topWindow() orelse return null;
            return if (w.kind == .window) w else null;
        }
        return if (f.ours) |o| o.window else null;
    }

    /// The hand moved the mouse: the window under it may get the keys soon.
    pub fn hover(f: *Focus, v: *Server) void {
        if (f.walking) |*w| if (w.shown) pointed(v, w);
        const after = f.follow_after orelse return;
        const w = f.window() orelse {
            f.follow = null;
            return;
        };
        if ((w == v.in_use and v.clicked == null) or f.button_count > 0 or f.menus.items.len > 0 or f.walking != null or v.keyLayer() != null) {
            f.follow = null;
            return;
        }
        const last = if (f.follow) |to| if (to.window == w) to.last else null else null;
        const end = last orelse v.time +% after;
        f.follow = .{ .window = w, .at = v.time +% @min(f.follow_rest, until(end, v.time)), .last = end };
    }

    /// How long until something is due that nobody will tell us about, in milliseconds.
    pub fn due(f: *const Focus, now: u32) ?u32 {
        var least: ?u32 = null;
        for ([_]?u32{
            if (f.follow) |to| to.at else null,
            f.ask_again,
            if (f.walking) |w| if (w.shown) null else w.show_at else null,
            if (f.pasting) |q| q.at else null,
        }) |maybe| if (maybe) |at| {
            const left = until(at, now);
            least = @min(least orelse left, left);
        };
        return least;
    }

    fn until(at: u32, now: u32) u32 {
        const left = at -% now;
        return if (left > 1 << 31) 0 else left;
    }

    fn followNow(f: *Focus, v: *Server) void {
        f.ask_again = null;
        if (f.walking) |*w| if (!w.shown and until(w.show_at, v.time) == 0) {
            w.shown = true;
            // What the mouse showed belongs to the window below.
            f.setCursor(v, .{ .kind = .arrow });
            v.changed();
        };
        const to = f.follow orelse return;
        if (until(to.at, v.time) > 0) return;
        f.follow = null;
        if (v.visible(to.window) and v.keyLayer() == null) v.use(to.window);
    }

    // ── holding the mouse, and how far the hand moved ────────────────────────────────────────

    /// Tells the app how far the mouse went, in units, wherever the cursor is.
    pub fn moved(f: *Focus, time: u32, by: [2]f64) void {
        const s = f.under orelse return;
        const micros = @as(u64, time) * 1000;
        for (s.client.relatives.items) |id| {
            s.client.conn.send(more.zwp_relative_pointer_v1, id, .{
                .relative_motion = .{
                    .utime_hi = @truncate(micros >> 32),
                    .utime_lo = @truncate(micros),
                    .dx = own(s, by[0]),
                    .dy = own(s, by[1]),
                    // The same: nothing is sped up.
                    .dx_unaccel = own(s, by[0]),
                    .dy_unaccel = own(s, by[1]),
                },
            });
            f.frame_due = true;
        }
    }

    /// Where the cursor may go when the hand wants it at `to`, in units. Null: it stays.
    pub fn held(f: *const Focus, _: *const Server, to: [2]f64) ?[2]f64 {
        const h = f.holding orelse return to;
        if (h.lock) return null;
        const corner = (h.surface orelse return to).corner() orelse return to;
        const from = [2]f64{ @floatFromInt(corner[0]), @floatFromInt(corner[1]) };
        const at = h.closest(to[0] - from[0], to[1] - from[1]) orelse return to;
        return .{ at[0] + from[0], at[1] + from[1] };
    }

    pub fn endFrame(f: *Focus) void {
        if (f.frame_due) f.frame();
    }

    /// The end of a turn, or something else about it changed: which hold is in force?
    fn aimHold(f: *Focus, v: *Server) void {
        const s = f.under;
        const front = if (v.activeWindow()) |w| s != null and s.?.topWindow() == w else false;
        const want: ?*Hold = if (front and f.drag == null and v.keyLayer() == null) (s.?.hold orelse null) else null;
        if (f.holding) |now| {
            if (now == want and now.covers(f.spot[0], f.spot[1])) return;
            f.release(v, now);
        }
        const h = want orelse return;
        if (h.over or !h.covers(f.spot[0], f.spot[1])) return;
        f.holding = h;
        h.set(true);
    }

    /// The hold isn't in force any more.
    fn release(f: *Focus, v: *Server, h: *Hold) void {
        f.holding = null;
        h.set(false);
        if (h.lock) f.warp(v, h);
    }

    /// The cursor goes where the game showed its own.
    fn warp(f: *Focus, v: *Server, h: *const Hold) void {
        const hint = h.hint orelse return;
        const s = h.surface orelse return;
        if (f.under != s or !h.covers(hint[0], hint[1])) return;
        const corner = s.corner() orelse return;
        const per = @as(f64, @floatFromInt(v.screen.scale)) / 120;
        v.setPointer(v.time, .{ (hint[0] + @as(f64, @floatFromInt(corner[0]))) * per, (hint[1] + @as(f64, @floatFromInt(corner[1]))) * per });
    }

    /// The app gives it up.
    pub fn dropHold(f: *Focus, v: *Server, h: *Hold) void {
        if (h.surface) |s| s.hold = null;
        if (f.holding != h) return;
        f.holding = null;
        h.active = false;
        if (h.lock) f.warp(v, h);
    }

    /// While a menu is open, only its own app gets the mouse.
    fn allowed(f: *const Focus, hit: ?Hit) ?Hit {
        const h = hit orelse return null;
        if (f.menus.items.len > 0 and f.menus.items[0].surface.client != h.surface.client) return null;
        return h;
    }

    /// Which button is down on this app, and nothing else hangs at the mouse. `serial`: what the app heard last when
    /// it asked. GTK and Qt name the last key or button, and with Shift, for a move, that is a key pressed since.
    pub fn pressedOn(f: *const Focus, v: *const Server, c: *const Client, serial: u32) ?u32 {
        if (f.haul != null or f.drag != null or f.click.client != c) return null;
        if (serial -% f.click.serial > v.serial -% f.click.serial) return null;
        for (f.buttons[0..f.button_count]) |b| if (b.code == f.click.code and b.sent) return b.code;
        return null;
    }

    /// The mouse is ours: what is under it hears no more of it, nor of the button that is down.
    pub fn takeMouse(f: *Focus, v: *Server) void {
        f.leave(v);
        f.setOurs(v, null);
        f.follow = null;
    }

    /// What an app dragged, or copied, is gone.
    pub fn sourceGone(f: *Focus, v: *Server, s: *const @import("share.zig").Source) void {
        if (f.haul) |h| if (h.source == s) Haul.end(v);
    }

    fn stay(f: *Focus, x: f64, y: f64, time: u32) void {
        if (x == f.spot[0] and y == f.spot[1]) return;
        f.spot = .{ x, y };
        const s = f.under orelse return;
        f.toPointers(.{ .motion = .{ .time = time, .surface_x = own(s, x), .surface_y = own(s, y) } });
        // Xwayland has two mice, one for each kind of news, and tells its apps only of the second that it left.
        // So that one moves with every step, also when no hand did it.
        if (s.client.who == .x11 and !f.frame_due) f.moved(time, .{ 0, 0 });
        f.frame();
    }

    /// The app under the mouse hears again where it is: something else lies there for it now.
    pub fn sayAgain(f: *Focus, time: u32) void {
        const s = f.under orelse return;
        f.toPointers(.{ .motion = .{ .time = time, .surface_x = own(s, f.spot[0]), .surface_y = own(s, f.spot[1]) } });
        f.moved(time, .{ 0, 0 });
        f.frame();
    }

    fn leave(f: *Focus, v: *Server) void {
        const s = f.under orelse return;
        f.toPointers(.{ .leave = .{ .serial = v.nextSerial(), .surface = s.id } });
        f.frame();
        f.under = null;
        f.notches = .{ 0, 0 };
        for (f.buttons[0..f.button_count]) |*b| b.sent = false;
    }

    /// `code` is the kernel's number of the button.
    pub fn button(f: *Focus, v: *Server, time: u32, code: u32, pressed: bool) void {
        if (pressed) v.lock.knock(v);
        if (pressed and v.rest.eats(v)) return;
        if (!pressed) {
            const i = for (f.buttons[0..f.button_count], 0..) |b, i| {
                if (b.code == code) break i;
            } else return;
            const sent = f.buttons[i].sent;
            f.button_count -= 1;
            f.buttons[i] = f.buttons[f.button_count];
            if (sent) f.sendButton(v, time, code, p.wl_pointer.ButtonState.released);
            if (f.haul) |h| if (h.button == code) Haul.drop(v);
            if (v.x11) |m| m.drag.letGo(v, code);
            if (f.button_count == 0) {
                if (f.walking) |w| if (w.hand != null) f.putDown(v);
                f.endDrag(v);
                f.letGoOurs(v);
                f.aim(v, time);
            }
            return;
        }
        f.pasting = null;
        f.typed = null;
        f.grow.begin();
        if (f.button_count == max_down) return;
        for (f.buttons[0..f.button_count]) |b| if (b.code == code) return;
        f.tap = null;
        const first = f.button_count == 0;
        var send = f.under != null and f.drag == null;
        var grab: ?*Window = null;
        if (first) {
            if (f.killing) return f.kill(v, code);
            if (f.walking) |*w| {
                // A click takes the one under the mouse, or gives up beside them.
                const at = v.pointerUnits();
                if (w.stays) if (Row.pick(v, at[0], at[1])) |desk| return f.visit(v, desk);
                // The others stay. If it asks something first, that is seen: a new window ends this.
                if (w.onShut(v, at)) return v.close(w.now().?);
                const card = if (w.shown) w.under(v, at) else null;
                if (card) |i| w.at = @min(i, w.count - 1);
                if (w.stays and card != null and code == left_button) {
                    w.hand = at;
                    f.buttons[0] = .{ .code = code, .sent = false };
                    f.button_count = 1;
                    return v.changed();
                }
                return f.endWalk(v, card != null);
            }
            // The screen is kept already, and nothing is shown yet that could be pressed.
            if (v.still.holds() and f.under == null) return;
            if (v.shell) |*shell| shell.pressed(if (f.under) |s| s.client else null);
            if (f.menus.items.len > 0 and f.under == null) {
                f.closeMenus(v);
                send = false;
            } else if (f.window()) |w| {
                f.follow = null;
                v.raise(w);
                // With the Windows key down a window can be held anywhere.
                if (f.heldMods() == shortcuts.Mods{ .meta = true } and (code == left_button or code == right_button)) {
                    grab = w;
                    send = false;
                }
            } else if (f.under) |s| if (s.topWindow()) |w| if (w.kind == .layer) v.clickLayer(w);
        }
        // Older apps hear only of clicks on their own windows.
        if (first and !(send and f.under.?.client.who == .x11)) if (v.x11) |m| m.letGo();
        f.buttons[f.button_count] = .{ .code = code, .sent = send };
        f.button_count += 1;
        if (grab) |w| {
            const at = v.pointerUnits();
            const r = w.place();
            if (code == left_button) return f.beginMove(v, w);
            return f.beginPull(v, w, arrange.gripAt(at[0] - @as(f64, @floatFromInt(r.x0)), at[1] - @as(f64, @floatFromInt(r.y0)), .{ r.width(), r.height() }));
        }
        if (send) return f.sendButton(v, time, code, p.wl_pointer.ButtonState.pressed);
        if (first and code == left_button) if (f.ours) |o| f.pressOurs(v, time, o);
    }

    /// A press on something we drew.
    fn pressOurs(f: *Focus, v: *Server, time: u32, o: Ours) void {
        const last = f.clicked;
        f.clicked = null;
        switch (o.part) {
            .side => |sides| f.beginPull(v, o.window, sides),
            .button => |b| {
                f.pressing = .{ .window = o.window, .button = b };
                v.changed();
            },
            .bar => {
                const at = v.pointerUnits();
                if (last) |c| if (c.window == o.window and time -% c.at < f.double_after and @abs(at[0] - c.spot[0]) <= double_near and @abs(at[1] - c.spot[1]) <= double_near)
                    return v.toggleMaximized(o.window);
                f.clicked = .{ .window = o.window, .at = time, .spot = at };
                f.beginMove(v, o.window);
            },
        }
    }

    /// The button of a title bar was let go. It counts if the mouse is still on it.
    fn letGoOurs(f: *Focus, v: *Server) void {
        const q = f.pressing orelse return;
        f.pressing = null;
        v.changed();
        const o = f.ours orelse return;
        if (o.window != q.window or o.part != .button or o.part.button != q.button) return;
        switch (q.button) {
            .minimize => v.minimize(q.window),
            .maximize => v.toggleMaximized(q.window),
            .close => v.close(q.window),
        }
    }

    fn sendButton(f: *Focus, v: *Server, time: u32, code: u32, state: u32) void {
        const s = f.under orelse return;
        const serial = v.nextSerial();
        if (state == p.wl_pointer.ButtonState.pressed) {
            f.press = .{ .serial = serial, .client = s.client };
            f.click = .{ .serial = serial, .client = s.client, .code = code };
        }
        f.toPointers(.{ .button = .{ .serial = serial, .time = time, .button = code, .state = state } });
        f.frame();
    }

    /// The mouse isn't on this app. It hears of a click all the same, `at` its surface's corner and so many of
    /// its own pixels.
    pub fn clickBeside(_: *Focus, v: *Server, s: *Surface, at: [2]i32) void {
        const P = p.wl_pointer;
        const conn = &s.client.conn;
        for (s.client.pointers.items) |id| {
            conn.send(P, id, .{ .enter = .{ .serial = v.nextSerial(), .surface = s.id, .surface_x = .fromInt(at[0]), .surface_y = .fromInt(at[1]) } });
            conn.send(P, id, .{ .frame = .{} });
            for ([_]u32{ P.ButtonState.pressed, P.ButtonState.released }) |state| {
                conn.send(P, id, .{ .button = .{ .serial = v.nextSerial(), .time = v.time, .button = left_button, .state = state } });
                conn.send(P, id, .{ .frame = .{} });
            }
            conn.send(P, id, .{ .leave = .{ .serial = v.nextSerial(), .surface = s.id } });
            conn.send(P, id, .{ .frame = .{} });
        }
    }

    pub fn scroll(f: *Focus, time: u32, s: Scroll) void {
        f.tap = null;
        const under = f.under orelse return;
        const conn = &under.client.conn;
        const P = p.wl_pointer;
        for (under.client.pointers.items) |id| {
            const version = (conn.get(id) orelse continue).version;
            conn.send(P, id, .{ .axis_source = .{ .axis_source = switch (s.source) {
                .wheel => P.AxisSource.wheel,
                .finger => P.AxisSource.finger,
                .continuous => P.AxisSource.continuous,
            } } });
            // The protocol counts down first.
            for ([_]u32{ P.Axis.horizontal_scroll, P.Axis.vertical_scroll }, s.axes, f.notches) |axis, maybe, before| {
                const a = maybe orelse continue;
                if (a.value == 0 and a.v120 == 0) {
                    if (s.source == .finger) conn.send(P, id, .{ .axis_stop = .{ .time = time, .axis = axis } });
                    continue;
                }
                conn.send(P, id, .{ .axis_relative_direction = .{ .axis = axis, .direction = if (a.inverted) P.AxisRelativeDirection.inverted else P.AxisRelativeDirection.identical } });
                if (a.v120 != 0) {
                    const whole = @divTrunc(before + a.v120, 120);
                    if (version >= 8) {
                        conn.send(P, id, .{ .axis_value120 = .{ .axis = axis, .value120 = a.v120 } });
                    } else if (whole != 0) conn.send(P, id, .{ .axis_discrete = .{ .axis = axis, .discrete = whole } });
                }
                conn.send(P, id, .{ .axis = .{ .time = time, .axis = axis, .value = .fromFloat(a.value) } });
            }
        }
        for (&f.notches, s.axes) |*n, maybe| if (maybe) |a| {
            n.* = @rem(n.* + std.math.clamp(a.v120, -12_000, 12_000), 120);
        };
        f.frame();
    }

    fn toPointers(f: *const Focus, event: p.wl_pointer.Event) void {
        const s = f.under orelse return;
        for (s.client.pointers.items) |id| s.client.conn.send(p.wl_pointer, id, event);
    }

    fn frame(f: *Focus) void {
        f.frame_due = false;
        f.toPointers(.{ .frame = .{} });
    }

    /// An app that starts to listen while the mouse is on it.
    pub fn newPointer(f: *Focus, c: *Client, id: u32) void {
        const s = f.under orelse return;
        if (s.client != c) return;
        c.conn.send(p.wl_pointer, id, .{ .enter = .{ .serial = f.enter_serial, .surface = s.id, .surface_x = own(s, f.spot[0]), .surface_y = own(s, f.spot[1]) } });
        c.conn.send(p.wl_pointer, id, .{ .frame = .{} });
    }

    // ── its picture ──────────────────────────────────────────────────────────────────────────

    /// Whether this app may change the cursor: the mouse is on it, and it knows.
    pub fn mayPoint(f: *const Focus, c: *const Client, serial: u32) bool {
        const s = f.under orelse return false;
        return s.client == c and serial == f.enter_serial;
    }

    pub fn setCursor(f: *Focus, v: *Server, to: Cursor) void {
        if (to != .surface and std.meta.eql(f.cursor, to)) return;
        f.cursor = to;
        f.cursor_step = 0;
        f.cursor_next = v.time +% cursor_mod.turn_millis;
        f.cursor_version += 1;
        v.changed();
    }

    /// In how many milliseconds a cursor that turns has its next picture. Null: it doesn't.
    pub fn turnsIn(f: *const Focus, now: u32) ?u32 {
        return if (f.turns()) until(f.cursor_next, now) else null;
    }

    fn turns(f: *const Focus) bool {
        return f.cursor == .kind and cursor_mod.steps(f.cursor.kind) > 1;
    }

    fn turnNow(f: *Focus, v: *Server) void {
        if (!f.turns() or until(f.cursor_next, v.time) > 0) return;
        // One that is late goes on from now: it never hurries after what nobody saw.
        f.cursor_next +%= cursor_mod.turn_millis;
        if (until(f.cursor_next, v.time) == 0) f.cursor_next = v.time +% cursor_mod.turn_millis;
        f.cursor_step = (f.cursor_step + 1) % cursor_mod.steps(f.cursor.kind);
        f.cursor_version += 1;
        v.changed();
    }

    /// An app drew its cursor again.
    pub fn cursorDrawn(f: *Focus, v: *Server, s: *const Surface) void {
        if (f.cursor != .surface or f.cursor.surface.surface != s) return;
        f.cursor_version += 1;
        v.changed();
    }

    // ── the keys ─────────────────────────────────────────────────────────────────────────────

    pub fn key(f: *Focus, v: *Server, time: u32, code: u32, pressed: bool) void {
        if (pressed) v.lock.knock(v);
        if (pressed and v.rest.eats(v)) return;
        const at = for (f.down[0..f.down_count], 0..) |k, i| {
            if (k.code == code) break i;
        } else null;
        // The same key on two keyboards counts once.
        if (pressed == (at != null)) return;
        if (pressed) switch (f.keyboard.plain(code)) {
            shortcuts.power => v.rest.button(v, .power),
            shortcuts.sleep, shortcuts.sleep_too => v.rest.button(v, .sleep),
            else => {},
        };
        var ours = false;
        if (at) |i| {
            ours = f.down[i].ours;
            if (ours) if (v.shell) |*shell| if (f.own.find(.{}, f.keyboard.plain(code), v.desks)) |it| {
                if (it == .panel) shell.key(it.panel, false);
            };
            f.down_count -= 1;
            f.down[i] = f.down[f.down_count];
            if (f.grow.held) |h| if (h.code == code) {
                if (f.repeats(v, h.at)) f.grow.lose();
                f.grow.held = null;
            };
        } else {
            f.pasting = null;
            if (f.down_count == max_down) return;
            // A click just before may have changed whose keys they are.
            f.aimKeys(v);
            ours = f.forUs(v, code);
            f.listen(v, code, ours);
            if (f.grow.short.len > 0) f.shorten(v, code, ours);
            f.down[f.down_count] = .{ .code = code, .ours = ours };
            f.down_count += 1;
        }
        const tapped = f.tap;
        f.tap = null;
        const plain = f.keyboard.plain(code);
        if (plain == super_left or plain == super_right) {
            if (pressed) {
                if (f.down_count == 1 and f.button_count == 0 and f.drag == null and f.walking == null and !f.killing and !v.still.holds() and !v.lock.on) f.tap = v.time;
            } else if (tapped) |at_| if (!f.hasAllKeys()) if (v.time -% at_ < tap_within) if (v.shell) |*shell| {
                f.closeMenus(v);
                shell.key(.launcher, true);
            };
        }
        const changed = f.keyboard.press(code, pressed);
        const serial = v.nextSerial();
        const K = p.wl_keyboard;
        if (f.keys_on) |s| if (!ours) {
            if (pressed) f.press = .{ .serial = serial, .client = s.client };
            for (s.client.keyboards.items) |id| s.client.conn.send(K, id, .{ .key = .{ .serial = serial, .time = time, .key = code, .state = if (pressed) K.KeyState.pressed else K.KeyState.released } });
        };
        if (!changed) return;
        f.mods = f.keyboard.mods();
        if (f.haul) |*h| h.press(v, f.heldMods());
        if (f.keys_on) |s| for (s.client.keyboards.items) |id| f.sendMods(v, s.client, id);
        if (f.walking) |w| if (!w.stays) {
            const mods = f.heldMods();
            if (!(if (w.meta) mods.meta else mods.alt)) f.endWalk(v, true);
        };
    }

    // ── short words that grow (grow.zig) ─────────────────────────────────────────────────────

    /// Held so long, a key writes more than once.
    fn repeats(f: *const Focus, v: *const Server, since: u32) bool {
        return f.repeat.rate > 0 and v.time -% since >= @as(u32, @intCast(@max(0, f.repeat.delay)));
    }

    /// Follows what is written, and where a short word is over makes it the long one, before the app hears the key that
    /// ended it.
    fn shorten(f: *Focus, v: *Server, code: u32, ours: bool) void {
        const g = &f.grow;
        const s = f.keyboard.plain(code);
        if (keyboard_mod.isModifier(s)) return;
        if (g.held) |h| if (f.repeats(v, h.at)) g.lose();
        g.held = null;
        const mods = f.heldMods();
        // Only in windows. The panel has nothing to grow, and asks for passwords; the lock screen too. A game that holds
        // the mouse takes letters for steps, and one that wants all keys is another computer.
        const w = if (f.keys_on) |to| to.topWindow() else null;
        if (ours or mods.ctrl or mods.alt or mods.meta or w == null or w.?.kind != .window or f.holding != null or f.hasAllKeys()) return g.begin();
        const back = 0xff08;
        const dead = 0xfe50;
        const compose = 0xff20;
        switch (s) {
            back => {
                g.back();
                g.held = .{ .code = code, .at = v.time };
                return;
            },
            // Enter, the one at the digits, Tab.
            0xff0d, 0xff8d, 0xff09 => {
                if (!mods.shift) _ = f.become(v);
                return g.begin();
            },
            dead...dead + 0x43, compose => return g.lose(),
            else => {},
        }
        const sign = f.keyboard.writes(code);
        // An arrow, Escape and the like.
        if (sign < 0x20 or sign == 0x7f) return g.begin();
        if (grow_mod.closes(sign) and f.become(v)) g.begin();
        g.letter(sign);
        if (sign != ' ') g.held = .{ .code = code, .at = v.time };
    }

    /// Takes the short word away with Backspace and types the long one. False: nothing happened.
    fn become(f: *Focus, v: *Server) bool {
        const found = f.grow.found() orelse return false;
        var room: [grow_mod.Short.longest_to]u21 = undefined;
        const signs = grow_mod.Grow.signs(&found, &room) orelse return false;
        // Shift that counts for one key only would count for the first of ours.
        if (f.mods.latched != 0) return false;
        const c = (f.keys_on orelse return false).client;
        const pressed = f.down[0..f.down_count];
        // Shift may be down for the sign that ended the word.
        for (pressed) |k| if (!k.ours and keyboard_mod.isModifier(f.keyboard.plain(k.code))) f.play(v, c, k.code, false);
        defer for (pressed) |k| if (!k.ours and keyboard_mod.isModifier(f.keyboard.plain(k.code))) f.play(v, c, k.code, true);

        const all = f.keyboard.strokes();
        for (signs) |q| if (all.of(q) == null) return false;
        // Who types fast still has the last letter down. The app hears that it was let go, and not a second time.
        for (pressed) |*k| if (!k.ours and !keyboard_mod.isModifier(f.keyboard.plain(k.code))) {
            f.play(v, c, k.code, false);
            k.ours = true;
        };
        const backspace = 14;
        for (0..found.take) |_| for ([_]bool{ true, false }) |is_down| f.play(v, c, backspace, is_down);
        const altgr = f.keyboard.altGr() orelse 0;
        var with: [2]bool = .{ false, false };
        for (signs) |q| {
            const k = all.of(q).?;
            const next: [2]bool = .{ k.altgr, k.shift };
            for ([_]u32{ altgr, Keyboard.shift }, next, &with) |mod, want, *is| if (want != is.*) {
                f.play(v, c, mod, want);
                is.* = want;
            };
            for ([_]bool{ true, false }) |is_down| f.play(v, c, k.code, is_down);
        }
        for ([_]u32{ altgr, Keyboard.shift }, with) |mod, is| if (is) f.play(v, c, mod, false);
        return true;
    }

    /// The short words from now on. They must stay where they are until others come.
    pub fn setShort(f: *Focus, v: *Server, short: []const grow_mod.Short) void {
        var all: std.hash.Wyhash = .init(0);
        for (short) |s| for ([_][]const u8{ s.from, s.to }) |words| {
            all.update(std.mem.asBytes(&words.len));
            all.update(words);
        };
        // Every choice in Settings comes by here, and most are about something else.
        if (all.final() == f.grow.key) {
            f.grow.short = short;
            return;
        }
        f.grow = .{ .short = short, .key = all.final() };
        const new = f.carrySigns(&f.keyboard) orelse return;
        f.putKeyboard(v, new);
    }

    /// This keyboard with the signs the long words need and it doesn't have. Null: it has them, and no others.
    fn carrySigns(f: *const Focus, k: *const Keyboard) ?Keyboard {
        var signs: [Keyboard.max_signs]u21 = @splat(0);
        if (f.grow.short.len > 0) {
            var bare = k.with(signs) catch return null;
            defer bare.deinit();
            const all = bare.strokes();
            var n: usize = 0;
            for (f.grow.short) |s| {
                // A capital at the beginning too.
                for ([_]bool{ false, true }) |capital| {
                    var room: [grow_mod.Short.longest_to]u21 = undefined;
                    const words = grow_mod.Grow.signs(&.{ .take = 0, .to = s.to, .capital = capital }, &room) orelse continue;
                    for (words[0..if (capital) 1 else words.len]) |q| {
                        if (all.of(q) != null or std.mem.findScalar(u21, signs[0..n], q) != null or n == signs.len) continue;
                        signs[n] = q;
                        n += 1;
                    }
                }
            }
        }
        if (std.mem.eql(u21, &signs, &k.signs)) return null;
        return k.with(signs) catch null;
    }

    /// Whether somebody writes, and where.
    fn listen(f: *Focus, v: *Server, code: u32, ours: bool) void {
        const s = f.keyboard.plain(code);
        if (keyboard_mod.isModifier(s)) return;
        const mods = f.heldMods();
        // Enter, Escape, and all shortcuts.
        if (ours or mods.ctrl or mods.alt or mods.meta or s == 0xff0d or s == 0xff8d or s == shortcuts.escape) {
            f.typed = null;
            return;
        }
        // Letters, digits and signs of any language, and the way back over one. Arrows and the like say nothing.
        const text = (s >= 0x20 and s < 0xfe00) or s > 0xffff or s == 0xff08;
        const w = (f.keys_on orelse return).topWindow() orelse return;
        if (!text or w.kind != .window) return;
        const run = if (f.typed) |q| (if (q.window == w and v.time -% q.at <= pause) q.run +| @intFromBool(q.letter != s) else 1) else 1;
        f.typed = .{ .window = w, .at = v.time, .letter = s, .run = run };
    }

    /// Does what a key means for windows. True: the app doesn't hear of it.
    fn forUs(f: *Focus, v: *Server, code: u32) bool {
        const s = f.keyboard.plain(code);
        if (keyboard_mod.isModifier(s)) return false;
        if (v.lock.on) {
            // Of our own keys only those for sound and light.
            const it = f.own.find(f.heldMods(), s, v.desks) orelse return false;
            if (it != .panel or !it.panel.always()) return false;
            if (v.shell) |*shell| shell.key(it.panel, true);
            return true;
        }
        if (s == shortcuts.escape) {
            if (f.haul != null) {
                Haul.end(v);
                return true;
            }
            if (f.drag != null) {
                f.cancelDrag(v);
                return true;
            }
            if (f.walking != null) {
                f.endWalk(v, false);
                return true;
            }
            if (f.killing) {
                f.endKill(v);
                return true;
            }
        }
        const action = f.own.find(f.heldMods(), s, v.desks);
        if (v.still.holds()) {
            // The keys for sound and light go on, and those for pictures go over to another way.
            if (action) |it| switch (it) {
                .panel => |which| if (which.always()) {
                    if (v.shell) |*shell| shell.key(which, true);
                    return true;
                },
                .capture => |how| return v.still.begin(v, how.way, how.at_once, null),
                else => {},
            };
            const there = v.still.window(v) != null;
            if (s == shortcuts.escape) if (there) v.still.ask(v) else v.still.end(v);
            // Until it shows something the keys are nobody's.
            return !there;
        }
        // All but the way to end an app that hangs.
        if (f.hasAllKeys() and f.drag == null and f.walking == null and (action == null or action.? != .kill)) return false;
        // A window in the hand, or a choice that is open, wants nothing else.
        if (f.drag != null) return true;
        if (f.walking) |*w| if (action == null or action.? != .walk) {
            if (w.stays) {
                // The keys for workspaces work here too, and the windows of that one come.
                const desk: ?u8 = if (action) |it| switch (it) {
                    .go => |n| n,
                    .step => |way| v.beside(way) orelse v.desk,
                    else => null,
                } else null;
                if (desk) |n| {
                    if (n != v.desk) f.visit(v, n);
                } else if (action != null and action.? == .overview) f.endWalk(v, false) else if (shortcuts.takes(s)) f.endWalk(v, true) else if (shortcuts.wayOf(s)) |way| {
                    if (w.now()) |from| w.at = w.find(v.scene.spread.beside(from, way)) orelse w.at;
                    w.rest = v.pointerUnits();
                    v.changed();
                }
            }
            return true;
        };
        const it = action orelse return false;
        // Without a program that locks it, the key is the app's.
        if (it == .lock) return v.lock.want(v);
        if (it == .capture) return v.still.begin(v, it.capture.way, it.capture.at_once, null);
        if (it == .panel) {
            const shell = if (v.shell) |*shell| shell else return false;
            f.closeMenus(v);
            shell.key(it.panel, true);
        } else v.act(it);
        return true;
    }

    fn hasAllKeys(f: *const Focus) bool {
        return if (f.keys_on) |s| s.all_keys_id != 0 else false;
    }

    pub fn heldMods(f: *const Focus) shortcuts.Mods {
        const bits = f.mods.down | f.mods.latched;
        return .{ .shift = bits & 1 != 0, .ctrl = bits & 4 != 0, .alt = bits & 8 != 0, .meta = bits & 64 != 0 };
    }

    // ── pasting what was picked in the panel ─────────────────────────────────────────────────

    pub fn pasteInto(f: *Focus, v: *Server, w: *Window, shift: bool) void {
        f.pasting = .{ .window = w, .shift = shift, .until = v.time +% paste_within };
    }

    /// Presses the keys, if all is as it should be. The app was told of the clipboard before it got the
    /// keyboard, so it pastes what was picked.
    fn pasteNow(f: *Focus, v: *Server) void {
        const q = if (f.pasting) |*q| q else return;
        if (until(q.until, v.time) == 0 or v.in_use != q.window) {
            f.pasting = null;
            return;
        }
        // The panel still has them, or a hand rests on Shift: a little later.
        if (f.keys_on != q.window.surface or f.heldMods() != shortcuts.Mods{}) {
            q.asked = null;
            q.at = null;
            return;
        }
        const c = q.window.surface.client;
        if (q.asked == null) {
            q.asked = v.nextSerial();
            // X11 apps can't be asked.
            if (!c.ping(q.asked.?)) q.at = v.time +% paste_rest;
        }
        if (until(q.at orelse return, v.time) > 0) return;
        const with_shift = q.shift;
        f.pasting = null;
        // One that wants all keys is another computer, and doesn't have what was copied here.
        if (f.hasAllKeys()) return;
        const v_key = f.keyboard.codeOf('v') orelse return;
        const ctrl = 29;
        const shift = 42;
        const all = [_]u32{ ctrl, shift, v_key };
        const keys = if (with_shift) all[0..3] else &[_]u32{ ctrl, v_key };
        for (keys) |code| if (f.isDown(code)) return;
        for (keys) |code| f.play(v, c, code, true);
        for (0..keys.len) |i| f.play(v, c, keys[keys.len - 1 - i], false);
    }

    /// The app answered: it has seen all we sent it before we asked.
    pub fn answered(f: *Focus, v: *Server, c: *const Client, serial: u32) void {
        const q = if (f.pasting) |*q| q else return;
        if (q.asked != serial or q.at != null or q.window.surface.client != c) return;
        q.at = v.time +% paste_rest;
    }

    fn isDown(f: *const Focus, code: u32) bool {
        for (f.down[0..f.down_count]) |k| if (k.code == code) return true;
        return false;
    }

    /// A key that no finger is on.
    fn play(f: *Focus, v: *Server, c: *Client, code: u32, pressed: bool) void {
        const K = p.wl_keyboard;
        const changed = f.keyboard.press(code, pressed);
        const serial = v.nextSerial();
        if (pressed) f.press = .{ .serial = serial, .client = c };
        for (c.keyboards.items) |id| c.conn.send(K, id, .{ .key = .{ .serial = serial, .time = v.time, .key = code, .state = if (pressed) K.KeyState.pressed else K.KeyState.released } });
        if (!changed) return;
        f.mods = f.keyboard.mods();
        for (c.keyboards.items) |id| f.sendMods(v, c, id);
    }

    // ── choosing a window with Alt+Tab ───────────────────────────────────────────────────────

    /// One further through the windows of this workspace.
    pub fn walk(f: *Focus, v: *Server, back: bool, same_app: bool) void {
        if (f.walking == null) {
            var new: Walk = .{ .meta = f.heldMods().meta, .show_at = v.time +% walk_after };
            const now = v.in_use;
            for (v.windows.items) |w| {
                if (w.desk != v.desk or new.count == Walk.most) continue;
                if (same_app) if (now) |n| if (!std.mem.eql(u8, w.app_id, n.app_id)) continue;
                new.windows[new.count] = w;
                new.count += 1;
            }
            if (new.count == 0) return;
            std.mem.sort(*Window, new.windows[0..new.count], {}, usedLater);
            f.walking = new;
            // With none in use the first one is the one to go to.
            if (now == null and !back) return f.walked(v);
        }
        const w = &f.walking.?;
        w.at = if (back) (w.at + w.count - 1) % w.count else (w.at + 1) % w.count;
        w.rest = v.pointerUnits();
        f.walked(v);
    }
    /// Shows windows side by side until one is taken: these, or, without any named, those a person wants to see with the
    /// key for it. The one used last is first. A second time it ends.
    pub fn overview(f: *Focus, v: *Server, some: ?[]const *Window) void {
        if (f.walking) |w| return if (w.stays) f.endWalk(v, false);
        if (v.lock.on or v.still.holds() or f.killing or f.drag != null or f.haul != null) return;
        const new = f.gather(v, some);
        // Without a window there may still be another workspace to go to.
        if (new.count == 0 and (v.desks < 2 or some != null)) return;
        f.closeMenus(v);
        f.walking = new;
        v.scene.spread.open(&v.scene, v, new.windows[0..new.count]);
        // Nothing below hears of the mouse from here on.
        f.setOurs(v, null);
        f.leave(v);
        f.setCursor(v, .{ .kind = .arrow });
        v.changed();
    }

    fn gather(f: *const Focus, v: *Server, some: ?[]const *Window) Walk {
        var new: Walk = .{ .meta = false, .stays = true, .show_at = v.time, .shown = true, .rest = v.pointerUnits() };
        for (some orelse v.windows.items) |w| {
            if (new.count == Walk.most) break;
            // A dialog comes along with its window.
            if (w.kind != .window or w.over != null) continue;
            if (some == null and !f.shows_all and w.desk != v.desk) continue;
            new.windows[new.count] = w;
            new.count += 1;
        }
        std.mem.sort(*Window, new.windows[0..new.count], {}, usedLater);
        return new;
    }

    /// Side by side are the windows that belong there now: another workspace is shown, or one went to another.
    fn regather(f: *Focus, v: *Server) void {
        const was = f.walking.?.now();
        var new = f.gather(v, null);
        if (was) |w| new.at = new.find(w) orelse 0;
        f.walking = new;
        v.scene.spread.open(&v.scene, v, new.windows[0..new.count]);
        v.changed();
    }

    /// Another workspace, with its windows side by side. The one that is shown already: into it.
    fn visit(f: *Focus, v: *Server, desk: u8) void {
        if (desk == v.desk) return f.endWalk(v, false);
        v.goTo(desk);
        f.regather(v);
    }

    /// The button is let go over all windows side by side.
    fn putDown(f: *Focus, v: *Server) void {
        const w = &f.walking.?;
        w.hand = null;
        const one = if (v.scene.spread.lifted) |l| l.window else return f.endWalk(v, true);
        v.scene.spread.lifted = null;
        const at = v.pointerUnits();
        if (Row.pick(v, at[0], at[1])) |desk| v.sendTo(one, desk);
        f.regather(v);
    }

    /// The one under the mouse is the one now, and the keys go on from there.
    fn pointed(v: *Server, w: *Walk) void {
        if (w.hand != null) return;
        const at = v.pointerUnits();
        if (@abs(at[0] - w.rest[0]) + @abs(at[1] - w.rest[1]) < Walk.still) return;
        // From here on every step counts.
        w.rest = .{ -1e6, -1e6 };
        const i = w.under(v, at) orelse return;
        if (i == w.at) return;
        w.at = i;
        v.changed();
    }

    /// The windows to choose from, once they are to be seen.
    pub fn choosing(f: *const Focus) ?*const Walk {
        const w = if (f.walking) |*w| w else return null;
        return if (w.shown) w else null;
    }

    fn walked(f: *Focus, v: *Server) void {
        v.changed();
        if (f.walking.?.stays) return;
        const mods = f.heldMods();
        // Without a key that holds it open it is over at once.
        if (!mods.alt and !mods.meta) f.endWalk(v, true);
    }

    fn usedLater(_: void, a: *Window, b: *Window) bool {
        return a.used > b.used;
    }

    fn endWalk(f: *Focus, v: *Server, take: bool) void {
        const w = f.walking orelse return;
        f.walking = null;
        if (w.shown) f.setCursor(v, .{ .kind = .arrow });
        v.changed();
        if (take) if (w.now()) |one| v.raise(one);
        // From here they go back, the one that was taken above the others.
        if (w.stays) v.scene.spread.close(&v.scene, v);
        // Who is under the mouse now hears of it, also if it never moves again.
        if (w.stays) f.aim(v, v.time);
    }

    /// Something else wants to be seen.
    pub fn endSpread(f: *Focus, v: *Server) void {
        if (f.walking) |w| if (w.stays) f.endWalk(v, false);
    }

    /// The window ends while there is a choice.
    pub fn walkWithout(f: *Focus, gone: *Window) void {
        const w = &(f.walking orelse return);
        const i = std.mem.findScalar(*Window, w.windows[0..w.count], gone) orelse return;
        w.count -= 1;
        std.mem.copyForwards(*Window, w.windows[i..w.count], w.windows[i + 1 .. w.count + 1]);
        if (w.at > i or w.at == w.count) w.at -|= 1;
        if (w.count == 0) f.walking = null;
    }

    // ── ending an app that hangs ─────────────────────────────────────────────────────────────

    pub fn startKill(f: *Focus, v: *Server) void {
        if (f.drag != null) return;
        f.killing = true;
        f.leave(v);
        f.setCursor(v, .{ .kind = .cross });
    }

    fn endKill(f: *Focus, v: *Server) void {
        f.killing = false;
        f.setCursor(v, .{ .kind = .arrow });
        f.aim(v, v.time);
    }

    fn kill(f: *Focus, v: *Server, code: u32) void {
        const at = v.pointerUnits();
        if (code == left_button) if (v.under(at[0], at[1])) |what| {
            const s, const w = switch (what) {
                .app => |hit| .{ hit.surface, hit.surface.topWindow() },
                .ours => |o| .{ o.window.surface, o.window },
            };
            if (w) |it| v.endApp(it) else v.cutOff(s.client);
        };
        f.endKill(v);
    }

    fn sendMods(f: *const Focus, v: *Server, c: *Client, id: u32) void {
        c.conn.send(p.wl_keyboard, id, .{ .modifiers = .{ .serial = v.nextSerial(), .mods_depressed = f.mods.down, .mods_latched = f.mods.latched, .mods_locked = f.mods.locked, .group = f.mods.layout } });
    }

    fn sendEnter(f: *const Focus, v: *Server, s: *Surface, id: u32) void {
        const K = p.wl_keyboard;
        var keys: [max_down]u32 = undefined;
        var n: usize = 0;
        for (f.down[0..f.down_count]) |k| if (!k.ours) {
            keys[n] = k.code;
            n += 1;
        };
        s.client.conn.send(K, id, .{ .enter = .{ .serial = v.nextSerial(), .surface = s.id, .keys = .{ .bytes = std.mem.sliceAsBytes(keys[0..n]) } } });
        f.sendMods(v, s.client, id);
    }

    pub fn newKeyboard(f: *Focus, v: *Server, c: *Client, id: u32) void {
        f.sendLayout(c, id);
        f.sendRepeat(c, id);
        if (f.keys_on) |s| if (s.client == c) f.sendEnter(v, s, id);
    }

    /// Another layout, or keys that repeat faster. All apps hear of it.
    pub fn setKeyboard(f: *Focus, v: *Server, new: Keyboard) void {
        var bare = new;
        if (f.carrySigns(&bare)) |full| {
            bare.deinit();
            bare = full;
        }
        f.putKeyboard(v, bare);
    }
    fn putKeyboard(f: *Focus, v: *Server, new: Keyboard) void {
        const lit = f.keyboard.lights();
        f.keyboard.deinit();
        f.keyboard = new;
        for (f.down[0..f.down_count]) |k| _ = f.keyboard.press(k.code, true);
        // Num Lock and Caps Lock stay on.
        for ([_]u32{ 69, 58 }, 0..) |code, i| if ((lit ^ f.keyboard.lights()) >> @intCast(i) & 1 != 0) {
            _ = f.keyboard.press(code, true);
            _ = f.keyboard.press(code, false);
        };
        f.mods = f.keyboard.mods();
        for (v.clients.items) |c| for (c.keyboards.items) |id| {
            f.sendLayout(c, id);
            if (f.keys_on) |s| if (s.client == c) f.sendMods(v, c, id);
        };
    }

    pub fn setRepeat(f: *Focus, v: *Server, rate: i32, delay: i32) void {
        if (f.repeat.rate == rate and f.repeat.delay == delay) return;
        f.repeat = .{ .rate = rate, .delay = delay };
        for (v.clients.items) |c| for (c.keyboards.items) |id| f.sendRepeat(c, id);
    }

    fn sendLayout(f: *const Focus, c: *Client, id: u32) void {
        const fd = f.keyboard.copyOfFile() catch return c.conn.outOfMemory();
        c.conn.send(p.wl_keyboard, id, .{ .keymap = .{ .format = p.wl_keyboard.KeymapFormat.xkb_v1, .fd = @fromBackingInt(fd), .size = f.keyboard.file_size } });
    }

    fn sendRepeat(f: *const Focus, c: *Client, id: u32) void {
        c.conn.send(p.wl_keyboard, id, .{ .repeat_info = .{ .rate = f.repeat.rate, .delay = f.repeat.delay } });
    }

    /// Gives the keys to the newest menu, the layer that wants them, or the window in use.
    fn aimKeys(f: *Focus, v: *Server) void {
        const menus = f.menus.items;
        const to: ?*Surface = if (v.lock.on) (if (v.lock.window) |w| w.surface else null) else if (v.still.holds()) (if (v.still.window(v)) |w| w.surface else null) else if (menus.len > 0) menus[menus.len - 1].surface else if (v.keyTaker()) |w| w.surface else null;
        if (to == f.keys_on) return;
        f.grow.begin();
        const before = f.keyClient();
        if (f.keys_on) |s| {
            const serial = v.nextSerial();
            for (s.client.keyboards.items) |id| s.client.conn.send(p.wl_keyboard, id, .{ .leave = .{ .serial = serial, .surface = s.id } });
        }
        f.keys_on = to;
        const s = to orelse return;
        // Before the keys, so that a paste at once finds it.
        if (before != s.client) {
            v.clipboard.tell(s.client);
            v.marked.tell(s.client);
        }
        for (s.client.keyboards.items) |id| f.sendEnter(v, s, id);
    }

    /// The screen is locked: whatever was going on here is over, and nobody has the mouse or the keys.
    pub fn lockBegan(f: *Focus, v: *Server) void {
        v.still.end(v);
        f.cancelDrag(v);
        Haul.end(v);
        f.endWalk(v, false);
        f.killing = false;
        f.ask_again = null;
        f.pasting = null;
        f.captureBegan(v);
        f.setCursor(v, .{ .kind = .arrow });
        f.settle(v);
    }

    // ── while a picture of the screen is taken ───────────────────────────────────────────────

    /// Everything is in the picture now, so open menus can go. The apps lose the mouse and the keys.
    pub fn captureBegan(f: *Focus, v: *Server) void {
        Haul.end(v);
        f.closeMenus(v);
        f.tap = null;
        f.follow = null;
        f.pasting = null;
        f.pressing = null;
        f.leave(v);
        f.setOurs(v, null);
    }
    pub fn captureEnded(f: *Focus, v: *Server) void {
        f.leave(v);
        f.setCursor(v, .{ .kind = .arrow });
    }

    // ── menus ────────────────────────────────────────────────────────────────────────────────

    /// A menu wants to be alone: it gets the keys, and a click elsewhere closes it. False if the
    /// app may not have that now.
    pub fn addMenu(f: *Focus, v: *Server, w: *Window) Allocator.Error!bool {
        const c = w.surface.client;
        // Asked for before the screen was locked, and come after it: it would swallow the first click there.
        if (v.lock.on) return false;
        const menus = f.menus.items;
        if (menus.len > 0) {
            if (menus[menus.len - 1] != w.parent) return false;
        } else if (f.press.client != c) return false;
        try f.menus.append(v.gpa, w);
        v.changed();
        return true;
    }

    pub fn dropMenu(f: *Focus, w: *Window) void {
        if (std.mem.findScalar(*Window, f.menus.items, w)) |i| _ = f.menus.orderedRemove(i);
    }

    pub fn closeMenus(f: *Focus, v: *Server) void {
        // Closing takes it out of the list, with those that were opened from it.
        while (f.menus.items.len > 0) f.menus.items[f.menus.items.len - 1].dismiss();
        if (v.x11) |m| m.letGo();
    }

    // ── moving a window, and pulling at its sides ────────────────────────────────────────────

    /// The app says that the press just now moves its window.
    pub fn startMove(f: *Focus, v: *Server, w: *Window) void {
        if (f.mayDrag(w)) f.beginMove(v, w);
    }

    pub fn startPull(f: *Focus, v: *Server, w: *Window, sides: Edges) void {
        if (f.mayDrag(w)) f.beginPull(v, w, sides);
    }

    fn mayDrag(f: *const Focus, w: *const Window) bool {
        const s = f.under orelse return false;
        return f.button_count > 0 and f.drag == null and s.client == w.surface.client and w.shown;
    }

    fn begin(f: *Focus, v: *Server, w: *Window, how: @FieldType(Drag, "how"), shape: cursor_mod.Kind) void {
        const start = w.place();
        f.drag = .{ .window = w, .from = v.pointerUnits(), .start = start, .want = w.want, .back = w.before orelse if (w.goal.mode == .normal) start else null, .how = how };
        f.leave(v);
        f.setCursor(v, .{ .kind = shape });
    }

    pub fn beginMove(f: *Focus, v: *Server, w: *Window) void {
        if (w.want.fullscreen or !v.visible(w)) return;
        const at = v.pointerUnits();
        const r = w.place();
        f.begin(v, w, .{ .move = .{ .grip = .{ at[0] - @as(f64, @floatFromInt(r.x0)), at[1] - @as(f64, @floatFromInt(r.y0)) } } }, .arrow);
    }

    pub fn beginPull(f: *Focus, v: *Server, w: *Window, sides: Edges) void {
        if (w.want.fullscreen or !w.resizable() or !v.visible(w) or sides.none()) return;
        const split = w.want.mode() == .tiled and arrange.meets(w.want.tile, sides);
        f.begin(v, w, .{ .pull = .{ .sides = sides, .split = split } }, shapeOf(sides));
    }

    /// Whether this window is being pulled larger or smaller.
    pub fn pulls(f: *const Focus, w: *const Window) bool {
        const d = f.drag orelse return false;
        if (d.how != .pull) return false;
        return d.window == w or (d.how.pull.split and w.desk == d.window.desk and w.want.mode() == .tiled);
    }

    /// Whether this window hangs on the mouse.
    pub fn carries(f: *const Focus, w: *const Window) bool {
        const d = f.drag orelse return false;
        return d.window == w and d.how == .move;
    }

    fn dragTo(f: *Focus, v: *Server) void {
        const d = &f.drag.?;
        const w = d.window;
        const at = v.pointerUnits();
        const by = [2]f64{ at[0] - d.from[0], at[1] - d.from[1] };
        switch (d.how) {
            .move => {
                if (w.want.mode() != .normal) {
                    if (@abs(by[0]) >= loose or @abs(by[1]) >= loose) w.become(.{}, d.back);
                    return;
                }
                // Until its app has drawn it in its old size it stays.
                if (w.goal.mode == .normal) f.carry(v, null);
            },
            .pull => |q| {
                if (q.split) {
                    // The line itself moves as far as the hand, wherever beside it that took hold.
                    const line = [2]i32{ if (q.sides.right) d.start.x1 else d.start.x0, if (q.sides.bottom) d.start.y1 else d.start.y0 };
                    const to = [2]f64{ @as(f64, @floatFromInt(line[0])) + by[0], @as(f64, @floatFromInt(line[1])) + by[1] };
                    return v.resplit(arrange.resplit(v.splits[v.desk], w.want.tile, q.sides, to, v.work()));
                }
                const whole = [2]i32{ @intFromFloat(@round(std.math.clamp(by[0], -1e6, 1e6))), @intFromFloat(@round(std.math.clamp(by[1], -1e6, 1e6))) };
                const to = arrange.pull(d.start, q.sides, whole, w.outerLimits());
                if (w.pulled) |old| if (std.meta.eql(old.place, to)) return;
                if (w.pulled == null and std.meta.eql(d.start, to)) return;
                // Pulled at an outer side, a half is a window of its own again.
                if (w.want.mode() != .normal) w.become(.{}, to);
                w.pulled = .{ .place = to, .sides = q.sides };
                w.tell();
            },
        }
    }

    /// Puts the window where the mouse holds it. `widths`: it was so wide, and is so wide now.
    pub fn carry(f: *Focus, v: *Server, widths: ?[2]i32) void {
        const d = &f.drag.?;
        const m = &d.how.move;
        const w = d.window;
        const r = w.place();
        if (widths) |x| if (x[0] > 0) {
            m.grip[0] = m.grip[0] * @as(f64, @floatFromInt(x[1])) / @as(f64, @floatFromInt(x[0]));
            m.grip[1] = @min(m.grip[1], @as(f64, @floatFromInt(r.height() - 1)));
        };
        const at = v.pointerUnits();
        const x: i32 = @intFromFloat(@round(std.math.clamp(at[0] - m.grip[0], -1e6, 1e6)));
        const y: i32 = @intFromFloat(@round(std.math.clamp(at[1] - m.grip[1], -1e6, 1e6)));
        const area = v.work();
        var buf: [32]Rect = undefined;
        const stuck = arrange.stick(.of(x, y, r.width(), r.height()), area, buf[0..v.placesOf(w, &buf)], @intFromBool(v.scene.style.shadow.line));
        const to = arrange.reachable(.of(stuck[0], stuck[1], r.width(), r.height()), area);
        const drop = if (f.snaps and w.resizable()) arrange.dropAt(at[0], at[1], area) else null;
        if (to[0] == w.x and to[1] == w.y and std.meta.eql(drop, m.drop)) return;
        w.x = to[0];
        w.y = to[1];
        m.drop = drop;
        v.changed();
    }

    fn endDrag(f: *Focus, v: *Server) void {
        const d = f.drag orelse return;
        f.drag = null;
        const w = d.window;
        v.changed();
        switch (d.how) {
            .move => |m| if (m.drop) |drop| w.become(switch (drop) {
                .maximize => .{ .maximized = true },
                .tile => |tile| .{ .tile = tile },
            }, d.back),
            // They hear that it is over.
            .pull => |q| if (q.split) v.tellTiled() else w.tell(),
        }
    }

    /// The window in the hand stays where it is.
    pub fn dropDrag(f: *Focus, v: *Server) void {
        const d = f.drag orelse return;
        f.drag = null;
        if (d.how == .pull) d.window.tell();
        v.changed();
    }

    /// Everything as it was before.
    fn cancelDrag(f: *Focus, v: *Server) void {
        const d = f.drag orelse return;
        f.drag = null;
        const w = d.window;
        v.changed();
        if (d.how == .pull and d.how.pull.split) {
            // The line stays where it is, as in KDE.
            v.tellTiled();
        } else if (!std.meta.eql(d.want, w.want)) {
            w.become(d.want, d.back);
        } else if (d.how == .move) {
            if (w.want.mode() != .normal) return;
            const from = w.place();
            w.x = d.start.x0;
            w.y = d.start.y0;
            v.scene.glide(v, w, from);
        } else if (w.pulled != null) {
            w.pulled = .{ .place = d.start, .sides = d.how.pull.sides };
            w.tell();
        }
    }

    // ── changes elsewhere ────────────────────────────────────────────────────────────────────

    /// The end of a turn: whatever changed, the right surfaces have the mouse and the keys.
    pub fn settle(f: *Focus, v: *Server) void {
        f.followNow(v);
        f.aimKeys(v);
        f.aim(v, v.time);
        f.aimHold(v);
        f.pasteNow(v);
        f.turnNow(v);
    }

    /// The surface ends. Its app isn't told: it did that itself.
    pub fn forget(f: *Focus, v: *Server, s: *const Surface) void {
        if (f.under == s) {
            f.under = null;
            for (f.buttons[0..f.button_count]) |*b| b.sent = false;
        }
        if (f.keys_on == s) f.keys_on = null;
        if (f.haul) |*h| h.forget(v, s);
        if (v.x11) |m| m.drag.forget(v, s);
        if (f.cursor == .surface and f.cursor.surface.surface == s) f.setCursor(v, .{ .kind = .arrow });
    }

    pub fn forgetWindow(f: *Focus, w: *Window) void {
        if (f.drag) |d| if (d.window == w) {
            f.drag = null;
        };
        if (f.follow) |to| if (to.window == w) {
            f.follow = null;
        };
        if (f.ours) |o| if (o.window == w) {
            f.ours = null;
        };
        if (f.pressing) |q| if (q.window == w) {
            f.pressing = null;
        };
        if (f.clicked) |c| if (c.window == w) {
            f.clicked = null;
        };
        if (f.pasting) |q| if (q.window == w) {
            f.pasting = null;
        };
        if (f.typed) |q| if (q.window == w) {
            f.typed = null;
        };
        if (f.walking != null) f.walkWithout(w);
    }

    pub fn forgetClient(f: *Focus, v: *Server, c: *const Client) void {
        if (f.press.client == c) f.press.client = null;
        if (f.click.client == c) f.click.client = null;
        if (f.haul) |h| if (h.from == c) Haul.end(v);
    }

    /// Another text screen is shown: nobody tells us when keys and buttons go up.
    pub fn letGo(f: *Focus, v: *Server, time: u32) void {
        while (f.down_count > 0) f.key(v, time, f.down[f.down_count - 1].code, false);
        while (f.button_count > 0) f.button(v, time, f.buttons[f.button_count - 1].code, false);
    }
};
