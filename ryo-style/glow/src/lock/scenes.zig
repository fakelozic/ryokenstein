//! The lock screen without a screen: drawn into pictures to look at, over its light, and played by the tests.

const std = @import("std");
const zui = @import("zui");
const prefs = @import("../prefs.zig");
const fonts_mod = @import("fonts.zig");
const view = @import("view.zig");
const sky = @import("sky.zig");
const state = @import("state.zig");
const app_mod = @import("../app.zig");
const Lock = state.Lock;
const People = @import("people.zig").People;
const Icons = @import("pictures").icons.Icons;
const Harness = zui.ui.testing.Harness;
const sys = zui.os.sys;
const dirs = zui.os.private_file.testing_dir;
const ms = std.time.ns_per_ms;

/// Where the photos are that come with RyOS. The tests do without them.
var photos: []const u8 = "/nowhere";

pub const Play = struct {
    h: Harness = undefined,
    l: Lock = undefined,
    fonts: zui.text.Fonts = undefined,
    dir: sys.Path = undefined,
    words: [4][400]u8 = undefined,
    block: [6:null]?[*:0]const u8 = undefined,
    seen: u64 = 0,
    open: bool = false,
    people: People = undefined,

    /// In place: its addresses are kept.
    pub fn init(p: *Play, gpa: std.mem.Allocator, size: [2]u32, scale: zui.draw.Scale, choices: prefs.Prefs) !void {
        p.* = .{};
        p.dir = try dirs.make("ryo-lock");
        errdefer dirs.removeTree(p.dir.slice()) catch {};
        p.block = @splat(null);
        p.block[0] = (try std.fmt.bufPrintSentinel(&p.words[0], "HOME={s}", .{p.dir.slice()}, 0)).ptr;
        p.block[1] = (try std.fmt.bufPrintSentinel(&p.words[1], "XDG_DATA_DIRS={s}", .{photos}, 0)).ptr;
        p.block[2] = "PATH=/usr/bin:/bin";
        p.fonts = fonts_mod.own();
        try p.h.init(gpa, .{ .size = size, .scale = scale, .fonts = &p.fonts, .format = .argb8888, .check_every_frame = false });
        errdefer p.h.deinit();
        try p.l.init(gpa, .{ .block = &p.block });
        errdefer p.l.deinit();
        p.l.app.store.set(choices);
        p.l.app.now = .{ .year = 2026, .month = 12, .day = 24, .weekday = 3, .hour = 21, .minute = 47, .second = 8 };
        p.l.dress();
        p.l.name = .of("fak" ++ "3");
        p.l.app.sound.now.add(.{ .kind = .out, .key = 1, .name = .of("Headphones"), .volume = 62, .chosen = true });
        p.l.app.internet.net.link.way = .wired;
        p.l.app.time = p.h.now;
        p.l.born = p.h.now;
    }
    pub fn deinit(p: *Play) void {
        p.l.deinit();
        p.h.deinit();
        dirs.removeTree(p.dir.slice()) catch {};
    }

    /// A program that asks nobody: "right" knows one word, the others say what they are called.
    pub fn asker(p: *Play, script: []const u8) !void {
        const at = try sys.Path.join(&.{ p.dir.slice(), "ask" });
        try zui.os.private_file.replace(at.slice(), script);
        _ = try sys.check(std.os.linux.chmod(at.z(), 0o700));
        p.l.asker = at;
    }

    /// Before anybody is in: this many can log in, and the first one did the last time.
    pub fn login(p: *Play, many: usize) void {
        const q = &p.people;
        q.init(.{ .block = &p.block }, &.{}, null);
        q.looks = p.dir.slice();
        q.offer("ryokenstein", "[Desktop Entry]\nName=RyOS\nExec=/usr/lib/ryo/session\nDesktopNames=Ryokenstein\n", null);
        std.mem.swap(@import("people.zig").Desktop, &q.desktops[0], &q.desktops[1]);
        const names = [_][2][]const u8{ .{ "ann", "Ann Lee" }, .{ "ben", "Ben" }, .{ "guest", "" }, .{ "maximilian", "Maximilian Alexander von der Hohenstaufen-Weissenburg" }, .{ "zoe", "Zoë" }, .{ "li", "李小龍" } };
        for (0..many) |i| {
            const one = &names[i % names.len];
            var b: [40]u8 = undefined;
            // The first one is who tries this: their files count as that person's.
            q.add(if (i == 0) std.os.linux.getuid() else @intCast(70_000 + i), if (i < names.len) one[0] else std.fmt.bufPrint(&b, "{s}{d}", .{ one[0], i }) catch unreachable, one[1], "/bin/bash");
        }
        for (q.all[0..q.len], 0..) |*one, i| one.hue = @intCast(i % 6);
        q.remember();
        p.l.people = q;
        if (q.person()) |one| p.l.name = one.name;
        p.l.app.stir();
    }

    /// They have a picture of their own, all in one colour.
    pub fn bringFace(p: *Play, c: u24) !void {
        const app = &p.l.app;
        const file = try zui.draw.png.encode(app.gpa, 1, 1, &.{ @truncate(c >> 16), @truncate(c >> 8), @truncate(c), 255 });
        defer app.gpa.free(file);
        const at = @import("../settings/pictures.zig").faces(app.env) orelse return error.NoFolder;
        try sys.makePath(at.slice(), 0o700);
        try zui.os.private_file.replace((try sys.Path.join(&.{ at.slice(), "1.png" })).slice(), file);
        var to = app.choices().*;
        to.me.photo = "1.png";
        app.store.set(to);
        app.stir();
    }

    pub fn plays(p: *Play, on: bool) void {
        p.l.song.now = .{ .player = .of("Tape"), .title = .of("Night Drive"), .artist = .of("Lofi mix"), .playing = on, .can = true, .next = true };
        p.l.app.stir();
    }
    /// Messages: which apps, or also their words.
    pub fn waits(p: *Play, words: bool) void {
        const now = &p.l.waits.now;
        p.l.app.wall = 1_800_000_000;
        now.* = .{ .few = 3, .all = 5 };
        now.apps[0..3].* = .{
            .{ .name = .of("Telegram"), .icon = .of("org.telegram.desktop"), .count = 1 },
            .{ .name = .of("Slack"), .icon = .of("com.slack.Slack"), .count = 3 },
            .{ .name = .of("Discord"), .icon = .of("com.discordapp.Discord"), .count = 1 },
        };
        if (words) {
            now.ones = 3;
            now.words[0..3].* = .{
                .{ .name = .of("Telegram"), .icon = .of("org.telegram.desktop"), .title = .of("Papa"), .words = .of("Call me when you are free"), .at = p.l.app.wall },
                .{ .name = .of("Slack"), .icon = .of("com.slack.Slack"), .title = .of("Ana"), .words = .of("The new build is up, can you have a look at it before the others do?"), .at = p.l.app.wall - 240 },
                .{ .name = .of("Slack"), .icon = .of("com.slack.Slack"), .title = .of("Design"), .words = .of("Leo: I like the second one"), .at = p.l.app.wall - 720 },
            };
        }
        p.l.app.stir();
    }

    pub fn frame(p: *Play) !void {
        if (p.l.step(p.h.now)) p.open = true;
        if (p.l.app.version != p.seen) p.h.ui.refresh();
        p.seen = p.l.app.version;
        p.h.ui.setMotion(p.l.app.choices().motion > 0);
        _ = try p.h.frame(view.build, &p.l);
    }
    /// So many thousandths of a second go by.
    pub fn wait(p: *Play, long: u64) !void {
        const until = p.h.now + long * ms;
        while (p.h.now < until) {
            p.h.advance(@min(16 * ms, until - p.h.now));
            try p.frame();
        }
        try p.frame();
    }
    /// Until the program that asks has answered.
    pub fn answered(p: *Play) !void {
        for (0..2000) |_| {
            if (!p.l.job.runs()) return p.wait(0);
            sys.sleepNs(ms);
            try p.frame();
        }
        return error.NoAnswer;
    }

    /// Where an element of the last picture lies. Null: it isn't in it.
    pub fn drawn(p: *Play, name: []const u8, n: ?u64) ?zui.draw.Rect {
        const ui = &p.h.ui;
        const id = zui.ui.id.of(ui.scopeId(), name);
        const key = if (n) |i| zui.ui.id.ofValue(id, i) else id;
        const scale = ui.info.scale;
        var out: zui.draw.DeviceRect = .{};
        var groups = ui.list.groups();
        while (groups.next()) |g| if (g.key == key) {
            for (ui.list.commands.items[g.first..g.end]) |*c| out = out.join(zui.draw.list.paintBounds(c, scale));
        };
        if (out.isEmpty()) return null;
        const f = scale.factor();
        const x: f32 = @floatFromInt(out.x0);
        const y: f32 = @floatFromInt(out.y0);
        return .{ .x = x / f, .y = y / f, .w = @as(f32, @floatFromInt(out.x1)) / f - x / f, .h = @as(f32, @floatFromInt(out.y1)) / f - y / f };
    }

    pub fn press(p: *Play, k: zui.input.Key, mods: zui.input.Mods) !void {
        p.l.key(&.{ .key = k, .state = .pressed, .mods = mods }, p.h.now);
        try p.frame();
    }
    pub fn write(p: *Play, words: []const u8) !void {
        var it: std.unicode.Utf8Iterator = .{ .bytes = words, .i = 0 };
        while (it.nextCodepointSlice()) |c| {
            var e: zui.input.KeyEvent = .{ .key = @fromBackingInt(500), .state = .pressed, .text_len = @intCast(c.len) };
            if (std.mem.eql(u8, c, " ")) e.key = .space;
            @memcpy(e.text_buf[0..c.len], c);
            p.l.key(&e, p.h.now);
            try p.wait(50);
        }
    }
    pub fn clickAt(p: *Play, x: f32, y: f32) !void {
        p.l.moved(100, p.h.now);
        p.h.move(x, y);
        try p.frame();
        p.h.press(x, y);
        try p.frame();
        p.h.release(x, y);
        try p.frame();
        try p.frame();
    }
    pub fn click(p: *Play, name: []const u8) !void {
        const n = try p.h.handle(name);
        const at = n.center();
        try p.clickAt(at[0], at[1]);
    }

    /// All of it, as the window program puts it together.
    pub fn picture(p: *Play, gpa: std.mem.Allocator, env: sys.Environ) ![]u8 {
        const w: u32 = @intCast(p.h.width);
        const h: u32 = @intCast(p.h.height);
        const under = try gpa.alloc(u32, @as(usize, w) * h);
        defer gpa.free(under);
        const one = try gpa.alloc(u32, under.len);
        defer gpa.free(one);
        @memset(under, 0xff000000);
        for (sky.seen(p.l.wish.kind, p.l.brightness(p.h.now))[0..p.l.wish.kind.pictures()], 0..) |much, i| {
            if (much == 0) continue;
            sky.paint(gpa, env, &p.l.wish, i, one, w, h);
            sky.mix(under, one, much);
        }
        const rgba = try gpa.alloc(u8, under.len * 4);
        defer gpa.free(rgba);
        for (under, p.h.pixels, 0..) |u, o, i| {
            const a = o >> 24;
            for ([_]u5{ 16, 8, 0 }, 0..) |shift, k| rgba[i * 4 + k] = @intCast(@min(255, (o >> shift & 255) + ((u >> shift & 255) * (255 - a) + 127) / 255));
            rgba[i * 4 + 3] = 255;
        }
        return zui.draw.png.encode(gpa, w, h, rgba);
    }
};

pub const Scene = struct {
    name: []const u8,
    choices: prefs.Prefs = .{},
    size: [2]u32 = .{ 1920, 1080 },
    scale: zui.draw.Scale = .one,
    run: *const fn (*Play) anyerror!void = rest,
};

pub const scenes = [_]Scene{
    .{ .name = "rest" },
    .{ .name = "rest-light", .choices = .{ .mode = .light } },
    .{ .name = "rest-green", .choices = .{ .accent = .green } },
    .{ .name = "rest-two", .choices = .{ .accent = .blue_orange, .lock = .{ .seconds = true } } },
    .{ .name = "large", .choices = .{ .lock = .{ .layout = .large } } },
    .{ .name = "small", .choices = .{ .lock = .{ .layout = .small, .wall = "ryo:03-landscape-Ridgeline.png" } }, .run = typed },
    .{ .name = "photo", .choices = .{ .lock = .{ .wall = "ryo:02-landscape-Blue hour.png" } }, .run = typed },
    .{ .name = "photo-light", .choices = .{ .mode = .light, .lock = .{ .wall = "ryo:08-landscape-Snowfall.png" } } },
    .{ .name = "horizon", .choices = .{ .lock = .{ .wall = "horizon" } } },
    .{ .name = "awake", .run = awake },
    .{ .name = "face", .run = face },
    .{ .name = "ask", .run = asked },
    .{ .name = "typed", .run = typed },
    .{ .name = "typed-light", .choices = .{ .mode = .light, .lock = .{ .seconds = true } }, .run = typed },
    .{ .name = "spark", .run = spark },
    .{ .name = "shown", .run = shown },
    .{ .name = "wrong", .run = wrong },
    .{ .name = "wrong-light", .choices = .{ .mode = .light }, .run = wrong },
    .{ .name = "locked", .choices = .{ .lock = .{ .layout = .large } }, .run = locked },
    .{ .name = "caps", .run = caps },
    .{ .name = "menu", .run = menu },
    .{ .name = "off", .run = off },
    .{ .name = "low", .size = .{ 1024, 420 }, .run = locked },
    .{ .name = "1.25x", .size = .{ 1536, 864 }, .scale = .{ .per120 = 150 }, .choices = .{ .panel = .{ .twelve = true }, .lock = .{ .seconds = true } }, .run = typed },
    .{ .name = "messages", .run = messages },
    .{ .name = "messages-light", .choices = .{ .mode = .light }, .run = messages },
    .{ .name = "messages-large", .choices = .{ .lock = .{ .layout = .large } }, .run = messages },
    .{ .name = "messages-small", .choices = .{ .lock = .{ .layout = .small, .wall = "ryo:03-landscape-Ridgeline.png" } }, .run = messages },
    .{ .name = "song", .run = playing },
    .{ .name = "song-awake", .run = playingAwake },
    .{ .name = "song-previews", .run = playingWords },
    .{ .name = "song-previews-awake", .run = playingWordsAwake },
    .{ .name = "song-large", .choices = .{ .mode = .light, .lock = .{ .layout = .large } }, .run = playingAwake },
    .{ .name = "previews", .run = previews },
    .{ .name = "previews-light", .choices = .{ .mode = .light, .lock = .{ .seconds = true } }, .run = previews },
    .{ .name = "previews-large", .choices = .{ .lock = .{ .layout = .large } }, .run = previews },
    .{ .name = "previews-photo", .choices = .{ .lock = .{ .layout = .small, .wall = "ryo:02-landscape-Blue hour.png" } }, .run = previews },
    .{ .name = "previews-low", .size = .{ 1024, 500 }, .choices = .{ .lock = .{ .seconds = true } }, .run = previews },
    .{ .name = "previews-1.25x", .size = .{ 1536, 864 }, .scale = .{ .per120 = 150 }, .run = previews },
    .{ .name = "login", .run = logins },
    .{ .name = "login-open", .run = loginOpen },
    .{ .name = "login-open-large", .choices = .{ .mode = .light, .lock = .{ .layout = .large } }, .run = loginOpen },
    .{ .name = "login-sessions", .run = loginSessions },
    .{ .name = "login-sessions-light", .choices = .{ .mode = .light }, .run = loginSessions },
    .{ .name = "login-sessions-large", .choices = .{ .lock = .{ .layout = .large } }, .run = loginSessions },
    .{ .name = "login-list", .run = loginList },
    .{ .name = "login-list-light", .choices = .{ .mode = .light }, .run = loginList },
    .{ .name = "login-list-large", .choices = .{ .lock = .{ .layout = .large } }, .run = loginList },
    .{ .name = "login-many", .choices = .{ .lock = .{ .layout = .small, .wall = "ryo:02-landscape-Blue hour.png" } }, .run = loginMany },
    .{ .name = "2x", .size = .{ 1280, 720 }, .scale = .{ .per120 = 240 }, .run = typed },
};

fn rest(p: *Play) !void {
    try p.wait(1200);
}
fn playing(p: *Play) !void {
    p.waits(false);
    p.plays(true);
    try p.wait(1200);
}
fn playingWords(p: *Play) !void {
    p.waits(true);
    p.plays(true);
    try p.wait(1200);
}
fn playingAwake(p: *Play) !void {
    try playing(p);
    try awake(p);
}
fn playingWordsAwake(p: *Play) !void {
    try playingWords(p);
    try awake(p);
}
/// What waits in the design: five messages of three apps.
fn logins(p: *Play) anyerror!void {
    p.login(3);
    try p.wait(600);
}
fn loginOpen(p: *Play) anyerror!void {
    p.login(3);
    try p.press(.enter, .{});
    try p.wait(600);
}
fn loginSessions(p: *Play) anyerror!void {
    p.login(3);
    var c = p.l.app.choices().*;
    c.me.hue = 1;
    p.l.app.store.set(c);
    try p.write("secret");
    try p.wait(600);
    try p.click("desktop");
    try p.wait(400);
    const at = p.drawn("session", 1).?;
    p.h.move(at.x + 60, at.y + at.h / 2);
    try p.wait(300);
}
fn loginList(p: *Play) anyerror!void {
    p.login(3);
    p.l.wake(p.h.now);
    p.l.list();
    try p.press(.right, .{});
    try p.wait(600);
}
fn loginMany(p: *Play) anyerror!void {
    p.login(14);
    p.l.wake(p.h.now);
    p.l.list();
    try p.wait(600);
}
fn messages(p: *Play) !void {
    p.waits(false);
    try p.wait(1200);
}
fn previews(p: *Play) !void {
    p.waits(true);
    try p.wait(1200);
}
fn awake(p: *Play) !void {
    p.l.moved(40, p.h.now);
    try p.wait(1200);
}
fn face(p: *Play) !void {
    try p.bringFace(0x3f8f6a);
    try awake(p);
}
fn asked(p: *Play) !void {
    try awake(p);
    try p.click("man");
    p.h.move(5, 5);
    try p.wait(900);
}
fn typed(p: *Play) !void {
    try p.write("secret!!");
    try p.wait(900);
}
fn spark(p: *Play) !void {
    try p.write("secret");
    p.l.key(&.{ .key = @fromBackingInt(500), .state = .pressed, .text_len = 1, .text_buf = @splat('x') }, p.h.now);
    try p.wait(140);
}
fn shown(p: *Play) !void {
    try p.write("Sommer in Lisbon");
    try p.wait(500);
    try p.click("eye");
    try p.wait(500);
}
fn wrong(p: *Play) !void {
    try p.asker("#!/bin/sh\nprintf 'wrong\\n'\nexit 1\n");
    try p.write("nope");
    try p.press(.enter, .{});
    try p.answered();
    try p.wait(500);
}
fn locked(p: *Play) !void {
    try p.asker("#!/bin/sh\nprintf 'locked\\nThe account is locked due to 3 failed logins.\\n(10 minutes left to unlock)'\nexit 1\n");
    try p.write("nope");
    try p.press(.enter, .{});
    try p.answered();
    try p.wait(500);
}
fn caps(p: *Play) !void {
    try asked(p);
    p.l.key(&.{ .key = .caps_lock, .state = .released, .mods = .{ .caps_lock = true } }, p.h.now);
    try p.wait(300);
}
fn menu(p: *Play) !void {
    try awake(p);
    try p.click("power");
    try p.wait(400);
    p.h.move(1920 - 100, 1080 - 48 - 110 + 20);
    try p.wait(300);
}
fn off(p: *Play) !void {
    try awake(p);
    p.l.power(.off);
    try p.wait(500);
}

/// `zig build lock-shots -- DIR [name…]`.
pub fn shots(gpa: std.mem.Allocator, io: std.Io, env: sys.Environ, args: []const [:0]const u8) !void {
    const dir = if (args.len > 1) args[1] else "shots";
    try std.Io.Dir.cwd().createDirPath(io, dir);
    const here = try std.Io.Dir.cwd().realPathFileAlloc(io, "../share", gpa);
    defer gpa.free(here);
    photos = here;
    var line: [500]u8 = undefined;
    const block = [_:null]?[*:0]const u8{ "HOME=/nowhere", (try std.fmt.bufPrintSentinel(&line, "XDG_DATA_DIRS={s}", .{here}, 0)).ptr };
    const p = try gpa.create(Play);
    defer gpa.destroy(p);
    for (&scenes) |*s| {
        if (args.len > 2) for (args[2..]) |a| {
            if (std.mem.eql(u8, a, s.name)) break;
        } else continue;
        try p.init(gpa, s.size, s.scale, s.choices);
        defer p.deinit();
        // The fonts of this PC, as the real one has them.
        if (fonts_mod.desktop(&p.fonts, env, &p.l.app.choices().text)) |_| {} else |_| {}
        // The apps' own pictures, as the real one has them. They come one after the other.
        var icons: ?Icons = Icons.init(gpa, env) catch null;
        defer if (icons) |*i| i.deinit();
        if (icons) |*i| p.l.app.icons = i;
        try s.run(p);
        if (icons) |*i| for (0..20) |_| {
            sys.sleepNs(20 * ms);
            if (i.take()) p.l.app.stir();
            try p.wait(16);
        };
        const png = try p.picture(gpa, .{ .block = &block });
        defer gpa.free(png);
        var to: [400]u8 = undefined;
        try std.Io.Dir.cwd().writeFile(io, .{ .sub_path = try std.fmt.bufPrint(&to, "{s}/{s}.png", .{ dir, s.name }), .data = png });
    }
}
