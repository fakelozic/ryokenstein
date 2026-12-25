//! The pictures behind the words on one screen (sky.zig): each is painted once and handed over. After that only a word
//! goes out for a brighter or darker light, and none at all while nobody sees it.

const std = @import("std");
const zui = @import("zui");
const wire = @import("desk");
const sky = @import("sky.zig");
const p = zui.wl.protocol;
const surface = zui.surface;
const sys = zui.os.sys;
const Alpha = wire.wp_alpha_modifier_v1;
const AlphaSurface = wire.wp_alpha_modifier_surface_v1;

/// What the window program must know for it.
pub const Needs = struct {
    display: *surface.Display,
    parts: u32,
    alpha: u32,

    pub fn of(display: *surface.Display) !Needs {
        if (display.viewporter == 0) return error.Missing;
        return .{
            .display = display,
            .parts = try display.bindRange(p.wl_subcompositor, 1, 1) orelse return error.Missing,
            .alpha = try display.bindRange(Alpha, 1, 1) orelse return error.Missing,
        };
    }
};

const Picture = struct {
    surface: u32 = 0,
    part: u32 = 0,
    view: u32 = 0,
    alpha: u32 = 0,
    pool: surface.shm.Pool = .{},
    painted: bool = false,
    /// How much of it is seen, as it was said last.
    said: u32 = most,

    const most = std.math.maxInt(u32);
};

pub const Behind = struct {
    needs: Needs,
    pictures: [sky.most]Picture = @splat(.{}),
    wish: ?sky.Wish = null,
    /// In units, and in the screen's own pixels.
    size: [2]u32 = .{ 0, 0 },
    fine: [2]u32 = .{ 0, 0 },
    /// The window program says here that a picture was seen: only then comes another light.
    told: u32 = 0,

    /// Under `root`, the lock surface. They are there with its first picture.
    pub fn init(b: *Behind, needs: Needs, root: u32) !void {
        b.* = .{ .needs = needs };
        const c = &needs.display.conn;
        for (&b.pictures) |*x| {
            x.surface = try p.wl_compositor.create_surface(c, needs.display.compositor);
            // Each right under the words, so it lies over those before it.
            x.part = try p.wl_subcompositor.get_subsurface(c, needs.parts, x.surface, root);
            try p.wl_subsurface.place_below(c, x.part, root);
            try p.wl_subsurface.set_desync(c, x.part);
            x.view = try p.wp_viewporter.get_viewport(c, needs.display.viewporter, x.surface);
            x.alpha = try Alpha.get_surface(c, needs.alpha, x.surface);
        }
    }
    pub fn deinit(b: *Behind) void {
        const c = &b.needs.display.conn;
        for (&b.pictures) |*x| {
            x.pool.deinit(c);
            if (x.alpha != 0) AlphaSurface.destroy(c, x.alpha) catch {};
            if (x.view != 0) p.wp_viewport.destroy(c, x.view) catch {};
            if (x.part != 0) p.wl_subsurface.destroy(c, x.part) catch {};
            if (x.surface != 0) p.wl_surface.destroy(c, x.surface) catch {};
        }
    }

    pub fn handle(b: *Behind, m: zui.wl.Message) !bool {
        if (b.told != 0 and m.id == b.told) {
            b.told = 0;
            return true;
        }
        for (&b.pictures) |*x| if (x.pool.handle(m)) {
            // It has its own copy now, so ours isn't needed: many millions of pixels each.
            x.pool.deinit(&b.needs.display.conn);
            return true;
        };
        return false;
    }

    /// Another size or wallpaper: they are painted again, one after the other.
    pub fn fit(b: *Behind, wish: *const sky.Wish, size: [2]u32, fine: [2]u32) void {
        if (b.wish) |*w| if (std.meta.eql(w.*, wish.*) and std.meta.eql(b.size, size) and std.meta.eql(b.fine, fine)) return;
        b.wish = wish.*;
        b.size = size;
        b.fine = fine;
        for (&b.pictures) |*x| x.painted = false;
    }

    /// The pictures this light needs, and one more that it may need later. True: some are still to be painted.
    pub fn paint(b: *Behind, gpa: std.mem.Allocator, env: sys.Environ, light: f32) !bool {
        const wish = if (b.wish) |*w| w else return false;
        const much = sky.seen(wish.kind, light);
        var more = false;
        var one = false;
        for (b.pictures[0..wish.kind.pictures()], much[0..wish.kind.pictures()], 0..) |*x, s, i| {
            if (x.painted) continue;
            if (s == 0) {
                // The first picture of all doesn't wait for these.
                if (one or !b.shown()) {
                    more = true;
                    continue;
                }
                one = true;
            }
            try b.paintOne(gpa, env, wish, x, i);
        }
        return more;
    }
    fn shown(b: *const Behind) bool {
        for (&b.pictures) |*x| if (x.painted) return true;
        return false;
    }
    fn paintOne(b: *Behind, gpa: std.mem.Allocator, env: sys.Environ, wish: *const sky.Wish, x: *Picture, i: usize) !void {
        const c = &b.needs.display.conn;
        try x.pool.resize(c, b.needs.display.shm, b.fine[0], b.fine[1], .xrgb8888, 1);
        sky.paint(gpa, env, wish, i, x.pool.pixels(0), b.fine[0], b.fine[1]);
        try p.wl_surface.attach(c, x.surface, x.pool.buffers[0].id, 0, 0);
        x.pool.markBusy(0);
        try p.wl_surface.damage_buffer(c, x.surface, 0, 0, @intCast(b.fine[0]), @intCast(b.fine[1]));
        try p.wp_viewport.set_destination(c, x.view, @intCast(b.size[0]), @intCast(b.size[1]));
        if (!x.painted and x.said == Picture.most) {
            // Not to be seen before `shine` has said how much of it.
            try AlphaSurface.set_multiplier(c, x.alpha, 0);
            x.said = 0;
        }
        try p.wl_surface.commit(c, x.surface);
        x.painted = true;
    }

    /// Whether another light may be said: the last one was seen.
    pub fn ready(b: *const Behind) bool {
        return b.told == 0;
    }

    /// How bright it is from now on.
    pub fn shine(b: *Behind, light: f32) !void {
        const wish = if (b.wish) |*w| w else return;
        if (!b.ready()) return;
        const c = &b.needs.display.conn;
        var changed: [sky.most]bool = @splat(false);
        var top: usize = 0;
        var any = false;
        for (&b.pictures, sky.seen(wish.kind, light), &changed, 0..) |*x, much, *ch, i| {
            if (much > 0) top = i;
            const s: u32 = @intFromFloat(@round(@as(f64, much) * 0xffff) * 0x10001);
            if (s == x.said) continue;
            x.said = s;
            try AlphaSurface.set_multiplier(c, x.alpha, s);
            ch.* = true;
            any = true;
        }
        if (!any) return;
        // The uppermost is always seen, if any is.
        b.told = try p.wl_surface.frame(c, b.pictures[top].surface);
        changed[top] = true;
        for (&b.pictures, changed) |*x, ch| if (ch) try p.wl_surface.commit(c, x.surface);
    }
};
