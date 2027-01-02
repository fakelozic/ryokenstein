//! All windows side by side, as Super + W shows them.
//!
//! There is no panel with small pictures on it: the windows themselves go from where they are to a place of their own,
//! get smaller on the way, and come back when one is taken or the person gives up. They go on drawing meanwhile. Who is
//! left of another one stays left of it, and who is above stays above, so one finds a window where it was.
//!
//! `focus.zig` says which windows and which of them is the one now, `lay` where each of them goes, and `scene.zig` calls
//! `draw` for a window where it would draw it otherwise, so what lies above what never changes.

const std = @import("std");
const zui = @import("zui");
const paint = @import("paint.zig");
const scene = @import("scene.zig");
const Window = @import("window.zig").Window;
const Server = @import("server.zig").Server;
const Shell = @import("shell.zig").Shell;
const Way = @import("shortcuts.zig").Way;
const Rect = @import("region.zig").Rect;
const Scene = scene.Scene;
const Glide = scene.Glide;
const Track = zui.motion.Track;
const Error = scene.Error;
const Row = @import("row.zig").Row;

/// More windows than this are not shown.
pub const most = 64;

/// Room in units: between two windows, between two rows (an icon and a name lie there), and around all of them.
const between = 40;
const rows_apart = 76;
const around = 32;
/// How large the icon is. It lies on the lower edge of its window, half of it below.
const icon = 48;
/// The button that closes the window lies on its corner.
const shut = 28;
/// The line that is around every window gets so wide at the one it would be now.
const thin = 1;
const thick = 3;
/// How dark the desktop gets behind them.
const dark = 0.38;

/// Where a window goes, in units, and in which row.
pub const Slot = struct { at: [4]f32, row: usize };

/// A place for each of these windows in `area`, as large as all of them can be, but never larger than it is. They are
/// laid in rows: the way GNOME does it, and for the same reason. Rows are filled from above to below and each of them
/// from left to right, by where the middles of the windows are.
pub fn lay(places: []const Rect, area: Rect, out: []Slot) void {
    const n = places.len;
    if (n == 0) return;
    var order: [most]usize = undefined;
    var best: [most]usize = undefined;
    for (order[0..n], 0..) |*o, i| o.* = i;
    std.mem.sort(usize, order[0..n], places, higher);

    // With many there is less room for anything but them.
    const full = [2]f32{ @floatFromInt(@max(1, area.width())), @floatFromInt(@max(1, area.height())) };
    const tight: f32 = if (n > 16) 0.6 else 1;
    const gap = [2]f32{ @min(between * tight, full[0] / 40), @min(rows_apart * tight, full[1] / 12) };

    var scale: f32 = 0;
    var ends: [most]usize = undefined;
    var rows: usize = 0;
    for (1..@min(n, 12) + 1) |want| {
        var new = order;
        var to: [most]usize = undefined;
        const s, const got = fill(places, full, gap, want, new[0..n], &to);
        // One row more has to be worth it.
        if (s > scale * 1.02) {
            scale = s;
            rows = got;
            ends = to;
            best = new;
        }
    }

    var high: f32 = gap[1] * @as(f32, @floatFromInt(rows - 1));
    var from: usize = 0;
    for (ends[0..rows]) |end| {
        high += tallest(places, best[from..end], full) * scale;
        from = end;
    }
    var y = @as(f32, @floatFromInt(area.y0)) + (full[1] - high) / 2;
    from = 0;
    for (ends[0..rows], 0..) |end, row| {
        const in = best[from..end];
        const tall = tallest(places, in, full) * scale;
        var wide = gap[0] * @as(f32, @floatFromInt(in.len - 1));
        for (in) |i| wide += sizeOf(places[i], full)[0] * scale;
        var x = @as(f32, @floatFromInt(area.x0)) + (full[0] - wide) / 2;
        for (in) |i| {
            const room = sizeOf(places[i], full);
            const own = ownSize(places[i]);
            // In a place that is larger than the window it lies in the middle.
            const fit = @min(1, room[0] * scale / own[0]);
            const w = own[0] * fit;
            const h = own[1] * fit;
            out[i] = .{ .at = .{ x + (room[0] * scale - w) / 2, y + (tall - h) / 2, w, h }, .row = row };
            x += room[0] * scale + gap[0];
        }
        y += tall + gap[1];
        from = end;
    }
}

fn ownSize(r: Rect) [2]f32 {
    return .{ @floatFromInt(@max(1, r.width())), @floatFromInt(@max(1, r.height())) };
}

/// How much room a window asks for. A small one asks for more than it is, so that one can still see what is in it
/// beside a large one.
fn sizeOf(r: Rect, full: [2]f32) [2]f32 {
    const own = ownSize(r);
    const more = 1.5 - 0.5 * @min(1, own[1] / full[1]);
    return .{ own[0] * more, own[1] * more };
}

fn tallest(places: []const Rect, in: []const usize, full: [2]f32) f32 {
    var high: f32 = 0;
    for (in) |i| high = @max(high, sizeOf(places[i], full)[1]);
    return high;
}

fn higher(places: []const Rect, a: usize, b: usize) bool {
    return places[a].y0 + places[a].y1 < places[b].y0 + places[b].y1;
}
fn lefter(places: []const Rect, a: usize, b: usize) bool {
    return places[a].x0 + places[a].x1 < places[b].x0 + places[b].x1;
}

/// Puts them into so many rows, and says how large they can be then and how many rows there are.
fn fill(places: []const Rect, full: [2]f32, gap: [2]f32, want: usize, order: []usize, ends: *[most]usize) struct { f32, usize } {
    var total: f32 = 0;
    for (order) |i| total += sizeOf(places[i], full)[0];
    const ideal = total / @as(f32, @floatFromInt(want));
    var rows: usize = 0;
    var i: usize = 0;
    var high: f32 = 0;
    var scale: f32 = 1;
    while (i < order.len) {
        const from = i;
        var wide: f32 = 0;
        while (i < order.len) : (i += 1) {
            const w = sizeOf(places[order[i]], full)[0];
            // The next one still belongs here if the row gets nearer to its share with it.
            if (i > from and rows + 1 < want and @abs(ideal - wide - w) >= @abs(ideal - wide)) break;
            wide += w;
        }
        const in = order[from..i];
        std.mem.sort(usize, in, places, lefter);
        high += tallest(places, in, full);
        scale = @min(scale, @max(1, full[0] - gap[0] * @as(f32, @floatFromInt(in.len - 1))) / wide);
        ends[rows] = i;
        rows += 1;
    }
    scale = @min(scale, @max(1, full[1] - gap[1] * @as(f32, @floatFromInt(rows - 1))) / high);
    return .{ scale, rows };
}

pub const Spread = struct {
    /// They are side by side, or on their way there. Otherwise they are on their way back.
    on: bool = false,
    all: [most + 16]One = undefined,
    count: usize = 0,
    /// How much of it there is: the dark behind it, the icons, the names.
    near: Track = .{},
    /// A window went, so the others have other places.
    stale: bool = false,
    /// The one that would be taken now.
    chosen: ?*const Window = null,
    /// A window in the hand, on its way to another workspace.
    lifted: ?Lifted = null,
    row: Row = .{},

    /// Where the hand is, in units, and where in the window it took hold, from 0 to 1.
    pub const Lifted = struct { window: *Window, hand: [2]f32, grip: [2]f32 };

    const One = struct {
        window: *Window,
        /// How wide its line is, from 0 to 1.
        line: Track = .{},
        key: u64,
        /// Null: it isn't one to choose from. It fades meanwhile.
        slot: ?Slot,
        place: Glide = .{},
        seen: Track = .{ .target = 1, .from = 1 },
    };

    pub fn of(q: *Spread, w: *const Window) ?*One {
        for (q.all[0..q.count]) |*one| if (one.window == w) return one;
        return null;
    }

    /// Begins with these windows. The others that are in sight go, except a dialog: it comes along with its window.
    pub fn open(q: *Spread, s: *Scene, v: *Server, windows: []const *Window) void {
        const moves = s.lively(v) != null;
        // From one workspace to another: what comes from there wasn't in sight before.
        const more = q.on;
        for (v.windows.items) |w| {
            const chosen = std.mem.findScalar(*Window, windows, w.root()) != null;
            // One that is still on its way back turns around where it is.
            if (q.of(w)) |one| {
                one.slot = if (chosen) .{ .at = @splat(0), .row = 0 } else null;
                continue;
            }
            if (!chosen and !v.visible(w)) continue;
            if (q.count == q.all.len) break;
            const d = &w.dress;
            const unseen = more or !v.visible(w);
            var one: One = .{ .window = w, .key = v.nextKey(), .slot = if (chosen) .{ .at = @splat(0), .row = 0 } else null };
            one.place.jump(if (d.moving) d.place.at(s.now) else scene.floats(w.place()));
            one.seen.jump(if (unseen) 0 else if (d.moving) d.seen.value(s.now) else 1) catch {};
            d.rest();
            q.all[q.count] = one;
            q.count += 1;
        }
        q.on = true;
        q.order(v);
        // What was out of sight comes up where it will be.
        for (q.all[0..q.count]) |*one| if (one.slot) |slot| if ((more or !v.visible(one.window)) and one.seen.value(s.now) == 0) one.place.jump(scene.about(slot.at, 0.9));
        q.aim(s, v, moves);
    }

    /// All go back to where they belong.
    pub fn close(q: *Spread, s: *Scene, v: *Server) void {
        if (!q.on) return;
        q.on = false;
        q.lifted = null;
        q.aim(s, v, s.lively(v) != null);
        v.changed();
    }

    /// The window ends.
    pub fn forget(q: *Spread, w: *const Window) void {
        const i = for (q.all[0..q.count], 0..) |*one, i| {
            if (one.window == w) break i;
        } else return;
        if (q.lifted) |l| if (l.window == w) {
            q.lifted = null;
        };
        if (q.chosen == w) q.chosen = null;
        q.count -= 1;
        std.mem.copyForwards(One, q.all[i..q.count], q.all[i + 1 .. q.count + 1]);
        q.stale = true;
    }

    fn older(_: void, a: *const One, b: *const One) bool {
        return a.window.number < b.window.number;
    }
    /// Gives each its place.
    fn order(q: *Spread, v: *const Server) void {
        q.stale = false;
        var places: [most]Rect = undefined;
        var which: [most]*One = undefined;
        var n: usize = 0;
        for (q.all[0..q.count]) |*one| if (one.slot != null and one.window.over == null and n < most) {
            which[n] = one;
            n += 1;
        };
        // Of two on the same spot the older one comes first. Which one is in front would change their places each time.
        std.mem.sort(*One, which[0..n], {}, older);
        for (which[0..n], places[0..n]) |one, *at| at.* = one.window.place();
        const r = v.yard();
        // Above them are the workspaces. Below the last row there is an icon and a name too.
        const area: Rect = .{ .x0 = r.x0 + around, .y0 = r.y0 + @max(around, Row.room(v)), .x1 = r.x1 - around, .y1 = r.y1 - rows_apart };
        var slots: [most]Slot = undefined;
        lay(places[0..n], area, slots[0..n]);
        for (which[0..n], slots[0..n]) |one, slot| one.slot = slot;
        // A dialog lies on its window as it always does.
        for (q.all[0..q.count]) |*one| if (one.slot != null and one.window.over != null) {
            const root = one.window.root();
            const base = q.of(root) orelse {
                one.slot = null;
                continue;
            };
            const to = base.slot orelse continue;
            const from = scene.floats(root.place());
            const own = scene.floats(one.window.place());
            const much = to.at[2] / @max(1, from[2]);
            one.slot = .{ .at = .{ to.at[0] + (own[0] - from[0]) * much, to.at[1] + (own[1] - from[1]) * much, own[2] * much, own[3] * much }, .row = to.row };
        };
    }

    /// Sends each to where it has to be now.
    fn aim(q: *Spread, s: *Scene, v: *Server, moves: bool) void {
        const way = wayOf(s);
        for (q.all[0..q.count]) |*one| {
            const w = one.window;
            const slot = if (q.on) if (one.slot) |slot| slot.at else null else null;
            if (q.inHand(w)) |at| {
                one.place.go(at, Scene.spring(s.style.motion.open / 2), s.now);
            } else if (slot != null or v.visible(w)) one.place.go(slot orelse scene.floats(w.place()), way, s.now);
            one.seen.spring = way;
            one.seen.to(if (if (q.on) one.slot != null else v.visible(w)) 1 else 0, s.now) catch {};
            // In a hand it is where the hand is.
            if (!moves or (!q.on and (v.focus.pulls(w) or v.focus.carries(w)))) {
                one.place.finish();
                one.seen.finish();
            }
        }
        q.near.spring = way;
        q.near.to(if (q.on) 1 else 0, s.now) catch {};
        if (!moves) q.near.finish();
    }

    /// Once for each picture, before anything is listed.
    pub fn step(q: *Spread, s: *Scene, v: *Server) void {
        // The last one to choose from ended.
        if (q.on and v.focus.walking == null) q.close(s, v);
        q.chosen = if (v.focus.choosing()) |walk| walk.now() else null;
        if (q.count == 0 and !q.on and scene.done(q.near, s.now)) return q.near.jump(0) catch {};
        if (q.stale and q.on) q.order(v);
        // A place may change meanwhile, by the app or by a screen of another size.
        q.aim(s, v, s.lively(v) != null);
        const rests = scene.done(q.near, s.now) and for (q.all[0..q.count]) |*one| {
            if (!one.place.resting(s.now) or !scene.done(one.seen, s.now)) break false;
        } else true;
        if (!rests) {
            s.moving = true;
        } else if (!q.on) {
            q.count = 0;
            s.dropFaces();
        }
    }

    /// The desktop steps back.
    pub fn addDark(q: *Spread, s: *Scene, v: *Server, list: *paint.List) Error!void {
        const much = std.math.clamp(q.near.value(s.now), 0, 1);
        if (much == 0) return;
        try s.pen.dot(&s.dark, 0);
        try list.addPlate(&s.dark.?, .{ .key = s.key(v, .dark), .rect = .of(0, 0, @intCast(v.screen.width), @intCast(v.screen.height)), .opacity = much * dark });
    }

    /// One of the windows, where it is now.
    pub fn draw(q: *Spread, s: *Scene, v: *Server, one: *One, list: *paint.List) Error!void {
        // It is above all others then.
        if (q.inHand(one.window) != null) return;
        return q.drawOne(s, v, one, list);
    }

    fn drawOne(q: *Spread, s: *Scene, v: *Server, one: *One, list: *paint.List) Error!void {
        const w = one.window;
        const seen = std.math.clamp(one.seen.value(s.now), 0, 1);
        if (seen == 0) return;
        const r = onPixels(one.place.at(s.now), list.scale);
        if (r.empty()) return;
        // One that fills the screen has no corners and no shadow. It gets them on the way.
        const plain = if (w.xwin) |x| x.plain() else false;
        const much: f32 = if (plain) 0 else if (w.goal.mode == .normal) 1 else std.math.clamp(q.near.value(s.now), 0, 1);
        if (much == 1) try s.addShade(v, w, r, seen, list) else if (much > 0) try s.addShadeOf(v, &w.dress, r, false, much * seen, list);
        const at = scene.floats(r);
        const clip: paint.Clip = .{
            .x0 = at[0],
            .y0 = at[1],
            .x1 = at[0] + at[2],
            .y1 = at[1] + at[3],
            .radius = s.style.corner.radius * much * @as(f32, @floatFromInt(list.scale)) / 120,
            .exponent = s.style.corner.exponent,
        };
        const gpu = v.screen.card orelse return s.addSmall(v, w, at, clip, list);
        const face = try s.face(v, w, gpu) orelse return;
        try list.addShot(&face.shot, .{ .key = face.key, .pose = at, .clip = clip, .opacity = seen });
        // The line it has anyway gets wider.
        const k = s.toward(&one.line, q.on and w == q.chosen) * std.math.clamp(q.near.value(s.now), 0, 1);
        if (k == 0) return;
        try s.mixDots();
        try s.addRing(list, at, clip.radius, (thin + (thick - thin) * k) * @as(f32, @floatFromInt(list.scale)) / 120, &s.cool.?, one.key, k * seen);
    }

    /// Whether there is anything of it on the screen.
    pub fn busy(q: *const Spread, now: u64) bool {
        return q.on or q.count > 0 or !scene.done(q.near, now);
    }

    /// Takes one up, or moves it on: `hand` is where the mouse is.
    pub fn lift(q: *Spread, w: *Window, hand: [2]f64) void {
        const to: [2]f32 = .{ @floatCast(hand[0]), @floatCast(hand[1]) };
        if (q.lifted) |*l| {
            l.hand = to;
            return;
        }
        const a = ((q.of(w) orelse return).slot orelse return).at;
        q.lifted = .{ .window = w, .hand = to, .grip = .{ (to[0] - a[0]) / @max(1, a[2]), (to[1] - a[1]) / @max(1, a[3]) } };
    }

    /// Where a window in the hand is: as large as it would look on a workspace, so one sees where it goes.
    fn inHand(q: *const Spread, w: *Window) ?[4]f32 {
        const l = q.lifted orelse return null;
        if (!q.on or l.window != w.root()) return null;
        const v = w.surface.client.server;
        const all = scene.floats(l.window.place());
        // A dialog lies on its window here too.
        const own = scene.floats(w.place());
        const much = @min(1, Row.at(v, 0)[2] / @as(f32, @floatFromInt(@max(1, v.screen.logical().width()))) * 1.5);
        return .{
            l.hand[0] - (l.grip[0] * all[2] + all[0] - own[0]) * much,
            l.hand[1] - (l.grip[1] * all[3] + all[1] - own[1]) * much,
            own[2] * much,
            own[3] * much,
        };
    }

    /// What lies over them: the workspaces, their icons, and the name and the button of the one it would be now.
    pub fn addSigns(q: *Spread, s: *Scene, v: *Server, list: *paint.List) Error!void {
        try q.row.draw(s, v, std.math.clamp(q.near.value(s.now), 0, 1), list);
        if (q.lifted != null) for (q.all[0..q.count]) |*one| if (q.inHand(one.window) != null) try q.drawOne(s, v, one, list);
        // They are gone before the windows are back.
        const much = std.math.clamp(q.near.value(s.now) * 2 - 1, 0, 1);
        if (much == 0) return;
        const per = @as(f32, @floatFromInt(list.scale)) / 120;
        const now: ?*One = if (q.chosen) |w| q.of(w) else null;
        const side: i32 = @intFromFloat(@round(icon * per));
        for (q.all[0..q.count], 0..) |*one, i| {
            if (one.slot == null or one.window.over != null or q.inHand(one.window) != null) continue;
            const r = onPixels(one.place.at(s.now), list.scale);
            const plate = try s.icons.at(Shell.appOf(one.window), @intCast(side)) orelse continue;
            try list.addPlate(plate, .{ .key = s.key(v, .icon) + i, .rect = .of(@divFloor(r.x0 + r.x1 - side, 2), r.y1 - @divFloor(side, 2), side, side), .opacity = much });
        }
        const one = now orelse return;
        const w = one.window;
        if (q.lifted != null) return;
        const r = onPixels(one.place.at(s.now), list.scale);
        const title = if (w.title.len > 0) w.title else if (w.app_id.len > 0) w.app_id else "Window";
        var hash: std.hash.Wyhash = .init(s.version);
        hash.update(title);
        const is = hash.final() | 1;
        if (s.name == null or s.name_is != is) {
            try s.pen.tag(&s.name, short(title), null, &s.style, list.scale);
            s.name_is = is;
        }
        const wide: i32 = @intCast(s.name.?.picture.width);
        const high: i32 = @intCast(s.name.?.picture.height);
        const screen: i32 = @intCast(v.screen.width);
        const x = std.math.clamp(@divFloor(r.x0 + r.x1 - wide, 2), 0, @max(0, screen - wide));
        const below: i32 = @intFromFloat(@round((icon / 2 + 6) * per));
        try list.addPlate(&s.name.?, .{ .key = s.key(v, .name), .rect = .of(x, r.y1 + below, wide, high), .opacity = much });

        if (s.shut == null or s.shut_is != s.version) {
            try s.pen.shutter(&s.shut, shut, &s.style, list.scale);
            s.shut_is = s.version;
        }
        const big: i32 = @intCast(s.shut.?.picture.width);
        try list.addPlate(&s.shut.?, .{ .key = s.key(v, .shut), .rect = .of(r.x1 - @divFloor(big, 2), r.y0 - @divFloor(big, 2), big, big), .opacity = much });
    }

    /// The window at a place of the screen, in units.
    pub fn pick(q: *const Spread, x: f64, y: f64) ?*Window {
        // The later one lies above: a dialog on its window. The choice is the window then.
        var i = q.count;
        while (i > 0) {
            i -= 1;
            const one = &q.all[i];
            const a = (one.slot orelse continue).at;
            if (x >= a[0] and y >= a[1] and x < a[0] + a[2] and y < a[1] + a[3]) return one.window.root();
        }
        return null;
    }

    /// Whether that is the button that closes this one.
    pub fn onShut(q: *Spread, w: *const Window, x: f64, y: f64) bool {
        const a = ((q.of(w) orelse return false).slot orelse return false).at;
        return std.math.hypot(x - a[0] - a[2], y - a[1]) <= shut / 2 + 2;
    }

    /// The one beside another. At the end of a row it goes on with the next.
    pub fn beside(q: *Spread, from: *Window, way: Way) *Window {
        const own = (q.of(from) orelse return from).slot orelse return from;
        var best = from;
        var least: f32 = std.math.inf(f32);
        const rows: f32 = @floatFromInt(rowsOf(q));
        for (q.all[0..q.count]) |*one| {
            const slot = one.slot orelse continue;
            if (one.window == from or one.window.over != null) continue;
            const x = slot.at[0] + slot.at[2] / 2 - own.at[0] - own.at[2] / 2;
            const row = @as(f32, @floatFromInt(slot.row)) - @as(f32, @floatFromInt(own.row));
            const far: f32 = switch (way) {
                // As one long line of windows, whose end is beside its beginning.
                .left, .right => far: {
                    const along = (row * 1e5 + x) * @as(f32, if (way == .right) 1 else -1);
                    break :far if (along > 0) along else along + rows * 1e5 * 2;
                },
                .up, .down => far: {
                    const down = if (way == .down) row else -row;
                    if (down <= 0) continue;
                    break :far down * 1e5 + @abs(x);
                },
            };
            if (far < least) {
                least = far;
                best = one.window;
            }
        }
        return best;
    }

    fn rowsOf(q: *const Spread) usize {
        var n: usize = 0;
        for (q.all[0..q.count]) |*one| if (one.slot) |slot| {
            n = @max(n, slot.row + 1);
        };
        return n;
    }
};

/// They go further than a window that goes to an edge, so they take longer. How fast all motion is, a person chooses.
fn wayOf(s: *const Scene) zui.motion.Spring {
    return Scene.spring(@min(2000, s.style.motion.move + s.style.motion.move / 2));
}

/// As much of a name as one reads in passing.
fn short(title: []const u8) []const u8 {
    if (title.len <= 90) return title;
    var end: usize = 90;
    // Not in the middle of a letter.
    while (end > 0 and title[end] & 0xc0 == 0x80) end -= 1;
    return title[0..end];
}

/// On whole pixels, so its line and its shadow fit to it.
fn onPixels(at: [4]f32, scale: u32) Rect {
    const per = @as(f32, @floatFromInt(scale)) / 120;
    for (at) |x| if (!(@abs(x) < 1 << 20)) return .{};
    return .{
        .x0 = @intFromFloat(@round(at[0] * per)),
        .y0 = @intFromFloat(@round(at[1] * per)),
        .x1 = @intFromFloat(@round((at[0] + at[2]) * per)),
        .y1 = @intFromFloat(@round((at[1] + at[3]) * per)),
    };
}

test "windows side by side never touch, none is larger than it is, and all are in the area" {
    var random = std.Random.DefaultPrng.init(std.testing.random_seed);
    const rnd = random.random();
    for (0..600) |_| {
        var places: [most]Rect = undefined;
        var slots: [most]Slot = undefined;
        const n = rnd.intRangeAtMost(usize, 1, most);
        for (places[0..n]) |*r| r.* = .of(rnd.intRangeAtMost(i32, -4000, 4000), rnd.intRangeAtMost(i32, -2000, 3000), rnd.intRangeAtMost(i32, 0, 5000), rnd.intRangeAtMost(i32, 0, 3000));
        const area: Rect = .of(rnd.intRangeAtMost(i32, 0, 90), 36, rnd.intRangeAtMost(i32, 700, 3840), rnd.intRangeAtMost(i32, 400, 2160));
        lay(places[0..n], area, slots[0..n]);
        const all = scene.floats(area);
        for (slots[0..n], places[0..n], 0..) |s, r, i| {
            const a = s.at;
            try std.testing.expect(a[2] > 0 and a[3] > 0);
            try std.testing.expect(a[0] >= all[0] - 0.5 and a[1] >= all[1] - 0.5 and a[0] + a[2] <= all[0] + all[2] + 0.5 and a[1] + a[3] <= all[1] + all[3] + 0.5);
            try std.testing.expect(a[2] <= ownSize(r)[0] + 0.01 and a[3] <= ownSize(r)[1] + 0.01);
            for (slots[0..i]) |o| {
                const b = o.at;
                try std.testing.expect(a[0] >= b[0] + b[2] + 1 or b[0] >= a[0] + a[2] + 1 or a[1] >= b[1] + b[3] + 1 or b[1] >= a[1] + a[3] + 1);
            }
        }
    }
}

test "who is left of another window stays left of it, and who is above stays above" {
    // Four in the corners of a screen, in no order.
    const places = [_]Rect{ .of(1000, 600, 800, 400), .of(50, 60, 700, 420), .of(80, 620, 760, 380), .of(1050, 50, 760, 430) };
    var slots: [4]Slot = undefined;
    lay(&places, .of(0, 36, 1920, 980), &slots);
    try std.testing.expect(slots[1].row == 0 and slots[3].row == 0 and slots[0].row == 1 and slots[2].row == 1);
    try std.testing.expect(slots[1].at[0] < slots[3].at[0] and slots[2].at[0] < slots[0].at[0]);
}
