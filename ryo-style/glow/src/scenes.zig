//! The panel played without a screen, on made-up apps and windows. The tests play every scene, each frame
//! checked against a whole redraw; `zig build shots -- DIR` writes each as DIR/NAME.png.

const std = @import("std");
const zui = @import("zui");
const look = @import("look.zig");
const prefs = @import("prefs.zig");
const hands = @import("hands.zig");
const hold = @import("hold.zig");
const kit = @import("kit.zig");
const walls = @import("walls");
const view_mod = @import("view.zig");
const fault = @import("fault.zig");
const app_mod = @import("app.zig");
const fonts_mod = @import("fonts.zig");
const memory = @import("memory.zig");
const Icons = @import("pictures").icons.Icons;
const Known = @import("apps").App;
const Note = @import("notify.zig").Note;
const words_mod = @import("markup");
const tray_mod = @import("tray.zig");
const tray_part = @import("tray");
const clip_tests = @import("clip_tests.zig");
const pretend = @import("clipboard").pretend;
const clock = @import("clock.zig");
const dock_mod = @import("dock.zig");

const App = app_mod.App;
const Kind = view_mod.Kind;
const Harness = zui.ui.testing.Harness;
const ms = zui.motion.ms;
const sys = zui.os.sys;

pub const Scene = struct {
    name: []const u8,
    scale: zui.draw.Scale = .one,
    screen: [2]f32 = .{ 1920, 1080 },
    choices: prefs.Prefs = .{},
    /// The window program is there, and shows what is behind.
    soft: bool = false,
    run: *const fn (*Play) anyerror!void = rest,
};

const fine: zui.draw.Scale = .{ .per120 = 150 };
const double: zui.draw.Scale = .{ .per120 = 240 };

pub const scenes = [_]Scene{
    .{ .name = "rest" },
    .{ .name = "rest-light", .choices = .{ .mode = .light } },
    .{ .name = "rest-green", .choices = .{ .accent = .green } },
    .{ .name = "rest-two", .choices = .{ .accent = .blue_orange } },
    .{ .name = "bright", .choices = .{ .mode = .light }, .run = brightWall },
    .{ .name = "bright-bottom", .choices = .{ .panel = .{ .side = .bottom, .low = .clear }, .spaces = .{ .show = .numbers } }, .run = brightWall },
    .{ .name = "solid", .choices = .{ .panel = .{ .bar = .solid, .memory_when = .always, .dock = .{ .fill = .solid } }, .spaces = .{ .show = .numbers } } },
    .{ .name = "solid-light", .choices = .{ .mode = .light, .panel = .{ .bar = .solid, .memory_when = .always, .memory = .number, .dock = .{ .fill = .solid } } } },
    .{ .name = "time-left", .choices = .{ .panel = .{ .bar = .solid, .memory_when = .always }, .spaces = .{ .on = false } } },
    .{ .name = "no-dock", .choices = .{ .panel = .{ .memory_when = .always, .dock = .{ .on = false } } } },
    .{ .name = "no-dock-start", .choices = .{ .panel = .{ .bar = .solid, .dock = .{ .on = false } }, .spaces = .{ .on = false } }, .run = launcher },
    .{ .name = "full", .choices = .{ .panel = .{ .memory_when = .always } }, .run = filled },
    .{ .name = "dock-over", .choices = .{ .mode = .light }, .run = calledOver },
    .{ .name = "rest-1.25x", .scale = fine, .screen = .{ 1536, 864 } },
    .{ .name = "rest-2x", .scale = double, .screen = .{ 960, 540 } },
    .{ .name = "bottom", .choices = .{ .panel = .{ .side = .bottom } } },
    .{ .name = "bottom-clear", .choices = .{ .panel = .{ .side = .bottom, .low = .clear, .memory_when = .always } } },
    .{ .name = "bottom-crowded", .screen = .{ 1280, 720 }, .choices = .{ .panel = .{ .side = .bottom } }, .run = crowded },
    .{ .name = "dock-grown", .run = dockGrown },
    .{ .name = "dock-grown-1.25x", .scale = fine, .screen = .{ 1536, 864 }, .choices = .{ .mode = .light }, .run = dockGrown },
    .{ .name = "dock-largest", .choices = .{ .panel = .{ .dock = .{ .size = 64, .grow = 100 } } }, .run = dockGrown },
    .{ .name = "dock-smallest", .choices = .{ .panel = .{ .dock = .{ .size = 16, .grow = 0 } } }, .run = dockGrown },
    .{ .name = "dock-left", .choices = .{ .panel = .{ .dock = .{ .edge = .left, .fill = .glass } } }, .run = dockGrown },
    .{ .name = "dock-right", .choices = .{ .mode = .light, .panel = .{ .bar = .glass, .dock = .{ .edge = .right, .show = .always } } }, .run = dockLoads },
    .{ .name = "dock-left-menu", .choices = .{ .panel = .{ .dock = .{ .edge = .left } } }, .run = dockMenu },
    .{ .name = "dock-move", .run = moveMenu },
    .{ .name = "dock-move-light", .choices = .{ .mode = .light, .panel = .{ .dock = .{ .edge = .right } } }, .run = moveMenu },
    .{ .name = "bottom-move-1.25x", .scale = fine, .screen = .{ 1536, 864 }, .choices = .{ .accent = .blue_orange, .panel = .{ .side = .bottom } }, .run = moveMenu },
    .{ .name = "dock-left-start", .choices = .{ .panel = .{ .dock = .{ .edge = .left } } }, .run = launcher },
    .{ .name = "dock-loading", .run = dockLoads },
    .{ .name = "dock-loading-light", .choices = .{ .mode = .light, .panel = .{ .dock = .{ .fill = .glass } } }, .run = dockLoads },
    .{ .name = "dock-menu", .run = dockMenu },
    .{ .name = "bottom-solid", .choices = .{ .panel = .{ .side = .bottom, .low = .solid } }, .run = calendar },
    .{ .name = "graph", .choices = .{ .panel = .{ .memory = .graph, .memory_when = .always, .twelve = true, .seconds = true } } },
    .{ .name = "clock-font", .choices = .{ .panel = .{ .clock = .text } } },
    .{ .name = "bare", .choices = .{ .panel = .{ .memory_when = .never, .date = false }, .spaces = .{ .on = false } } },
    .{ .name = "crowded", .screen = .{ 1280, 720 }, .run = crowded },
    .{ .name = "start", .run = launcher },
    .{ .name = "start-pins", .run = pinnedFolders },
    .{ .name = "start-pins-light", .choices = .{ .mode = .light }, .run = pinnedFolders },
    .{ .name = "start-light", .choices = .{ .mode = .light }, .run = launcher },
    .{ .name = "start-1.25x", .scale = fine, .screen = .{ 1536, 864 }, .run = launcher },
    .{ .name = "start-all", .run = everyApp },
    .{ .name = "start-all-light", .choices = .{ .mode = .light }, .run = everyApp },
    .{ .name = "start-all-bottom", .choices = .{ .panel = .{ .side = .bottom }, .launcher = .list }, .run = everyApp },
    .{ .name = "start-list", .choices = .{ .launcher = .list }, .run = launcher },
    .{ .name = "start-found", .run = found },
    .{ .name = "start-deeds", .run = deedsFound },
    .{ .name = "start-deeds-list", .choices = .{ .launcher = .list, .mode = .light }, .run = deedsFound },
    .{ .name = "start-nothing", .run = nothing },
    .{ .name = "didnt", .run = didNot },
    .{ .name = "wifi-failed", .run = wifiFailed },
    .{ .name = "power", .run = power },
    .{ .name = "power-light", .choices = .{ .mode = .light }, .run = power },
    .{ .name = "start-power-bottom", .choices = .{ .panel = .{ .side = .bottom } }, .run = powerAtFoot },
    .{ .name = "start-me", .run = aboutMe },
    .{ .name = "start-me-bottom", .choices = .{ .panel = .{ .side = .bottom }, .mode = .light, .me = .{ .hue = 3 } }, .run = aboutMe },
    .{ .name = "start-menu", .run = menu },
    .{ .name = "folders", .choices = with_folders, .run = launcher },
    .{ .name = "folders-light", .choices = light(with_folders), .run = launcher },
    .{ .name = "folder-open-light", .choices = light(with_folders), .run = openFolder },
    .{ .name = "folder-open", .choices = with_folders, .run = openFolder },
    .{ .name = "folder-growing", .choices = with_folders, .run = growing },
    .{ .name = "folder-name", .choices = with_folders, .run = nameFolder },
    .{ .name = "folder-aim", .choices = with_folders, .run = aimed },
    .{ .name = "folder-aim-folder", .choices = with_folders, .run = aimedFolder },
    .{ .name = "folder-list", .choices = listed(with_folders), .run = launcher },
    .{ .name = "folder-list-open", .choices = listed(with_folders), .run = openFolder },
    .{ .name = "start-empty", .choices = .{ .favourites = &.{} }, .run = launcher },
    .{ .name = "start-down", .run = down },
    .{ .name = "drag", .run = drag },
    .{ .name = "ask", .run = ask },
    .{ .name = "ask-light", .choices = .{ .mode = .light }, .run = ask },
    .{ .name = "ask-wrong", .run = wrong },
    .{ .name = "ask-wait", .choices = .{ .mode = .light }, .run = tooMany },
    .{ .name = "root", .run = root },
    .{ .name = "root-light", .choices = .{ .mode = .light }, .run = rootWrong },
    .{ .name = "root-app", .run = rootApp },
    .{ .name = "root-wrong", .run = rootWrong },
    .{ .name = "root-none", .choices = .{ .mode = .light }, .run = rootNone },
    .{ .name = "root-long", .run = rootLong },
    .{ .name = "ask-broken", .run = askBroken },
    .{ .name = "ask-locked", .run = askLocked },
    .{ .name = "net-silent", .run = netSilent },
    .{ .name = "ask-off", .run = askOff },
    .{ .name = "ask-stuck", .run = askStuck },
    .{ .name = "ask-stuck-light", .choices = .{ .mode = .light, .accent = .green }, .run = askStuck },
    .{ .name = "ask-off-light", .choices = .{ .mode = .light, .accent = .green }, .run = askOff },
    .{ .name = "ask-busy", .run = askBusy },
    .{ .name = "ask-keys", .run = askKeys },
    .{ .name = "ask-none", .choices = .{ .mode = .light }, .run = askNone },
    .{ .name = "share", .run = shareAsk },
    .{ .name = "share-light", .choices = .{ .mode = .light }, .run = shareLong },
    .{ .name = "share-screen", .run = shareScreen },
    .{ .name = "share-nobody", .choices = .{ .mode = .light }, .run = shareNobody },
    .{ .name = "sharing", .run = sharing },
    .{ .name = "sharing-light", .choices = .{ .mode = .light, .panel = .{ .side = .bottom } }, .run = sharing },
    .{ .name = "end", .run = ends },
    .{ .name = "end-failed", .choices = .{ .panel = .{ .side = .bottom } }, .run = endFailed },
    .{ .name = "memory", .choices = .{ .panel = .{ .memory_when = .always } }, .run = memorySeen },
    .{ .name = "memory-light", .choices = .{ .mode = .light, .panel = .{ .memory_when = .always } }, .run = memorySeen },
    .{ .name = "memory-green", .choices = .{ .accent = .green, .panel = .{ .memory_when = .always } }, .run = memorySeen },
    .{ .name = "calendar", .run = calendar },
    .{ .name = "calendar-light", .choices = .{ .mode = .light }, .run = calendarFull },
    .{ .name = "calendar-full", .choices = .{ .panel = .{ .twelve = true } }, .run = calendarFull },
    .{ .name = "calendar-months", .run = calendarMonths },
    .{ .name = "due", .run = due },
    .{ .name = "due-light", .choices = .{ .mode = .light, .panel = .{ .twelve = true } }, .run = dueLater },
    .{ .name = "due-many", .screen = .{ 1280, 720 }, .run = dueMany },
    .{ .name = "due-typing", .run = dueTyping },
    .{ .name = "due-bottom", .choices = .{ .panel = .{ .side = .bottom } }, .run = dueAdded },
    .{ .name = "due-next", .run = dueNext },
    .{ .name = "panel-menu", .run = panelMenu },
    .{ .name = "sound", .run = soundSeen },
    .{ .name = "glass", .soft = true, .run = soundSeen },
    .{ .name = "glass-light", .choices = .{ .mode = .light }, .soft = true, .run = soundSeen },
    .{ .name = "glass-dock-menu", .soft = true, .run = dockMenu },
    .{ .name = "sound-light", .choices = .{ .mode = .light, .loud = true }, .run = soundSeen },
    .{ .name = "sound-pins", .choices = .{ .sounds = .{ .pins = &.{ "speakers", "webcam" } } }, .run = soundSeen },
    .{ .name = "sound-pins-light", .choices = .{ .mode = .light, .sounds = .{ .pins = &.{ "speakers", "monitor", "webcam" } } }, .run = soundSeen },
    .{ .name = "sound-small", .screen = .{ 1280, 420 }, .run = soundSmall },
    .{ .name = "sound-off", .run = soundOff },
    .{ .name = "sound-apps", .run = soundApps },
    .{ .name = "sound-apps-light", .choices = .{ .mode = .light }, .run = soundApps },
    .{ .name = "sound-apps-none", .run = soundSilent },
    .{ .name = "quick", .run = quick },
    .{ .name = "quick-light", .run = quickLight },
    .{ .name = "quick-light-none", .choices = .{ .mode = .light }, .run = quickNoLight },
    .{ .name = "energy", .run = energySeen },
    .{ .name = "energy-light", .choices = .{ .mode = .light, .accent = .green }, .run = energyAwake },
    .{ .name = "energy-none", .run = energyNone },
    .{ .name = "timer", .run = timerSeen },
    .{ .name = "timer-light", .choices = .{ .mode = .light, .accent = .green, .panel = .{ .twelve = true, .clock = .text } }, .run = timerPaused },
    .{ .name = "timer-bottom", .choices = .{ .panel = .{ .side = .bottom } }, .run = timerLong },
    .{ .name = "timer-last", .choices = .{ .mode = .light }, .run = timerLast },
    .{ .name = "net", .run = netSeen },
    .{ .name = "net-light", .choices = .{ .mode = .light, .accent = .green }, .run = netSeen },
    .{ .name = "net-off", .run = netOff },
    .{ .name = "net-ask", .run = netAsk },
    .{ .name = "message", .run = message },
    .{ .name = "messages", .run = messagesSeen },
    .{ .name = "memory-low", .run = memoryLow },
    .{ .name = "memory-low-light", .choices = .{ .mode = .light }, .run = memoryLow },
    .{ .name = "memory-put-away", .run = memoryPutAway },
    .{ .name = "messages-light", .choices = .{ .mode = .light }, .run = messagesSeen },
    .{ .name = "messages-green", .choices = .{ .accent = .green }, .run = messagesSeen },
    .{ .name = "messages-open", .run = messagesOpen },
    .{ .name = "messages-bottom", .choices = .{ .panel = .{ .side = .bottom } }, .run = messagesOpen },
    .{ .name = "messages-top-right", .choices = .{ .notify = .{ .place = .top_right } }, .run = messagesOpen },
    .{ .name = "messages-2x", .scale = double, .screen = .{ 1200, 700 }, .run = messagesSeen },
    .{ .name = "messages-1.25x", .scale = fine, .screen = .{ 1536, 864 }, .run = messagesOpen },
    .{ .name = "messages-low", .screen = .{ 1280, 420 }, .run = messagesOpen },
    .{ .name = "messages-beside", .run = messagesBeside },
    .{ .name = "plugged", .run = plugged },
    .{ .name = "plugged-light", .choices = .{ .mode = .light }, .run = plugged },
    .{ .name = "messages-secret", .choices = .{ .notify = .{ .words = false } }, .run = messagesSeen },
    .{ .name = "message-rich", .run = messageRich },
    .{ .name = "message-answer", .run = messageAnswer },
    .{ .name = "bell", .run = bell },
    .{ .name = "bell-light", .choices = .{ .mode = .light }, .run = bell },
    .{ .name = "bell-green", .choices = .{ .accent = .green }, .run = bell },
    .{ .name = "bell-open", .run = bellOpen },
    .{ .name = "bell-flat", .choices = .{ .notify = .{ .group = false, .quiet = true }, .panel = .{ .twelve = true } }, .run = bell },
    .{ .name = "bell-dock-right", .choices = .{ .panel = .{ .dock = .{ .edge = .right, .show = .always } } }, .run = bell },
    .{ .name = "bell-bottom", .choices = .{ .panel = .{ .side = .bottom } }, .run = bellOpen },
    .{ .name = "bell-full", .screen = .{ 1280, 720 }, .run = bellFull },
    .{ .name = "bell-none", .run = bellNone },
    .{ .name = "more", .run = moreSeen },
    .{ .name = "more-light", .choices = .{ .mode = .light }, .run = moreSeen },
    .{ .name = "more-menu", .run = moreMenu },
    .{ .name = "tray-menu", .run = trayMenu },
    .{ .name = "tray-under", .run = trayUnder },
    .{ .name = "clip", .run = clip },
    .{ .name = "clip-light", .choices = .{ .mode = .light }, .run = clip },
    .{ .name = "clip-green", .choices = .{ .accent = .green }, .run = clip },
    .{ .name = "clip-keys", .run = clipKeys },
    .{ .name = "clip-mouse", .run = clipMouse },
    .{ .name = "clip-mouse-light", .choices = .{ .mode = .light, .accent = .pink }, .run = clipMouse },
    .{ .name = "clip-end", .run = clipEnd },
    .{ .name = "clip-found", .run = clipFound },
    .{ .name = "clip-nothing", .run = clipNothing },
    .{ .name = "clip-none", .run = clipNone },
    .{ .name = "clip-off", .choices = .{ .clip = .{ .on = false } }, .run = clip },
    .{ .name = "clip-kinds", .run = clipKinds },
    .{ .name = "clip-bottom", .choices = .{ .panel = .{ .side = .bottom } }, .run = clip },
    .{ .name = "clip-1.25x", .scale = fine, .screen = .{ 1536, 864 }, .run = clip },
    .{ .name = "clip-2x", .scale = double, .screen = .{ 1200, 700 }, .run = clip },
    .{ .name = "clip-low", .screen = .{ 1280, 420 }, .run = clip },
};

/// The wallpaper is bright along all edges.
fn brightWall(p: *Play) !void {
    p.app.desk.bright = @bitCast(@as(u8, 255));
    p.app.stir();
    try p.wait(400);
}
/// A window fills the screen.
fn filled(p: *Play) !void {
    const w = p.app.desk.active() orelse return error.NoWindow;
    try p.app.desk.take(w.number, w.desk, .{ .active = true, .maximized = true }, w.app, w.title);
    p.app.stir();
    try p.wait(400);
}
/// The dock was called while a window lies on its place.
fn calledOver(p: *Play) !void {
    p.covered = true;
    try p.move(960, p.app.screen[1] - 1);
    try p.wait(600);
}

fn kindOf(id: []const u8) @import("folders.zig").Kind {
    for ([_][]const u8{ "tape", "lull", "vlc" }) |i| if (std.mem.eql(u8, i, id)) return .media;
    for ([_][]const u8{ "tally", "noon", "watchtower" }) |i| if (std.mem.eql(u8, i, id)) return .tools;
    return .other;
}
fn known(id: []const u8, name: []const u8, icon: []const u8) Known {
    return .{ .id = id, .name = name, .also = if (std.mem.eql(u8, id, "folio")) "folio Text Editor;stone;" else "", .icon = icon, .file = "/usr/share/applications/x.desktop", .exec = "true", .in = "", .class = "", .terminal = false, .flatpak = std.mem.eql(u8, id, "flat"), .kind = kindOf(id) };
}
/// One that never has more than one window.
fn only(id: []const u8, name: []const u8, icon: []const u8) Known {
    var a = known(id, name, icon);
    a.single = true;
    return a;
}
/// One with more to do in the menu of its icon.
fn offering(id: []const u8, name: []const u8, icon: []const u8) Known {
    var a = known(id, name, icon);
    a.offers = &.{ .{ .words = "New private window", .exec = "firefox --private-window", .about = .private }, .{ .words = "Settings", .exec = "firefox about:preferences", .about = .settings } };
    return a;
}
pub const installed = [_]Known{
    known("org.kde.ark", "Ark", "ark"),
    known("tally", "Calculator", "tally"),
    known("noon", "Clock", "noon"),
    known("org.kde.kate", "Editor with a long name", "kate"),
    known("buzz", "Files", "buzz"),
    offering("firefox", "Firefox", "firefox"),
    known("flat", "Flat Pack", "no-such-icon"),
    known("lull", "Focus Sounds", "lull"),
    known("ghost-kitty", "Ghost Kitty", "ghost-kitty"),
    known("gimp", "GIMP", "gimp"),
    known("glance", "Image Viewer", "glance"),
    known("org.kde.konsole", "Konsole", "utilities-terminal"),
    known("com.obsproject.Studio", "OBS Studio", "com.obsproject.Studio"),
    known("org.kde.okular", "Okular", "okular"),
    known("scout", "Search", "scout"),
    known("steam", "Steam", "steam"),
    known("watchtower", "System Monitor", "watchtower"),
    known("systemsettings", "System Settings", "systemsettings"),
    known("folio", "Text Editor", "folio"),
    known("vlc", "VLC media player", "vlc"),
    only("tape", "Watch Later", "tape"),
    known("a1", "Weather", "weather-clear"),
    known("a2", "Work notes", "knotes"),
    known("a3", "Xournal", "xournalpp"),
    known("a4", "Yakuake", "yakuake"),
    known("a5", "Zoom", "Zoom"),
    // Not shown in the menu, but known.
    known("hidden", "Hidden", "x"),
    known("slack", "Slack", "slack"),
    known("org.telegram.desktop", "Telegram", "org.telegram.desktop"),
    known("com.discordapp.Discord", "Discord", "com.discordapp.Discord"),
    known("org.kde.kdeconnect.app", "KDE Connect", "kdeconnect"),
};
/// So many of them are in the launcher.
const in_menu = 26;

/// The surfaces as the program has them, each in a harness, and one mouse over all.
pub const Play = struct {
    gpa: std.mem.Allocator,
    app: *App,
    fonts: *const zui.text.Fonts,
    scale: zui.draw.Scale,
    now: u64 = 193 * 60 * std.time.ns_per_s,
    sheets: std.enums.EnumArray(Kind, ?*One) = .initFill(null),
    /// A window lies on the dock.
    covered: bool = false,
    /// Which one has the mouse button.
    grabbed: ?*One = null,
    /// The power modes, without a service behind them.
    power: @import("settings/bus.zig").Bus = undefined,
    /// The part that keeps what was copied, once a scene has to do with it.
    clips: ?*clip_tests.Stage = null,

    const One = struct { h: Harness, app: *App, kind: Kind, what: u8, place: view_mod.Place, version: u64 = 0, moved: u64 = 0 };

    fn deinit(p: *Play) void {
        for (std.enums.values(Kind)) |k| p.drop(k);
        const s = p.clips orelse return;
        p.app.clip.line = null;
        s.deinit();
        p.gpa.destroy(s);
    }
    pub fn copies(p: *Play) !*clip_tests.Stage {
        if (p.clips) |s| return s;
        const s = try p.gpa.create(clip_tests.Stage);
        errdefer p.gpa.destroy(s);
        try s.init(p.gpa, p.app);
        p.clips = s;
        return s;
    }
    fn drop(p: *Play, k: Kind) void {
        const s = p.sheets.get(k) orelse return;
        if (p.grabbed == s) p.grabbed = null;
        s.h.deinit();
        p.gpa.destroy(s);
        p.sheets.set(k, null);
        hold.gone(p.app, k);
    }

    fn arrange(p: *Play) !void {
        for (std.enums.values(Kind)) |k| {
            var w = view_mod.wanted(p.app, p.fonts, k);
            if (p.sheets.get(k)) |s| if (w == null or w.?.what != s.what) p.drop(k);
            const q = &(w orelse continue);
            if (k == .dock and !p.app.dockLow()) {
                const turn = p.app.dock.turn(p.app);
                q.place.size[1] = @intFromFloat(p.app.screen[1] - turn.begins);
                q.place.at = .{ if (turn.edge == .left) 0 else @intFromFloat(p.app.screen[0] - turn.whole), @intFromFloat(turn.begins) };
            } else if (k == .bar or k == .dock) {
                q.place.size[0] = @intFromFloat(p.app.screen[0]);
                if (k == .dock or p.app.low()) q.place.at[1] = @as(i32, @intFromFloat(p.app.screen[1])) - @as(i32, @intCast(q.place.size[1]));
            }
            if (p.sheets.get(k)) |s| {
                s.place = q.place;
                try s.h.resize(q.place.size);
                continue;
            }
            const s = try p.gpa.create(One);
            errdefer p.gpa.destroy(s);
            s.* = .{ .h = undefined, .app = p.app, .kind = k, .what = q.what, .place = q.place };
            // As sheet.zig does it.
            try s.h.init(p.gpa, .{ .size = q.place.size, .scale = p.scale, .fonts = p.fonts, .format = .argb8888 });
            p.sheets.set(k, s);
        }
    }
    fn draw(ui: *zui.Ui, s: *One) void {
        view_mod.view(ui, s.app, s.kind);
    }
    /// Everything that is different is drawn, until nothing is.
    pub fn frame(p: *Play) !void {
        p.app.time = p.now;
        p.app.notes.bury();
        p.app.tray.bury();
        p.app.clip.bury();
        p.app.pictures.bury();
        if (p.app.pictures.went) {
            p.app.pictures.went = false;
            p.app.stir();
        }
        p.app.memory.card.step(p.app, false);
        _ = p.app.notes.step(p.app);
        _ = p.app.dock.step(p.app);
        _ = @import("hold.zig").step(p.app);
        _ = @import("menu.zig").step(p.app);
        _ = p.app.asking();
        _ = p.app.tray.due(p.app);
        // What the part answers is drawn, and that may be what makes us ask for the next thing.
        for (0..if (p.clips == null) 12 else 60) |_| {
            if (p.clips) |s| try s.still(p.app);
            try p.arrange();
            var any = false;
            for (std.enums.values(Kind)) |k| if (p.sheets.get(k)) |s| {
                s.h.now = p.now;
                s.h.ui.setMotion(p.app.choices().motion > 0);
                if (s.version != p.app.version or k == .dock and s.moved != p.app.dock.version) s.h.ui.refresh();
                if (!s.h.ui.needsFrameAt(p.now)) continue;
                any = true;
                s.version = p.app.version;
                s.moved = p.app.dock.version;
                _ = s.h.frame(draw, s) catch |e| {
                    std.debug.print("{t}: {t}", .{ k, e });
                    if (e == error.DuplicateId) std.debug.print(", \"{s}\"; in the hand: {s}, {t}, {x}", .{ s.h.ui.duplicate(), if (p.app.held) |*h| h.id.slice() else "nothing", p.app.bar.grab.state, p.app.bar.grab.id });
                    std.debug.print("\n", .{});
                    if (e == error.DuplicateId) for (p.app.bar.cells.items) |c| std.debug.print("  {s} {x}{s}\n", .{ c.id, kit.hash(c.id), if (c.going) ", going" else "" });
                    return e;
                };
            };
            if (!any) return;
        }
        for (std.enums.values(Kind)) |k| if (p.sheets.get(k)) |s| if (s.h.ui.needs) return error.NeverStill;
    }
    pub fn wait(p: *Play, milliseconds: u64) !void {
        const end = p.now + ms(milliseconds);
        while (p.now < end) {
            p.now = @min(end, p.now + ms(16));
            try p.frame();
        }
    }

    /// The surface at a place of the screen, the uppermost, and where in it that is.
    fn at(p: *Play, x: f32, y: f32) ?*One {
        for ([_]Kind{ .ask, .side, .menu, .pop, .deck_a, .deck_b, .deck_c, .dock, .bar }) |k| if (p.sheets.get(k)) |s| {
            const m: f32 = if (k == .bar) 0 else look.margin;
            if (view_mod.seen(p.app, k)) |part| {
                const q = in(s, x, y);
                if (part[0].contains(q[0], q[1])) return s;
                continue;
            }
            const r: zui.draw.Rect = .{ .x = @as(f32, @floatFromInt(s.place.at[0])) + m, .y = @as(f32, @floatFromInt(s.place.at[1])) + m, .w = @as(f32, @floatFromInt(s.place.size[0])) - 2 * m, .h = @as(f32, @floatFromInt(s.place.size[1])) - 2 * m };
            if (r.contains(x, y)) return s;
        };
        return null;
    }
    fn in(s: *One, x: f32, y: f32) [2]f32 {
        return .{ x - @as(f32, @floatFromInt(s.place.at[0])), y - @as(f32, @floatFromInt(s.place.at[1])) };
    }

    // The mouse, at places on the screen.
    pub fn move(p: *Play, x: f32, y: f32) !void {
        const s = p.grabbed orelse p.at(x, y);
        for (std.enums.values(Kind)) |k| if (p.sheets.get(k)) |o| if (o != s) {
            _ = o.h.send(.pointer_leave);
        };
        // What the window program says of it.
        if (p.app.desk.dock.width > 0 and p.grabbed == null) {
            const near = dock_mod.fromEdge(p.app, .{ x, y })[1] <= if (p.app.desk.near()) @as(f32, @floatFromInt(p.app.desk.dock.reach)) else 4;
            p.app.desk.dock_is = .{ .covered = p.covered, .near = near };
        }
        const on = if (s) |o| in(o, x, y) else .{ 0, 0 };
        hands.point(p.app, if (s) |o| o.kind else null, on[0], on[1]);
        if (s) |o| {
            const q = in(o, x, y);
            o.h.now = p.now;
            o.h.move(q[0], q[1]);
        }
        try p.frame();
    }
    pub fn press(p: *Play, x: f32, y: f32) !void {
        try p.move(x, y);
        const s = p.at(x, y) orelse {
            // On something that isn't the panel's: the window program says so.
            p.app.close();
            return p.frame();
        };
        if (hands.primary(p.app, s.kind)) return p.frame();
        // It is said of the panel too, when something hangs at it.
        p.grabbed = s;
        const q = in(s, x, y);
        s.h.press(q[0], q[1]);
        try p.frame();
    }
    pub fn release(p: *Play, x: f32, y: f32) !void {
        if (p.grabbed) |s| {
            const q = in(s, x, y);
            s.h.release(q[0], q[1]);
        }
        p.grabbed = null;
        try p.frame();
    }
    pub fn secondary(p: *Play, x: f32, y: f32) !void {
        const s = p.at(x, y) orelse return;
        const q = in(s, x, y);
        hands.secondary(p.app, s.kind, q[0], q[1]);
        try p.frame();
    }
    pub fn wheel(p: *Play, x: f32, y: f32, notches: i32) !void {
        const s = p.at(x, y) orelse return;
        hands.wheel(p.app, s.kind, in(s, x, y)[0], notches * 120, 0);
        try p.frame();
    }

    /// The middle of something that can be pressed, on the screen.
    pub fn where(p: *Play, k: Kind, name: []const u8) ![2]f32 {
        const s = p.sheets.get(k) orelse return error.NotOpen;
        const c = (s.h.handle(name) catch |e| {
            std.debug.print("nothing called \"{s}\"\n", .{name});
            return e;
        }).center();
        return .{ c[0] + @as(f32, @floatFromInt(s.place.at[0])), c[1] + @as(f32, @floatFromInt(s.place.at[1])) };
    }
    pub fn whereN(p: *Play, k: Kind, name: []const u8, n: u64) ![2]f32 {
        var b: [64]u8 = undefined;
        return p.where(k, try std.fmt.bufPrint(&b, "{s}{x}", .{ name, n }));
    }
    pub fn onBar(p: *Play, id: []const u8) ![2]f32 {
        return p.whereN(p.home(), "app", kit.hash(id));
    }
    /// Where the apps are.
    fn home(p: *Play) Kind {
        return if (p.app.docked()) .dock else .bar;
    }
    pub fn ring(p: *Play) ![2]f32 {
        return p.where(if (p.app.docks()) .dock else .bar, "start");
    }
    pub fn inList(p: *Play, from: app_mod.Held.From, id: []const u8) ![2]f32 {
        return p.whereN(.pop, "it", kit.hash(id) +% @backingInt(from));
    }
    pub fn click(p: *Play, c: [2]f32) !void {
        try p.press(c[0], c[1]);
        try p.release(c[0], c[1]);
    }
    pub fn key(p: *Play, k: zui.input.Key) !void {
        _ = hands.key(p.app, &.{ .key = k, .state = .pressed });
        try p.frame();
    }
    pub fn type_(p: *Play, words: []const u8) !void {
        for (words) |c| {
            var k: zui.input.KeyEvent = .{ .key = .a, .state = .pressed };
            k.text_buf[0] = c;
            k.text_len = 1;
            _ = hands.key(p.app, &k);
        }
        try p.frame();
    }
    /// From one place to another, and held there.
    pub fn carry(p: *Play, from: [2]f32, to: [2]f32) !void {
        try p.press(from[0], from[1]);
        for (1..9) |i| {
            const f = @as(f32, @floatFromInt(i)) / 8;
            p.now += ms(16);
            try p.move(from[0] + (to[0] - from[0]) * f, from[1] + (to[1] - from[1]) * f);
        }
    }
};

// ── messages ─────────────────────────────────────────────────────────────────────────────────

pub const Said = struct {
    app: []const u8 = "slack",
    title: []const u8,
    body: []const u8 = "",
    minutes: i64 = 0,
    reply: bool = true,
    actions: []const []const u8 = &.{},
    urgency: @import("notify.zig").Urgency = .normal,
    icon: []const u8 = "",
    face: bool = false,
    default: bool = false,
    expire: i32 = -1,
    transient: bool = false,
    id: u32 = 0,
};
/// A message comes, as if the bus had brought it. Gives back its number.
pub fn say(p: *Play, s: Said) !u32 {
    const app = p.app;
    const n = try Note.make(p.gpa);
    const a = n.arena.allocator();
    const it = app.apps.find(s.app);
    n.* = .{
        .arena = n.arena,
        .id = if (s.id != 0) s.id else app.notes.newId(),
        .app = "",
        .title = .{},
        .at = app.wall - s.minutes * 60,
        .urgency = s.urgency,
        .foreign = it == null,
        .expire = s.expire,
        .transient = s.transient,
    };
    n.app = try a.dupe(u8, s.app);
    n.name = if (it) |q| q.name else n.app;
    n.icon = if (it) |q| q.icon else try a.dupe(u8, s.icon);
    n.title = try words_mod.bold(a, try words_mod.plain(a, s.title, 300));
    n.body = try words_mod.read(a, s.body, 2000);
    if (s.reply) n.reply = .{};
    n.tells = s.default;
    const list = try a.alloc(@import("notify.zig").Action, s.actions.len);
    for (list, s.actions) |*o, w| o.* = .{ .key = w, .label = w };
    n.actions = list;
    if (s.face) {
        const px = app.pixels(36);
        const pixels = try a.alloc(u32, px * px);
        for (pixels, 0..) |*q, i| q.* = 0xff000000 | @as(u32, @intCast(i % px * 255 / px)) << 16 | @as(u32, @intCast(i / px * 255 / px));
        n.picture = .{ .pixels = pixels, .width = px, .height = px, .id = @import("pictures").named.newId() };
    }
    const id = n.id;
    app.notes.take(app, n);
    try p.frame();
    return id;
}
fn message(p: *Play) !void {
    _ = try say(p, .{ .title = "Maya in #design", .body = "The new icons are in the folder. Can you have a look before four?" });
    try p.wait(400);
}
/// Two of one app: gives back the number of the one that is seen.
fn messages(p: *Play) !u32 {
    try message(p);
    _ = try say(p, .{ .title = "Sam", .body = "Build is green again." });
    try p.wait(100);
    const seen = try say(p, .{ .title = "#general", .body = "Lunch at one, the usual place." });
    try p.wait(100);
    _ = try say(p, .{ .app = "org.telegram.desktop", .title = "Aunt Rosa", .body = "Are you coming on Friday? I need to know how much to cook." });
    try p.wait(400);
    return seen;
}
/// Where a message is, wherever it shows.
fn cardOf(p: *Play, id: u32) ![2]f32 {
    const i = p.app.notes.deckOf(id) orelse return error.NotShown;
    return p.whereN(([_]Kind{ .deck_a, .deck_b, .deck_c })[i], "card", id);
}
fn messagesSeen(p: *Play) !void {
    _ = try messages(p);
}
fn messagesOpen(p: *Play) !void {
    const c = try cardOf(p, try messages(p));
    try p.move(c[0], c[1] - 20);
    try p.wait(400);
}
fn messagesBeside(p: *Play) !void {
    try p.click(try p.where(.bar, "clock"));
    try p.wait(200);
    _ = try messages(p);
}
/// A stick, and a phone.
fn plugged(p: *Play) !void {
    p.app.store.now.notify.group = false;
    try p.app.plugged.tell(p.app, &.{ .at = .of("1-4"), .name = .of("SanDisk Ultra"), .what = .drive }, true);
    try p.wait(100);
    try p.app.plugged.tell(p.app, &.{ .at = .of("1-5"), .name = .of("Pixel 8"), .what = .phone }, true);
    try p.wait(400);
}
fn messageRich(p: *Play) !void {
    _ = try say(p, .{ .app = "tape", .title = "Saved", .body = "A film with a <b>long name</b> is in <i>Videos</i>.\nSee <a href=\"https://ziglang.org/download/\">where it is from</a> &amp; <u>more</u>.", .reply = false, .actions = &.{ "Open", "Show in folder" }, .face = true, .urgency = .critical });
    _ = try say(p, .{ .app = "some script", .title = "A title that is so long that it needs a second line, and more than even that one has room for in the end", .body = "One\nTwo\nThree\nFour\nFive\nSix lines, and then even more of them", .reply = false });
    _ = try say(p, .{ .app = "org.kde.kdeconnect.app", .title = "Phone", .reply = false });
    try p.wait(400);
}
fn messageAnswer(p: *Play) !void {
    try message(p);
    const c = try p.where(.deck_a, "field");
    try p.click(c);
    try p.type_("On my way");
}
fn older(p: *Play) !void {
    const list = [_]Said{
        .{ .title = "Maya in #design", .body = "Thanks, looks great!", .minutes = 28 * 60 },
        .{ .app = "org.telegram.desktop", .title = "Aunt Rosa", .body = "Call me when you have time.", .minutes = 26 * 60 },
        .{ .app = "com.discordapp.Discord", .title = "Kei in #zig", .body = "Has anyone tried the new build?", .minutes = 5 * 60 },
        .{ .title = "#general", .body = "The door code changes tomorrow.", .minutes = 3 * 60 },
        .{ .title = "Sam", .body = "Can you review my change today?", .minutes = 90 },
        .{ .app = "org.telegram.desktop", .title = "Ben", .body = "Got the tickets.", .minutes = 25 },
        .{ .title = "Maya in #design", .body = "Morning! I moved the clock two pixels.", .minutes = 4 },
    };
    for (list) |s| _ = try say(p, s);
    p.app.notes.leaveAll(p.app);
}
fn bell(p: *Play) !void {
    try older(p);
    _ = try say(p, .{ .title = "Maya in #design", .body = "The new icons are in the folder. Can you have a look before four?" });
    try p.click(try p.where(.bar, "bell"));
    try p.wait(400);
}
/// The fifth that came.
fn bellOpen(p: *Play) !void {
    try bell(p);
    try p.click(try p.whereN(.pop, "fold", kit.hash("slack")));
    try p.wait(400);
    const c = try p.whereN(.pop, "message", @import("notify").last_id + 5);
    try p.move(c[0], c[1]);
}
fn bellFull(p: *Play) !void {
    for (0..100) |i| {
        var b: [40]u8 = undefined;
        _ = try say(p, .{ .app = installed[i % 9].id, .title = try std.fmt.bufPrint(&b, "Message {d}", .{i}), .body = "Words that go on for more than one line, as they do so often in messages like this one.", .minutes = @intCast(100 - i) });
    }
    try p.click(try p.where(.bar, "bell"));
    try p.wheel(1000, 400, 3);
    try p.wait(400);
}
fn bellNone(p: *Play) !void {
    try p.click(try p.where(.bar, "bell"));
    try p.wait(200);
}

// ── apps in the background ───────────────────────────────────────────────────────────────────

/// The part tells them all anew: one more, or all but one.
fn told(p: *Play, more: ?tray_part.Item, less: u32) !void {
    const s = &p.app.tray;
    for (s.items.items) |i| if (i.is.number != less) try s.hear(p.app, &.{ .item = i.is });
    if (more) |m| try s.hear(p.app, &.{ .item = m });
    try s.hear(p.app, &.{ .done = {} });
}
fn item(p: *Play, id: []const u8, picture: []const u8, status: tray_mod.Status, only_menu: bool) !void {
    var number: u32 = 1;
    while (p.app.tray.find(number) != null) number += 1;
    try told(p, .{ .number = number, .app = id, .known = p.app.apps.find(id) != null, .title = id, .icon = picture, .status = status, .menu = true, .only_menu = only_menu }, 0);
}
fn background(p: *Play) !void {
    var next = p.app.choices().*;
    next.tray = .{ .keep = &.{"slack"} };
    p.app.store.set(next);
    try item(p, "slack", "slack", .active, false);
    try item(p, "com.discordapp.Discord", "com.discordapp.Discord", .active, false);
    try item(p, "org.kde.kdeconnect.app", "kdeconnect", .attention, true);
    try item(p, "a program nobody knows", "", .passive, false);
    try p.frame();
}
fn moreSeen(p: *Play) !void {
    try background(p);
    _ = try say(p, .{ .title = "Sam", .body = "Build is green again." });
    try p.click(try p.where(.bar, "more"));
    const c = try p.whereN(.pop, "background", 3);
    try p.move(c[0], c[1]);
    try p.wait(200);
}
fn moreMenu(p: *Play) !void {
    try background(p);
    try p.click(try p.where(.bar, "more"));
    const c = try p.whereN(.pop, "background", 2);
    try p.secondary(c[0], c[1]);
    try rowsOf(p, 2);
    try p.wait(200);
}
/// Its menu comes.
fn rowsOf(p: *Play, number: u32) !void {
    for ([_]tray_mod.Row{
        .{ .id = 1, .parent = 0, .words = "Show Slack" },
        .{ .id = 2, .parent = 0, .words = "Pause notifications", .sub = true },
        .{ .id = 21, .parent = 2, .words = "For 30 minutes" },
        .{ .id = 22, .parent = 2, .words = "Until tomorrow", .mark = .on },
        .{ .id = 23, .parent = 2, .words = "Other", .off = true },
        .{ .id = 4, .parent = 0, .words = "Start with the PC", .mark = .on, .line = true },
        .{ .id = 5, .parent = 0, .words = "Updates", .off = true },
        .{ .id = 7, .parent = 0, .words = "Quit", .line = true },
    }) |r| try p.app.tray.hear(p.app, &.{ .row = r });
    try p.app.tray.hear(p.app, &.{ .menu = .{ .item = number } });
}
fn trayMenu(p: *Play) !void {
    try background(p);
    const c = try p.whereN(.bar, "kept", 1);
    try p.secondary(c[0], c[1]);
    try rowsOf(p, 1);
    try p.frame();
    const d = try p.whereN(.menu, "item", 0);
    try p.move(d[0], d[1]);
    try p.wait(200);
}
fn trayUnder(p: *Play) !void {
    try trayMenu(p);
    try p.click(try p.whereN(.menu, "item", 1));
    try p.wait(100);
}

fn rest(p: *Play) !void {
    try p.wait(300);
}
fn calendar(p: *Play) !void {
    try p.click(try p.where(.bar, "clock"));
    try p.wait(300);
}
/// With what the Clock app knows, and a day pressed.
fn calendarFull(p: *Play) !void {
    // Three hours and a half ahead of this PC, wherever it is, and so on.
    const here = clock.number(.{ .year = 2026, .month = 12, .day = 24 }) * 86400 + 14 * 3600 + 32 * 60 + 7 - p.app.wall;
    var b: [300]u8 = undefined;
    p.app.calendar.heard(try std.fmt.bufPrint(&b, "city\t{d}\tTokyo\ncity\t{d}\tNew York\ncity\t{d}\tMumbai\nalarm\t{d}\tWake up\n", .{ here + 210 * 60, here - 630 * 60, here, p.app.wall + 60_000 }));
    try calendar(p);
    try p.click(try p.whereN(.pop, "day", 37));
    try p.wait(200);
}
fn calendarMonths(p: *Play) !void {
    try calendar(p);
    try p.click(try p.where(.pop, "month"));
    try p.wait(200);
}
/// Seconds since 1970 when the clock here shows that, so many days from the day of these pictures.
fn momentOf(days: i64, hour: u8, minute: u8) i64 {
    const want = (clock.number(.{ .year = 2026, .month = 12, .day = 24 }) + days) * 86400 + @as(i64, hour) * 3600 + @as(i64, minute) * 60;
    const l = clock.local(want);
    return want - (clock.number(.{ .year = l.year, .month = l.month, .day = l.day }) * 86400 + @as(i64, l.hour) * 3600 + @as(i64, l.minute) * 60 - want);
}
/// What ryo-agenda says.
fn dueSaid(p: *Play, more: usize) !void {
    var b: [4000]u8 = undefined;
    var w: std.Io.Writer = .fixed(&b);
    try w.print("until\t{d}\nmissed\tbins\t1\t{d}\t0\torange\tTake the bins out\n", .{ p.app.wall + 900, momentOf(-1, 20, 0) });
    try w.print("event\tholidays\t2\t{d}\t1\torange\tWinter holidays\ntodo\tmilk\t3\t{d}\t0\tblue\tBuy milk\nevent\tdinner\t4\t{d}\t0\tpink\tDinner at Noah’s\n", .{ momentOf(-3, 0, 0), momentOf(0, 18, 0), momentOf(0, 19, 30) });
    for (0..more) |i| try w.print("todo\tmore{d}\t5\t{d}\t1\tgreen\tNumber {d} of many\n", .{ i, momentOf(0, 0, 0), i + 1 });
    try p.app.agenda.heard(p.app, w.buffered());
    p.app.stir();
    try p.wait(50);
}
fn dueKey(p: *Play, uid: []const u8) !u64 {
    for (p.app.agenda.items) |*x| if (std.mem.eql(u8, x.uid, uid)) return x.key();
    return error.NotFound;
}
fn due(p: *Play) !void {
    try dueSaid(p, 0);
    try calendar(p);
    const at = try p.whereN(.pop, "due", try dueKey(p, "bins"));
    try p.move(at[0], at[1]);
    try p.wait(200);
}
fn dueLater(p: *Play) !void {
    try dueSaid(p, 0);
    try calendar(p);
    try p.click(try p.whereN(.pop, "due ring", try dueKey(p, "milk")));
    try p.click(try p.whereN(.pop, "due later", try dueKey(p, "bins")));
    try p.wait(200);
}
fn dueMany(p: *Play) !void {
    try dueSaid(p, 20);
    try calendar(p);
}
fn dueTyping(p: *Play) !void {
    try dueSaid(p, 0);
    try calendar(p);
    try p.click(try p.where(.pop, "due add0"));
    try p.type_("feed the cat tomorrow");
    try p.wait(100);
}
fn dueAdded(p: *Play) !void {
    try p.app.agenda.heard(p.app, "until\t4000000000\n");
    try calendar(p);
    p.app.agenda.added = .{ .moment = momentOf(1, 17, 0), .whole = false };
    p.app.stir();
    try p.wait(100);
}
fn dueNext(p: *Play) !void {
    try dueAdded(p);
    p.app.agenda.adding = true;
    p.app.stir();
    try p.wait(100);
}
fn memorySeen(p: *Play) !void {
    try p.click(try p.where(.bar, "memory"));
    var more: memory.More = .{ .count = 5, .processor = 23, .processor_heat = 54, .card = 61, .card_heat = 67 };
    for ([_]struct { []const u8, f32 }{ .{ "firefox", 2.4 }, .{ "steam", 1.6 }, .{ "folio", 0.31 }, .{ "some-program", 0.2 }, .{ "tape", 0.12 } }, 0..) |q, i| more.tops[i] = .{ .id = .of(q[0]), .bytes = @intFromFloat(q[1] * (1 << 30)) };
    p.app.memory.more = more;
    p.app.stir();
    try p.wait(500);
}
/// Memory runs low, or there is room again.
fn fill(p: *Play, percent: u64) void {
    var b: [120]u8 = undefined;
    p.app.memory.second(std.fmt.bufPrint(&b, "MemTotal: {d} kB\nMemFree: 9 kB\nMemAvailable: {d} kB\n", .{ 16 << 20, (16 << 20) * (100 - percent) / 100 }) catch unreachable);
    p.app.stir();
}
/// The apps were counted.
fn count(p: *Play, all: []const struct { []const u8, f32 }) void {
    p.app.memory.more = .{ .count = all.len };
    for (all, 0..) |q, i| p.app.memory.more.tops[i] = .{ .id = .of(q[0]), .bytes = @intFromFloat(q[1] * (1 << 30)) };
    p.app.memory.card.step(p.app, true);
}
fn memoryLow(p: *Play) !void {
    fill(p, 88);
    try p.frame();
    count(p, &.{ .{ "RyOS", 11 }, .{ "firefox", 10 }, .{ "tape", 1 } });
    try p.wait(900);
}
fn memoryPutAway(p: *Play) !void {
    try memoryLow(p);
    p.app.notes.remove(p.app, p.app.notes.find(p.app.memory.card.id).?, .dismissed);
    try p.wait(900);
}
fn soundSeen(p: *Play) !void {
    try p.click(try p.where(.bar, "sound"));
    p.app.sound.level = 0.4;
    p.app.stir();
    try p.wait(300);
}
fn soundApps(p: *Play) !void {
    try soundSeen(p);
    try otherHalf(p);
}
fn soundSilent(p: *Play) !void {
    p.app.sound.now.count = 5;
    try soundApps(p);
}
/// The two lie beside each other: the right one's middle is right of both.
fn otherHalf(p: *Play) !void {
    const c = try p.where(.pop, "half");
    try p.click(.{ c[0] + 40, c[1] });
    try p.wait(400);
}
fn soundSmall(p: *Play) !void {
    try soundApps(p);
    try p.wheel(1000, 200, 2);
    try p.wait(300);
}
fn soundOff(p: *Play) !void {
    p.app.sound.now = .{};
    p.app.stir();
    try p.frame();
    try p.click(try p.where(.bar, "sound"));
}
fn quick(p: *Play) !void {
    const c = try p.where(.bar, "sound");
    try p.wheel(c[0], c[1], -3);
    try p.wait(200);
}
fn quickLight(p: *Play) !void {
    p.app.lights.lamps.count = 1;
    p.app.lights.lamps.all[0] = .{ .screen = .of("DP-1"), .how = .can, .to = 50 };
    p.app.brighter(true);
    try p.wait(200);
}
fn quickNoLight(p: *Play) !void {
    p.app.lights.lamps.count = 1;
    p.app.lights.lamps.all[0] = .{ .screen = .of("DP-1"), .how = .none };
    p.app.brighter(false);
    try p.wait(200);
}
fn energySeen(p: *Play) !void {
    try p.click(try p.where(.bar, "energy"));
    try p.wait(300);
}
fn energyAwake(p: *Play) !void {
    try energySeen(p);
    try p.click(try p.where(.pop, "keep"));
    try p.click(try p.whereN(.pop, "to", 2));
    try p.wait(300);
}
/// No service for the power mode: only the switch is left.
fn energyNone(p: *Play) !void {
    p.power.mode = null;
    try energySeen(p);
}
/// The Clock app says so much is left.
fn timerOf(p: *Play, what: []const u8, n: i64) !void {
    var b: [64]u8 = undefined;
    p.app.calendar.heard(try std.fmt.bufPrint(&b, "{s}\t{d}\n", .{ what, if (std.mem.eql(u8, what, "timer")) p.app.wall + n else n }));
    // To the full second, however late it is in this one.
    if (p.app.calendar.timer) |*end| end.* = p.app.wall_ms + n * 1000;
    p.app.stir();
    try p.wait(100);
}
fn timerSeen(p: *Play) !void {
    try timerOf(p, "timer", 4 * 60 + 32);
    try p.click(try p.where(.bar, "timer"));
    try p.wait(300);
}
fn timerPaused(p: *Play) !void {
    try timerSeen(p);
    try p.click(try p.whereN(.pop, "do", 0));
    try p.move(900, 600);
    try p.wait(300);
}
fn timerLong(p: *Play) !void {
    try timerOf(p, "timer", 100 * 60);
    try p.click(try p.where(.bar, "timer"));
    try p.wait(300);
}
fn timerLast(p: *Play) !void {
    try timerOf(p, "timer", 42);
}
fn netSeen(p: *Play) !void {
    try p.click(try p.where(.bar, "net"));
    p.app.internet.heard("ipv4.dns:\n\n=\nenabled:enabled\n\n=\n :90:WPA2:Maple\n :70:WPA2:Maple Guest\n :41::Harbour Caf\u{e9}\n :12:WPA2:Studio 5\n");
    p.app.stir();
    try p.wait(300);
}
fn netOff(p: *Play) !void {
    p.app.internet.net.link = .{};
    try netSeen(p);
}
fn netAsk(p: *Play) !void {
    try netSeen(p);
    try p.click(try p.whereN(.pop, "spot", kit.hash("Maple")));
    p.app.joined("Maple", .{ .fault = .password });
    p.app.stir();
    try p.wait(100);
    try p.type_("abc");
}
fn launcher(p: *Play) !void {
    try p.click(try p.ring());
    try p.wait(300);
}
/// Folders pinned in Files, one with a long name, and more than have room.
fn pinnedFolders(p: *Play) !void {
    const l = &p.app.launcher.pins;
    for ([_][]const u8{ "Projects", "Downloads", "Documents", "Letters to everybody I know", "Pictures", "Music", "Videos" }) |name| {
        l.all[l.count] = .{ .name = .of(name), .path = try .from("/a") };
        l.count += 1;
    }
    try launcher(p);
}
/// All apps, not only the favourites.
fn everyApp(p: *Play) !void {
    try launcher(p);
    try p.click(try p.where(.pop, "every"));
    try p.wait(400);
}
const some_folders = [_]prefs.Prefs.Folder{
    .{ .id = "folder:1", .name = "Media", .apps = &.{ "tape", "lull" } },
    .{ .id = "folder:2", .name = "Tools", .apps = &.{ "tally", "noon", "watchtower", "org.kde.ark", "gimp" } },
};
const with_folders: prefs.Prefs = .{
    .favourites = &.{ "buzz", "folio", "folder:1", "firefox", "ghost-kitty", "folder:2", "steam", "glance" },
    .folders = &some_folders,
};
fn listed(p: prefs.Prefs) prefs.Prefs {
    var out = p;
    out.launcher = .list;
    return out;
}
fn light(p: prefs.Prefs) prefs.Prefs {
    var out = p;
    out.mode = .light;
    return out;
}
fn openFolder(p: *Play) !void {
    try launcher(p);
    try p.click(try p.inList(.favourites, "folder:2"));
    try p.wait(500);
}
fn growing(p: *Play) !void {
    try launcher(p);
    try p.click(try p.inList(.favourites, "folder:2"));
    try p.wait(48);
}
fn nameFolder(p: *Play) !void {
    try launcher(p);
    const c = try p.inList(.favourites, "folder:1");
    try p.secondary(c[0], c[1]);
    try p.click(try p.whereN(.menu, "item", 1));
    try p.wait(500);
}
fn heldOver(p: *Play, id: []const u8) !void {
    try launcher(p);
    try p.carry(try p.inList(.favourites, "steam"), try p.inList(.favourites, id));
    try p.wait(500);
}
fn aimed(p: *Play) !void {
    try heldOver(p, "folio");
}
fn aimedFolder(p: *Play) !void {
    try heldOver(p, "folder:2");
}
fn found(p: *Play) !void {
    try launcher(p);
    try p.type_("o");
}
fn deedsFound(p: *Play) !void {
    try launcher(p);
    try p.type_("di");
}
/// Something that was asked for didn't happen.
fn didNot(p: *Play) !void {
    p.app.tell(.info, "Couldn’t open Kate", @import("starts.zig").missing);
    p.app.tell(.moon, "Couldn’t go to sleep", "Another program is still working.");
    try p.wait(600);
}
fn wifiFailed(p: *Play) !void {
    try netSeen(p);
    p.app.internet.joined = .{ .name = .of("Maple"), .wrong = .{ .why = "It didn’t answer in time." } };
    p.app.stir();
    try p.wait(100);
}
fn nothing(p: *Play) !void {
    try launcher(p);
    try p.type_("qwertz");
}
fn aboutMe(p: *Play) !void {
    p.app.launcher.who = .{ .login = .of("ann"), .name = .of("Ann Lee"), .sudo = true };
    try launcher(p);
    try p.click(try p.where(.pop, "me"));
    const c = try p.whereN(.pop, "way", 0);
    try p.move(c[0], c[1]);
}
fn power(p: *Play) !void {
    try p.click(try p.where(.bar, "power"));
    const c = try p.whereN(.pop, "way", 1);
    try p.move(c[0], c[1]);
}
fn powerAtFoot(p: *Play) !void {
    try launcher(p);
    try p.click(try p.where(.pop, "power"));
}
fn menu(p: *Play) !void {
    try everyApp(p);
    const c = try p.inList(.all, "org.kde.kate");
    try p.secondary(c[0], c[1]);
    const d = try p.whereN(.menu, "item", 2);
    try p.move(d[0], d[1]);
}
fn down(p: *Play) !void {
    try launcher(p);
    for (0..4) |_| try p.key(.down);
    try p.key(.right);
    try p.wait(400);
}
fn drag(p: *Play) !void {
    try everyApp(p);
    const from = try p.inList(.all, "gimp");
    try p.carry(from, .{ from[0] + 20, from[1] + 20 });
    try p.wait(300);
    // Beside its middle: over that, the two would lie together.
    const to = try p.inList(.favourites, "tally");
    try p.move(to[0] - 45, to[1]);
    try p.wait(400);
}
fn ask(p: *Play) !void {
    try menu(p);
    try p.click(try p.whereN(.menu, "item", 1));
    try p.type_("secret");
}
fn wrong(p: *Play) !void {
    try ask(p);
    try p.key(.enter);
    p.app.ask.?.refused(p.now);
    p.app.stir();
    try p.wait(600);
}
/// The window in use hangs.
fn hangs(p: *Play, number: u32, is: bool) !void {
    const w = p.app.desk.find(number).?;
    var state = w.state;
    state.stuck = is;
    try p.app.desk.take(number, w.desk, state, w.app, w.title);
    p.app.stir();
    try p.wait(400);
}
fn askStuck(p: *Play) !void {
    try hangs(p, 1, true);
}
fn askFailed(p: *Play, h: fault.Heard) !void {
    p.app.ask.?.failed(h, p.now);
    p.app.stir();
    try p.wait(700);
}
fn askBroken(p: *Play) !void {
    try ask(p);
    try askFailed(p, .{});
}
fn askLocked(p: *Play) !void {
    try root(p);
    try askFailed(p, .{ .fault = .locked, .why = "Try again in 9 minutes." });
}
fn netSilent(p: *Play) !void {
    p.app.joined("Maple", .{ .fault = .password });
    try p.wait(400);
    try p.type_("abc");
    try askFailed(p, .{ .why = "It didn’t answer in time." });
}
/// A program wants something of polkit.
fn wants(p: *Play, app: []const u8, action: []const u8, words: []const u8, line: []const u8, whose: []const u8) !void {
    const a = try p.app.gpa.create(app_mod.Ask);
    a.* = .{ .what = .root, .app = .of(app), .action = .of(action), .words = .of(words), .line = .of(line), .whose = .of(whose) };
    p.app.ask = a;
    p.app.stir();
    try p.wait(400);
}
/// An app wants to show something.
fn mayI(p: *Play, app: []const u8, types: @import("share.zig").Types, keep: ?bool) !void {
    const a = try p.app.gpa.create(app_mod.Ask);
    a.* = .{ .what = .share, .app = .of(app) };
    a.choose.types = types;
    a.choose.keep = keep;
    p.app.ask = a;
    p.app.stir();
    try p.wait(300);
}
fn titles(p: *Play) !void {
    for ([_][]const u8{ "Photos of the lake – Mozilla Firefox", "Shopping.md", "Watch Later", "lake.xcf-1.0 (RGB color 8-bit gamma integer, GIMP built-in sRGB, 1 layer) 4000x3000 – GIMP", "Steam" }, 1..) |title, i| {
        const w = p.app.desk.windows.items[i - 1];
        try p.app.desk.take(@intCast(i), w.desk, w.state, p.app.desk.windows.items[i - 1].app, title);
    }
}
fn shareAsk(p: *Play) !void {
    try titles(p);
    try mayI(p, "slack", .{ .screen = true, .window = true }, null);
    const c = try p.whereN(.ask, "see", 2);
    try p.click(c);
    try p.move(c[0], c[1] + 64);
    try p.wait(200);
}
fn shareLong(p: *Play) !void {
    try titles(p);
    for ([_][]const u8{ "tally", "noon", "nobody-knows", "vlc", "watchtower" }, 20..) |id, i| try p.app.desk.take(@intCast(i), 0, .{}, id, if (i == 22) "" else id);
    try mayI(p, "com.obsproject.Studio", .{ .screen = true, .window = true }, false);
    try p.click(try p.whereN(.ask, "see", 0));
    try p.click(try p.where(.ask, "keep"));
    try p.move(20, 300);
    try p.wait(300);
}
fn shareScreen(p: *Play) !void {
    try mayI(p, "com.obsproject.Studio", .{ .screen = true }, false);
}
fn shareNobody(p: *Play) !void {
    while (p.app.desk.windows.items.len > 0) p.app.desk.drop(p.app.desk.windows.items[0].number);
    try mayI(p, "", .{ .window = true }, null);
}
fn sharing(p: *Play) !void {
    try titles(p);
    const k = &p.app.shares;
    for ([_]struct { []const u8, u32 }{ .{ "slack", 0 }, .{ "com.obsproject.Studio", 4 } }) |q| {
        const s = try k.new(p.app.gpa);
        s.app = .of(q[0]);
        s.window = q[1];
        s.state = .runs;
    }
    p.app.stir();
    try p.wait(100);
    try p.click(try p.where(.bar, "sharing"));
    try p.move(20, 300);
    try p.wait(300);
}
fn root(p: *Play) !void {
    try wants(p, "ryo-settings", "org.freedesktop.timedate1.set-timezone", "Authentication is required to set the system timezone.", "", "");
    try p.type_("secret");
}
fn rootApp(p: *Play) !void {
    try wants(p, "ghost-kitty", "org.freedesktop.policykit.exec", "Authentication is needed to run `/usr/bin/id' as the super user", "/usr/bin/id", "");
}
fn rootWrong(p: *Play) !void {
    try root(p);
    p.app.ask.?.refused(p.now);
    p.app.stir();
    try p.wait(700);
}
fn rootNone(p: *Play) !void {
    try wants(p, "", "org.freedesktop.policykit.exec", "Authentication is needed to run `/usr/bin/btrfs' as the super user", "/usr/bin/btrfs subvolume snapshot / /.snapshots/today", "root");
}
/// Nothing in our list, and too long for a title.
fn rootLong(p: *Play) !void {
    try wants(p, "ghost-kitty", "com.example.rules", "Authentication is required to change what every program on this computer may do from now on.", "", "");
}
fn tooMany(p: *Play) !void {
    try ask(p);
    for (0..5) |_| p.app.ask.?.refused(p.now);
    p.app.stir();
    try p.wait(3300);
}
fn askOff(p: *Play) !void {
    if (p.app.low()) try powerAtFoot(p) else try p.click(try p.where(.bar, "power"));
    try p.click(try p.whereN(.pop, "way", 2));
    try p.wait(200);
}
fn askKeys(p: *Play) !void {
    try askOff(p);
    try p.key(.tab);
    try p.wait(100);
}
fn askNone(p: *Play) !void {
    while (p.app.desk.windows.items.len > 0) p.app.desk.drop(p.app.desk.windows.items[0].number);
    try askOff(p);
}
fn askBusy(p: *Play) !void {
    try askOff(p);
    p.app.end.busy = .of("pacman is still working: Installing updates");
    p.app.stir();
    try p.wait(200);
}
fn ends(p: *Play) !void {
    try askOff(p);
    try p.click(try p.where(.ask, "go"));
    p.app.desk.drop(1);
    p.app.stir();
    try p.wait(1700);
}
fn endFailed(p: *Play) !void {
    try ends(p);
    p.app.end.failed = .of("It needs root.");
    p.app.stir();
    try p.wait(200);
}
fn panelMenu(p: *Play) !void {
    const c = try p.onBar("folio");
    try p.secondary(c[0], c[1]);
}
fn dockGrown(p: *Play) !void {
    _ = try say(p, .{ .title = "Maya in #design", .body = "Hello" });
    try p.wait(400);
    const c = try p.onBar("tape");
    try p.move(c[0] + 7, c[1]);
    try p.wait(300);
}
fn dockLoads(p: *Play) !void {
    _ = try say(p, .{ .title = "Maya in #design", .body = "Hello" });
    try p.wait(400);
    const l = &p.app.loads;
    const parts = [_]u16{ 300, 620, 1000, 40 };
    for (p.app.bar.cells.items[0..@min(4, p.app.bar.cells.items.len)], parts[0..@min(4, p.app.bar.cells.items.len)]) |*c, part| {
        l.all[l.count] = .{ .sender = .of(":1.9"), .app = .of(c.id), .part = part, .seen = true };
        l.count += 1;
    }
    p.app.dock.version += 1;
    try p.wait(400);
}
/// "Move to workspace" of an app, one of whose windows is on all of them.
fn moveMenu(p: *Play) !void {
    try p.app.desk.take(3, p.app.desk.now, .{ .everywhere = true }, "firefox", "A film");
    p.app.stir();
    try p.wait(600);
    const at = try p.onBar("firefox");
    try p.move(at[0], at[1]);
    try p.secondary(at[0], at[1]);
    try p.wait(200);
    const row = try p.whereN(.menu, "item", 5);
    try p.move(row[0], row[1]);
    try p.wait(300);
    const other = try p.whereN(.side, "item", 2);
    try p.move(other[0], other[1]);
    try p.wait(400);
}
fn dockMenu(p: *Play) !void {
    try dockGrown(p);
    const c = try p.ring();
    try p.secondary(c[0], c[1]);
    try p.wait(300);
}
fn crowded(p: *Play) !void {
    for (0..14) |i| {
        var b: [16]u8 = undefined;
        try p.app.desk.take(@intCast(100 + i), 0, .{}, try std.fmt.bufPrint(&b, "Program {d}", .{i}), "x");
    }
    p.app.stir();
    try p.wait(400);
}

// ── what was copied ──────────────────────────────────────────────────────────────────────────

/// The oldest first. "shot": a picture.
fn copied(p: *Play, all: []const struct { []const u8, i64 }) !void {
    const list = (try p.copies()).list();
    for (all) |q| {
        list.wall = p.app.wall - q[1] * 60;
        if (std.mem.eql(u8, q[0], "shot")) try shot(p, 640, 360, @intCast(q[1])) else try pretend.copy(list, q[0]);
    }
    list.wall = p.app.wall;
}
/// A picture of a screen, one like no other.
fn shot(p: *Play, w: u32, h: u32, other: u32) !void {
    const rgba = try p.gpa.alloc(u8, w * h * 4);
    defer p.gpa.free(rgba);
    for (0..h) |y| for (0..w) |x| {
        const in = x > w / 12 and x < w * 9 / 20 and y > h / 4 and y < h * 3 / 4;
        const v: u8 = @intCast(30 + (x * 40 + y * 60) / (w + h) + if (in) @as(usize, 28) else 0);
        rgba[(y * w + x) * 4 ..][0..4].* = .{ v +% @as(u8, @truncate(other)), v, v + 30, 255 };
    };
    const bytes = try zui.draw.png.encode(p.gpa, w, h, rgba);
    defer p.gpa.free(bytes);
    try pretend.picture((try p.copies()).list(), bytes);
}
fn clip(p: *Play) !void {
    // As in the design.
    try copied(p, &.{
        .{ "See you on Friday then", 600 },
        .{ "git switch main", 420 },
        .{ "https://archlinux.org/packages/", 300 },
        .{ "12 eggs, flour, butter, two lemons", 240 },
        .{ "~/Pictures/Screenshots", 180 },
        .{ "Thanks, that works for me!", 150 },
        .{ "Ryzen 5, 16 GB, RTX 3060", 130 },
        .{ "#8697ff", 118 },
        .{ "shot", 96 },
        .{ "sudo pacman -Syu", 70 },
        .{ "#ff8045", 55 },
        .{ "The panel is 40 pixels high. Every app shows its own icon, and the apps grow from the middle to both sides.", 41 },
        .{ "+49 30 1234567", 26 },
        .{ "const now = std.time.nanoTimestamp();", 12 },
        .{ "https://ziglang.org/download/", 7 },
        .{ "shot", 3 },
        .{ "Meet at the north gate at 18:15", 1 },
    });
    try p.click(try p.where(.bar, "clip"));
    try p.wait(300);
}
fn clipKeys(p: *Play) !void {
    try clip(p);
    for (0..3) |_| try p.key(.down);
}
fn clipMouse(p: *Play) !void {
    try clip(p);
    const c = try p.whereN(.pop, "remove", p.app.clip.items.items[1].number);
    try p.move(c[0], c[1]);
}
fn clipEnd(p: *Play) !void {
    try clip(p);
    for (0..4) |_| try p.key(.page_down);
    try p.wait(300);
}
fn clipFound(p: *Play) !void {
    try clip(p);
    try p.type_("http");
}
fn clipNothing(p: *Play) !void {
    try clip(p);
    try p.type_("nowhere");
}
fn clipNone(p: *Play) !void {
    _ = try p.copies();
    try p.click(try p.where(.bar, "clip"));
    try p.wait(300);
}
/// What the design doesn't show: files, long words, letters of all kinds, pictures of all shapes.
fn clipKinds(p: *Play) !void {
    try copied(p, &.{
        .{ "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef", 9000 },
        .{ "日本語のとても長い文章がここにありますから、二行で終わらなければなりません。それ以上は見えません。まだ続きます。", 400 },
        .{ "Привет, ΑΒΓ, naïve 😀", 200 },
        .{ "#FFFFFF", 60 },
        .{ "#000000", 59 },
    });
    try shot(p, 300, 700, 1);
    try shot(p, 40, 40, 2);
    try shot(p, 640, 400, 3);
    const list = (try p.copies()).list();
    try pretend.give(list, try pretend.thing(p.gpa, .files, "file:///home/me/A%20report.pdf\r\nfile:///home/me/Photos/IMG_2041.jpg\r\nfile:///home/me/Photos/IMG_2042.jpg", null));
    // One too large for a preview.
    try pretend.hugePicture(list, .{ 20000, 9000 });
    try p.click(try p.where(.bar, "clip"));
    try p.wait(300);
}

/// In place: the harnesses and `p` point at `app`.
pub fn begin(p: *Play, app: *App, gpa: std.mem.Allocator, scene: Scene, fonts: *const zui.text.Fonts, icons: ?*Icons) !void {
    // Without a home there is no file of settings, and nothing is written.
    const block = [_:null]?[*:0]const u8{};
    app.* = try .init(gpa, .{ .block = &block });
    errdefer app.deinit();
    app.apps.all = &installed;
    app.apps.shown = in_menu;
    app.icons = icons;
    app.screen = scene.screen;
    app.now = .{ .year = 2026, .month = 12, .day = 24, .weekday = 3, .hour = 14, .minute = 32, .second = 7 };
    app.scale = scene.scale.factor();
    app.soft = scene.soft;
    // Half past two in the afternoon, wherever this PC is.
    const noon: i64 = clock.number(.{ .year = 2026, .month = 12, .day = 24 }) * 86400 + 12 * 3600;
    const here = clock.local(noon);
    app.wall = noon + (14 - @as(i64, here.hour)) * 3600 + (32 - @as(i64, here.minute)) * 60 + 7;
    app.wall_ms = app.wall * 1000;
    app.settings_at = try .from("/usr/bin/ryo-settings");
    app.store.set(scene.choices);
    app.dress();
    {
        // Where it is bright, as the window program says it.
        const small = [2]u32{ 320, 180 };
        const pixels = try gpa.alloc(u32, small[0] * small[1]);
        defer gpa.free(pixels);
        behind(app, pixels, small[0], small[1]);
        app.desk.bright = .of(pixels, small[0], small[1]);
    }
    const m = &app.memory;
    for (0..memory.steps) |i| {
        var b: [200]u8 = undefined;
        const x: f64 = @floatFromInt(i);
        const can: u64 = @intFromFloat((9.0 + 1.2 * @sin(x * 0.21) + 0.5 * @sin(x * 0.9)) * (1 << 20));
        m.second(try std.fmt.bufPrint(&b, "MemTotal: {d} kB\nMemFree: {d} kB\nMemAvailable: {d} kB\n", .{ 16 << 20, 2 << 20, can }));
    }
    for ([_]struct { u8, []const u8, u32 }{ .{ 0, "firefox", 1 }, .{ 0, "folio", 0 }, .{ 1, "tape", 0 }, .{ 0, "gimp", 0 }, .{ 3, "steam", 0 } }, 1..) |w, i| try app.desk.take(@intCast(i), w[0], @bitCast(w[2]), w[1], "a title");
    for ([_]@import("sound.zig").One{
        .{ .kind = .out, .key = 1, .name = .of("Headphones"), .id = .of("headphones"), .volume = 27, .chosen = true },
        .{ .kind = .out, .key = 2, .name = .of("Speakers"), .id = .of("speakers"), .volume = 60 },
        .{ .kind = .out, .key = 3, .name = .of("Monitor"), .id = .of("monitor"), .volume = 100 },
        .{ .kind = .in, .key = 4, .name = .of("Headset"), .id = .of("headset"), .volume = 64, .chosen = true },
        .{ .kind = .in, .key = 5, .name = .of("Webcam"), .id = .of("webcam"), .volume = 40, .muted = true },
        .{ .kind = .app, .key = 6, .name = .of("Tape"), .id = .of("tape"), .volume = 100 },
        .{ .kind = .app, .key = 7, .name = .of("A player with a long name"), .id = .of("nobody-knows"), .volume = 40, .muted = true },
        .{ .kind = .rec, .key = 7, .name = .of("A player with a long name"), .id = .of("nobody-knows"), .volume = 100 },
        .{ .kind = .rec, .key = 8, .name = .of("Firefox"), .id = .of("firefox"), .volume = 80 },
    }) |o| app.sound.now.add(o);
    const n = &app.internet.net;
    n.* = .{ .link = .{ .way = .wired, .speed = 2500, .index = 2, .name = .of("enp5s0"), .here = .of("192.168.1.24"), .router = .of("192.168.1.1"), .since = 0 }, .total = .{ 8_400_000_000, 1_200_000_000 }, .rate = .{ 4.2e6, 310e3 } };
    for (&n.history, 0..) |*h, i| {
        const x: f32 = @floatFromInt(i);
        h.* = 11e6 * (0.25 + 0.2 * @sin(x / 4) + 0.12 * @sin(x * 1.9));
    }
    app.time = 193 * 60 * std.time.ns_per_s;
    p.* = .{ .gpa = gpa, .app = app, .fonts = fonts, .scale = scene.scale };
    p.power = .init(gpa);
    p.power.mode = .balanced;
    p.power.fast = true;
    app.energy.bus = &p.power;
    errdefer p.deinit();
    try p.frame();
}
pub fn finish(p: *Play) void {
    p.deinit();
    p.app.deinit();
}

pub fn main(init: std.process.Init) !void {
    const gpa = init.gpa;
    const args = try init.minimal.args.toSlice(init.arena.allocator());
    const dir = if (args.len > 1) args[1] else "shots";
    try std.Io.Dir.cwd().createDirPath(init.io, dir);
    // The desktop's own fonts and icons; the tests take zui's, and no icons.
    const env: sys.Environ = .of(init.minimal.environ);
    var fonts: zui.text.Fonts = .{};
    // With `@large` among the names: in another font, with large words.
    const large = for (args) |a| {
        if (std.mem.eql(u8, a, "@large")) break true;
    } else false;
    const text: prefs.Prefs.Text = if (large) .{ .font = "Noto Sans", .size = .large } else .{};
    if (fonts_mod.desktop(&fonts, env, &text)) |_| {} else |_| fonts = fonts_mod.forTests();
    var icons: Icons = try .init(gpa, env);
    defer icons.deinit();
    for (scenes) |wanted| {
        if (args.len > 2 + @as(usize, @intFromBool(large))) for (args[2..]) |a| {
            if (std.mem.eql(u8, a, wanted.name)) break;
        } else continue;
        var scene = wanted;
        scene.choices.text = text;
        var app: App = undefined;
        var p: Play = undefined;
        try begin(&p, &app, gpa, scene, &fonts, &icons);
        defer finish(&p);
        app.pictures.env = env;
        scene.run(&p) catch |e| {
            std.debug.print("scene {s}: {t}\n", .{ scene.name, e });
            return e;
        };
        while (icons.coming > 0 or app.pictures.waits()) {
            sys.sleepNs(std.time.ns_per_ms);
            if (icons.take()) app.stir();
            if (app.pictures.take()) app.stir();
            try p.frame();
        }
        const png = try together(gpa, &p);
        defer gpa.free(png);
        var b: [256]u8 = undefined;
        try std.Io.Dir.cwd().writeFile(init.io, .{ .sub_path = try std.fmt.bufPrint(&b, "{s}/{s}.png", .{ dir, scene.name }), .data = png });
    }
}

/// The wallpaper that is chosen.
fn behind(app: *const App, pixels: []u32, w: u32, h: u32) void {
    const c = app.choices();
    walls.paint(pixels, w, h, walls.Name.of(c.wallName()) orelse walls.first(c.accent), &.{ .light = app.pal.light, .accent = c.accent, .plain = walls.solid(c.wallName()) orelse 0 });
}
/// All surfaces over the wallpaper, as a PNG.
fn together(gpa: std.mem.Allocator, p: *Play) ![]u8 {
    const whole = p.scale.bufferSize(@intFromFloat(p.app.screen[0]), @intFromFloat(p.app.screen[1]));
    const pixels = try gpa.alloc(u32, @as(usize, whole[0]) * whole[1]);
    defer gpa.free(pixels);
    var c: zui.draw.Canvas = .init(pixels, whole[0], whole[1], .argb8888, p.scale);
    behind(p.app, pixels, whole[0], whole[1]);
    for ([_]Kind{ .bar, .dock, .deck_a, .deck_b, .deck_c, .pop, .menu, .side, .ask, .held, .quick }) |k| if (p.sheets.get(k)) |s| {
        // Pixel for pixel.
        const f = p.scale.factor();
        c.image(.{ .x = @floatFromInt(s.place.at[0]), .y = @floatFromInt(s.place.at[1]), .w = @as(f32, @floatFromInt(s.h.width)) / f, .h = @as(f32, @floatFromInt(s.h.height)) / f }, 0, 2, .{ .pixels = s.h.pixels, .width = @intCast(s.h.width), .height = @intCast(s.h.height), .id = 0 }, 1);
    };
    const rgba = try zui.draw.golden.toRgba(gpa, &c);
    defer gpa.free(rgba);
    return zui.draw.png.encode(gpa, whole[0], whole[1], rgba);
}

const t = std.testing;

/// Each scene by one of several threads: they share nothing but the list.
const Players = struct {
    looks: @import("looks.zig").Looks,
    next: std.atomic.Value(usize) = .init(0),
    bad: std.atomic.Value(bool) = .init(false),

    fn work(all: *Players) void {
        const fonts = fonts_mod.forTests();
        const signs = @import("signs.zig");
        signs.scratch = std.heap.page_allocator.create(zui.draw.canvas.Scratch) catch return all.bad.store(true, .monotonic);
        defer std.heap.page_allocator.destroy(signs.scratch);
        while (!all.bad.load(.monotonic)) {
            const i = all.next.fetchAdd(1, .monotonic);
            if (i >= scenes.len) return;
            all.play(scenes[i], &fonts) catch |e| {
                std.debug.print("scene {s}: {t}\n", .{ scenes[i].name, e });
                all.bad.store(true, .monotonic);
            };
        }
    }
    fn play(all: *Players, scene: Scene, fonts: *const zui.text.Fonts) !void {
        var names: @import("looks.zig").Names = undefined;
        all.looks.listen(&names);
        defer names.deinit();
        var app: App = undefined;
        var p: Play = undefined;
        try begin(&p, &app, t.allocator, scene, fonts, null);
        defer finish(&p);
        try scene.run(&p);
        try p.wait(200);
        for (std.enums.values(Kind)) |k| if (p.sheets.get(k)) |s| try all.looks.add(scene.name, @tagName(k), &s.h.ui.list, p.scale);
    }
};
test "every scene draws the same in pieces as whole, and looks as it did" {
    if (@import("options").skip_scenes or !@import("options").panel) return error.SkipZigTest;
    var all: Players = .{ .looks = .init(t.allocator) };
    defer all.looks.deinit();
    var threads: [4]std.Thread = undefined;
    for (&threads) |*q| q.* = try .spawn(.{ .stack_size = 16 << 20 }, Players.work, .{&all});
    for (threads) |q| q.join();
    try t.expect(!all.bad.load(.monotonic));
    try all.looks.check("panel.txt");
}

const Tried = struct {
    fonts: zui.text.Fonts,
    app: App,
    p: Play,
    name: [64]u8 = undefined,
    fn init(q: *Tried, choices: prefs.Prefs) !void {
        q.fonts = fonts_mod.forTests();
        try begin(&q.p, &q.app, t.allocator, .{ .name = "", .choices = choices }, &q.fonts, null);
    }
    fn deinit(q: *Tried) void {
        finish(&q.p);
    }
    fn did(q: *Tried, words: []const u8) !void {
        try t.expectEqualStrings(words, q.app.did.slice());
    }
    fn asked(q: *Tried, what: @TypeOf(q.app.desk.asked.what), value: u32) !void {
        try t.expectEqual(what, q.app.desk.asked.what);
        try t.expectEqual(value, q.app.desk.asked.value);
    }
};

test "a key for an app that isn't there says what is missing" {
    var q: Tried = undefined;
    try q.init(.{});
    defer q.deinit();
    q.app.startFor(.web);
    try q.did("tell No browser installed");
    q.app.startFor(.term);
    try q.did("tell No terminal installed");
}

test "the pin keeps the window in use in front, shows whose they are, and lets them go" {
    const Told = struct {
        /// The desktop says how window number `n` is now.
        fn so(q: *Tried, n: u32, state: @import("desk.zig").State) !void {
            const w = q.app.desk.windows.items[n - 1];
            try t.expectEqual(n, w.number);
            var app: [64]u8 = undefined;
            var title: [128]u8 = undefined;
            try q.app.desk.take(n, 0, state, try std.fmt.bufPrint(&app, "{s}", .{w.app}), try std.fmt.bufPrint(&title, "{s}", .{w.title}));
            q.app.stir();
        }
    };
    for ([_]prefs.Side{ .dock, .bottom }) |side| {
        var q: Tried = undefined;
        try q.init(.{ .panel = .{ .side = side } });
        defer q.deinit();
        const p = &q.p;
        const app = &q.app;
        app.desk.now = 0;
        for (1..app.desk.windows.items.len + 1) |n| try Told.so(&q, @intCast(n), .{});
        try p.frame();
        // Without a window in use there is nothing to pin.
        const pin = try p.where(.bar, "pin");
        try p.click(pin);
        try q.did("tell No window to pin");
        try Told.so(&q, 1, .{ .active = true });
        try p.click(pin);
        try q.asked(.pin, 1);
        try Told.so(&q, 1, .{ .active = true, .pinned = true });
        try p.frame();
        // The pin stays where it was, and the app stands before it.
        try t.expectEqual(pin, try p.where(.bar, "pin"));
        const logo = try p.whereN(.bar, "pinned", 1);
        try t.expect(logo[0] < pin[0]);
        try p.click(pin);
        try q.asked(.unpin, 1);
        // A dialog of a pinned one is no second one.
        try Told.so(&q, 2, .{ .pinned = true, .dialog = true });
        try p.frame();
        try t.expectError(error.NotFound, p.whereN(.bar, "pinned", 2));
        // There is room for two.
        try Told.so(&q, 2, .{ .pinned = true });
        try Told.so(&q, 1, .{ .pinned = true });
        try Told.so(&q, 3, .{ .active = true });
        try p.frame();
        app.desk.asked = .{};
        try p.click(pin);
        try q.did("tell Two windows are already pinned");
        try q.asked(.none, 0);
        try p.click(try p.whereN(.bar, "pinned", 2));
        try q.asked(.unpin, 2);
    }
}

test "what an app offers itself is in its menu, between lines, and starts from there" {
    var q: Tried = undefined;
    try q.init(.{});
    defer q.deinit();
    const p = &q.p;
    try p.wait(400);
    const at = try p.onBar("firefox");
    try p.move(at[0], at[1]);
    try p.secondary(at[0], at[1]);
    try p.wait(200);
    const m = &q.app.menu.?;
    try t.expectEqual(6, m.len);
    for ([_]@TypeOf(m.items[0].deed){ .new_window, .offer, .offer, .pin, .move, .close }, [_]bool{ false, true, false, true, false, false }, m.items[0..6]) |deed, line, *i| try t.expect(i.deed == deed and i.line == line);
    try p.click(try p.whereN(.menu, "item", 2));
    try q.did("offer Settings");
    try t.expect(q.app.menu == null);
    // The app was taken away while its menu was open: nothing happens.
    q.app.startOffer("firefox", 6);
    q.app.startOffer("gone", 0);
    try q.did("offer Settings");
}

test "files used lately stand first in an app's menu, and open with that app" {
    var q: Tried = undefined;
    try q.init(.{});
    defer q.deinit();
    const p = &q.p;
    try p.wait(400);
    // So long that it would make the menu as wide as the screen.
    const long = "/home/me/Pictures/The long way home along the river on the first day of the year, taken from the bridge.jpg";
    try q.app.recents.set(&.{ "/home/me/Trip/notes.txt", "/home/me/Work/notes.txt", long, "/d", "/e", "/f", "/g" });
    try t.expectEqual(5, q.app.recents.all.len);
    try t.expectEqualStrings("notes.txt (Trip)", q.app.recents.all[0].words);
    const at = try p.onBar("firefox");
    try p.move(at[0], at[1]);
    try p.secondary(at[0], at[1]);
    try p.wait(200);
    const m = &q.app.menu.?;
    try t.expectEqual(5 + 6, m.len);
    for (m.items[0..m.len], 0..) |*i, n| try t.expectEqual(n == 5 or n == 6 or n == 8, i.line);
    try t.expect(@import("menu.zig").sizeOf(&q.app, p.fonts, m)[0] < 400);
    try p.click(try p.whereN(.menu, "item", 1));
    try q.did("recent /home/me/Work/notes.txt");
    try t.expect(q.app.menu == null);
    q.app.startRecent("firefox", 9);
    q.app.startRecent("gone", 0);
    try q.did("recent /home/me/Work/notes.txt");
}

test "what is only open lies behind a line, on the dock and on the panel, and every click still finds its app" {
    for ([_]bool{ true, false }) |dock| {
        var q: Tried = undefined;
        try q.init(.{ .panel = .{ .side = if (dock) .dock else .bottom } });
        defer q.deinit();
        const p = &q.p;
        const b = &q.app.bar;
        try p.wait(400);
        const cells = b.count(&q.app);
        try t.expect(b.pinned > 0 and b.pinned < cells and b.seam_seen.value(p.now) == 1);
        // All cells follow each other but at one place.
        for (b.cells.items[0 .. cells - 1], b.cells.items[1..], 1..) |*one, *next, n| {
            const step: f32 = b.cell + if (n == b.pinned) b.apart(cells) else 0;
            try t.expectEqual(step, @as(f32, @floatCast(next.x.target - one.x.target)));
            const middle = (try p.onBar(next.id))[0];
            try t.expectEqualStrings(next.id, b.at(middle).?);
        }
        // Kept, it moves over to the others; and with nothing behind it the line goes.
        while (b.pinned < b.count(&q.app)) {
            q.app.menuOnPanel(b.cells.items[b.pinned].id, 100, dock);
            q.app.do(.pin);
            try p.wait(600);
        }
        try t.expect(b.seam_seen.value(p.now) == 0 and b.apart(b.count(&q.app)) == 0);
    }
}

test "the right button on an app: another window only where there can be one, and one word closes all it has" {
    var q: Tried = undefined;
    try q.init(.{ .panel = .{ .side = .bottom } });
    defer q.deinit();
    const p = &q.p;
    const app = &q.app;
    const words = struct {
        fn of(a: *App, id: []const u8, into: *[5][]const u8) []const []const u8 {
            a.menuOnPanel(id, 200, false);
            const m = &a.menu.?;
            for (m.items[0..m.len], 0..) |*i, n| into[n] = i.words;
            return into[0..m.len];
        }
    }.of;
    var b: [5][]const u8 = undefined;
    // Closed, it can only be opened.
    try t.expectEqualDeep(&[_][]const u8{ "Open", "Unpin" }, words(app, "buzz", &b));
    app.do(.open);
    try q.did("start buzz");
    // One that has a single window is open already.
    try t.expectEqualDeep(&[_][]const u8{ "Pin", "Move to workspace", "Close" }, words(app, "tape", &b));
    try t.expectEqualDeep(&[_][]const u8{ "New window", "Unpin", "Move to workspace", "Close" }, words(app, "folio", &b));
    app.do(.new_window);
    try q.did("another folio");
    // Its dialog is no window of its own; a second one is.
    try app.desk.take(20, 0, .{ .dialog = true }, "folio", "Save");
    try t.expectEqualStrings("Close", words(app, "folio", &b)[3]);
    try app.desk.take(21, 0, .{}, "folio", "Notes");
    try t.expectEqualDeep(&[_][]const u8{ "New window", "Show all windows", "Unpin", "Move to workspace", "Close all" }, words(app, "folio", &b));
    // Both of them are shown to choose from, and not the dialog.
    app.do(.all_windows);
    try t.expectEqual(.choose, app.desk.asked.what);
    try t.expectEqual(2, app.desk.asked.all);
    // With a single workspace there is nowhere to move to.
    const had = app.desk.count;
    app.desk.count = 1;
    try t.expectEqualStrings("Close all", words(app, "folio", &b)[3]);
    app.desk.count = had;
    try p.frame();
}

test "an app is moved to another workspace from its menu, or is on all of them and has a sign for it" {
    for ([_]bool{ true, false }) |dock| {
        var q: Tried = undefined;
        try q.init(.{ .panel = .{ .side = if (dock) .dock else .bottom } });
        defer q.deinit();
        const p = &q.p;
        const app = &q.app;
        const here = app.desk.now;
        // Two here, and one elsewhere that stays where it is.
        try app.desk.take(20, here, .{}, "folio", "Notes");
        try app.desk.take(21, here + 1, .{}, "folio", "Elsewhere");
        const mine = for (app.desk.windows.items) |*w| {
            if (std.mem.eql(u8, w.app, "folio")) break w.number;
        } else unreachable;
        try app.desk.take(mine, here, .{}, "folio", "Text");
        try p.wait(400);
        const at = try p.onBar("folio");
        try p.secondary(at[0], at[1]);
        // The menu beside it opens as soon as the mouse is there, on the screen and clear of the other.
        const row = try p.whereN(.menu, "item", 3);
        try p.move(row[0], row[1]);
        try p.wait(100);
        try t.expect(app.menu.?.side);
        const first = view_mod.Place.body(p.sheets.get(.menu).?.place.size);
        const side = p.sheets.get(.side).?.place;
        const body = view_mod.Place.body(side.size);
        const x = @as(f32, @floatFromInt(side.at[0])) + body.x;
        try t.expect(x >= @as(f32, @floatFromInt(p.sheets.get(.menu).?.place.at[0])) + first.right());
        try t.expect(x + body.w <= app.screen[0] - 8);
        // Which one it is on has the line. On a slanting way there the mouse may cross another row.
        const m = app.sideMenu().?;
        try t.expectEqual(1 + app.desk.count, m.len);
        for (m.items[0..m.len], 0..) |*i, k| try t.expectEqual(k == 1 + @as(usize, here), i.on);
        const below = try p.whereN(.menu, "item", 4);
        try p.move(below[0], below[1]);
        try p.wait(100);
        try t.expect(app.menu.?.side);
        const third = try p.whereN(.side, "item", 3);
        try p.move(third[0], third[1]);
        try p.wait(600);
        try t.expect(app.menu.?.side);
        try p.click(third);
        try t.expect(app.menu == null);
        try q.asked(.move_to, 20);
        try t.expectEqual(2, app.desk.asked.all);

        // Resting on another row closes it, and so does Escape, which leaves the first.
        try p.secondary(at[0], at[1]);
        try p.move(row[0], row[1]);
        try p.wait(100);
        try p.move(below[0], below[1]);
        try p.wait(400);
        try t.expect(!app.menu.?.side and p.sheets.get(.side) == null);
        try p.move(row[0], row[1]);
        try p.wait(100);
        try p.key(.escape);
        try t.expect(app.menu != null and !app.menu.?.side);
        try p.key(.escape);
        try t.expect(app.menu == null);

        // On all of them.
        try t.expect(!app.everywhere("folio"));
        app.sendTo("folio", null);
        try q.asked(.everywhere, 20);
        try t.expectEqual(1, app.desk.asked.all);
        for ([_]u32{ mine, 20 }) |n| try app.desk.take(n, here, .{ .everywhere = true }, "folio", "Text");
        try t.expect(app.everywhere("folio") and !app.everywhere("tape"));
        app.menuOnPanel("folio", at[0], dock);
        app.menu.?.side = true;
        for (app.sideMenu().?.items[0..m.len], 0..) |*i, k| try t.expectEqual(k == 0, i.on);
        // Asked for it again, they are only here.
        app.sendTo("folio", null);
        try t.expectEqual(0, app.desk.asked.all);
        try p.frame();
        // With none here, all it has are meant.
        for ([_]u32{ mine, 20 }) |n| try app.desk.take(n, here + 2, .{}, "folio", "Text");
        app.sendTo("folio", here);
        try q.asked(.move_to, 21);
        try t.expectEqual(here, app.desk.asked.all);
    }
}

test "a file on the panel or in the dock: a click opens it, pulling it hands it over, and it is taken away without being deleted" {
    for ([_]bool{ true, false }) |dock| {
        var q: Tried = undefined;
        try q.init(.{ .panel = .{ .side = if (dock) .dock else .bottom }, .pins = &.{ "buzz", "file:1", "folio", "file:2" }, .files = &.{ .{ .id = "file:1", .path = "/usr/share" }, .{ .id = "file:2", .path = "/nowhere/Report.pdf" } } });
        defer q.deinit();
        const p = &q.p;
        try p.wait(400);
        const share = try p.onBar("file:1");
        try p.click(share);
        try q.did("open /usr/share");
        // One that is gone says so.
        try p.click(try p.onBar("file:2"));
        try q.did("tell Couldn’t find Report.pdf");
        // Pulled: the desktop is asked to carry it, and nothing of ours hangs at the mouse.
        try p.press(share[0], share[1]);
        try p.move(share[0] + 9, share[1]);
        try t.expectEqualStrings("file:1", q.app.pulled.?.slice());
        try t.expect(q.app.held == null);
        q.app.pulled = null;
        try p.release(share[0], share[1]);
        // The right button: open it, show it where it lies, or take it from here.
        try p.secondary(share[0], share[1]);
        try t.expectEqual(3, q.app.menu.?.len);
        try p.click(try p.whereN(.menu, "item", 1));
        try q.did("show /usr/share");
        try p.secondary(share[0], share[1]);
        try p.click(try p.whereN(.menu, "item", 2));
        try t.expect(!app_mod.holds(q.app.pins(), "file:1"));
        try t.expectEqual(1, q.app.choices().files.len);
    }
}

test "files another app holds over the panel or the dock get a place there, and stay when they are let go" {
    for ([_]bool{ true, false }) |dock| {
        var q: Tried = undefined;
        try q.init(.{ .panel = .{ .side = if (dock) .dock else .bottom }, .pins = &.{ "buzz", "folio", "tally" } });
        defer q.deinit();
        const p = &q.p;
        const app = &q.app;
        try p.wait(400);
        const at = try p.onBar("folio");
        const folio = [2]f32{ at[0] - 8, at[1] };
        app.lift(@import("links.zig").coming, .file, 0, 0);
        hold.move(app, .{ 500, 500 });
        try t.expectEqual(.nothing, app.held.?.over);
        try p.wait(400);
        // Over an app, the others make way. Its picture is the other app's, so none of ours is there.
        hold.move(app, folio);
        try p.wait(400);
        try t.expectEqual(.panel, app.held.?.over);
        try t.expectEqual(1, app.held.?.k);
        try t.expect(p.sheets.get(.held) == null);
        const place = try p.onBar(@import("links.zig").coming);
        try t.expect(place[0] < (try p.onBar("folio"))[0]);
        // Let go: it is where its place was, and nothing moves.
        app.letGo(false);
        app.keepFiles(&.{"/usr/share"}, 1);
        try p.frame();
        try t.expectEqual(place, try p.onBar("file:1"));
        try t.expectEqualStrings("file:1", app.choices().pins[1]);
        try t.expectEqualStrings("buzz", app.favourites()[0]);
        try t.expectEqual(3, app.favourites().len);
        // Taken out of the hand elsewhere, all is as it was.
        app.lift(@import("links.zig").coming, .file, 0, 0);
        hold.move(app, folio);
        app.letGo(false);
        try p.wait(400);
        try t.expectEqual(4, app.pins().len);
        // Too many at once are turned down.
        var many: [13][]const u8 = undefined;
        for (&many) |*m| m.* = "/x";
        app.keepFiles(&many, 0);
        try q.did("tell Too many files");
        try t.expectEqual(4, app.pins().len);
    }
}

test "the panel: apps, workspaces, the desktop" {
    var q: Tried = undefined;
    try q.init(.{ .panel = .{ .side = .bottom, .memory_when = .always } });
    defer q.deinit();
    const p = &q.p;
    // Not running: it starts. In use: it goes away. Open: it comes to the front.
    try p.click(try p.onBar("buzz"));
    try q.did("start buzz");
    try p.click(try p.onBar("firefox"));
    try q.asked(.minimize, 1);
    try p.click(try p.onBar("folio"));
    try q.asked(.raise, 2);
    // What isn't kept on the panel is there while it is open.
    try p.click(try p.onBar("gimp"));
    try q.asked(.raise, 4);
    q.app.desk.drop(4);
    q.app.stir();
    try p.wait(400);
    try t.expectError(error.NotFound, p.sheets.get(.bar).?.h.handle("no"));
    try t.expect(q.app.bar.middleOf("gimp") == null);
    try p.click(try p.whereN(.bar, "space", 3));
    try q.asked(.go, 3);
    try p.click(try p.where(.bar, "desktop"));
    try q.asked(.show_desktop, 1);
    // The very corner of the screen is part of the first button.
    try p.click(.{ 0, 1079 });
    try q.asked(.go, 0);
    // All apps: the ring is beside the first app, and they open in the middle of the screen.
    const ring = try p.ring();
    try t.expectEqual(37, (try p.onBar("buzz"))[0] - ring[0]);
    try p.click(.{ ring[0], 1079 });
    try t.expectEqual(.launcher, q.app.open);
    const all = q.app.popRect();
    try t.expectEqual(q.app.screen[0] / 2, all.x + all.w / 2);
    try p.click(ring);
    try t.expectEqual(.none, q.app.open);
    // The right button's menu goes with the next click on the panel, which does nothing else. So does a
    // window, when nothing is where the click goes.
    const bare = [2]f32{ 500, 1060 };
    try t.expect(q.app.bar.at(bare[0]) == null);
    const buzz = try p.onBar("buzz");
    const did = q.app.did;
    for ([_][2]f32{ bare, buzz, try p.where(.bar, "memory") }) |at| {
        try p.secondary(at[0], at[1]);
        try t.expect(q.app.menu != null);
        try p.click(at);
        try t.expect(q.app.menu == null and q.app.open == .none);
        try p.click(try p.where(.bar, "memory"));
        try p.click(bare);
        try t.expectEqual(.none, q.app.open);
    }
    try q.did(did.slice());
    // One pop-up at a time, and a click beside it closes it.
    try p.click(try p.where(.bar, "memory"));
    try p.click(try p.where(.bar, "clock"));
    try t.expectEqual(.calendar, q.app.open);
    try p.click(try p.where(.pop, "after"));
    try t.expectEqual(1, q.app.calendar.month);
    try p.click(.{ 700, 300 });
    try t.expectEqual(.none, q.app.open);
    // Let go beside it: nothing.
    const c = try p.onBar("tally");
    const before = q.app.did;
    try p.press(c[0], c[1]);
    try p.release(c[0], c[1] - 300);
    try q.did(before.slice());
}

test "the calendar: by months, by years, a day, and back to today" {
    var q: Tried = undefined;
    try q.init(.{});
    defer q.deinit();
    const p = &q.p;
    const c = &q.app.calendar;
    try calendarFull(p);
    try t.expectEqual(clock.Day{ .year = 2027, .month = 1, .day = 6 }, c.day.?);
    // The wheel goes a month for each notch, and up is back.
    const over = try p.where(.pop, "month");
    try p.move(over[0], over[1]);
    hands.wheel(&q.app, .pop, 0, 240, 0);
    try p.wait(50);
    try t.expectEqual(2, c.month);
    hands.wheel(&q.app, .pop, 0, -120, 0);
    try p.wait(50);
    try t.expectEqual(1, c.month);
    try p.click(try p.where(.pop, "month"));
    try t.expectEqual(.months, c.shows);
    try p.click(try p.where(.pop, "before"));
    try t.expectEqual(-11, c.month);
    try p.click(try p.where(.pop, "month"));
    try t.expectEqual(.years, c.shows);
    // 2016 to 2027: the fourth is 2019. Then March.
    try p.click(try p.whereN(.pop, "part", 3));
    try t.expectEqual(.months, c.shows);
    try p.click(try p.whereN(.pop, "part", 2));
    try t.expect(c.shows == .days and c.month == -7 * 12 - 9);
    try p.click(try p.where(.pop, "today"));
    try t.expect(c.month == 0 and c.day == null and c.shows == .days);
    // It has an end, and nothing breaks there.
    for (0..250) |_| hands.wheel(&q.app, .pop, 0, 12000, 0);
    try p.wait(50);
    try t.expectEqual(2400, c.month);
    try p.click(try p.whereN(.pop, "clock", 1));
    try t.expect(q.app.open == .none);
    try q.did("start noon");
}

test "what is due: ticked off and taken back, put off, put away, and written down" {
    var q: Tried = undefined;
    try q.init(.{});
    defer q.deinit();
    const p = &q.p;
    const a = &q.app.agenda;
    // Without the program there is nothing of it, and with it a dot at the clock once something was missed.
    try calendar(p);
    try t.expectError(error.NotFound, p.where(.pop, "due add0"));
    const before = q.app.popRect().h;
    const clock_at = try p.where(.bar, "clock");
    try dueSaid(p, 0);
    try t.expect(q.app.popRect().h > before and a.missed());
    try p.wait(50);
    try t.expect(!std.meta.eql(clock_at, try p.where(.bar, "clock")));
    // Done, and not after all. Meanwhile the program says what is left, and the row stays where it was.
    try p.click(try p.whereN(.pop, "due ring", try dueKey(p, "bins")));
    try q.did("agenda --done");
    try t.expect(!a.missed() and a.items[0].done);
    try a.heard(&q.app, "until\t4000000000\ntodo\tmilk\t3\t4000000000\t0\tblue\tBuy milk\n");
    try p.wait(50);
    try t.expectEqual(2, a.items.len);
    try p.click(try p.whereN(.pop, "due ring", try dueKey(p, "bins")));
    try q.did("agenda --open");
    try t.expect(a.missed());
    // To tomorrow: it isn't today's any more.
    try p.click(try p.whereN(.pop, "due later", try dueKey(p, "milk")));
    // Nothing that can be pressed there touches another.
    {
        const h = &p.sheets.get(.pop).?.h;
        var b: [40]u8 = undefined;
        const sign = (try h.handle(try std.fmt.bufPrint(&b, "due later{x}", .{try dueKey(p, "milk")}))).rect;
        for (0..4) |i| {
            const r = (try h.handle(try std.fmt.bufPrint(&b, "due to{x}", .{i}))).rect;
            try t.expect(r.y >= sign.bottom() + 4);
        }
    }
    try p.click(try p.whereN(.pop, "due to", 2));
    try q.did("agenda --later");
    try t.expectEqual(1, a.items.len);
    try p.click(try p.whereN(.pop, "due away", try dueKey(p, "bins")));
    try q.did("agenda --hide");
    try t.expectEqual(0, a.items.len);
    // Written down with the keyboard; Escape leaves the field first, and then the calendar.
    try p.click(try p.where(.pop, "due add0"));
    try t.expect(q.app.field() == &a.field);
    try p.type_("feed the cat");
    try p.key(.enter);
    try q.did("agenda --add");
    try t.expect(a.adding and a.field.text().len == 0);
    try p.key(.escape);
    try t.expect(!a.adding and q.app.open == .calendar);
    try p.key(.escape);
    try t.expectEqual(.none, q.app.open);
    // What was ticked off is gone when it is opened again. A row opens its app.
    try dueSaid(p, 0);
    try calendar(p);
    try p.click(try p.whereN(.pop, "due ring", try dueKey(p, "milk")));
    try p.click(.{ 700, 300 });
    try calendar(p);
    try t.expectError(error.NotFound, dueKey(p, "milk"));
    try p.click(try p.whereN(.pop, "due", try dueKey(p, "dinner")));
    try t.expectEqual(.none, q.app.open);
    // (It isn't among the apps of these tests, and that is said too.)
    try q.did("tell Couldn’t open ryo-calendar");
}

test "what is due never makes the calendar higher than the screen, and the rest is counted" {
    for ([_][2]f32{ .{ 1280, 720 }, .{ 1024, 600 }, .{ 2560, 1440 } }) |screen| for ([_]prefs.Side{ .dock, .bottom }) |side| {
        var q: Tried = undefined;
        try q.init(.{ .panel = .{ .side = side } });
        defer q.deinit();
        q.app.screen = screen;
        try dueSaid(&q.p, 30);
        try calendar(&q.p);
        const r = q.app.popRect();
        try t.expect(r.y >= 0 and r.bottom() <= screen[1]);
        if (screen[1] < 1000) try q.p.click(try q.p.where(.pop, "due more0"));
        if (screen[1] < 1000) try q.did("tell Couldn’t open ryo-reminders");
    };
}

test "what ryo-agenda says is taken, and what can't be right is left out" {
    var q: Tried = undefined;
    try q.init(.{});
    defer q.deinit();
    const a = &q.app.agenda;
    try a.heard(&q.app, "until\t-5\ntodo\ta\t1\t2\t0\tplaid\tA\twith a tab\ntodo\t\t1\t2\t0\tblue\tNobody\ntodo\tb\tsoon\t2\t0\tblue\tB\nweather\tc\t1\t2\t0\tblue\tC\ntodo\td\t1\t2\t0\tblue\t\xff\ntodo\te\nmissed\tf\t9223372036854775807\t-9223372036854775808\t1\tblue\t\n");
    try t.expectEqual(2, a.items.len);
    try t.expect(a.items[0].tone == .grey and a.until == q.app.wall + 1);
    try t.expectEqualStrings("A\twith a tab", a.items[0].title);
    try calendar(&q.p);
    var all: std.Io.Writer.Allocating = .init(t.allocator);
    defer all.deinit();
    for (0..5000) |i| try all.writer.print("todo\t{d}\t1\t2\t0\tblue\tx\n", .{i});
    try a.heard(&q.app, all.written());
    try t.expectEqual(40, a.items.len);
}

test "ryo-agenda is told one thing after the other, and says then what is due" {
    const pf = zui.os.private_file;
    var q: Tried = undefined;
    try q.init(.{});
    defer q.deinit();
    const dir = try pf.testing_dir.make("glow-agenda");
    defer pf.testing_dir.removeTree(dir.slice()) catch {};
    const program = try sys.Path.join(&.{ dir.slice(), "ryo-agenda" });
    // What it was told goes into a file, and something due is there until it is done.
    try pf.replace(program.slice(),
        \\#!/bin/sh
        \\cd "$XDG_DATA_HOME" && echo "$@" >> log
        \\case $1 in
        \\--today) printf 'until\t4000000000\n'; [ -e done ] || printf 'missed\ta b\t7\t1700000000\t0\tblue\tBins\n';;
        \\--done) sleep 0.02; : > done;;
        \\--add) printf 'added\t1700000000\t1\n';;
        \\--later) exit 1;;
        \\esac
        \\
    );
    try t.expectEqual(0, std.os.linux.chmod(program.z(), 0o700));
    var b: [2][5000]u8 = undefined;
    const was = .{ q.app.env, q.app.live };
    defer q.app.env, q.app.live = was;
    q.app.env = .{ .block = &[_:null]?[*:0]const u8{ try std.fmt.bufPrintSentinel(&b[0], "PATH={s}:/usr/bin:/bin", .{dir.slice()}, 0), try std.fmt.bufPrintSentinel(&b[1], "XDG_DATA_HOME={s}", .{dir.slice()}, 0) } };
    q.app.live = true;
    const a = &q.app.agenda;
    a.folder = .init(q.app.env, "calendars", true);
    const Turn = struct {
        fn until(app: *App, items: usize) !void {
            for (0..3000) |_| {
                var other = false;
                _ = app.agenda.step(app, sys.monoNs(), &other);
                const x = &app.agenda;
                if (x.orders.items.len == 0 and !x.deed.runs() and !x.job.runs() and !x.stale and x.wait == 0 and x.items.len == items) return;
                sys.sleepNs(std.time.ns_per_ms);
            }
            return error.NeverSaid;
        }
    };
    try Turn.until(&q.app, 1);
    try t.expect(a.there and a.until == 4000000000);
    try q.p.click(try q.p.where(.bar, "clock"));
    try q.p.wait(300);
    try q.p.click(try q.p.whereN(.pop, "due ring", try dueKey(&q.p, "a b")));
    a.field.set(q.app.gpa, "milk tomorrow; rm -rf \"$HOME\"", 0);
    a.send(&q.app);
    try Turn.until(&q.app, 1);
    try t.expect(a.items[0].done and a.added.?.moment == 1700000000 and a.added.?.whole);
    // Closed and opened, it is gone.
    a.opened();
    try t.expectEqual(0, a.items.len);
    const log = try pf.readAlloc(t.allocator, (try sys.Path.join(&.{ dir.slice(), "log" })).z(), 4000, null);
    defer t.allocator.free(log);
    try t.expectEqualStrings("--today --plan\n--done a b 7\n--add milk tomorrow; rm -rf \"$HOME\"\n--today --plan\n", log);
    // A calendar that came from elsewhere.
    try sys.makePath((try sys.Path.join(&.{ dir.slice(), "calendars", "home" })).slice(), 0o700);
    sys.removeIfThere((try sys.Path.join(&.{ dir.slice(), "done" })).z()) catch {};
    try Turn.until(&q.app, 1);
}

test "with many apps nothing on the panel lies over something else" {
    var q: Tried = undefined;
    try q.init(.{ .panel = .{ .side = .bottom } });
    defer q.deinit();
    q.app.screen = .{ 1024, 700 };
    var most: usize = 0;
    for (0..60) |i| {
        var b: [16]u8 = undefined;
        try q.app.desk.take(@intCast(100 + i), 0, .{}, try std.fmt.bufPrint(&b, "Program {d}", .{i}), "x");
        q.app.stir();
        try q.p.wait(200);
        const h = &q.p.sheets.get(.bar).?.h;
        const bar = &q.app.bar;
        const end = bar.first + @as(f32, @floatFromInt(bar.fit)) * bar.cell + bar.apart(bar.fit);
        for ([_][]const u8{ "start", "memory", "space5" }) |name| if (h.handle(name)) |n| {
            try t.expect(n.rect.right() <= bar.first);
        } else |_| {};
        try t.expect((try h.handle("clock")).rect.x >= end);
        try t.expect(bar.fit >= most);
        most = bar.fit;
        try t.expect(q.app.bar.at(end + 1) == null);
    }
    // About as many as there is room for, 22 wide each.
    const bar = &q.app.bar;
    const room = (try q.p.sheets.get(.bar).?.h.handle("pin")).rect.x - bar.first - bar.apart(bar.fit);
    try t.expect(most < 60 and room - @as(f32, @floatFromInt(most)) * bar.cell < 22 + 12);
}

test "the dock: apps, all apps above it, and its own right click" {
    var q: Tried = undefined;
    try q.init(.{});
    defer q.deinit();
    const p = &q.p;
    const d = &q.app.dock;
    try p.wait(400);
    // Not running: it starts. In use: it goes away. Open: it comes to the front. Down to the very edge.
    const buzz = try p.onBar("buzz");
    try p.click(.{ buzz[0], 1079 });
    try q.did("start buzz");
    try p.click(try p.onBar("firefox"));
    try q.asked(.minimize, 1);
    // Icons have grown by now, and each click still means the one under the mouse, up to its top.
    try p.wait(400);
    try t.expect(d.k.value(p.now) > 0.49);
    for ([_][]const u8{ "folio", "tape", "steam", "folio" }, [_]u32{ 2, 3, 5, 2 }) |id, window| {
        const at = try p.onBar(id);
        try p.move(at[0], 1050);
        try p.wait(200);
        try p.click(.{ at[0], 1080 - d.shape.top() - 10 });
        try q.asked(.raise, window);
        try t.expectEqualStrings(id, q.app.bar.at(at[0]).?);
    }
    // One that isn't kept leaves with its window, and the rest closes up around the middle.
    const wide = d.shape.w;
    q.app.desk.drop(4);
    q.app.stir();
    try p.wait(700);
    try t.expect(q.app.bar.middleOf("gimp") == null);
    try t.expectEqual(wide - d.shape.cell, d.w.value(p.now));
    try t.expectEqual(960, d.shape.x + d.shape.w / 2);
    // All apps, in the middle, above the dock. It lies still meanwhile.
    const ring = try p.ring();
    try p.click(.{ ring[0], 1079 });
    try p.wait(400);
    const all = q.app.popRect();
    try t.expect(q.app.open == .launcher and all.x + all.w / 2 == 960 and all.bottom() < 1080 - d.shape.top());
    try t.expectEqual(0, d.k.value(p.now));
    try p.click(ring);
    try t.expectEqual(.none, q.app.open);
    // The right button on an app, and beside the apps.
    const folio = try p.onBar("folio");
    try p.move(folio[0], folio[1]);
    try p.secondary(folio[0], folio[1]);
    try p.click(try p.whereN(.menu, "item", 1));
    try t.expect(!app_mod.holds(q.app.pins(), "folio"));
    const bare = [2]f32{ d.shape.x + 3, 1040 };
    try p.move(bare[0], bare[1]);
    try p.secondary(bare[0], bare[1]);
    try p.click(try p.whereN(.menu, "item", q.app.menu.?.len - 1));
    try t.expectEqual(.hidden, q.app.choices().panel.dock.show);
}

test "the dock at a side of the screen: apps, names, all apps beside it, and its right click" {
    for ([_]prefs.Prefs.Panel.Dock.Edge{ .left, .right }) |edge| for ([_]@FieldType(prefs.Prefs.Panel.Dock, "show"){ .adaptive, .always }) |show| {
        var q: Tried = undefined;
        try q.init(.{ .panel = .{ .dock = .{ .edge = edge, .show = show } } });
        defer q.deinit();
        const p = &q.p;
        const d = &q.app.dock;
        const last: f32 = if (edge == .left) 0 else 1919;
        const inward: f32 = if (edge == .left) 1 else -1;
        try p.wait(400);
        // In the middle of the side, under the bar.
        try t.expectEqual((1080 + q.app.high()) / 2, d.shape.x + d.shape.w / 2);
        // From the top: those further down are further right in the list. Over the very edge too.
        const buzz = try p.onBar("buzz");
        const tally = try p.onBar("tally");
        try t.expect(buzz[0] == tally[0] and buzz[1] < tally[1]);
        try p.click(.{ last, buzz[1] });
        try q.did("start buzz");
        // Icons grow into the screen, and the click still means the one under the mouse.
        try p.wait(400);
        try t.expect(d.k.value(p.now) > 0.49);
        const folio = try p.onBar("folio");
        try p.move(last + inward * 20, folio[1]);
        try p.wait(200);
        try p.click(.{ last + inward * (d.shape.top() + 8), folio[1] });
        try q.asked(.raise, 2);
        try t.expectEqualStrings("folio", d.tip_of.slice());
        // Its menu stands beside it, at the height of its icon.
        try p.secondary(last + inward * 20, folio[1]);
        const shown = p.sheets.get(.menu).?.place;
        const from: f32 = @as(f32, @floatFromInt(shown.at[0])) + look.margin;
        const to: f32 = @as(f32, @floatFromInt(shown.at[0])) + @as(f32, @floatFromInt(shown.size[0])) - look.margin;
        try t.expectEqual(d.head() + 8, if (edge == .left) from else 1920 - to);
        try t.expect(@abs(@as(f32, @floatFromInt(shown.at[1])) + @as(f32, @floatFromInt(shown.size[1])) / 2 - folio[1]) <= 1);
        try p.key(.escape);
        // All apps open beside it.
        try p.click(try p.ring());
        try p.wait(400);
        const all = q.app.popRect();
        try t.expect(q.app.open == .launcher and all.y >= q.app.high() + look.gap and all.bottom() <= 1080 - look.gap);
        try t.expectEqual(d.shape.top() + look.gap, if (edge == .left) all.x else 1920 - all.right());
        try p.click(try p.ring());
        // One is taken along it to another place.
        try p.carry(try p.onBar("buzz"), try p.onBar("tally"));
        try t.expectEqualStrings("buzz", q.app.pins()[2]);
        try p.release(tally[0], tally[1]);
        try t.expectEqualStrings("buzz", q.app.choices().pins[2]);
        // Taken away from it: nothing changes.
        try p.carry(try p.onBar("buzz"), .{ 960, 600 });
        try t.expect(q.app.held.?.over == .nothing);
        try p.release(960, 600);
        try t.expectEqualStrings("buzz", q.app.choices().pins[2]);
    };
}

test "the dock makes way for a window, and the edge of the screen brings it back" {
    const Show = @TypeOf((prefs.Prefs{}).panel.dock.show);
    for ([_]Show{ .adaptive, .hidden, .always }) |show| {
        var q: Tried = undefined;
        try q.init(.{ .panel = .{ .dock = .{ .show = show } } });
        defer q.deinit();
        const p = &q.p;
        const d = &q.app.dock;
        // Only when it always stays does it keep windows that fill the screen off its place.
        try t.expectEqual(show == .always, d.zone(&q.app) > 0);
        p.covered = true;
        try p.move(900, 500);
        try p.wait(900);
        if (show == .always) {
            try t.expect(d.here and d.away.value(p.now) == 0);
            continue;
        }
        try t.expect(!d.seen(&q.app) and p.at(960, 1070) == null);
        // Close to it isn't enough: the very edge is.
        try p.move(960, 1060);
        try p.wait(200);
        try t.expect(!d.here);
        try p.move(960, 1079);
        try p.wait(600);
        try t.expect(d.here and d.away.value(p.now) == 0);
        const buzz = try p.onBar("buzz");
        try p.click(buzz);
        try q.did("start buzz");
        // A short slip off it does nothing; staying away does.
        try p.move(960, 700);
        try p.wait(200);
        try t.expect(d.here);
        try p.move(960, 1050);
        try p.wait(600);
        try t.expect(d.here);
        // Its menu holds it.
        try p.secondary(buzz[0], buzz[1]);
        try p.move(960, 700);
        try p.wait(900);
        try t.expect(q.app.menu != null and d.here);
        try p.key(.escape);
        try p.wait(280);
        try t.expect(!d.here);
        try p.wait(600);
        try t.expect(!d.seen(&q.app) and d.k.value(p.now) == 0);
        // Another size: it shows itself, then leaves.
        var c = q.app.choices().*;
        c.panel.dock.size = 56;
        q.app.store.set(c);
        q.app.stir();
        try p.wait(1000);
        try t.expect(d.here and d.shape.icon == 56);
        try p.wait(1200);
        try t.expect(!d.seen(&q.app));
        // The window goes: the adaptive one comes by itself.
        p.covered = false;
        try p.move(900, 500);
        try p.wait(700);
        try t.expectEqual(show == .adaptive, d.here);
    }
}

test "the dock on a small screen: smaller cells, then what has room" {
    var q: Tried = undefined;
    try q.init(.{});
    defer q.deinit();
    q.app.screen = .{ 1024, 700 };
    const d = &q.app.dock;
    for (0..60) |i| {
        var b: [16]u8 = undefined;
        try q.app.desk.take(@intCast(100 + i), 0, .{}, try std.fmt.bufPrint(&b, "Program {d}", .{i}), "x");
        if (i % 6 != 0) continue;
        q.app.stir();
        try q.p.move(300 + @as(f32, @floatFromInt(i)) * 7, 690);
        try q.p.wait(300);
        const g = d.parts(&q.app)[1];
        try t.expect(g.x >= 0 and g.right() <= 1024 and d.shape.fit * @as(usize, @intFromFloat(d.shape.cell)) < 1024);
        try t.expect(d.shape.icon <= d.shape.cell - 8);
    }
}

fn everyAgain(p: *Play) !void {
    p.app.stir();
    try p.click(try p.where(.pop, "every"));
    try p.wait(400);
}

test "the launcher: finding, keys, and closing one thing at a time" {
    var q: Tried = undefined;
    // Eight that are installed, and one that isn't.
    try q.init(.{ .pins = &.{ "buzz", "folio", "tally", "watchtower", "tape", "lull", "firefox", "ghost-kitty", "ryo-settings" } });
    defer q.deinit();
    const p = &q.p;
    try launcher(p);
    const l = &q.app.launcher;
    try t.expectEqual(26, l.found.items.len);
    // Names that begin so come first, then words in them that do.
    try p.type_("st");
    try t.expectEqualStrings("steam", q.app.apps.all[l.found.items[0]].id);
    try t.expectEqualStrings("com.obsproject.Studio", q.app.apps.all[l.found.items[1]].id);
    try t.expectEqual(6, l.found.items.len);
    // Then those that begin so by another word ("stone"), and last who has the letters only inside of one.
    try t.expectEqualStrings("folio", q.app.apps.all[l.found.items[2]].id);
    try t.expectEqualStrings("watchtower", q.app.apps.all[l.found.items[4]].id);
    try t.expectEqualStrings("systemsettings", q.app.apps.all[l.found.items[5]].id);
    // One of ours is found by the name that is seen and by its code name.
    for ([_][]const u8{ "text ed", "folio", "st" }) |w| {
        for (0..7) |_| try p.key(.backspace);
        try p.type_(w);
        try t.expectEqualStrings(if (w.len > 2) "folio" else "steam", q.app.apps.all[l.found.items[0]].id);
    }
    try p.key(.enter);
    try q.asked(.raise, 5);
    try t.expectEqual(.none, q.app.open);
    // It opens clean again.
    try launcher(p);
    try t.expectEqual(0, l.field.text().len);
    try t.expectEqual(null, l.pick);
    // Eight favourites, a row of six and one of two; below them the line that opens all apps.
    try p.key(.down);
    try t.expectEqual(0, l.pick);
    for ([_]struct { zui.input.Key, usize }{ .{ .right, 1 }, .{ .down, 7 }, .{ .down, 8 }, .{ .down, 8 }, .{ .up, 7 }, .{ .up, 1 }, .{ .right, 2 }, .{ .down, 7 } }) |step| {
        try p.key(step[0]);
        try t.expectEqual(step[1], l.pick);
    }
    try p.key(.enter);
    try q.did("start ghost-kitty");
    // All apps, in rows of three; the line leads back. It gets higher at once and stands where it stood.
    try launcher(p);
    const foot = l.card.bottom();
    const calm = l.card.h;
    for (0..3) |_| try p.key(.down);
    try p.key(.enter);
    try p.wait(400);
    try t.expect(l.every and l.card.h > calm + 100 and l.card.bottom() == foot);
    try p.key(.down);
    for ([_]struct { zui.input.Key, usize }{ .{ .down, 3 }, .{ .right, 4 }, .{ .page_down, 19 }, .{ .page_down, 25 }, .{ .page_down, 26 }, .{ .up, 25 }, .{ .up, 22 }, .{ .down, 25 }, .{ .down, 26 } }) |step| {
        try p.key(step[0]);
        try t.expectEqual(step[1], l.pick);
    }
    try p.key(.enter);
    try p.wait(400);
    try t.expect(!l.every and l.card.h == calm);
    // Typing finds in all apps, and nothing jumps; without words it is as before.
    try p.type_("st");
    try p.wait(300);
    try t.expectEqual(calm, l.card.h);
    for (0..2) |_| try p.key(.backspace);
    try t.expect(l.pick == null and !l.every);
    // One below the other they need more room: to the very end, and it is in sight.
    var c = q.app.choices().*;
    c.launcher = .list;
    q.app.store.set(c);
    try everyAgain(p);
    for (0..12) |_| try p.key(.page_down);
    try p.key(.up);
    try t.expectEqual(25, l.pick);
    try p.wait(400);
    try t.expectEqual(l.whole - 4 - l.area.h, l.to);
    const at = try p.inList(.all, "a5");
    try t.expect(l.area.contains(at[0], at[1]));
    try p.wheel(at[0], at[1], -100);
    try t.expectEqual(0, l.to);
    try p.click(try p.where(.pop, "every"));
    try p.wait(400);
    // Escape: the menu, what is open at the foot, then the launcher.
    const d = try p.inList(.favourites, "buzz");
    try p.secondary(d[0], d[1]);
    try t.expect(q.app.menu != null);
    try p.key(.escape);
    try t.expect(q.app.menu == null and q.app.open == .launcher);
    try p.click(try p.where(.pop, "me"));
    try t.expect(l.foot == .me);
    try p.key(.escape);
    try t.expect(l.foot == .none and q.app.open == .launcher);
    try p.key(.escape);
    try t.expectEqual(.none, q.app.open);
}

test "what turns it off: a button of its own in the bar at the top, or at the foot of the app menu" {
    for ([_]@FieldType(prefs.Prefs.Panel, "side"){ .dock, .bottom }) |side| {
        var q: Tried = undefined;
        try q.init(.{ .panel = .{ .side = side } });
        defer q.deinit();
        const p = &q.p;
        const l = &q.app.launcher;
        const top = side == .dock;
        if (!top) try launcher(p);
        const where: @import("view.zig").Kind = if (top) .bar else .pop;
        if (top) try t.expectError(error.NotFound, p.sheets.get(.bar).?.h.handle("start"));
        try p.click(try p.where(where, "power"));
        try t.expectEqual(@as(@TypeOf(q.app.open), if (top) .power else .launcher), q.app.open);
        const way = if (top) &q.app.way else &l.way;
        // The keys walk through the rows.
        for ([_]struct { zui.input.Key, usize }{ .{ .up, 4 }, .{ .down, 0 }, .{ .down, 1 } }) |step| {
            try p.key(step[0]);
            try t.expectEqual(step[1], way.*);
        }
        try p.key(.escape);
        try t.expect(l.foot == .none and (q.app.open == .none) == top);
        try p.click(try p.where(where, "power"));
        // It opens as if for the first time.
        try t.expectEqual(null, way.*);
        if (!top) {
            // Words close it.
            try p.type_("a");
            try t.expect(l.foot == .none);
            try p.click(try p.where(.pop, "power"));
        }
        try p.click(try p.whereN(.pop, "way", 1));
        try q.did("end sleep");
        try t.expect(q.app.ask == null and q.app.open == .none);
    }
}

test "the start menu finds what there is to do" {
    var q: Tried = undefined;
    try q.init(.{});
    defer q.deinit();
    const p = &q.p;
    const l = &q.app.launcher;
    // One letter is only for apps.
    try launcher(p);
    try p.type_("r");
    for (0..l.found.items.len) |i| try t.expectEqual(null, l.deedAt(i));
    // It is asked first, as from the corner.
    try p.type_("est");
    try t.expectEqualStrings("Restart", l.deedAt(0).?.name());
    try p.key(.enter);
    try t.expectEqual(.restart, q.app.ask.?.what);
    try t.expectEqual(.none, q.app.open);
    q.app.answer(false);
    try p.frame();
    // With the mouse; a page of the Settings.
    try launcher(p);
    try p.type_("displ");
    try p.click(try p.whereN(.pop, "deed", kit.hash("Displays")));
    try q.did("settings screen");
    try t.expectEqual(.none, q.app.open);
    // Without the Settings there are no pages of it.
    q.app.settings_at = null;
    try launcher(p);
    try p.type_("displ");
    for (0..l.found.items.len) |i| try t.expectEqual(null, l.deedAt(i));
}

test "a surface of the panel shows all of what changes, also one that is drawn smaller than the rest" {
    const Sheet = @import("sheet.zig").Sheet;
    const surface = zui.surface;
    var q: Tried = undefined;
    try q.init(.{});
    defer q.deinit();
    q.app.power(.off);
    try q.p.frame();

    // What the scenes above draw goes around sheet.zig. This is sheet.zig itself, with a window program that is played.
    var comp: surface.testing.Compositor = .{};
    const conn = try comp.start();
    var display: surface.Display = undefined;
    try display.initConn(conn);
    var cache: zui.text.GlyphCache = try .init(t.allocator, .{});
    defer cache.deinit();
    var renderer: zui.text.Renderer = .{ .fonts = &q.fonts, .cache = &cache };
    {
        defer comp.join() catch {};
        defer display.deinit();
        var loop: surface.Loop = .init(&display.conn);
        const want = view_mod.wanted(&q.app, &q.fonts, .ask).?;
        var s: Sheet = undefined;
        try s.init(t.allocator, &display, &q.fonts, 0, .ask, want.what, want.place, &q.app, true, q.app.screen);
        defer s.deinit(&display);
        const Step = struct {
            fn all(c: *surface.testing.Compositor, d: *surface.Display, sheet: *Sheet, app: *App, r: *zui.text.Renderer, l: *surface.Loop) !void {
                // Its movements are over long before.
                for (0..40) |i| {
                    try c.sync(&d.conn);
                    while (try d.next()) |msg| {
                        _ = try d.handle(msg);
                        _ = try sheet.layer.handle(msg);
                    }
                    try sheet.step(app, &d.conn, r, l, zui.os.sys.monoNs() + i * 100 * std.time.ns_per_ms);
                }
                try c.sync(&d.conn);
            }
            fn dots(c: *surface.testing.Compositor, id: u32) ![]u32 {
                const size = c.bufferSize(id).?;
                const out = try t.allocator.alloc(u32, @intCast(size[0] * size[1]));
                for (out, 0..) |*o, i| o.* = c.pixel(id, i % @as(usize, @intCast(size[0])), i / @as(usize, @intCast(size[0]))).?;
                return out;
            }
        };
        try Step.all(&comp, &display, &s, &q.app, &renderer, &loop);
        const first = try Step.dots(&comp, s.id());
        defer t.allocator.free(first);
        // The ring goes to one answer and then to the other, a part of the surface each time. There are two buffers in
        // turn, and each is drawn whole the first time. One more whole one in between, and the second ring comes to that
        // which has the first.
        try q.p.key(.tab);
        try Step.all(&comp, &display, &s, &q.app, &renderer, &loop);
        const there = try Step.dots(&comp, s.id());
        defer t.allocator.free(there);
        try t.expect(!std.mem.eql(u32, first, there));
        s.layer.surface.damageAll();
        try Step.all(&comp, &display, &s, &q.app, &renderer, &loop);
        try q.p.key(.tab);
        try Step.all(&comp, &display, &s, &q.app, &renderer, &loop);
        const part = try Step.dots(&comp, s.id());
        defer t.allocator.free(part);
        s.layer.surface.damageAll();
        try Step.all(&comp, &display, &s, &q.app, &renderer, &loop);
        const whole = try Step.dots(&comp, s.id());
        defer t.allocator.free(whole);
        try t.expect(std.mem.eql(u32, whole, part));
        // Its shadow has the same room on both sides.
        const size = comp.bufferSize(s.id()).?;
        const w: usize = @intCast(size[0]);
        const row = first[@as(usize, @intCast(@divTrunc(size[1], 2))) * w ..][0..w];
        for (row[0 .. w / 2], 0..) |dot, i| try t.expectApproxEqAbs(@as(f32, @floatFromInt(dot >> 24)), @as(f32, @floatFromInt(row[w - 1 - i] >> 24)), 40);
    }
    try t.expectEqual(0, comp.problem_count);
}

test "restart: asked first, every window may answer, and nothing is forced" {
    var q: Tried = undefined;
    try q.init(.{});
    defer q.deinit();
    const p = &q.p;
    const e = &q.app.end;
    const windows = q.app.desk.windows.items.len;
    // No is no, by the mouse and by both keys.
    q.app.power(.restart);
    try p.frame();
    try p.click(try p.where(.ask, "no"));
    try t.expect(q.app.ask == null and e.way == null);
    q.app.power(.off);
    try p.frame();
    try p.key(.escape);
    try t.expect(q.app.ask == null);
    q.app.power(.off);
    try p.frame();
    try p.type_("words mean nothing here");
    try t.expectEqual(0, q.app.ask.?.secret.len);
    try p.key(.tab);
    try p.key(.enter);
    try t.expect(q.app.ask == null and e.way == null);
    // Something must be done first: neither the key nor the mouse says yes.
    q.app.power(.restart);
    e.busy = .of("pacman isn’t done yet: x");
    q.app.stir();
    try p.frame();
    try p.key(.enter);
    try p.click(try p.where(.ask, "go"));
    try t.expect(q.app.ask != null and e.way == null);
    e.busy = .{};
    // Yes: they are asked to close, and it waits for them.
    try p.key(.enter);
    try q.asked(.close, @intCast(windows));
    try t.expect(e.way == .restart and !e.seen);
    try p.frame();
    try t.expect(p.sheets.get(.ask) == null);
    try p.wait(1600);
    try t.expect(e.seen and p.sheets.get(.ask) != null);
    // The one in use is the one that asks; when it is gone, the next comes to the front.
    try t.expectEqual(q.app.desk.active().?.number, e.front);
    q.app.desk.drop(e.front);
    try p.frame();
    try q.asked(.raise, e.front);
    // Kept open: it is all as it was.
    try p.click(try p.where(.ask, "no"));
    try t.expect(e.way == null and p.sheets.get(.ask) == null);
    try p.wait(200000);
    try t.expect(e.way == null);
    // Waited for as long as it takes, and then it goes by itself.
    q.app.power(.restart);
    try p.frame();
    try p.key(.enter);
    try p.wait(200000);
    try t.expect(e.doing != .go);
    while (q.app.desk.windows.items.len > 0) {
        try t.expect(e.doing != .go);
        q.app.desk.drop(q.app.desk.windows.items[0].number);
        try p.frame();
    }
    try q.did("end restart");
    // It can't be: that is said in the middle, with the keys, and either key puts it away.
    for ([_]zui.input.Key{ .enter, .escape }) |k| {
        e.* = .{ .way = .restart, .seen = true, .failed = .of("Access denied") };
        q.app.stir();
        try p.frame();
        const at = @import("question.zig").place(&q.app, p.fonts).?;
        try t.expect(@abs(at.x + at.w / 2 - q.app.screen[0] / 2) < 1 and at.bottom() < q.app.screen[1] * 0.7);
        try p.key(k);
        try t.expect(e.way == null and e.failed.len == 0 and p.sheets.get(.ask) == null);
    }
    // With nothing open there is nothing to wait for.
    e.* = .{};
    q.app.power(.leave);
    try p.frame();
    try p.key(.enter);
    try q.asked(.leave, 0);
}

test "an app that hangs: one is asked once, nothing ends by itself, and the question goes when it wakes up" {
    var q: Tried = undefined;
    try q.init(.{});
    defer q.deinit();
    const p = &q.p;
    try hangs(p, 1, true);
    try t.expect(q.app.ask.?.what == .stuck and q.app.ask.?.number == 1);
    // Typed for another window: that ends nothing.
    q.app.desk.asked = .{};
    try p.type_("a");
    try p.key(.enter);
    try t.expect(q.app.ask == null and q.app.desk.asked.what == .none);
    // They wait. Another one that hangs is another question.
    try hangs(p, 1, true);
    try t.expect(q.app.ask == null);
    try hangs(p, 2, true);
    try t.expectEqual(2, q.app.ask.?.number);
    // It woke up.
    try hangs(p, 2, false);
    try t.expect(q.app.ask == null and p.sheets.get(.ask) == null);
    // The X once more, after it woke up and hangs again.
    try hangs(p, 1, false);
    try hangs(p, 1, true);
    try p.click(try p.where(.ask, "go"));
    try q.asked(.end, 1);
    try t.expect(q.app.ask == null);
    try hangs(p, 2, true);
    q.app.desk.drop(2);
    try p.frame();
    try t.expect(q.app.ask == null);
}

test "the menu behind the name: with the keys and the mouse, and only what there is" {
    var q: Tried = undefined;
    try q.init(.{ .panel = .{ .side = .bottom } });
    defer q.deinit();
    const p = &q.p;
    const l = &q.app.launcher;
    l.who = .{ .login = .of("maximilian"), .name = .of("Maximilian Alexander von der Heidenreich zu Hohenstein"), .sudo = true };
    try launcher(p);
    try p.click(try p.where(.pop, "me"));
    try t.expect(l.foot == .me);
    // The other one closes it, and none lies over the other.
    try p.click(try p.where(.pop, "power"));
    try t.expect(l.foot == .power);
    try p.click(try p.where(.pop, "me"));
    try p.key(.down);
    try t.expectEqual(0, l.way);
    try p.key(.enter);
    try q.did("settings users");
    try launcher(p);
    try p.click(try p.where(.pop, "me"));
    try p.key(.escape);
    try t.expect(l.foot == .none and q.app.open == .launcher);
    q.app.settings_at = null;
    try p.click(try p.where(.pop, "me"));
    try p.key(.up);
    try t.expectEqual(null, l.way);
    try p.key(.enter);
    try t.expect(l.foot == .me and q.app.open == .launcher);
}

test "a pinned folder opens in Files, and the menu is closed" {
    var q: Tried = undefined;
    try q.init(.{});
    defer q.deinit();
    try pinnedFolders(&q.p);
    try q.p.click(try q.p.whereN(.pop, "pin", 1));
    try q.p.wait(300);
    try q.did("open /a");
    try t.expect(q.app.open == .none);
}

test "the power menu: to lock the screen is asked of the login service, at once" {
    var q: Tried = undefined;
    try q.init(.{});
    defer q.deinit();
    try power(&q.p);
    try q.p.click(try q.p.whereN(.pop, "way", 0));
    try t.expectEqualStrings("end lock", q.app.did.slice());
    try t.expect(q.app.ask == null and q.app.open == .none);
}

test "a computer that can't sleep offers it nowhere" {
    var q: Tried = undefined;
    try q.init(.{});
    defer q.deinit();
    const p = &q.p;
    try power(p);
    const l = &q.app.launcher;
    // The keys are on the last row when the answer comes.
    try p.key(.up);
    try t.expectEqual(4, q.app.way);
    q.app.end.sleeps.can = false;
    q.app.stir();
    try p.frame();
    try t.expectError(error.NotFound, p.sheets.get(.pop).?.h.handle("way4"));
    try p.key(.up);
    try t.expectEqual(3, q.app.way);
    try p.click(try p.whereN(.pop, "way", 1));
    try q.did("power restart");
    q.app.answer(false);
    for ([_]bool{ false, true }) |can| {
        q.app.end.sleeps.can = can;
        try launcher(p);
        try p.type_("sleep");
        try p.frame();
        var seen = false;
        for (0..l.found.items.len) |i| if (l.deedAt(i)) |d| {
            seen = seen or d == .way and d.way == .sleep;
        };
        try t.expectEqual(can, seen);
        q.app.close();
        try p.frame();
    }
}

test "what went wrong is said as it is, and only a wrong password counts" {
    var q: Tried = undefined;
    try q.init(.{});
    defer q.deinit();
    const p = &q.p;
    try ask(p);
    const a = q.app.ask.?;
    var b: [600]u8 = undefined;
    const asks = @import("question.zig");
    for (0..3) |_| for ([_]struct { fault.Heard, []const u8 }{
        .{ .{ .fault = .unchecked }, "Couldn’t check the password" },
        .{ .{ .fault = .denied }, "You can’t use sudo" },
        .{ .{ .fault = .locked, .why = "Try again in 9 minutes." }, "Account locked" },
        .{ .{}, "Couldn’t open Editor with a long name" },
    }) |c| {
        a.failed(c[0], p.now);
        try p.frame();
        const now = asks.now(&q.app, &b).?;
        try t.expectEqualStrings(c[1], now.wrong.?);
        try t.expectEqualStrings(c[0].why, now.then);
        // It still says what it is for.
        try t.expectEqualStrings("Open with sudo", now.yes.?);
        try t.expect(!now.bad and a.tries == 0 and a.until == 0 and a.secret.len == 0);
        try p.type_("x");
        try t.expect(asks.now(&q.app, &b).?.wrong == null);
    };
    q.app.answer(false);
    // A network that doesn't answer: the password stays as it is.
    q.app.joined("Maple", .{ .fault = .password });
    try p.frame();
    try p.type_("may be right");
    q.app.joined("Maple", .{ .why = "It didn’t answer in time." });
    try p.frame();
    const now = asks.now(&q.app, &b).?;
    try t.expectEqualStrings("Couldn’t connect", now.wrong.?);
    try t.expectEqualStrings("It didn’t answer in time.", now.then);
    try t.expect(!now.bad and now.ready and !q.app.ask.?.all and q.app.ask.?.secret.len == 12);
    // The program for it can't even start: "Connecting" doesn't stay for ever.
    const env = q.app.env;
    const nowhere = [_:null]?[*:0]const u8{"PATH=/nowhere"};
    q.app.env = .{ .block = &nowhere };
    q.app.live = true;
    defer {
        q.app.env = env;
        q.app.live = false;
    }
    try p.key(.enter);
    try t.expectEqual(.trying, q.app.ask.?.state);
    q.app.internet.step(&q.app, q.app.time, false);
    try t.expect(q.app.ask.?.state == .wrong and q.app.ask.?.fault == .broken);
}

test "five wrong passwords: it waits, and says how long" {
    var q: Tried = undefined;
    try q.init(.{});
    defer q.deinit();
    const p = &q.p;
    try ask(p);
    const a = q.app.ask.?;
    for (0..4) |_| {
        a.refused(p.now);
        try t.expect(a.state == .wrong and a.until == 0 and a.secret.len == 0);
        try p.type_("x");
        try t.expectEqual(.waits, a.state);
        try p.click(try p.where(.ask, "eye"));
        try t.expect(a.shown);
    }
    a.refused(p.now);
    try t.expect(a.until != 0 and !a.shown);
    try p.frame();
    try t.expectEqual(10, a.left);
    try p.type_("x");
    try p.key(.enter);
    try t.expect(a.secret.len == 0 and a.state == .wrong);
    try p.wait(4100);
    try t.expectEqual(6, a.left);
    try p.wait(6000);
    try t.expect(a.until == 0 and a.state == .waits);
    try p.type_("x");
    try t.expectEqual(1, a.secret.len);
    try p.key(.enter);
    try t.expectEqual(.trying, a.state);
}

test "the right button: favourites, the panel, sudo" {
    var q: Tried = undefined;
    try q.init(.{ .panel = .{ .side = .bottom } });
    defer q.deinit();
    const p = &q.p;
    try everyApp(p);
    const c = try p.inList(.all, "org.kde.ark");
    try p.secondary(c[0], c[1]);
    try p.click(try p.whereN(.menu, "item", 3));
    try t.expect(app_mod.holds(q.app.pins(), "org.kde.ark"));
    // It isn't a favourite because of that.
    try t.expect(!app_mod.holds(q.app.favourites(), "org.kde.ark"));
    try p.wait(200);
    _ = try p.onBar("org.kde.ark");
    try p.secondary(c[0], c[1]);
    try p.click(try p.whereN(.menu, "item", 2));
    try t.expect(app_mod.holds(q.app.favourites(), "org.kde.ark"));
    try t.expectEqual(.launcher, q.app.open);
    // A Flatpak can't have more rights: nothing happens.
    try p.wait(300);
    q.app.launcher.scrollTo(0);
    try p.type_("flat");
    const f = try p.inList(.all, "flat");
    try p.secondary(f[0], f[1]);
    try p.click(try p.whereN(.menu, "item", 1));
    try t.expect(q.app.ask == null and q.app.menu != null);
    try p.key(.escape);
    try p.key(.escape);
    // The question: without a password there is nothing to try.
    try everyApp(p);
    const g = try p.inList(.all, "gimp");
    try p.secondary(g[0], g[1]);
    try p.click(try p.whereN(.menu, "item", 1));
    try t.expect(q.app.ask != null and q.app.open == .none);
    try p.key(.enter);
    try t.expectEqual(.waits, q.app.ask.?.state);
    try p.type_("abc");
    try p.key(.backspace);
    try t.expectEqual(2, q.app.ask.?.secret.len);
    try p.click(try p.where(.ask, "go"));
    try t.expectEqual(.trying, q.app.ask.?.state);
    // Nothing more goes in meanwhile, but it can be closed.
    try p.type_("x");
    try t.expectEqual(2, q.app.ask.?.secret.len);
    try p.click(try p.where(.ask, "no"));
    try t.expect(q.app.ask == null);
    // On the panel.
    const h = try p.onBar("folio");
    try p.secondary(h[0], h[1]);
    try p.click(try p.whereN(.menu, "item", 1));
    try t.expect(!app_mod.holds(q.app.pins(), "folio"));
    try p.wait(300);
    const i = try p.onBar("folio");
    try p.secondary(i[0], i[1]);
    try p.click(try p.whereN(.menu, "item", q.app.menu.?.len - 1));
    try q.asked(.close, 2);
    // A program nobody knows can only be moved and closed; beside the apps there is the monitor.
    try q.app.desk.take(50, 0, .{}, "Strange", "x");
    q.app.stir();
    try p.wait(200);
    const s = try p.onBar("Strange");
    try p.secondary(s[0], s[1]);
    const strange = &q.app.menu.?;
    try t.expectEqual(2, strange.len);
    try t.expect(strange.items[0].deed == .move and strange.items[1].deed == .close);
    try p.secondary(1500, 1060);
    try p.click(try p.whereN(.menu, "item", 0));
    try q.did("start watchtower");
}

test "an app in the hand" {
    for ([_]prefs.Side{ .dock, .bottom }) |side| try inTheHand(side);
}
fn inTheHand(side: prefs.Side) !void {
    var q: Tried = undefined;
    try q.init(.{ .panel = .{ .side = side } });
    defer q.deinit();
    const p = &q.p;
    // Along the panel.
    try p.carry(try p.onBar("buzz"), try p.onBar("tally"));
    try t.expect(q.app.held != null);
    try t.expectEqualStrings("buzz", q.app.pins()[2]);
    // Nothing is kept until it is let go.
    try t.expectEqualStrings("buzz", q.app.choices().pins[0]);
    const at = try p.onBar("lull");
    try p.move(at[0], at[1]);
    try p.release(at[0], at[1]);
    try t.expect(q.app.held == null);
    try t.expectEqualStrings("buzz", q.app.choices().pins[4]);
    // What was a favourite because it was on the panel stays one.
    try t.expectEqual((prefs.Prefs{}).pins.len, q.app.favourites().len);
    // Taken back with Escape, or let go over nothing: as it was.
    try p.carry(try p.onBar("buzz"), try p.onBar("folio"));
    try p.key(.escape);
    try p.release(at[0], at[1]);
    try t.expectEqualStrings("buzz", q.app.choices().pins[4]);
    try p.wait(300);
    try p.carry(try p.onBar("buzz"), .{ 400, 300 });
    try p.release(400, 300);
    try t.expectEqualStrings("buzz", q.app.choices().pins[4]);
    // Out of all apps into the favourites, which come while something is in the hand.
    try everyApp(p);
    const n = q.app.favourites().len;
    try t.expectEqual(0, q.app.launcher.shelf.h);
    const from = try p.inList(.all, "gimp");
    try p.carry(from, .{ from[0] + 40, from[1] });
    // Something else changes the settings meanwhile: what is in the hand stays.
    var c = q.app.choices().*;
    c.panel.seconds = false;
    q.app.store.set(c);
    q.app.stir();
    try p.wait(300);
    const second = try p.inList(.favourites, q.app.favourites()[1]);
    try p.move(second[0], second[1]);
    try p.release(second[0], second[1]);
    try t.expectEqual(n + 1, q.app.favourites().len);
    try t.expectEqualStrings("gimp", q.app.favourites()[1]);
    try p.wait(400);
    try t.expectEqual(0, q.app.launcher.shelf.h);
    // Onto the panel: the launcher stays open.
    try everyAgain(p);
    try p.carry(try p.inList(.favourites, "gimp"), try p.onBar("folio"));
    const over = try p.onBar("gimp");
    try p.release(over[0], over[1]);
    try t.expect(app_mod.holds(q.app.choices().pins, "gimp"));
    try t.expect(app_mod.holds(q.app.favourites(), "gimp"));
    try t.expectEqual(.launcher, q.app.open);
    // Out of the favourites, let go beside them.
    try p.wait(300);
    try p.carry(try p.inList(.favourites, "gimp"), .{ q.app.launcher.area.x + 60, q.app.launcher.area.bottom() - 20 });
    try p.release(q.app.launcher.area.x + 60, q.app.launcher.area.bottom() - 20);
    try t.expect(!app_mod.holds(q.app.favourites(), "gimp"));
    // Its window closes while it is in the hand: it still can be let go.
    const g = try p.onBar("gimp");
    try p.carry(g, .{ 500, 400 });
    q.app.desk.drop(4);
    q.app.stir();
    try p.wait(400);
    try p.release(500, 400);
    try t.expect(q.app.held == null);
    // A small move is a click.
    try everyApp(p);
    const k = try p.inList(.all, "org.kde.ark");
    try p.press(k[0], k[1]);
    try p.move(k[0] + 3, k[1] + 3);
    try p.release(k[0] + 3, k[1] + 3);
    try q.did("start org.kde.ark");
}

test "the dock goes while an app of it is in the hand: it is let go, and the next one can be taken" {
    var q: Tried = undefined;
    try q.init(.{ .panel = .{ .side = .dock } });
    defer q.deinit();
    const p = &q.p;
    const order = try t.allocator.dupe([]const u8, q.app.choices().pins);
    defer t.allocator.free(order);
    try p.carry(try p.onBar("tally"), .{ 500, 400 });
    try t.expect(q.app.held != null);
    for ([_]bool{ false, true }) |on| {
        var c = q.app.choices().*;
        c.panel.dock.on = on;
        q.app.store.set(c);
        q.app.stir();
        try p.wait(600);
        try t.expect(q.app.held == null);
    }
    // Before "tally" in the row: that would be there twice.
    const at = try p.onBar("buzz");
    try p.press(at[0], at[1]);
    try p.release(at[0], at[1]);
    for (order, q.app.choices().pins) |a, b| try t.expectEqualStrings(a, b);
}

test "a folder: held over another app, named, opened, filled, and gone when one is left" {
    for ([_]@FieldType(prefs.Prefs, "launcher"){ .grid, .list }) |how| try folderByHand(how);
}
fn folderByHand(how: @FieldType(prefs.Prefs, "launcher")) !void {
    var q: Tried = undefined;
    try q.init(.{ .launcher = how, .favourites = &.{ "buzz", "folio", "tape", "lull", "firefox" } });
    defer q.deinit();
    const p = &q.p;
    const l = &q.app.launcher;
    try launcher(p);
    // On the way across nothing makes way, and nothing is aimed at.
    const tape = try p.inList(.favourites, "tape");
    try p.carry(try p.inList(.favourites, "lull"), tape);
    try t.expect(q.app.held.?.onto.len == 0);
    try t.expectEqualDeep(tape, try p.inList(.favourites, "tape"));
    try p.wait(400);
    try t.expectEqualStrings("tape", q.app.held.?.onto.slice());
    try t.expectEqualDeep(tape, try p.inList(.favourites, "tape"));
    // Away again: it is no longer meant. Then back.
    const buzz = try p.inList(.favourites, "buzz");
    try p.move(buzz[0], buzz[1] - 26);
    try t.expect(q.app.held.?.onto.len == 0);
    try p.move(tape[0], tape[1]);
    try p.wait(400);
    const back_at = try p.inList(.favourites, "tape");
    try p.move(back_at[0], back_at[1]);
    try p.wait(400);
    try p.release(back_at[0], back_at[1]);
    try p.wait(500);
    // Its name comes from what the two are, and can be written over at once.
    try t.expectEqual(1, q.app.choices().folders.len);
    const kept: app_mod.Name = .of(q.app.choices().folders[0].id);
    const id = kept.slice();
    try t.expectEqualStrings("Media", q.app.choices().folders[0].name);
    try t.expect(l.fold.naming);
    try p.type_("Films and much more than can stand there");
    try p.key(.enter);
    try t.expectEqualStrings("Films and much more than", q.app.choices().folders[0].name);
    try t.expect(l.fold.open() and !l.fold.naming and l.field.text().len == 0);
    try t.expectEqual(4, q.app.favourites().len);
    // Escape closes the folder, and only it.
    try p.key(.escape);
    try p.wait(300);
    try t.expect(l.fold.id.len == 0 and q.app.open == .launcher);
    // Another one is laid in; no name is asked for.
    try p.carry(try p.inList(.favourites, "folio"), try p.inList(.favourites, id));
    try p.wait(400);
    const there_ = try p.inList(.favourites, id);
    try p.move(there_[0], there_[1]);
    try p.wait(400);
    try p.release(there_[0], there_[1]);
    try p.wait(300);
    try t.expectEqual(3, q.app.choices().folders[0].apps.len);
    try t.expect(l.fold.id.len == 0);
    // Out of it again, by hand: beside the folder it closes, and the others make way.
    try p.click(try p.inList(.favourites, q.app.choices().folders[0].id));
    try p.wait(500);
    try t.expect(l.fold.open());
    const from = try p.inList(.folder, "folio");
    try p.carry(from, .{ from[0] + 10, from[1] + 10 });
    try p.wait(400);
    try t.expect(l.fold.open() and q.app.held.?.over == .within);
    const first: [2]f32 = .{ l.shelf_grid.x + 4, l.shelf_grid.y + 4 };
    try p.move(first[0], first[1]);
    try p.wait(600);
    try t.expect(!l.fold.open());
    try t.expectEqualStrings("folio", q.app.favourites()[0]);
    try p.release(first[0], first[1]);
    try t.expectEqualStrings("folio", q.app.choices().favourites.?[0]);
    try t.expectEqual(2, q.app.choices().folders[0].apps.len);
    // By the menu: of two one is left, and that needs no folder.
    try p.wait(300);
    try p.click(try p.inList(.favourites, q.app.choices().folders[0].id));
    try p.wait(500);
    const lull = try p.inList(.folder, "lull");
    try p.secondary(lull[0], lull[1]);
    for (0..q.app.menu.?.len) |i| if (q.app.menu.?.items[i].deed == .out) break try p.click(try p.whereN(.menu, "item", i));
    try p.wait(400);
    try t.expectEqual(0, q.app.choices().folders.len);
    try t.expect(l.fold.id.len == 0);
    const now = q.app.favourites();
    try t.expectEqual(5, now.len);
    try t.expectEqual(app_mod.placeOf(now, "tape").? + 1, app_mod.placeOf(now, "lull").?);
}

test "a folder with the keys, its menu, and what may not happen to it" {
    var q: Tried = undefined;
    try q.init(with_folders);
    defer q.deinit();
    const p = &q.p;
    const l = &q.app.launcher;
    try launcher(p);
    // It counts as one of the favourites for the keys, and Enter opens it.
    try p.key(.down);
    for (0..5) |_| try p.key(.right);
    try p.key(.enter);
    try p.wait(500);
    try t.expectEqualStrings("folder:2", l.fold.id.slice());
    try p.key(.right);
    try p.key(.right);
    try t.expectEqual(1, l.fold.pick.?);
    try p.key(.down);
    try t.expectEqual(4, l.fold.pick.?);
    try p.key(.enter);
    try q.did("go gimp");
    try t.expect(q.app.open == .none and l.fold.id.len == 0);
    // To write looks for an app, also from inside.
    try openFolder(p);
    try p.type_("ta");
    try t.expect(!l.fold.open());
    try t.expectEqualStrings("ta", l.field.text());
    // An app in a folder is a favourite: the menu says so, and takes it out of both.
    q.app.close();
    try p.wait(200);
    try openFolder(p);
    const noon = try p.inList(.folder, "noon");
    try p.secondary(noon[0], noon[1]);
    try t.expectEqualStrings("Remove from favourites", q.app.menu.?.items[2].words);
    try p.click(try p.whereN(.menu, "item", 2));
    try t.expect(!q.app.isFavourite("noon"));
    try t.expectEqual(4, q.app.choices().folders[1].apps.len);
    // A name that is being written counts when one presses beside it.
    try p.wait(300);
    l.fold.show(&q.app, "folder:1", true);
    try p.wait(500);
    try p.type_("Evening");
    try p.click(.{ l.area.x + 40, l.area.y + 60 });
    try p.wait(400);
    try t.expectEqualStrings("Evening", q.app.choices().folders[0].name);
    // Without one it is called what its apps are.
    l.fold.show(&q.app, "folder:1", true);
    try p.wait(500);
    try p.key(.backspace);
    try t.expectEqualStrings("", l.fold.field.text());
    try p.key(.enter);
    try t.expectEqualStrings("Media", q.app.choices().folders[0].name);
    try p.key(.escape);
    try p.wait(400);
    try p.click(try p.inList(.favourites, "folder:2"));
    try p.wait(500);
    // A press beside it closes it, and starts nothing.
    try p.wait(300);
    const did = q.app.did;
    try p.click(.{ l.area.x + 40, l.area.y + 60 });
    try p.wait(300);
    try t.expect(l.fold.id.len == 0 and q.app.open == .launcher);
    try t.expectEqualStrings(did.slice(), q.app.did.slice());
    // In the hand it goes to another place, never into another folder, onto the panel, or away.
    try p.carry(try p.inList(.favourites, "folder:1"), try p.inList(.favourites, "folder:2"));
    try p.wait(400);
    try t.expect(q.app.held.?.onto.len == 0 and q.app.held.?.over == .favourites);
    const bar = try p.onBar("tally");
    try p.move(bar[0], bar[1]);
    try p.wait(200);
    try p.release(bar[0], bar[1]);
    try t.expect(!app_mod.holds(q.app.choices().pins, "folder:1"));
    try p.carry(try p.inList(.favourites, "folder:1"), .{ l.area.x + 60, l.area.bottom() - 20 });
    try p.wait(200);
    try p.release(l.area.x + 60, l.area.bottom() - 20);
    try t.expect(app_mod.holds(q.app.favourites(), "folder:1"));
    // Taken apart: its apps stand where it was.
    const c = try p.inList(.favourites, "folder:1");
    try p.secondary(c[0], c[1]);
    try p.click(try p.whereN(.menu, "item", 2));
    try p.wait(300);
    try t.expectEqual(1, q.app.choices().folders.len);
    try t.expectEqual(app_mod.placeOf(q.app.favourites(), "tape").? + 1, app_mod.placeOf(q.app.favourites(), "lull").?);
    // Of a folder whose apps are all gone nothing is shown, and nothing breaks.
    var n = q.app.choices().*;
    n.folders = &.{.{ .id = "folder:9", .name = "Old", .apps = &.{ "gone", "too" } }};
    n.favourites = &.{ "buzz", "folder:9", "folder:7", "tape" };
    q.app.store.set(n);
    q.app.stir();
    try p.wait(300);
    try t.expectError(error.NotFound, p.inList(.favourites, "folder:9"));
}

test "what opens hangs at the panel it came from, so it grows away from it and nothing jumps" {
    for ([_]prefs.Prefs.Panel{ .{ .memory_when = .always }, .{ .side = .bottom, .memory_when = .always } }) |panel| {
        var q: Tried = undefined;
        try q.init(.{ .panel = panel });
        defer q.deinit();
        const edge: @FieldType(view_mod.Place, "edge") = if (panel.side == .bottom) .bottom else .top;
        for ([_]app_mod.Open{ .power, .memory, .calendar, .sound, .internet, .energy, .bell, .clipboard, .timer }) |what| {
            q.app.close();
            q.app.toggle(what, 900);
            try t.expectEqual(edge, view_mod.wanted(&q.app, &q.fonts, .pop).?.place.edge);
        }
        // The apps that use the most are counted after it opened, and it has room for them from the start.
        q.app.close();
        q.app.toggle(.memory, 900);
        const before = view_mod.wanted(&q.app, &q.fonts, .pop).?.place;
        q.app.memory.more.count = q.app.memory.more.tops.len;
        try t.expectEqual(before, view_mod.wanted(&q.app, &q.fonts, .pop).?.place);
    }
}

test "memory runs low: one message, once, and the sign in its place when it was put away" {
    var q: Tried = undefined;
    try q.init(.{});
    defer q.deinit();
    const p = &q.p;
    const c = &q.app.memory.card;
    fill(p, 60);
    try p.frame();
    try t.expect(!c.asks(&q.app) and c.id == 0);
    fill(p, 88);
    // The panel leaves it to the message, and that waits for the name of the app.
    try p.frame();
    try t.expect(c.asks(&q.app) and c.id == 0 and c.speaks(&q.app));
    count(p, &.{ .{ "RyOS", 11 }, .{ "firefox", 10 }, .{ "tape", 1 } });
    try p.wait(900);
    const n = q.app.notes.find(c.id).?;
    try t.expectEqualStrings("Memory is 88% full", n.title.text);
    try t.expectEqualStrings("Firefox uses the most, 10.0 of 16 GB.", n.body.text);
    try t.expectEqual(2, n.actions.len);
    try t.expectEqualStrings("Close Firefox", n.actions[0].label);
    try t.expect(!c.asks(&q.app));
    // It stays, follows, and is still one.
    fill(p, 89);
    try p.wait(100);
    try t.expectEqualStrings("Memory is 88% full", q.app.notes.find(c.id).?.title.text);
    fill(p, 91);
    try p.wait(20_000);
    try t.expectEqualStrings("Memory is 91% full", q.app.notes.find(c.id).?.title.text);
    try t.expectEqual(1, q.app.notes.all.items.len);
    try p.wait(12_000);
    try t.expect(c.asks(&q.app));
    // A program without a window can't be closed from here.
    count(p, &.{.{ "python3", 9 }});
    try t.expectEqual(1, q.app.notes.find(c.id).?.actions.len);
    // Room again: it goes by itself, and tells the next shortage anew.
    fill(p, 70);
    try p.wait(900);
    try t.expect(q.app.notes.all.items.len == 0 and !c.told);
    fill(p, 85);
    try p.frame();
    count(p, &.{.{ "firefox", 9 }});
    try p.wait(600);
    q.app.notes.press(&q.app, q.app.notes.find(c.id).?, 0);
    try t.expectEqualStrings("close firefox", q.app.did.slice());
    try p.wait(600);
    // Not again for the same shortage, and the panel says it now.
    count(p, &.{.{ "firefox", 9 }});
    try p.wait(600);
    try t.expect(q.app.notes.all.items.len == 0 and !c.speaks(&q.app) and !c.asks(&q.app));
    _ = try p.where(.bar, "memory");
}

test "memory runs low while nobody wants messages: the sign says it" {
    var q: Tried = undefined;
    try q.init(.{ .notify = .{ .quiet = true } });
    defer q.deinit();
    const p = &q.p;
    fill(p, 90);
    try p.frame();
    count(p, &.{.{ "firefox", 9 }});
    try p.wait(600);
    try t.expectEqual(0, q.app.notes.all.items.len);
    _ = try p.where(.bar, "memory");
    // Nor with the sign switched off.
    q.app.notes.setQuiet(&q.app, false);
    var next = q.app.choices().*;
    next.panel.memory_when = .never;
    q.app.store.set(next);
    count(p, &.{.{ "firefox", 9 }});
    try p.wait(600);
    try t.expectEqual(0, q.app.notes.all.items.len);
}

test "the keys for brightness: what they changed shows for a moment, also where nothing can be changed" {
    var q: Tried = undefined;
    try q.init(.{});
    defer q.deinit();
    const p = &q.p;
    // Not known yet: nothing is claimed.
    q.app.brighter(true);
    try p.wait(100);
    try t.expect(p.sheets.get(.quick) == null);
    q.app.lights.lamps.count = 1;
    q.app.lights.lamps.all[0] = .{ .screen = .of("DP-1"), .how = .can, .to = 50 };
    q.app.lit();
    try p.wait(100);
    try t.expect(p.sheets.get(.quick) != null and q.app.lights.now == 55);
    // The volume's turn, and back: each has the place for itself.
    q.app.louder(5);
    try p.wait(100);
    try t.expectEqual(.sound, q.app.quick.what);
    // It also shows beside the sound menu, which says nothing of light.
    try p.click(try p.where(.bar, "sound"));
    q.app.brighter(false);
    try p.wait(100);
    try t.expect(q.app.open == .sound and p.sheets.get(.quick) != null and q.app.lights.now == 50);
    try p.wait(1000);
    try t.expect(p.sheets.get(.quick) == null);
    q.app.lights.lamps.all[0].how = .none;
    q.app.brighter(true);
    try p.wait(100);
    const none = p.sheets.get(.quick).?.place;
    try t.expect(q.app.lights.now == null and @as(f32, @floatFromInt(none.at[0])) + @as(f32, @floatFromInt(none.size[0])) <= 1920 + look.margin);
}

test "power: the slider rests on a mode, the switch keeps awake, and the panel shows both" {
    var q: Tried = undefined;
    try q.init(.{});
    defer q.deinit();
    const p = &q.p;
    const energy = @import("energy.zig");
    try t.expectEqual(.pace, energy.sign(&q.app));
    try p.click(try p.where(.bar, "energy"));
    try t.expectEqual(.energy, q.app.open);
    // Somewhere right of the middle, not on a mode: the nearest one is taken.
    const at = try p.whereN(.pop, "mode", 0);
    try p.click(.{ at[0] + 90, at[1] });
    try t.expectEqual(.performance, p.power.mode.?);
    try t.expectEqual(.pace_high, energy.sign(&q.app));
    try p.click(try p.whereN(.pop, "to", 0));
    try t.expectEqual(.saver, p.power.mode.?);
    try p.click(try p.where(.pop, "keep"));
    try t.expect(q.app.energy.awake and energy.sign(&q.app) == .cup);
    // It goes on when the window is closed.
    q.app.close();
    try p.frame();
    try t.expect(q.app.energy.awake);
    try p.click(try p.where(.bar, "energy"));
    try p.click(try p.where(.pop, "keep"));
    try t.expect(!q.app.energy.awake and energy.sign(&q.app) == .pace_low);
}

test "sound: the slider, devices, apps, the wheel" {
    var q: Tried = undefined;
    try q.init(.{ .sounds = .{ .pins = &.{"speakers"} } });
    defer q.deinit();
    const p = &q.p;
    const s = &q.app.sound;
    // The microphone's button needs no window.
    try p.click(try p.where(.bar, "mic"));
    try t.expect(q.app.open == .none and s.now.chosen(.in).?.muted);
    // The wheel: two for a notch. It shows for a moment, and not for longer.
    const c = try p.where(.bar, "sound");
    try p.wheel(c[0], c[1], -1);
    try t.expectEqual(29, s.now.chosen(.out).?.volume);
    // A wheel has no end of its own: once it rested a moment, it can be heard.
    try t.expect(s.tap.due.? > q.app.time);
    try t.expect(p.sheets.get(.quick) != null);
    try p.wait(500);
    try p.wheel(c[0], c[1], 1);
    try p.wait(800);
    try t.expect(p.sheets.get(.quick) != null);
    try p.wait(200);
    try t.expect(p.sheets.get(.quick) == null);
    // Beside the button it is nothing.
    try p.wheel(c[0] - 40, c[1], -1);
    try t.expectEqual(27, s.now.chosen(.out).?.volume);
    try p.click(c);
    try t.expectEqual(.sound, q.app.open);
    q.app.louder(5);
    try p.frame();
    try t.expect(p.sheets.get(.quick) == null and s.now.chosen(.out).?.volume == 32);
    // The slider: to the end and past it.
    const a = try p.whereN(.pop, "volume", 8);
    s.tap.forget();
    try p.carry(a, .{ a[0] + 400, a[1] });
    try t.expectEqual(100, s.now.chosen(.out).?.volume);
    // It can be heard once the slider is let go, and not before.
    try t.expect(!s.tap.done and s.tap.from.?.volume == 32);
    try p.release(a[0] - 600, a[1]);
    try t.expectEqual(0, s.now.chosen(.out).?.volume);
    try t.expect(s.tap.done);
    try t.expectEqual(0, s.waves());
    // Another device; then the one that was chosen, again: nothing.
    try p.click(try p.whereN(.pop, "device", 2));
    try t.expectEqual(2, s.now.chosen(.out).?.key);
    s.last = null;
    try p.click(try p.whereN(.pop, "device", 2));
    try t.expectEqual(null, s.last);
    // Only those that are pinned, and the one in use.
    q.app.stir();
    try p.frame();
    try t.expect(if (p.whereN(.pop, "device", 1)) |_| false else |_| true);
    // The apps are in the other half, and what was clicked stays where it is.
    const at = try p.where(.pop, "half");
    try otherHalf(p);
    try t.expectEqual(at, try p.where(.pop, "half"));
    try t.expect(if (p.whereN(.pop, "volume", 8)) |_| false else |_| true);
    // An app that is off and gets louder is on.
    const app = @as(u64, 7) * 8 + @backingInt(@import("sound.zig").Kind.app);
    try p.click(try p.whereN(.pop, "volume", app));
    try t.expect(!s.now.find(.app, 7).?.muted and s.now.find(.app, 7).?.volume == 50);
    try p.click(try p.whereN(.pop, "mute", app));
    try t.expect(s.now.find(.app, 7).?.muted);
    // The same app records, too: that is another slider, and still on.
    const rec = @as(u64, 7) * 8 + @backingInt(@import("sound.zig").Kind.rec);
    try t.expect(!s.now.find(.rec, 7).?.muted);
    try p.click(try p.whereN(.pop, "volume", rec));
    try t.expect(s.now.find(.rec, 7).?.volume == 50 and s.now.find(.app, 7).?.muted);
    try p.click(try p.whereN(.pop, "mute", rec));
    try t.expect(s.now.find(.rec, 7).?.muted);
    // All of it goes while the window is open.
    s.now = .{};
    q.app.stir();
    try p.wait(200);
    q.app.louder(5);
    q.app.mute();
    q.app.muteMic(true);
    try p.frame();
}

test "the internet: copying, DNS, joining a network" {
    var q: Tried = undefined;
    try q.init(.{});
    defer q.deinit();
    const p = &q.p;
    const s = &q.app.internet;
    try netSeen(p);
    try p.click(try p.whereN(.pop, "address", 1));
    try t.expectEqualStrings("192.168.1.1", q.app.copy.?.slice());
    q.app.copy = null;
    const d = try p.where(.pop, "servers");
    try p.click(.{ d[0] + 100, d[1] });
    try t.expect(s.dns == .quad9 and s.asks.dns == .quad9);
    // An older look around doesn't undo it.
    s.heard("ipv4.dns:\n\n=\nenabled:enabled\n\n=\n :90:WPA2:Maple\n*:70:WPA2:Mine\n");
    try t.expectEqual(.quad9, s.dns.?);
    q.app.stir();
    try p.frame();
    // The one in use can't be joined again.
    try p.click(try p.whereN(.pop, "spot", kit.hash("Mine")));
    try t.expect(!s.asks.join);
    try p.click(try p.whereN(.pop, "spot", kit.hash("Maple")));
    try t.expect(s.asks.join and s.secret_len == 0);
    // It wants a password; a wrong one, then the right one.
    s.joining = .{};
    s.asks.join = false;
    q.app.joined("Maple", .{ .fault = .password });
    try p.frame();
    try t.expect(q.app.open == .none and q.app.ask.?.what == .wifi);
    try p.type_("wrong");
    try p.key(.enter);
    try t.expect(s.asks.join and std.mem.eql(u8, s.secret[0..s.secret_len], "wrong"));
    q.app.joined("Maple", .{ .fault = .password });
    try p.frame();
    try t.expect(q.app.ask.?.state == .wrong and q.app.ask.?.all);
    try p.type_("right one");
    try p.click(try p.where(.ask, "go"));
    q.app.joined("Maple", null);
    try p.frame();
    try t.expect(q.app.ask == null);
    // Refused for another reason: no question about a password, but it is said, also when all is to be quiet.
    q.app.notes.setQuiet(&q.app, true);
    q.app.joined("Maple", .{ .why = "It’s out of reach." });
    try t.expect(q.app.ask == null and q.app.notes.shown == 1);
    try t.expectEqualStrings("Couldn’t connect to Maple", q.app.notes.all.items[0].title.text);
    try t.expectEqualStrings("It’s out of reach.", q.app.notes.all.items[0].body.text);
    q.app.notes.setQuiet(&q.app, false);
    q.app.notes.clear(&q.app);
    // With the list in sight its row says it.
    try netSeen(p);
    q.app.joined("Maple", .{});
    try t.expect(q.app.notes.all.items.len == 0);
    // One nobody ever told us the password of: it is asked at once. One that is known is tried.
    s.heard("ipv4.dns:\n\n=\nenabled:enabled\n\n=\n :90:WPA2:New\n :80:WPA2:Known\n\n=\nKnown\n\n=\nall\n");
    q.app.stir();
    try p.frame();
    try p.click(try p.whereN(.pop, "spot", kit.hash("Known")));
    try t.expect(s.asks.join and std.mem.eql(u8, s.joining.slice(), "Known") and q.app.ask == null);
    // A second click stops it; one on another network does that instead.
    try p.click(try p.whereN(.pop, "spot", kit.hash("Known")));
    try t.expect(!s.asks.join and s.joining.len == 0);
    try p.click(try p.whereN(.pop, "spot", kit.hash("Known")));
    try p.click(try p.whereN(.pop, "spot", kit.hash("New")));
    try t.expect(!s.asks.join and s.joining.len == 0 and q.app.ask.?.what == .wifi and std.mem.eql(u8, q.app.ask.?.app.slice(), "New"));
    try p.frame();
    try p.type_("secret");
    try p.key(.enter);
    try t.expect(s.asks.join and std.mem.eql(u8, s.secret[0..s.secret_len], "secret") and std.mem.eql(u8, s.joining.slice(), "New"));
    s.drop();
    q.app.answer(false);
    // Wi-Fi off, and no cable any more.
    try netSeen(p);
    try p.click(try p.where(.pop, "wifi"));
    try t.expect(s.radio == false and s.asks.radio == false);
    s.net.link = .{};
    q.app.stir();
    try p.wait(200);
    try t.expectError(error.NotFound, p.sheets.get(.pop).?.h.handle("test"));
}

test "the clipboard: ready to type, the keys, the mouse, and closing" {
    var q: Tried = undefined;
    try q.init(.{});
    defer q.deinit();
    const p = &q.p;
    const c = &q.app.clip;
    try clip(p);
    // As the part has it, also while the window is closed.
    const list = &p.clips.?.list().items;
    try t.expectEqual(17, c.items.items.len);
    // The words begin as far from the left as the time ends from the right.
    const card = q.app.popRect();
    const row = (try p.sheets.get(.pop).?.h.handle(try std.fmt.bufPrint(&q.name, "copied{x}", .{c.items.items[0].number}))).rect;
    try t.expectEqual(row.x - look.margin, card.w - (row.right() - look.margin));
    // Under its button, between the background apps and the microphone.
    const at = try p.where(.bar, "clip");
    try t.expect(at[0] < (try p.where(.bar, "mic"))[0] and @abs(card.x + card.w / 2 - at[0]) <= 1);
    try p.type_("AR");
    try t.expectEqual(1, c.items.items.len);
    try p.key(.backspace);
    try p.key(.backspace);
    // Pictures are found too.
    try p.type_("screen");
    try t.expectEqual(3, c.items.items.len);
    for (0..6) |_| try p.key(.backspace);
    try t.expectEqual(null, c.pick);
    try p.key(.down);
    try t.expectEqual(0, c.pick);
    try p.key(.down);
    try p.key(.down);
    // Out of the list; the next one is picked, and it stays open.
    try p.key(.delete);
    try t.expect(c.pick == 2 and c.items.items.len == 16 and q.app.open == .clipboard);
    try t.expectEqualStrings("const now = std.time.nanoTimestamp();", c.items.items[2].words);
    try p.key(.enter);
    try t.expectEqual(.none, q.app.open);
    try q.asked(.paste, 1);
    try t.expectEqualStrings("const now = std.time.nanoTimestamp();", list.items[0].words);
    try t.expect(p.clips.?.list().offered == list.items[0] and list.items[0].at == q.app.wall);
    // It opens clean again. Without a pick, Enter takes the first; Delete is for the field.
    try p.click(at);
    try t.expect(c.pick == null and c.field.text().len == 0);
    try p.type_("git");
    try p.key(.delete);
    try p.key(.enter);
    try t.expectEqualStrings("git switch main", list.items[0].words);
    // The mouse.
    try p.click(at);
    try p.wait(200);
    const second = c.items.items[1];
    try p.click(try p.whereN(.pop, "remove", second.number));
    try t.expect(c.items.items.len == 15 and q.app.open == .clipboard);
    const third = c.items.items[2].number;
    try p.click(try p.whereN(.pop, "copied", third));
    try t.expect(list.items[0].number == third and q.app.open == .none);
    // To the end, and it is in sight; the wheel goes back.
    try p.click(at);
    for (0..4) |_| try p.key(.page_down);
    try p.wait(300);
    try t.expectEqual(14, c.pick);
    try t.expect(c.scroll.most > 0 and c.scroll.to > c.scroll.most - 10);
    _ = try p.whereN(.pop, "copied", c.items.items[14].number);
    try p.wheel(card.x + 50, card.y + 200, -50);
    try t.expectEqual(0, c.scroll.to);
    // Something is copied while it is open: it comes on top, and what was picked stays picked.
    const was = c.items.items[c.pick.?].number;
    try copied(p, &.{.{ "new", 0 }});
    try p.frame();
    try t.expect(c.items.items[c.pick.?].number == was and c.items.items[0].words.len == 3);
    try p.key(.escape);
    try t.expectEqual(.none, q.app.open);
    // Nothing of it stays here.
    try t.expect(c.items.items.len == 0 and list.items.len == 16);
    // Off, or without pictures.
    q.app.store.now.clip.pictures = false;
    try p.click(at);
    for (c.items.items) |i| try t.expect(i.what != .picture);
    try p.key(.escape);
    q.app.store.now.clip.on = false;
    try p.click(at);
    try p.key(.enter);
    try p.key(.down);
    try t.expect(c.items.items.len == 0 and q.app.open == .clipboard);
}

test "anything in any order" {
    var random: std.Random.DefaultPrng = .init(t.random_seed);
    errdefer std.debug.print("seed {d}\n", .{t.random_seed});
    const r = random.random();
    for ([_]prefs.Prefs{ .{}, .{ .panel = .{ .side = .bottom } }, .{ .panel = .{ .dock = .{ .on = false }, .bar = .solid }, .launcher = .list, .motion = 0 } }) |choices| {
        var q: Tried = undefined;
        try q.init(choices);
        defer q.deinit();
        const p = &q.p;
        // Whole redraws would take a minute: every scene has them.
        for (0..700) |_| {
            for (std.enums.values(Kind)) |k| if (p.sheets.get(k)) |s| {
                s.h.check_every_frame = r.uintLessThan(u8, 40) == 0;
            };
            p.now += r.uintLessThan(u64, ms(60));
            const top = !q.app.docks() and !q.app.low();
            const x = r.float(f32) * 1920;
            const y = switch (r.uintLessThan(u8, 3)) {
                0 => if (top) r.float(f32) * 40 else 1040 + r.float(f32) * 40,
                1 => r.float(f32) * 1080,
                else => if (top) 40 + r.float(f32) * 600 else 1040 - r.float(f32) * 600,
            };
            const px = if (r.boolean()) x else r.float(f32) * 700;
            switch (r.uintLessThan(u8, 23)) {
                21 => {
                    p.covered = r.boolean();
                    try p.move(px, y);
                },
                22 => if (r.uintLessThan(u8, 4) == 0) {
                    var c = q.app.choices().*;
                    c.panel.dock = .{ .on = r.uintLessThan(u8, 4) > 0, .edge = r.enumValue(prefs.Prefs.Panel.Dock.Edge), .fill = r.enumValue(prefs.Fill), .show = r.enumValue(@TypeOf(c.panel.dock.show)), .size = r.intRangeAtMost(u8, 16, 64), .grow = r.uintAtMost(u8, 100) };
                    q.app.store.set(c);
                    q.app.stir();
                    try p.frame();
                },
                20 => {
                    if (r.uintLessThan(u8, 6) == 0) try shot(p, 60, 40, r.uintLessThan(u8, 20)) else try copied(p, &.{.{ if (r.boolean()) &.{r.intRangeAtMost(u8, 'a', 'z')} else "Some words that are so long that they need a second line in the list, #1", 0 }});
                    q.app.stir();
                    try p.frame();
                },
                0...2 => try p.move(px, y),
                3...5 => if (p.grabbed == null) try p.press(px, y),
                6...8 => try p.release(px, y),
                9 => try p.secondary(px, y),
                10 => try p.wheel(px, y, r.intRangeAtMost(i32, -3, 3)),
                11 => try p.type_(&.{r.intRangeAtMost(u8, 'a', 'z')}),
                12 => try p.key(switch (r.uintLessThan(u8, 10)) {
                    8 => .delete,
                    0 => .up,
                    1 => .down,
                    2 => .left,
                    3 => .right,
                    4 => .page_down,
                    5 => .escape,
                    6 => .backspace,
                    7 => .page_up,
                    else => .enter,
                }),
                13 => {
                    const id = installed[r.uintLessThan(usize, in_menu + 1)].id;
                    try q.app.desk.take(r.uintLessThan(u32, 30), r.uintLessThan(u8, 6), @bitCast(r.uintLessThan(u32, 16)), id, "t");
                    q.app.stir();
                    try p.frame();
                },
                14 => {
                    q.app.desk.drop(r.uintLessThan(u32, 30));
                    q.app.stir();
                    try p.frame();
                },
                15, 16 => {
                    _ = try say(p, .{
                        .app = installed[r.uintLessThan(usize, 4)].id,
                        .title = if (r.boolean()) "A" else "A title that is so long that it needs a second line, and more than that",
                        .body = if (r.boolean()) "" else "Some <b>words</b>, <a href=\"https://x.org\">a link</a>\nand more\nand more",
                        .reply = r.boolean(),
                        .actions = if (r.boolean()) &.{} else &.{ "Open", "Show in folder" },
                        .default = r.boolean(),
                        .face = r.boolean(),
                        .transient = r.uintLessThan(u8, 5) == 0,
                        .urgency = r.enumValue(@import("notify.zig").Urgency),
                        .id = if (r.uintLessThan(u8, 5) == 0) r.intRangeAtMost(u32, 1, 9) else 0,
                    });
                    try p.frame();
                },
                17 => {
                    const all = &q.app.tray;
                    const some: ?*tray_mod.Item = if (all.items.items.len > 0) all.items.items[r.uintLessThan(usize, all.items.items.len)] else null;
                    if (some == null or r.uintLessThan(u8, 3) == 0) {
                        if (all.items.items.len < 12) try item(p, installed[r.uintLessThan(usize, 4)].id, "firefox", r.enumValue(tray_mod.Status), r.boolean());
                    } else if (r.uintLessThan(u8, 3) == 0) try told(p, null, some.?.is.number) else {
                        tray_mod.menuOf(&q.app, some.?, x, null);
                        try rowsOf(p, some.?.is.number);
                    }
                    q.app.stir();
                    try p.frame();
                },
                else => {
                    if (r.boolean()) q.app.toggle(.launcher, q.app.bar.start) else q.app.toggle(r.enumValue(app_mod.Open), 1600);
                    q.app.internet.heard("ipv4.dns:\n\n=\nenabled:enabled\n\n=\n :90:WPA2:Maple\n :41::Cafe\n");
                    try p.frame();
                },
            }
            // The bus has told and asked what was wanted.
            q.app.notes.out.clearRetainingCapacity();
            try t.expect(q.app.notes.shown <= 3 and (q.app.menu == null or q.app.menu.?.tray == 0 or q.app.tray.menu != null));
        }
        try t.expect(q.app.pins().len <= 27);
    }
}

test "what was asked for and didn't open is told, once, and only that" {
    const spawn = zui.os.spawn;
    var q: Tried = undefined;
    try q.init(.{});
    defer q.deinit();
    const app = &q.app;
    const n = &app.notes;
    const env: zui.os.sys.Environ = .{ .block = &[_:null]?[*:0]const u8{ "PATH=/usr/bin:/bin", "HOME=/" } };
    const real = app.env;
    app.env = env;
    defer app.env = real;
    app.live = true;
    defer app.live = false;
    const wait = struct {
        fn wait(a: *App) !void {
            for (0..200) |_| {
                a.reap();
                if (a.running.all.items.len == 0) return;
                zui.os.sys.sleepNs(10 * std.time.ns_per_ms);
            }
            return error.StillThere;
        }
    }.wait;
    // Not there at all: at once.
    app.run(&.{"no-such-program"});
    try t.expectEqualStrings("Couldn’t open no-such-program", n.all.items[0].title.text);
    try t.expect(n.shown == 1 and app.running.next(app.time) == null);
    // The same once more is still one message.
    app.run(&.{"no-such-program"});
    try t.expect(n.all.items.len == 1 and n.shown == 1);
    n.clear(app);
    // It ends badly at once.
    app.run(&.{ "sh", "-c", "exit 3" });
    try t.expect(app.running.next(app.time) != null);
    try wait(app);
    try t.expectEqualStrings("Couldn’t open sh", n.all.items[0].title.text);
    try t.expectEqualStrings("It ended right after it was started.", n.all.items[0].body.text);
    n.clear(app);
    // It ends well; nobody asked for it; or it ran for a while before.
    app.run(&.{ "sh", "-c", "exit 0" });
    app.started(try spawn.spawn("/bin/sh", &.{ "sh", "-c", "exit 3" }, .{ .environ = env }), "at-login");
    try wait(app);
    app.run(&.{ "sh", "-c", "sleep 0.1; exit 3" });
    app.time += 6 * std.time.ns_per_s;
    app.reap();
    // One that runs costs nothing from then on.
    try t.expect(app.running.all.items.len == 1 and app.running.next(app.time) == null);
    try wait(app);
    // Or a window of it was there.
    app.run(&.{ "sh", "-c", "sleep 0.1; exit 3" });
    app.running.all.items[0].id = .of(app.ownerOf(&app.desk.windows.items[0]));
    try wait(app);
    try t.expectEqual(0, n.all.items.len);
}

test "sleep that is refused is told, with the reason, and so is the lock" {
    var q: Tried = undefined;
    try q.init(.{});
    defer q.deinit();
    const app = &q.app;
    const dirs = zui.os.private_file.testing_dir;
    const dir = try dirs.make("glow-sleep");
    defer dirs.removeTree(dir.slice()) catch {};
    // Both stand there before anything is asked: the real ones must never hear of it.
    const tools = [_]zui.os.sys.Path{ try .join(&.{ dir.slice(), "systemctl" }), try .join(&.{ dir.slice(), "loginctl" }) };
    var b: [4200]u8 = undefined;
    const path = try std.fmt.bufPrintSentinel(&b, "PATH={s}:/usr/bin:/bin", .{dir.slice()}, 0);
    const real = app.env;
    const block = [_:null]?[*:0]const u8{path.ptr};
    app.env = .{ .block = &block };
    defer app.env = real;
    app.live = true;
    defer app.live = false;
    for ([_][4][]const u8{
        .{ "echo 'Operation inhibited by \"pacman\"' >&2; exit 1", "Couldn’t go to sleep", "Couldn’t lock the screen", "Another program is still working." },
        .{ "exit 1", "Couldn’t go to sleep", "Couldn’t lock the screen", "The system refused, and didn’t say why." },
        .{ "exit 0", "", "", "" },
    }) |c| for ([_]app_mod.Way{ .sleep, .lock }, 1..) |way, k| {
        var words: [200]u8 = undefined;
        for (&tools) |*tool| {
            try zui.os.private_file.replace(tool.slice(), try std.fmt.bufPrint(&words, "#!/bin/sh\n{s}\n", .{c[0]}));
            try t.expectEqual(0, std.os.linux.chmod(tool.z(), 0o700));
        }
        app.power(way);
        for (0..300) |_| {
            app.end.step(app);
            if (app.end.doing == .nothing) break;
            zui.os.sys.sleepNs(10 * std.time.ns_per_ms);
        } else return error.StillThere;
        const n = app.notes.all.items;
        try t.expectEqual(@intFromBool(c[k].len > 0), n.len);
        if (n.len > 0) try t.expectEqualStrings(c[k], n[0].title.text);
        if (n.len > 0) try t.expectEqualStrings(c[3], n[0].body.text);
        app.notes.clear(app);
        try t.expect(app.ask == null and app.end.way == null);
    };
}

test "a speaker and a microphone with numbers next to each other" {
    var q: Tried = undefined;
    try q.init(.{});
    defer q.deinit();
    const s = &q.app.sound;
    s.now = .{};
    s.now.add(.{ .kind = .in, .key = 6, .chosen = true, .volume = 40 });
    s.now.add(.{ .kind = .out, .key = 7, .chosen = true, .volume = 50 });
    s.now.add(.{ .kind = .app, .key = 5, .volume = 60 });
    q.app.stir();
    try q.p.click(try q.p.where(.bar, "sound"));
    try q.p.wait(200);
    try t.expectEqual(.sound, q.app.open);
}

test "a timer stands in the bar: paused, going on, a minute more, stopped, and nothing else moves for it" {
    const Timer = @import("timer.zig").Timer;
    for ([_]prefs.Side{ .dock, .bottom }) |side| {
        var q: Tried = undefined;
        try q.init(.{ .panel = .{ .side = side } });
        defer q.deinit();
        const p = &q.p;
        const c = &q.app.calendar;
        try t.expectError(error.NotFound, p.where(.bar, "timer"));
        const pin = try p.where(.bar, "pin");
        try timerSeen(p);
        try t.expectEqual(.timer, q.app.open);
        try t.expectEqual(pin, try p.where(.bar, "pin"));
        const first = try p.where(.bar, "timer");
        try t.expect(first[0] < pin[0]);
        try t.expectEqual(4 * 60 + 32, Timer.left(&q.app).?);
        const until = Timer.next(&q.app).?;
        try t.expect(until > 0 and until <= 1001);
        try p.click(try p.whereN(.pop, "do", 0));
        try q.did("timer pause");
        try t.expect(c.paused.? == 4 * 60 + 32 and c.timer == null and Timer.next(&q.app) == null);
        try p.click(try p.whereN(.pop, "do", 1));
        try q.did("timer more");
        try p.click(try p.whereN(.pop, "do", 0));
        try q.did("timer go");
        try t.expect(c.timer.? == q.app.wall_ms + (5 * 60 + 32) * 1000 and c.paused == null);
        try p.click(try p.whereN(.pop, "do", 1));
        try t.expect(c.timer.? == q.app.wall_ms + (6 * 60 + 32) * 1000);
        try p.click(try p.whereN(.pop, "do", 2));
        try q.did("timer stop");
        try t.expect(q.app.open == .none and Timer.left(&q.app) == null);
        try p.wait(300);
        try t.expectError(error.NotFound, p.where(.bar, "timer"));
        try t.expectEqual(pin, try p.where(.bar, "pin"));
        // One that ends while its window is open: that goes with it.
        try timerSeen(p);
        q.app.wall_ms += (4 * 60 + 32) * 1000;
        q.app.timer.over(&q.app);
        try t.expect(q.app.open == .none and Timer.left(&q.app) == null);
        // The button opens the app.
        q.app.wall_ms -= (4 * 60 + 32) * 1000;
        try timerSeen(p);
        try p.click(try p.where(.pop, "open"));
        try t.expect(q.app.open == .none);
        try t.expect(std.mem.endsWith(u8, q.app.did.slice(), "noon"));
    }
}

test "the Clock app is told one word after the other, and has the last word itself" {
    const Timer = @import("timer.zig").Timer;
    const pf = zui.os.private_file;
    var q: Tried = undefined;
    try q.init(.{});
    defer q.deinit();
    const dir = try pf.testing_dir.make("glow-timer-app");
    defer pf.testing_dir.removeTree(dir.slice()) catch {};
    const folder = try sys.Path.join(&.{ dir.slice(), "noon.d", "noon" });
    try sys.makePath(folder.slice(), 0o700);
    // An app that says what it was told last, and is slow.
    const program = try sys.Path.join(&.{ dir.slice(), "noon" });
    try pf.replace(program.slice(),
        \\#!/bin/sh
        \\d=$XDG_DATA_HOME/noon
        \\if [ "$1" = --next ]; then sleep 0.02; cat "$d/say"; exit; fi
        \\sleep 0.02
        \\echo "$2" >> "$d/log"
        \\case $2 in pause) printf 'paused\t200\n';; more) printf 'paused\t260\n';; go) printf 'timer\t4000000000\n';; stop) echo;; esac > "$d/new"
        \\mv "$d/new" "$d/say"
        \\
    );
    try t.expectEqual(0, std.os.linux.chmod(program.z(), 0o700));
    var b: [2][5000]u8 = undefined;
    const was = .{ q.app.env, q.app.live };
    defer q.app.env, q.app.live = was;
    q.app.env = .{ .block = &[_:null]?[*:0]const u8{ try std.fmt.bufPrintSentinel(&b[0], "PATH={s}:/usr/bin:/bin", .{dir.slice()}, 0), try std.fmt.bufPrintSentinel(&b[1], "XDG_DATA_HOME={s}/noon.d", .{dir.slice()}, 0) } };
    q.app.live = true;
    const s = &q.app.timer;
    const c = &q.app.calendar;
    c.asked = true;
    s.news = .init(q.app.env, "noon", false);
    const Turn = struct {
        fn until(a: *App, paused: ?i64, timer: ?i64) !void {
            for (0..3000) |_| {
                _ = a.calendar.step(a.gpa, a.env, a.live, a.timer.busy());
                _ = a.timer.step(a);
                if (!a.timer.busy() and !a.calendar.job.runs() and !a.calendar.stale and std.meta.eql(a.calendar.paused, paused) and std.meta.eql(a.calendar.timer, timer)) return;
                // What the person pressed stays seen until the app has heard all of it.
                if (a.timer.busy()) try t.expect(a.calendar.paused != 200);
                sys.sleepNs(std.time.ns_per_ms);
            }
            return error.NeverSaid;
        }
    };
    c.timer = q.app.wall_ms + 300_000;
    s.press(&q.app, .pause);
    s.press(&q.app, .more);
    try t.expectEqual(360, c.paused.?);
    try Turn.until(&q.app, 260, null);
    s.press(&q.app, .go);
    try t.expectEqual(q.app.wall_ms + 260_000, c.timer.?);
    try Turn.until(&q.app, null, 4000000000_000);
    s.press(&q.app, .stop);
    try t.expectEqual(null, Timer.left(&q.app));
    try Turn.until(&q.app, null, null);
    const log = try sys.Path.join(&.{ folder.slice(), "log" });
    const said = try pf.readAlloc(t.allocator, log.z(), 1000, null);
    defer t.allocator.free(said);
    try t.expectEqualStrings("pause\nmore\ngo\nstop\n", said);
    // The app's own window did it: that is heard too.
    const its = try sys.Path.join(&.{ folder.slice(), "say" });
    try pf.replace(its.slice(), "timer\t4000000060\n");
    try Turn.until(&q.app, null, 4000000060_000);
}

test "a timer changes when its own second is over, and its minutes when they are" {
    const Timer = @import("timer.zig").Timer;
    var q: Tried = undefined;
    try q.init(.{});
    defer q.deinit();
    const a = &q.app;
    const from = 1_798_113_600_400;
    a.calendar.timer = from + 3 * 60_000;
    for ([_][3]i64{ .{ 0, 180, 60_001 }, .{ 1, 180, 60_000 }, .{ 60_000, 120, 60_001 }, .{ 60_500, 120, 59_501 }, .{ 120_000, 60, 1001 }, .{ 120_001, 60, 1000 }, .{ 121_000, 59, 1001 }, .{ 179_999, 1, 2 } }) |s| {
        a.wall_ms = from + s[0];
        try t.expectEqual(s[1], Timer.left(a).?);
        try t.expectEqual(s[2], Timer.next(a).?);
    }
    a.wall_ms = from + 180_000;
    try t.expect(Timer.left(a) == null and Timer.next(a) == null);
    // Opened, every second of it is seen.
    a.wall_ms = from + 100;
    a.open = .timer;
    try t.expectEqual(901, Timer.next(a).?);
    a.open = .none;
}
