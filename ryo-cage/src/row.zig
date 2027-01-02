//! The workspaces in one row, above all windows side by side (Super + W): each as it looks now, only small. A click goes
//! there, and a window let go on one of them goes there without us.

const std = @import("std");
const paint = @import("paint.zig");
const scene = @import("scene.zig");
const server = @import("server.zig");
const Server = server.Server;
const Shot = @import("card.zig").Shot;
const Rect = @import("region.zig").Rect;
const trim = @import("trim.zig");
const Track = @import("zui").motion.Track;
const Scene = scene.Scene;
const Error = scene.Error;

/// A small screen is so much of the height that windows may have, and they never take more of the width than this.
const tall = 1.0 / 9.0;
const widest = 0.9;
/// Room in units: between two of them, and above and below the row.
const between = 16;
const beside = 20;
/// The line around each, and around the one that is shown.
const thin = 1;
const thick = 3;

pub const Row = struct {
    /// The first of its numbers for `paint.List`; 0 for none yet.
    keys: u64 = 0,
    /// The desktop picture with smaller copies of itself: the card would leave out most of a large one.
    wall: ?Shot = null,
    wall_turn: u1 = 0,
    /// How much each of them is the one that is shown, or the one under the mouse.
    shown: [server.most_desks]Track = @splat(.{}),
    lit: [server.most_desks]Track = @splat(.{}),
    /// Under the mouse.
    over: ?u8 = null,

    const Key = enum(u8) { wall, back = server.most_desks, line = 2 * server.most_desks, count = 3 * server.most_desks };

    fn key(q: *Row, v: *Server, which: Key, i: usize) u64 {
        if (q.keys == 0) {
            q.keys = v.keys + 1;
            v.keys += @backingInt(Key.count);
        }
        return q.keys + @backingInt(which) + i;
    }

    /// Nobody looks at it any more.
    pub fn drop(q: *Row) void {
        if (q.wall) |*w| w.deinit();
        q.wall = null;
        q.over = null;
    }

    /// How much room it takes at the top of `yard`. With one workspace there is nothing to choose.
    pub fn room(v: *const Server) i32 {
        if (v.desks < 2) return 0;
        return @as(i32, @intFromFloat(@ceil(sizeOf(v)[1]))) + 2 * beside;
    }

    fn sizeOf(v: *const Server) [2]f32 {
        const yard = scene.floats(v.yard());
        const all = scene.floats(v.screen.logical());
        const n: f32 = @floatFromInt(v.desks);
        const wide = @min(yard[3] * tall * all[2] / all[3], (yard[2] * widest - between * (n - 1)) / n);
        return .{ @max(1, wide), @max(1, wide * all[3] / all[2]) };
    }

    /// Where one of them is, in units.
    pub fn at(v: *const Server, i: usize) [4]f32 {
        const yard = scene.floats(v.yard());
        const s = sizeOf(v);
        const n: f32 = @floatFromInt(v.desks);
        const first = yard[0] + (yard[2] - n * s[0] - (n - 1) * between) / 2;
        return .{ first + @as(f32, @floatFromInt(i)) * (s[0] + between), yard[1] + beside, s[0], s[1] };
    }

    /// The workspace at a place of the screen.
    pub fn pick(v: *const Server, x: f64, y: f64) ?u8 {
        if (v.desks < 2) return null;
        return for (0..v.desks) |i| {
            const a = at(v, i);
            if (x >= a[0] and y >= a[1] and x < a[0] + a[2] and y < a[1] + a[3]) break @intCast(i);
        } else null;
    }

    /// `much`: it comes down from the edge as the windows go to their places.
    pub fn draw(q: *Row, s: *Scene, v: *Server, much: f32, list: *paint.List) Error!void {
        if (v.desks < 2 or much == 0) return;
        try s.mixDots();
        try q.takeWall(s, v);
        const per = @as(f32, @floatFromInt(list.scale)) / 120;
        const screen = scene.floats(v.screen.logical());
        for (0..v.desks) |i| {
            var a = at(v, i);
            a[1] -= @as(f32, @floatFromInt(room(v))) * (1 - much);
            const p = [4]f32{ @round(a[0] * per), @round(a[1] * per), @round(a[2] * per), @round(a[3] * per) };
            const round = trim.Cards.roundOf(&s.style) * per;
            const clip: paint.Clip = .{ .x0 = p[0], .y0 = p[1], .x1 = p[0] + p[2], .y1 = p[1] + p[3], .radius = round, .exponent = s.style.corner.exponent };
            const own: paint.List.Own = .{ .key = q.key(v, .wall, i), .pose = p, .clip = clip, .opacity = much };
            if (q.wall) |*w| try list.addShot(w, own) else if (if (s.with_wall) s.wall.plate else null) |_| try list.addPlate(&s.wall.plate.?, own) else try list.addPlate(&s.dark.?, own);
            const fit = p[2] / screen[2];
            for (v.windows.items) |w| {
                if (w.desk != i or w.kind != .window or !w.shown or w.minimized) continue;
                // One in the hand is where the hand is.
                if (s.spread.lifted) |l| if (l.window == w.root()) continue;
                const r = scene.floats(w.place());
                const spot = [4]f32{ p[0] + r[0] * fit, p[1] + r[1] * fit, r[2] * fit, r[3] * fit };
                if (!(spot[2] > 0 and spot[3] > 0)) continue;
                const from = list.items.items.len;
                if (v.screen.card) |gpu| {
                    const face = try s.face(v, w, gpu) orelse continue;
                    try list.addShot(&face.shot, .{ .key = face.key, .pose = spot, .clip = clip, .opacity = much });
                } else try s.addSmall(v, w, spot, clip, list);
                // It is there a second time, large.
                for (list.items.items[from..]) |*e| e.key |= 1 << 62;
            }
            const is = s.toward(&q.shown[i], i == v.desk);
            const lit = s.toward(&q.lit[i], q.over == @as(u8, @intCast(i)));
            try s.addRing(list, p, round, thin * per, &s.idle.?, q.key(v, .back, i), much);
            const k = @max(is, lit * 0.5);
            try s.addRing(list, p, round, (thin + (thick - thin) * k) * per, &s.cool.?, q.key(v, .line, i), k * much);
        }
    }

    fn takeWall(q: *Row, s: *Scene, v: *Server) Error!void {
        const card = v.screen.card orelse return;
        if (!s.with_wall or s.wall.plate == null) return;
        if (q.wall) |*w| {
            if (w.usable() and q.wall_turn == s.wall.turn and w.width == v.screen.width and w.height == v.screen.height) return;
            w.deinit();
            q.wall = null;
        }
        s.part.items.clearRetainingCapacity();
        s.part.clip = null;
        const all: Rect = .of(0, 0, @intCast(v.screen.width), @intCast(v.screen.height));
        try s.part.addPlate(&s.wall.plate.?, .{ .key = s.key(v, .wall), .rect = all });
        var shot = card.makeShot(v.screen.width, v.screen.height, true) catch |err| return if (err == error.Lost) err else {};
        errdefer shot.deinit();
        card.shoot(&shot, &s.part, all, true) catch |err| {
            if (err == error.Lost) return err;
            shot.deinit();
            return;
        };
        q.wall = shot;
        q.wall_turn = s.wall.turn;
    }
};
