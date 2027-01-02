//! The screen as it was at one moment, for the program that takes screenshots (../protocols/ryo-still-v1.xml). At the press
//! of a key that program is started, with a socket of its own, and the next picture of the screen is kept for it. That is
//! all that is here: what is chosen in the picture, drawn on it and done with it is the program's. Only it can ask for this.
//!
//! While it chooses it has the mouse and the keys, and lies over everything. It could hang, and then nobody would get past
//! it: with Escape, and when it has to go, it must show that it is still there, or it is ended.

const std = @import("std");
const zui = @import("zui");
const sys = zui.os.sys;
const spawn = zui.os.spawn;
const wl = zui.wl;
const linux = std.os.linux;
const Allocator = std.mem.Allocator;
const S = @import("more").ryo_still_v1;
const Rect = @import("region.zig").Rect;
const Region = @import("region.zig").Region;
const paint = @import("paint.zig");
const Plate = @import("objects.zig").Plate;
const card_mod = @import("card.zig");
const Shot = card_mod.Shot;
const Server = @import("server.zig").Server;
const Client = @import("client.zig").Client;
const Request = @import("wire.zig").Request;
const Window = @import("window.zig").Window;
const toScreen = @import("scene.zig").toScreen;
const op = @import("wire.zig").op;
const writePixels = @import("film.zig").writePixels;
const panel = @import("panel.zig");

pub const Error = card_mod.Error;
pub const Way = enum(u32) { area = S.Way.area, window = S.Way.window, screen = S.Way.screen, colour = S.Way.colour };

const nothing_new: Region = .{};
/// So long it may take to begin, and to answer, in milliseconds.
const begins_within = 5000;
const answers_within = 2000;
/// So many may be there at a time. Those before the last one only wait until what they copied was read.
const most = 16;

/// What takes the pictures, and what it has to know.
pub const Program = struct {
    path: [*:0]const u8,
    environ: sys.Environ,
    display: []const u8,
    /// The same for X11 apps. Null: there are none here.
    older: ?[]const u8 = null,
};

const Child = struct { pid: spawn.pid_t, fd: sys.fd_t, client: ?*Client };

/// A window as it was, also where others lay over it.
const Pane = struct { number: u32, place: Rect, round: bool, in_use: bool, shot: ?Shot };

const Arrow = struct { pixels: []u32, size: [2]u32, at: [2]i32 };

/// What was on the screen. Empty: there is no picture of it.
const Kept = struct {
    size: [2]u32,
    shot: ?Shot = null,
    /// The same without a card.
    plate: ?Plate = null,
    arrow: ?Arrow = null,
    panes: std.ArrayList(Pane) = .empty,
    /// Its pixels, which the card brings into memory by itself while the program still starts. We don't wait for that, or the
    /// program would stand at a closed door.
    print: card_mod.Print = .{},
    printed: bool = false,
    given: bool = false,

    fn deinit(k: *Kept, gpa: Allocator) void {
        k.dropScreen(gpa);
        for (k.panes.items) |*q| if (q.shot) |*s| s.deinit();
        k.panes.deinit(gpa);
    }
    fn dropScreen(k: *Kept, gpa: Allocator) void {
        if (k.shot) |*s| {
            s.card.dropPrint(&k.print);
            s.deinit();
        }
        k.printed = false;
        k.shot = null;
        if (k.plate) |*q| q.deinit(gpa);
        k.plate = null;
        if (k.arrow) |a| gpa.free(a.pixels);
        k.arrow = null;
    }
};

pub const Still = struct {
    gpa: Allocator,
    /// Null: there is none, and the keys for it are the apps'.
    program: ?Program = null,
    children: std.ArrayList(Child) = .empty,

    /// The one that the moment is for. Null: nobody takes a picture just now.
    client: ?*Client = null,
    /// Its object. 0: it hasn't asked yet.
    id: u32 = 0,
    way: Way = .area,
    /// Nothing is asked, it is taken as it is, and the person goes on meanwhile.
    at_once: bool = false,
    /// The next picture of the screen is kept.
    wanted: bool = false,
    kept: ?Kept = null,
    /// It was told that it is over.
    over: bool = false,
    /// It has to have shown by then that it is there.
    until: ?u32 = null,
    /// Of the moment, in the lists of what is drawn.
    key: u64 = 0,

    pub fn deinit(s: *Still) void {
        s.drop();
        for (s.children.items) |c| sys.close(c.fd);
        s.children.deinit(s.gpa);
    }
    fn drop(s: *Still) void {
        if (s.kept) |*k| k.deinit(s.gpa);
        s.kept = null;
        s.wanted = false;
    }

    /// The person chooses: the mouse and the keys are for that alone.
    pub fn holds(s: *const Still) bool {
        return s.client != null and !s.at_once and !s.over;
    }
    /// What it shows meanwhile. Null: nothing yet.
    pub fn window(s: *const Still, v: *const Server) ?*Window {
        for (v.layers.items) |w| if (w.shown and w.surface.client == s.client) return w;
        return null;
    }

    /// The moment itself: that is what the screen shows while the person chooses, and the program draws only what lies over it.
    /// False: it isn't there, or not yet.
    pub fn collect(s: *Still, v: *Server, list: *paint.List) Allocator.Error!bool {
        if (!s.holds()) return false;
        const k = &(s.kept orelse return false);
        if (s.key == 0) s.key = v.nextKey();
        const o: paint.List.Own = .{ .key = s.key, .rect = .of(0, 0, @intCast(k.size[0]), @intCast(k.size[1])), .solid = true, .fresh = &nothing_new };
        if (k.shot) |*shot| try list.addShot(shot, o) else if (k.plate) |*q| try list.addPlate(q, o) else return false;
        return true;
    }

    // ── beginning and ending ─────────────────────────────────────────────────────────────────

    /// False: there is nobody to take the picture. `answer`: another app wants to know what comes of it, and reads it
    /// there; it is taken from the caller, and closed when nothing comes of it.
    pub fn begin(s: *Still, v: *Server, way: Way, at_once: bool, answer: ?sys.fd_t) bool {
        defer if (answer) |fd| sys.close(fd);
        const program = if (s.program) |*it| it else return false;
        if (v.lock.on) return true;
        if (s.client != null) {
            if (at_once or answer != null or !s.holds()) return true;
            s.way = way;
            if (s.id != 0) s.say(.{ .wanted = .{ .way = @backingInt(way), .at_once = 0 } });
            return true;
        }
        // A window in the hand, or a choice that is open, comes first.
        if (v.focus.drag != null or v.focus.walking != null or v.focus.killing) return true;
        s.start(v, program, answer) catch |err| {
            if (v.log) |log| log(switch (err) {
                error.OutOfMemory => "no memory to start the program for pictures of the screen",
                else => "the program for pictures of the screen didn't start",
            });
            return true;
        };
        s.way = way;
        s.at_once = at_once;
        s.over = false;
        s.until = v.time +% begins_within;
        s.wanted = true;
        // Also when nothing is new on it.
        v.changed();
        return true;
    }

    fn start(s: *Still, v: *Server, program: *const Program, answer: ?sys.fd_t) !void {
        if (s.children.items.len >= most) return error.TooMany;
        try s.children.ensureUnusedCapacity(s.gpa, 1);
        const pair = try sys.socketPair();
        defer sys.close(pair[1]);
        const c = try v.connect(pair[0]);
        errdefer c.conn.ended = true;
        var number: [16]u8 = undefined;
        var own: [5]spawn.Var = undefined;
        const args: []const [*:0]const u8 = if (answer == null) &.{program.path} else &.{ program.path, "--answer" };
        // AFTER ZUI 0.5.0: this takes 4 to 12 ms, as fork copies the lists of all our memory. zui's newer `spawn` doesn't.
        const pid = try spawn.spawn(program.path, args, .{
            .environ = program.environ,
            .stdout = answer orelse 1,
            .stderr = 2,
            .own_group = true,
            .remove = &.{ "DISPLAY", "WAYLAND_DISPLAY", "WAYLAND_SOCKET" },
            .set = panel.toUs(&own, &number, program.display, pair[1], program.older),
            .keep = &.{pair[1]},
        });
        errdefer {
            spawn.signalGroup(pid, .KILL);
            _ = spawn.wait(pid) catch {};
        }
        s.children.appendAssumeCapacity(.{ .pid = pid, .fd = try spawn.exitFd(pid), .client = c });
        c.is_still = true;
        s.client = c;
        s.id = 0;
    }

    /// The screen is locked, dark, or another one: it is off, whatever was chosen.
    pub fn end(s: *Still, v: *Server) void {
        if (s.client == null or s.over) return;
        const held = s.holds();
        s.drop();
        s.over = true;
        // One that hasn't asked yet hears it then.
        if (s.id != 0) s.say(.{ .over = .{} });
        s.until = v.time +% @as(u32, if (s.id == 0) begins_within else answers_within);
        if (held) v.focus.captureEnded(v);
        v.changed();
    }

    /// Nothing more of the moment is needed, or nobody is there any more who would.
    fn forget(s: *Still, v: *Server) void {
        const held = s.holds();
        s.drop();
        s.client = null;
        s.id = 0;
        s.until = null;
        if (held) v.focus.captureEnded(v);
        v.changed();
    }
    pub fn gone(s: *Still, c: *Client) void {
        for (s.children.items) |*q| if (q.client == c) {
            q.client = null;
        };
        if (s.client == c) s.forget(c.server);
    }

    /// Escape: it goes by itself, if it is well.
    pub fn ask(s: *Still, v: *Server) void {
        if (s.id == 0 or s.until != null) return;
        s.say(.{ .asks = .{} });
        s.until = v.time +% answers_within;
    }
    pub fn due(s: *const Still, now: u32) ?u32 {
        const left = (s.until orelse return null) -% now;
        return if (left > 1 << 31) 0 else left;
    }
    /// It hangs: it is ended, and the desktop is there again.
    pub fn work(s: *Still, v: *Server) void {
        if (s.due(v.time) != 0) return;
        const c = s.client.?;
        for (s.children.items) |q| if (q.client == c) spawn.signalGroup(q.pid, .KILL);
        c.conn.ended = true;
        if (v.log) |log| log("the program for pictures of the screen hung, and was ended");
        s.forget(v);
    }

    /// For the loop: when one of them ends.
    pub fn polls(s: *const Still, gpa: Allocator, fds: *std.ArrayList(linux.pollfd)) Allocator.Error!void {
        for (s.children.items) |c| try fds.append(gpa, .{ .fd = c.fd, .events = linux.POLL.IN, .revents = 0 });
    }
    /// The same descriptors, asked. True: one didn't end well.
    pub fn heard(s: *Still, fds: []const linux.pollfd) bool {
        var bad = false;
        var i = fds.len;
        while (i > 0) {
            i -= 1;
            if (fds[i].revents == 0) continue;
            const c = s.children.orderedRemove(i);
            sys.close(c.fd);
            const exit = spawn.wait(c.pid) catch continue;
            bad = bad or !exit.success();
        }
        return bad;
    }

    // ── the moment ───────────────────────────────────────────────────────────────────────────

    /// The picture of the screen that was waited for was drawn just now: this is it.
    pub fn drew(s: *Still, v: *Server) void {
        if (!s.wanted) return;
        s.wanted = false;
        s.keep(v) catch |err| {
            if (s.kept) |*k| k.deinit(s.gpa);
            // Empty: it is told that there is none.
            s.kept = .{ .size = .{ 0, 0 } };
            if (v.log) |log| log(if (err == error.OutOfMemory) "no memory for a picture of the screen" else "the graphics card gave no picture of the screen");
        };
        if (s.holds()) {
            // It is all in the picture now, and doesn't come back.
            v.focus.captureBegan(v);
            if (v.shell) |*shell| shell.pressed(null);
        }
        if (s.id != 0) s.give(v);
    }

    fn keep(s: *Still, v: *Server) Error!void {
        const painter = &v.screen.painter;
        const all = painter.bounds();
        s.kept = .{ .size = .{ @intCast(all.width()), @intCast(all.height()) } };
        const k = &s.kept.?;
        if (v.screen.card) |card| {
            k.shot = try card.makeShot(k.size[0], k.size[1], false);
            const shot = &k.shot.?;
            try card.shootOn(shot, &painter.list, all, true, painter.background | 0xff000000);
            // Nothing of the screen is see-through, whatever was drawn.
            card.close(shot.framebuffer);
            // Without it the pixels are fetched when they are asked for.
            if (card.print(&k.print, shot.framebuffer, all)) k.printed = true else |_| {}
            card.begin();
        } else {
            k.plate = try .init(s.gpa, &v.scene.pen.total, k.size[0], k.size[1], true);
            k.plate.?.fresh.clear();
            for (k.plate.?.picture.pixels, painter.pixels) |*to, pixel| to.* = pixel | 0xff000000;
        }
        if (try v.cursorImage()) |image| k.arrow = .{
            .pixels = try s.gpa.dupe(u32, image.pixels),
            .size = .{ image.width, image.height },
            .at = .{ @as(i32, @intFromFloat(v.pointer[0])) - image.tip[0], @as(i32, @intFromFloat(v.pointer[1])) - image.tip[1] },
        };
        for (v.windows.items) |w| if (v.visible(w)) {
            try k.panes.ensureUnusedCapacity(s.gpa, 1);
            const f = try v.scene.portrait(v, w) orelse continue;
            k.panes.appendAssumeCapacity(.{ .number = w.number, .place = f.place, .round = f.round, .in_use = v.in_use == w, .shot = f.shot });
        };
    }

    /// Both are there, the moment and who wants it.
    fn give(s: *Still, v: *Server) void {
        const k = &(s.kept orelse return);
        s.until = null;
        s.say(.{ .wanted = .{ .way = @backingInt(s.way), .at_once = @intFromBool(s.at_once) } });
        if (k.size[0] > 0) {
            s.say(.{ .moment = .{ .width = k.size[0], .height = k.size[1], .scale = v.screen.scale } });
            const r = toScreen(v.yard(), v.screen.scale);
            s.say(.{ .room = .{ .x = r.x0, .y = r.y0, .width = r.width(), .height = r.height() } });
            if (k.arrow) |a| if (memoryWith(a.pixels)) |p| s.say(.{ .pointer = .{ .picture = p, .width = a.size[0], .height = a.size[1], .x = a.at[0], .y = a.at[1] } }) else |_| {};
            for (k.panes.items) |q| s.say(.{ .window = .{
                .number = q.number,
                .x = q.place.x0,
                .y = q.place.y0,
                .width = q.place.width(),
                .height = q.place.height(),
                .flags = @as(u32, if (q.in_use) S.Flags.in_use else 0) | @as(u32, if (q.round) S.Flags.round else 0),
            } });
        }
        s.say(.{ .done = .{} });
    }
    /// It asks for the pixels.
    fn giveScreen(s: *Still, v: *Server) void {
        const k = &(s.kept orelse return);
        defer if (!s.holds()) k.dropScreen(s.gpa);
        if (k.given or k.size[0] == 0) return s.say(.{ .no_screen = .{} });
        k.given = true;
        if (s.screenOf(v, k)) |fd| return s.say(.{ .screen = .{ .picture = fd } }) else |err| {
            if (v.log) |log| log(if (err == error.OutOfMemory) "no memory for a picture of the screen" else "the graphics card gave no picture of the screen");
            s.say(.{ .no_screen = .{} });
        }
    }
    fn screenOf(_: *Still, v: *Server, k: *Kept) Error!wl.Fd {
        const count = @as(usize, k.size[0]) * k.size[1];
        if (k.printed) if (v.screen.card) |card| if (card.printed(&k.print, count)) |pixels| {
            defer card.putAway();
            const fd = sys.sharedMemory("ryo-still", count * 4) catch return error.OutOfMemory;
            errdefer sys.close(fd);
            try writePixels(fd, 0, pixels, card.blue_first);
            return @fromBackingInt(fd);
        };
        var m: Memory = try .init(count);
        defer m.deinit();
        if (k.shot) |*shot| {
            try (v.screen.card orelse return error.Lost).readShot(shot, m.pixels());
        } else @memcpy(m.pixels(), k.plate.?.picture.pixels);
        // Nothing of the screen is see-through, whatever the card says.
        for (m.pixels()) |*pixel| pixel.* |= 0xff000000;
        return m.take();
    }

    fn say(s: *Still, event: S.Event) void {
        s.client.?.conn.send(S, s.id, event);
    }

    // ── what it asks ─────────────────────────────────────────────────────────────────────────

    /// It is there.
    pub fn bound(c: *Client, id: u32) void {
        const s = &c.server.still;
        // A second one of the same program gets nothing.
        if (s.client != c or s.id != 0) return;
        s.id = id;
        if (s.over) {
            s.say(.{ .over = .{} });
            s.until = c.server.time +% answers_within;
        } else s.give(c.server);
    }

    pub fn onStill(c: *Client, r: *Request) Allocator.Error!void {
        const v = c.server;
        const s = &v.still;
        if (s.client != c or s.id != r.id) return;
        if (r.opcode == op(S, "destroy")) return s.forget(v);
        if (r.opcode == op(S, "here") and !s.over) s.until = null;
        if (r.opcode == op(S, "screen")) return s.giveScreen(v);
        if (r.opcode != op(S, "picture")) return;
        const k = &(s.kept orelse return);
        for (k.panes.items) |*q| if (q.number == r.uint(0)) {
            if (q.shot != null) if (faceOf(v, q)) |fd| return s.say(.{ .picture = .{ .window = q.number, .picture = fd } }) else |_| {};
            return s.say(.{ .no_picture = .{ .window = q.number } });
        };
        // After the end its question may still have been on its way.
        if (!s.over) c.conn.fail(r.id, S.Error.no_window, "there was no window {d}", .{r.uint(0)});
    }
    /// Once it has it, the card needn't keep it.
    fn faceOf(v: *Server, q: *Pane) Error!wl.Fd {
        const shot = &q.shot.?;
        defer {
            shot.deinit();
            q.shot = null;
        }
        var m: Memory = try .init(@as(usize, shot.width) * shot.height);
        defer m.deinit();
        try (v.screen.card orelse return error.Lost).readShot(shot, m.pixels());
        return m.take();
    }
};

/// Pixels that another program can read.
const Memory = struct {
    fd: sys.fd_t,
    bytes: []align(std.heap.page_size_min) u8,

    fn init(count: usize) error{OutOfMemory}!Memory {
        const fd = sys.sharedMemory("ryo-still", count * 4) catch return error.OutOfMemory;
        errdefer sys.close(fd);
        return .{ .fd = fd, .bytes = sys.mapShared(fd, count * 4) catch return error.OutOfMemory };
    }
    fn deinit(m: *Memory) void {
        sys.unmap(m.bytes);
        if (m.fd >= 0) sys.close(m.fd);
    }
    fn pixels(m: *const Memory) []u32 {
        return std.mem.bytesAsSlice(u32, m.bytes);
    }
    /// The file alone, for somebody else.
    fn take(m: *Memory) wl.Fd {
        defer m.fd = -1;
        return @fromBackingInt(m.fd);
    }
};
fn memoryWith(pixels: []const u32) error{OutOfMemory}!wl.Fd {
    var m: Memory = try .init(pixels.len);
    defer m.deinit();
    @memcpy(m.pixels(), pixels);
    return m.take();
}
