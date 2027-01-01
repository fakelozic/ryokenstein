//! The line to the window program: which windows there are, on which workspace, and which is in use.
//! Whatever is asked for here comes back as news; nothing is assumed.

const std = @import("std");
const zui = @import("zui");
const line = @import("desk").ryo_desk_v1;
const shot = @import("shot.zig");
const walls = @import("walls");
const wl = zui.wl;

pub const Window = struct {
    number: u32,
    desk: u8,
    state: State,
    app: []const u8,
    title: []const u8,
    /// When it was last in use: a count that only grows.
    used: u64,
    /// Its app hangs, and the person knows and waits (stuck.zig).
    asked: bool = false,
};

pub const Dock = struct { edge: @import("prefs.zig").Prefs.Panel.Dock.Edge = .bottom, x: i32 = 0, width: u32 = 0, height: u32 = 0, reach: u32 = 0, keep: u32 = 0 };

pub const State = packed struct(u32) {
    active: bool = false,
    minimized: bool = false,
    maximized: bool = false,
    fullscreen: bool = false,
    dialog: bool = false,
    /// It was asked to close, and its app doesn't answer.
    stuck: bool = false,
    /// It, or the window it belongs to, stays in front of the others.
    pinned: bool = false,
    /// It, or the window it belongs to, is on every workspace.
    everywhere: bool = false,
    _: u24 = 0,
};

pub const News = union(enum) {
    /// Something is different.
    changed,
    key: struct { press: Press, down: bool },
    /// The mouse was pressed on something that isn't ours.
    elsewhere,
    /// An app emptied the clipboard itself.
    emptied,
    /// The computer slept: the clock and the network are not what they were.
    woke,
    /// How far the choosing of a picture of the screen is, and the picture.
    capture: shot.Told,
    captured: shot.Taken,
};

pub const Press = enum(u32) {
    launcher = line.Press.launcher,
    search = line.Press.search,
    clipboard = line.Press.clipboard,
    news = line.Press.news,
    louder = line.Press.louder,
    quieter = line.Press.quieter,
    mute = line.Press.mute,
    mute_mic = line.Press.mute_mic,
    settings = line.Press.settings,
    brighter = line.Press.brighter,
    darker = line.Press.darker,
    files = line.Press.files,
    browser = line.Press.browser,
    terminal = line.Press.terminal,
    _,
};

pub const Desk = struct {
    gpa: std.mem.Allocator,
    /// Null in tests: nobody is asked.
    conn: ?*wl.Conn = null,
    id: u32 = 0,
    /// In the order they came.
    windows: std.ArrayList(Window) = .empty,
    count: u8 = 6,
    now: u8 = 0,
    bare: bool = false,
    clock: u64 = 0,
    /// What the window program was told of the dock, and what it says of it.
    dock: Dock = .{},
    /// The apps whose icons it has, or that have none.
    given: Given = .{},
    dock_is: ?struct { covered: bool, near: bool } = null,
    /// Null: it never said. An older window program doesn't.
    bright: ?walls.Bright = null,
    /// What was asked for last, for the tests.
    asked: struct { what: enum { none, go, set_count, show_desktop, raise, minimize, close, end, pin, unpin, everywhere, move_to, choose, leave, paste, paste_terminal, capture, pointer, take, keep_awake, film } = .none, value: u32 = 0, all: u32 = 0 } = .{},

    pub fn deinit(d: *Desk) void {
        for (d.windows.items) |*w| d.free(w);
        d.windows.deinit(d.gpa);
    }
    fn free(d: *Desk, w: *const Window) void {
        d.gpa.free(w.app);
        d.gpa.free(w.title);
    }

    pub fn handle(d: *Desk, m: wl.Message) !?News {
        if (d.id == 0 or m.id != d.id or !m.is(line)) return null;
        switch (try m.decode(line)) {
            .desks => |e| {
                d.count = @intCast(std.math.clamp(e.count, 1, 10));
                d.now = std.math.lossyCast(u8, e.current);
                d.bare = e.bare != 0;
            },
            .window => |e| try d.take(e.window, std.math.lossyCast(u8, e.desk), @bitCast(e.state), e.app, e.title),
            .gone => |e| d.drop(e.window),
            .done => return .changed,
            .key => |e| return .{ .key = .{ .press = @fromBackingInt(e.press), .down = e.down != 0 } },
            .elsewhere => return .elsewhere,
            .dock => |e| d.dock_is = .{ .covered = e.covered != 0, .near = e.near != 0 },
            .wall => |e| d.bright = @bitCast(@as(u8, @truncate(e.bright))),
            .emptied => return .emptied,
            .woke => return .woke,
            .capture => |e| return .{ .capture = .{ .way = std.enums.fromInt(shot.Way, e.way) orelse .none, .ready = e.ready != 0, .busy = e.busy != 0, .pointer = e.pointer != 0 } },
            .captured => |e| return .{ .captured = .{ .fd = @backingInt(e.picture), .width = e.width, .height = e.height, .way = std.enums.fromInt(shot.Way, e.way) orelse .none } },
        }
        return null;
    }

    pub fn take(d: *Desk, number: u32, desk: u8, state: State, app: []const u8, title: []const u8) !void {
        const w = for (d.windows.items) |*w| {
            if (w.number == number) break w;
        } else blk: {
            const w = try d.windows.addOne(d.gpa);
            w.* = .{ .number = number, .desk = 0, .state = .{}, .app = &.{}, .title = &.{}, .used = 0 };
            break :blk w;
        };
        if (!std.mem.eql(u8, w.app, app)) {
            const copy = try d.gpa.dupe(u8, app);
            d.gpa.free(w.app);
            w.app = copy;
        }
        if (!std.mem.eql(u8, w.title, title)) {
            const copy = try d.gpa.dupe(u8, title);
            d.gpa.free(w.title);
            w.title = copy;
        }
        w.desk = desk;
        w.state = state;
        if (!state.stuck) w.asked = false;
        d.clock += 1;
        if (state.active or w.used == 0) w.used = d.clock;
    }

    pub fn drop(d: *Desk, number: u32) void {
        for (d.windows.items, 0..) |*w, i| if (w.number == number) {
            d.free(w);
            _ = d.windows.orderedRemove(i);
            return;
        };
    }

    pub fn find(d: *const Desk, number: u32) ?*const Window {
        for (d.windows.items) |*w| if (w.number == number) return w;
        return null;
    }

    /// The window in use, if it is seen.
    pub fn active(d: *const Desk) ?*const Window {
        if (d.bare) return null;
        for (d.windows.items) |*w| if (w.state.active and !w.state.minimized and w.desk == d.now) return w;
        return null;
    }

    /// Whether a window fills the screen beside the panel, or all of it.
    pub fn full(d: *const Desk) bool {
        if (d.bare) return false;
        for (d.windows.items) |*w| if (w.desk == d.now and !w.state.minimized and (w.state.maximized or w.state.fullscreen)) return true;
        return false;
    }

    /// Whether a window lies over the panel.
    pub fn covered(d: *const Desk) bool {
        if (d.bare) return false;
        for (d.windows.items) |*w| if (w.desk == d.now and !w.state.minimized and w.state.fullscreen) return true;
        return false;
    }

    pub fn onDesk(d: *const Desk, desk: u8) bool {
        for (d.windows.items) |*w| if (w.desk == desk) return true;
        return false;
    }

    pub fn go(d: *Desk, desk: u8) void {
        d.asked = .{ .what = .go, .value = desk };
        if (d.conn) |c| line.go(c, d.id, desk) catch {};
    }
    pub fn setCount(d: *Desk, count: u8) void {
        d.asked = .{ .what = .set_count, .value = count };
        if (d.conn) |c| line.set_count(c, d.id, count) catch {};
    }
    pub fn showDesktop(d: *Desk, on: bool) void {
        d.asked = .{ .what = .show_desktop, .value = @intFromBool(on) };
        if (d.conn) |c| line.show_desktop(c, d.id, @intFromBool(on)) catch {};
    }
    pub fn raise(d: *Desk, number: u32) void {
        d.asked = .{ .what = .raise, .value = number };
        if (d.conn) |c| line.raise(c, d.id, number) catch {};
    }
    pub fn minimize(d: *Desk, number: u32) void {
        d.asked = .{ .what = .minimize, .value = number };
        if (d.conn) |c| line.minimize(c, d.id, number) catch {};
    }
    pub fn close(d: *Desk, number: u32) void {
        d.asked = .{ .what = .close, .value = number };
        if (d.conn) |c| line.close(c, d.id, number) catch {};
    }
    /// Ends its app without asking it.
    pub fn end(d: *Desk, number: u32) void {
        d.asked = .{ .what = .end, .value = number };
        const c = d.conn orelse return;
        if (c.version(d.id) >= 8) line.end(c, d.id, number) catch {};
    }
    /// So many can be pinned; the window program takes no more.
    pub const most_pinned = 2;
    /// Keeps a window in front of the others, or lets it go again.
    pub fn pin(d: *Desk, number: u32, on: bool) void {
        d.asked = .{ .what = if (on) .pin else .unpin, .value = number };
        const c = d.conn orelse return;
        if (d.canPin()) line.pin(c, d.id, number, @intFromBool(on)) catch {};
    }
    /// An older window program can't.
    pub fn canPin(d: *const Desk) bool {
        return if (d.conn) |c| c.version(d.id) >= 10 else true;
    }
    /// Shows these windows side by side, and the one that is clicked comes to the front. For the tests: how many, and the
    /// first.
    pub fn choose(d: *Desk, numbers: []const u32) void {
        if (numbers.len == 0) return;
        d.asked = .{ .what = .choose, .value = numbers[0], .all = @intCast(numbers.len) };
        const c = d.conn orelse return;
        if (d.canChoose()) line.choose(c, d.id, .{ .bytes = std.mem.sliceAsBytes(numbers) }) catch {};
    }
    /// An older window program can't.
    pub fn canChoose(d: *const Desk) bool {
        return if (d.conn) |c| c.version(d.id) >= 11 else true;
    }
    /// Keeps a window on every workspace, or only on the one that is shown.
    pub fn everywhere(d: *Desk, number: u32, on: bool) void {
        d.asked = .{ .what = .everywhere, .value = number, .all = @intFromBool(on) };
        const c = d.conn orelse return;
        if (d.canPin()) line.everywhere(c, d.id, number, @intFromBool(on)) catch {};
    }
    /// Puts a window on one workspace. That one isn't shown for it.
    pub fn moveTo(d: *Desk, number: u32, desk: u8) void {
        d.asked = .{ .what = .move_to, .value = number, .all = desk };
        if (d.conn) |c| line.move_to(c, d.id, number, desk) catch {};
    }
    /// The pinned windows, in the order they came. Their dialogs are pinned with them and aren't told of.
    pub fn pinned(d: *const Desk, into: *[most_pinned]*const Window) []const *const Window {
        var n: usize = 0;
        for (d.windows.items) |*w| if (w.state.pinned and !w.state.dialog and n < into.len) {
            into[n] = w;
            n += 1;
        };
        return into[0..n];
    }
    /// Has this window paste what is on the clipboard, as with Ctrl+V; a terminal wants Shift too.
    pub fn paste(d: *Desk, number: u32, terminal: bool) void {
        d.asked = .{ .what = if (terminal) .paste_terminal else .paste, .value = number };
        const c = d.conn orelse return;
        // An older window program can't.
        if (c.version(d.id) >= 2) line.paste(c, d.id, number, if (terminal) line.How.terminal else line.How.usual) catch {};
    }
    /// Freezes the screen for a picture of it, goes over to another way, or, with none, ends that.
    pub fn capture(d: *Desk, way: shot.Way) void {
        d.asked = .{ .what = .capture, .value = @backingInt(way) };
        // An older window program knows no colours.
        if (d.captures()) |c| if (way != .colour or c.version(d.id) >= 12) line.capture(c, d.id, @backingInt(way)) catch {};
    }
    pub fn capturePointer(d: *Desk, on: bool) void {
        d.asked = .{ .what = .pointer, .value = @intFromBool(on) };
        if (d.captures()) |c| line.capture_pointer(c, d.id, @intFromBool(on)) catch {};
    }
    /// What is chosen is taken.
    pub fn takePicture(d: *Desk) void {
        d.asked = .{ .what = .take };
        if (d.captures()) |c| line.take(c, d.id) catch {};
    }
    /// An older window program can't.
    fn captures(d: *const Desk) ?*wl.Conn {
        const c = d.conn orelse return null;
        return if (c.version(d.id) >= 3) c else null;
    }
    /// Where the dock stands (ryo-desk-v1.xml says what each number is). Sent when it is news.
    pub fn tellDock(d: *Desk, dock: Dock) void {
        if (std.meta.eql(d.dock, dock)) return;
        d.dock = dock;
        if (dock.width == 0) d.dock_is = null;
        const c = d.docks() orelse return;
        // An older window program knows only the lower edge.
        if (c.version(d.id) < 9) return line.dock(c, d.id, dock.x, dock.width, dock.height, dock.reach, dock.keep) catch {};
        line.dock_at(c, d.id, switch (dock.edge) {
            .bottom => line.Side.bottom,
            .left => line.Side.left,
            .right => line.Side.right,
        }, dock.x, dock.width, dock.height, dock.reach, dock.keep) catch {};
    }
    fn docks(d: *const Desk) ?*wl.Conn {
        const c = d.conn orelse return null;
        return if (c.version(d.id) >= 5) c else null;
    }
    /// The mouse touched the lower edge, and is still near it.
    pub fn near(d: *const Desk) bool {
        return if (d.dock_is) |is| is.near else false;
    }
    /// No window lies on the dock's place. Until that is known, one may; an older window program never says.
    pub fn dockFree(d: *const Desk) bool {
        return if (d.dock_is) |is| !is.covered else d.docks() == null;
    }
    /// Nobody could call it back: then it can't hide.
    pub fn dockAlone(d: *const Desk) bool {
        return d.docks() == null and d.conn != null;
    }

    /// The screen stays on (1), or only the computer awake (2).
    pub fn keepAwake(d: *Desk, what: u32) void {
        d.asked = .{ .what = .keep_awake, .value = what, .all = d.asked.all | what };
        const c = d.conn orelse return;
        if (c.version(d.id) >= 4) line.keep_awake(c, d.id, what) catch {};
    }
    /// Lets whoever is at the other end of this socket film the screen (0) or one window, and nothing else. False: an
    /// older window program can't, and the socket is still ours.
    pub fn film(d: *Desk, fd: zui.os.sys.fd_t, window: u32) bool {
        d.asked = .{ .what = .film, .value = window };
        const c = d.conn orelse return false;
        if (c.version(d.id) < 6) return false;
        line.film(c, d.id, @fromBackingInt(fd), window) catch return false;
        return true;
    }
    /// The icon of an app, for the windows to choose from. A square of colours multiplied by their alpha. Without memory
    /// for it, or with an older window program, only the app's name is there.
    pub fn giveIcon(d: *Desk, app: []const u8, i: zui.draw.canvas.Image) void {
        std.debug.assert(i.width == i.height and i.stride == 0);
        const c = d.conn orelse return;
        if (c.version(d.id) < 10) return;
        const fd = pictureFile(i.pixels[0 .. @as(usize, i.width) * i.height]) catch return;
        line.icon(c, d.id, app, i.width, @fromBackingInt(fd)) catch {};
    }

    /// Ends the session.
    pub fn leave(d: *Desk) void {
        d.asked = .{ .what = .leave, .value = 0 };
        if (d.conn) |c| line.leave(c, d.id) catch {};
    }
};

/// What was given already, by the app's name as a number: a few dozen at most, and a name that is taken for another only
/// leaves one icon out.
const Given = struct {
    all: [64]u64 = undefined,
    len: usize = 0,

    pub fn clear(g: *Given) void {
        g.len = 0;
    }
    pub fn has(g: *const Given, app: []const u8) bool {
        return std.mem.findScalar(u64, g.all[0..g.len], std.hash.Wyhash.hash(0, app)) != null;
    }
    pub fn add(g: *Given, app: []const u8) void {
        // As many as the window program keeps. After that they are given anew.
        if (g.len == g.all.len) g.len = 0;
        g.all[g.len] = std.hash.Wyhash.hash(0, app);
        g.len += 1;
    }
};

/// A file in memory with these pixels.
fn pictureFile(pixels: []const u32) !zui.os.sys.fd_t {
    const sys = zui.os.sys;
    const linux = std.os.linux;
    const fd: sys.fd_t = @intCast(try sys.check(linux.memfd_create("ryo-icon", linux.MFD.CLOEXEC)));
    errdefer sys.close(fd);
    const bytes = std.mem.sliceAsBytes(pixels);
    var at: usize = 0;
    while (at < bytes.len) at += sys.check(linux.pwrite(fd, bytes[at..].ptr, bytes.len - at, @intCast(at))) catch |e| switch (e) {
        error.Interrupted => continue,
        else => return e,
    };
    return fd;
}

test "an icon goes over as a file that holds just its pixels, and each app's only once" {
    const linux = std.os.linux;
    const fd = try pictureFile(&.{ 1, 2, 3, 0xff445566 });
    defer zui.os.sys.close(fd);
    var got: [5]u32 = undefined;
    try std.testing.expectEqual(16, linux.pread(fd, @ptrCast(&got), 20, 0));
    try std.testing.expectEqualSlices(u32, &.{ 1, 2, 3, 0xff445566 }, got[0..4]);
    var g: Given = .{};
    g.add("files");
    try std.testing.expect(g.has("files") and !g.has("notes"));
    for (0..64) |i| {
        var name: [4]u8 = undefined;
        g.add(try std.fmt.bufPrint(&name, "{d}", .{i}));
    }
    try std.testing.expect(g.len == 1 and g.has("63") and !g.has("files"));
    g.clear();
    try std.testing.expect(!g.has("63"));
}

test "windows come, change and go, and the one last in use is known" {
    const t = std.testing;
    var d: Desk = .{ .gpa = t.allocator };
    defer d.deinit();
    try d.take(5, 0, .{ .active = true }, "a", "one");
    try d.take(6, 0, .{}, "b", "two");
    try d.take(7, 1, .{ .maximized = true }, "a", "three");
    try t.expectEqual(5, d.active().?.number);
    try t.expect(!d.full() and d.onDesk(1) and !d.onDesk(2));
    const before = d.windows.items[1].used;
    try d.take(5, 0, .{}, "a", "one more");
    try d.take(6, 0, .{ .active = true }, "b", "two");
    try t.expect(d.windows.items[1].used > before and d.windows.items[1].used > d.windows.items[0].used);
    try t.expectEqualStrings("one more", d.windows.items[0].title);
    d.now = 1;
    try t.expect(d.full() and !d.covered() and d.active() == null);
    try d.take(8, 1, .{ .fullscreen = true }, "f", "film");
    try t.expect(d.full() and d.covered());
    d.drop(8);
    d.bare = true;
    try t.expect(!d.full());
    d.drop(6);
    d.drop(6);
    try t.expectEqual(2, d.windows.items.len);
}
