//! What there is to choose: every page, its groups and its rows, as plain data. The view draws them, the
//! search looks through them, and the tests press them.
//!
//! A row may be grey and stay where it is (`off`): it hangs under the switch that wakes it (`sub`), or this computer
//! can't do it, and it says why (`reason`). One that
//! isn't there now (`gone`) is still found by the search, which points to that switch.

const std = @import("std");
const kit = @import("../kit.zig");
const prefs = @import("../prefs.zig");
const internet = @import("../internet.zig");
const sound = @import("../sound.zig");
const clock = @import("../clock.zig");
const files = @import("files.zig");
const shared = @import("../lock/shared.zig");
const page_names = @import("names.zig");
const site = @import("site");
const sites = @import("sites.zig");
const screens = @import("screens.zig");
const lamps = @import("../lamps.zig");
const privacy = @import("privacy.zig");
const walls = @import("walls");
const fonts = @import("../fonts.zig");
const Families = @import("families.zig").Families;
const state = @import("state.zig");
const Settings = state.Settings;
const Id = state.Id;
const Allocator = std.mem.Allocator;

pub const Page = page_names.Page;
pub const title = page_names.title;
pub const sign = page_names.sign;
pub const parent = page_names.parent;
/// The list at the left: the desktop, what the apps do, what is connected, the system. A line lies before each.
pub const list = [_]struct { page: Page, line: bool = false }{
    .{ .page = .look },               .{ .page = .panel },
    .{ .page = .wins },               .{ .page = .lock },
    .{ .page = .apps, .line = true }, .{ .page = .bell },
    .{ .page = .clip },               .{ .page = .privacy },
    .{ .page = .net, .line = true },  .{ .page = .bt },
    .{ .page = .sound },              .{ .page = .screen },
    .{ .page = .keys },               .{ .page = .mouse },
    .{ .page = .power },              .{ .page = .users, .line = true },
    .{ .page = .time },               .{ .page = .info },
};
/// Whether this PC, as it is now, has anything on it.
pub fn there(s: *const Settings, p: Page) bool {
    return switch (parent(p) orelse p) {
        .bt => s.bus.there(),
        else => switch (p) {
            .tray => s.heard.tray.len > 0,
            .dock => s.choices().panel.side == .dock,
            // Without Wi-Fi there is one connection, and all about it is on the page itself.
            .wired => s.app.internet.radio != null,
            else => true,
        },
    };
}

pub const What = enum {
    // Appearance
    mode,
    accent,
    accents,
    sets,
    windows,
    through,
    // Websites as apps
    site,
    site_add,
    site_remove,
    // Short words that grow
    short,
    short_to,
    short_add,
    short_remove,
    wall,
    /// The wallpaper changes by itself: whether, out of which folder, and how often.
    turn,
    turn_folder,
    turn_every,
    motion,
    open,
    demo,
    icons,
    font,
    mono,
    text_size,
    add,
    remove,
    large,
    all,
    undo,
    /// In the window with all wallpapers: the desktop's, or the lock screen's.
    whom,
    // Lock screen
    lock_layout,
    lock_same,
    lock_seconds,
    lock_messages,
    lock_previews,
    lock_music,
    lock_dark,
    lock_sleep,
    lock_now,
    // Panel
    side,
    dock_on,
    dock_fill,
    dock_show,
    dock_edge,
    dock_size,
    dock_grow,
    fill,
    memory,
    memory_as,
    date,
    seconds,
    twelve,
    clock,
    keep,
    // Windows and apps
    place,
    forget,
    focus,
    snap,
    overview,
    overview_all,
    spaces_on,
    spaces,
    spaces_as,
    launcher,
    web,
    files,
    pics,
    film,
    write,
    term,
    starts,
    // Network
    radio,
    dns,
    metered,
    known,
    network,
    bluetooth,
    device,
    find,
    // Sound and displays
    out_device,
    in_device,
    pin_device,
    out,
    in,
    volume,
    loud,
    /// An app that records, and how a sound card is used.
    recording,
    way,
    own_sound,
    message_sound,
    alarm_sound,
    monitor,
    size,
    rate,
    scale,
    brightness,
    night,
    warmth,
    power,
    dark,
    sleep,
    button,
    // Notifications and the clipboard
    quiet,
    group,
    words,
    stay,
    corner,
    note,
    mute,
    heard,
    clip_on,
    clip_most,
    clip_pictures,
    clip_stay,
    clip_secrets,
    clip_clear,
    // Privacy
    camera,
    camera_app,
    microphone,
    microphone_app,
    records,
    recent,
    recent_clear,
    // Keyboard and mouse
    layout,
    delay,
    repeat,
    trying,
    keys,
    space_keys,
    reset_keys,
    main,
    pointer,
    speed,
    accelerate,
    double,
    wheel,
    natural,
    shake,
    tap,
    typing,
    // Users
    hue,
    face,
    me_name,
    me_login,
    password,
    no_password,
    other,
    // Time and about
    zone,
    name,
    snapshot,
    go_back,
    dont_go,
    value,
    // The window's own
    jump,
    hush,
    search,
    nav,
    back,
    forward,
    clear,
    crumb,
    minimize,
    maximize,
    close,
    yes,
    no,
    before,
    after,
    done,
};

pub const Kind = union(enum) {
    toggle: bool,
    /// Beside each other. The first page has some with pictures.
    choice: struct { names: []const []const u8, now: ?usize, style: enum { plain, colors } = .plain },
    /// One of many, in a list that opens.
    /// `wide`: how much room what is chosen has.
    select: struct { names: []const []const u8, now: ?usize, wide: f32 = @import("parts.zig").select_wide },
    range: struct { low: f32, high: f32, step: f32 = 1, now: f32, unit: []const u8 = "%", zero: ?[]const u8 = null },
    /// How loud something is.
    /// `hears`: how much of it comes in just now, 0 to 1.
    volume: struct { now: u16, most: u16, muted: bool, sign: enum { speaker, mic, fixed } = .speaker, least: u16 = 0, hears: ?f32 = null },
    /// One to hear sound with, or a microphone.
    device: struct { chosen: bool, pinned: bool },
    button: struct { words: []const u8, ready: bool = true },
    value: []const u8,
    jump: struct { page: Page, value: []const u8 = "", good: bool = false },
    head,
    field: struct { words: []const u8, hint: []const u8 = "" },
    count: struct { now: u8 },
    keys: []const u8,
    /// Keys that are always the same.
    fixed: []const u8,
    /// How well it is heard, 1 to 4, and what can be done.
    network: struct { bars: u8, words: []const u8 },
    walls,
    /// Two or three small pictures to choose from. `corner`: with a button that sends a message there.
    minis: struct { names: []const []const u8, now: usize, of: enum { mode, menus, side, place, corner, lock, pointer } },
    monitors,
    brand,
    /// Who is logged in: their face, their name, and the skies to choose from.
    me: struct { name: []const u8, words: []const u8, is: prefs.Prefs.Me },
    /// Some words, as they look now.
    sample,
    note: []const u8,
};

pub const Row = struct {
    label: []const u8,
    id: Id,
    kind: Kind,
    help: []const u8 = "",
    /// Other words it is found by.
    words: []const u8 = "",
    /// Its name where it stands alone, among what was found.
    full: ?[]const u8 = null,
    sub: bool = false,
    off: bool = false,
    /// `help` says why it is off, and stays readable.
    reason: bool = false,
    gone: bool = false,
    sign: ?kit.Sign = null,
    /// Somebody: their face does.
    face: ?prefs.Prefs.Me = null,
    /// An app: its picture stands before the name.
    app: ?struct { icon: []const u8, name: []const u8 } = null,
    /// It is the head of its section, and what follows belongs to it.
    strong: bool = false,
    /// It is happening now: in the accent colour, before its switch.
    now: []const u8 = "",

    pub fn alone(r: *const Row) []const u8 {
        return r.full orelse r.label;
    }
};

pub const Group = struct {
    name: []const u8 = "",
    rows: []const Row,
    /// Its rows are lower: only what the first page ends with.
    low: bool = false,
};

pub const speeds = [_]u16{ 0, 220, 130, 70 };
const speed_names = [_][]const u8{ "Off", "Slow", "Normal", "Fast" };

pub const shortcuts = [_]struct { field: []const u8, title: []const u8, words: []const u8 = "", of: enum { desktop, window } = .desktop }{
    .{ .field = "search", .title = "Open search" },
    .{ .field = "clipboard", .title = "Clipboard history" },
    .{ .field = "capture", .title = "Take a screenshot", .words = "capture grab screengrab" },
    .{ .field = "colour", .title = "Copy a colour from the screen", .words = "color picker pipette eyedropper hex" },
    .{ .field = "desktop", .title = "Show desktop" },
    .{ .field = "lock", .title = "Lock the screen" },
    .{ .field = "settings", .title = "Open Settings" },
    .{ .field = "files", .title = "Open Files", .words = "folders file manager explorer" },
    .{ .field = "browser", .title = "Open the browser", .words = "web internet" },
    .{ .field = "terminal", .title = "Open the terminal", .words = "console command" },
    .{ .field = "overview", .title = "Show all windows", .words = "overview expose mission control switch", .of = .window },
    .{ .field = "close", .title = "Close window", .words = "quit exit app", .of = .window },
    .{ .field = "fullscreen", .title = "Full screen", .words = "fullscreen window", .of = .window },
    .{ .field = "maximize", .title = "Maximize window", .words = "large fill", .of = .window },
    .{ .field = "minimize", .title = "Minimize window", .words = "hide", .of = .window },
};

/// "Digital Stereo (IEC958) Output + Analog Stereo Input" and what it isn't begin alike.
const ways_wide = 400;

fn nearest(all: []const u16, v: u16) usize {
    var best: usize = 0;
    for (all, 0..) |a, i| if (@abs(@as(i32, a) - v) < @abs(@as(i32, all[best]) - v)) {
        best = i;
    };
    return best;
}
/// After how many minutes, to choose from. 0: never.
pub const darks = [_]u16{ 1, 2, 5, 10, 15, 30, 60, 0 };
/// After the screen went dark. The last one is never.
pub const locks = [_]?u16{ 0, 1, 5, 15, null };
pub const sleeps = [_]u16{ 5, 10, 15, 30, 60, 120, 0 };

fn minutes(m: *Maker, label: []const u8, what: What, all: []const u16, now: u16, help: []const u8, words: []const u8) !void {
    const names = try m.a.alloc([]const u8, all.len);
    var is: ?usize = null;
    for (names, all, 0..) |*o, n, i| {
        o.* = switch (n) {
            0 => "Never",
            1 => "After 1 minute",
            60 => "After 1 hour",
            120 => "After 2 hours",
            else => try std.fmt.allocPrint(m.a, "After {d} minutes", .{n}),
        };
        if (n == now) is = i;
    }
    try m.row(.{ .label = label, .id = .{ .what = what }, .kind = .{ .select = .{ .names = names, .now = is } }, .help = help, .words = words });
}

fn at(v: anytype) usize {
    return @backingInt(v);
}

const Maker = struct {
    a: Allocator,
    groups: std.ArrayList(Group) = .empty,
    rows: std.ArrayList(Row) = .empty,
    /// What the rows since then belong to.
    name: []const u8 = "",
    low: bool = false,

    fn group(m: *Maker, name: []const u8) !void {
        try m.close();
        m.name = name;
    }
    fn close(m: *Maker) !void {
        if (m.rows.items.len > 0) try m.groups.append(m.a, .{ .name = m.name, .rows = try m.rows.toOwnedSlice(m.a), .low = m.low });
        m.low = false;
    }
    fn row(m: *Maker, r: Row) !void {
        try m.rows.append(m.a, r);
    }
    fn toggle(m: *Maker, label: []const u8, what: What, on: bool, help: []const u8, words: []const u8) !void {
        try m.row(.{ .label = label, .id = .{ .what = what }, .kind = .{ .toggle = on }, .help = help, .words = words });
    }
    fn choice(m: *Maker, label: []const u8, what: What, names: []const []const u8, now: ?usize, words: []const u8) !void {
        try m.row(.{ .label = label, .id = .{ .what = what }, .kind = .{ .choice = .{ .names = names, .now = now } }, .words = words });
    }
    fn colors(m: *Maker, label: []const u8, what: What, comptime all: []const prefs.Accent, now: prefs.Accent) !void {
        try m.row(.{ .label = label, .id = .{ .what = what }, .words = comptime every(all), .kind = .{ .choice = .{ .names = &comptime titles(all), .style = .colors, .now = std.mem.findScalar(prefs.Accent, all, now) } } });
    }
    fn range(m: *Maker, label: []const u8, what: What, low: f32, high: f32, step: f32, now: f32, unit: []const u8, words: []const u8) !void {
        try m.row(.{ .label = label, .id = .{ .what = what }, .kind = .{ .range = .{ .low = low, .high = high, .step = step, .now = now, .unit = unit } }, .words = words });
    }
    fn jump(m: *Maker, label: []const u8, page: Page, value: []const u8, words: []const u8) !void {
        try m.row(.{ .label = label, .id = .{ .what = .jump, .n = at(page) }, .kind = .{ .jump = .{ .page = page, .value = value } }, .words = words, .sign = sign(page) });
    }
    fn fact(m: *Maker, label: []const u8, v: []const u8, words: []const u8) !void {
        if (v.len > 0) try m.row(.{ .label = label, .id = .{ .what = .value, .n = kit.hash(label) }, .kind = .{ .value = v }, .words = words });
    }
    fn button(m: *Maker, label: []const u8, what: What, words: []const u8, help: []const u8) !void {
        try m.row(.{ .label = label, .id = .{ .what = what }, .kind = .{ .button = .{ .words = words } }, .help = help });
    }
    /// The last row belongs to a switch above it.
    fn sub(m: *Maker, on: bool, full: ?[]const u8) void {
        const r = &m.rows.items[m.rows.items.len - 1];
        r.sub = true;
        r.off = !on;
        if (full) |f| r.full = f;
    }
    fn last(m: *Maker) *Row {
        return &m.rows.items[m.rows.items.len - 1];
    }
};

/// What they are called, for a row of choices.
/// Their names in one line, to be found by.
fn every(comptime all: []const prefs.Accent) []const u8 {
    comptime var out: []const u8 = "accent colours color palette theme highlight gradient";
    for (all) |x| out = out ++ " " ++ x.title();
    return out;
}
fn titles(comptime all: []const prefs.Accent) [all.len][]const u8 {
    var out: [all.len][]const u8 = undefined;
    for (all, &out) |a, *n| n.* = a.title();
    return out;
}
const dock_sizes = prefs.Prefs.Panel.Dock.sizes;
/// What the bar, the dock or the panel stands on.
fn fill(m: *Maker, what: What, now: prefs.Fill, full: []const u8) !void {
    try m.choice("Background", what, &.{ "Clear", "See-through", "Adaptive", "Solid" }, at(now), "taskbar transparency transparent translucent blur");
    m.last().full = full;
    m.last().help = switch (now) {
        .clear => "The wallpaper as it is.",
        .glass => "The wallpaper, blurred.",
        .adaptive => "See-through, and solid while a window is maximized.",
        .solid => "No wallpaper behind it.",
    };
}

pub fn of(s: *Settings, a: Allocator, page: Page) ![]const Group {
    var maker: Maker = .{ .a = a };
    const m = &maker;
    const c = s.choices();
    const i = &s.app.internet;
    switch (page) {
        .look => {
            try m.group("Mode");
            try m.row(.{ .label = "Mode", .id = .{ .what = .mode }, .words = "theme style day night automatic system light dark", .kind = .{ .minis = .{ .names = &.{ "Light", "Dark", "Auto" }, .of = .mode, .now = switch (c.mode) {
                .light => 0,
                .dark => 1,
                .auto => 2,
            } } } });
            // Three rows of the same small circles: what is chosen, or under the mouse, has its name beside them.
            try m.group("Accent colour");
            try m.colors("One colour", .accent, &prefs.Accent.ones, c.accent);
            try m.colors("Two colours", .accents, &prefs.Accent.twos, c.accent);
            try m.colors("Colour sets", .sets, &prefs.Accent.sets, c.accent);
            try m.group("");
            try m.row(.{ .label = "Wallpaper", .id = .{ .what = .wall }, .kind = .walls, .words = "background desktop image photo picture color custom import add preview gallery collection solid colour" });
            const turn = &c.wall.turn;
            try m.toggle("Change the wallpaper by itself", .turn, turn.on, "", "slideshow rotate automatic shuffle random photos every day");
            try m.button("Folder", .turn_folder, if (turn.folder.len == 0) "Choose…" else std.fs.path.basename(turn.folder), if (!turn.on) "" else if (s.turnPictures()) |some| (if (some) "" else "There are no pictures in this folder.") else "This folder isn’t there. Choose another one.");
            m.last().words = "directory photos pictures album";
            m.sub(turn.on, "Folder with wallpapers");
            try m.choice("How often", .turn_every, &.{ "Every hour", "Every day", "At every login" }, at(turn.every), "interval time change hourly daily");
            m.sub(turn.on, "How often the wallpaper changes");
            try m.group("");
            try m.row(.{ .label = "Menus", .id = .{ .what = .windows }, .kind = .{ .minis = .{ .names = &.{ "See-through", "Solid" }, .now = at(c.windows), .of = .menus } }, .words = "transparency transparent translucent blur glass effects preview" });
            m.last().help = "Colours behind a menu shine through it. Over grey or black you can hardly tell.";
            try m.group("");
            m.low = true;
            try m.jump("Motion", .effects, speed_names[nearest(&speeds, c.motion)], "animations effects reduce");
            try m.jump("Text", .type, fontNow(s), "font size typeface letters");
        },
        .lock => {
            const l = &c.lock;
            try m.group("Lock automatically");
            var now: ?usize = null;
            for (locks, 0..) |q, k| if (std.meta.eql(q, l.dark)) {
                now = k;
            };
            try m.row(.{ .label = "After the screen turns off", .id = .{ .what = .lock_dark }, .words = "timeout require password automatically", .kind = .{ .select = .{ .names = &.{ "Immediately", "After 1 minute", "After 5 minutes", "After 15 minutes", "Never" }, .now = now } } });
            if (s.app.end.sleeps.can) try m.toggle("When the computer sleeps", .lock_sleep, l.sleep, "", "suspend require password");
            try m.group("Layout");
            try m.row(.{ .label = "Lock screen layout", .id = .{ .what = .lock_layout }, .kind = .{ .minis = .{ .names = &.{ "Side by side", "Large clock", "Small clock" }, .now = at(l.layout), .of = .lock } }, .words = "clock position middle large small" });
            try m.group("");
            try m.toggle("Use the desktop wallpaper", .lock_same, l.wall.len == 0, "", "background picture image");
            if (l.wall.len > 0) {
                try m.group("");
                try m.row(.{ .label = "Lock screen wallpaper", .id = .{ .what = .wall }, .kind = .walls, .words = "background picture image photo" });
            }
            try m.group("Show");
            try m.toggle("Seconds", .lock_seconds, l.seconds, "", "clock time");
            try m.toggle("Notifications", .lock_messages, l.messages, "", "messages");
            try m.toggle("Notification previews", .lock_previews, l.previews, "When off, only the app and the number of notifications appear.", "message text words privacy");
            m.sub(l.messages, null);
            try m.toggle("Music", .lock_music, l.music, "While something plays.", "player song");
            try m.group("");
            try m.button("Lock the screen", .lock_now, "Lock now", "");
        },
        .effects => {
            try m.choice("Animation speed", .motion, &speed_names, nearest(&speeds, c.motion), "turn off animations reduce movement");
            try m.choice("Opening windows", .open, &.{ "Smooth", "Quick", "Instant" }, at(c.open), "window animation");
            m.sub(c.motion > 0, null);
            try m.button("Window animation", .demo, "Preview", "");
            m.sub(c.motion > 0, null);
        },
        .type => {
            try m.row(.{ .label = "", .id = .{ .what = .value }, .kind = .sample });
            try m.group("");
            const f = &s.families;
            try m.choice("Text size", .text_size, &size_names, at(c.text.size), "larger smaller bigger scale letters read");
            if (f.sans.len > 0) try m.row(.{ .label = "System font", .id = .{ .what = .font }, .words = "typeface family interface letters", .kind = .{ .select = .{ .names = f.sans, .now = Families.now(f.sans, c.text.font, &fonts.inter) } } });
            if (f.mono.len > 0) try m.row(.{ .label = "Monospace font", .id = .{ .what = .mono }, .help = "For the terminal, code and numbers.", .words = "typeface family fixed width code", .kind = .{ .select = .{ .names = f.mono, .now = Families.now(f.mono, c.text.mono, &fonts.mono) } } });
        },
        .panel => {
            try m.group("Position");
            try m.row(.{ .label = "Panel position", .id = .{ .what = .side }, .kind = .{ .minis = .{ .names = &.{ "Top bar", "Bottom panel" }, .now = at(c.panel.side), .of = .side } }, .words = "taskbar bottom dock macos" });
            const dock = c.panel.side == .dock;
            if (dock) try m.group("Top bar") else try m.group("");
            try fill(m, .fill, if (dock) c.panel.bar else c.panel.low, if (dock) "Top bar background" else "Panel background");
            if (dock) {
                const k = &c.panel.dock;
                try m.group("Dock");
                try m.toggle("Use the dock", .dock_on, k.on, if (k.on) "" else "Open the app menu at the top left.", "turn off hide remove no dock");
                try m.jump("Dock settings", .dock, "", "");
                m.sub(k.on, null);
            } else try m.choice("Icon size", .icons, &size_names, nearest(&icon_sizes, c.panel.icons), "panel apps large small bigger smaller");
            try m.group("Workspaces");
            try m.toggle("Use workspaces", .spaces_on, c.spaces.on, "", "virtual desktops pager turn off");
            try m.row(.{ .label = "How many", .id = .{ .what = .spaces }, .kind = .{ .count = .{ .now = c.spaces.count } }, .words = "number virtual desktops" });
            m.sub(c.spaces.on, "Number of workspaces");
            try m.choice("Show as", .spaces_as, &.{ "Dots", "Numbers" }, at(c.spaces.show), "virtual desktops panel");
            m.sub(c.spaces.on, "Show workspaces as");
            try m.group("Clock");
            try m.toggle("Show date", .date, c.panel.date, "", "calendar time");
            try m.toggle("Show seconds", .seconds, c.panel.seconds, "", "time");
            try m.choice("Font", .clock, &.{ "Monospace", "System" }, at(c.panel.clock), "time typeface jetbrains");
            m.last().full = "Clock font";
            try m.group("Memory");
            try m.choice("Show memory", .memory, &.{ "When it runs low", "Always", "Never" }, at(c.panel.memory_when), "ram usage widget taskbar warning full");
            // Always there, so nothing below it moves.
            m.last().help = "Memory runs low when more than 80% is in use.";
            try m.choice("Show as", .memory_as, &.{ "Meter", "Graph", "Number" }, at(c.panel.memory), "ram memory widget");
            m.sub(c.panel.memory_when != .never, "Show memory as");
            if (s.heard.tray.len > 0) {
                try m.group("");
                var kept: usize = 0;
                for (s.heard.tray) |id| kept += @intFromBool(has(c.tray.keep, id));
                try m.jump("Background apps", .tray, try a.print("{d} of {d} pinned", .{ kept, s.heard.tray.len }), "tray systray icons hidden taskbar");
            }
        },
        .dock => {
            const k = &c.panel.dock;
            if (!k.on) {
                try m.row(.{ .label = "", .id = .{ .what = .value }, .kind = .{ .note = "The dock is off." } });
                try m.group("");
            }
            try m.choice("Position", .dock_edge, &.{ "Left", "Bottom", "Right" }, at(k.edge), "dock side left right bottom vertical move");
            m.last().full = "Dock position";
            const edge = try a.print("Move the pointer to the {t} edge to show it.", .{k.edge});
            try m.choice("Visibility", .dock_show, &.{ "Always", "Adaptive", "Hidden" }, at(k.show), "dock hide show auto-hide intellihide intelligent taskbar");
            m.last().help = switch (k.show) {
                .always => if (k.edge == .bottom) "Windows end above it." else "Windows end beside it.",
                .adaptive => try a.print("Hides when a window covers it. {s}", .{edge}),
                .hidden => edge,
            };
            m.last().full = "Dock visibility";
            try fill(m, .dock_fill, k.fill, "Dock background");
            try m.range("Icon size", .dock_size, dock_sizes[0], dock_sizes[1], 2, @floatFromInt(k.size), " px", "dock icons bigger smaller");
            m.last().full = "Dock icon size";
            try m.range("Magnification", .dock_grow, 0, 100, 5, @floatFromInt(k.grow), "%", "dock icons zoom grow hover");
            m.last().kind.range.zero = "Off";
            m.last().help = "Icons grow as you move the pointer over them.";
            for (m.rows.items) |*r| r.off = !k.on;
        },
        .tray => {
            try m.group("Pin to the panel");
            for (s.heard.tray) |id| try app(s, m, .keep, id, has(c.tray.keep, id));
        },
        .wins => {
            try m.group("Open new windows");
            try m.row(.{ .label = "Window placement", .id = .{ .what = .place }, .kind = .{ .minis = .{ .names = &.{ "Last position and size", "Centred" }, .now = at(c.place), .of = .place } }, .words = "position placement center remember size" });
            try m.group("");
            try m.button("Saved window positions", .forget, "Forget all…", try a.print("{d} saved", .{s.places}));
            m.last().kind.button.ready = s.places > 0;
            m.last().words = "size location";
            try m.choice("Focus windows", .focus, &.{ "On click", "On hover" }, at(c.focus), "focus follows mouse pointer");
            try m.toggle("Snap to edges", .snap, c.snap, "Drag a window to the left or right edge to fill half the screen.", "tile tiling");
            try m.group("");
            try m.choice("Behind see-through apps", .through, &.{ "Wallpaper", "Other windows" }, at(c.through), "terminal ghost kitty transparency transparent translucent blur glass background");
            m.last().help = switch (c.through) {
                .wallpaper => "Apps like Ghost Kitty show the wallpaper, also over another window.",
                .windows => "Apps like Ghost Kitty show the window behind them, blurred.",
            };
            try m.group("");
            try m.toggle("Show all windows", .overview, c.overview.on, if (c.keys.overview.len == 0) "It has no shortcut. Choose one under Keyboard shortcuts." else try a.print("{s} shows them side by side. Click the one you want.", .{c.keys.overview}), "overview expose mission control switch side by side");
            if (c.spaces.on) {
                try m.choice("Windows from", .overview_all, &.{ "This workspace", "All workspaces" }, @intFromBool(c.overview.all), "overview");
                m.sub(c.overview.on, "Show windows from");
            }
        },
        .apps => {
            s.starts.look(s.app.env, &s.app.apps);
            s.defaults.look(s.app.env, &s.app.apps);
            try m.group("Default apps");
            const uses = [_]struct { files.Use, []const u8, []const u8 }{ .{ .web, "Web browser", "internet links" }, .{ .files, "Folders", "file manager" }, .{ .pics, "Images", "photos pictures" }, .{ .film, "Videos", "films movies" }, .{ .write, "Text files", "editor" }, .{ .term, "Terminal", "console" } };
            for (uses) |u| {
                const can = s.defaults.can.get(u[0]);
                if (can.len == 0) continue;
                const names = try a.alloc([]const u8, can.len);
                for (names, can) |*o, x| o.* = x.name;
                try m.row(.{ .label = u[1], .words = u[2], .id = .{ .what = std.meta.stringToEnum(What, @tagName(u[0])).? }, .kind = .{ .select = .{ .names = names, .now = s.defaults.now.get(u[0]) } } });
            }
            try m.group("");
            const n = s.starts.on.count();
            try m.jump("Open at login", .startup, try a.print("{d} app{s}", .{ n, if (n == 1) "" else "s" }), "autostart startup");
            var made: usize = 0;
            for (s.app.apps.all[0..s.app.apps.shown]) |*x| made += @intFromBool(site.ours(x.id));
            try m.jump("Websites as apps", .sites, if (made == 0) "" else try a.print("{d}", .{made}), "add web app pwa address link youtube");
            try m.choice("App menu layout", .launcher, &.{ "Grid", "List" }, at(c.launcher), "launcher start");
        },
        .startup => {
            s.starts.look(s.app.env, &s.app.apps);
            for (s.app.apps.all[0..s.app.apps.shown]) |*x| try app(s, m, .starts, x.id, s.starts.on.contains(x.id));
        },
        .sites => {
            const q = &s.sites;
            if (s.siteBrowser()) |b| {
                const busy = q.job.runs();
                try m.row(.{ .label = "Address", .id = .{ .what = .site }, .kind = .{ .field = .{ .words = q.words(), .hint = "youtube.com" } }, .words = "website web app add" });
                try m.row(.{ .label = "Make it an app", .id = .{ .what = .site_add }, .help = try a.print("It gets its own window, and a place in the dock and the app menu. {s} shows it.", .{b.app.name}), .kind = .{ .button = .{ .words = if (busy) "Wait…" else "Add", .ready = !busy and (q.len > 0 or s.editing != null and s.edit.text().len > 0) } }, .words = "website web app" });
            } else try m.row(.{ .label = "", .id = .{ .what = .value }, .kind = .{ .note = "This needs Chromium, Chrome, Brave or Helium. None of them is installed." } });
            try m.group("Your websites");
            for (s.app.apps.all[0..s.app.apps.shown]) |*x| if (site.ours(x.id)) try m.row(.{
                .label = x.name,
                .id = .{ .what = .site_remove, .n = kit.hash(x.id) },
                .help = sites.addressOf(x),
                .app = .{ .icon = x.icon, .name = x.name },
                .kind = .{ .button = .{ .words = "Remove", .ready = !q.job.runs() } },
            });
        },
        .net => {
            const link = &i.net.link;
            const name = switch (link.way) {
                .wired => "Ethernet",
                .wifi, .other => "Connection",
                .none => "Internet",
            };
            const now = if (link.way == .none) "Not connected" else "Connected";
            const help = if (link.way == .wired) try speed(a, link.speed) else "";
            const words = "wired ethernet internet ip gateway";
            if (i.radio == null) {
                try m.row(.{ .label = name, .id = .{ .what = .value }, .help = help, .words = words, .kind = .{ .value = now } });
                if (link.way != .none) try connection(s, m, false);
            } else if (link.way == .none) {
                try m.row(.{ .label = name, .id = .{ .what = .value }, .words = words, .kind = .{ .value = now } });
            } else try m.row(.{ .label = name, .id = .{ .what = .jump, .n = at(Page.wired) }, .sign = .net, .help = help, .words = words, .kind = .{ .jump = .{ .page = .wired, .value = now, .good = true } } });
            if (i.radio) |on| {
                try m.group("");
                try m.toggle("Wi-Fi", .radio, on, "", "wireless wifi networks internet ssid");
                if (s.net.known) |k| {
                    try m.toggle("Connect automatically", .known, k, "For all saved Wi-Fi networks.", "known join autoconnect wifi");
                    m.sub(on, null);
                }
                // They come and go: nothing lies below them.
                try m.group("Available networks");
                if (on) for (i.spots[0..i.count]) |*q| {
                    const joins = std.mem.eql(u8, i.joining.slice(), q.name.slice());
                    try m.row(.{ .label = q.name.slice(), .id = .{ .what = .network, .n = kit.hash(q.name.slice()) }, .help = if (joins) "Connecting…" else if (q.on) "Connected" else if (q.open) "Open network" else "Secured", .kind = .{ .network = .{ .bars = q.bars, .words = if (q.on) "Disconnect" else "Connect" } } });
                };
                if (on and i.count == 0) try m.row(.{ .label = "", .id = .{ .what = .value }, .kind = .{ .note = "No networks found yet." } });
            }
        },
        .wired => try connection(s, m, true),
        .bt => if (s.bus.there()) {
            const b = &s.bus;
            try m.toggle("Bluetooth", .bluetooth, b.on, "", "pair wireless headphones");
            try m.group("Your devices");
            for (b.devices[0..b.count]) |*d| if (d.paired or d.connected) try device(m, b.on, d);
            try m.group(if (b.finding != 0) "Nearby devices" else "");
            if (b.finding != 0) for (b.devices[0..b.count]) |*d| if (!d.paired and !d.connected and b.shown(d)) try device(m, b.on, d);
            try m.button(if (b.finding != 0) "Looking for devices…" else "Nearby devices", .find, "Find devices", "");
            m.last().off = !b.on;
            m.last().kind.button.ready = b.finding == 0;
            m.last().words = "pair new";
        },
        .sound => {
            const n = &s.app.sound.now;
            if (n.chosen(.out)) |o| try volume(m, "Volume", .out, o, if (c.loud) 150 else 100, "speaker output mute audio");
            try sounds(m, n, c.sounds.pins, .out, "Output", "Output device", "speaker playback");
            if (n.many(.out) == 0) try m.row(.{ .label = "", .id = .{ .what = .value }, .kind = .{ .note = "No output device found." } });
            try m.toggle("Allow volume above 100%", .loud, c.loud, "Higher levels can distort the sound.", "amplification boost louder");
            if (n.many(.in) > 0) {
                try sounds(m, n, c.sounds.pins, .in, "Input", "Input device", "record microphone");
                if (n.chosen(.in)) |o| {
                    try volume(m, "Microphone", .in, o, 100, "level test");
                    m.last().kind.volume.hears = if (o.muted) 0 else s.app.sound.level;
                }
            }
            const l = &c.sounds.loud;
            try m.group("System sounds");
            try own(m, "Startup and volume changes", .own_sound, c.sounds.interaction, l.interaction, "system sounds interaction feedback tap click startup boot chime mute");
            try own(m, "Notifications", .message_sound, c.sounds.messages, l.messages, "system sounds message alert ping mute");
            try own(m, "Alarms and timers", .alarm_sound, true, l.alarm, "system sounds clock ring wake");
            const last = &m.last().kind.volume;
            last.sign = .fixed;
            last.least = @TypeOf(l.*).least_alarm;
            var playing: usize = 0;
            for (n.slice()) |*o| playing += @intFromBool(o.kind == .app);
            try m.group("");
            if (n.card_count > 0) try m.jump("Device profiles", .ways, "", "analog digital stereo duplex IEC958 HDMI surround card configuration output input");
            try m.jump("Volume by app", .mixer, if (playing == 0) "Nothing playing" else try a.print("{d} app{s}", .{ playing, if (playing == 1) "" else "s" }), "mixer application louder quieter");
        },
        .ways => {
            const n = &s.app.sound.now;
            for (n.cardsNow()) |*card| {
                var names: std.ArrayList([]const u8) = .empty;
                var now: ?usize = null;
                for (n.waysNow()) |*w| if (w.card == card.key) {
                    if (w.on) now = names.items.len;
                    try names.append(a, w.words.slice());
                };
                try m.row(.{ .label = card.name.slice(), .id = .{ .what = .way, .n = card.key }, .kind = .{ .select = .{ .names = names.items, .now = now, .wide = ways_wide } } });
            }
            try m.row(.{ .label = "", .id = .{ .what = .value }, .kind = .{ .note = if (n.card_count == 0) "No sound device found." else "How a device is connected to your PC. If one is silent or sounds wrong, try another profile." } });
        },
        .mixer => {
            // More of them come while something plays.
            for ([_]sound.Kind{ .app, .rec }) |kind| {
                if (kind == .rec and s.app.sound.now.many(.rec) > 0) try m.group("Using the microphone");
                for (s.app.sound.now.slice()) |*o| if (o.kind == kind) {
                    const x = s.app.apps.owner(o.id.slice()) orelse s.app.apps.owner(o.name.slice());
                    const name = if (x) |q| q.name else o.name.slice();
                    try volume(m, name, if (kind == .app) .volume else .recording, o, 100, "");
                    m.last().id.n = o.key;
                    m.last().app = .{ .icon = if (x) |q| q.icon else o.id.slice(), .name = name };
                };
            }
            if (s.app.sound.now.many(.app) + s.app.sound.now.many(.rec) == 0) try m.row(.{ .label = "", .id = .{ .what = .value }, .kind = .{ .note = "Apps appear here while they play sound or use the microphone." } });
        },
        .screen => {
            try m.row(.{ .label = "Displays", .id = .{ .what = .monitor }, .kind = .monitors, .words = "monitor external screen" });
            if (s.screenNow()) |o| {
                const d = s.displayNow().?;
                const mode = o.mode(&d);
                try m.group("");
                try brightness(m, s.lamps.find(o.name.slice()));
                try m.choice("Scale", .scale, &prefs.Prefs.Display.scale_names, d.scaleAt(), "display size dpi scaling hidpi fractional");
                const sizes = o.sizes(a);
                const names = try a.alloc([]const u8, sizes.len);
                var now: ?usize = null;
                for (names, sizes, 0..) |*q, z, k| {
                    q.* = screens.dots(a, z);
                    if (z[0] == mode.width and z[1] == mode.height) now = k;
                }
                try m.row(.{ .label = "Resolution", .id = .{ .what = .size }, .words = "display picture size", .kind = .{ .select = .{ .names = names, .now = now } } });
                const rates = o.rates(a, .{ mode.width, mode.height });
                const words = try a.alloc([]const u8, rates.len);
                now = null;
                for (words, rates, 0..) |*q, r, k| {
                    q.* = screens.hertz(a, r, rates);
                    if (r == mode.rate) now = k;
                }
                try m.row(.{ .label = "Refresh rate", .id = .{ .what = .rate }, .words = "Hz frequency frames per second", .kind = .{ .select = .{ .names = words, .now = now } } });
            }
            try m.group("");
            try m.toggle("Night light", .night, c.night.on and s.can_warm, "Give the display a warmer tint.", "blue light yellow orange evening eyes temperature redshift shift");
            if (!s.can_warm) {
                const row = m.last();
                row.off = true;
                row.reason = true;
                row.help = "The graphics driver of this computer can’t tint the display.";
            }
            try m.range("Warmth", .warmth, 0, 100, 1, @floatFromInt(c.night.warmth), "%", "night light color temperature");
            m.sub(c.night.on and s.can_warm, "Night light warmth");
        },
        .power => {
            if (s.bus.mode) |mode| {
                const names = [_][]const u8{ "Power saver", "Balanced", "Performance" };
                try m.row(.{ .label = "Power mode", .id = .{ .what = .power }, .words = "battery cpu energy profile", .kind = .{ .select = .{ .names = try a.dupe([]const u8, names[0..if (s.bus.fast) 3 else 2]), .now = at(mode) } } });
            }
            try m.group("When you are away");
            try minutes(m, "Turn off the screen", .dark, &darks, c.rest.dark, "Video apps can keep the screen on.", "display black idle dim timeout");
            const sleep = s.app.end.sleeps.can;
            if (sleep) try minutes(m, "Sleep", .sleep, &sleeps, c.rest.sleep, "Apps can keep the computer awake while they play music or videos.", "suspend standby idle");
            try m.group("");
            // One that is to put to sleep what can't does nothing.
            if (sleep) {
                try m.choice("Power button", .button, &buttons, at(c.rest.button), "press computer off suspend");
            } else try m.choice("Power button", .button, buttons[1..], if (c.rest.button == .off) 0 else 1, "press computer off");
        },
        .bell => {
            const n = &c.notify;
            try m.toggle("Do not disturb", .quiet, n.quiet, "No banners and no sounds. Notifications wait in the list.", "quiet silence dnd mute");
            try m.toggle("Group by app", .group, n.group, "", "stack");
            try m.toggle("Notification previews", .words, n.words, "When off, banners show the title but not the text.", "message text words privacy");
            const top = if (n.place) |w| w == .top_right else c.panel.side != .bottom;
            try m.group("Banners");
            const stays = prefs.Prefs.Notify.stays;
            try m.range("Duration", .stay, stays[0], stays[1], 1, @floatFromInt(n.stay), " s", "popup timeout seconds");
            m.last().full = "Banner duration";
            try m.row(.{ .label = "Position", .id = .{ .what = .corner }, .kind = .{ .minis = .{ .names = &.{ "Bottom right", "Top right" }, .now = @intFromBool(top), .of = .corner } }, .words = "banner corner place where top bottom preview test notification" });
            try m.group("Allow notifications from");
            for (s.heard.notify) |id| try app(s, m, .mute, id, !has(n.muted, id));
            try m.group("During Do not disturb, still allow");
            for (s.heard.notify) |id| if (!has(n.muted, id)) try app(s, m, .heard, id, has(n.through, id));
        },
        .clip => {
            const q = &c.clip;
            try m.toggle("Clipboard history", .clip_on, q.on, "Keep a list of items you copy.", "paste manager");
            try m.choice("Number of items", .clip_most, &.{ "50", "100", "500" }, switch (q.most) {
                50 => 0,
                100 => 1,
                else => 2,
            }, "history limit");
            m.sub(q.on, null);
            try m.toggle("Include images", .clip_pictures, q.pictures, "", "screenshots pictures");
            m.sub(q.on, null);
            try m.toggle("Keep history after a restart", .clip_stay, q.stay, "", "");
            m.sub(q.on, null);
            try m.toggle("Exclude passwords", .clip_secrets, !q.secrets, "Only those the app marks as sensitive.", "secrets");
            m.sub(q.on, null);
            try m.group("");
            try m.button("Clear clipboard and history", .clip_clear, "Clear…", try a.print("{d} item{s} in history", .{ s.copies, if (s.copies == 1) "" else "s" }));
            m.last().kind.button.ready = s.copies > 0;
            m.last().words = "delete copied";
        },
        .privacy => {
            const q = &s.privacy;
            for (std.enums.values(privacy.Device)) |d| {
                try m.group("");
                const on = q.on(d);
                const words = switch (d) {
                    .camera => "webcam video permission allow block",
                    .microphone => "mic record listen permission allow block",
                };
                const all: What = switch (d) {
                    .camera => .camera,
                    .microphone => .microphone,
                };
                // Where cameras can't be turned off as a whole, there is no switch that would do nothing.
                const can = d == .microphone or q.cameras != null;
                try m.row(.{
                    .label = if (d == .camera) "Camera" else "Microphone",
                    .id = .{ .what = all },
                    .kind = if (can) .{ .toggle = on } else .{ .value = "" },
                    .sign = if (d == .camera) .camera else .mic,
                    .words = words,
                    .strong = true,
                });
                const each: What = switch (d) {
                    .camera => .camera_app,
                    .microphone => .microphone_app,
                };
                const used = try q.apps(a, d);
                for (used) |*u| {
                    try app(s, m, each, u.key, u.may);
                    const r = m.last();
                    r.off = !on;
                    r.words = words;
                    if (u.now and on) r.now = "In use now" else if (u.last) |last_time| r.help = try lately(a, last_time, s.app.now, c.panel.twelve);
                    if (!u.direct) continue;
                    // A switch that can't keep its word isn't shown.
                    r.kind = .{ .value = "" };
                    r.help = if (can) "It takes the camera without asking, so it can’t be turned off alone. Only the switch above stops it." else "It takes the camera without asking, so it can’t be turned off here.";
                }
                if (used.len == 0 and on) try m.row(.{ .label = "", .id = .{ .what = .value, .n = @backingInt(d) }, .kind = .{ .note = "No app has used it yet." } });
            }
            try m.group("");
            try m.row(.{ .label = "Screen", .id = .{ .what = .value, .n = kit.hash("screen") }, .kind = .{ .value = "" }, .sign = .screen, .strong = true, .words = "share record capture" });
            const films = try q.films(a);
            for (films) |id| {
                const x = s.app.apps.owner(id);
                const name = if (x) |o| o.name else if (id.len == 0) "Apps without a name" else id;
                try m.row(.{ .label = name, .id = .{ .what = .records, .n = kit.hash(id) }, .kind = .{ .button = .{ .words = "Ask again" } }, .help = "May record the screen without asking again.", .words = "share record capture permission", .app = .{ .icon = if (x) |o| o.icon else id, .name = name } });
            }
            try m.row(.{ .label = if (films.len == 0) "All apps" else "All other apps", .id = .{ .what = .value, .n = kit.hash("others") }, .kind = .{ .value = "" }, .help = "They ask before they record the screen." });
            try m.group("");
            try m.row(.{ .label = "Recent files", .id = .{ .what = .value, .n = kit.hash("recent") }, .kind = .{ .value = "" }, .sign = .time, .strong = true });
            try m.toggle("Remember recent files", .recent, c.recent, "For the menus in the dock, and the apps that opened them.", "history documents opened");
            try m.button("Clear what was remembered", .recent_clear, "Clear…", "The files themselves stay.");
            m.last().words = "recent files history documents delete";
        },
        .keys => {
            const k = &c.keyboard;
            const all = s.layoutsNow();
            const names = try a.alloc([]const u8, all.len);
            var now: ?usize = null;
            for (names, all, 0..) |*o, l, n| {
                o.* = l.title;
                if (std.mem.eql(u8, l.name, s.app.layout())) now = n;
            }
            try m.row(.{ .label = "Keyboard layout", .id = .{ .what = .layout }, .words = "language input", .kind = .{ .select = .{ .names = names, .now = now } } });
            try m.jump("Keyboard shortcuts", .shortcuts, "", "hotkeys bindings");
            try m.jump("Text replacement", .shorts, if (k.short.len == 0) "" else try a.print("{d}", .{k.short.len}), "short words snippets abbreviation expand autotext phrase");
            try m.group("Key repeat");
            try m.range("Delay before repeat", .delay, 150, 600, 10, @floatFromInt(k.delay), " ms", "typing hold");
            try m.range("Repeats per second", .repeat, 10, 60, 1, @floatFromInt(k.rate), "", "typing speed");
            try m.row(.{ .label = "Test key repeat", .id = .{ .what = .trying }, .kind = .{ .field = .{ .words = "", .hint = "Hold a key here" } }, .words = "test" });
        },
        .shorts => {
            const q = &s.shorts;
            try m.row(.{ .label = "When you type", .id = .{ .what = .short }, .kind = .{ .field = .{ .words = q.from.slice(), .hint = "addr" } }, .words = "short word" });
            try m.row(.{ .label = "Replace it with", .id = .{ .what = .short_to }, .kind = .{ .field = .{ .words = q.to.slice(), .hint = "12 Long Road" } }, .words = "long phrase text" });
            const some = struct {
                fn some(now: *const Settings, what: What, words: []const u8) bool {
                    return std.mem.trim(u8, if (now.editing != null and now.editing.?.what == what) now.edit.text() else words, " \t").len > 0;
                }
            }.some;
            try m.row(.{ .label = "Add it", .id = .{ .what = .short_add }, .help = "It is replaced in every app once you press Space, Enter or a punctuation key.", .kind = .{ .button = .{ .words = "Add", .ready = some(s, .short, q.from.slice()) and some(s, .short_to, q.to.slice()) } } });
            try m.group("Your replacements");
            for (c.keyboard.short) |x| try m.row(.{
                .label = x.from,
                .id = .{ .what = .short_remove, .n = kit.hash(x.from) },
                .help = x.to,
                .kind = .{ .button = .{ .words = "Remove" } },
            });
        },
        .shortcuts => {
            try m.group("Desktop");
            inline for (shortcuts, 0..) |q, n| {
                const now = @field(c.keys, q.field);
                if (q.of == .window and shortcuts[n - 1].of != .window) try m.group("Windows");
                try m.row(.{ .label = q.title, .id = .{ .what = .keys, .n = n }, .kind = .{ .keys = now }, .words = try a.print("binding keybinding keys hotkey {s} {s}", .{ q.words, now }) });
            }
            try m.group("Workspaces");
            const many = c.desks();
            const numbers = if (many > 9) "1–9, 0" else try a.print("1–{d}", .{if (many > 1) many else c.spaces.count});
            for ([_][2][]const u8{
                .{ "Go to a workspace", try a.print("Super + {s}", .{numbers}) },
                .{ "Next or previous workspace", "Super + Ctrl + ← or →" },
                .{ "Send window to a workspace", try a.print("Super + Shift + {s}", .{numbers}) },
                .{ "Switch workspace and take the window along", "Super + Ctrl + Shift + ← or →" },
            }, 0..) |q, n| {
                try m.row(.{ .label = q[0], .id = .{ .what = .space_keys, .n = n }, .kind = .{ .fixed = q[1] }, .words = "binding keys hotkey virtual desktop switch", .off = many < 2 });
            }
            try m.group("");
            try m.button("Restore default shortcuts", .reset_keys, "Restore…", "");
            m.last().kind.button.ready = !prefs.same(prefs.Prefs.Keys, c.keys, .{});
        },
        .mouse => {
            const q = &c.mouse;
            try m.group("Pointer colour");
            try m.row(.{ .label = "Pointer colour", .id = .{ .what = .pointer }, .kind = .{ .minis = .{ .names = &.{ "White", "Black" }, .now = at(q.pointer), .of = .pointer } }, .words = "cursor arrow theme color preview" });
            try m.group("");
            try m.choice("Primary button", .main, &.{ "Left", "Right" }, at(q.main), "left handed switch");
            try m.range("Double-click interval", .double, 200, 800, 50, @floatFromInt(q.double), " ms", "");
            try m.range("Pointer speed", .speed, 0, 100, 1, @floatFromInt(q.speed), "%", "sensitivity cursor dpi");
            try m.toggle("Mouse acceleration", .accelerate, !q.constant, "", "constant pointer speed precise gaming");
            try m.range("Scroll speed", .wheel, 0, 100, 1, @floatFromInt(q.scroll), "%", "");
            try m.toggle("Shake to find the pointer", .shake, q.find, "", "cursor large bigger lost locate mouse");
            try m.toggle("Natural scrolling", .natural, q.natural, "", "reverse wheel direction");
            try m.group("");
            try m.jump("Touchpad", .touchpad, "", "trackpad laptop");
        },
        .touchpad => {
            try m.toggle("Tap to click", .tap, c.touchpad.tap, "", "trackpad");
            try m.toggle("Disable while typing", .typing, c.touchpad.typing, "", "trackpad accidental palm");
        },
        .time => {
            try m.choice("Time format", .twelve, &.{ "12-hour", "24-hour" }, @intFromBool(!c.panel.twelve), "clock am pm");
            const all = s.zonesNow();
            const names = try a.alloc([]const u8, all.len);
            var now: ?usize = null;
            for (names, all, 0..) |*o, z, n| {
                o.* = files.town(a, z);
                if (std.mem.eql(u8, z, s.zone.slice())) now = n;
            }
            try m.row(.{ .label = "Time zone", .id = .{ .what = .zone }, .words = "clock region city", .kind = .{ .select = .{ .names = names, .now = now } } });
        },
        .users => {
            const q = &s.accounts;
            q.start(s.app.env, s.app.live);
            const me = q.me();
            try m.row(.{ .label = "Your picture", .id = .{ .what = .hue }, .words = "profile avatar photo picture colour color", .kind = .{ .me = .{ .name = me.name.slice(), .words = if (me.trusted) "Can use sudo" else if (me.known) "Can’t use sudo" else "", .is = c.me } } });
            try m.group("");
            try m.button("Picture", .face, "Choose…", "");
            m.last().words = "profile avatar photo image upload own face";
            if (q.can()) {
                try m.row(.{ .label = "Name", .id = .{ .what = .me_name }, .kind = .{ .field = .{ .words = me.name.slice(), .hint = "Your name" } }, .words = "full real user" });
            } else try m.fact("Name", me.name.slice(), "full real user");
            if (s.renames) {
                try m.row(.{ .label = "Username", .id = .{ .what = .me_login }, .kind = .{ .field = .{ .words = s.loginSoon(), .hint = me.login.slice() } }, .help = if (s.next_login.len > 0) try a.print("Restart to finish. Until then it is {s}.", .{me.login.slice()}) else "", .words = "user account login rename" });
            } else try m.fact("Username", me.login.slice(), "user account login");
            try m.button("Password", .password, "Change…", "");
            m.last().words = "change passwd log in sudo security";
            if (s.itself) |on| try m.toggle("Log in automatically", .no_password, on, "No password when the computer starts. The lock screen still asks.", "automatic login autologin without password passwordless");
            try m.group("Other users");
            for (q.others()) |*p| try m.row(.{ .label = p.name.slice(), .id = .{ .what = .other, .n = p.uid }, .kind = .{ .value = p.login.slice() }, .face = shared.lookOf(a, shared.place, p.uid).me, .words = "account people family" });
        },
        .info => {
            if (s.app.live) s.pc.look(s.app.gpa, s.app.env);
            const p = &s.pc;
            try m.row(.{ .label = "RyOS", .id = .{ .what = .value }, .kind = .brand });
            try m.group("Device");
            try m.row(.{ .label = "Device name", .id = .{ .what = .name }, .kind = .{ .field = .{ .words = p.name.slice() } }, .words = "hostname computer" });
            try m.fact("Processor", p.processor.slice(), "cpu");
            try m.fact("Memory", p.memory.slice(), "ram");
            try m.fact("Graphics", p.graphics.slice(), "gpu");
            try m.fact("Storage", p.storage.slice(), "disk space");
            try m.group("System");
            try m.fact("Version", p.version.slice(), "release build");
            if (s.backs) |all| try m.jump("Snapshots", .back, if (all.len == 0) "None yet" else try a.print("{d}", .{all.len}), "go back undo update restore rollback");
            try m.fact("Desktop", "Ryokenstein", "ryo-cage ryo-style");
            try m.fact("Session", "Wayland", "");
            try m.fact("Architecture", p.kind.slice(), "");
        },
        .back => {
            const all = s.backs orelse &.{};
            if (s.backs == null) try m.row(.{ .label = "", .id = .{ .what = .value }, .kind = .{ .note = "This system has no snapshots." } }) else {
                try m.row(.{ .label = "RyOS as it is now", .id = .{ .what = .snapshot }, .kind = .{ .button = .{ .words = "Take a snapshot", .ready = s.doing == .nothing } }, .help = "Before each update RyOS takes one by itself.", .words = "create make new save" });
            }
            try m.group("Go back to");
            for (all) |*b| {
                const about = if (b.version.len > 0) try a.print("{s} · RyOS {s}", .{ b.words.slice(), b.version.slice() }) else b.words.slice();
                try m.row(.{
                    .label = try moment(a, b.at, c.panel.twelve),
                    .id = .{ .what = if (b.next) .dont_go else .go_back, .n = b.number },
                    .help = if (b.next) "Restart to finish. Then RyOS is as it was." else about,
                    .kind = .{ .button = .{ .words = if (b.next) "Don’t go back" else "Go back…", .ready = s.doing == .nothing } },
                });
            }
        },
    }
    try m.close();
    return m.groups.items;
}

/// "26 December, 14:02"
/// When an app used something last: "Last used yesterday, 18:20". The older it is, the less exact.
fn lately(a: Allocator, then: i64, now: clock.Local, twelve: bool) ![]const u8 {
    const t = clock.local(then);
    const days = clock.number(.{ .year = now.year, .month = now.month, .day = now.day }) - clock.number(.{ .year = t.year, .month = t.month, .day = t.day });
    var b: [16]u8 = undefined;
    const hour = clock.time(t.hour, t.minute, twelve, &b);
    if (days == 0) return a.print("Last used today, {s}", .{hour});
    if (days == 1) return a.print("Last used yesterday, {s}", .{hour});
    if (days > 1 and days < 7) return a.print("Last used on {s}", .{clock.long_weekdays[t.weekday]});
    return a.print("Last used on {d} {s}", .{ t.day, clock.months[t.month - 1] });
}
pub fn moment(a: Allocator, at_: i64, twelve: bool) ![]const u8 {
    const t = clock.local(at_);
    const day = clock.months[t.month - 1];
    if (twelve) return a.print("{d} {s}, {d}:{d:0>2} {s}", .{ t.day, day, (t.hour + 11) % 12 + 1, t.minute, if (t.hour < 12) "AM" else "PM" });
    return a.print("{d} {s}, {d:0>2}:{d:0>2}", .{ t.day, day, t.hour, t.minute });
}

const buttons = [_][]const u8{ "Sleep", "Shut down", "Nothing" };
const icon_sizes = [_]u16{ 20, 24, 28 };
const size_names = [_][]const u8{ "Small", "Default", "Large" };
/// The font that is really used.
fn fontNow(s: *const Settings) []const u8 {
    const f = &s.families;
    const name = s.choices().text.font;
    return f.sans[Families.now(f.sans, name, &fonts.inter) orelse return name];
}
const dns_names = [_][]const u8{ "Automatic", "Cloudflare", "Google", "Quad9", "Custom" };

pub fn has(all: []const []const u8, id: []const u8) bool {
    for (all) |o| if (std.mem.eql(u8, o, id)) return true;
    return false;
}

fn app(s: *const Settings, m: *Maker, what: What, id: []const u8, on: bool) !void {
    const x = s.app.apps.owner(id);
    const name = if (x) |q| q.name else id;
    try m.row(.{ .label = name, .id = .{ .what = what, .n = kit.hash(id) }, .kind = .{ .toggle = on }, .app = .{ .icon = if (x) |q| q.icon else id, .name = name } });
}
/// What there is to know and to choose about the connection in use.
fn connection(s: *Settings, m: *Maker, link: bool) !void {
    const i = &s.app.internet;
    const n = &i.net;
    if (n.link.way == .none) return m.row(.{ .label = "", .id = .{ .what = .value }, .kind = .{ .note = "Not connected" } });
    if (i.dns) |d| try m.row(.{ .label = "DNS provider", .id = .{ .what = .dns }, .words = "nameserver address", .kind = .{ .select = .{ .names = if (d == .own) &dns_names else dns_names[0..4], .now = at(d) } } });
    if (s.net.metered) |on| try m.toggle("Metered connection", .metered, on, "Apps may use less data on this network.", "data limit");
    try m.group("Details");
    try m.fact("IPv4 address", n.link.here.slice(), "ip");
    try m.fact("Router", n.link.router.slice(), "gateway");
    if (link) try m.fact("Link speed", try speed(m.a, n.link.speed), "");
    try m.fact("Received", try bytes(m.a, n.total[0]), "traffic data usage bandwidth");
    try m.fact("Sent", try bytes(m.a, n.total[1]), "traffic data usage bandwidth");
}
fn device(m: *Maker, on: bool, d: *const @import("bus.zig").Device) !void {
    const name = if (d.name.len > 0) d.name.slice() else "Unnamed device";
    const help = if (d.busy) (if (d.connected) "Disconnecting…" else if (d.paired) "Connecting…" else "Pairing…") else if (d.connected) "Connected" else if (d.paired) "Paired" else "New";
    try m.row(.{ .label = name, .id = .{ .what = .device, .n = kit.hash(d.path.slice()) }, .help = help, .off = !on, .kind = .{ .button = .{ .words = if (d.connected) "Disconnect" else if (d.paired) "Connect" else "Pair", .ready = !d.busy } } });
}
fn sounds(m: *Maker, n: *const sound.State, pins: []const []const u8, kind: sound.Kind, group: []const u8, label: []const u8, words: []const u8) !void {
    try m.group(group);
    for (n.items()) |*o| if (o.kind == kind) try m.row(.{
        .label = o.name.slice(),
        .id = .{ .what = if (kind == .out) .out_device else .in_device, .n = o.key },
        .full = try m.a.print("{s}: {s}", .{ label, o.name.slice() }),
        .words = words,
        .kind = .{ .device = .{ .chosen = o.chosen, .pinned = @import("../app.zig").holds(pins, o.id.slice()) } },
    });
    // Said once, for both.
    if (kind == .out and n.many(kind) > 0) try m.row(.{ .label = "", .id = .{ .what = .value }, .kind = .{ .note = "Pinned devices appear in the sound menu." } });
}
/// One of the desktop's own sounds.
fn own(m: *Maker, label: []const u8, what: What, on: bool, now: u8, words: []const u8) !void {
    try m.row(.{ .label = label, .id = .{ .what = what }, .words = words, .kind = .{ .volume = .{ .now = now, .most = 100, .muted = !on or now == 0 } } });
}
/// The display's own light. One that can't be changed from here says so, and why.
fn brightness(m: *Maker, o: ?*const lamps.One) !void {
    const how = if (o) |q| q.how else .looking;
    // How bright one is that has gone silent isn't known.
    const now: u8 = if (how == .can or how == .looking) (if (o) |q| q.to else 0) else 0;
    try m.row(.{
        .label = "Brightness",
        .id = .{ .what = .brightness },
        .words = "light dim backlight monitor",
        .off = how != .can,
        .reason = how != .can,
        .help = switch (how) {
            .can, .looking => "",
            .none => "Use the buttons on the display to change brightness.",
            .silent => "The display isn’t responding. Try turning on DDC/CI in its menu.",
            .forbidden => "RyOS has no permission to change brightness. Use the buttons on the display.",
        },
        .kind = .{ .range = .{ .low = 0, .high = 100, .now = @floatFromInt(now), .zero = if (how == .can) null else "" } },
    });
}
/// A speaker and a microphone may have the same number.
pub fn deviceKey(o: *const sound.One) u64 {
    return o.key *% 2 +% @intFromBool(o.kind == .in);
}
fn volume(m: *Maker, label: []const u8, what: What, o: *const sound.One, most: u16, words: []const u8) !void {
    try m.row(.{ .label = label, .id = .{ .what = what }, .words = words, .kind = .{ .volume = .{ .now = o.volume, .most = most, .muted = sound.quiet(o), .sign = if (o.kind == .in or o.kind == .rec) .mic else .speaker } } });
}

/// "2.5 Gbit/s".
fn speed(a: Allocator, mbit: u32) ![]const u8 {
    if (mbit == 0) return "";
    if (mbit < 1000) return a.print("{d} Mbit/s", .{mbit});
    return if (mbit % 1000 == 0) a.print("{d} Gbit/s", .{mbit / 1000}) else a.print("{d}.{d} Gbit/s", .{ mbit / 1000, mbit % 1000 / 100 });
}
fn bytes(a: Allocator, n: u64) ![]const u8 {
    const f: f64 = @floatFromInt(n);
    if (n == 0) return "";
    return if (f >= 1e9) a.print("{d:.1} GB", .{f / 1e9}) else if (f >= 1e6) a.print("{d:.0} MB", .{f / 1e6}) else a.print("{d:.0} KB", .{@ceil(f / 1e3)});
}

test "numbers for people" {
    const t = std.testing;
    var arena: std.heap.ArenaAllocator = .init(t.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    try t.expectEqualStrings("2.5 Gbit/s", try speed(a, 2500));
    try t.expectEqualStrings("1 Gbit/s", try speed(a, 1000));
    try t.expectEqualStrings("866 Mbit/s", try speed(a, 866));
    try t.expectEqualStrings("8.4 GB", try bytes(a, 8_400_000_000));
    try t.expectEqualStrings("12 MB", try bytes(a, 12_000_000));
}
