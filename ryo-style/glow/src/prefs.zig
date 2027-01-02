//! What a person can choose: `~/.config/ryo/settings.zon`. The panel reads it when it starts and each
//! time it changes, and writes it when apps are dragged about; Settings writes it. What the window program reads of it
//! too is in `ryo-cage/parts/choices`, as is how the file is read and changed. What is here is this shell's own.

const std = @import("std");
const choices = @import("choices");
const walls = @import("walls");

/// The colour, or the two, of what can be chosen. Everything else is grey.
pub const Accent = choices.Accent;
/// Where the panel is. `dock`: a thin bar at the top, and the apps in a dock at an edge of their own (`Dock.edge`).
pub const Side = enum { dock, bottom };
/// What the bar, the dock or the panel at the bottom stands on: nothing but the desktop, soft glass, or a ground of its own.
/// `adaptive`: glass, and a ground of its own while a window fills the screen, so nothing shines through beside the work.
pub const Fill = enum { clear, glass, adaptive, solid };

/// So many workspaces there can be.
pub const most_spaces = 10;

pub const Prefs = struct {
    mode: choices.Mode = .dark,
    accent: Accent = .pond,
    /// What opens: frosted glass, or solid.
    windows: Windows = .glass,
    through: choices.Through = .wallpaper,
    /// Thousandths of a second. 0: nothing moves.
    motion: u16 = 130,
    panel: Panel = .{},
    spaces: Spaces = .{},
    launcher: enum { grid, list } = .grid,
    text: Text = .{},
    me: Me = .{},
    /// The sound may go up to 150.
    loud: bool = false,
    /// What the desktop itself may be heard with.
    sounds: struct {
        /// What one's own hand made: a tap after the volume was changed, and the sound after the computer was started.
        interaction: bool = true,
        messages: bool = true,
        /// How loud each of them is, in hundredths of what everything is set to.
        loud: Loud = .{},
        /// The devices to change to right in the sound menu: their names in the sound server.
        pins: []const []const u8 = &.{},
    } = .{},
    /// Kept on the panel, in this order. The names of their .desktop files, without the ending.
    /// A file or a folder stands there by its id.
    pins: []const []const u8 = &.{ "buzz", "folio", "tally", "watchtower", "lull", "firefox", "ghost-kitty", "ryo-settings" },
    /// The files and folders among them (links.zig).
    files: []const File = &.{},
    /// Null: the first twelve of `pins`.
    favourites: ?[]const []const u8 = null,
    /// Those that lie together among the favourites. There a folder stands by its id.
    folders: []const Folder = &.{},
    notify: Notify = .{},
    /// Which background apps stay on the panel, the rest waits behind the arrow.
    tray: struct { keep: []const []const u8 = &.{} } = .{},

    // What the window program does.
    open: choices.Open = .quick,
    wall: Wall = .{},
    place: choices.Place = .last,
    focus: choices.Focus = .hover,
    /// A window dragged to a side of the screen fills half of it.
    snap: bool = true,
    overview: choices.Overview = .{},
    mouse: choices.Mouse = .{},
    touchpad: choices.Touchpad = .{},
    keyboard: choices.Keyboard = .{},
    keys: choices.Keys = .{},
    rest: choices.Rest = .{},
    lock: Lock = .{},
    night: choices.Night = .{},
    displays: []const choices.Display = &.{},
    trial: ?choices.Display = null,
    clip: Clip = .{},
    /// Files that were opened are remembered, for the menus in the dock and in apps. Other programs are told (outside.zig, qt.zig).
    recent: bool = true,

    pub const Windows = enum { glass, solid };
    pub const Spaces = struct {
        on: bool = true,
        count: u8 = 6,
        /// How the panel shows them.
        show: enum { dots, numbers } = .dots,
    };

    /// The desktop's wallpaper.
    pub fn wallName(p: *const Prefs) []const u8 {
        return if (p.wall.name.len > 0) p.wall.name else p.firstWall();
    }
    /// The one that comes with the colours isn't written down, so other colours bring their own.
    /// Who chooses one wants to keep it: it doesn't change by itself any more.
    pub fn setWall(p: *Prefs, name: []const u8) void {
        p.wall.turn.on = false;
        p.wall.name = if (std.mem.eql(u8, name, p.firstWall())) "" else name;
    }
    /// The one the colours come with. It is there also when all others are gone.
    pub fn firstWall(p: *const Prefs) []const u8 {
        return @tagName(walls.first(p.accent));
    }
    /// What the lock screen shows: its own, or the desktop's.
    pub fn lockWall(p: *const Prefs) []const u8 {
        return if (p.lock.wall.len > 0) p.lock.wall else p.wallName();
    }

    /// What the person is known by (face.zig).
    pub const Me = struct {
        /// Which of six skies their letter stands on.
        hue: u8 = 0,
        /// A picture of theirs: its file in `~/.local/share/ryo/faces`.
        photo: []const u8 = "",
        /// The letter all the same: the picture can come back.
        letter: bool = false,

        /// Empty: it is the letter.
        pub fn shown(m: *const Me) []const u8 {
            return if (m.letter) "" else m.photo;
        }
    };
    pub const File = struct { id: []const u8, path: []const u8 };
    pub const Folder = struct { id: []const u8, name: []const u8, apps: []const []const u8 };

    pub const Wall = struct {
        /// As `choices.Wall` says.
        name: []const u8 = "",
        /// Those that were used, the last one first.
        used: []const []const u8 = &.{},
        /// It changes by itself: pictures out of a folder, one after the other (turns.zig).
        turn: Turn = .{},

        pub const most_used = 12;
        pub const Turn = struct {
            on: bool = false,
            /// From / on. Empty: none was chosen yet.
            folder: []const u8 = "",
            every: @import("turn").Every = .day,
        };
    };

    /// How words look: in our own programs, and in every other that asks what the desktop likes.
    pub const Text = struct {
        /// The family for words.
        font: []const u8 = choices.Text.words,
        /// The one whose letters are all as wide as each other.
        mono: []const u8 = code,
        size: choices.Text.Size = .normal,

        pub const code = "JetBrains Mono";

        pub fn sane(x: *Text) void {
            if (!choices.Text.family(x.font)) x.font = choices.Text.words;
            if (!choices.Text.family(x.mono)) x.mono = code;
        }
    };

    /// The locked screen (lock.zig), and when the window program locks by itself.
    pub const Lock = struct {
        /// The time at the left edge, or in the middle: large, or small above the picture.
        layout: enum { beside, large, small } = .beside,
        seconds: bool = false,
        /// What waits: which apps, and how many messages. `previews`: with their words.
        messages: bool = true,
        previews: bool = false,
        /// The song, while something plays.
        music: bool = true,
        /// Its picture. Empty: the desktop's.
        wall: []const u8 = "",
        dark: ?u16 = (choices.Lock{}).dark,
        sleep: bool = (choices.Lock{}).sleep,
    };

    pub const Clip = struct {
        on: bool = true,
        /// So many things are kept: 50, 100 or 500.
        most: u16 = 100,
        pictures: bool = true,
        /// They are still there after a restart.
        stay: bool = true,
        /// What an app marks as secret is kept too.
        secrets: bool = false,
        /// Another number each time somebody empties it in Settings: then the panel does it.
        cleared: u64 = 0,
    };

    pub const Notify = struct {
        /// Nothing pops up; messages are still kept.
        quiet: bool = false,
        /// The messages of one app lie together.
        group: bool = true,
        /// What a message says may be seen while it pops up.
        words: bool = true,
        /// Seconds a message stays.
        stay: u8 = 6,
        /// The apps that stay silent.
        muted: []const []const u8 = &.{},
        /// The apps that come through while it is quiet.
        through: []const []const u8 = &.{},
        /// Where messages come up. Until it is chosen: at the panel's side of the screen.
        place: ?enum { bottom_right, top_right } = null,

        /// The shortest and the longest `stay`.
        pub const stays = [2]u8{ 1, 10 };
    };

    pub const Loud = struct {
        interaction: u8 = 100,
        messages: u8 = 100,
        /// Clock reads this one here, for its alarms and timers.
        alarm: u8 = 100,

        /// One that nobody hears wakes nobody.
        pub const least_alarm = 10;
    };

    pub const Panel = struct {
        side: Side = .dock,
        dock: Dock = .{},
        /// What the bar at the top stands on, and the panel at the bottom. The dock has its own.
        bar: Fill = .clear,
        low: Fill = .adaptive,
        /// How large the apps are.
        icons: u8 = 24,
        /// When memory is shown.
        memory_when: enum { low, always, never } = .low,
        /// And how.
        memory: Memory = .meter,
        date: bool = true,
        seconds: bool = false,
        /// Twelve hours, with AM and PM.
        twelve: bool = false,
        /// Which of the two fonts of the desktop the clock is in.
        clock: enum { mono, text } = .mono,

        pub const Memory = enum { meter, graph, number };

        pub const Dock = struct {
            /// Turned off, the way to all apps is at the left end of the bar.
            on: bool = true,
            edge: Edge = .bottom,
            fill: Fill = .clear,
            /// Always there; out of the way while a window lies on its place; or only when it is called.
            show: enum { always, adaptive, hidden } = .adaptive,
            /// How large its icons are.
            size: u8 = 28,
            /// How much they grow under the mouse, in hundredths. 0: they don't.
            grow: u8 = 50,

            pub const Edge = enum { left, bottom, right };
            /// The smallest and the largest size.
            pub const sizes = [2]u8{ 16, 64 };
        };
    };

    /// How many workspaces there are. Turned off: one, and with it no way to another.
    pub fn desks(p: *const Prefs) u8 {
        return if (p.spaces.on) p.spaces.count else 1;
    }

    /// Whatever the file said, these are numbers that work.
    pub fn sane(p: *Prefs) void {
        p.motion = @min(p.motion, choices.slowest);
        const loud = &p.sounds.loud;
        inline for (.{ &loud.interaction, &loud.messages, &loud.alarm }) |v| v.* = @min(v.*, 100);
        loud.alarm = @max(loud.alarm, Loud.least_alarm);
        p.panel.dock.size = std.math.clamp(p.panel.dock.size, Panel.Dock.sizes[0], Panel.Dock.sizes[1]);
        p.panel.dock.grow = @min(p.panel.dock.grow, 100);
        p.panel.icons = std.math.clamp(p.panel.icons, 16, 32);
        p.spaces.count = std.math.clamp(p.spaces.count, 1, most_spaces);
        p.notify.stay = std.math.clamp(p.notify.stay, Notify.stays[0], Notify.stays[1]);
        p.clip.most = if (p.clip.most < 75) 50 else if (p.clip.most < 300) 100 else 500;
        p.wall.used = p.wall.used[0..@min(p.wall.used.len, Wall.most_used)];
    }
};

comptime {
    choices.agrees(Prefs);
}

pub const Store = choices.Store(Prefs);

const t = std.testing;

test "two colours bring their wallpaper until another one is chosen, and the lock screen shows the desktop's until it has its own" {
    var p: Prefs = .{};
    p.accent = .blue_orange;
    try t.expectEqualStrings("afterglow", p.wallName());
    p.accent = .green;
    try t.expectEqualStrings("still", p.wallName());
    p.setWall("dawn");
    try t.expectEqualStrings("dawn", p.wallName());
    try t.expectEqualStrings("dawn", p.lockWall());
    p.setWall("still");
    try t.expect(p.wall.name.len == 0);
    p.lock.wall = "#336698";
    try t.expectEqualStrings("#336698", p.lockWall());
}
