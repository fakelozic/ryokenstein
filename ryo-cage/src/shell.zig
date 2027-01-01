//! The line to the panel (`ryo_desk_v1`): it hears of every window and workspace, and may move them.
//! Only the program that ryo-cage started for that has it, over a socket of its own.
//!
//! Nobody tells the panel anything while things change. At the end of a turn `tell` compares what is
//! with what it heard last, so a window that changed five times is told once.

const std = @import("std");
const zui = @import("zui");
const D = @import("more").ryo_desk_v1;
const Allocator = std.mem.Allocator;
const Client = @import("client.zig").Client;
const Request = @import("wire.zig").Request;
const op = @import("wire.zig").op;
const Window = @import("window.zig").Window;
const Server = @import("server.zig").Server;
const Rect = @import("region.zig").Rect;
const server_mod = @import("server.zig");
const capture_mod = @import("capture.zig");
const Icons = @import("icons.zig").Icons;

/// The keys for the panel.
pub const Press = enum(u32) {
    launcher = D.Press.launcher,
    search = D.Press.search,
    clipboard = D.Press.clipboard,
    news = D.Press.news,
    louder = D.Press.louder,
    quieter = D.Press.quieter,
    mute = D.Press.mute,
    mute_mic = D.Press.mute_mic,
    settings = D.Press.settings,
    brighter = D.Press.brighter,
    darker = D.Press.darker,
    files = D.Press.files,
    browser = D.Press.browser,
    terminal = D.Press.terminal,

    /// It counts for as long as it is held, so its end is told too.
    fn held(p: Press) bool {
        return switch (p) {
            .louder, .quieter, .brighter, .darker => true,
            else => false,
        };
    }
    /// It is the computer's own, whatever is on the screen: also while that is locked, or a picture of it is taken.
    pub fn always(p: Press) bool {
        return p.held() or p == .mute or p == .mute_mic;
    }
};

/// What the panel knows of a window.
pub const Told = struct { desk: u8, state: u32, app: u64, title: u64 };

/// Longer names are cut: a message has only so much room, and a panel even less.
/// Of a name on the line, in bytes.
const longest = .{ .app = 256, .title = 512 };

/// The panel's dock at an edge of the screen, as it told us. In units, along that edge and away from it.
pub const Dock = struct {
    side: Side = .bottom,
    from: i32 = 0,
    length: i32 = 0,
    depth: i32 = 0,
    reach: i32 = 0,
    keep: i32 = 0,
    near: bool = false,
    told: ?Is = null,

    pub const Side = enum(u32) { bottom = D.Side.bottom, left = D.Side.left, right = D.Side.right };
    const Is = struct { covered: bool, near: bool };
    /// The mouse calls it with the last units of the screen, at the sides only there and a little beside it.
    const edge = 4;
    const beside = 60;

    fn place(k: *const Dock, screen: Rect) Rect {
        const a = k.from;
        const b = k.from +| k.length;
        return switch (k.side) {
            .bottom => .{ .x0 = a, .y0 = screen.y1 -| k.depth, .x1 = b, .y1 = screen.y1 },
            .left => .{ .x0 = screen.x0, .y0 = a, .x1 = screen.x0 +| k.depth, .y1 = b },
            .right => .{ .x0 = screen.x1 -| k.depth, .y0 = a, .x1 = screen.x1, .y1 = b },
        };
    }
    /// What is left for new windows, which stay off it.
    pub fn yard(k: *const Dock, free: Rect, screen: Rect) Rect {
        var r = free;
        if (k.length > 0) switch (k.side) {
            .bottom => r.y1 = @max(r.y0, @min(r.y1, screen.y1 - k.keep)),
            .left => r.x0 = @min(r.x1, @max(r.x0, screen.x0 + k.keep)),
            .right => r.x1 = @max(r.x0, @min(r.x1, screen.x1 - k.keep)),
        };
        return r;
    }

    fn is(k: *Dock, v: *const Server) Is {
        const screen = v.screen.logical();
        const own = k.place(screen);
        // A film lies above the dock: nobody calls it there.
        if (v.lock.on or v.topAt() < v.windows.items.len) k.near = false else if (v.focus.button_count == 0) {
            const at = v.pointerUnits();
            const far = switch (k.side) {
                .bottom => @as(f64, @floatFromInt(screen.y1)) - at[1],
                .left => at[0] - @as(f64, @floatFromInt(screen.x0)),
                .right => @as(f64, @floatFromInt(screen.x1)) - at[0],
            };
            const there = k.side == .bottom or at[1] >= @as(f64, @floatFromInt(own.y0 -| beside)) and at[1] < @as(f64, @floatFromInt(own.y1 +| beside));
            k.near = there and far <= @as(f64, @floatFromInt(if (k.near) @max(edge, k.reach) else edge));
        }
        const covered = for (v.windows.items) |w| {
            if (v.visible(w) and !w.place().intersect(own).empty()) break true;
        } else false;
        return .{ .covered = covered, .near = k.near };
    }
};

pub const Shell = struct {
    client: *Client,
    id: u32,
    desks: ?struct { count: u8, current: u8, bare: bool } = null,
    /// Something was said that no `done` has ended yet.
    said: bool = false,
    capture: ?capture_mod.Told = null,
    /// What it puts on the clipboard next may only fill an empty one.
    filling: bool = false,
    dock: Dock = .{},
    /// Where the wallpaper is bright.
    bright: ?u8 = null,

    /// The panel is there, and knows nothing.
    pub fn begin(c: *Client, id: u32) void {
        const v = c.server;
        if (v.shell != null) return c.conn.fail(id, D.Error.taken, "there is a panel already", .{});
        v.shell = .{ .client = c, .id = id };
        for (v.windows.items) |w| w.told = null;
    }

    pub fn onDesk(c: *Client, r: *Request) Allocator.Error!void {
        const v = c.server;
        switch (r.opcode) {
            op(D, "destroy") => v.shell = null,
            op(D, "set_count") => {
                if (r.uint(0) < 1 or r.uint(0) > server_mod.most_desks) return c.conn.fail(r.id, D.Error.bad_value, "{d} workspaces", .{r.uint(0)});
                v.setDesks(@intCast(r.uint(0)));
            },
            op(D, "go") => v.goTo(std.math.lossyCast(u8, r.uint(0))),
            op(D, "show_desktop") => if ((r.uint(0) != 0) != v.bare) v.act(.bare),
            op(D, "raise") => if (find(v, r.uint(0))) |w| v.raise(w),
            op(D, "minimize") => if (find(v, r.uint(0))) |w| v.minimize(w),
            op(D, "close") => if (find(v, r.uint(0))) |w| v.close(w),
            op(D, "pin") => if (find(v, r.uint(0))) |w| v.pin(w, r.uint(1) != 0),
            op(D, "everywhere") => if (find(v, r.uint(0))) |w| v.everywhere(w, r.uint(1) != 0),
            op(D, "end") => if (find(v, r.uint(0))) |w| v.endApp(w),
            op(D, "move_to") => if (find(v, r.uint(0))) |w| v.sendTo(w, std.math.lossyCast(u8, r.uint(1))),
            // Not from a locked screen: what comes after it may be open.
            op(D, "leave") => if (!v.lock.on) {
                v.leaving = true;
            },
            op(D, "paste") => if (find(v, r.uint(0))) |w| v.focus.pasteInto(v, w, r.uint(1) == D.How.terminal),
            op(D, "capture") => {
                const way = std.enums.fromInt(capture_mod.Way, r.uint(0)) orelse return c.conn.fail(r.id, D.Error.bad_value, "way {d}", .{r.uint(0)});
                _ = v.capture.begin(v, way, false);
            },
            op(D, "capture_pointer") => v.capture.setPointer(v, r.uint(0) != 0),
            op(D, "take") => v.capture.take(v),
            op(D, "keep_awake") => {
                v.rest.kept = .{ .screen = r.uint(0) & D.Awake.screen != 0, .computer = r.uint(0) & D.Awake.computer != 0 };
                // Even if it is taken back in the same breath: somebody was there just now.
                if (v.rest.kept.screen) v.rest.quiet = 0;
                if (v.rest.kept.screen or v.rest.kept.computer) v.rest.calm = 0;
            },
            op(D, "dock") => if (v.shell) |*s| s.docks(r, .bottom, 0),
            op(D, "dock_at") => if (v.shell) |*s| {
                const side = std.enums.fromInt(Dock.Side, r.uint(0)) orelse return c.conn.fail(r.id, D.Error.bad_value, "side {d}", .{r.uint(0)});
                s.docks(r, side, 1);
            },
            op(D, "film") => try v.films.invite(v, r.takeFd(0), if (r.uint(1) == 0) .screen else .{ .window = r.uint(1) }),
            op(D, "choose") => {
                var some: [@import("focus.zig").most_shown]*Window = undefined;
                var n: usize = 0;
                const said = r.array(0);
                var i: usize = 0;
                while (i + 4 <= said.len and n < some.len) : (i += 4) {
                    const w = find(v, std.mem.readInt(u32, said[i..][0..4], .native)) orelse continue;
                    // Twice the same would be two cards of one window.
                    if (std.mem.findScalar(*Window, some[0..n], w) != null) continue;
                    some[n] = w;
                    n += 1;
                }
                v.focus.overview(v, some[0..n]);
            },
            op(D, "icon") => {
                const fd = r.takeFd(2);
                defer zui.os.sys.close(fd);
                const side = r.uint(1);
                if (side == 0 or side > Icons.largest) return c.conn.fail(r.id, D.Error.bad_value, "side {d}", .{side});
                v.scene.icons.put(r.string(0), side, fd) catch |err| switch (err) {
                    error.OutOfMemory => return error.OutOfMemory,
                    error.Failed => return c.conn.fail(r.id, D.Error.bad_value, "the picture is shorter than it says", .{}),
                };
                if (v.focus.choosing() != null) v.changed();
            },
            op(D, "filling") => if (v.shell) |*s| {
                s.filling = true;
            },
            else => {},
        }
    }

    /// Its numbers begin at `first` in what was asked.
    fn docks(s: *Shell, r: *Request, side: Dock.Side, first: usize) void {
        const most = 1 << 20;
        s.dock = .{
            .side = side,
            .from = std.math.clamp(r.int(first), -most, most),
            .length = @intCast(@min(r.uint(first + 1), most)),
            .depth = @intCast(@min(r.uint(first + 2), most)),
            .reach = @intCast(@min(r.uint(first + 3), most)),
            .keep = @intCast(@min(r.uint(first + 4), most)),
            .near = s.dock.near and s.dock.side == side,
        };
    }

    fn find(v: *Server, number: u32) ?*Window {
        for (v.windows.items) |w| if (w.number == number) return w;
        return null;
    }

    fn say(s: *Shell, event: D.Event) void {
        s.client.conn.send(D, s.id, event);
        s.said = true;
    }

    /// The end of a turn.
    pub fn tell(s: *Shell, v: *Server) void {
        const now: @TypeOf(s.desks.?) = .{ .count = v.desks, .current = v.desk, .bare = v.bare };
        if (!std.meta.eql(s.desks, now)) {
            s.desks = now;
            s.say(.{ .desks = .{ .count = now.count, .current = now.current, .bare = @intFromBool(now.bare) } });
        }
        const capture = v.capture.state();
        if (s.captures() and !std.meta.eql(s.capture, capture)) {
            s.capture = capture;
            s.client.conn.send(D, s.id, .{ .capture = .{ .way = @backingInt(capture.way), .ready = @intFromBool(capture.ready), .busy = @intFromBool(capture.busy), .pointer = @intFromBool(capture.pointer) } });
        }
        for (v.windows.items) |w| {
            // A dialog belongs to the app of its window, whichever program shows it.
            const app = w.root().app_id;
            const is: Told = .{ .desk = w.desk, .state = stateOf(v, w), .app = std.hash.Wyhash.hash(0, app), .title = std.hash.Wyhash.hash(0, w.title) };
            if (w.told) |old| if (std.meta.eql(old, is)) continue;
            w.told = is;
            s.say(.{ .window = .{ .window = w.number, .desk = is.desk, .state = is.state, .app = cut(app, longest.app), .title = cut(w.title, longest.title) } });
        }
        const wall = &v.scene.wall;
        if (wall.is != null and s.version() >= 7) {
            // The two sides are only known since 9.
            const bright: u8 = @as(u8, @bitCast(wall.bright)) & @as(u8, if (s.version() < 9) 63 else 255);
            if (s.bright != bright) {
                s.bright = bright;
                s.say(.{ .wall = .{ .bright = bright } });
            }
        }
        if (s.dock.length > 0) {
            const is = s.dock.is(v);
            if (!std.meta.eql(s.dock.told, is)) {
                s.dock.told = is;
                s.say(.{ .dock = .{ .covered = @intFromBool(is.covered), .near = @intFromBool(is.near) } });
            }
        }
        if (s.said) s.say(.{ .done = .{} });
        s.said = false;
    }

    /// A window went. Said at once: its number is all that is left of it.
    pub fn gone(s: *Shell, w: *Window) void {
        if (w.told == null) return;
        w.told = null;
        s.say(.{ .gone = .{ .window = w.number } });
    }

    pub fn key(s: *Shell, which: Press, down: bool) void {
        if (!down and !which.held()) return;
        s.client.conn.send(D, s.id, .{ .key = .{ .press = @backingInt(which), .down = @intFromBool(down) } });
    }

    /// Whether it knows what to do with a picture of the screen.
    pub fn captures(s: *const Shell) bool {
        return s.version() >= 3;
    }
    /// And with a picture of one pixel, for its colour.
    pub fn colours(s: *const Shell) bool {
        return s.version() >= 12;
    }
    fn version(s: *const Shell) u32 {
        return if (s.client.conn.get(s.id)) |o| o.version else 0;
    }

    /// Takes the descriptor.
    pub fn captured(s: *Shell, fd: zui.os.sys.fd_t, width: u32, height: u32, way: capture_mod.Way) void {
        s.client.conn.send(D, s.id, .{ .captured = .{ .picture = @fromBackingInt(fd), .width = width, .height = height, .way = @backingInt(way) } });
    }

    /// The computer slept, or nearly.
    pub fn woke(s: *Shell) void {
        if (s.version() >= 4) s.client.conn.send(D, s.id, .{ .woke = .{} });
    }

    /// An app wants nothing to be on the clipboard.
    pub fn emptied(s: *Shell) void {
        s.client.conn.send(D, s.id, .{ .emptied = .{} });
    }

    /// The mouse was pressed on something of this app, or on nothing.
    pub fn pressed(s: *Shell, on: ?*Client) void {
        if (on != s.client) s.client.conn.send(D, s.id, .{ .elsewhere = .{} });
    }

    fn stateOf(v: *const Server, w: *Window) u32 {
        const S = D.State;
        var bits: u32 = 0;
        if (v.in_use == w) bits |= S.active;
        if (w.minimized) bits |= S.minimized;
        if (w.want.maximized) bits |= S.maximized;
        if (w.want.fullscreen) bits |= S.fullscreen;
        if (w.closing.stuck) bits |= S.stuck;
        if (w.root().pinned) bits |= S.pinned;
        if (w.root().everywhere) bits |= S.everywhere;
        if (w.over) |up| if (up.shown) {
            bits |= S.dialog;
        };
        // It doesn't want to be listed either.
        if (w.xwin) |x| if (x.skips) {
            bits |= S.dialog;
        };
        return bits;
    }

    /// What the panel knows the app of a window by.
    pub fn appOf(w: *Window) []const u8 {
        return cut(w.root().app_id, longest.app);
    }

    /// The beginning of a text, with whole letters.
    fn cut(text: []const u8, most: usize) []const u8 {
        if (text.len <= most) return text;
        var end = most;
        while (end > 0 and text[end] & 0xc0 == 0x80) end -= 1;
        return text[0..end];
    }
};

test "a long name is cut between letters" {
    const t = std.testing;
    try t.expectEqualStrings("abc", Shell.cut("abc", 3));
    try t.expectEqualStrings("ab", Shell.cut("ab\u{20ac}", 4));
    try t.expectEqualStrings("ab\u{20ac}", Shell.cut("ab\u{20ac}d", 5));
}
