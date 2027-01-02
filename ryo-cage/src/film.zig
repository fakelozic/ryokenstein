//! The screen, or one window, as a film: for calls and for recorders. Over `ext_image_copy_capture_v1`, the standard
//! for it.
//!
//! No app gets at this by itself. It asks the portal, the panel asks the person, and only then a program that passes
//! the film on comes in over a line of its own (`ryo_desk_v1.film`). On that line there is just the one thing the person
//! chose (`Sight`), and nothing else of the desktop.
//!
//! The filmer gives us a buffer and gets it back with a picture once something is new. What was new while it had no
//! buffer for us isn't lost: it is in the next one. For a film of the screen nothing is drawn twice, the card copies
//! what changed out of the picture it made for the monitor. A window is drawn by itself, so nobody sees what lies
//! over it, and it may be on another workspace or put away.
//!
//! The mouse pointer is drawn into a film, or the filmer gets it by itself (`Pointer`): where it is, and a small film of
//! what it looks like. Browsers want it like that in a call.
//!
//! The picture for the monitor always goes first, and nobody ever waits for the card here: a picture is handed over
//! when its fence is done.

const std = @import("std");
const zui = @import("zui");
const sys = zui.os.sys;
const wl = zui.wl;
const p = wl.protocol;
const more = @import("more");
const linux = std.os.linux;
const Allocator = std.mem.Allocator;
const Client = @import("client.zig").Client;
const Server = @import("server.zig").Server;
const Window = @import("window.zig").Window;
const Request = @import("wire.zig").Request;
const op = @import("wire.zig").op;
const Rect = @import("region.zig").Rect;
const Region = @import("region.zig").Region;
const Painter = @import("paint.zig").Painter;
const objects = @import("objects.zig");
const card_mod = @import("card.zig");
const Card = card_mod.Card;
const Scene = @import("scene.zig").Scene;
const drm = @import("drm.zig");
const sync = @import("sync.zig");

const Manager = more.ext_image_copy_capture_manager_v1;
const Session = more.ext_image_copy_capture_session_v1;
const Picture = more.ext_image_copy_capture_frame_v1;
const Alone = more.ext_image_copy_capture_cursor_session_v1;
const Screens = more.ext_output_image_capture_source_manager_v1;
const Windows = more.ext_foreign_toplevel_image_capture_source_manager_v1;
const Listed = more.ext_foreign_toplevel_list_v1;
const Handle = more.ext_foreign_toplevel_handle_v1;

/// The one thing that a program may film.
pub const Sight = union(enum) {
    screen,
    /// `Window.number`.
    window: u32,
};

/// The most films at once: far more than anybody has calls.
const most = 32;
/// More kinds of memory for a picture than this are left out: a message has only so much room.
const most_modifiers = 400;
/// The best known one, and the only one everybody can read.
const format = drm.format.xrgb8888;

/// Whether an app that sees this gets a global. Null: that isn't decided here.
pub fn offers(sees: ?Sight, interface: *const wl.Interface) ?bool {
    const sight = sees orelse {
        for ([_]*const wl.Interface{ &Manager.interface, &Screens.interface, &Windows.interface, &Listed.interface }) |i| if (interface == i) return false;
        return null;
    };
    for ([_]*const wl.Interface{ &Manager.interface, &p.wl_shm.interface, &p.wl_seat.interface, &more.zwp_linux_dmabuf_v1.interface }) |i| if (interface == i) return true;
    return switch (sight) {
        .screen => interface == &p.wl_output.interface or interface == &Screens.interface,
        .window => interface == &Listed.interface or interface == &Windows.interface,
    };
}

pub const Films = struct {
    all: std.ArrayList(*Film) = .empty,
    pointers: std.ArrayList(*Pointer) = .empty,
    /// Let in with the next turn: while the apps have theirs, no other may come.
    coming: std.ArrayList(struct { fd: sys.fd_t, sight: Sight }) = .empty,

    pub fn deinit(q: *Films, gpa: Allocator) void {
        std.debug.assert(q.all.items.len == 0);
        std.debug.assert(q.pointers.items.len == 0);
        q.all.deinit(gpa);
        q.pointers.deinit(gpa);
        for (q.coming.items) |x| sys.close(x.fd);
        q.coming.deinit(gpa);
    }

    /// Takes the socket: whoever is at its other end may film this.
    pub fn invite(q: *Films, v: *Server, fd: sys.fd_t, sight: Sight) Allocator.Error!void {
        q.coming.append(v.gpa, .{ .fd = fd, .sight = sight }) catch |err| {
            sys.close(fd);
            return err;
        };
    }

    /// Whether somebody films this window.
    pub fn shows(q: *const Films, w: *const Window) bool {
        for (q.all.items) |f| if (!f.stopped and f.pointer != .alone and f.sight == .window and f.sight.window == w.number) return true;
        return false;
    }

    /// The beginning of a turn: who was invited comes in, and what is drawn goes out.
    pub fn settle(q: *Films, v: *Server) void {
        for (q.coming.items) |x| {
            const c = v.connect(x.fd) catch continue;
            c.sees = x.sight;
        }
        q.coming.clearRetainingCapacity();
        for (q.all.items) |f| if (f.frame) |x| if (x.state == .drawn) {
            if (x.fence) |fd| if (!sync.done(fd)) continue;
            x.handBack(v);
        };
    }

    /// Adds what is waited for to `fds`.
    pub fn polls(q: *const Films, gpa: Allocator, fds: *std.ArrayList(linux.pollfd)) Allocator.Error!void {
        for (q.all.items) |f| if (f.frame) |x| if (x.fence) |fd| try fds.append(gpa, .{ .fd = fd, .events = linux.POLL.IN, .revents = 0 });
    }

    /// The screen was drawn: what is new in it is new in the films too.
    pub fn look(q: *Films, v: *Server) void {
        for (q.pointers.items) |x| x.look(v) catch return x.client.conn.outOfMemory();
        for (q.all.items) |f| f.look(v, true) catch |err| f.trouble(v, err);
    }

    /// Draws the pictures that were asked for, if there is anything new. After the one for the monitor is on its way.
    pub fn work(q: *Films, v: *Server) void {
        for (q.all.items) |f| f.work(v) catch |err| f.trouble(v, err);
    }

    /// The window is about to go.
    pub fn gone(q: *Films, v: *Server, w: *Window) void {
        for (q.all.items) |f| if (f.sight == .window and f.sight.window == w.number) f.stop();
        for (v.clients.items) |c| if (c.sees) |sight| if (sight == .window and sight.window == w.number) {
            for (c.conn.own.items, 0..) |o, i| if (o.interface == &Handle.interface) c.conn.send(Handle, wl.server_start + @as(u32, @intCast(i)), .{ .closed = .{} });
        };
    }

    /// The card started again: all that was in it is gone.
    pub fn crashed(q: *Films, v: *Server) void {
        for (q.all.items) |f| {
            f.dropShot(v);
            f.renew() catch f.client.conn.outOfMemory();
        }
    }
};

fn windowOf(v: *Server, sight: Sight) ?*Window {
    if (sight == .window) for (v.windows.items) |w| if (w.number == sight.window) return w;
    return null;
}

/// The pointer as it is over this. Null: it is somewhere else, hidden, or in the picture already.
fn pointerOver(v: *Server, sight: Sight) Allocator.Error!?card_mod.Cursor {
    var at = [2]i32{ @intFromFloat(v.pointer[0]), @intFromFloat(v.pointer[1]) };
    switch (sight) {
        // A monitor without a layer for the pointer has it in its picture, and so in every film.
        .screen => if (v.screen.card) |card| if (card.cursor != null) return null,
        .window => {
            const w = windowOf(v, sight) orelse return null;
            const units = v.pointerUnits();
            const on = switch (v.under(units[0], units[1]) orelse return null) {
                .app => |hit| hit.surface.topWindow() orelse return null,
                .ours => |o| o.window,
            };
            if (on != w) return null;
            const area = Scene.areaOf(v, w);
            at = .{ at[0] - area.x0, at[1] - area.y0 };
        },
    }
    const image = try v.cursorImage() orelse return null;
    return .{ .image = image, .version = v.focus.cursor_version, .x = at[0], .y = at[1] };
}

/// The mouse pointer for filmers that draw it themselves: a `ext_image_copy_capture_cursor_session_v1`.
pub const Pointer = struct {
    client: *Client,
    id: u32,
    sight: Sight,
    /// Where the filmer thinks it is. Null: not over what is filmed.
    at: ?[2]i32 = null,
    /// What it looks like.
    film: ?*Film = null,
    asked: bool = false,

    pub fn destroy(x: *Pointer) void {
        const v = x.client.server;
        if (x.film) |f| {
            f.by = null;
            f.stop();
        }
        if (std.mem.findScalar(*Pointer, v.films.pointers.items, x)) |i| _ = v.films.pointers.orderedRemove(i);
        v.gpa.destroy(x);
    }

    fn look(x: *Pointer, v: *Server) Allocator.Error!void {
        const conn = &x.client.conn;
        const c = try pointerOver(v, x.sight) orelse {
            if (x.at != null) conn.send(Alone, x.id, .{ .leave = .{} });
            x.at = null;
            return;
        };
        const at = [2]i32{ c.x, c.y };
        if (x.at == null) conn.send(Alone, x.id, .{ .enter = .{} });
        if (x.at == null or !std.meta.eql(x.at.?, at)) conn.send(Alone, x.id, .{ .position = .{ .x = at[0], .y = at[1] } });
        x.at = at;
    }
};

/// One film: a `ext_image_copy_capture_session_v1`.
pub const Film = struct {
    client: *Client,
    id: u32,
    sight: Sight,
    /// The mouse pointer isn't in it, is drawn into it, or is all there is in it.
    pointer: enum { out, in, alone },
    /// Whose looks these are, if it is alone.
    by: ?*Pointer = null,
    tip: [2]i32 = .{ 0, 0 },
    /// The window is gone.
    stopped: bool = false,
    /// Its size, and for a window what is in it. Null while there is nothing to see yet.
    painter: ?Painter = null,
    /// What is new since the last picture was handed over.
    behind: Region = .{},
    /// Where the pointer is in it, and which one that is.
    arrow: Rect = .{},
    arrow_version: ?u64 = null,
    /// For filmers that can't use pictures in the card: what they have, and how it gets from there into memory.
    shot: ?card_mod.Shot = null,
    print: card_mod.Print = .{},
    frame: ?*Frame = null,

    pub fn destroy(f: *Film) void {
        const v = f.client.server;
        const gpa = v.gpa;
        if (f.by) |x| x.film = null;
        if (f.frame) |x| {
            if (x.state != .done) x.fail(Picture.FailureReason.stopped);
            x.film = null;
        }
        if (std.mem.findScalar(*Film, v.films.all.items, f)) |i| _ = v.films.all.orderedRemove(i);
        f.dropShot(v);
        if (f.painter) |*it| it.deinit();
        f.behind.deinit(gpa);
        if (windowOf(v, f.sight)) |w| if (!v.visible(w)) w.tell();
        gpa.destroy(f);
    }

    fn dropShot(f: *Film, v: *Server) void {
        if (f.shot) |*s| s.deinit();
        f.shot = null;
        if (v.screen.card) |card| card.dropPrint(&f.print);
    }

    fn stop(f: *Film) void {
        if (f.stopped) return;
        f.stopped = true;
        f.client.conn.send(Session, f.id, .{ .stopped = .{} });
        if (f.frame) |x| if (x.state == .asked) x.fail(Picture.FailureReason.stopped);
    }

    fn trouble(f: *Film, v: *Server, err: card_mod.Error) void {
        if (err == error.OutOfMemory) return f.client.conn.outOfMemory();
        if (f.frame) |x| if (x.state == .asked) x.fail(Picture.FailureReason.unknown);
        // If the card crashed, the next picture of the screen finds out and starts it again.
        if (err == error.Lost) v.changed();
    }

    /// All of it is new.
    fn renew(f: *Film) Allocator.Error!void {
        const painter = if (f.painter) |*it| it else return;
        try f.behind.add(f.client.gpa(), painter.bounds());
    }

    /// It has this size from now on. The filmer is told, and makes other buffers.
    fn fit(f: *Film, v: *Server, size: [2]u32) Allocator.Error!void {
        if (f.painter) |*it| if (it.width == size[0] and it.height == size[1] and it.list.scale == v.screen.scale) return;
        const painter: Painter = try .init(v.gpa, size[0], size[1], v.screen.scale, v.screen.painter.background, f.ofCard(v) == null);
        if (f.painter) |*it| it.deinit();
        f.painter = painter;
        f.dropShot(v);
        f.arrow = .{};
        f.arrow_version = null;
        f.behind.clear();
        try f.renew();
        const conn = &f.client.conn;
        const alone = f.pointer == .alone;
        conn.send(Session, f.id, .{ .shm_format = .{ .format = if (alone) p.wl_shm.Format.argb8888 else p.wl_shm.Format.xrgb8888 } });
        if (v.formats >= 0 and !alone) {
            const card = v.screen.card.?;
            conn.send(Session, f.id, .{ .dmabuf_device = .{ .device = .{ .bytes = std.mem.asBytes(&card.number) } } });
            var modifiers: [most_modifiers]u64 = undefined;
            var n: usize = 0;
            for (card.formats.items) |x| if (x.fourcc == format and n < modifiers.len) {
                modifiers[n] = x.modifier;
                n += 1;
            };
            if (n > 0) conn.send(Session, f.id, .{ .dmabuf_format = .{ .format = format, .modifiers = .{ .bytes = std.mem.sliceAsBytes(modifiers[0..n]) } } });
        }
        conn.send(Session, f.id, .{ .buffer_size = .{ .width = size[0], .height = size[1] } });
        conn.send(Session, f.id, .{ .done = .{} });
    }

    /// Finds what is new. `drew`: the screen has just been drawn.
    fn look(f: *Film, v: *Server, drew: bool) card_mod.Error!void {
        if (f.stopped) return;
        const gpa = v.gpa;
        if (f.pointer == .alone) {
            const c = try pointerOver(v, f.sight) orelse return;
            try f.fit(v, .{ c.image.width, c.image.height });
            if (f.arrow_version == c.version) return;
            f.arrow_version = c.version;
            f.tip = c.image.tip;
            @memcpy(f.painter.?.pixels, c.image.pixels);
            return f.renew();
        }
        switch (f.sight) {
            .screen => {
                try f.fit(v, .{ v.screen.width, v.screen.height });
                if (drew) for (v.screen.painter.damage.rects()) |r| try f.behind.add(gpa, r);
            },
            .window => {
                // Nobody sees it, and it goes on after that. The screen's own film shows the lock.
                if (v.lock.on) return;
                const w = windowOf(v, f.sight) orelse return f.stop();
                const area = Scene.areaOf(v, w);
                if (area.empty()) return;
                // While a hand pulls at it the film stays as large as it was: a new size for each step would be a new
                // start for everybody who watches.
                if (f.painter == null or !v.focus.pulls(w)) try f.fit(v, .{ @intCast(area.width()), @intCast(area.height()) });
                const painter = &f.painter.?;
                try v.scene.addFilmed(v, w, area, painter.begin());
                try painter.look();
                for (painter.damage.rects()) |r| try f.behind.add(gpa, r);
            },
        }
        try f.follow(v);
        f.behind.roughen(64);
    }

    /// The pointer moves over it, and leaves the place where it was.
    fn follow(f: *Film, v: *Server) Allocator.Error!void {
        const all = f.painter.?.bounds();
        const now: Rect = if (try f.pointerIn(v)) |*c| c.rect().intersect(all) else .{};
        if (std.meta.eql(now, f.arrow) and f.arrow_version == v.focus.cursor_version) return;
        try f.behind.add(v.gpa, f.arrow);
        try f.behind.add(v.gpa, now);
        f.arrow = now;
        f.arrow_version = v.focus.cursor_version;
    }

    /// The pointer as it is to be drawn over the film.
    fn pointerIn(f: *const Film, v: *Server) Allocator.Error!?card_mod.Cursor {
        return if (f.pointer == .in) pointerOver(v, f.sight) else null;
    }

    fn work(f: *Film, v: *Server) card_mod.Error!void {
        const x = f.frame orelse return;
        if (x.state != .asked) return;
        if (f.stopped) return x.fail(Picture.FailureReason.stopped);
        // Nobody hears where it clicks while it is somewhere else.
        if (f.by) |by| if (by.at == null) return;
        if (f.painter == null or f.behind.empty() or (f.sight == .window and v.lock.on)) return;
        if (f.sight == .screen) if (v.screen.card) |card| if (!card.shows()) return;
        // Something may have come after the screen was drawn. It is in this picture whole, or not at all.
        try f.look(v, false);
        if (f.stopped) return;
        const painter = &f.painter.?;
        const b = x.buffer.?;
        if (b.width != painter.width or b.height != painter.height or f.pointer == .alone and b.from != .memory) return x.fail(Picture.FailureReason.buffer_constraints);
        const cursor = try f.pointerIn(v);
        // The pointer is drawn whole, or not at all.
        if (touches(&f.behind, f.arrow) or touches(&x.old, f.arrow)) try f.behind.add(v.gpa, f.arrow);
        for (f.behind.rects()) |r| try x.old.add(v.gpa, r);
        const over = if (cursor) |*c| (if (touches(&f.behind, f.arrow)) c else null) else null;
        x.fence = if (f.ofCard(v)) |card| try f.draw(v, card, x, over) else by: {
            if (f.pointer == .alone) {} else if (f.sight == .screen) painter.copyFrom(&v.screen.painter, &f.behind) else try painter.redraw(&f.behind);
            if (over) |c| painter.stamp(c.image, c.rect());
            try write(b, x.rows(), painter.pixels[@as(usize, @intCast(x.rows().y0)) * painter.width ..], true);
            break :by null;
        };
        x.at = v.scene.now;
        x.state = .drawn;
        // What was new is in this picture; from here on something else is.
        std.mem.swap(Region, &x.new, &f.behind);
        f.behind.clear();
        if (x.fence == null) x.handBack(v);
    }

    /// The card that draws it. What the pointer looks like is in memory already.
    fn ofCard(f: *const Film, v: *Server) ?*Card {
        return if (f.pointer == .alone) null else v.screen.card;
    }

    /// Lets the card draw it.
    fn draw(f: *Film, v: *Server, card: *Card, x: *Frame, over: ?*const card_mod.Cursor) card_mod.Error!?sys.fd_t {
        const painter = &f.painter.?;
        const b = x.buffer.?;
        const direct = b.from == .card;
        // The filmer's own buffer is behind in what it said, ours only in what is new.
        const area = if (direct) &x.old else &f.behind;
        if (!direct and (f.shot == null or !f.shot.?.usable())) {
            f.dropShot(v);
            try f.renew();
            try x.old.add(v.gpa, painter.bounds());
            f.shot = try card.makeShot(painter.width, painter.height, false);
        }
        // It misses what goes straight into the filmer's.
        if (direct and f.shot != null) f.dropShot(v);
        const framebuffer = if (direct) try card.openBuffer(b) else f.shot.?.framebuffer;
        defer if (direct) card.f.glDeleteFramebuffers(1, &framebuffer);
        if (f.sight == .screen) card.copyShown(framebuffer, area) else try card.sheet(framebuffer, painter, area);
        if (over) |c| try card.stamp(c);
        if (!direct) try card.print(&f.print, framebuffer, x.rows());
        return card.finishFilm();
    }
};

fn touches(g: *const Region, r: Rect) bool {
    for (g.rects()) |x| if (!x.intersect(r).empty()) return true;
    return false;
}

/// Writes rows of pixels into an app's memory: `pixels` begins with the first of `r`, which is as wide as the buffer.
/// Never mapped, for the reason `Pool` gives.
fn write(b: *const objects.Buffer, r: Rect, pixels: []const u32, blue_first: bool) card_mod.Error!void {
    const m = b.from.memory;
    const rows: usize = @intCast(r.height());
    const at = m.offset + @as(usize, @intCast(r.y0)) * m.stride;
    const joined = m.stride == b.width * 4;
    const len = if (joined) rows * b.width else b.width;
    for (0..if (joined) 1 else rows) |i| try writePixels(m.pool.fd, at + i * m.stride, pixels[i * b.width ..][0..len], blue_first);
}

/// What the card printed, into a file in memory, blue first. Faster than through a mapping: a new one has to be made page by
/// page, and is filled with nothing before.
pub fn writePixels(fd: sys.fd_t, to: usize, pixels: []const u32, blue_first: bool) card_mod.Error!void {
    if (blue_first) return writeAll(fd, std.mem.sliceAsBytes(pixels), to);
    var some: [4096]u32 = undefined;
    var done: usize = 0;
    while (done < pixels.len) {
        const part = some[0..@min(some.len, pixels.len - done)];
        for (part, pixels[done..][0..part.len]) |*d, s| d.* = s & 0xff00ff00 | (s >> 16 & 0xff) | (s & 0xff) << 16;
        try writeAll(fd, std.mem.sliceAsBytes(part), to + done * 4);
        done += part.len;
    }
}

fn writeAll(fd: sys.fd_t, bytes: []const u8, to: usize) card_mod.Error!void {
    var at: usize = 0;
    while (at < bytes.len) {
        const got = sys.check(linux.pwrite(fd, bytes[at..].ptr, bytes.len - at, @intCast(to + at))) catch |err| switch (err) {
            error.Interrupted => continue,
            else => return error.Refused,
        };
        if (got == 0) return error.Refused;
        at += got;
    }
}

/// One picture of a film: a `ext_image_copy_capture_frame_v1`.
pub const Frame = struct {
    client: *Client,
    id: u32,
    film: ?*Film,
    buffer: ?*objects.Buffer = null,
    state: enum { open, asked, drawn, done } = .open,
    /// Where the buffer is behind: what the filmer said, and what is new.
    old: Region = .{},
    /// What is new in it.
    new: Region = .{},
    /// When the card is done with it.
    fence: ?sys.fd_t = null,
    /// When it was seen.
    at: u64 = 0,

    pub fn destroy(x: *Frame) void {
        const gpa = x.client.gpa();
        if (x.film) |f| {
            f.frame = null;
            // It never got there.
            if (x.state == .drawn) for (x.new.rects()) |r| f.behind.add(gpa, r) catch x.client.conn.outOfMemory();
        }
        if (x.fence) |fd| sys.close(fd);
        if (x.buffer) |b| b.unref();
        x.old.deinit(gpa);
        x.new.deinit(gpa);
        gpa.destroy(x);
    }

    fn fail(x: *Frame, reason: u32) void {
        x.state = .done;
        x.client.conn.send(Picture, x.id, .{ .failed = .{ .reason = reason } });
    }

    /// Whole rows, so they go in one piece.
    fn rows(x: *const Frame) Rect {
        const r = x.old.bounds();
        return .{ .x0 = 0, .y0 = r.y0, .x1 = @intCast(x.buffer.?.width), .y1 = r.y1 };
    }

    /// It is drawn: the filmer may have it.
    fn handBack(x: *Frame, v: *Server) void {
        const f = x.film.?;
        if (x.fence) |fd| sys.close(fd);
        x.fence = null;
        const b = x.buffer.?;
        if (f.ofCard(v)) |card| if (b.from == .memory) {
            const r = x.rows();
            const good = if (card.printed(&f.print, r.area())) |pixels| good: {
                defer card.putAway();
                write(b, r, pixels, card.blue_first) catch break :good false;
                break :good true;
            } else false;
            if (!good) {
                for (x.new.rects()) |one| f.behind.add(v.gpa, one) catch return f.client.conn.outOfMemory();
                return x.fail(Picture.FailureReason.unknown);
            }
        };
        x.state = .done;
        const conn = &x.client.conn;
        // Where it clicks counts from this picture on.
        if (f.by) |by| if (by.at != null) conn.send(Alone, by.id, .{ .hotspot = .{ .x = f.tip[0], .y = f.tip[1] } });
        conn.send(Picture, x.id, .{ .transform = .{ .transform = p.wl_output.Transform.normal } });
        for (x.new.rects()) |r| conn.send(Picture, x.id, .{ .damage = .{ .x = r.x0, .y = r.y0, .width = r.width(), .height = r.height() } });
        const seconds = x.at / std.time.ns_per_s;
        conn.send(Picture, x.id, .{ .presentation_time = .{ .tv_sec_hi = @truncate(seconds >> 32), .tv_sec_lo = @truncate(seconds), .tv_nsec = @intCast(x.at % std.time.ns_per_s) } });
        conn.send(Picture, x.id, .{ .ready = .{} });
    }
};

// ── what a filmer asks for ───────────────────────────────────────────────────────────────────

/// The list of windows, with the one there is.
pub fn tellWindow(c: *Client, id: u32) void {
    const w = windowOf(c.server, c.sees.?) orelse return;
    const conn = &c.conn;
    const handle = conn.create(&Handle.interface, 1, .none) orelse return conn.outOfMemory();
    conn.send(Listed, id, .{ .toplevel = .{ .toplevel = handle } });
    var buf: [32]u8 = undefined;
    conn.send(Handle, handle, .{ .identifier = .{ .identifier = std.fmt.bufPrint(&buf, "ryo-{d}", .{w.number}) catch unreachable } });
    conn.send(Handle, handle, .{ .title = .{ .title = w.title[0..@min(w.title.len, 1024)] } });
    conn.send(Handle, handle, .{ .app_id = .{ .app_id = w.app_id[0..@min(w.app_id.len, 1024)] } });
    conn.send(Handle, handle, .{ .done = .{} });
}

pub fn onList(c: *Client, r: *Request) Allocator.Error!void {
    if (r.opcode == op(Listed, "stop")) c.conn.send(Listed, r.id, .{ .finished = .{} });
}

pub fn onManager(c: *Client, r: *Request) Allocator.Error!void {
    if (r.opcode == op(Manager, "create_pointer_cursor_session")) return newPointer(c, r);
    if (r.opcode != op(Manager, "create_session")) return;
    if (r.uint(2) & ~@as(u32, Manager.Options.paint_cursors) != 0) return c.conn.fail(r.id, Manager.Error.invalid_option, "options {x}", .{r.uint(2)});
    const v = c.server;
    // Whatever the source is called, there is only one.
    const f = try begin(.{ .client = c, .id = r.newId(0), .sight = c.sees.?, .pointer = if (r.uint(2) & Manager.Options.paint_cursors != 0) .in else .out }) orelse return;
    if (windowOf(v, f.sight)) |w| if (!v.visible(w)) {
        // It draws again, though nobody sees it here.
        w.tell();
        v.changed();
    };
    f.look(v, false) catch |err| f.trouble(v, err);
}

fn begin(film: Film) Allocator.Error!?*Film {
    const c = film.client;
    const v = c.server;
    if (v.films.all.items.len == most) {
        c.conn.outOfMemory();
        return null;
    }
    try v.films.all.ensureUnusedCapacity(v.gpa, 1);
    const f = try v.gpa.create(Film);
    f.* = film;
    v.films.all.appendAssumeCapacity(f);
    c.conn.setData(f.id, .{ .film = f });
    return f;
}

/// Its `wl_pointer` only says which mouse, and there is one.
fn newPointer(c: *Client, r: *Request) Allocator.Error!void {
    const v = c.server;
    if (v.films.pointers.items.len == most) return c.conn.outOfMemory();
    try v.films.pointers.ensureUnusedCapacity(v.gpa, 1);
    const x = try v.gpa.create(Pointer);
    x.* = .{ .client = c, .id = r.newId(0), .sight = c.sees.? };
    v.films.pointers.appendAssumeCapacity(x);
    c.conn.setData(x.id, .{ .pointer = x });
    try x.look(v);
}

pub fn onPointer(c: *Client, r: *Request) Allocator.Error!void {
    const x = r.data.pointer;
    if (r.opcode == op(Alone, "destroy")) return x.destroy();
    if (x.asked) return c.conn.fail(r.id, Alone.Error.duplicate_session, "it has its film already", .{});
    x.asked = true;
    x.film = try begin(.{ .client = c, .id = r.newId(0), .sight = x.sight, .pointer = .alone, .by = x }) orelse return;
    x.film.?.look(c.server, false) catch |err| x.film.?.trouble(c.server, err);
}

pub fn onFilm(c: *Client, r: *Request) Allocator.Error!void {
    const f = r.data.film;
    if (r.opcode == op(Session, "destroy")) return f.destroy();
    if (f.frame != null) return c.conn.fail(r.id, Session.Error.duplicate_frame, "the last picture is still there", .{});
    const x = try c.gpa().create(Frame);
    x.* = .{ .client = c, .id = r.newId(0), .film = f };
    f.frame = x;
    c.conn.setData(x.id, .{ .frame = x });
}

pub fn onFrame(c: *Client, r: *Request) Allocator.Error!void {
    const E = Picture.Error;
    const x = r.data.frame;
    if (r.opcode == op(Picture, "destroy")) return x.destroy();
    if (x.state != .open) return c.conn.fail(r.id, E.already_captured, "it was asked for already", .{});
    switch (r.opcode) {
        op(Picture, "attach_buffer") => {
            const o = c.conn.get(r.object(0)).?;
            if (x.buffer) |b| b.unref();
            x.buffer = o.data.buffer;
            x.buffer.?.refs += 1;
        },
        op(Picture, "damage_buffer") => {
            if (r.int(0) < 0 or r.int(1) < 0 or r.int(2) <= 0 or r.int(3) <= 0) return c.conn.fail(r.id, E.invalid_buffer_damage, "{d}, {d}, {d} by {d}", .{ r.int(0), r.int(1), r.int(2), r.int(3) });
            try x.old.add(c.gpa(), .of(r.int(0), r.int(1), r.int(2), r.int(3)));
            x.old.roughen(64);
        },
        op(Picture, "capture") => {
            const b = x.buffer orelse return c.conn.fail(r.id, E.no_buffer, "there is no buffer to draw into", .{});
            const f = x.film orelse return x.fail(Picture.FailureReason.stopped);
            if (f.stopped) return x.fail(Picture.FailureReason.stopped);
            // No more than there is.
            const all: Rect = .of(0, 0, @intCast(b.width), @intCast(b.height));
            for (x.old.list.items) |*one| one.* = one.intersect(all);
            var i = x.old.list.items.len;
            while (i > 0) {
                i -= 1;
                if (x.old.list.items[i].empty()) _ = x.old.list.swapRemove(i);
            }
            x.state = .asked;
        },
        else => {},
    }
}
