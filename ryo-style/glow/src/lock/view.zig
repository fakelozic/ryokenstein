//! What is seen on the lock screen, over its light: the time, the date, who is asked, the password, and in the corner
//! what a person may still want. Everything lies on the picture itself, without boxes.

const std = @import("std");
const zui = @import("zui");
const kit = @import("../kit.zig");
const look = @import("../look.zig");
const clock = @import("../clock.zig");
const faces = @import("../face.zig");
const question = @import("../question.zig");
const internet = @import("../internet.zig");
const app_mod = @import("../app.zig");
const fonts = @import("fonts.zig");
const waits = @import("waits.zig");
const song = @import("song.zig");
const people = @import("people.zig");
const Places = @import("places.zig").Places;
const Lock = @import("state.zig").Lock;
const Ui = zui.Ui;
const Rect = zui.draw.Rect;
const Color = zui.draw.Color;
const style = kit.style;
const put = kit.put;

/// The corner's signs lie where the panel has its own.
const foot = 40;
const field_size = [2]f32{ 340, 46 };
const dot = 8;
const dot_step = 15;

pub fn build(ui: *Ui, l: *Lock) void {
    const app = &l.app;
    const w = ui.info.size[0];
    const h = ui.info.size[1];
    const r: Rect = .{ .x = 0, .y = 0, .w = @floatFromInt(w), .h = @floatFromInt(h) };
    app.screen = .{ r.w, r.h };
    // The field and all else lie on this: a press beside them only closes what is open.
    const beside = kit.press(ui, "beside", r);
    if (beside.hit and l.menu) {
        l.menu = false;
        app.stir();
    }
    const at: Places = .of(app.choices().lock.layout, r.w, r.h);
    const end = @max(drawTime(ui, l, &at), drawDate(ui, l, &at), at.x + field_size[0]);
    waits.draw(ui, l, &at, end, if (at.middle) at.man - 30 else if (l.song.now != null) r.h - song.foot - song.high - 14 else r.h - foot - 14);
    song.draw(ui, l, &at, if (at.middle) at.x + field_size[0] / 2 else end, r);
    if (l.chooses()) drawPeople(ui, l, &at, r) else drawMan(ui, l, &at);
    drawAsk(ui, l, &at);
    drawSigns(ui, l, r);
    drawQuestion(ui, l);
}

/// Gives back where it ends.
fn drawTime(ui: *Ui, l: *Lock, at: *const Places) f32 {
    const c = l.app.choices();
    const now = &l.app.now;
    var b: [16]u8 = undefined;
    const hour = if (c.panel.twelve) (now.hour + 11) % 12 + 1 else now.hour;
    const words = (if (c.panel.twelve) std.fmt.bufPrint(&b, "{d}:{d:0>2}", .{ hour, now.minute }) else std.fmt.bufPrint(&b, "{d:0>2}:{d:0>2}", .{ hour, now.minute })) catch return 0;
    const big = @round(at.big);
    const face: zui.text.Style = .{ .face = fonts.time, .size = big, .spacing = -0.055 * big };
    const quiet: zui.text.Style = .{ .face = fonts.seconds, .size = big, .spacing = -0.055 * big, .tabular = true };
    var s: [8]u8 = undefined;
    const more = if (c.lock.seconds) std.fmt.bufPrint(&s, ":{d:0>2}", .{now.second}) catch "" else "";
    const main = kit.wide(ui, face, words);
    // What is seen of it counts, not the room it takes: digits this large have much air beside them.
    const ink = zui.text.ink(ui.fonts, kit.sized(face), words) orelse return 0;
    // The same for every second, or all of it would shake.
    const right = if (more.len > 0) main + (zui.text.ink(ui.fonts, kit.sized(quiet), ":00") orelse return 0).right else ink.right;
    const x = if (at.middle) at.x - (ink.left + right) / 2 else at.x - ink.left;
    const mid = at.time + 0.4 * big;
    kit.element(ui, "time");
    const w = put(ui, face, words, x, mid, .left, null, l.app.pal.ink);
    if (more.len == 0) return x + right;
    kit.element(ui, "seconds");
    _ = put(ui, quiet, more, x + w, mid, .left, null, l.app.pal.ink.withAlpha(0.42));
    return x + right;
}

fn drawDate(ui: *Ui, l: *Lock, at: *const Places) f32 {
    const now = &l.app.now;
    var b: [64]u8 = undefined;
    const words = std.fmt.bufPrint(&b, "{s} {d} {s}", .{ clock.long_weekdays[now.weekday], now.day, clock.months[now.month - 1] }) catch return 0;
    kit.element(ui, "date");
    return at.x + put(ui, .{ .face = fonts.words, .size = at.date_size, .spacing = -0.015 * at.date_size, .tabular = true }, words, at.x, at.date, if (at.middle) .middle else .left, null, l.app.pal.ink);
}

/// You are not news to yourself: small and quiet, until you come.
fn drawMan(ui: *Ui, l: *Lock, at: *const Places) void {
    const app = &l.app;
    const p = &app.pal;
    const face: zui.text.Style = .{ .face = fonts.words, .size = 15.5, .spacing = -0.015 * 15.5 };
    const name = question.short(l.name.slice());
    const long = @min(420, wideName(ui, face, name));
    const w = 8 + 26 + 9 + long + 12;
    const x = if (at.middle) @round(at.x - w / 2) else at.x - 8;
    const r: Rect = .{ .x = x, .y = at.man - 20, .w = w, .h = 40 };
    const h = kit.press(ui, "man", r);
    kit.element(ui, "man");
    const seen = app.slideIn(ui, &l.moves.man, if (l.open or h.over) 1 else if (l.awake) 0.8 else Lock.rest_seen, 2.3);
    if (h.over) kit.box(ui, r, .{ .radius = look.round, .exponent = look.exponent, .fill = p.over });
    const ink = p.ink.withAlpha(seen);
    if (!faces.picture(ui, app, &app.choices().me, x + 8 + 13, at.man, 26, seen)) {
        kit.circle(ui, x + 8 + 13, at.man, 13, p.ink.withAlpha(0.17 * seen));
        var b: [4]u8 = undefined;
        // Ten pixels high, so as much lies over it as under it.
        kit.letter(ui, style(.bold, 13.5), faces.first(name, &b), x + 8 + 13, at.man, ink);
    }
    putName(ui, face, name, x + 8 + 26 + 9, at.man, long, ink);
    if (h.hit) l.asks();
}
/// Everybody who can log in, beside each other, and below when there are many. The one the keys are on has a line before it.
fn drawPeople(ui: *Ui, l: *Lock, at: *const Places, all: Rect) void {
    const app = &l.app;
    const p = &app.pal;
    const q = l.people.?;
    const high = 56;
    const gap = 6;
    const face = 36;
    const before = 14 + face + 13;
    const strong: zui.text.Style = .{ .face = fonts.strong, .size = 18, .spacing = -0.015 * 18 };
    const quiet: zui.text.Style = .{ .face = fonts.words, .size = 18, .spacing = -0.015 * 18 };
    // Their widths are those of the strong ones, so nothing moves when the line goes on.
    var wide: [people.most]f32 = undefined;
    for (q.all[0..q.len], wide[0..q.len]) |*one, *w| w.* = before + @min(260, @ceil(kit.wide(ui, strong, question.short(one.name.slice())))) + 18;
    const left = if (at.middle) 26 else at.x - 14;
    const room = all.w - 26 - left;
    var y = at.man - 20;
    // In the middle they lie over the lower edge, and grow upwards.
    if (at.middle) {
        var from: usize = 0;
        var lines: f32 = 0;
        while (from < q.len) : (lines += 1) from = lineEnd(wide[0..q.len], from, room, gap).to;
        y = @min(y, all.h - foot - 14 - lines * (high + gap) + gap);
    }
    var from: usize = 0;
    while (from < q.len) {
        const line = lineEnd(wide[0..q.len], from, room, gap);
        var x = if (at.middle) @round(at.x - line.wide / 2) else left;
        for (from..line.to) |i| {
            const one = &q.all[i];
            const r: Rect = .{ .x = x, .y = @round(y), .w = wide[i], .h = high };
            x += wide[i] + gap;
            const h = kit.pressN(ui, "person", i, r);
            kit.elementN(ui, "person", i);
            const on = i == q.at;
            if (on or h.over) kit.box(ui, r, .{ .radius = look.round, .exponent = look.exponent, .fill = if (on) p.on else p.over });
            const mid = r.y + high / 2;
            if (on) kit.box(ui, .{ .x = r.x + 4, .y = mid - 8, .w = 2, .h = 16 }, .{ .radius = 1, .fill = p.hot });
            const name = question.short(one.name.slice());
            faces.draw(ui, app, &.{ .hue = one.hue, .photo = one.photo.slice() }, name, r.x + 14 + face / 2, mid, face, 1);
            const ink = if (on) p.ink else p.txt;
            _ = put(ui, if (on) strong else quiet, name, r.x + before, mid, .left, r.w - before - 17, ink);
            if (h.hit) l.choose(i);
        }
        from = line.to;
        y += high + gap;
    }
}
/// How many of them fit beside each other, one at least.
fn lineEnd(wide: []const f32, from: usize, room: f32, gap: f32) struct { to: usize, wide: f32 } {
    var long = wide[from];
    var to = from + 1;
    while (to < wide.len and long + gap + wide[to] <= room) : (to += 1) long += gap + wide[to];
    return .{ .to = to, .wide = long };
}

/// Under the password: somebody else, and with which desktop.
fn drawAlso(ui: *Ui, l: *Lock, at: *const Places, r: Rect, seen: f32) void {
    const q = l.people orelse return;
    const p = &l.app.pal;
    const face = style(.text, 15);
    var b: [300]u8 = undefined;
    const Way = enum { who, desktop };
    const all = [_]struct { Way, []const u8 }{
        .{ .who, "Switch user" },
        .{ .desktop, std.fmt.bufPrint(&b, "Session: {s}", .{question.short(q.desktops[q.desktop].title.slice())}) catch return },
    };
    const some = all[@intFromBool(q.len < 2)..];
    var long: f32 = -4;
    for (some) |one| long += kit.wide(ui, face, one[1]) + 20 + 4;
    var x = @round(if (at.middle) at.x - long / 2 else r.x - 10);
    const mid = r.bottom() + 54;
    for (some) |one| {
        const w = kit.wide(ui, face, one[1]) + 20;
        const plate: Rect = .{ .x = x, .y = mid - 16, .w = w, .h = 32 };
        const name = @tagName(one[0]);
        const h = kit.press(ui, name, plate);
        kit.element(ui, name);
        if (h.over) kit.plate(ui, plate, p.over);
        _ = put(ui, face, one[1], x + 10, mid, .left, null, (if (h.over) p.ink else p.txt).withAlpha(seen));
        x += w + 4;
        if (h.hit and l.open and l.ask.state != .trying and l.until == null) switch (one[0]) {
            .who => l.list(),
            .desktop => {
                q.another();
                l.app.stir();
            },
        };
    }
}
/// A name to log in with is often small letters and a digit, and digits are as high as capitals: beside small letters they
/// look too large. So they are a little smaller there, and a little stronger to look the same.
const Piece = struct { words: []const u8, small: bool };
fn piece(name: []const u8, from: usize) Piece {
    const small = std.ascii.isDigit(name[from]) and from > 0 and !std.ascii.isUpper(name[from - 1]) and name[from - 1] != ' ';
    var end = from + 1;
    while (end < name.len) : (end += 1) {
        if (std.ascii.isDigit(name[end]) != std.ascii.isDigit(name[from])) break;
    }
    return .{ .words = name[from..end], .small = small };
}
fn pieceFace(face: zui.text.Style, one: Piece) zui.text.Style {
    if (!one.small) return face;
    var s = style(.medium, face.size * 0.93);
    s.spacing = face.spacing;
    s.tabular = false;
    return s;
}
fn wideName(ui: *Ui, face: zui.text.Style, name: []const u8) f32 {
    var long: f32 = 0;
    var i: usize = 0;
    while (i < name.len) {
        const one = piece(name, i);
        long += kit.wide(ui, pieceFace(face, one), one.words);
        i += one.words.len;
    }
    return long;
}
fn putName(ui: *Ui, face: zui.text.Style, name: []const u8, x: f32, mid: f32, room: f32, ink: Color) void {
    var at = x;
    var i: usize = 0;
    while (i < name.len) {
        const one = piece(name, i);
        const s = pieceFace(face, one);
        // They stand on one line.
        const f = ui.fonts.get(s.face);
        const g = ui.fonts.get(face.face);
        const lower = if (one.small) base(g, face.size) - base(f, s.size) else 0;
        // Each begins on a whole pixel, so the last may end a little past the room that was measured.
        at += put(ui, s, one.words, at, mid + lower, .left, x + room + 1 - at, ink);
        i += one.words.len;
    }
}
/// How far under the middle of its line a letter stands.
fn base(f: *const zui.text.layout.Face, size: f32) f32 {
    return f.ascent(size) - f.lineHeight(size) / 2;
}
/// The first letter, large.
fn drawAsk(ui: *Ui, l: *Lock, at: *const Places) void {
    const app = &l.app;
    const p = &app.pal;
    const a = &l.ask;
    const seen = app.slideIn(ui, &l.moves.ask, if (l.open) 1 else 0, 1.8);
    if (seen <= 0.004) return;
    const r: Rect = .{
        .x = if (at.middle) @round(at.x - field_size[0] / 2) else at.x,
        .y = @round(at.ask) - 8 * (1 - seen),
        .w = field_size[0],
        .h = field_size[1],
    };
    kit.element(ui, "field");
    // The whole field says that it was wrong, until the next letter.
    const wrong = a.state == .wrong;
    const bad = app.slideIn(ui, &l.moves.bad, if (wrong) 1 else 0, 1);
    const sharp = kit.thin(ui);
    kit.box(ui, r, .{ .radius = look.round, .exponent = look.exponent, .fill = p.pop.withAlpha(0.62 * seen), .border = .{ .width = sharp, .color = p.ink.withAlpha(0.3 * seen * (1 - bad)) } });
    if (bad > 0.004) kit.box(ui, r, .{ .radius = look.round, .exponent = look.exponent, .fill = p.warn.withAlpha(seen * bad) });
    const mid = r.y + r.h / 2;
    const text = a.secret.buf[0..a.secret.len];
    const can = text.len > 0 and a.state != .trying;
    const in: Rect = .{ .x = r.x + 16, .y = r.y + 2, .w = r.w - 16 - if (can) @as(f32, 6 + 34 + 34 + 4) else 16, .h = r.h - 4 };
    const n = if (l.until != null) l.typed else a.secret.count();
    if (n == 0) {
        _ = if (wrong) put(ui, style(.bold, 16), switch (a.fault) {
            .password => "Wrong password",
            .locked => "Account locked",
            else => "Couldn’t check the password",
        }, in.x, mid, .left, in.w, p.hot_ink.withAlpha(seen)) else put(ui, style(.text, 16), "Password", in.x, mid, .left, in.w, p.sub.withAlpha(seen));
    } else drawLetters(ui, l, n, in, mid, seen * @as(f32, if (a.state == .trying) 0.55 else 1));
    if (can and l.open) {
        if (icon(ui, app, "go", .after, r.right() - 6 - 34, mid, seen)) l.enter(app.time);
        if (icon(ui, app, "eye", if (a.shown) .eye_off else .eye, r.right() - 6 - 34 - 34, mid, seen)) {
            a.shown = !a.shown;
            app.stir();
        }
    }
    drawSay(ui, l, at, r, seen);
    drawAlso(ui, l, at, r, seen);
}

/// A sign on a plate of 34 that lights up under the mouse. True: it was pressed.
fn icon(ui: *Ui, app: *app_mod.App, name: []const u8, which: kit.Sign, x: f32, mid: f32, seen: f32) bool {
    const r: Rect = .{ .x = x, .y = mid - 17, .w = 34, .h = 34 };
    const h = kit.press(ui, name, r);
    kit.element(ui, name);
    if (h.over) kit.plate(ui, r, app.pal.over);
    kit.signWith(ui, app, which, x + 17, mid, (if (h.over) app.pal.ink else app.pal.txt).withAlpha(seen), app.pal.cool);
    return h.hit;
}

fn drawLetters(ui: *Ui, l: *Lock, n: usize, in: Rect, mid: f32, seen: f32) void {
    const app = &l.app;
    const p = &app.pal;
    const a = &l.ask;
    const text = a.secret.buf[0..a.secret.len];
    const face = style(.text, 17);
    const long: f32 = if (a.shown) kit.wide(ui, face, text) else dot_step * @as(f32, @floatFromInt(n)) - (dot_step - dot);
    kit.clip(ui, .{ .x = in.x - 8, .y = in.y, .w = in.w + 12, .h = in.h });
    defer kit.unclip(ui);
    // Its end is always in sight.
    const x = in.x - @max(0, long + 6 - in.w);
    if (a.all) kit.box(ui, .{ .x = @max(in.x, x) - 4, .y = mid - 12, .w = @min(long, in.w - 6) + 8, .h = 24 }, .{ .radius = look.inner, .exponent = look.exponent, .fill = p.cool.withAlpha(0.35 * seen) });
    if (a.shown) {
        _ = put(ui, face, text, x, mid, .left, null, p.ink.withAlpha(seen));
        return;
    }
    const ring = &l.moves.letters;
    for (0..n) |i| {
        const c = x + dot / 2 + dot_step * @as(f32, @floatFromInt(i));
        if (c < in.x - dot) continue;
        // A new one comes as a spark, and cools down.
        const t: f32 = if (i + ring.len < n) 1 else ui.follow(&ring[i % ring.len]).value;
        if (t >= 1) {
            kit.circle(ui, c, mid, dot / 2, p.ink.withAlpha(seen));
            continue;
        }
        const size = if (t < 0.45) 0.2 + 1.05 * t / 0.45 else 1.25 - 0.25 * (t - 0.45) / 0.55;
        const warm = if (t < 0.45) 1 else 1 - (t - 0.45) / 0.55;
        const radius = dot / 2 * size;
        const glow: Rect = .{ .x = c - radius, .y = mid - radius, .w = 2 * radius, .h = 2 * radius };
        ui.list.box(glow, .{ .radius = radius, .exponent = zui.draw.circle_exponent, .fill = p.ink.mix(p.warn, warm).withAlpha(seen) }, .{ .dy = 0, .blur = 12, .color = p.warn.withAlpha(0.7 * warm * seen) }) catch |e| ui.fail(e);
    }
}

/// The line under the field, if there is something to say.
fn drawSay(ui: *Ui, l: *Lock, at: *const Places, r: Rect, seen: f32) void {
    const a = &l.ask;
    const p = &l.app.pal;
    var b: [80]u8 = undefined;
    const words: []const u8 = if (a.until != 0) blk: {
        const left = (a.until -| l.app.time + std.time.ns_per_s - 1) / std.time.ns_per_s;
        break :blk std.fmt.bufPrint(&b, "Try again in {d} second{s}.", .{ left, if (left == 1) "" else "s" }) catch "Try again soon.";
    } else if (a.state == .wrong and a.why.len > 0 and a.fault != .password) a.why.slice() else if (l.caps) "Caps Lock is on" else return;
    kit.element(ui, "say");
    _ = put(ui, .{ .face = fonts.words, .size = 16, .spacing = -0.07, .tabular = true }, words, if (at.middle) at.x else r.x, r.bottom() + 22, if (at.middle) .middle else .left, null, p.ink.withAlpha(seen));
}

// ── the corner ───────────────────────────────────────────────────────────────────────────────

/// The first one only where the computer can sleep.
const all_ways = [_]struct { way: app_mod.Way, sign: kit.Sign, words: []const u8 }{
    .{ .way = .sleep, .sign = .moon, .words = "Sleep" },
    .{ .way = .restart, .sign = .again, .words = "Restart" },
    .{ .way = .off, .sign = .power, .words = "Shut down" },
};

fn drawSigns(ui: *Ui, l: *Lock, all: Rect) void {
    const app = &l.app;
    const p = &app.pal;
    const seen = app.slideIn(ui, &l.moves.signs, if (l.awake or l.people != null) 1 else 0, 1.7);
    if (seen <= 0.004) return;
    const mid = all.bottom() - foot / 2;
    var x = all.right() - 16 - 32;
    if (sign(ui, l, "power", .power, x, mid, seen, l.menu)) {
        l.menu = !l.menu;
        if (l.menu) app.end.sleeps.ask(app.env, app.live);
        app.stir();
    }
    x -= 34;
    picture(ui, app, "net", internet.sign(&app.internet), x, mid, seen);
    x -= 34;
    if (app.sound.now.chosen(.out) != null) {
        if (button(ui, l, "sound", x, mid, false)) app.mute();
        app.sound.draw(ui, app, x + 16, mid, kit.usual, p.txt.withAlpha(seen), p.txt.withAlpha(seen));
    }
    // Which letters the keys give, for a password that is typed blind.
    var b: [8]u8 = undefined;
    const layout = app.choices().keyboard.layout;
    if (layout.len <= b.len) {
        const face = style(.medium, 15);
        const words = std.ascii.upperString(&b, layout);
        kit.element(ui, "layout");
        _ = put(ui, face, words, x - 10, mid, .right, null, p.txt.withAlpha(seen));
    }
    const open = app.slideIn(ui, &l.moves.menu, if (l.menu) 1 else 0, 0.8);
    if (open <= 0.004) return;
    const kind: look.Menu = .ways;
    const ways = all_ways[@intFromBool(!app.end.sleeps.can)..];
    const high = 8 + (kind.row + 2) * @as(f32, @floatFromInt(ways.len)) - 2;
    const m: Rect = .{ .x = all.right() - 16 - 190, .y = all.bottom() - foot - 8 - high + 6 * (1 - open), .w = 190, .h = high };
    _ = kit.press(ui, "ways", m);
    kit.element(ui, "ways");
    ui.list.box(m, .{ .radius = look.round, .exponent = look.exponent, .fill = p.pop.withAlpha(open) }, .{ .dy = look.near.down, .blur = look.near.blur, .color = p.shade.withAlpha(p.shade.a * open) }) catch |e| ui.fail(e);
    const t = kit.thin(ui);
    kit.box(ui, m, .{ .radius = look.round, .exponent = look.exponent, .border = .{ .width = t, .color = p.edge.withAlpha(p.edge.a * open) } });
    var y = m.y + 4;
    for (ways, 0..) |w, i| {
        const q: Rect = .{ .x = m.x + 4, .y = y, .w = m.w - 8, .h = kind.row };
        y += kind.row + 2;
        const h = kit.pressN(ui, "way", i, q);
        kit.elementN(ui, "way", i);
        if (h.over) kit.plate(ui, q, p.over.withAlpha(p.over.a * open));
        kit.signAt(ui, app, w.sign, q.x + 12 + 10, q.y + q.h / 2, 20, p.ink.withAlpha(open), p.cool);
        _ = put(ui, style(.text, kind.words), w.words, q.x + 12 + 20 + 11, q.y + q.h / 2, .left, null, p.ink.withAlpha(open));
        if (h.hit and l.menu) return l.power(w.way);
    }
}

fn sign(ui: *Ui, l: *Lock, name: []const u8, which: kit.Sign, x: f32, mid: f32, seen: f32, on: bool) bool {
    const hit = button(ui, l, name, x, mid, on);
    kit.signAt(ui, &l.app, which, x + 16, mid, 20, l.app.pal.txt.withAlpha(seen), l.app.pal.cool);
    return hit;
}
/// The place of one, without its sign.
fn button(ui: *Ui, l: *Lock, name: []const u8, x: f32, mid: f32, on: bool) bool {
    const r: Rect = .{ .x = x, .y = mid - 16, .w = 32, .h = 32 };
    const h = kit.press(ui, name, r);
    kit.element(ui, name);
    if (h.over or on) kit.plate(ui, r, if (on) l.app.pal.on else l.app.pal.over);
    return h.hit and l.awake;
}
fn picture(ui: *Ui, app: *app_mod.App, name: []const u8, which: kit.Sign, x: f32, mid: f32, seen: f32) void {
    kit.element(ui, name);
    kit.signAt(ui, app, which, x + 16, mid, 20, app.pal.txt.withAlpha(seen), app.pal.cool);
}

/// Whether to restart or shut down, and what it waits for or why it can't.
fn drawQuestion(ui: *Ui, l: *Lock) void {
    const app = &l.app;
    var b: [600]u8 = undefined;
    var q = question.now(app, &b) orelse return;
    // Which apps are open isn't known here, and isn't said to somebody who isn't in.
    if (app.ask != null and q.words.len == 0) q.words = "Unsaved work in open apps will be lost.";
    const high = question.height(ui.fonts, &q);
    const r: Rect = .{ .x = @round((app.screen[0] - question.wide) / 2), .y = @round((app.screen[1] - high) / 2 - app.screen[1] * 0.06), .w = question.wide, .h = high };
    _ = kit.press(ui, "behind", .{ .x = 0, .y = 0, .w = app.screen[0], .h = app.screen[1] });
    kit.ground(ui, app, r, look.far);
    switch (question.view(ui, app, r, &q, &l.moves.question).hit) {
        .yes => if (app.ask != null) app.answer(true) else app.end.go(app),
        .no => {
            if (app.ask != null) app.answer(false) else app.end.stop();
            app.stir();
        },
        else => {},
    }
}
