//! What everything here is drawn with: words, grounds, signs, apps' icons, and the controls.

const std = @import("std");
const zui = @import("zui");
const look = @import("look.zig");
const looks = @import("looks.zig");
const signs = @import("signs.zig");
const App = @import("app.zig").App;
pub const Face = @import("fonts.zig").Face;
pub const Sign = signs.Name;

const draw = zui.draw;
const text = zui.text;
const Ui = zui.Ui;
const Rect = draw.Rect;
const Color = draw.Color;
const Track = zui.motion.Track;

pub const Side = enum { left, middle, right };

pub fn style(face: Face, size: f32) text.Style {
    return .{ .face = face.id(), .size = size, .spacing = if (face == .mono or face == .mono_bold) 0 else if (face == .big) -0.03 * size else -0.07, .tabular = true };
}

/// What was chosen under "Text". It is one choice for the whole program.
pub var type_now: struct {
    /// How much larger they are than designed.
    larger: f32 = 1,
    /// Another one whenever words may be wider or narrower than before.
    version: u32 = 0,
} = .{};
pub fn setLarger(to: f32) void {
    if (type_now.larger == to) return;
    type_now.larger = to;
    type_now.version +%= 1;
}
/// `s` as large as it is really drawn. All that lays out words goes through here.
pub fn sized(s: text.Style) text.Style {
    var o = s;
    o.size *= type_now.larger;
    o.spacing *= type_now.larger;
    return o;
}
pub fn measure(fonts: *const text.Fonts, s: text.Style, w: []const u8) f32 {
    return text.measure(fonts, sized(s), w);
}
pub fn wrap(fonts: *const text.Fonts, s: text.Style, w: []const u8, most: f32, lines: [][]const u8) usize {
    return text.wrap(fonts, sized(s), w, most, lines);
}

pub fn wide(ui: *Ui, s: text.Style, w: []const u8) f32 {
    return measure(ui.fonts, s, w);
}

/// One line, its middle at `mid`: from `x`, round it, or up to it. Cut with "…" past `room`.
/// Gives back its width.
pub fn put(ui: *Ui, style_: text.Style, w: []const u8, x: f32, mid: f32, side: Side, room: ?f32, color: Color) f32 {
    if (w.len == 0 or (room != null and room.? <= 0)) return 0;
    const s = sized(style_);
    const full = text.measure(ui.fonts, s, w);
    const width = @min(full, room orelse full);
    const at = onPixel(ui, switch (side) {
        .left => x,
        .middle => x - width / 2,
        .right => x - width,
    });
    _ = text.render.addMeasured(&ui.list, ui.fonts, s, at, mid - ui.fonts.get(s.face).lineHeight(s.size) / 2, color, w, full, room) catch |e| ui.fail(e);
    return width;
}

/// One letter alone in a circle or on a plate: the middle of what is seen of it is at `x` and `mid`. A line of text is
/// centred by the room it takes, and there a letter without a tail sits too high or too low.
pub fn letter(ui: *Ui, style_: text.Style, w: []const u8, x: f32, mid: f32, color: Color) void {
    const s = sized(style_);
    const ink = text.ink(ui.fonts, s, w) orelse return;
    const left = onPixel(ui, x - (ink.right - ink.left) / 2) - ink.left;
    const base = onPixel(ui, mid - (ink.top + ink.bottom) / 2);
    _ = text.render.addText(&ui.list, ui.fonts, s, left, base - ui.fonts.get(s.face).ascent(s.size), color, w, null) catch |e| ui.fail(e);
}

/// The nearest place a device pixel starts, in units.
pub fn onPixel(ui: *Ui, at: f32) f32 {
    return ui.info.scale.snap(at) / ui.info.scale.factor();
}
/// A line one device pixel thick, two on a sharper screen.
pub fn thin(ui: *Ui) f32 {
    const f = ui.info.scale.factor();
    return @max(1, @floor(f)) / f;
}

pub fn element(ui: *Ui, name: []const u8) void {
    begin(ui, zui.ui.id.of(ui.scopeId(), name), name, null);
}
pub fn elementN(ui: *Ui, name: []const u8, n: u64) void {
    begin(ui, zui.ui.id.ofValue(zui.ui.id.of(ui.scopeId(), name), n), name, n);
}
fn begin(ui: *Ui, key: u64, name: []const u8, n: ?u64) void {
    if (@import("builtin").is_test) if (looks.names) |q| q.note(key, name, n);
    ui.list.element(key) catch |e| ui.fail(e);
}
pub fn hash(words: []const u8) u64 {
    return std.hash.Wyhash.hash(0, words);
}

pub fn box(ui: *Ui, r: Rect, s: draw.BoxStyle) void {
    ui.list.box(r, s, null) catch |e| ui.fail(e);
}
/// A ground with the small corners.
pub fn plate(ui: *Ui, r: Rect, c: Color) void {
    box(ui, r, .{ .radius = look.inner, .exponent = look.exponent, .fill = c });
}
pub fn level(ui: *Ui, x: f32, y: f32, w: f32, c: Color) void {
    box(ui, .{ .x = x, .y = onPixel(ui, y), .w = w, .h = thin(ui) }, .{ .fill = c });
}
/// A line from `y` down, with its middle at `x`.
pub fn upright(ui: *Ui, x: f32, y: f32, h: f32, c: Color) void {
    const w = thin(ui);
    box(ui, .{ .x = onPixel(ui, x - w / 2), .y = y, .w = w, .h = h }, .{ .fill = c });
}
pub fn circle(ui: *Ui, x: f32, y: f32, radius: f32, c: Color) void {
    box(ui, .{ .x = x - radius, .y = y - radius, .w = 2 * radius, .h = 2 * radius }, .{ .radius = radius, .exponent = draw.circle_exponent, .fill = c });
}
pub fn clip(ui: *Ui, r: Rect) void {
    ui.list.pushClip(r) catch |e| ui.fail(e);
}
pub fn unclip(ui: *Ui) void {
    ui.list.popClip() catch |e| ui.fail(e);
}

/// What was drawn from the command `from` up to `to` is seen so much less.
pub fn dim(ui: *Ui, from: usize, to: usize, much: f32) void {
    if (much >= 1) return;
    for (ui.list.commands.items[from..to]) |*c| switch (c.*) {
        .box => |*b| {
            b.style.fill = b.style.fill.fade(much);
            b.style.border.color = b.style.border.color.fade(much);
            if (b.style.border.bottom) |*q| q.* = q.fade(much);
            if (b.shadow) |*q| q.color = q.color.fade(much);
        },
        .gradient => |*g| for (g.stops[0..g.stop_count]) |*q| {
            q.color = q.color.fade(much);
        },
        .text => |*q| q.color = q.color.fade(much),
        .image => |*q| q.opacity *= much,
        .path => |*q| {
            q.style.fill = q.style.fill.fade(much);
            q.style.stroke = q.style.stroke.fade(much);
        },
        else => {},
    };
}

/// A sign, its middle at `x`, `y`. The coloured part is `blue`.
pub fn signWith(ui: *Ui, app: *App, name: Sign, x: f32, y: f32, ink: Color, blue: Color) void {
    signBy(ui, app, name, x, y, 1, ink, blue);
}
/// `by`: so much larger than it is elsewhere.
pub fn signBy(ui: *Ui, app: *App, name: Sign, x: f32, y: f32, by: f32, ink: Color, blue: Color) void {
    const px: u32 = @intFromFloat(@round(signs.sizeOf(name) * by * ui.info.scale.factor()));
    const image = app.signs.get(name, px, ink, blue) catch |e| return ui.fail(e);
    const side = @as(f32, @floatFromInt(image.width)) / ui.info.scale.factor();
    ui.list.image(.{ .rect = .{ .x = onPixel(ui, x - side / 2), .y = onPixel(ui, y - side / 2), .w = side, .h = side }, .image = image }) catch |e| ui.fail(e);
}
/// How loud a speaker is, in the waves of its sign: none, and a cross, when nothing is heard.
pub fn wavesOf(volume: u16, muted: bool) u2 {
    return if (muted or volume == 0) 0 else if (volume <= 33) 1 else if (volume <= 66) 2 else 3;
}
/// A speaker that changes softly from one loudness to the next: how much is seen of its cross and of each wave.
pub const Speaker = struct {
    /// Which one it is of.
    of: u64 = 0,
    seen: [4]Track = @splat(.{}),
};
/// `s`: null for one that changes at once. `off`: its ink while nothing is heard.
pub fn speaker(ui: *Ui, app: *App, s: ?*Speaker, of: u64, waves: u2, x: f32, y: f32, size: f32, ink: Color, off: Color) void {
    const now = if (s) |q| q.of == of +% 1 else false;
    if (s) |q| q.of = of +% 1;
    var shares: [4]f32 = undefined;
    for (&shares, 0..) |*a, i| {
        const target: f32 = @floatFromInt(@intFromBool(if (i == 0) waves == 0 else waves >= i));
        if (s) |q| {
            if (!now) q.seen[i].jump(target) catch {};
            a.* = app.slideIn(ui, &q.seen[i], target, 1);
        } else a.* = target;
    }
    const gone = shares[0];
    signAt(ui, app, .speaker, x, y, size, ink.fade(1 - gone), app.pal.cool);
    signAt(ui, app, .speaker, x, y, size, off.fade(gone), app.pal.cool);
    signAt(ui, app, .silent, x, y, size, off.fade(gone), app.pal.cool);
    // Those it is too quiet for stay faint, so it is as large at any volume.
    for ([_]Sign{ .wave_near, .wave_middle, .wave_far }, shares[1..]) |n, a| signAt(ui, app, n, x, y, size, ink.fade((0.28 + 0.72 * a) * (1 - gone)), app.pal.cool);
}
/// How large most signs are.
pub const usual = 20;
pub fn sign(ui: *Ui, app: *App, name: Sign, x: f32, y: f32, ink: Color) void {
    signWith(ui, app, name, x, y, ink, app.pal.cool);
}

/// One as large as is wanted.
pub fn signAt(ui: *Ui, app: *App, name: Sign, x: f32, y: f32, size: f32, ink: Color, blue: Color) void {
    const f = ui.info.scale.factor();
    const image = app.signs.get(name, @intFromFloat(@round(size * f)), ink.withAlpha(1), blue.withAlpha(1)) catch |e| return ui.fail(e);
    const side = @as(f32, @floatFromInt(image.width)) / f;
    ui.list.image(.{ .rect = .{ .x = onPixel(ui, x - side / 2), .y = onPixel(ui, y - side / 2), .w = side, .h = side }, .image = image, .opacity = ink.a }) catch |e| ui.fail(e);
}

/// An app's own picture, its middle at `x`, `y`. Without one: its first letter on a plate.
pub fn icon(ui: *Ui, app: *App, picture: []const u8, name: []const u8, x: f32, y: f32, size: f32, opacity: f32) void {
    iconAs(ui, app, picture, name, x, y, size, size, opacity);
}
/// The picture made for `made`, drawn as large as `size`: while it grows or shrinks, one picture does for all of it.
pub fn iconAs(ui: *Ui, app: *App, picture: []const u8, name: []const u8, x: f32, y: f32, made: f32, size: f32, opacity: f32) void {
    if (size < 0.5) return;
    const scale = ui.info.scale.factor();
    const px: u32 = @intFromFloat(@round(made * scale));
    if (app.icons) |icons| switch (icons.get(picture, px)) {
        // It comes with one of the next pictures.
        .coming => return,
        .none => {},
        .image => |image| {
            const side = if (made == size) @as(f32, @floatFromInt(px)) / scale else size;
            return ui.list.image(.{ .rect = .{ .x = onPixel(ui, x - side / 2), .y = onPixel(ui, y - side / 2), .w = side, .h = side }, .image = image, .opacity = opacity }) catch |e| ui.fail(e);
        },
    };
    const p = &app.pal;
    const r: Rect = .{ .x = onPixel(ui, x - size * 0.44), .y = onPixel(ui, y - size * 0.44), .w = size * 0.88, .h = size * 0.88 };
    box(ui, r, .{ .radius = size * 0.2, .exponent = look.exponent, .fill = p.track.withAlpha(opacity * p.track.a) });
    const len = if (name.len == 0) 0 else std.unicode.utf8ByteSequenceLength(name[0]) catch 0;
    if (len > 0 and len <= name.len) letter(ui, style(.bold, size * 0.46), name[0..len], x, y, p.ink.withAlpha(opacity));
}

// ── what can be pressed ──────────────────────────────────────────────────────────────────────

pub const Press = struct { over: bool, down: bool, hit: bool };

fn told(ui: *Ui, h: zui.ui.drag.Handle, r: Rect) Press {
    var hit = false;
    while (ui.dragged(h)) |d| if (d.phase == .release and r.contains(d.x, d.y)) {
        hit = true;
    };
    return .{ .over = h.hovered, .down = h.held, .hit = hit };
}
pub fn press(ui: *Ui, name: []const u8, r: Rect) Press {
    return told(ui, ui.handle(name, r), r);
}
pub fn handleN(ui: *Ui, name: []const u8, n: u64, r: Rect) zui.ui.drag.Handle {
    var b: [64]u8 = undefined;
    return ui.handle(std.fmt.bufPrint(&b, "{s}{x}", .{ name, n }) catch name, r);
}
pub fn pressN(ui: *Ui, name: []const u8, n: u64, r: Rect) Press {
    return told(ui, handleN(ui, name, n, r), r);
}

/// The part of it that is seen in a list that moves: only that can be pressed.
pub fn seen(app: *const App, r: Rect) Rect {
    const all = app.seen orelse return r;
    const top = @max(r.y, all.y);
    const end = @min(r.bottom(), all.bottom());
    return if (end <= top) .{ .x = -100, .y = -100, .w = 1, .h = 1 } else .{ .x = r.x, .y = top, .w = r.w, .h = end - top };
}

/// The ground of a row under the mouse, 36 high and 4 away from both sides.
pub fn row(ui: *Ui, app: *App, name: []const u8, n: u64, r: Rect) Press {
    const p = pressN(ui, name, n, seen(app, r));
    elementN(ui, name, n);
    if (p.over or p.down) plate(ui, r, if (p.down) app.pal.on else app.pal.over);
    return p;
}

/// The name of what the mouse is on. Dark by day too: it can lie over anything.
pub fn tip(ui: *Ui, words: []const u8, x: f32, mid: f32, room: f32, seen_: f32) void {
    const w = @min(room, @ceil(wide(ui, tip_style, words)) + 14);
    const r: Rect = .{ .x = onPixel(ui, x), .y = onPixel(ui, mid - tip_high / 2), .w = w, .h = tip_high };
    element(ui, "name");
    plate(ui, r, tip_ground.fade(seen_));
    _ = put(ui, tip_style, words, r.x + 7, r.y + tip_high / 2, .left, w - 14, Color.white.fade(seen_));
}
pub const tip_style = style(.text, 12);
pub const tip_high = 20;
const tip_ground: Color = .hex(0x1b2433);

/// The line in front of what is chosen.
pub fn chosen(ui: *Ui, app: *App, r: Rect) void {
    box(ui, .{ .x = r.x + 4, .y = r.y + r.h / 2 - 7, .w = 2, .h = 14 }, .{ .radius = 1, .fill = app.pal.hot });
}

/// A small button with a sign, 28 × 28.
pub fn small(ui: *Ui, app: *App, name: []const u8, which: Sign, x: f32, mid: f32, ink: ?Color) bool {
    return smallN(ui, app, name, 0, which, x, mid, ink);
}
pub fn smallN(ui: *Ui, app: *App, name: []const u8, n: u64, which: Sign, x: f32, mid: f32, ink: ?Color) bool {
    const p = spot(ui, app, name, n, x, mid);
    sign(ui, app, which, x + 14, mid, ink orelse if (p.over) app.pal.ink else app.pal.sub);
    return p.hit;
}
/// The place of a small button, without its sign.
pub fn spot(ui: *Ui, app: *App, name: []const u8, n: u64, x: f32, mid: f32) @typeInfo(@TypeOf(press)).@"fn".return_type.? {
    const r: Rect = .{ .x = x, .y = mid - 14, .w = 28, .h = 28 };
    const p = if (n == 0) press(ui, name, r) else pressN(ui, name, n, seen(app, r));
    elementN(ui, name, n);
    if (p.over or p.down) plate(ui, r, app.pal.on);
    return p;
}

/// Leads to a page of the Settings, if there are Settings.
pub fn gear(ui: *Ui, app: *App, x: f32, mid: f32, page: [:0]const u8) bool {
    if (app.settings_at == null) return false;
    if (!small(ui, app, "settings", .sliders, x, mid, null)) return false;
    app.settings(page);
    return true;
}

/// The head of what opens: its name.
pub fn head(ui: *Ui, app: *App, r: Rect, kind: look.Head, name: []const u8) void {
    element(ui, "head");
    _ = put(ui, style(.bold, kind.words), name, r.x + kind.in, r.y + kind.high / 2, .left, null, app.pal.ink);
}
/// And at its right end, the way to its page of the Settings.
pub fn headGear(ui: *Ui, app: *App, r: Rect, kind: look.Head, page: [:0]const u8) bool {
    return gear(ui, app, r.right() - 8 - 28, r.y + kind.high / 2, page);
}

/// A picture somebody gave us, its middle at `x`, `y`.
pub fn shown(ui: *Ui, what: draw.canvas.Image, x: f32, y: f32, size: f32, radius: f32) void {
    ui.list.image(.{ .rect = .{ .x = onPixel(ui, x - size / 2), .y = onPixel(ui, y - size / 2), .w = size, .h = size }, .image = what, .radius = radius, .exponent = look.exponent }) catch |e| ui.fail(e);
}

pub fn toggle(ui: *Ui, app: *App, name: []const u8, x: f32, mid: f32, track: *Track, on: bool) bool {
    return toggleOf(ui, app, name, x, mid, .{}, track, on);
}
/// How large a switch or a row of choices is.
pub const Switch = struct {
    wide: f32 = 36,
    high: f32 = 20,
    knob: f32 = 14,

    pub const small: Switch = .{ .wide = 32, .high = 18, .knob = 12 };
};
pub const Choices = struct {
    words: f32 = 13,
    pad: f32 = 9,
    high: f32 = 26,

    pub const small: Choices = .{ .words = 12, .pad = 8, .high = 24 };
};
pub fn toggleOf(ui: *Ui, app: *App, name: []const u8, x: f32, mid: f32, size: Switch, track: *Track, on: bool) bool {
    const round = size.high / 2;
    const r: Rect = .{ .x = x, .y = mid - round, .w = size.wide, .h = size.high };
    const p = press(ui, name, seen(app, r));
    const t = app.slide(ui, track, if (on) 1 else 0);
    element(ui, name);
    const is = app.pal.switched(t);
    box(ui, r, .{ .radius = round, .exponent = draw.circle_exponent, .fill = is[0] });
    circle(ui, x + round + (size.wide - size.high) * t, mid, size.knob / 2, is[1]);
    return p.hit;
}

/// Where a slider was put: 0 to `most`. Null: it wasn't touched.
pub fn slider(ui: *Ui, app: *App, name: []const u8, n: u64, x: f32, mid: f32, w: f32, value: f32, most: f32, quiet: bool) ?f32 {
    return slides(ui, app, name, n, x, mid, w, value, most, quiet).to;
}
/// The same, and whether it was let go.
pub fn slides(ui: *Ui, app: *App, name: []const u8, n: u64, x: f32, mid: f32, w: f32, value: f32, most: f32, quiet: bool) struct { to: ?f32, let: bool } {
    const h = handleN(ui, name, n, seen(app, .{ .x = x, .y = mid - 12, .w = w, .h = 24 }));
    var new: ?f32 = null;
    var let = false;
    while (ui.dragged(h)) |d| switch (d.phase) {
        .grab, .move, .release => {
            new = part(d.x, x, w) * most;
            let = d.phase == .release;
        },
        else => {},
    };
    const over = app.grip.of(ui, app, n +% hash(name), h.hovered or h.held);
    elementN(ui, name, n);
    _ = rail(ui, &app.pal, .{ .x = x, .mid = mid, .w = w, .at = (new orelse value) / most, .full = if (most > 100) 100 / most else null, .quiet = quiet, .over = over });
    return .{ .to = new, .let = let };
}
/// The part of a slider that a mouse at `x` means.
pub fn part(x: f32, from: f32, w: f32) f32 {
    return std.math.clamp((x - from - knob / 2) / (w - knob), 0, 1);
}
const knob = 4;

/// The slider under the mouse: its upright line grows a little. There is one mouse, so one is enough.
pub const Grip = struct {
    track: Track = .{},
    key: u64 = 0,
    pub fn of(g: *Grip, ui: *Ui, app: *App, key: u64, over: bool) f32 {
        if (over and g.key != key) g.* = .{ .key = key };
        return if (g.key == key) app.slide(ui, &g.track, if (over) 1 else 0) else 0;
    }
};

/// How a slider looks: a line in the cool colour up to a slim upright one, which is the ink of the words, a little air on
/// both sides of it, and the rest.
pub const Rail = struct {
    x: f32,
    mid: f32,
    w: f32,
    /// 0 to 1.
    at: f32,
    /// Where 100 % is, when it goes further: two small lines, and what lies past them is warm, for there the sound can
    /// distort.
    full: ?f32 = null,
    /// Muted.
    quiet: bool = false,
    over: f32 = 0,
    /// 1, or less for one that can't be used.
    seen: f32 = 1,
};
/// Gives back where its upright line is.
pub fn rail(ui: *Ui, p: *const look.Pal, r: Rail) Rect {
    const left = r.x;
    const right = r.x + r.w;
    const span = r.w - knob;
    // All its ends lie on whole pixels, or they would look soft.
    const up: Rect = .{ .x = onPixel(ui, left + span * std.math.clamp(r.at, 0, 1)), .y = r.mid - 9 - 1.35 * r.over, .w = knob, .h = 18 + 2.7 * r.over };
    const line: Rect = .{ .x = left, .y = r.mid - 3, .w = r.w, .h = 6 };
    const full = if (r.full) |f| onPixel(ui, left + knob / 2 + span * f) else right;
    const tint = struct {
        fn of(c: Color, k: f32) Color {
            return c.withAlpha(c.a * k);
        }
    }.of;
    for ([_]struct { f32, f32, Color }{
        .{ left, @min(full, up.x - 4), if (r.quiet) p.dim else p.cool },
        .{ full, up.x - 4, if (r.quiet) p.dim else p.warn },
        .{ up.right() + 4, right, p.track },
    }) |q| if (q[1] > q[0]) {
        clip(ui, .{ .x = q[0], .y = line.y, .w = q[1] - q[0], .h = line.h });
        box(ui, line, .{ .radius = 3, .exponent = draw.circle_exponent, .fill = tint(q[2], r.seen) });
        unclip(ui);
    };
    if (r.full != null) for ([_]f32{ r.mid - 10, r.mid + 6 }) |y| box(ui, .{ .x = full - 1, .y = y, .w = 2, .h = 4 }, .{ .fill = tint(p.sub, r.seen) });
    box(ui, up, .{ .radius = 2, .fill = tint(p.ink, r.seen) });
    return up;
}

/// Choices beside each other. One plate marks the choice: it slides to a new one, and can be taken and
/// slid by hand; then it counts when it is let go. Gives back a new choice.
pub const Slide = struct {
    x: Track = .{},
    w: Track = .{},
    held: ?f32 = null,
    from: f32 = 0,
    ready: bool = false,
};

pub fn segmentedWidth(ui: *Ui, names: []const []const u8, how: Choices) f32 {
    var w: f32 = 4 + 2 * @as(f32, @floatFromInt(names.len - 1));
    for (names) |n| w += wide(ui, style(.medium, how.words), n) + 2 * how.pad;
    return w;
}

pub fn segmented(ui: *Ui, app: *App, name: []const u8, right: f32, mid: f32, names: []const []const u8, how: Choices, now: usize, s: *Slide) ?usize {
    const face = style(.medium, how.words);
    const all = segmentedWidth(ui, names, how);
    const r: Rect = .{ .x = right - all, .y = mid - how.high / 2 - 2, .w = all, .h = how.high + 4 };
    var place: [8][2]f32 = undefined;
    var x = r.x + 2;
    for (names, 0..) |n, i| {
        place[i] = .{ x, wide(ui, face, n) + 2 * how.pad };
        x += place[i][1] + 2;
    }
    const first = place[0][0] + place[0][1] / 2;
    const final = place[names.len - 1][0] + place[names.len - 1][1] / 2;
    var new: ?usize = null;
    const h = ui.handle(name, seen(app, r));
    while (ui.dragged(h)) |d| {
        const on = place[now];
        switch (d.phase) {
            .grab => s.from = if (d.x >= on[0] and d.x < on[0] + on[1]) d.x - on[0] - on[1] / 2 else 0,
            .move => if (s.held != null or @abs(d.dx) >= 4) {
                s.held = std.math.clamp(d.x - s.from, first, final);
            },
            .release => {
                const at = s.held orelse d.x;
                if (s.held != null or r.contains(d.x, d.y)) new = nearest(place[0..names.len], at);
                s.held = null;
            },
            .cancel => s.held = null,
        }
    }
    var near = now;
    var to = place[now];
    if (s.held) |at| {
        var i: usize = 0;
        while (i + 2 < names.len and at > place[i + 1][0] + place[i + 1][1] / 2) i += 1;
        const a = place[i][0] + place[i][1] / 2;
        const b = place[i + 1][0] + place[i + 1][1] / 2;
        const w = zui.motion.mix(place[i][1], place[i + 1][1], (at - a) / (b - a));
        to = .{ at - w / 2, w };
        near = nearest(place[0..names.len], at);
        s.x.jump(to[0]) catch {};
        s.w.jump(to[1]) catch {};
    } else if (!s.ready) {
        s.x.jump(to[0]) catch {};
        s.w.jump(to[1]) catch {};
        s.ready = true;
    }
    element(ui, name);
    box(ui, r, .{ .radius = look.inner + 2, .exponent = look.exponent, .fill = app.pal.flat });
    plate(ui, .{ .x = app.slide(ui, &s.x, to[0]), .y = r.y + 2, .w = app.slide(ui, &s.w, to[1]), .h = how.high }, app.pal.on);
    for (names, 0..) |n, i| _ = put(ui, face, n, place[i][0] + place[i][1] / 2, mid, .middle, null, if (i == near) app.pal.ink else app.pal.sub);
    return if (new != null and new.? != now) new else null;
}
fn nearest(place: []const [2]f32, at: f32) usize {
    var best: usize = 0;
    for (place, 0..) |p, i| {
        if (@abs(p[0] + p[1] / 2 - at) < @abs(place[best][0] + place[best][1] / 2 - at)) best = i;
    }
    return best;
}

/// What lies under all that opens: its ground, edge and shadow. With glass the window program softens
/// what is behind it, and only a tint lies over that.
pub fn ground(ui: *Ui, app: *App, r: Rect, lift: look.Lift) void {
    groundOf(ui, app, r, lift, if (app.glass()) app.pal.glass else app.pal.pop);
}
pub fn groundOf(ui: *Ui, app: *App, r: Rect, lift: look.Lift, fill: Color) void {
    const p = &app.pal;
    element(ui, "ground");
    ui.list.box(r, .{ .radius = look.round, .exponent = look.exponent, .fill = fill }, .{ .dy = lift.down, .blur = lift.blur, .color = p.shade }) catch |e| ui.fail(e);
    const t = thin(ui);
    box(ui, .{ .x = r.x - t, .y = r.y - t, .w = r.w + 2 * t, .h = r.h + 2 * t }, .{ .radius = look.round + t, .exponent = look.exponent, .border = .{ .width = t, .color = p.edge } });
}

/// What opens may be taller than the screen: then its inside moves with the wheel.
pub const Scroll = struct {
    to: f32 = 0,
    /// The furthest it goes.
    most: f32 = 0,
    at: Track = .{},
    area: Rect = .{ .x = 0, .y = 0, .w = 0, .h = 0 },
    whole: f32 = 0,

    /// Between this and `end` lies what moves. Gives back how far it is moved.
    pub fn begin(s: *Scroll, ui: *Ui, app: *App, area: Rect, whole: f32) f32 {
        s.area = area;
        s.whole = whole;
        s.most = @max(0, whole - area.h);
        s.to = std.math.clamp(s.to, 0, s.most);
        if (s.most == 0) {
            s.at.jump(0) catch {};
            return 0;
        }
        app.seen = area;
        clip(ui, area);
        return @round(app.slide(ui, &s.at, s.to));
    }
    pub fn end(s: *Scroll, ui: *Ui, app: *App) void {
        if (s.most == 0) return;
        app.seen = null;
        unclip(ui);
        scrollBar(ui, app, s.area, @floatCast(s.at.target), s.whole);
    }
    pub fn wheel(s: *Scroll, app: *App, by: f32) void {
        s.to = std.math.clamp(s.to + by, 0, s.most);
        app.stir();
    }
};

/// The bar at the right that shows how far a list is moved. The same in all of RyOS (System Monitor, Files): 5 wide,
/// round at its ends, and off the edges by 4.
pub const Bar = struct {
    pub const thick: f32 = 5;
    pub const off: f32 = 4;
    pub const least: f32 = 28;

    /// Where it is in a list at `r`. Null: all of the list is seen.
    pub fn of(r: Rect, at: f32, whole: f32) ?Rect {
        if (whole <= r.h) return null;
        const track = r.h - 2 * off;
        const h = @min(track, @max(least, track * r.h / whole));
        return .{ .x = r.right() - off - thick, .y = r.y + off + (track - h) * std.math.clamp(at / (whole - r.h), 0, 1), .w = thick, .h = h };
    }
};
pub fn bar(ui: *Ui, r: Rect, ink: Color) void {
    box(ui, r, .{ .radius = Bar.thick / 2, .exponent = zui.draw.circle_exponent, .fill = ink });
}
pub fn scrollBar(ui: *Ui, app: *App, r: Rect, at: f32, whole: f32) void {
    element(ui, "scroll bar");
    if (Bar.of(r, at, whole)) |b| bar(ui, b, app.pal.track);
}

test "the bar of a list keeps off the edges, and is never too small to see" {
    const t = std.testing;
    const r: Rect = .{ .x = 10, .y = 100, .w = 200, .h = 300 };
    try t.expectEqual(null, Bar.of(r, 0, 300));
    for ([_]f32{ 301, 600, 90_000 }) |whole| {
        const first = Bar.of(r, 0, whole).?;
        const last = Bar.of(r, whole - r.h, whole).?;
        try t.expectEqual(@as(f32, 104), first.y);
        try t.expectApproxEqAbs(@as(f32, 396), last.y + last.h, 0.01);
        try t.expect(first.h >= Bar.least and first.h == last.h and first.right() == 206);
    }
}

test "words of another size are laid out anew, and the same size changes nothing" {
    const was = type_now;
    defer type_now = was;
    setLarger(1.5);
    try std.testing.expect(type_now.version != was.version);
    try std.testing.expectEqual(@as(f32, 15), sized(style(.text, 10)).size);
    const version = type_now.version;
    setLarger(1.5);
    try std.testing.expectEqual(version, type_now.version);
}
