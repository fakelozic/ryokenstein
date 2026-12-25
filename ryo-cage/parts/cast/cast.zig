//! ryo-cast: passes one film on to PipeWire, where apps that show the screen in a call, or record it, get it from.
//!
//! The panel asks the person, has the window program let this program in (`ryo_desk_v1.film`), and starts it with that
//! socket as `WAYLAND_SOCKET`. All that is to be seen there is the one screen or window that was chosen. So a fault in
//! here, or in PipeWire, costs that one film and nothing else.
//!
//! It says when apps can find the film, and why it ended (`Say`), on its standard output. It ends when whoever is at
//! the other end of its standard input goes.
//!
//! While nobody watches there is no film, and nothing is drawn for it. While somebody does, the window program always
//! has one buffer of ours, and fills it when there is something new. Only what changed is drawn or copied: for each
//! buffer we know where it is behind.

const std = @import("std");
const zui = @import("zui");
const capture = @import("capture");
const line = @import("line");
const pipe_mod = @import("pipe.zig");
const picture_mod = @import("picture.zig");
const Behind = @import("behind.zig").Behind;
const Arrow = @import("arrow.zig").Arrow;
const Pipe = pipe_mod.Pipe;
const Picture = picture_mod.Picture;
const Card = picture_mod.Card;
const Kind = picture_mod.Kind;
const sys = zui.os.sys;
const wl = zui.wl;
const p = wl.protocol;
const linux = std.os.linux;
const Allocator = std.mem.Allocator;

const Manager = capture.ext_image_copy_capture_manager_v1;
const Session = capture.ext_image_copy_capture_session_v1;
const Frame = capture.ext_image_copy_capture_frame_v1;
const Screens = capture.ext_output_image_capture_source_manager_v1;
const Windows = capture.ext_foreign_toplevel_image_capture_source_manager_v1;
const Listed = capture.ext_foreign_toplevel_list_v1;
const Handle = capture.ext_foreign_toplevel_handle_v1;
const Dmabuf = capture.zwp_linux_dmabuf_v1;
const Params = capture.zwp_linux_buffer_params_v1;

pub const Say = @import("words.zig").Say;
pub const Why = @import("words.zig").Why;

pub const Options = struct {
    /// The mouse pointer isn't there, is in the picture, or comes with it for those who watch to draw.
    pointer: enum { out, in, apart } = .out,
    /// How often the screen can show something new, in thousandths of a second's beat.
    mhz: u32 = 60_000,

    pub fn parse(args: []const []const u8) ?Options {
        var o: Options = .{};
        var i: usize = 0;
        while (i < args.len) : (i += 1) {
            if (std.mem.eql(u8, args[i], "--pointer")) o.pointer = .in else if (std.mem.eql(u8, args[i], "--pointer-apart")) o.pointer = .apart else if (std.mem.eql(u8, args[i], "--mhz") and i + 1 < args.len) {
                i += 1;
                o.mhz = std.fmt.parseInt(u32, args[i], 10) catch return null;
                if (o.mhz == 0 or o.mhz > 1_000_000) return null;
            } else return null;
        }
        return o;
    }
};

pub const Error = wl.Error || error{NoMemory};

/// What PipeWire and whoever watches have agreed on.
const Wish = struct {
    w: u32,
    h: u32,
    modifiers: [most_modifiers]u64 = undefined,
    count: usize = 0,
    settled: bool,
};
const most_modifiers = 512;
/// After so many failures in a row it isn't going to get better.
const most_failures = 20;

pub const Cast = struct {
    gpa: Allocator,
    conn: wl.Conn,
    options: Options,
    pipe: ?*Pipe = null,
    said: std.ArrayList(u8) = .empty,
    over: ?Why = null,

    registry: u32 = 0,
    shm: u32 = 0,
    dmabuf: u32 = 0,
    output: u32 = 0,
    list: u32 = 0,
    manager: u32 = 0,
    screens: u32 = 0,
    windows: u32 = 0,
    seat: u32 = 0,
    mouse: u32 = 0,
    /// The window, on the list.
    window: u32 = 0,
    /// The one thing to film.
    source: u32 = 0,

    session: u32 = 0,
    /// The film's size, and the kinds of memory in the card it can be drawn into.
    size: [2]u32 = .{ 0, 0 },
    modifiers: std.ArrayList(u64) = .empty,
    number: u64 = 0,
    /// All of that was said.
    told: bool = false,

    card: ?Card = null,
    /// We tried, and it didn't work.
    no_card: bool = false,
    /// What the window program said to memory in the card.
    trial: enum { open, yes, no } = .open,

    offered: [2]u32 = .{ 0, 0 },
    /// The kind of memory that was tried and works.
    tried: ?Kind = null,
    /// What the buffers are now: memory in the card, or plain.
    settled: ?union(enum) { card: Kind, plain } = null,
    watched: bool = false,
    /// Between two pictures, if whoever watches wants fewer than there are.
    rest: u64 = 0,

    pictures: std.ArrayList(*Picture) = .empty,
    frame: u32 = 0,
    state: enum { none, asked, ready, failed } = .none,
    /// The one that the window program has now.
    taken: ?*Picture = null,
    news: Behind = .{},
    seen: u64 = 0,
    next: u64 = 0,
    failures: u32 = 0,
    arrow: Arrow = .{},
    /// When the pointer may be told again.
    pointed: u64 = 0,
    said_of_arrow: pipe_mod.Arrow = undefined,
    count: u64 = 0,

    /// Takes the connection. Don't move it afterwards.
    pub fn init(c: *Cast, gpa: Allocator, conn: wl.Conn, options: Options) Error!void {
        c.* = .{ .gpa = gpa, .conn = conn, .options = options };
        errdefer c.deinit();
        c.registry = try p.wl_display.get_registry(&c.conn, 1);
        try c.conn.roundtrip(c);
        if (c.over != null) return;
        // The window comes once the list was asked for.
        if (c.list != 0) try c.conn.roundtrip(c);
        if (c.over != null) return;
        if (c.manager == 0 or c.shm == 0) return c.end(.desktop);
        if (c.screens != 0 and c.output != 0) {
            c.source = try Screens.create_source(&c.conn, c.screens, c.output);
        } else if (c.windows != 0 and c.window != 0) {
            c.source = try Windows.create_source(&c.conn, c.windows, c.window);
        } else return c.end(if (c.windows != 0) .gone else .desktop);
        if (c.options.pointer == .apart and c.seat != 0) c.mouse = try p.wl_seat.get_pointer(&c.conn, c.seat);
        try c.begin();
    }

    pub fn deinit(c: *Cast) void {
        c.over = c.over orelse .desktop;
        if (c.pipe) |q| q.close();
        c.pipe = null;
        std.debug.assert(c.pictures.items.len == 0);
        c.pictures.deinit(c.gpa);
        if (c.card) |*card| card.close();
        c.modifiers.deinit(c.gpa);
        c.arrow.deinit(c.gpa);
        c.said.deinit(c.gpa);
        c.conn.deinit();
    }

    fn end(c: *Cast, why: Why) void {
        if (c.over != null) return;
        c.over = why;
        c.say(.{ .over = .{ .why = why } });
    }

    /// The window program is gone, or doesn't understand us.
    fn lost(c: *Cast, err: Error) void {
        const words = c.conn.problemText();
        std.debug.print("ryo-cast: {s}\n", .{if (words.len > 0) words else sys.describe(err)});
        c.end(.desktop);
    }

    fn say(c: *Cast, words: Say) void {
        var buf: [256]u8 = undefined;
        var w: std.Io.Writer = .fixed(&buf);
        line.write(&w, words) catch unreachable;
        c.said.appendSlice(c.gpa, w.buffered()) catch {};
    }

    // ── the window program ───────────────────────────────────────────────────────────────────

    pub const HandleError = Error;

    pub fn handle(c: *Cast, m: wl.Message) Error!void {
        if (try c.arrow.handle(m)) return;
        if (try m.as(p.wl_registry)) |e| switch (e) {
            .global => |g| try c.found(g.name, g.interface, g.version),
            .global_remove => {},
        };
        if (try m.as(Listed)) |e| if (e == .toplevel and c.window == 0) {
            c.window = e.toplevel.toplevel;
        };
        if (try m.as(Handle)) |e| if (e == .closed and m.id == c.window) c.end(.gone);
        if (try m.as(Session)) |e| if (m.id == c.session) switch (e) {
            .buffer_size => |x| c.size = .{ x.width, x.height },
            .shm_format => {},
            .dmabuf_device => |x| if (x.device.bytes.len == 8) {
                c.number = std.mem.readInt(u64, x.device.bytes[0..8], .little);
            },
            .dmabuf_format => |x| if (x.format == picture_mod.fourcc) {
                c.modifiers.clearRetainingCapacity();
                var i: usize = 0;
                while (i + 8 <= x.modifiers.bytes.len and c.modifiers.items.len < most_modifiers) : (i += 8) {
                    const one = std.mem.readInt(u64, x.modifiers.bytes[i..][0..8], .little);
                    // "Whatever the card likes" is nothing that two programs could agree on.
                    if (one != 0x00ffffffffffffff) c.modifiers.append(c.gpa, one) catch return error.NoMemory;
                }
            },
            .done => c.told = true,
            .stopped => c.end(.gone),
        };
        if (try m.as(Frame)) |e| if (m.id == c.frame) switch (e) {
            .transform => {},
            .damage => |x| c.news.add(.{ .x = x.x, .y = x.y, .w = x.width, .h = x.height }),
            .presentation_time => |x| c.seen = (@as(u64, x.tv_sec_hi) << 32 | x.tv_sec_lo) *| std.time.ns_per_s +| x.tv_nsec,
            .ready => c.state = .ready,
            .failed => c.state = .failed,
        };
        if (try m.as(Params)) |e| switch (e) {
            .created => |x| {
                try p.wl_buffer.destroy(&c.conn, x.buffer);
                c.trial = .yes;
            },
            .failed => c.trial = .no,
        };
    }

    fn found(c: *Cast, name: u32, interface: []const u8, version: u32) Error!void {
        inline for (.{ p.wl_shm, Dmabuf, p.wl_output, Listed, Manager, Screens, Windows, p.wl_seat }, .{ "shm", "dmabuf", "output", "list", "manager", "screens", "windows", "seat" }, .{ 1, 4, 1, 1, 1, 1, 1, 1 }) |I, field, most| {
            if (@field(c, field) == 0 and std.mem.eql(u8, interface, I.name)) {
                // Without kinds of memory that come with it; the film says its own.
                if (I == Dmabuf and version < 4) return;
                @field(c, field) = try p.wl_registry.bind(&c.conn, c.registry, I, @min(version, most), name);
            }
        }
    }

    fn begin(c: *Cast) Error!void {
        c.session = try Manager.create_session(&c.conn, c.manager, c.source, @intFromBool(c.options.pointer == .in));
        if (c.mouse != 0) try c.arrow.begin(&c.conn, c.manager, c.source, c.mouse);
        c.told = false;
        c.next = 0;
        // What happened in between isn't said by this one.
        for (c.pictures.items) |x| x.behind.all(x.w, x.h);
    }

    fn stop(c: *Cast) Error!void {
        if (c.session == 0) return;
        try c.drop();
        try c.arrow.stop(&c.conn);
        try Session.destroy(&c.conn, c.session);
        c.session = 0;
        c.told = false;
    }

    /// The window program gives back what it has.
    fn drop(c: *Cast) Error!void {
        if (c.frame != 0) try Frame.destroy(&c.conn, c.frame);
        c.frame = 0;
        c.state = .none;
        c.news.clear();
        const x = c.taken orelse return;
        c.taken = null;
        // It may be half new.
        x.behind.all(x.w, x.h);
        if (c.pipe) |q| q.putBack(x);
    }

    // ── PipeWire ─────────────────────────────────────────────────────────────────────────────

    const calls: pipe_mod.Calls = .{ .ready = ready, .watched = watches, .agreed = agreed, .make = make, .drop = dropped, .broken = broken };

    fn of(who: ?*anyopaque) *Cast {
        return @ptrCast(@alignCast(who.?));
    }
    fn ready(who: ?*anyopaque, node: u32, serial: u64) callconv(.c) void {
        const c = of(who);
        c.say(.{ .ready = .{ .node = node, .serial = serial, .width = c.offered[0], .height = c.offered[1] } });
    }
    fn watches(who: ?*anyopaque, on: bool) callconv(.c) void {
        of(who).watched = on;
    }
    /// The answer has to be on its way when this returns: PipeWire then tells the other side that we are done, and
    /// memory is handed out for whatever counts by then. For a choice that is still open that fails, and nobody would
    /// ever see a film. (A quick one like Firefox showed it.)
    fn agreed(who: ?*anyopaque, w: u32, h: u32, modifiers: ?[*]const u64, count: u32, settled: bool, num: u32, denom: u32) callconv(.c) void {
        const c = of(who);
        var wish: Wish = .{ .w = w, .h = h, .settled = settled };
        for (if (modifiers) |m| m[0..count] else &.{}) |one| {
            if (std.mem.findScalar(u64, wish.modifiers[0..wish.count], one) != null or wish.count == wish.modifiers.len) continue;
            wish.modifiers[wish.count] = one;
            wish.count += 1;
        }
        c.rest = restOf(num, denom, c.options.mhz);
        c.settle(&wish) catch |err| c.lost(err);
    }
    fn make(who: ?*anyopaque, card: bool, memory: *pipe_mod.Memory) callconv(.c) ?*anyopaque {
        const c = of(who);
        const x = c.newPicture(card) catch {
            // Plain memory always works, or nothing does.
            if (card) c.no_card = true else c.end(.pipewire);
            c.offered = .{ 0, 0 };
            return null;
        };
        memory.* = x.memory;
        return x;
    }
    fn dropped(who: ?*anyopaque, buffer: ?*anyopaque) callconv(.c) void {
        const c = of(who);
        const x: *Picture = @ptrCast(@alignCast(buffer.?));
        if (c.taken == x) {
            c.taken = null;
            c.drop() catch {};
        }
        if (std.mem.findScalar(*Picture, c.pictures.items, x)) |i| _ = c.pictures.swapRemove(i);
        p.wl_buffer.destroy(&c.conn, x.id) catch {};
        x.close();
        c.gpa.destroy(x);
    }
    fn broken(who: ?*anyopaque, why: ?[*:0]const u8) callconv(.c) void {
        std.debug.print("ryo-cast: {s}\n", .{std.mem.span(why orelse "PipeWire says no")});
        of(who).end(.pipewire);
    }

    fn newPicture(c: *Cast, card: bool) !*Picture {
        const settled = c.settled orelse return error.NoMemory;
        if (card != (settled == .card)) return error.NoMemory;
        const w, const h = c.offered;
        const x = try c.gpa.create(Picture);
        errdefer c.gpa.destroy(x);
        x.* = switch (settled) {
            .card => |kind| try .inCard(&c.card.?, w, h, &.{kind.modifier}),
            .plain => try .inMemory(w, h),
        };
        errdefer x.close();
        if (settled == .card and x.memory.planes != settled.card.planes) return error.NoMemory;
        x.behind.all(w, h);
        try c.pictures.ensureUnusedCapacity(c.gpa, 1);
        try x.show(&c.conn, c.dmabuf, c.shm, card);
        c.pictures.appendAssumeCapacity(x);
        return x;
    }

    /// Says again what can be had.
    fn offer(c: *Cast) void {
        c.offered = c.size;
        c.settled = null;
        if (c.card == null and !c.no_card and c.dmabuf != 0 and c.modifiers.items.len > 0) c.card = .open(c.number);
        const list: []const u64 = if (c.card != null and !c.no_card) c.modifiers.items else &.{};
        const one: ?*const u64 = if (list.len > 0) if (c.tried) |*kind| &kind.modifier else null else null;
        if (!c.pipe.?.offer(c.size[0], c.size[1], c.options.mhz, one, list.ptr, @intCast(list.len))) c.end(.pipewire);
    }

    /// Looks at what the two sides agreed on.
    fn settle(c: *Cast, wish: *const Wish) Error!void {
        // Its size changed meanwhile, and that was said already.
        if (wish.w != c.offered[0] or wish.h != c.offered[1]) return;
        const list = wish.modifiers[0..wish.count];
        if (list.len == 0) {
            c.settled = .plain;
            if (!c.pipe.?.agree(wish.w, wish.h, 0, c.mouse != 0)) c.end(.pipewire);
            return;
        }
        if (wish.settled and list.len == 1) if (c.tried) |kind| if (kind.modifier == list[0]) {
            c.settled = .{ .card = kind };
            if (!c.pipe.?.agree(wish.w, wish.h, kind.planes, c.mouse != 0)) c.end(.pipewire);
            return;
        };
        // One of these. Which ones really work only shows when they are tried.
        c.tried = try c.tryOut(wish.w, wish.h, list);
        if (c.tried == null) c.no_card = true;
        c.offer();
    }

    fn tryOut(c: *Cast, w: u32, h: u32, list: []const u64) Error!?Kind {
        if (c.card == null or c.no_card) return null;
        var x = Picture.inCard(&c.card.?, w, h, list) catch return null;
        defer x.close();
        c.trial = .open;
        const params = try x.ask(&c.conn, c.dmabuf);
        try c.conn.roundtrip(c);
        try Params.destroy(&c.conn, params);
        return if (c.trial == .yes) .{ .modifier = x.modifier, .planes = x.memory.planes } else null;
    }

    // ── both ─────────────────────────────────────────────────────────────────────────────────

    /// Does all there is to do. Returns when it wants to be called again even if nothing happens.
    pub fn step(c: *Cast, now: u64) Error!u64 {
        try c.conn.dispatch(c);
        if (c.pipe) |q| q.turn();
        if (c.over != null) return now;
        if (c.told and c.size[0] > 0 and c.size[1] > 0) {
            if (c.pipe == null) {
                c.pipe = Pipe.open(&calls, c, if (c.screens != 0) "Screen" else "Window") orelse {
                    c.end(.pipewire);
                    return now;
                };
            }
            if (!std.meta.eql(c.size, c.offered)) c.offer();
        }
        // Nobody films a window for nobody.
        if (!c.watched and c.pipe != null) try c.stop() else if (c.session == 0) try c.begin();
        try c.arrow.step(&c.conn, c.gpa, c.shm);
        const until = @min(try c.film(now), c.point(now));
        if (c.pipe) |q| q.turn();
        c.conn.flush() catch |err| if (err != error.WouldBlock) return err;
        return if (c.over != null) now else until;
    }

    fn film(c: *Cast, now: u64) Error!u64 {
        const never = std.math.maxInt(u64);
        switch (c.state) {
            .asked => return never,
            .none => {},
            .ready => {
                const x = c.taken.?;
                for (c.pictures.items) |other| if (other != x) other.behind.addAll(&c.news);
                x.behind.clear();
                c.taken = null;
                c.pipe.?.show(x, if (c.seen > 0) c.seen else now, c.news.rects().ptr, @intCast(c.news.len), c.pointing());
                c.failures = 0;
                c.count += 1;
                try c.drop();
            },
            .failed => {
                try c.drop();
                c.failures += 1;
                if (c.failures == most_failures) c.end(.desktop);
                c.next = now + 10 * std.time.ns_per_ms;
            },
        }
        if (!c.watched or !c.told or c.settled == null or !std.meta.eql(c.size, c.offered)) return never;
        if (now < c.next) return c.next;
        // They come back to us when whoever watches is done with one.
        const x: *Picture = @ptrCast(@alignCast(c.pipe.?.take() orelse return now + @max(c.rest, 4 * std.time.ns_per_ms)));
        c.taken = x;
        if (x.w != c.size[0] or x.h != c.size[1]) {
            try c.drop();
            return now + 10 * std.time.ns_per_ms;
        }
        // Even beats, but none are made up for.
        c.next = if (c.next + 2 * c.rest < now) now + c.rest else c.next + c.rest;
        c.frame = try Session.create_frame(&c.conn, c.session);
        try Frame.attach_buffer(&c.conn, c.frame, x.id);
        for (x.behind.rects()) |r| try Frame.damage_buffer(&c.conn, c.frame, r.x, r.y, r.w, r.h);
        try Frame.capture(&c.conn, c.frame);
        c.state = .asked;
        return never;
    }

    /// The pointer, as it goes with a buffer now.
    fn pointing(c: *Cast) ?*const pipe_mod.Arrow {
        if (c.mouse == 0) return null;
        c.arrow.news = false;
        c.said_of_arrow = c.arrow.words();
        return &c.said_of_arrow;
    }

    /// Tells of the pointer alone while the picture stays as it is.
    fn point(c: *Cast, now: u64) u64 {
        const never = std.math.maxInt(u64);
        if (!c.arrow.news or c.mouse == 0 or !c.watched or c.settled == null or c.count == 0 or !std.meta.eql(c.size, c.offered)) return never;
        if (now < c.pointed) return c.pointed;
        const q = c.pipe.?;
        const x: *Picture = @ptrCast(@alignCast(q.take() orelse return now + 4 * std.time.ns_per_ms));
        c.pointed = now + c.rest;
        if (x.w == c.size[0] and x.h == c.size[1]) q.show(x, now, null, 0, c.pointing()) else q.putBack(x);
        return never;
    }

    /// Until it is over. `leave`: whoever started us goes when this hangs up.
    pub fn run(c: *Cast, leave: sys.fd_t, out: sys.fd_t) void {
        while (true) {
            const until = c.step(sys.monoNs()) catch |err| last: {
                c.lost(err);
                break :last 0;
            };
            if (c.said.items.len > 0) {
                sys.writeAll(out, c.said.items) catch return;
                c.said.clearRetainingCapacity();
            }
            if (c.over != null) return;
            var fds = [_]linux.pollfd{
                .{ .fd = leave, .events = 0, .revents = 0 },
                .{ .fd = c.conn.fd, .events = c.conn.pollEvents(), .revents = 0 },
                .{ .fd = if (c.pipe) |q| q.fd() else -1, .events = linux.POLL.IN, .revents = 0 },
            };
            sys.poll(&fds, if (until == std.math.maxInt(u64)) null else until -| sys.monoNs()) catch return;
            if (fds[0].revents != 0) return;
        }
    }
};

/// How long to rest between two pictures, for one who wants at most `num` / `denom` a second. 0: they take what there is.
fn restOf(num: u32, denom: u32, mhz: u32) u64 {
    if (num == 0 or denom == 0) return 0;
    if (@as(u64, num) * 1000 >= @as(u64, mhz) * denom) return 0;
    return @min(@as(u64, std.time.ns_per_s) * denom / num, 10 * std.time.ns_per_s);
}

test {
    _ = @import("behind.zig");
    _ = @import("arrow.zig");
}

test "how long it rests" {
    const t = std.testing;
    try t.expectEqual(0, restOf(0, 1, 60_000));
    try t.expectEqual(0, restOf(60, 1, 60_000));
    try t.expectEqual(0, restOf(144, 1, 60_000));
    try t.expectEqual(33_333_333, restOf(30, 1, 60_000));
    try t.expectEqual(33_366_666, restOf(30_000, 1001, 144_000));
    try t.expectEqual(0, restOf(0xffffffff, 1, 144_000));
}

test "what it is told" {
    const t = std.testing;
    try t.expectEqual(Options{}, Options.parse(&.{}).?);
    try t.expectEqual(Options{ .pointer = .in, .mhz = 143_998 }, Options.parse(&.{ "--mhz", "143998", "--pointer" }).?);
    try t.expectEqual(Options{ .pointer = .apart }, Options.parse(&.{"--pointer-apart"}).?);
    try t.expectEqual(null, Options.parse(&.{"--mhz"}));
    try t.expectEqual(null, Options.parse(&.{ "--mhz", "0" }));
    try t.expectEqual(null, Options.parse(&.{"screen"}));
}
