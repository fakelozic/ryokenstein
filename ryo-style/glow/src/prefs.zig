//! What a person can choose: `~/.config/ryo/settings.zon`. The panel reads it when it starts and each
//! time it changes, and writes it when apps are dragged about; Settings writes it, and the window program
//! reads it too. What the file leaves out stays as built in.

const std = @import("std");
const zui = @import("zui");
const entries = @import("entries.zig");
const walls = @import("walls");
const sys = zui.os.sys;
const linux = std.os.linux;

/// The colour, or the two, of what can be chosen. Everything else is grey.
pub const Accent = @import("accent").Accent;
pub const Mode = enum { dark, light, auto };
/// Where the panel is. `dock`: a thin bar at the top, and the apps in a dock at an edge of their own (`Dock.edge`).
pub const Side = enum { dock, bottom };
/// What the bar, the dock or the panel at the bottom stands on: nothing but the desktop, soft glass, or a ground of its own.
/// `adaptive`: glass, and a ground of its own while a window fills the screen, so nothing shines through beside the work.
pub const Fill = enum { clear, glass, adaptive, solid };

/// So many workspaces there can be.
pub const most_spaces = 10;

pub const Prefs = struct {
    mode: Mode = .dark,
    accent: Accent = .pond,
    /// What opens: frosted glass, or solid.
    windows: Windows = .glass,
    /// What is seen through an app that asks for glass, such as a terminal: the wallpaper, or what really lies behind it.
    through: enum { wallpaper, windows } = .wallpaper,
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

    // What the window program does. `ryo-style/briefs/CAGE.md` says how each is meant.
    /// How windows open: slowly growing, at once but softly, or without any motion.
    open: enum { smooth, quick, instant } = .quick,
    wall: Wall = .{},
    /// Where a new window goes: where it was the last time, or into the middle.
    place: enum { last, middle } = .last,
    focus: enum { click, hover } = .hover,
    /// A window dragged to a side of the screen fills half of it.
    snap: bool = true,
    /// The key that shows all windows side by side: whether there is such, and whether those of the other workspaces are
    /// among them.
    overview: struct { on: bool = true, all: bool = false } = .{},
    mouse: Mouse = .{},
    touchpad: struct {
        tap: bool = true,
        /// It is quiet while somebody types.
        typing: bool = true,
    } = .{},
    keyboard: Keyboard = .{},
    keys: Keys = .{},
    rest: Rest = .{},
    lock: Lock = .{},
    night: Night = .{},
    /// The screens that were changed; others are as they like it best.
    displays: []const Display = &.{},
    /// Tried out for a moment: it counts more than the one with its name in `displays`.
    trial: ?Display = null,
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
        /// One of ours (walls.zig), a solid colour ("#336698"), or of the person's own: "own:" and the file's name.
        /// Empty: the one that comes with the colours.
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
        font: []const u8 = "Inter",
        /// The one whose letters are all as wide as each other.
        mono: []const u8 = "JetBrains Mono",
        size: enum { small, normal, large } = .normal,

        /// Longer names than this no program here can hold.
        pub const most = 64;

        /// How much larger words are than they were designed.
        pub fn factor(t_: *const Text) f32 {
            return switch (t_.size) {
                .small => 13.0 / 14.0,
                .normal => 1,
                .large => 16.0 / 14.0,
            };
        }
        fn sane(t_: *Text) void {
            const built_in: Text = .{};
            if (!good(t_.font)) t_.font = built_in.font;
            if (!good(t_.mono)) t_.mono = built_in.mono;
        }
        /// It is told to other programs, so it is a name and nothing else.
        fn good(name: []const u8) bool {
            if (name.len == 0 or name.len > most or !std.unicode.utf8ValidateSlice(name)) return false;
            for (name) |c| if (c < ' ' or c == '\'' or c == '"' or c == '\\' or c == 0x7f) return false;
            return true;
        }
    };

    pub const Mouse = struct {
        /// Which button is the first one.
        main: enum { left, right } = .left,
        /// What the pointer is made of; the line around it is the other one.
        pointer: enum { white, black } = .white,
        /// 0 to 100. 50: as the mouse says.
        speed: u8 = 50,
        /// The pointer goes as far as the hand, however fast that is.
        constant: bool = true,
        /// Thousandths of a second between two clicks that count as one double click.
        double: u16 = 400,
        /// 0 to 100. 40: as the mouse says.
        scroll: u8 = 40,
        /// What is seen moves with the fingers.
        natural: bool = false,
        /// Shaking it makes the pointer large for a moment.
        find: bool = true,
    };

    pub const Keyboard = struct {
        /// The name XKB knows it by: "us", "de". Empty: the computer's own (`App.layout`).
        layout: []const u8 = "",
        /// Thousandths of a second a key is held before it counts again.
        delay: u16 = 250,
        /// So often a second from then on.
        rate: u8 = 35,
        /// Words that become longer ones once they are typed.
        short: []const Short = &.{},
    };
    pub const Short = struct { from: []const u8, to: []const u8 };

    /// "Super + Shift + S". Empty: none.
    pub const Keys = struct {
        search: []const u8 = "Super + Space",
        desktop: []const u8 = "Super + D",
        settings: []const u8 = "Super + I",
        clipboard: []const u8 = "Super + V",
        capture: []const u8 = "Super + Shift + S",
        lock: []const u8 = "Super + L",
        close: []const u8 = "Super + Q",
        fullscreen: []const u8 = "Super + Shift + F",
        maximize: []const u8 = "Super + F",
        minimize: []const u8 = "Super + Page Down",
        files: []const u8 = "Super + E",
        browser: []const u8 = "Super + B",
        terminal: []const u8 = "Super + Enter",
        overview: []const u8 = "Super + W",
        colour: []const u8 = "Super + Shift + C",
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
        /// So many minutes after the screen went dark. Null: never.
        dark: ?u16 = 0,
        /// Before the computer sleeps.
        sleep: bool = true,
    };

    /// When nobody is there, in minutes. 0: never.
    pub const Rest = struct {
        dark: u16 = 10,
        sleep: u16 = 30,
        /// What the button on the computer does.
        button: enum { sleep, off, nothing } = .sleep,
    };

    pub const Display = struct {
        /// What the screen is called: "DP-1".
        name: []const u8,
        /// Its dots. 0: as many as it likes best.
        width: u16 = 0,
        height: u16 = 0,
        /// Pictures in a thousand seconds: 59940. 0: as it likes best.
        rate: u32 = 0,
        /// In hundredths: one of `scales`.
        scale: u16 = 100,

        /// Below 100 more has room. 90 and 75 are whole numbers in the 120ths the desktop is measured in, as all others.
        pub const scales = [_]u16{ 75, 90, 100, 125, 150, 175, 200 };

        /// What a list of them says, and which of them this one is.
        pub const scale_names = names: {
            var all: [scales.len][]const u8 = undefined;
            for (&all, scales) |*n, x| n.* = std.fmt.comptimePrint("{d}%", .{x});
            break :names all;
        };
        pub fn scaleAt(d: *const Display) usize {
            return std.mem.findScalar(u16, &scales, d.scale) orelse std.mem.findScalar(u16, &scales, 100).?;
        }

        /// The nearest one there is.
        fn sane(d: *Display) void {
            var best = scales[0];
            for (scales) |x| if (@max(x, d.scale) - @min(x, d.scale) < @max(best, d.scale) - @min(best, d.scale)) {
                best = x;
            };
            d.scale = best;
        }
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

    /// The night light: a warmer picture.
    pub const Night = struct {
        on: bool = false,
        warmth: u8 = 50,
    };

    /// Whatever the file said, these are numbers that work.
    fn sane(p: *Prefs) void {
        p.motion = @min(p.motion, 1000);
        const loud = &p.sounds.loud;
        inline for (.{ &loud.interaction, &loud.messages, &loud.alarm }) |v| v.* = @min(v.*, 100);
        loud.alarm = @max(loud.alarm, Loud.least_alarm);
        p.panel.dock.size = std.math.clamp(p.panel.dock.size, Panel.Dock.sizes[0], Panel.Dock.sizes[1]);
        p.panel.dock.grow = @min(p.panel.dock.grow, 100);
        p.night.warmth = @min(p.night.warmth, 100);
        p.panel.icons = std.math.clamp(p.panel.icons, 16, 32);
        p.spaces.count = std.math.clamp(p.spaces.count, 1, most_spaces);
        p.notify.stay = std.math.clamp(p.notify.stay, Notify.stays[0], Notify.stays[1]);
        p.mouse.speed = @min(p.mouse.speed, 100);
        p.mouse.scroll = @min(p.mouse.scroll, 100);
        p.mouse.double = std.math.clamp(p.mouse.double, 200, 800);
        p.keyboard.delay = std.math.clamp(p.keyboard.delay, 150, 600);
        p.keyboard.rate = std.math.clamp(p.keyboard.rate, 10, 60);
        p.clip.most = if (p.clip.most < 75) 50 else if (p.clip.most < 300) 100 else 500;
        p.wall.used = p.wall.used[0..@min(p.wall.used.len, Wall.most_used)];
        p.text.sane();
        if (p.trial) |*d| d.sane();
    }
};

/// The file, and the folder watched for changes to it.
pub const Store = struct {
    gpa: std.mem.Allocator,
    folder: ?sys.Path,
    fd: sys.fd_t = -1,
    /// What the words of `now` lie in.
    arena: std.heap.ArenaAllocator,
    now: Prefs = .{},
    /// What the file held when it was last read or written.
    seen: u64 = 0,

    const name = "settings.zon";
    const most = 256 << 10;

    pub fn init(gpa: std.mem.Allocator, env: sys.Environ) Store {
        var s: Store = .{ .gpa = gpa, .folder = sys.appFolder(env, "XDG_CONFIG_HOME", ".config", "ryo") catch null, .arena = .init(gpa) };
        const folder = &(s.folder orelse return s);
        sys.makePath(folder.slice(), 0o700) catch {};
        // Watched before it is read, so a change in between isn't missed.
        if (sys.check(linux.inotify_init1(linux.IN.NONBLOCK | linux.IN.CLOEXEC))) |fd| {
            s.fd = @intCast(fd);
            _ = linux.inotify_add_watch(s.fd, folder.z(), linux.IN.MOVED_TO | linux.IN.CLOSE_WRITE | linux.IN.ONLYDIR);
        } else |_| {}
        _ = s.read();
        return s;
    }

    pub fn deinit(s: *Store) void {
        if (s.fd >= 0) sys.close(s.fd);
        s.arena.deinit();
    }

    /// Something changed in the folder. True: the choices are others now.
    pub fn again(s: *Store) bool {
        var buf: [4096]u8 align(8) = undefined;
        while ((sys.read(s.fd, &buf) catch 0) > 0) {}
        return s.read();
    }

    fn read(s: *Store) bool {
        const text = s.words(s.gpa) orelse return false;
        defer s.gpa.free(text);
        const print = std.hash.Wyhash.hash(0, text) | 1;
        if (print == s.seen) return false;
        s.seen = print;
        var arena: std.heap.ArenaAllocator = .init(s.gpa);
        const got = parse(arena.allocator(), text) orelse {
            // A mistake in the file: what was chosen before stays.
            arena.deinit();
            return false;
        };
        s.arena.deinit();
        s.arena = arena;
        s.now = got;
        return true;
    }

    /// What the file says now.
    fn words(s: *const Store, a: std.mem.Allocator) ?[]const u8 {
        const folder = &(s.folder orelse return null);
        const path = sys.Path.join(&.{ folder.slice(), name }) catch return null;
        return zui.os.private_file.readAlloc(a, path.z(), most, null) catch null;
    }

    /// Changes something, and keeps it. The lists may lie anywhere. Another program may have changed
    /// something else a moment ago: only what is different in `next` is changed in the file.
    pub fn set(s: *Store, next: Prefs) void {
        // One after the other, whoever writes.
        const lock = s.wait();
        defer if (lock) |fd| sys.close(fd);
        var arena: std.heap.ArenaAllocator = .init(s.gpa);
        const kept, const text = s.changed(arena.allocator(), next) catch {
            arena.deinit();
            return;
        };
        s.arena.deinit();
        s.arena = arena;
        s.now = kept;
        s.seen = std.hash.Wyhash.hash(0, text) | 1;
        const folder = &(s.folder orelse return);
        const path = sys.Path.join(&.{ folder.slice(), name }) catch return;
        zui.os.private_file.replace(path.slice(), text) catch {};
    }

    fn changed(s: *Store, a: std.mem.Allocator, next: Prefs) !struct { Prefs, []const u8 } {
        const none: Prefs = .{};
        const text = whole: {
            const old = s.words(a) orelse break :whole try entries.change(Prefs, a, ".{}\n", &none, &next);
            const there = try a.dupeSentinel(u8, old, 0);
            break :whole entries.change(Prefs, a, there, &s.now, &next) catch |err| {
                if (err != error.Broken) return err;
                // Nobody can read it, but a person may still want what is in it.
                s.aside(old);
                break :whole try entries.change(Prefs, a, ".{}\n", &none, &next);
            };
        };
        return .{ parse(a, text) orelse return error.Broken, text };
    }
    fn aside(s: *const Store, text: []const u8) void {
        const folder = &(s.folder orelse return);
        const path = sys.Path.join(&.{ folder.slice(), name ++ ".broken" }) catch return;
        zui.os.private_file.replace(path.slice(), text) catch {};
    }

    fn wait(s: *const Store) ?sys.fd_t {
        const folder = &(s.folder orelse return null);
        const path = sys.Path.join(&.{ folder.slice(), ".settings.lock" }) catch return null;
        const fd = zui.os.private_file.forLock(path.z()) catch return null;
        const alone = 2; // LOCK_EX
        while (linux.errno(linux.flock(fd, alone)) == .INTR) {}
        return fd;
    }
};

pub const same = entries.same;

/// The same once more, all of it in `a`.
pub fn copy(T: type, a: std.mem.Allocator, v: T) !T {
    switch (@typeInfo(T)) {
        .pointer => |p| {
            const out = try a.alloc(p.child, v.len);
            for (out, v) |*o, i| o.* = try copy(p.child, a, i);
            return out;
        },
        .@"struct" => |s| {
            var out = v;
            inline for (s.field_names) |f| @field(out, f) = try copy(@FieldType(T, f), a, @field(v, f));
            return out;
        },
        else => return v,
    }
}

pub fn parse(a: std.mem.Allocator, text: []const u8) ?Prefs {
    const source = a.dupeSentinel(u8, text, 0) catch return null;
    var p = entries.read(Prefs, a, source) catch return null;
    p.sane();
    const displays = a.dupe(Prefs.Display, p.displays) catch return null;
    for (displays) |*d| d.sane();
    p.displays = displays;
    return p;
}

const t = std.testing;

test "what is chosen is kept, and another's change is seen once" {
    const testing_dir = zui.os.private_file.testing_dir;
    const dir = try testing_dir.make("ryo-prefs");
    defer testing_dir.removeTree(dir.slice()) catch {};
    var line: [300]u8 = undefined;
    const block = [_:null]?[*:0]const u8{(try std.fmt.bufPrintSentinel(&line, "XDG_CONFIG_HOME={s}", .{dir.slice()}, 0)).ptr};
    const env: sys.Environ = .{ .block = &block };
    var a: Store = .init(t.allocator, env);
    defer a.deinit();
    var b: Store = .init(t.allocator, env);
    defer b.deinit();
    try t.expectEqual(Side.dock, a.now.panel.side);

    var next = a.now;
    next.panel.side = .bottom;
    next.pins = &.{ "one", "tw\"o" };
    a.set(next);
    try t.expectEqualStrings("tw\"o", a.now.pins[1]);
    // Its own change is no news.
    try t.expect(!a.again());
    try t.expect(b.again());
    try t.expect(!b.again());
    try t.expectEqual(Side.bottom, b.now.panel.side);
    try t.expectEqual(2, b.now.pins.len);
    try t.expectEqual(null, b.now.favourites);

    // What is left out is as built in; numbers that make no sense are pulled in; a mistake changes nothing.
    const file = try sys.Path.join(&.{ dir.slice(), "ryo", "settings.zon" });
    try zui.os.private_file.replace(file.slice(), ".{ .spaces = .{ .count = 99 }, .motion = 60000, .accent = .green }");
    try t.expect(b.again());
    try t.expect(b.now.spaces.count == 10 and b.now.motion == 1000 and b.now.accent == .green and b.now.panel.side == .dock);
    try zui.os.private_file.replace(file.slice(), ".{ .accent = .green, ");
    try t.expect(!b.again());
    try t.expect(b.now.accent == .green and b.now.motion == 1000);
    // One that nobody can read is put aside, and what was chosen before stays with what is chosen now.
    next = b.now;
    next.pins = &.{"one"};
    b.set(next);
    try t.expect(b.now.accent == .green and b.now.motion == 1000 and b.now.pins.len == 1);
    const aside = try zui.os.private_file.readAlloc(t.allocator, (try sys.Path.join(&.{ dir.slice(), "ryo", "settings.zon.broken" })).z(), 1000, null);
    defer t.allocator.free(aside);
    try t.expectEqualStrings(".{ .accent = .green, ", aside);
    // A word this version doesn't know costs only itself, and stays.
    try zui.os.private_file.replace(file.slice(), ".{ .accent = .violet, .motion = 200 }");
    try t.expect(b.again());
    try t.expect(b.now.accent == (Prefs{}).accent and b.now.motion == 200);
}

test "what nobody chose isn't written, and what a newer version wrote stays" {
    const testing_dir = zui.os.private_file.testing_dir;
    const dir = try testing_dir.make("ryo-prefs-only");
    defer testing_dir.removeTree(dir.slice()) catch {};
    var line: [300]u8 = undefined;
    const block = [_:null]?[*:0]const u8{(try std.fmt.bufPrintSentinel(&line, "XDG_CONFIG_HOME={s}", .{dir.slice()}, 0)).ptr};
    var s: Store = .init(t.allocator, .{ .block = &block });
    defer s.deinit();
    var next = s.now;
    next.pins = &.{"folio"};
    s.set(next);
    const file = try sys.Path.join(&.{ dir.slice(), "ryo", "settings.zon" });
    var arena: std.heap.ArenaAllocator = .init(t.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var text = try zui.os.private_file.readAlloc(a, file.z(), 4000, null);
    // The compositor takes a name for a choice, and then the keyboard of the computer no longer counts.
    try t.expect(std.mem.find(u8, text, "folio") != null and std.mem.find(u8, text, "layout") == null and std.mem.find(u8, text, "motion") == null);
    try zui.os.private_file.replace(file.slice(), ".{ .tomorrow = .{ .x = 3 }, .accent = .violet, .displays = .{.{ .name = \"A\", .scale = 65530 }} }");
    try t.expect(s.again());
    try t.expectEqual(200, s.now.displays[0].scale);
    next = s.now;
    next.keyboard.layout = "de";
    s.set(next);
    text = try zui.os.private_file.readAlloc(a, file.z(), 4000, null);
    for ([_][]const u8{ ".tomorrow = .{ .x = 3 }", ".accent = .violet", "\"de\"" }) |w| try t.expect(std.mem.find(u8, text, w) != null);
}

test "two programs change different things, and nothing is lost" {
    const testing_dir = zui.os.private_file.testing_dir;
    const dir = try testing_dir.make("ryo-prefs-two");
    defer testing_dir.removeTree(dir.slice()) catch {};
    var line: [300]u8 = undefined;
    const block = [_:null]?[*:0]const u8{(try std.fmt.bufPrintSentinel(&line, "XDG_CONFIG_HOME={s}", .{dir.slice()}, 0)).ptr};
    const env: sys.Environ = .{ .block = &block };
    var panel: Store = .init(t.allocator, env);
    defer panel.deinit();
    var settings: Store = .init(t.allocator, env);
    defer settings.deinit();

    var a = panel.now;
    a.pins = &.{ "folio", "tape" };
    panel.set(a);
    // It hasn't heard of the other's change yet.
    var b = settings.now;
    b.panel.seconds = true;
    b.keyboard.layout = "de";
    settings.set(b);
    try t.expectEqual(2, settings.now.pins.len);
    a = panel.now;
    a.panel.side = .bottom;
    a.displays = &.{.{ .name = "DP-1", .scale = 130 }};
    panel.set(a);
    try t.expect(panel.now.panel.seconds and panel.now.panel.side == .bottom);
    try t.expectEqualStrings("de", panel.now.keyboard.layout);
    try t.expectEqual(125, panel.now.displays[0].scale);
    _ = settings.again();
    try t.expect(settings.now.panel.side == .bottom and settings.now.panel.seconds and settings.now.pins.len == 2);
    try t.expect(same(Prefs, settings.now, panel.now));

    // One that is newer than this program may say more than it knows.
    const file = try sys.Path.join(&.{ dir.slice(), "ryo", "settings.zon" });
    try zui.os.private_file.replace(file.slice(), ".{ .accent = .pink, .tomorrow = 3, .notify = .{ .stay = 90 }, .panel = .{ .memory = .graph, .memory_when = .never }, .mouse = .{ .double = 9000 } }");
    try t.expect(panel.again());
    try t.expect(panel.now.accent == .pink and panel.now.notify.stay == 10 and panel.now.panel.memory == .graph and panel.now.mouse.double == 800);
    // Not shown, it is remembered how it was.
    try t.expect(panel.now.panel.memory_when == .never);
}

test "many write at the same time" {
    const testing_dir = zui.os.private_file.testing_dir;
    const dir = try testing_dir.make("ryo-prefs-many");
    defer testing_dir.removeTree(dir.slice()) catch {};
    var line: [300]u8 = undefined;
    const block = [_:null]?[*:0]const u8{(try std.fmt.bufPrintSentinel(&line, "XDG_CONFIG_HOME={s}", .{dir.slice()}, 0)).ptr};
    const env: sys.Environ = .{ .block = &block };
    const Writer = struct {
        fn mouse(e: sys.Environ) void {
            var s: Store = .init(std.heap.page_allocator, e);
            defer s.deinit();
            for (0..40) |i| {
                var n = s.now;
                n.mouse.speed = @intCast(i + 1);
                s.set(n);
            }
        }
        fn keys(e: sys.Environ) void {
            var s: Store = .init(std.heap.page_allocator, e);
            defer s.deinit();
            for (0..40) |i| {
                var n = s.now;
                n.keyboard.rate = @intCast(i + 11);
                s.set(n);
            }
        }
    };
    const one = try std.Thread.spawn(.{}, Writer.mouse, .{env});
    const two = try std.Thread.spawn(.{}, Writer.keys, .{env});
    one.join();
    two.join();
    var s: Store = .init(t.allocator, env);
    defer s.deinit();
    try t.expect(s.now.mouse.speed == 40 and s.now.keyboard.rate == 50);
}

test "a font is a name and nothing else, or it is ours" {
    const long = @as([Prefs.Text.most + 1]u8, @splat('x'));
    for ([_][]const u8{ "", "a'b", "a\"b", "a\\b", "a\nb", "\xff", &long }) |bad| {
        var x: Prefs.Text = .{ .font = bad, .mono = bad };
        x.sane();
        try t.expectEqualStrings("Inter", x.font);
        try t.expectEqualStrings("JetBrains Mono", x.mono);
    }
    var x: Prefs.Text = .{ .font = "Noto Sans", .mono = long[1..] };
    x.sane();
    try t.expectEqualStrings("Noto Sans", x.font);
    try t.expectEqualStrings(long[1..], x.mono);
}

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

test "a scale is the nearest there is" {
    for ([_][2]u16{ .{ 0, 75 }, .{ 80, 75 }, .{ 85, 90 }, .{ 94, 90 }, .{ 97, 100 }, .{ 130, 125 }, .{ 65535, 200 } }) |q| {
        var d: Prefs.Display = .{ .name = "A", .scale = q[0] };
        d.sane();
        try t.expectEqual(q[1], d.scale);
    }
}
