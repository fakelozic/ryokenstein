//! What is playing, at the bottom right of the lock screen, without an edge. Its buttons come when somebody does.

const std = @import("std");
const zui = @import("zui");
const music = @import("music");
const kit = @import("../kit.zig");
const look = @import("../look.zig");
const fonts = @import("fonts.zig");
const waits = @import("waits.zig");
const places = @import("places.zig");
const Places = places.Places;
const Lock = @import("state.zig").Lock;
const Ui = zui.Ui;
const Rect = zui.draw.Rect;
const put = kit.put;

pub const high = 40;
/// Its lower edge is so far above the screen's.
pub const foot = places.song_up - high / 2;
const picture = 32;
const beside = picture + 14;
const button = 32;
const buttons = 2 * button + 2;
/// Less room than this isn't enough to say anything.
const least = 180;

/// What is known of the song, and how to ask for something.
pub const Heard = struct {
    line: ?*music.Client = null,
    now: ?music.Song = null,
    coming: ?music.Song = null,

    /// True: something is different.
    pub fn take(q: *Heard, now: u64) bool {
        const l = q.line orelse return false;
        var news = false;
        while (l.next(now)) |event| switch (event) {
            .began => {},
            // Who said it is gone: nobody could stop it.
            .ended => {
                news = q.now != null;
                q.now = null;
                q.coming = null;
            },
            .said => |said| switch (said) {
                .song => |s| q.coming = s,
                .done => {
                    q.now = q.coming;
                    q.coming = null;
                    news = true;
                },
            },
        };
        return news;
    }
    pub fn ask(q: *Heard, what: music.Asked) void {
        if (q.line) |l| _ = l.ask(what);
    }
};

/// `from`: what lies to its left ends there.
pub fn draw(ui: *Ui, l: *Lock, at: *const Places, from: f32, all: Rect) void {
    const app = &l.app;
    const p = &app.pal;
    const song = if (l.song.now) |*s| s else return;
    const right = at.song;
    // Beside messages with words it is one more line of them: the same edges.
    const lined = !at.middle and l.waits.now.ones > 0 and right - waits.wide >= from + waits.air;
    const room = @min(waits.wide, right - from - waits.air);
    if (room < least) return;
    const awake = app.slideIn(ui, &l.moves.song, if (l.awake) 1 else 0, 2.7);
    const mid = all.bottom() - places.song_up;
    const name = kit.style(.medium, 15);
    const more = kit.style(.text, 13.5);
    var b: [340]u8 = undefined;
    const who = if (song.artist.len > 0) std.fmt.bufPrint(&b, "{s} · {s}", .{ song.player.slice(), song.artist.slice() }) catch song.player.slice() else song.player.slice();
    const title = if (song.title.len > 0) song.title.slice() else song.player.slice();
    const under = if (song.title.len > 0) who else "";
    const w = @min(room - beside - buttons - 14, @max(kit.wide(ui, name, title), kit.wide(ui, more, under)));
    // At rest it stands at the edge; the buttons push it aside.
    const x = kit.onPixel(ui, if (lined) right - waits.wide else right - beside - w - (buttons + 14) * awake);
    kit.element(ui, "song");
    cover(ui, l, song, x + picture / 2, mid);
    if (under.len > 0) {
        _ = put(ui, name, title, x + beside, mid - 9.5, .left, w, p.ink.withAlpha(0.86));
        _ = put(ui, more, under, x + beside, mid + 10, .left, w, p.txt.withAlpha(0.92));
    } else _ = put(ui, name, title, x + beside, mid, .left, w, p.ink.withAlpha(0.86));
    if (awake <= 0.004) return;
    const to = right - buttons;
    if (song.can and press(ui, l, "toggle song", if (song.playing) .pause else .play, to + if (song.next) @as(f32, 0) else button + 2, mid, awake)) l.song.ask(.toggle);
    if (song.next and press(ui, l, "next song", .next, to + button + 2, mid, awake)) l.song.ask(.next);
}

/// Its picture, or where it has none, the light of the lock screen in small.
fn cover(ui: *Ui, l: *Lock, song: *const music.Song, x: f32, mid: f32) void {
    const app = &l.app;
    if (song.art.len > 0 and !l.plain) switch (app.pictures.get("", song.art.slice(), app.pixels(picture), 0)) {
        .coming => return,
        .image => |image| return kit.shown(ui, image, x, mid, picture, look.inner),
        .none => {},
    };
    const r: Rect = .{ .x = x - picture / 2, .y = mid - picture / 2, .w = picture, .h = picture };
    kit.box(ui, r, .{ .radius = look.inner, .exponent = look.exponent, .fill = app.pal.ink.withAlpha(0.14) });
    kit.signAt(ui, app, .note, x, mid, 20, app.pal.ink.withAlpha(0.8), app.pal.cool);
}

fn press(ui: *Ui, l: *Lock, name: []const u8, which: kit.Sign, x: f32, mid: f32, seen: f32) bool {
    const r: Rect = .{ .x = x, .y = mid - button / 2, .w = button, .h = button };
    const h = kit.press(ui, name, r);
    kit.element(ui, name);
    if (h.over) kit.plate(ui, r, l.app.pal.over.withAlpha(l.app.pal.over.a * seen));
    kit.signAt(ui, &l.app, which, x + button / 2, mid, 20, l.app.pal.ink.withAlpha(seen * @as(f32, if (h.over) 1 else 0.85)), l.app.pal.cool);
    return h.hit and l.awake;
}
