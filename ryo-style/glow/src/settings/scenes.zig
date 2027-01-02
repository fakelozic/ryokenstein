//! Every page without a screen: drawn into pictures to look at, and played by the tests.

const std = @import("std");
const choices = @import("choices");
const zui = @import("zui");
const prefs = @import("../prefs.zig");
const view = @import("view.zig");
const fonts_mod = @import("fonts.zig");
const pages = @import("pages.zig");
const state = @import("state.zig");
const Settings = state.Settings;
const Id = state.Id;
const Harness = zui.ui.testing.Harness;
const screens = @import("screens.zig");
const hands = @import("hands.zig");
const back = @import("back.zig");
const Rect = zui.draw.Rect;
const Icons = @import("pictures").icons.Icons;
const sys = zui.os.sys;
const dirs = zui.os.private_file.testing_dir;
const ms = std.time.ns_per_ms;

/// Where the photos are that come with RyOS. The tests do without them.
var photos: []const u8 = "/nowhere";

/// Settings with pretend hands: nothing it does leaves its own folder.
pub const Play = struct {
    h: Harness = undefined,
    s: Settings = undefined,
    fonts: zui.text.Fonts = undefined,
    dir: sys.Path = undefined,
    words: [4][400]u8 = undefined,
    block: [5:null]?[*:0]const u8 = undefined,
    seen: u64 = 0,

    /// In place: its addresses are kept.
    pub fn init(p: *Play, gpa: std.mem.Allocator, scale: f32) !void {
        p.dir = try dirs.make("settings");
        errdefer dirs.removeTree(p.dir.slice()) catch {};
        p.block = @splat(null);
        inline for (.{ "HOME={s}", "XDG_DATA_DIRS={s}/share:{s}", "XDG_RUNTIME_DIR={s}" }, 0..) |w, i| p.block[i] = (try if (i == 1) std.fmt.bufPrintSentinel(&p.words[i], w, .{ p.dir.slice(), photos }, 0) else std.fmt.bufPrintSentinel(&p.words[i], w, .{p.dir.slice()}, 0)).ptr;
        const folder = try sys.Path.join(&.{ p.dir.slice(), "share/applications" });
        try sys.makePath(folder.slice(), 0o700);
        for (installed) |q| {
            var b: [900]u8 = undefined;
            const at = try sys.Path.join(&.{ folder.slice(), q[0] });
            try zui.os.private_file.replace(at.slice(), try std.fmt.bufPrint(&b, "[Desktop Entry]\nType=Application\nName={s}\nExec=/bin/true %U\nIcon={s}\nMimeType={s}\n{s}", .{ q[1], q[2], q[3], q[4] }));
        }
        p.fonts = fonts_mod.forTests();
        try p.h.init(gpa, .{ .size = view.start_size, .scale = .{ .per120 = @intFromFloat(120 * scale) }, .fonts = &p.fonts, .format = .argb8888, .check_every_frame = false });
        errdefer p.h.deinit();
        try p.s.init(gpa, .{ .block = &p.block });
        p.s.app.soft = true;
        p.s.app.time = p.h.now;
        // The same moment each time: the lock screen's picture shows it.
        p.s.app.now = .{ .year = 2026, .month = 12, .day = 24, .weekday = 3, .hour = 14, .minute = 32, .second = 7 };
        try pretend(&p.s);
    }
    pub fn deinit(p: *Play) void {
        p.s.deinit();
        p.h.deinit();
        dirs.removeTree(p.dir.slice()) catch {};
    }

    /// An app that was made of a website, as ryo-site writes it.
    pub fn website(p: *Play, name: []const u8, at: []const u8) !void {
        var b: [700]u8 = undefined;
        var f: [200]u8 = undefined;
        const file = try sys.Path.join(&.{ p.dir.slice(), try std.fmt.bufPrint(&f, "share/applications/ryo-site-{s}.desktop", .{at}) });
        try zui.os.private_file.replace(file.slice(), try std.fmt.bufPrint(&b, "[Desktop Entry]\nType=Application\nName={s}\nExec=\"true\" \"--app=https://www.{s}/\"\nIcon=ryo-site-{s}\n", .{ name, at, at }));
        p.s.app.apps.load();
        p.s.defaults.stale();
        p.s.stir();
    }

    /// Lets time go by until nothing moves any more.
    pub fn draw(p: *Play) !void {
        for (0..5000) |_| {
            try p.frame();
            if (p.s.pictures.making != null or p.s.pictures.adding != null) {
                sys.sleepNs(ms);
                continue;
            }
            if (p.h.ui.needs or p.s.wanted != null) continue;
            if (!p.h.ui.animating) return;
            p.h.advance(16 * ms);
        }
        // Only what is being tried never rests.
        if (p.s.dialog) |*d| if (d.ask.state == .trying) return;
        return error.NotSettled;
    }
    /// What the window's own loop does, once.
    pub fn frame(p: *Play) !void {
        const s = &p.s;
        s.tick(p.h.now);
        s.step();
        if (s.pictures.news()) |got| s.added(&got);
        if (s.app.version != p.seen) p.h.ui.refresh();
        p.seen = s.app.version;
        _ = try p.h.frame(view.build, s);
    }

    /// The other window: all wallpapers.
    pub fn walls(p: *Play, size: [2]u32) !void {
        p.s.window = .walls;
        p.s.shelf = .all;
        p.s.scroll = .{};
        p.s.focus = null;
        try p.h.resize(size);
        try p.draw();
    }
    /// Some of the person's own.
    pub fn bring(p: *Play, names: []const []const u8) !void {
        const gpa = p.s.app.gpa;
        for (names, 0..) |n, i| {
            const c = [_]u8{ @intCast(90 + i * 37 % 120), @intCast(120 + i * 71 % 100), @intCast(200 - i * 53 % 150), 255 };
            const file = try zui.draw.png.encode(gpa, 2, 1, &(c ++ c));
            defer gpa.free(file);
            var b: [200]u8 = undefined;
            const at = try sys.Path.join(&.{ p.dir.slice(), try std.fmt.bufPrint(&b, "{s}.png", .{n}) });
            try zui.os.private_file.replace(at.slice(), file);
            p.s.pictures.add(&.{at});
        }
        try p.draw();
    }

    /// A picture of their own, all in one colour.
    pub fn bringFace(p: *Play, name: []const u8, c: u32) !void {
        const gpa = p.s.app.gpa;
        const file = try zui.draw.png.encode(gpa, 1, 1, &.{ @truncate(c >> 16), @truncate(c >> 8), @truncate(c), 255 });
        defer gpa.free(file);
        const at = try sys.Path.join(&.{ p.dir.slice(), name });
        try zui.os.private_file.replace(at.slice(), file);
        p.s.pictures.addFace(at);
        try p.draw();
    }

    // ── hands ────────────────────────────────────────────────────────────────────────────────

    /// Where something is that can be reached with the keys, brought into sight first.
    pub fn where(p: *Play, id: Id) !Rect {
        for (0..2) |_| for (p.s.stops.items) |q| if (q.id.eql(id)) {
            const area = p.s.scroll.area;
            if (p.s.dialog != null or p.s.viewer != null or q.id.what == .search or q.id.what == .undo or q.id.what == .add or q.id.what == .whom or q.r.x < area.x or (q.r.y >= area.y and q.r.bottom() <= area.bottom())) return q.r;
            p.s.scroll.wheel(&p.s.app, q.r.y - area.y - area.h / 2);
            try p.draw();
            break;
        };
        return error.NotThere;
    }
    pub fn click(p: *Play, id: Id) !void {
        const r = try p.where(id);
        try p.clickAt(r.x + r.w / 2, r.y + r.h / 2);
    }
    pub fn clickAt(p: *Play, x: f32, y: f32) !void {
        p.s.pointed = true;
        p.h.move(x, y);
        try p.draw();
        p.h.press(x, y);
        try p.draw();
        p.h.release(x, y);
        try p.draw();
    }
    pub fn press(p: *Play, k: zui.input.Key, mods: zui.input.Shortcut) !void {
        _ = p.keyDown(k, mods, .pressed);
        try p.draw();
    }
    /// A key as the seat tells of it, on a US keyboard.
    pub fn keyDown(p: *Play, k: zui.input.Key, mods: zui.input.Shortcut, how: zui.input.KeyState) hands.Wants {
        var e: zui.input.KeyEvent = .{ .key = k, .state = how, .mods = .{ .ctrl = mods.ctrl, .alt = mods.alt, .shift = mods.shift, .super = mods.super } };
        if (k.letter()) |c| {
            e.label = c;
            if (e.mods.types()) {
                e.text_buf[0] = if (mods.shift) std.ascii.toUpper(c) else c;
                e.text_len = 1;
            }
        } else if (k == .space and e.mods.types()) {
            e.text_buf[0] = ' ';
            e.text_len = 1;
        }
        return hands.key(&p.s, &e);
    }
    /// Letters one after the other, whatever keys they are on.
    pub fn write(p: *Play, words: []const u8) !void {
        // A letter at a time, as a keyboard gives them, however many bytes it has.
        var letters = (try std.unicode.Utf8View.init(words)).iterator();
        while (letters.nextCodepointSlice()) |c| {
            var e: zui.input.KeyEvent = .{ .key = @fromBackingInt(500), .state = .pressed, .label = if (c.len == 1) std.ascii.toLower(c[0]) else 0, .text_len = @intCast(c.len) };
            @memcpy(e.text_buf[0..c.len], c);
            _ = hands.key(&p.s, &e);
            try p.frame();
        }
        try p.draw();
    }
};

const web = "x-scheme-handler/http;x-scheme-handler/https;text/html;";
/// File, name, picture, kinds of files, more.
const installed = [_][5][]const u8{
    .{ "helium.desktop", "Helium", "helium", web, "Categories=WebBrowser;\n" },
    .{ "librewolf.desktop", "LibreWolf", "librewolf", web, "Categories=WebBrowser;\n" },
    .{ "com.discordapp.Discord.desktop", "Discord", "com.discordapp.Discord", "", "" },
    .{ "slack.desktop", "Slack", "slack", "", "" },
    .{ "org.telegram.desktop.desktop", "Telegram", "org.telegram.desktop", "", "" },
    .{ "com.obsproject.Studio.desktop", "OBS Studio", "com.obsproject.Studio", "", "" },
    .{ "tape.desktop", "Tape", "tape", "video/mp4;", "" },
    .{ "watchtower.desktop", "System Monitor", "watchtower", "", "" },
    .{ "folio.desktop", "Text Editor", "folio", "text/plain;", "" },
    .{ "buzz.desktop", "Files", "buzz", "inode/directory;", "" },
    .{ "glance.desktop", "Photos", "glance", "image/png;image/jpeg;", "" },
    .{ "ghostty.desktop", "Ghostty", "com.mitchellh.ghostty", "", "Categories=System;TerminalEmulator;\n" },
};

/// What the design shows: its PC, its sounds, its network.
pub fn pretend(s: *Settings) !void {
    const gpa = s.app.gpa;
    s.copies = 17;
    s.pc = .{ .ready = true, .name = .of("Studio PC"), .processor = .of("AMD Ryzen 5 7600"), .memory = .of("16 GB"), .graphics = .of("NVIDIA GeForce RTX 3060"), .storage = .of("214 GB free of 512 GB"), .kind = .of("64-bit · x86_64"), .version = .of("0.1.302") };
    s.zone = .of("Europe/Lisbon");
    s.heard = .{ .notify = &.{ "slack", "org.telegram.desktop", "com.discordapp.Discord" }, .tray = &.{ "slack", "org.telegram.desktop", "com.discordapp.Discord", "com.obsproject.Studio" } };
    const n = &s.app.sound.now;
    n.add(.{ .kind = .out, .key = 1, .name = .of("Headphones"), .volume = 62, .chosen = true });
    n.add(.{ .kind = .out, .key = 2, .name = .of("Speakers"), .volume = 40 });
    n.add(.{ .kind = .in, .key = 3, .name = .of("Headset"), .volume = 70, .chosen = true });
    n.add(.{ .kind = .in, .key = 4, .name = .of("Webcam"), .volume = 50 });
    n.add(.{ .kind = .app, .key = 5, .name = .of("Tape"), .id = .of("tape"), .volume = 80 });
    n.add(.{ .kind = .app, .key = 6, .name = .of("LibreWolf"), .id = .of("librewolf"), .volume = 100 });
    n.add(.{ .kind = .app, .key = 7, .name = .of("Discord"), .id = .of("com.discordapp.Discord"), .volume = 65 });
    n.add(.{ .kind = .rec, .key = 7, .name = .of("Discord"), .id = .of("com.discordapp.Discord"), .volume = 90 });
    for ([_]struct { u64, []const u8, []const []const u8, usize }{
        .{ 41, "Studio headphones", &.{ "Off", "Analog Stereo Duplex", "Analog Stereo Output", "Digital Stereo (IEC958) Output + Analog Stereo Input", "Digital Stereo Duplex (IEC958)", "Pro Audio" }, 3 },
        .{ 42, "Built-in Audio", &.{ "Off", "Analog Stereo Output", "Digital Stereo (IEC958) Output" }, 2 },
        .{ 43, "Webcam", &.{ "Off", "Mono Input" }, 1 },
    }) |c| {
        n.addCard(.{ .key = c[0], .name = .of(c[1]) });
        for (c[2], 0..) |w, k| n.addWay(.{ .card = c[0], .key = k + 1, .words = .of(w), .on = k == c[3] });
    }
    const i = &s.app.internet;
    i.net.link.way = .wired;
    i.net.link.speed = 2500;
    i.net.link.here = .of("192.168.1.42");
    i.net.link.router = .of("192.168.1.1");
    i.net.total = .{ 8_400_000_000, 1_200_000_000 };
    i.radio = false;
    i.dns = .auto;
    s.net = .{ .ready = true, .metered = false, .known = true };
    try s.families.hear("0\t\t0\tInter\n0\t\t0\tNoto Sans\n0\t\t0\tOpen Sans\n0\t\t0\tAdwaita Sans\n0\t100\t0\tJetBrains Mono\n0\t100\t0\tHack\n0\t100\t0\tNoto Sans Mono\n");
    s.bus.adapter = .of("/org/bluez/hci0");
    s.bus.on = true;
    s.bus.mode = .balanced;
    s.bus.fast = true;
    for ([_]struct { []const u8, []const u8, bool }{ .{ "/d/1", "Studio headphones", true }, .{ "/d/2", "MX Master 3", true }, .{ "/d/3", "Travel keyboard", false } }, 0..) |d, k| {
        s.bus.devices[k] = .{ .path = .of(d[0]), .name = .of(d[1]), .named = true, .paired = true, .connected = d[2] };
        s.bus.count = k + 1;
    }
    s.backs = try gpa.dupe(back.Snapshot, &.{
        .{ .number = 14, .at = 1798261320, .words = .of("Before an update"), .version = .of("0.1.302"), .next = false },
        .{ .number = 11, .at = 1798102500, .words = .of("Taken by you"), .version = .of("0.1.297"), .next = false },
        .{ .number = 9, .at = 1797585900, .words = .of("Before an update"), .version = .of("0.1.297"), .next = false },
    });
    s.privacy.cameras = true;
    for ([_]@import("uses").One{
        .{ .device = .camera, .app = .of("org.telegram.desktop"), .last = 1797930000 },
        .{ .device = .camera, .app = .of("obs"), .last = 1798033920, .direct = true, .now = true },
        .{ .device = .microphone, .app = .of("com.discordapp.Discord"), .last = 1798102500, .now = true },
        .{ .device = .microphone, .app = .of("firefox"), .last = 1798102500 },
        .{ .device = .microphone, .app = .of("obs"), .last = 1795600000 },
    }) |o| _ = s.privacy.hear(.{ .one = o });
    _ = s.privacy.hear(.done);
    s.privacy.rights.pretend(&.{.{ .device = .microphone, .app = .of("obs"), .may = false }}, &.{"obs"});
    // Nobody real: these are seen in pictures.
    s.itself = false;
    s.renames = true;
    s.accounts.begun = true;
    s.accounts.count = 3;
    s.accounts.all[0..3].* = .{
        .{ .path = .of("/u/1"), .uid = 1, .login = .of("ann"), .name = .of("Ann Lee"), .trusted = true, .known = true },
        .{ .path = .of("/u/2"), .uid = 2, .login = .of("sam"), .name = .of("Sam"), .known = true },
        .{ .path = .of("/u/3"), .uid = 3, .login = .of("mika"), .name = .of("Mika"), .known = true },
    };
    try s.screens.append(gpa, .{ .id = 1, .name = .of("DP-1") });
    const o = &s.screens.items[0];
    for ([_]screens.Mode{ .{ .width = 1920, .height = 1080, .rate = 144000 }, .{ .width = 1920, .height = 1080, .rate = 60000 }, .{ .width = 1280, .height = 720, .rate = 60000 } }) |m| try o.modes.append(gpa, m);
    o.now = o.modes.items[1];
    o.best = o.modes.items[0];
    s.can_warm = true;
    s.lamps.count = 3;
    s.lamps.all[0..3].* = .{
        .{ .screen = .of("DP-1"), .how = .can, .to = 80 },
        .{ .screen = .of("DP-2"), .how = .silent },
        .{ .screen = .of("HDMI-A-1"), .how = .none },
    };
}
/// Networks as they are heard when the radio is on.
pub fn radio(s: *Settings) void {
    const i = &s.app.internet;
    i.radio = true;
    i.count = 0;
    for ([_]struct { []const u8, u8, bool, bool }{ .{ "Studio", 4, true, false }, .{ "Garden", 3, false, false }, .{ "Cafe guests", 2, false, true } }) |q| {
        i.spots[i.count] = .{ .name = .of(q[0]), .bars = q[1], .on = q[2], .open = q[3] };
        i.count += 1;
    }
    s.stir();
}

/// What there is between the pages.
const moments = [_]struct { []const u8, *const fn (*Play) anyerror!void }{
    .{ "menus", struct {
        fn f(p: *Play) !void {
            p.s.go(.look);
            try p.draw();
            _ = try p.where(.{ .what = .windows });
        }
    }.f },
    .{ "found", struct {
        fn f(p: *Play) !void {
            _ = p.keyDown(.f, .{ .ctrl = true }, .pressed);
            try p.write("time");
        }
    }.f },
    .{ "nothing", struct {
        fn f(p: *Play) !void {
            _ = p.keyDown(.f, .{ .ctrl = true }, .pressed);
            try p.write("teleporter");
        }
    }.f },
    .{ "shining", struct {
        fn f(p: *Play) !void {
            _ = p.keyDown(.f, .{ .ctrl = true }, .pressed);
            try p.write("snap");
            p.s.hit(0);
        }
    }.f },
    .{ "open-list", struct {
        fn f(p: *Play) !void {
            p.s.go(.apps);
            try p.draw();
            try p.click(.{ .what = .web });
        }
    }.f },
    .{ "long-list", struct {
        fn f(p: *Play) !void {
            p.s.go(.time);
            try p.draw();
            try p.click(.{ .what = .zone });
        }
    }.f },
    .{ "keep", struct {
        fn f(p: *Play) !void {
            p.s.go(.screen);
            try p.draw();
            p.s.set(.{ .what = .scale }, .{ .pick = 3 });
        }
    }.f },
    .{ "new-keys", struct {
        fn f(p: *Play) !void {
            p.s.go(.shortcuts);
            try p.draw();
            try p.click(.{ .what = .keys, .n = 1 });
        }
    }.f },
    .{ "panel-over", struct {
        fn f(p: *Play) !void {
            p.s.go(.panel);
            try p.draw();
            const r = try p.where(.{ .what = .jump, .n = @backingInt(pages.Page.dock) });
            p.s.pointed = true;
            p.h.move(r.x + 60, r.y + 20);
        }
    }.f },
    .{ "set-over", struct {
        fn f(p: *Play) !void {
            p.s.set(.{ .what = .sets }, .{ .pick = 7 });
            p.s.go(.look);
            try p.draw();
            const r = try p.where(.{ .what = .accents });
            p.s.pointed = true;
            p.h.move(r.x + r.w - 10, r.y + 10);
        }
    }.f },
    .{ "no-spaces", struct {
        fn f(p: *Play) !void {
            p.s.set(.{ .what = .spaces_on }, .{ .on = false });
            p.s.go(.shortcuts);
        }
    }.f },
    .{ "sites-made", struct {
        fn f(p: *Play) !void {
            try p.website("YouTube", "youtube.com");
            try p.website("Discord", "discord.com");
            p.s.go(.sites);
            try p.draw();
            try p.click(.{ .what = .site });
            try p.write("en.wikipedia.org");
        }
    }.f },
    .{ "shorts", struct {
        fn f(p: *Play) !void {
            for ([_][2][]const u8{ .{ "addr", "12 Long Road, 8000 Town" }, .{ ";sig", "Best wishes" }, .{ "omw", "I’m on my way. It will take a while, and I’ll write again as soon as I know more about when I can be there" } }) |x| {
                p.s.shorts.from.typed(x[0]);
                p.s.shorts.to.typed(x[1]);
                p.s.set(.{ .what = .short_add }, .press);
            }
            p.s.go(.shorts);
            try p.draw();
            try p.click(.{ .what = .short });
            try p.write("brb");
        }
    }.f },
    .{ "clip-clear", struct {
        fn f(p: *Play) !void {
            p.s.go(.clip);
            try p.draw();
            try p.click(.{ .what = .clip_clear });
        }
    }.f },
    .{ "clip-off", struct {
        fn f(p: *Play) !void {
            p.s.copies = 1;
            p.s.set(.{ .what = .clip_on }, .{ .on = false });
            p.s.go(.clip);
        }
    }.f },
    .{ "keys-pressed", struct {
        fn f(p: *Play) !void {
            p.s.go(.shortcuts);
            try p.draw();
            try p.click(.{ .what = .keys, .n = 1 });
            try p.press(.j, .{ .ctrl = true, .shift = true });
        }
    }.f },
    .{ "password", struct {
        fn f(p: *Play) !void {
            radio(&p.s);
            p.s.go(.net);
            p.s.app.joined("Garden", .{ .fault = .password });
            p.s.app.internet.joined = .{ .name = .of("Garden"), .wrong = .{ .fault = .password } };
            try p.draw();
            try p.write("secret");
        }
    }.f },
    .{ "password-wrong", struct {
        fn f(p: *Play) !void {
            radio(&p.s);
            p.s.go(.net);
            p.s.app.joined("Garden", .{ .fault = .password });
            p.s.app.internet.joined = .{ .name = .of("Garden"), .wrong = .{ .fault = .password } };
            try p.draw();
            try p.write("secret");
            try p.press(.enter, .{});
            p.s.app.internet.joined = .{ .name = .of("Garden"), .wrong = .{ .fault = .password } };
            try p.draw();
        }
    }.f },
    .{ "walls", struct {
        fn f(p: *Play) !void {
            try p.walls(@import("book.zig").largest);
        }
    }.f },
    .{
        "walls-mine",
        struct {
            fn f(p: *Play) !void {
                try p.walls(@import("book.zig").largest);
                try p.bring(&.{ "Photo 1", "Photo 2", "Photo 3", "Photo 4", "Photo 5", "Photo 6", "Beach", "Photo 7" });
                const mine = p.s.wallsNow()[1].name;
                const id: Id = .{ .what = .remove, .n = @import("../kit.zig").hash(mine.slice()) };
                p.s.set(id, .press);
                // The mouse on one of them.
                p.h.move(700, 380);
            }
        }.f,
    },
    .{ "walls-keys", struct {
        fn f(p: *Play) !void {
            try p.walls(.{ 1000, 640 });
            for (0..4) |_| try p.press(.tab, .{});
            for (0..3) |_| try p.press(.down, .{});
            try p.press(.right, .{});
        }
    }.f },
    .{ "walls-lock", struct {
        fn f(p: *Play) !void {
            try p.walls(@import("book.zig").min_size);
            p.s.set(.{ .what = .whom }, .{ .pick = 1 });
        }
    }.f },
    .{ "walls-solid", struct {
        fn f(p: *Play) !void {
            try p.walls(@import("book.zig").min_size);
            p.s.shelve(.solid);
            try p.draw();
            p.s.set(.{ .what = .wall }, .{ .pick = p.s.order.items[0] });
        }
    }.f },
    .{ "walls-none", struct {
        fn f(p: *Play) !void {
            try p.walls(@import("book.zig").min_size);
            _ = p.keyDown(.f, .{ .ctrl = true }, .pressed);
            try p.write("teleporter");
        }
    }.f },
    .{ "own-picture", struct {
        fn f(p: *Play) !void {
            p.s.go(.users);
            p.s.pictures.addFace(try sys.Path.join(&.{ photos, "ryo/wallpapers/04-landscape-Fuji at dusk.png" }));
        }
    }.f },
    .{ "password-now", struct {
        fn f(p: *Play) !void {
            p.s.go(.users);
            p.s.set(.{ .what = .password }, .press);
        }
    }.f },
    .{ "password-again", struct {
        fn f(p: *Play) !void {
            p.s.go(.users);
            p.s.set(.{ .what = .password }, .press);
            p.s.change_password.step = .new;
            try p.write("mountain river");
            try p.press(.enter, .{});
            try p.write("mountain");
        }
    }.f },
    .{ "password-differs", struct {
        fn f(p: *Play) !void {
            p.s.go(.users);
            p.s.set(.{ .what = .password }, .press);
            p.s.change_password.step = .new;
            try p.write("mountain river");
            try p.press(.enter, .{});
            try p.write("mountain");
            try p.press(.enter, .{});
        }
    }.f },
    .{ "wifi-on", struct {
        fn f(p: *Play) !void {
            radio(&p.s);
            p.s.go(.net);
        }
    }.f },
    .{ "large", struct {
        fn f(p: *Play) !void {
            p.s.go(.look);
            try p.draw();
            try p.h.resize(.{ 1920, 1080 });
            p.s.set(.{ .what = .large, .n = @import("../kit.zig").hash(p.s.wallsNow()[5].slice()) }, .press);
        }
    }.f },
    .{ "fonts", struct {
        fn f(p: *Play) !void {
            p.s.go(.type);
            try p.draw();
            try p.click(.{ .what = .font });
        }
    }.f },
    .{ "panel-icons", struct {
        fn f(p: *Play) !void {
            p.s.set(.{ .what = .side }, .{ .pick = 1 });
            p.s.go(.type);
        }
    }.f },
    .{ "snack", struct {
        fn f(p: *Play) !void {
            p.s.go(.bell);
            p.s.say("Banner muted. Check Notifications on the panel.", .{});
        }
    }.f },
    .{ "displays", struct {
        fn f(p: *Play) !void {
            const o = &p.s.screens;
            try o.append(p.s.app.gpa, .{ .id = 2, .name = .of("HDMI-A-1") });
            try o.items[1].modes.append(p.s.app.gpa, .{ .width = 1440, .height = 2560, .rate = 60000 });
            try o.append(p.s.app.gpa, .{ .id = 3, .name = .of("DP-2") });
            try o.items[2].modes.append(p.s.app.gpa, .{ .width = 3440, .height = 1440, .rate = 100000 });
            p.s.go(.screen);
        }
    }.f },
    .{ "display-none", struct {
        fn f(p: *Play) !void {
            try p.s.screens.append(p.s.app.gpa, .{ .id = 2, .name = .of("HDMI-A-1") });
            try p.s.screens.items[1].modes.append(p.s.app.gpa, .{ .width = 1920, .height = 1080, .rate = 60000 });
            p.s.go(.screen);
            p.s.set(.{ .what = .monitor }, .{ .pick = 1 });
        }
    }.f },
    .{ "off", struct {
        fn f(p: *Play) !void {
            p.s.set(.{ .what = .memory }, .{ .pick = 2 });
            p.s.set(.{ .what = .date }, .{ .on = false });
            p.s.go(.panel);
        }
    }.f },
    .{ "ring", struct {
        fn f(p: *Play) !void {
            p.s.go(.look);
            try p.draw();
            for (0..7) |_| try p.press(.tab, .{});
        }
    }.f },
    .{ "ring-choice", struct {
        fn f(p: *Play) !void {
            p.s.go(.look);
            try p.draw();
            for (0..3) |_| try p.press(.tab, .{});
        }
    }.f },
    .{ "plain", struct {
        fn f(p: *Play) !void {
            for (p.s.wallsNow(), 0..) |*w, i| if (std.mem.eql(u8, w.slice(), "#336698")) p.s.set(.{ .what = .wall }, .{ .pick = i });
            p.s.go(.look);
        }
    }.f },
    .{ "typing", struct {
        fn f(p: *Play) !void {
            p.s.go(.info);
            try p.draw();
            try p.click(.{ .what = .name });
            _ = p.keyDown(.left, .{ .shift = true, .ctrl = true }, .pressed);
        }
    }.f },
    .{ "going-back", struct {
        fn f(p: *Play) !void {
            p.s.go(.back);
            try p.draw();
            p.s.asking(.go_back, "11");
        }
    }.f },
    .{ "gone-back", struct {
        fn f(p: *Play) !void {
            @constCast(&p.s.backs.?[1]).next = true;
            p.s.go(.back);
        }
    }.f },
    .{ "privacy", struct {
        fn f(p: *Play) !void {
            p.s.go(.privacy);
        }
    }.f },
    .{ "privacy-off", struct {
        fn f(p: *Play) !void {
            p.s.privacy.cameras = false;
            p.s.privacy.rights.set(.microphone, "*", false);
            p.s.go(.privacy);
        }
    }.f },
    .{ "narrow", struct {
        fn f(p: *Play) !void {
            try p.h.resize(view.min_size);
            p.s.go(.look);
        }
    }.f },
    .{ "lock-own", struct {
        fn f(p: *Play) !void {
            p.s.go(.lock);
            p.s.set(.{ .what = .lock_same }, .{ .on = false });
            p.s.set(.{ .what = .lock_layout }, .{ .pick = 1 });
        }
    }.f },
    .{ "narrow-lock", struct {
        fn f(p: *Play) !void {
            try p.h.resize(view.min_size);
            p.s.go(.lock);
        }
    }.f },
    .{ "w780", struct {
        fn f(p: *Play) !void {
            try p.h.resize(.{ 780, 814 });
            p.s.go(.look);
        }
    }.f },
    .{ "w740", struct {
        fn f(p: *Play) !void {
            try p.h.resize(.{ 740, 814 });
            p.s.go(.look);
        }
    }.f },
    .{ "narrow-search", struct {
        fn f(p: *Play) !void {
            try p.h.resize(.{ 640, 700 });
            p.s.go(.sound);
            try p.draw();
            _ = p.keyDown(.f, .{ .ctrl = true }, .pressed);
            try p.draw();
            try p.write("text");
        }
    }.f },
    .{ "narrow-panel", struct {
        fn f(p: *Play) !void {
            try p.h.resize(view.min_size);
            p.s.go(.panel);
        }
    }.f },
    .{ "narrow-mixer", struct {
        fn f(p: *Play) !void {
            try p.h.resize(view.min_size);
            p.s.go(.mixer);
        }
    }.f },
    // Nothing plays, the dock is off, and there is only a cable: what these pages say then.
    .{
        "mixer-none",
        struct {
            fn f(p: *Play) !void {
                for (p.s.app.sound.now.slice()) |*o| if (o.kind == .app or o.kind == .rec) {
                    // One more microphone: its number is one nobody has.
                    o.key += if (o.kind == .rec) 100 else 0;
                    o.kind = .in;
                    o.chosen = false;
                };
                p.s.go(.mixer);
            }
        }.f,
    },
    .{ "wifi", struct {
        fn f(p: *Play) !void {
            radio(&p.s);
            p.s.go(.net);
        }
    }.f },
    .{ "wifi-details", struct {
        fn f(p: *Play) !void {
            radio(&p.s);
            p.s.go(.wired);
        }
    }.f },
    .{ "dock-off", struct {
        fn f(p: *Play) !void {
            p.s.set(.{ .what = .dock_on }, .{ .on = false });
            p.s.go(.dock);
        }
    }.f },
    .{ "narrow-sound", struct {
        fn f(p: *Play) !void {
            try p.h.resize(view.min_size);
            p.s.go(.sound);
        }
    }.f },
    .{ "tall", struct {
        fn f(p: *Play) !void {
            try p.h.resize(.{ 1080, 1000 });
            p.s.square = true;
            p.s.maximized = true;
            p.s.go(.wins);
        }
    }.f },
};
/// As it was before one of them.
fn after(p: *Play) !void {
    const s = &p.s;
    s.answer(false);
    s.viewer = null;
    s.wanted = null;
    s.leaving = null;
    s.window = .settings;
    while (s.pictures.all()[0].kind == .own) _ = s.pictures.remove(s.pictures.all()[0].slice()["own:".len..]);
    p.h.move(-10, -10);
    s.square = false;
    s.maximized = false;
    s.snack = .{};
    while (s.screens.items.len > 1) {
        var o = s.screens.pop().?;
        o.deinit(s.app.gpa);
    }
    s.app.internet.radio = false;
    var c = s.choices().*;
    c.panel = .{};
    c.wall = .{};
    c.clip = .{};
    s.copies = 17;
    s.app.store.set(c);
    s.dress();
    try p.h.resize(view.start_size);
    s.go(.look);
}

/// The pages into a folder, as they are and as they can be: `settings-shots DIR [name…]`. With `@large` among
/// the names: in another font, with large words.
pub fn shots(gpa: std.mem.Allocator, io: std.Io, env: sys.Environ, args: []const [:0]const u8) !void {
    const dir = if (args.len > 1) args[1] else "shots";
    try std.Io.Dir.cwd().createDirPath(io, dir);
    // The apps' own pictures; the words with the faces every PC has.
    var icons: Icons = try .init(gpa, env);
    defer icons.deinit();
    const looks = [_]struct { []const u8, choices.Mode, prefs.Accent, bool }{ .{ "large", .dark, .pond, true }, .{ "dark", .dark, .pond, true }, .{ "light", .light, .pond, true }, .{ "dark-green", .dark, .green, false }, .{ "light-orange", .light, .orange, false }, .{ "dark-pink", .dark, .pink, false }, .{ "light-grey", .light, .grey, false }, .{ "dark-two", .dark, .blue_orange, true }, .{ "light-two", .light, .blue_pink, true } };
    const p = try gpa.create(Play);
    defer gpa.destroy(p);
    const here = try std.Io.Dir.cwd().realPathFileAlloc(io, "../share", gpa);
    defer gpa.free(here);
    photos = here;
    const large = for (args) |a| {
        if (std.mem.eql(u8, a, "@large")) break true;
    } else false;
    for (if (large) looks[0..1] else looks[1..]) |l| {
        try p.init(gpa, 1);
        defer p.deinit();
        p.s.app.icons = &icons;
        var c = p.s.choices().*;
        c.mode = l[1];
        c.accent = l[2];
        c.windows = if (l[3]) .glass else .solid;
        if (large) c.text = .{ .font = "Noto Sans", .size = .large };
        p.s.app.store.set(c);
        p.s.dress();
        // The fonts of this PC, as the window has them.
        var real: zui.text.Fonts = .{};
        if (fonts_mod.desktop(&real, env, &p.s.choices().text)) |_| {
            p.fonts = real;
        } else |_| {}
        const all = std.enums.values(pages.Page).len;
        for (0..all + moments.len) |i| {
            const word = if (i < all) @tagName(std.enums.values(pages.Page)[i]) else moments[i - all][0];
            var b: [200]u8 = undefined;
            const name = try std.fmt.bufPrint(&b, "{s}@{s}", .{ word, l[0] });
            if (args.len > 2 + @as(usize, @intFromBool(large))) for (args[2..]) |a| {
                if (std.mem.eql(u8, a, name) or std.mem.eql(u8, a, word)) break;
            } else continue;
            if (i < all) p.s.go(std.enums.values(pages.Page)[i]) else try moments[i - all][1](p);
            defer if (i >= all) after(p) catch {};
            try p.draw();
            while (icons.coming > 0) {
                sys.sleepNs(ms);
                if (icons.take()) p.s.stir();
                try p.draw();
            }
            const png = try p.h.png(gpa);
            defer gpa.free(png);
            var to: [400]u8 = undefined;
            try std.Io.Dir.cwd().writeFile(io, .{ .sub_path = try std.fmt.bufPrint(&to, "{s}/{s}.png", .{ dir, name }), .data = png });
        }
    }
}

test "every page can be drawn, and looks as it did" {
    if (@import("options").skip_scenes) return error.SkipZigTest;
    const t = std.testing;
    const looks = @import("../looks.zig");
    var all: looks.Looks = .init(t.allocator);
    defer all.deinit();
    const p = try t.allocator.create(Play);
    defer t.allocator.destroy(p);
    for ([_]struct { []const u8, choices.Mode, prefs.Accent, bool }{ .{ "dark", .dark, .pond, true }, .{ "light", .light, .pond, false }, .{ "green", .light, .green, false }, .{ "two", .dark, .blue_orange, false } }) |l| {
        var names: looks.Names = undefined;
        all.listen(&names);
        defer names.deinit();
        try p.init(t.allocator, 1);
        defer p.deinit();
        var c = p.s.choices().*;
        c.mode = l[1];
        c.accent = l[2];
        c.windows = if (l[3]) .glass else .solid;
        p.s.app.store.set(c);
        p.s.dress();
        const pages_ = std.enums.values(pages.Page).len;
        for (0..pages_ + moments.len) |i| {
            const word = if (i < pages_) @tagName(std.enums.values(pages.Page)[i]) else moments[i - pages_][0];
            if (i < pages_) p.s.go(std.enums.values(pages.Page)[i]) else try moments[i - pages_][1](p);
            defer if (i >= pages_) after(p) catch {};
            try p.draw();
            var b: [100]u8 = undefined;
            try all.add(try std.fmt.bufPrint(&b, "{s}@{s}", .{ word, l[0] }), "", &p.h.ui.list, p.h.ui.info.scale);
        }
    }
    try all.check("settings.txt");
}
