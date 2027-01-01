//! Shaking the mouse makes the pointer large for a moment, so one sees where it is.
//!
//! A shake is a long way in a small place: within most of a second the mouse goes more than four times as far as the
//! place it stays in is wide. Going somewhere, drawing a circle or two, or a hand that trembles isn't that.
//!
//! The large pointer is drawn once and made smaller for every picture on the way there and back. Drawing it anew each
//! time takes 15 to 45 thousandths of a second, as long as two to five pictures have.

const std = @import("std");
const cursor = @import("cursor.zig");
const Server = @import("server.zig").Server;
const Track = @import("zui").motion.Track;
const Image = cursor.Image;
const Allocator = std.mem.Allocator;

/// So many times as large as it is.
pub const most = 4;
/// What counts as one shake happens within so many milliseconds.
const within = 800;
/// So many times further than the place is wide.
const back_and_forth = 4;
/// The place is at least this wide, in units: on a shaking table the mouse moves too.
const least = 100;
/// It stays large for so many milliseconds after the last shake.
pub const stays = 500;
/// A fast mouse tells a thousand places a second. One of this many milliseconds says as much about a shake.
const apart = 12;

pub const Find = struct {
    on: bool = true,
    /// Where the hand was, in units. The edge of the screen doesn't stop a hand.
    at: [2]f64 = .{ 0, 0 },
    way: [within / apart + 2]Place = undefined,
    count: usize = 0,
    /// Large until then.
    until: ?u32 = null,
    size: Track = .{ .target = 1, .from = 1, .spring = .{ .duration = 220 * std.time.ns_per_ms } },
    /// How large it is in the newest picture.
    drawn: f32 = 1,
    /// The pointer at its largest, and what that was drawn for.
    large: ?struct { image: Image, of: Of } = null,
    /// The pointer as it is now, and the `cursor_version` it belongs to.
    now: ?struct { image: Image, version: u64 } = null,

    const Place = struct { time: u32, at: [2]f64 };
    const Of = struct { kind: cursor.Kind, body: cursor.Body, scale: u32 };

    pub fn deinit(f: *Find, gpa: Allocator) void {
        if (f.large) |*l| l.image.deinit(gpa);
        if (f.now) |*n| n.image.deinit(gpa);
        f.large = null;
        f.now = null;
    }

    /// The hand went this far, in units.
    pub fn moved(f: *Find, v: *Server, by: [2]f64) void {
        // With a button down one draws, marks or drags: there, back and forth is work.
        if (!f.on or v.focus.button_count > 0) {
            f.count = 0;
            return;
        }
        for (&f.at, by) |*a, b| a.* += b;
        if (f.count > 0 and v.time -% f.way[f.count - 1].time < apart) return;
        var old: usize = 0;
        while (old < f.count and (v.time -% f.way[old].time > within or f.count - old == f.way.len)) old += 1;
        f.count -= old;
        std.mem.copyForwards(Place, f.way[0..f.count], f.way[old..][0..f.count]);
        f.way[f.count] = .{ .time = v.time, .at = f.at };
        f.count += 1;
        if (!shaken(f.way[0..f.count])) return;
        f.until = v.time +% stays;
        f.grow(v, most);
    }

    fn shaken(way: []const Place) bool {
        var low = way[0].at;
        var high = low;
        var far: f64 = 0;
        for (way[1..], way[0 .. way.len - 1]) |b, a| {
            far += std.math.hypot(b.at[0] - a.at[0], b.at[1] - a.at[1]);
            for (&low, &high, b.at) |*l, *h, p| {
                l.* = @min(l.*, p);
                h.* = @max(h.*, p);
            }
        }
        const wide = std.math.hypot(high[0] - low[0], high[1] - low[1]);
        return wide >= least and far > wide * back_and_forth;
    }

    fn grow(f: *Find, v: *Server, to: f64) void {
        if (f.size.target == to) return;
        if (v.scene.style.motion.on) f.size.to(to, v.scene.now) catch {} else f.size.jump(to) catch {};
        v.changed();
    }

    /// The end of a turn: has it been large for long enough?
    pub fn work(f: *Find, v: *Server) void {
        const left = f.due(v.time) orelse return;
        if (left > 0 and f.on) return;
        f.until = null;
        f.grow(v, 1);
    }

    /// In how many milliseconds it gets smaller again.
    pub fn due(f: *const Find, now: u32) ?u32 {
        const left = (f.until orelse return null) -% now;
        return if (left > 1 << 31) 0 else left;
    }

    /// A picture begins: how large is the pointer in it?
    pub fn step(f: *Find, v: *Server) void {
        const s = f.size.sample(v.scene.now);
        if (s.value != f.drawn) {
            f.drawn = s.value;
            v.focus.cursor_version += 1;
        }
        if (f.drawn == 1) f.deinit(v.gpa);
    }

    /// Whether it goes on after this picture.
    pub fn moving(f: *const Find, v: *const Server) bool {
        return f.size.sample(v.scene.now).next != .rest;
    }

    /// The pointer as large as it is now. An app's own picture would only get coarse: the arrow stands in for it.
    pub fn image(f: *Find, v: *Server) Allocator.Error!*const Image {
        const version = v.focus.cursor_version;
        if (f.now) |*n| if (n.version == version) return &n.image;
        const of: Of = .{ .kind = if (v.focus.cursor == .kind) v.focus.cursor.kind else .arrow, .body = v.cursors.body, .scale = v.cursors.scale };
        if (f.large == null or !std.meta.eql(f.large.?.of, of)) {
            const new: Image = try .drawLarge(v.gpa, of.kind, of.body, of.scale * most);
            if (f.large) |*l| l.image.deinit(v.gpa);
            f.large = .{ .image = new, .of = of };
        }
        const new = try f.large.?.image.smaller(v.gpa, std.math.clamp(f.drawn / most, 0.01, 1));
        if (f.now) |*n| n.image.deinit(v.gpa);
        f.now = .{ .image = new, .version = version };
        return &f.now.?.image;
    }
};
