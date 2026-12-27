//! Files that are dragged from an app onto the panel, and from the panel to an app. The desktop carries them; here is what
//! the panel says and hears of that. What they look like while they are over it is as for an app in the hand (hold.zig).

const std = @import("std");
const zui = @import("zui");
const links = @import("links.zig");
const hold = @import("hold.zig");
const view_mod = @import("view.zig");
const app_mod = @import("app.zig");
const App = app_mod.App;
const Kind = view_mod.Kind;
const surface = zui.surface;
const input = zui.input;
const sys = zui.os.sys;

/// The most of a list of files that is read.
const most_read = 1 << 20;

/// A place of one of our surfaces, on the screen. Null: files can't be let go there.
fn onScreen(app: *const App, kind: ?Kind, x: f64, y: f64) ?[2]f32 {
    const at = [2]f32{ @floatCast(x), @floatCast(y) };
    return switch (kind orelse return null) {
        .bar => .{ at[0], at[1] + if (app.low()) app.screen[1] - app.high() else 0 },
        .dock => app.dock.onScreen(app, at[0], at[1]),
        else => null,
    };
}

/// It is there now, or (null) nowhere it could stay.
fn move(app: *App, at: ?[2]f32) void {
    if (at) |a| return hold.move(app, a);
    if (app.held) |*h| h.next = null;
    app.carry(.nothing, 0);
}
fn lands(app: *const App) bool {
    return if (app.held) |*h| h.file() and h.over == .panel else false;
}
fn letGo(app: *App, stays: bool) void {
    if (app.held) |*h| if (h.file()) app.letGo(stays);
}

pub const Carry = struct {
    clipboard: *input.Clipboard,
    display: *surface.Display,
    share: zui.dbus.files.Share,

    /// The one that is pulled off the panel, and whether the desktop has it by now.
    own: enum { none, asked, carried } = .none,
    /// Its picture beside the mouse, and what that is of.
    picture: ?surface.Surface = null,
    is: app_mod.Name = .{},
    side: f32 = 0,

    /// What was let go over the panel is read: its place there.
    reading: ?input.clipboard.Reading = null,
    place: usize = 0,

    pub fn deinit(c: *Carry) void {
        c.dropReading();
        c.end();
        c.share.deinit();
    }

    fn dropReading(c: *Carry) void {
        if (c.reading) |*r| r.deinit();
        c.reading = null;
    }

    // ── off the panel ────────────────────────────────────────────────────────────────────────

    /// The file `id` was pulled away from `from`, with the press `serial`. `side`: how large its picture is there.
    pub fn pull(c: *Carry, app: *App, id: []const u8, from: *const surface.Surface, serial: u32, side: f32) !void {
        const o = app.shelf.find(id) orelse return;
        // Nothing can be done with one that is gone: a click says so.
        if (c.own != .none or !links.there(o.path)) return;
        c.end();
        var arena: std.heap.ArenaAllocator = .init(app.gpa);
        defer arena.deinit();
        const a = arena.allocator();
        var uri: std.Io.Writer.Allocating = .init(a);
        links.address(&uri.writer, o.path) catch return error.OutOfMemory;
        uri.writer.writeAll("\r\n") catch return error.OutOfMemory;
        var s: surface.Surface = undefined;
        // It is drawn once, so it needs no frames.
        try s.init(c.display, .{ .format = .argb8888, .frame_callbacks = false });
        errdefer s.deinit();
        s.whole = from.whole;
        s.fractional_scale = from.fractional_scale;
        const content: input.clipboard.Content = .{ .uris = uri.written(), .text = o.path, .transfer = c.share.key(a, &.{o.path}) };
        c.clipboard.drag(content, .{ .origin = from.id, .serial = serial, .icon = s.id }) catch |err| switch (err) {
            error.Unsupported, error.OutOfMemory => return s.deinit(),
            else => return err,
        };
        c.side = @ceil(side);
        s.configure(@intFromFloat(c.side), @intFromFloat(c.side));
        c.picture = s;
        c.is = .of(id);
        c.own = .asked;
        app.lift(id, .panel, 0, 0);
    }

    /// What the desktop says of the one it carries for us.
    pub fn carried(c: *Carry, app: *App, e: input.clipboard.DragEvent, kind: ?Kind) !void {
        if (c.own == .none) return;
        c.own = .carried;
        switch (e) {
            .over => |o| move(app, onScreen(app, kind, o.x, o.y)),
            .out => move(app, null),
            .action => {},
            .dropped, .ended => {
                letGo(app, e == .dropped);
                return c.end();
            },
        }
        try c.clipboard.acceptDrag(lands(app));
    }

    /// The mouse's own events, which don't come while the desktop carries it.
    pub fn point(c: *Carry, app: *App, f: *const input.Frame) void {
        const left = input.pointer.button.left;
        const over = switch (c.own) {
            .none => return,
            // It was let go before the desktop had it.
            .asked => f.released(left),
            // The desktop never said that it was over.
            .carried => f.pressed(left),
        };
        if (!over) return;
        c.clipboard.endDrag();
        letGo(app, false);
        c.end();
    }

    fn end(c: *Carry) void {
        if (c.picture) |*s| s.deinit();
        c.picture = null;
        c.own = .none;
    }

    fn draw(c: *Carry, app: *App) !void {
        const s = if (c.picture) |*s| s else return;
        if (!s.wantsFrame()) return;
        const icons = app.icons orelse return;
        const scale = s.wanted().factor();
        const px: u32 = @intFromFloat(@round(c.side * scale));
        const image = switch (icons.get(app.face(c.is.slice(), px).icon, px)) {
            .image => |i| i,
            .coming, .none => return,
        };
        const frame = try s.begin() orelse return;
        var canvas = frame.canvas();
        canvas.image(.{ .w = c.side, .h = c.side }, 0, 2, image, 0.9);
        try s.present(&frame);
    }

    // ── onto the panel ───────────────────────────────────────────────────────────────────────

    /// What another app does with what it holds over us.
    pub fn visited(c: *Carry, app: *App, e: input.clipboard.Incoming, kind: ?Kind) !void {
        switch (e) {
            .over => |o| {
                if (!c.clipboard.incomingHas(.uris)) return;
                const at = onScreen(app, kind, o.x, o.y);
                if (app.held == null) app.lift(links.coming, .file, 0, 0);
                if (!app.held.?.file()) return;
                move(app, at);
                // It stays where it is: we only remember where that is.
                try c.clipboard.acceptIncoming(if (lands(app)) .{ .kind = .uris, .copy = true } else null);
            },
            .action => {},
            .out => letGo(app, false),
            .dropped => {
                c.dropReading();
                if (lands(app)) {
                    c.place = app.held.?.k;
                    c.reading = c.clipboard.readIncoming(.uris, most_read) catch null;
                }
                if (c.reading == null) try c.done(app, false);
            },
        }
    }
    fn done(c: *Carry, app: *App, good: bool) !void {
        c.dropReading();
        letGo(app, false);
        try c.clipboard.finishIncoming(good);
    }

    /// One turn. Gives back what to wait for: more of the list that is being read.
    pub fn step(c: *Carry, app: *App, now: u64) !?struct { fd: sys.fd_t, until: u64 } {
        try c.draw(app);
        const r = if (c.reading) |*r| r else return null;
        const whole = r.step(now) catch {
            try c.done(app, false);
            return null;
        };
        if (!whole) return .{ .fd = r.fd, .until = r.until };
        var arena: std.heap.ArenaAllocator = .init(app.gpa);
        defer arena.deinit();
        const paths = links.pathsOf(arena.allocator(), r.got.items) catch &.{};
        try c.done(app, paths.len > 0);
        app.keepFiles(paths, c.place);
        return null;
    }
};
