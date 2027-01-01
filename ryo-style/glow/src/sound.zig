//! Sound: how loud everything is, through which device, and what is playing. The part `sound` of ryo-cage
//! knows; here is what it said last, and what a person makes of it.

const std = @import("std");
const zui = @import("zui");
const part = @import("sound");
const kit = @import("kit.zig");
const look = @import("look.zig");
const App = @import("app.zig").App;
const Ui = zui.Ui;
const Track = zui.motion.Track;
const Rect = zui.draw.Rect;
const put = kit.put;
const style = kit.style;

pub const Kind = part.Kind;
pub const One = part.One;
pub const State = part.State;
pub const Asked = part.Asked;

pub const Sound = struct {
    /// Null in tests: what is wished for happens here only.
    line: ?*part.Client = null,
    now: State = .{},
    /// What the part is just saying, until it is done.
    coming: State = .{},
    /// Wishes since the line began.
    sent: u32 = 0,
    /// So many of them the part had when it spoke last.
    heard: u32 = 0,
    /// A change of how loud the output is, until it is over (chimes.zig).
    tap: @import("chimes.zig").Tap = .{},
    level: f32 = 0,
    /// Its sign, at the panel and wherever else.
    speaker: kit.Speaker = .{},
    listening: bool = false,
    scroll: kit.Scroll = .{},
    /// How much of an app's name is seen at its picture, and which one of them it is.
    names: Track = .{},
    named: usize = 0,
    /// Which of its two halves the menu shows, and the plate that marks it.
    half: Half = .devices,
    slide: kit.Slide = .{},
    /// What was wished for last, for the tests.
    last: ?Asked = null,

    pub fn opened(s: *Sound) void {
        s.scroll = .{};
        s.level = 0;
        s.half = .devices;
        s.slide = .{};
    }

    /// Whether the microphone's level is wanted: only then is it listened to.
    pub fn listen(s: *Sound, on: bool) void {
        if (s.listening == on) return;
        s.listening = on;
        s.level = 0;
        if (s.line) |l| _ = l.ask(Asked{ .listen = .{ .on = on } });
    }

    /// Takes what the part said. True: something is different.
    pub fn take(s: *Sound, now: u64) bool {
        const l = s.line orelse return false;
        var news = false;
        while (l.next(now)) |event| switch (event) {
            // It counts anew, and doesn't know who listens.
            .began => {
                s.sent = 0;
                s.heard = 0;
                if (s.listening) _ = l.ask(Asked{ .listen = .{ .on = true } });
            },
            .ended => {
                s.coming = .{};
                s.now = .{};
                s.level = 0;
                s.tap.forget();
                news = true;
            },
            .said => |said| switch (said) {
                .one => |o| s.coming.add(o),
                .card => |c| s.coming.addCard(c),
                .way => |w| s.coming.addWay(w),
                .done => |d| {
                    // What was wished for since is more right than an older answer.
                    s.heard = d.heard;
                    if (d.heard == s.sent) s.now = s.coming;
                    s.coming = .{};
                    news = true;
                },
                .level => |v| {
                    s.level = v.value;
                    news = true;
                },
            },
        };
        return news;
    }

    /// Here at once, and with the part soon after.
    fn wish(s: *Sound, asked: Asked) void {
        s.last = asked;
        const l = s.line orelse return;
        s.sent +%= 1;
        var numbered = asked;
        switch (numbered) {
            .listen => unreachable,
            inline else => |*w| w.n = s.sent,
        }
        // Nobody there: the next line tells how things are.
        if (!l.ask(numbered)) s.sent = 0;
    }

    /// What was wished for last is so.
    pub fn granted(s: *const Sound) bool {
        return s.line == null or s.heard == s.sent;
    }
    /// An app plays something that can be heard.
    pub fn plays(s: *Sound) bool {
        for (s.now.slice()) |*o| if (o.kind == .app and !quiet(o)) return true;
        return false;
    }

    /// This device is the one to use.
    pub fn choose(s: *Sound, kind: Kind, key: u64) void {
        const o = s.now.find(kind, key) orelse return;
        for (s.now.slice()) |*q| if (q.kind == kind) {
            q.chosen = q == o;
        };
        s.wish(.{ .choose = .{ .kind = kind, .key = key } });
    }
    /// This card is used in this way from now on.
    pub fn use(s: *Sound, card: u64, way: u64) void {
        for (s.now.waysNow()) |*w| if (w.card == card) {
            w.on = w.key == way;
        };
        s.wish(.{ .way = .{ .card = card, .to = way } });
    }
    fn muted(s: *Sound, o: *One, on: bool) void {
        o.muted = on;
        s.wish(.{ .mute = .{ .kind = o.kind, .key = o.key, .on = on } });
    }

    /// Setting it to something is wanting to hear it.
    pub fn set(s: *Sound, kind: Kind, key: u64, volume: u16) void {
        const o = s.now.find(kind, key) orelse return;
        if (o.muted) s.muted(o, false);
        if (o.volume == volume) return;
        o.volume = volume;
        s.wish(.{ .volume = .{ .kind = kind, .key = key, .to = volume } });
    }
    pub fn mute(s: *Sound, kind: Kind, key: u64) void {
        const o = s.now.find(kind, key) orelse return;
        s.muted(o, !o.muted);
    }

    /// From the wheel and the keys, for the output in use. False: there is none.
    pub fn louder(s: *Sound, by: i32, top: u16) bool {
        const o = s.now.chosen(.out) orelse return false;
        s.tap.begin(o);
        // Past the most it may be, it only goes down.
        const high = if (by > 0) @max(top, o.volume) else o.volume;
        s.set(.out, o.key, @intCast(std.math.clamp(@as(i32, o.volume) + by, 0, high)));
        return true;
    }

    /// What is heard from is drawn with so many waves.
    pub fn waves(s: *Sound) u2 {
        const o = s.now.chosen(.out) orelse return 0;
        return kit.wavesOf(o.volume, o.muted);
    }
    /// The speaker that shows it, at the panel and where else it is seen. `off`: its ink when nothing is heard.
    pub fn draw(s: *Sound, ui: *Ui, app: *App, x: f32, y: f32, size: f32, ink: zui.draw.Color, off: zui.draw.Color) void {
        const key = if (s.now.chosen(.out)) |o| o.key else 0;
        kit.speaker(ui, app, &s.speaker, key, s.waves(), x, y, size, ink, off);
    }
};

pub fn quiet(o: *const One) bool {
    return o.muted or o.volume == 0;
}

// ── what opens ───────────────────────────────────────────────────────────────────────────────

const Half = enum { devices, apps };
const wide = 316;
const top_kind: look.Head = .sound;
const head = top_kind.high;
const slide = 32;
const label = 24;
const line = 7;
/// Every slider begins and ends in the same place, whatever it is of.
const bar_x = 40;
const bar_wide = 230;
/// The devices to choose from are so high, so far from each other, and from what comes next.
const chip = 24;
const chip_gap = 4;
const chip_end = 5;

/// Under a slider: the devices that were pinned in Settings, and the one in use. Without a pinned one there are none.
const Chips = struct {
    app: *const App,
    kind: Kind,
    any: bool,
    i: usize = 0,
    x: f32 = 0,
    y: f32 = 0,

    fn of(app: *const App, kind: Kind) Chips {
        const pins = app.choices().sounds.pins;
        const any = for (app.sound.now.items()) |*o| {
            if (o.kind == kind and holds(pins, o.id.slice())) break true;
        } else false;
        return .{ .app = app, .kind = kind, .any = any };
    }
    /// The next one, and where it is from the first on.
    fn next(c: *Chips) ?struct { one: *const One, x: f32, y: f32, w: f32 } {
        if (!c.any) return null;
        const all = c.app.sound.now.items();
        while (c.i < all.len) {
            const o = &all[c.i];
            c.i += 1;
            if (o.kind != c.kind or !o.chosen and !holds(c.app.choices().sounds.pins, o.id.slice())) continue;
            const w = @min(bar_wide, @ceil(kit.measure(c.app.fonts.?, chip_style, o.name.slice())) + 18);
            if (c.x > 0 and c.x + w > bar_wide) {
                c.x = 0;
                c.y += chip + chip_gap;
            }
            defer c.x += w + chip_gap;
            return .{ .one = o, .x = c.x, .y = c.y, .w = w };
        }
        return null;
    }
    fn high(app: *const App, kind: Kind) f32 {
        var c: Chips = .of(app, kind);
        while (c.next()) |_| {}
        return if (c.x == 0) 0 else c.y + chip + chip_end;
    }
};
const chip_style = style(.text, 12);
const holds = @import("app.zig").holds;

fn whole(app: *const App, half: Half) f32 {
    const s = &app.sound;
    var h: f32 = head + 6;
    switch (half) {
        .devices => {
            h += if (s.now.many(.out) > 0) device(app, .out) else 52;
            if (s.now.many(.in) > 0) h += device(app, .in);
        },
        .apps => {
            const plays: f32 = @floatFromInt(s.now.many(.app));
            const records: f32 = @floatFromInt(s.now.many(.rec));
            if (plays > 0) h += label + plays * slide;
            if (records > 0) h += label + records * slide;
            if (plays > 0 and records > 0) h += line;
            if (plays + records == 0) h += 52;
        },
    }
    return h;
}
/// One device: whose slider it is, the slider, and the others to choose from.
fn device(app: *const App, kind: Kind) f32 {
    const chosen = Chips.high(app, kind);
    return if (chosen > 0) slide + chosen else label + slide;
}

/// As high as the higher half: what is under the mouse stays there when the other one is shown.
pub fn sizeOf(app: *App) [2]f32 {
    return .{ wide, @min(@max(whole(app, .devices), whole(app, .apps)), app.screen[1] - app.high() - 2 * look.gap) };
}

/// Two halves: what one hears and speaks with, and the apps that play or record. Which device is used is chosen in
/// Settings, or here among those that were pinned there; what else there is to choose of a device is in Settings only.
pub fn view(ui: *Ui, app: *App, r: Rect) void {
    const s = &app.sound;
    if (kit.headGear(ui, app, r, top_kind, "sound")) return;
    kit.head(ui, app, r, top_kind, "Sound");
    const names = [_][]const u8{ "Devices", "Applications" };
    if (kit.segmented(ui, app, "half", r.right() - 8 - 28 - 6, r.y + head / 2, &names, .small, @backingInt(s.half), &s.slide)) |i| {
        s.half = @fromBackingInt(@as(@typeInfo(Half).@"enum".tag_type, @intCast(i)));
        s.scroll = .{};
        app.stir();
    }
    const area: Rect = .{ .x = r.x, .y = r.y + head, .w = r.w, .h = r.h - head };
    const y = area.y - s.scroll.begin(ui, app, area, whole(app, s.half) - head);
    defer s.scroll.end(ui, app);
    switch (s.half) {
        .devices => devices(ui, app, r, y),
        .apps => apps(ui, app, r, y),
    }
}

fn devices(ui: *Ui, app: *App, r: Rect, top: f32) void {
    const s = &app.sound;
    var y = top;
    if (s.now.many(.out) == 0) {
        none(ui, app, r, y, "No output device found");
        y += 52;
    }
    for ([_]Kind{ .out, .in }) |kind| if (s.now.many(kind) > 0) {
        const o = s.now.chosen(kind) orelse &One{ .kind = kind, .key = 0, .muted = true };
        // Where there are some to choose from, the one in use is among them.
        if (Chips.high(app, kind) == 0) {
            title(ui, app, r, y, if (o.name.len > 0) o.name.slice() else "Not in use", kind == .out);
            y += label;
        }
        _ = gauge(ui, app, r, y, o);
        y = chips(ui, app, r, y + slide, kind);
    };
}

fn apps(ui: *Ui, app: *App, r: Rect, top: f32) void {
    const s = &app.sound;
    if (s.now.many(.app) + s.now.many(.rec) == 0) return none(ui, app, r, top, "No app is playing or recording");
    var y = top;
    // Whose slider it is, while the mouse is on its picture.
    var over: ?struct { i: usize, y: f32 } = null;
    var spot: f32 = 0;
    for ([_]struct { Kind, []const u8 }{ .{ .app, "Playing" }, .{ .rec, "Using the microphone" } }) |half| {
        if (s.now.many(half[0]) == 0) continue;
        if (y > top) {
            kit.level(ui, r.x, y + 3, r.w, app.pal.hair);
            y += line;
        }
        title(ui, app, r, y, half[1], half[0] == .app);
        y += label;
        for (s.now.slice(), 0..) |*o, i| if (o.kind == half[0]) {
            if (gauge(ui, app, r, y, o)) over = .{ .i = i, .y = y };
            if (i == s.named) spot = y;
            y += slide;
        };
    }
    if (over) |q| {
        s.named = q.i;
        spot = q.y;
    }
    const seen = app.slide(ui, &s.names, if (over != null) 1 else 0);
    if (seen == 0 or s.named >= s.now.count or spot == 0) return;
    kit.tip(ui, nameOf(app, &s.now.all[s.named]), r.x + bar_x - 2, spot + slide / 2, r.w - bar_x - 12, seen);
}

fn nameOf(app: *const App, o: *const One) []const u8 {
    return if (app.apps.owner(o.id.slice()) orelse app.apps.owner(o.name.slice())) |a| a.name else o.name.slice();
}

fn none(ui: *Ui, app: *App, r: Rect, y: f32, words: []const u8) void {
    kit.element(ui, "none");
    _ = put(ui, style(.text, 13), words, r.x + r.w / 2, y + 26, .middle, null, app.pal.sub);
}
fn title(ui: *Ui, app: *App, r: Rect, y: f32, words: []const u8, first: bool) void {
    kit.element(ui, if (first) "title" else "title 2");
    _ = put(ui, style(.medium, 12), words, r.x + 14, y + label / 2 + 1, .left, r.w - 28, app.pal.sub);
}

fn chips(ui: *Ui, app: *App, r: Rect, y: f32, kind: Kind) f32 {
    const p = &app.pal;
    var c: Chips = .of(app, kind);
    while (c.next()) |q| {
        const at: Rect = .{ .x = r.x + bar_x + q.x, .y = y + q.y, .w = q.w, .h = chip };
        const h = kit.pressN(ui, "device", q.one.key, kit.seen(app, at));
        kit.elementN(ui, "device", q.one.key);
        const on = q.one.chosen or h.down;
        kit.plate(ui, at, if (on) p.on else if (h.over) p.over else p.flat);
        _ = put(ui, chip_style, q.one.name.slice(), at.x + 9, at.y + chip / 2, .left, at.w - 18, if (on or h.over) p.ink else p.sub);
        if (h.hit and !q.one.chosen) app.sound.choose(kind, q.one.key);
    }
    return y + Chips.high(app, kind);
}

/// A slider, what it is of before it, and its number after it. A click on what it is of silences it. True: the mouse is
/// on that.
fn gauge(ui: *Ui, app: *App, r: Rect, y: f32, o: *const One) bool {
    const p = &app.pal;
    const s = &app.sound;
    const mid = y + slide / 2;
    // A speaker and a microphone may have the same number, or the next one.
    const n = o.key *% 8 +% @backingInt(o.kind);
    const button = r.x + 6;
    const h = kit.spot(ui, app, "mute", n, button, mid);
    const ink = if (h.over) p.ink else p.sub;
    switch (o.kind) {
        .in => kit.sign(ui, app, if (o.muted) .mic_off else .mic, button + 14, mid, if (o.muted) p.warn else ink),
        .out => if (o.chosen) s.draw(ui, app, button + 14, mid, kit.usual, ink, p.warn) else kit.speaker(ui, app, null, 0, kit.wavesOf(o.volume, o.muted), button + 14, mid, kit.usual, ink, p.warn),
        .app, .rec => {
            const known = app.apps.owner(o.id.slice()) orelse app.apps.owner(o.name.slice());
            kit.icon(ui, app, if (known) |a| a.icon else o.id.slice(), nameOf(app, o), button + 14, mid, 20, if (o.muted) 0.35 else 1);
            if (o.muted) if (o.kind == .rec) kit.signAt(ui, app, .mic_off, button + 22, mid + 7, 13, p.ink, p.ink) else kit.speaker(ui, app, null, 0, 0, button + 22, mid + 7, 13, p.ink, p.ink);
        },
    }
    if (h.hit) {
        s.mute(o.kind, o.key);
        return h.over;
    }
    const top: u16 = if (o.kind == .out and app.choices().loud) 150 else 100;
    const moved = kit.slides(ui, app, "volume", n, r.x + bar_x, mid, bar_wide, @floatFromInt(@min(top, o.volume)), @floatFromInt(top), o.muted);
    const new = moved.to;
    const shown: u16 = if (new) |v| @intFromFloat(@round(v)) else o.volume;
    var b: [8]u8 = undefined;
    _ = put(ui, style(.medium, 13), std.fmt.bufPrint(&b, "{d}", .{shown}) catch "", r.right() - 14, mid, .right, null, p.ink);
    if (o.kind == .out and new != null) s.tap.begin(o);
    if (new != null) s.set(o.kind, o.key, shown);
    // Let go: how loud it is now can be heard.
    if (o.kind == .out and moved.let) s.tap.end();
    return h.over;
}

/// What shows for a moment when the wheel or a key changed it.
pub fn quickSize(app: *const App, fonts: *const zui.text.Fonts) [2]f32 {
    return .{ if (app.quick.what == .light and app.lights.now == null) 42 + @ceil(kit.measure(fonts, style(.text, 14), no_light)) + 14 else 164, 36 };
}
const no_light = "This display’s brightness can’t be changed here";

pub fn quick(ui: *Ui, app: *App, r: Rect) void {
    const p = &app.pal;
    const mid = r.y + r.h / 2;
    if (app.quick.what == .light) {
        kit.sign(ui, app, .sun, r.x + 22, mid, p.ink);
        const now = app.lights.now orelse {
            _ = put(ui, style(.text, 14), no_light, r.x + 42, mid, .left, r.w - 50, p.ink);
            return;
        };
        return quickBar(ui, app, r, now, 100, false);
    }
    if (app.quick.what == .mic) {
        const o = app.sound.now.chosen(.in);
        const off = o == null or o.?.muted;
        kit.sign(ui, app, if (off) .mic_off else .mic, r.x + 22, mid, p.ink);
        _ = put(ui, style(.text, 14), if (off) "Microphone off" else "Microphone on", r.x + 42, mid, .left, r.w - 50, p.ink);
        return;
    }
    const o = app.sound.now.chosen(.out) orelse return;
    app.sound.draw(ui, app, r.x + 22, mid, kit.usual, p.ink, p.ink);
    quickBar(ui, app, r, o.volume, if (app.choices().loud) 150 else 100, o.muted);
}
/// A line as long as `now` is of `top`, and the number.
fn quickBar(ui: *Ui, app: *App, r: Rect, now: u16, top: f32, off: bool) void {
    const p = &app.pal;
    const mid = r.y + r.h / 2;
    const bar: Rect = .{ .x = r.x + 42, .y = mid - 2, .w = r.w - 42 - 12 - 27 - 10, .h = 4 };
    const end = kit.onPixel(ui, bar.x + bar.w * @min(1, @as(f32, @floatFromInt(now)) / top));
    // A small gap shows where 100 % is, when it goes further.
    const full = kit.onPixel(ui, bar.x + bar.w * 100 / top);
    for ([_]struct { f32, f32, zui.draw.Color }{ .{ bar.x, full, if (off) p.dim else p.cool }, .{ full, bar.right(), if (off) p.dim else p.warn } }) |q| {
        const from = if (q[0] > bar.x) q[0] + 1 else q[0];
        const to = if (q[1] < bar.right()) q[1] - 1 else q[1];
        for ([_]struct { f32, f32, zui.draw.Color }{ .{ from, @min(end, to), q[2] }, .{ @max(end, from), to, p.track } }) |piece| if (piece[1] > piece[0]) {
            kit.clip(ui, .{ .x = piece[0], .y = bar.y, .w = piece[1] - piece[0], .h = bar.h });
            kit.box(ui, bar, .{ .radius = 2, .fill = piece[2] });
            kit.unclip(ui);
        };
    }
    var b: [8]u8 = undefined;
    _ = put(ui, style(.medium, 14), std.fmt.bufPrint(&b, "{d}", .{now}) catch "", r.right() - 12, mid, .right, null, p.ink);
}

const t = std.testing;

test "wishes: the newest counts, and older answers don't undo them" {
    const talk = @import("line");
    var room: talk.place.Room = undefined;
    try room.init();
    defer room.deinit();
    var server: talk.Server(Asked, struct {}) = try .init(t.allocator, room.env(), "sound");
    defer server.deinit();
    var l: part.Client = try .init(t.allocator, room.env(), "sound");
    defer l.deinit();
    var s: Sound = .{ .line = &l };
    s.listen(true);
    // Nobody is there yet.
    try t.expect(!s.take(0));
    const guest = server.next().?.came;
    const Say = struct {
        fn all(g: anytype, volume: u16, heard: u32) void {
            g.say(part.Said{ .one = .{ .kind = .out, .key = 7, .volume = volume, .chosen = true } });
            g.say(part.Said{ .one = .{ .kind = .out, .key = 9, .volume = 10 } });
            g.say(part.Said{ .done = .{ .heard = heard } });
        }
    };
    try t.expect(server.next().?.asked.what.listen.on);
    Say.all(guest, 40, 0);
    server.flush();
    try t.expect(s.take(0));
    try t.expect(s.now.count == 2 and s.now.chosen(.out).?.volume == 40);
    s.set(.out, 7, 50);
    s.set(.out, 7, 60);
    const w = server.next().?.asked.what.volume;
    try t.expect(w.key == 7 and w.to == 50 and w.n == 1);
    // An answer from before.
    Say.all(guest, 50, 1);
    server.flush();
    _ = s.take(0);
    try t.expectEqual(60, s.now.chosen(.out).?.volume);
    Say.all(guest, 58, 2);
    server.flush();
    _ = s.take(0);
    try t.expectEqual(58, s.now.chosen(.out).?.volume);
    // Louder than it may be: it doesn't jump down, and doesn't go up.
    s.now.chosen(.out).?.volume = 120;
    try t.expect(s.louder(2, 100));
    try t.expectEqual(120, s.now.chosen(.out).?.volume);
    try t.expect(s.louder(-2, 100));
    try t.expectEqual(118, s.now.chosen(.out).?.volume);
    s.choose(.out, 9);
    try t.expectEqual(9, s.now.chosen(.out).?.key);
    s.mute(.out, 9);
    try t.expectEqual(0, s.waves());
    s.set(.out, 9, 80);
    try t.expectEqual(3, s.waves());
    // The part broke: nothing is there, until the next one says so.
    guest.wire.close();
    try t.expect(s.take(1));
    try t.expect(s.now.count == 0 and s.waves() == 0);
    try t.expect(!s.take(l.deadline().?));
    s.sent = 0;
    while (server.next()) |event| if (event == .came) Say.all(event.came, 33, 0);
    server.flush();
    try t.expect(s.take(0));
    try t.expectEqual(33, s.now.chosen(.out).?.volume);
}
