//! What the panel and all that opens from it know, and what happens when something is pressed. The views
//! draw it and change it; `main.zig` lets the news in.

const std = @import("std");
const zui = @import("zui");
const look = @import("look.zig");
const folders = @import("folders.zig");
const links = @import("links.zig");
const Trail = @import("trail.zig").Trail;
const prefs = @import("prefs.zig");
const signs = @import("signs.zig");
const clock = @import("clock.zig");
const apps_mod = @import("apps");
const walls = @import("walls");
const recent = @import("recent");
const desk_mod = @import("desk.zig");
const Desk = desk_mod.Desk;
const Window = desk_mod.Window;
const Icons = @import("pictures").icons.Icons;
const Secret = @import("admin.zig").Secret;
const Memory = @import("memory.zig").Memory;
const Launcher = @import("launcher.zig").Launcher;
const Sound = @import("sound.zig").Sound;
const Internet = @import("internet.zig").Internet;
const Bar = @import("bar.zig").Bar;
const Dock = @import("dock.zig").Dock;
const Notes = @import("notify.zig").Notes;
const Pictures = @import("pictures").named.Pictures;
const tray_mod = @import("tray.zig");
const Clip = @import("clip.zig").Clip;
const End = @import("end.zig").End;
const Shares = @import("share.zig").Shares;
const Grabs = @import("grabs.zig").Grabs;
const Choose = @import("share_view.zig").Choose;
const starts = @import("starts.zig");
const defaults = @import("settings/files.zig");
const fault_mod = @import("fault.zig");
const question = @import("question.zig");
const kit = @import("kit.zig");

const Ui = zui.Ui;
const Rect = zui.draw.Rect;
const Track = zui.motion.Track;
const sys = zui.os.sys;
const Allocator = std.mem.Allocator;

/// What hangs at the panel. One at a time.
pub const Open = enum { none, launcher, power, memory, calendar, sound, internet, energy, bell, more, clipboard, sharing, timer };

/// Names that are kept for a moment: of an app, mostly.
pub const Name = @import("line").Name;

pub const Deed = enum {
    open,
    admin,
    favourite,
    /// A file kept on the panel, or its folder.
    file,
    beside,
    pin,
    folder,
    new_window,
    /// All its windows side by side, to take one.
    all_windows,
    /// What the app itself offers there: which one, says the item.
    offer,
    /// A file that was opened with it lately (`App.recents`): which one, says the item.
    recent,
    close,
    /// Opens the menu beside it, whose rows are the two after this one: which workspace, says the item.
    move,
    to,
    everywhere,
    monitor,
    edit,
    hide_dock,
    rename,
    apart,
    out,
    /// These are of the desktop's own menus: board.zig does them.
    paste,
    undo,
    wallpaper,
    displays,
    show,
    copy,
    remove,
};

/// The menu of the right mouse button.
/// The files that were opened lately with the app whose menu is open. They are looked up when it opens, and not again.
pub const Recents = struct {
    arena: std.heap.ArenaAllocator,
    all: []const One = &.{},

    pub const One = struct { path: [:0]const u8, words: []const u8 };
    pub const most = 5;
    /// A person notices a tenth of a second. Who hasn't answered by then isn't waited for.
    const patience = 30 * std.time.ns_per_ms;

    fn look(s: *Recents, gpa: std.mem.Allocator, env: sys.Environ, app: *const apps_mod.App) void {
        _ = s.arena.reset(.retain_capacity);
        s.all = &.{};
        const a = s.arena.allocator();
        s.set(recent.of(gpa, a, env, .{ .id = app.id, .name = app.name, .exec = app.exec }, most, patience)) catch {};
    }
    /// Two with the same name are told apart by their folders.
    pub fn set(s: *Recents, paths: []const [:0]const u8) !void {
        const a = s.arena.allocator();
        const out = try a.alloc(One, @min(paths.len, most));
        for (out, paths[0..out.len], 0..) |*o, p, i| {
            const name = std.fs.path.basename(p);
            const twice = for (paths[0..out.len], 0..) |q, k| {
                if (k != i and std.mem.eql(u8, std.fs.path.basename(q), name)) break true;
            } else false;
            o.* = .{ .path = p, .words = if (twice) try a.print("{s} ({s})", .{ name, std.fs.path.basename(std.fs.path.dirname(p) orelse "") }) else name };
        }
        s.all = out;
    }
};

pub const Menu = struct {
    app: Name = .{},
    /// Where it opens: beside the mouse, or over the app on the panel.
    x: f32,
    y: ?f32,
    /// It belongs to the dock, and stands on it.
    dock: bool = false,
    /// Each one that opens is another.
    number: u8 = 0,
    /// The menu of an app in the background: its rows are in `App.tray`.
    tray: u32 = 0,
    items: [@max(6 + Recents.most + apps_mod.most_offers, 1 + prefs.most_spaces)]Item = undefined,
    len: usize = 0,
    /// The menu beside its row "Move to workspace" is open too, and since when the mouse is on another row.
    side: bool = false,
    left: ?u64 = null,
    /// The mouse was on that row already: it opens when the mouse comes, not again after Escape.
    there: bool = false,

    pub const Item = struct { deed: Deed, words: []const u8, off: bool = false, line: bool = false, nth: u8 = 0, on: bool = false };

    pub fn add(m: *Menu, i: Item) void {
        m.items[m.len] = i;
        m.len += 1;
    }
};

/// "Open it with sudo?", a network's password, what an app may see, whether one that hangs should be ended, or whether the
/// computer should be turned off.
pub const Ask = struct {
    what: enum { admin, wifi, root, share, stuck, restart, off, leave } = .admin,
    /// The app, or the network.
    app: Name = .{},
    /// What a program wants root for (polkit_words.zig), which of those that wait it is, and whose password it takes:
    /// empty for one's own.
    action: Name = .{},
    words: Name = .{},
    line: Name = .{},
    number: u32 = 0,
    whose: Name = .{},
    /// Why it didn't work, and more about it if somebody said so.
    fault: fault_mod.Fault = .password,
    why: Name = .{},
    secret: Secret = .{},
    state: enum { waits, trying, wrong } = .waits,
    /// Wrong ones, one after the other. After five it waits until then.
    tries: u8 = 0,
    until: u64 = 0,
    left: u8 = 0,
    /// The letters can be read; and all of them are picked.
    shown: bool = false,
    all: bool = false,
    /// What Tab went to.
    on: question.On = .nothing,
    moves: question.Moves = .{},
    choose: Choose = .{},

    pub fn way(a: *const Ask) ?Way {
        return switch (a.what) {
            .restart => .restart,
            .off => .off,
            .leave => .leave,
            .admin, .wifi, .root, .share, .stuck => null,
        };
    }
    /// It wants something typed.
    pub fn typed(a: *const Ask) bool {
        return a.way() == null and a.what != .share and a.what != .stuck;
    }
    /// Letters go in, in place of those that are picked.
    pub fn add(a: *Ask, words: []const u8) void {
        if (!a.typed() or a.state == .trying or a.until != 0 or words.len == 0) return;
        const before = a.secret.len;
        if (a.all) a.secret.wipe();
        a.secret.add(words);
        if (a.secret.len == 0) a.shown = false;
        if (a.secret.len != before or a.all) a.state = .waits;
        a.all = false;
    }
    /// After too many. True: it says something else now.
    pub fn waited(a: *Ask, now: u64) bool {
        if (a.until == 0) return false;
        const left: u8 = @intCast(@min(255, (a.until -| now + std.time.ns_per_s - 1) / std.time.ns_per_s));
        if (left == a.left) return false;
        a.left = left;
        if (left == 0) {
            a.until = 0;
            a.state = .waits;
        }
        return true;
    }
    pub fn next(a: *const Ask, now: u64) ?u64 {
        return if (a.until > now) a.until - (a.until - now - 1) / std.time.ns_per_s * std.time.ns_per_s else null;
    }
    /// It can be tried.
    pub fn can(a: *const Ask) bool {
        if (a.what == .share) return a.choose.pick != null and a.state != .trying;
        return a.secret.len > 0 and a.state != .trying and a.until == 0;
    }
    /// The last letter goes, or all.
    pub fn back(a: *Ask, every: bool) void {
        if (!a.typed() or a.state == .trying or a.until != 0 or a.secret.len == 0) return;
        if (every or a.all) a.secret.wipe() else a.secret.back();
        if (a.secret.len == 0) a.shown = false;
        a.all = false;
        a.state = .waits;
    }
    /// It wasn't the right one. A network's is kept, for one letter is often all that is wrong; one's own goes.
    pub fn refused(a: *Ask, now: u64) void {
        a.fault = .password;
        a.state = .wrong;
        a.tries +|= 1;
        if (a.what == .wifi) {
            a.all = a.secret.len > 0;
            return;
        }
        a.secret.wipe();
        a.shown = false;
        if (a.tries < 5) return;
        a.tries = 0;
        a.until = now + 10 * std.time.ns_per_s;
    }
    /// It didn't work, for this reason. Only a wrong password counts as a try.
    pub fn failed(a: *Ask, h: fault_mod.Heard, now: u64) void {
        a.why = .of(h.why);
        if (h.fault == .password) return a.refused(now);
        a.fault = h.fault;
        a.state = .wrong;
        // A network's may well be right.
        if (a.what == .wifi) return;
        a.secret.wipe();
        a.shown = false;
    }
};

/// An app in the hand. The lists are as they would be if it was let go now.
pub const Held = struct {
    id: Name,
    from: From,
    over: Over = .nothing,
    k: usize = 0,
    /// Where the mouse is, on the screen.
    x: f32,
    y: f32,
    pins: std.ArrayList([]const u8) = .empty,
    favourites: std.ArrayList([]const u8) = .empty,
    /// The background apps on the panel.
    keep: std.ArrayList([]const u8) = .empty,
    folders: []const folders.Folder = &.{},
    /// Held over the middle of a favourite for a moment: let go, the two lie together.
    onto: Name = .{},
    /// Where it is now, if that counts only when the hand stays there.
    next: ?Next = null,
    /// The words of all three: the choices may change, and be freed, while it is in the hand.
    words: std.heap.ArenaAllocator,
    /// Taken in the lower half of the app menu.
    low: bool = false,

    fn fill(h: *Held, gpa: Allocator, c: *const prefs.Prefs) void {
        h.pins.clearRetainingCapacity();
        h.favourites.clearRetainingCapacity();
        _ = h.words.reset(.retain_capacity);
        const a = h.words.allocator();
        h.folders = prefs.copy([]const folders.Folder, a, c.folders) catch &.{};
        h.keep.clearRetainingCapacity();
        for ([_]*std.ArrayList([]const u8){ &h.pins, &h.favourites, &h.keep }, [_][]const []const u8{ c.pins, c.favourites orelse c.pins[0..@min(12, c.pins.len)], c.tray.keep }) |to, from| {
            for (from) |id| to.append(gpa, a.dupe(u8, id) catch return) catch return;
        }
    }

    /// Does something to the favourites as they would be.
    fn alter(h: *Held, gpa: Allocator, what: enum { place, without }, k: usize) void {
        var c: folders.Change = .{ .a = h.words.allocator(), .favourites = h.favourites.items, .folders = h.folders };
        const id = c.a.dupe(u8, h.id.slice()) catch return;
        (switch (what) {
            .place => c.place(id, k),
            .without => c.without(id),
        }) catch return;
        // The new list may be the old one, where nothing changed.
        if (c.favourites.ptr != h.favourites.items.ptr) {
            h.favourites.clearRetainingCapacity();
            h.favourites.appendSlice(gpa, c.favourites) catch return;
        }
        h.folders = c.folders;
    }

    /// `corner` and `behind` are for apps in the background: on the panel beside the clock, or behind the small arrow.
    /// `file`: another app holds it over the panel.
    pub const From = enum { panel, favourites, all, folder, corner, behind, file };
    /// `within`: the open folder it comes from.
    pub const Over = enum { nothing, panel, favourites, list, within, corner, behind };
    /// The desktop carries it, and not the panel: it can be let go over any app.
    pub fn file(h: *const Held) bool {
        return links.is(h.id.slice());
    }
    /// It is the icon of an app in the background: it only goes between the panel and the arrow.
    pub fn background(h: *const Held) bool {
        return h.from == .corner or h.from == .behind;
    }
    /// `leaves`: out of the open folder, which closes then.
    pub const Next = struct { over: Over, k: usize = 0, onto: Name = .{}, leaves: bool = false, at: u64 = 0 };
};

pub const Started = struct { pid: zui.os.spawn.pid_t, id: Name };

pub const Way = enum { lock, sleep, restart, off, leave };

pub const App = struct {
    gpa: Allocator,
    env: sys.Environ,
    store: prefs.Store,
    desk: Desk,
    apps: apps_mod.Apps,
    icons: ?*Icons = null,
    signs: signs.Kept,
    /// The colours of what is drawn now. On the panel and in the dock they can be those for bare wallpaper; `own` are
    /// always the ones of our own ground.
    pal: look.Pal,
    own: look.Pal,
    /// For what stands right on the desktop's picture: where that is dark, and where it is bright.
    bare_pals: [2]look.Pal,
    /// Whether the window program can soften what lies behind something.
    soft: bool = false,
    /// Whether things happen for real. In tests they are only noted down.
    live: bool = false,
    did: Name = .{},
    /// Programs that were started: those without a group of their own yet (scopes.zig), and all that run.
    new: std.ArrayList(Started) = .empty,
    running: starts.Starts = .{},

    screen: [2]f32 = .{ 1920, 1080 },
    now: clock.Local,
    /// Seconds since 1970, as of the last time the clock was looked at.
    wall: i64 = 0,
    /// The same in milliseconds, for what counts down.
    wall_ms: i64 = 0,
    /// Goes up with everything that may look different now.
    version: u64 = 0,
    /// The clock that only goes on, as of this turn of the loop.
    time: u64 = 0,

    open: Open = .none,
    /// The row of the power menu that the keys are on.
    way: ?usize = null,
    /// The middle of the button it hangs at.
    at: f32 = 0,
    /// Where its surface begins on the screen.
    pop: [2]f32 = .{ 0, 0 },
    menu: ?Menu = null,
    /// What was chosen in a menu of the desktop, for board.zig.
    wish: ?Deed = null,
    menus: u8 = 0,
    ask: ?*Ask = null,
    held: ?Held = null,

    bar: Bar = .{},
    dock: Dock = .{},
    shelf: links.Shelf = .{},
    trail: Trail,
    /// A file on the panel was pulled away: main.zig gives it to the desktop to carry.
    pulled: ?Name = null,
    grip: @import("kit.zig").Grip = .{},
    launcher: Launcher = .{},
    memory: Memory = .{},
    sound: Sound = .{},
    /// The keyboard this computer was installed with. Who shows it asks for it (`keys.ofComputer`).
    own_layout: Name = .of("us"),
    internet: Internet = .{},
    plugged: @import("plugged.zig").Plugged = .{},
    energy: @import("energy.zig").Energy = .{},
    end: End = .{},
    notes: Notes,
    tray: tray_mod.Tray,
    mail: @import("mail.zig").Mail,
    clip: Clip,
    /// What another app wants from the screen.
    grabs: Grabs = .{},
    shares: Shares = .{},
    /// How far apps are with what they load.
    loads: @import("loads.zig").Loads = .{},
    /// Pictures that apps name in a message, or for their icon beside the clock.
    pictures: Pictures,
    faces: @import("face.zig").Faces = .{},
    /// So many pixels a unit has.
    scale: f32 = 1,
    fonts: ?*const zui.text.Fonts = null,
    /// The Settings app. Without one, nothing leads to it.
    settings_at: ?sys.Path = null,
    /// Words for the clipboard (main.zig).
    copy: ?Name = null,
    chimes: @import("chimes.zig").Chimes = .{},
    turns: @import("turns.zig").Turns = .{},
    recents: Recents,
    /// The screen is locked, and somebody else shows what waits (waiting.zig): nobody looks at an app.
    away: bool = false,
    /// What a key or the wheel changed, shown for a moment.
    quick: struct { until: u64 = 0, what: enum { sound, mic, light } = .sound } = .{},
    lights: @import("lights.zig").Lights = .{},
    /// In a list that moves: the part that is seen (kit.zig).
    seen: ?Rect = null,
    calendar: @import("calendar.zig").Calendar = .{},
    timer: @import("timer.zig").Timer = .{},
    agenda: @import("agenda.zig").Agenda = .{},

    pub fn init(gpa: Allocator, env: sys.Environ) !App {
        var s: App = .{
            .recents = .{ .arena = .init(gpa) },
            .gpa = gpa,
            .env = env,
            .store = .init(gpa, env),
            .desk = .{ .gpa = gpa },
            .apps = try .init(gpa, env),
            .signs = .{ .gpa = gpa },
            .pal = undefined,
            .own = undefined,
            .bare_pals = undefined,
            .notes = .{ .gpa = gpa },
            .tray = .{ .gpa = gpa },
            .mail = .{ .gpa = gpa },
            .clip = undefined,
            .pictures = .{ .gpa = gpa, .env = env },
            .trail = .init(gpa, env),
            .now = clock.local(@intCast(sys.wallNs() / std.time.ns_per_s)),
        };
        s.clip = .{ .gpa = gpa };
        s.wall_ms = @intCast(@divFloor(sys.wallNs(), std.time.ns_per_ms));
        s.wall = @divFloor(s.wall_ms, 1000);
        s.dress();
        return s;
    }

    pub fn deinit(s: *App) void {
        s.drop();
        s.answer(false);
        s.bar.deinit(s.gpa);
        s.dock.deinit(s.gpa);
        s.shelf.deinit();
        s.trail.deinit();
        s.launcher.deinit(s.gpa);
        s.memory.deinit(s.gpa);
        s.calendar.deinit(s.gpa);
        s.timer.deinit(s.gpa);
        s.agenda.deinit(s.gpa);
        s.turns.deinit(s.gpa);
        s.recents.arena.deinit();
        s.internet.deinit(s.gpa);
        s.end.deinit(s.gpa);
        s.shares.deinit(s.gpa);
        s.notes.deinit();
        s.tray.deinit();
        s.mail.deinit();
        s.clip.deinit();
        s.pictures.deinit();
        s.faces.deinit(s.gpa);
        s.new.deinit(s.gpa);
        s.running.deinit(s.gpa);
        s.desk.deinit();
        s.apps.deinit();
        s.signs.deinit();
        s.store.deinit();
    }

    pub fn choices(s: *const App) *const prefs.Prefs {
        return &s.store.now;
    }

    /// The apps lie in a dock, and the panel is a thin bar at the top.
    pub fn docked(s: *const App) bool {
        return s.choices().panel.side == .dock;
    }
    /// The panel is at the bottom of the screen.
    pub fn low(s: *const App) bool {
        return s.choices().panel.side == .bottom;
    }
    /// How high the panel is.
    pub fn high(s: *const App) f32 {
        return s.barSize().high;
    }
    pub fn barSize(s: *const App) *const look.Bar {
        return if (s.docked()) &look.bar_top else &look.bar_low;
    }
    /// The apps stand in a dock at an edge of the screen. Without one, the way to all of them is at the left end of the bar.
    pub fn docks(s: *const App) bool {
        return s.docked() and s.choices().panel.dock.on;
    }
    /// Which letters the keys give now.
    pub fn layout(s: *const App) []const u8 {
        const chosen = s.choices().keyboard.layout;
        return if (chosen.len > 0) chosen else s.own_layout.slice();
    }
    pub fn askForLayout(s: *App) void {
        var room: [4096]u8 = undefined;
        s.own_layout = .of(@import("keys").ofComputer(&room).first());
    }
    /// That edge is the lower one.
    pub fn dockLow(s: *const App) bool {
        return s.docks() and s.choices().panel.dock.edge == .bottom;
    }
    /// How much of the left and the right side of the screen the dock takes. One that hides takes nothing.
    pub fn sides(s: *const App) [2]f32 {
        const d = &s.choices().panel.dock;
        if (!s.docks() or d.edge == .bottom or !s.dock.here) return .{ 0, 0 };
        return if (d.edge == .left) .{ s.dock.shape.top(), 0 } else .{ 0, s.dock.shape.top() };
    }
    /// What the panel or the dock stands on now: never `adaptive`. Where nothing can be softened, glass is solid.
    pub fn fill(s: *const App, of: enum { bar, dock }) prefs.Fill {
        const c = &s.choices().panel;
        const chosen = switch (of) {
            .bar => if (s.docked()) c.bar else c.low,
            .dock => c.dock.fill,
        };
        const f: prefs.Fill = if (chosen != .adaptive) chosen else if (s.desk.full()) .solid else .glass;
        return if (f == .glass and !s.soft) .solid else f;
    }
    /// The colours for what stands right on the desktop at this part of its edges.
    pub fn bare(s: *const App, edge: std.meta.FieldEnum(walls.Bright)) *const look.Pal {
        const bright = if (s.desk.bright) |b| switch (edge) {
            inline else => |e| @field(b, @tagName(e)),
        } else s.pal.light and !std.mem.eql(u8, s.choices().wallName(), "still");
        return &s.bare_pals[@intFromBool(bright)];
    }
    /// How much of the screen's lower edge is taken, by the panel or the dock.
    pub fn foot(s: *const App) f32 {
        return if (s.dockLow()) s.dock.shape.top() else if (s.low()) s.high() else 0;
    }

    /// All apps open from the bottom: from the dock, or from the panel there. Without a dock the ring is at the top left,
    /// and they open right below it; with one at a side, beside it.
    pub fn appsLow(s: *const App) bool {
        return s.low() or s.dockLow();
    }

    /// Messages come up at the bottom of the screen, not at its top.
    pub fn messagesLow(s: *const App) bool {
        const at = s.choices().notify.place orelse return s.low();
        return at == .bottom_right;
    }

    /// Everything is drawn again where it looks different.
    pub fn stir(s: *App) void {
        s.version += 1;
    }

    /// The colours, after a choice.
    pub fn dress(s: *App) void {
        const c = s.choices();
        s.pal = .of(switch (c.mode) {
            .dark => false,
            .light => true,
            .auto => s.now.hour >= 7 and s.now.hour < 19,
        }, c.accent);
        s.own = s.pal;
        for (&s.bare_pals, [_]bool{ false, true }) |*p, bright| p.* = .bare(s.pal.light, c.accent, bright);
        kit.setLarger(c.text.factor());
        if (s.icons) |i| s.wear(i);
        s.stir();
    }
    /// The apps' own pictures, with as much colour as belongs to the colours that were chosen.
    pub fn wear(s: *App, icons: *Icons) void {
        s.icons = icons;
        const quiet = s.choices().accent.quiet();
        if (icons.quiet == quiet) return;
        icons.quiet = quiet;
        // The window program has them as they were.
        s.desk.given.clear();
    }

    pub fn glass(s: *const App) bool {
        return s.soft and s.choices().windows == .glass;
    }

    /// Where `track` is on its way to `target`, the design's way.
    pub fn slide(s: *const App, ui: *Ui, track: *Track, target: f32) f32 {
        return s.slideIn(ui, track, target, 1);
    }
    /// So much slower.
    pub fn slideIn(s: *const App, ui: *Ui, track: *Track, target: f32, slower: f32) f32 {
        if (track.target != target) {
            const long: u64 = @intFromFloat(@as(f32, @floatFromInt(s.choices().motion)) * slower * std.time.ns_per_ms);
            (if (long == 0 or !ui.motion) track.jump(target) else track.tween(target, long, look.settle, ui.eventTime())) catch {};
        }
        return ui.follow(track).value;
    }

    /// So many pixels are so many units.
    pub fn pixels(s: *const App, units: f32) u32 {
        return @intFromFloat(@round(units * s.scale));
    }

    /// The field that has the keys.
    pub fn field(s: *App) ?*zui.Field {
        if (s.ask != null or s.menu != null or s.held != null) return null;
        if (s.open == .launcher) return if (s.launcher.fold.naming) &s.launcher.fold.field else &s.launcher.field;
        if (s.open == .clipboard) return &s.clip.field;
        if (s.open == .calendar) return if (s.agenda.adding) &s.agenda.field else null;
        return if (s.notes.typing) |i| &s.notes.deck(i).?.field else null;
    }
    /// Something else is in it now.
    pub fn typed(s: *App) void {
        if (s.open == .launcher) if (s.launcher.fold.naming) s.launcher.fold.typed(s) else s.launcher.search(s);
        if (s.open == .clipboard) s.clip.search(s);
        s.stir();
    }

    // ── apps ─────────────────────────────────────────────────────────────────────────────────

    /// Which app a window belongs to: the name of its .desktop file, or what the window calls itself.
    pub fn ownerOf(s: *const App, w: *const Window) []const u8 {
        return if (s.apps.owner(w.app)) |a| a.id else w.app;
    }

    pub fn has(s: *const App, id: []const u8) bool {
        for (s.desk.windows.items) |*w| if (std.mem.eql(u8, s.ownerOf(w), id)) return true;
        return false;
    }

    /// How many windows it has open. A dialog belongs to its window and doesn't count.
    pub fn windowsOf(s: *const App, id: []const u8) usize {
        var n: usize = 0;
        for (s.desk.windows.items) |*w| n += @intFromBool(!w.state.dialog and std.mem.eql(u8, s.ownerOf(w), id));
        return n;
    }

    /// The picture and the name of what stands on the panel under `id`. `px`: how large it will be drawn.
    pub fn face(s: *const App, id: []const u8, px: u32) struct { icon: []const u8, name: []const u8 } {
        if (s.apps.find(id)) |a| return .{ .icon = a.icon, .name = a.name };
        const o = s.shelf.find(id) orelse return .{ .icon = id, .name = id };
        const icon = for (o.icons) |name| {
            if (s.icons == null or s.icons.?.get(name, px) != .none) break name;
        } else o.icons[o.icons.len - 1];
        return .{ .icon = icon, .name = o.name };
    }

    /// The desktop shows them on the windows to choose from (Alt+Tab): one icon for each app that is open, once.
    pub fn giveIcons(s: *App) void {
        const icons = s.icons orelse return;
        const side = 96;
        for (s.desk.windows.items) |*w| {
            if (w.app.len == 0 or s.desk.given.has(w.app)) continue;
            switch (icons.get(s.face(s.ownerOf(w), side).icon, side)) {
                .coming => {},
                .none => s.desk.given.add(w.app),
                .image => |i| {
                    s.desk.giveIcon(w.app, i);
                    s.desk.given.add(w.app);
                },
            }
        }
    }

    /// The one of its windows that was last in use.
    pub fn windowOf(s: *const App, id: []const u8) ?*const Window {
        var best: ?*const Window = null;
        for (s.desk.windows.items) |*w| if (std.mem.eql(u8, s.ownerOf(w), id) and (best == null or w.used > best.?.used)) {
            best = w;
        };
        return best;
    }

    /// Kept on the panel, those that are installed. As they would be, while one is in the hand.
    pub fn pins(s: *const App) []const []const u8 {
        return if (s.held) |*h| h.pins.items else s.choices().pins;
    }
    /// The background apps on the panel, from the left, also those that don't run.
    pub fn onPanel(s: *const App) []const []const u8 {
        return if (s.held) |*h| h.keep.items else s.choices().tray.keep;
    }
    pub fn favourites(s: *const App) []const []const u8 {
        if (s.held) |*h| return h.favourites.items;
        const c = s.choices();
        return c.favourites orelse c.pins[0..@min(12, c.pins.len)];
    }

    pub fn folderList(s: *const App) []const folders.Folder {
        return if (s.held) |*h| h.folders else s.choices().folders;
    }
    /// Also one that lies in a folder.
    pub fn isFavourite(s: *const App, id: []const u8) bool {
        return holds(s.favourites(), id) or folders.holding(s.folderList(), id) != null;
    }

    pub fn start(s: *App, id: []const u8) void {
        const app = s.apps.find(id) orelse return starts.failed(s, id, starts.missing);
        s.note("start", id);
        if (!s.live) return;
        const pid = apps_mod.start(s.gpa, s.env, app) orelse return starts.failed(s, app.name, starts.missing);
        s.started(pid, id);
        s.waitedFor(app.name, .app);
    }
    /// One more window of an app that is open.
    pub fn startAnother(s: *App, id: []const u8) void {
        const app = s.apps.find(id) orelse return;
        s.note("another", id);
        if (!s.live) return;
        const pid = apps_mod.startAnother(s.gpa, s.env, app) orelse return starts.failed(s, app.name, starts.missing);
        s.started(pid, id);
        s.waitedFor(app.name, .app);
    }
    /// What the app offers in the menu of its icon.
    pub fn startOffer(s: *App, id: []const u8, nth: usize) void {
        const app = s.apps.find(id) orelse return;
        if (nth >= app.offers.len) return;
        s.note("offer", app.offers[nth].words);
        if (!s.live) return;
        const pid = apps_mod.startOffer(s.gpa, s.env, app, &app.offers[nth]) orelse return starts.failed(s, app.name, starts.missing);
        s.started(pid, id);
    }
    /// A file that was opened with the app lately, from the menu of its icon.
    pub fn startRecent(s: *App, id: []const u8, nth: usize) void {
        const app = s.apps.find(id) orelse return;
        if (nth >= s.recents.all.len) return;
        const one = &s.recents.all[nth];
        s.note("recent", one.path);
        if (!s.live) return;
        const pid = apps_mod.startFile(s.gpa, s.env, app, one.path) orelse return starts.failed(s, app.name, starts.missing);
        s.started(pid, id);
        s.waitedFor(app.name, .app);
    }
    /// The app chosen for this in Settings, or the first that can do it. It is looked up each time: Settings is a
    /// program of its own, and so are the others that may change it.
    pub fn startFor(s: *App, what: defaults.Use) void {
        s.close();
        var d: defaults.Defaults = .init(s.gpa);
        defer d.deinit();
        d.look(s.env, &s.apps);
        const can = d.can.get(what);
        if (can.len == 0) return s.tell(.info, switch (what) {
            .web => "No browser installed",
            .term => "No terminal installed",
            else => "No app for folders installed",
        }, "Install one, then try again.");
        s.start(can[d.now.get(what) orelse 0].id);
    }
    pub fn started(s: *App, pid: zui.os.spawn.pid_t, id: []const u8) void {
        @import("scopes.zig").goesFirst(pid);
        s.new.append(s.gpa, .{ .pid = pid, .id = .of(id) }) catch {};
        s.running.all.append(s.gpa, .{ .pid = pid, .id = .of(id), .at = s.time }) catch {};
    }
    /// Somebody asked for the one that was started last: if it doesn't open, they hear it.
    fn waitedFor(s: *App, name: []const u8, kind: starts.Kind) void {
        const all = s.running.all.items;
        if (all.len == 0) return;
        all[all.len - 1].name = .of(name);
        all[all.len - 1].kind = kind;
        s.stir();
    }
    /// Another program, for what isn't an app of its own.
    pub fn run(s: *App, argv: []const [*:0]const u8) void {
        s.runFor(argv, std.fs.path.basename(std.mem.span(argv[0])), .app);
    }
    /// `name`: what it opens.
    fn runFor(s: *App, argv: []const [*:0]const u8, name: []const u8, kind: starts.Kind) void {
        const first = std.mem.span(argv[0]);
        s.note("run", first);
        if (!s.live) return;
        const pid = apps_mod.run(s.env, argv, "") orelse return starts.failed(s, name, starts.missing);
        s.started(pid, first);
        s.waitedFor(name, kind);
    }
    /// The window in use stays in front of the others from now on, or no longer.
    pub fn pinNow(s: *App) void {
        const w = s.desk.active() orelse return s.tell(.pin, "No window to pin", "Click a window first, then the pin.");
        if (w.state.pinned) return s.desk.pin(w.number, false);
        var held: [desk_mod.Desk.most_pinned]*const Window = undefined;
        if (s.desk.pinned(&held).len == held.len) return s.tell(.pin, "Two windows are already pinned", "Click an app next to the pin to unpin it.");
        s.desk.pin(w.number, true);
    }
    /// What somebody asked for didn't happen: they hear that, and why. It is an answer, so it shows also when
    /// messages are to be quiet.
    pub fn tell(s: *App, sign: signs.Name, title: []const u8, words: []const u8) void {
        s.notes.answer(s, sign, title, words) catch {};
        s.note("tell", title);
    }
    /// A file, in the app that is for its kind.
    pub fn openFile(s: *App, path: *const sys.Path) void {
        s.runFor(&.{ "xdg-open", path.z() }, std.fs.path.basename(path.slice()), .file);
        s.note("open", path.slice());
    }
    /// A folder, in Files.
    pub fn openFolder(s: *App, path: *const sys.Path) void {
        s.runFor(&.{ "buzz", path.z() }, std.fs.path.basename(path.slice()), .file);
        s.note("open", path.slice());
    }
    /// One that is kept on the panel.
    fn openLink(s: *App, id: []const u8) void {
        const o = s.linked(id) orelse return;
        if (!links.there(o.path)) return s.lost(o.name);
        const path = sys.Path.from(o.path) catch return;
        if (o.folder) s.openFolder(&path) else s.openFile(&path);
    }
    /// The same with where it is now: nobody says when a folder above it moved.
    pub fn linked(s: *App, id: []const u8) ?*const links.Shelf.One {
        const o = s.shelf.find(id) orelse return null;
        if (links.there(o.path)) return o;
        s.follow();
        return s.shelf.find(id);
    }
    /// Files on the panel that are elsewhere now are found there from here on.
    pub fn follow(s: *App) void {
        if (!s.trail.look()) return;
        var arena: std.heap.ArenaAllocator = .init(s.gpa);
        defer arena.deinit();
        var next = s.choices().*;
        next.files = s.trail.told(arena.allocator(), next.files) catch return;
        s.store.set(next);
        s.shelf.look(s.gpa, s.env, s.choices().files);
        s.stir();
    }
    fn lost(s: *App, name: []const u8) void {
        var b: [300]u8 = undefined;
        s.tell(.info, std.fmt.bufPrint(&b, "Couldn’t find {s}", .{name}) catch "Couldn’t find it", "It was moved, renamed or deleted.");
    }
    /// The folder a file is in, and the file marked there.
    pub fn showFile(s: *App, path: [:0]const u8) void {
        s.runFor(&.{ "buzz", "--pick", path }, std.fs.path.basename(std.fs.path.dirname(path) orelse path), .file);
        s.note("show", path);
    }
    /// Lets go of those that ended.
    pub fn reap(s: *App) void {
        s.running.step(s);
    }

    /// A click on an app: its window comes to the front, or goes away if it is there already. Without one
    /// it starts.
    pub fn use(s: *App, id: []const u8) void {
        if (links.is(id)) return s.openLink(id);
        const w = s.windowOf(id) orelse return s.start(id);
        if (s.desk.active() == w) s.desk.minimize(w.number) else s.desk.raise(w.number);
        s.note("use", id);
    }
    /// As `use`, but it never goes away.
    pub fn goTo(s: *App, which: []const u8) void {
        // A folder's new name may be kept as it closes, and then the lists `which` is from are gone.
        const kept: Name = .of(which);
        const id = kept.slice();
        s.close();
        const w = s.windowOf(id) orelse return s.start(id);
        s.desk.raise(w.number);
        s.note("go", id);
    }

    pub fn note(s: *App, what: []const u8, id: []const u8) void {
        var b: [300]u8 = undefined;
        s.did = .of(std.fmt.bufPrint(&b, "{s} {s}", .{ what, id }) catch return);
    }

    /// The Settings, on this page; null: on the one they show.
    pub fn settings(s: *App, page: ?[:0]const u8) void {
        const at = &(s.settings_at orelse return);
        s.close();
        s.run(if (page) |p| &.{ at.z(), p } else &.{at.z()});
        // One that is open shows the page, but it can't come to the front by itself.
        if (s.windowOf("ryo-settings")) |w| s.desk.raise(w.number);
        s.note("settings", page orelse "");
    }

    /// Sleep comes at once. The rest closes what is open, so it is asked first.
    pub fn power(s: *App, way: Way) void {
        s.close();
        s.note("power", @tagName(way));
        if (way == .lock) return s.end.lock(s);
        if (way == .sleep) return s.end.sleep(s);
        if (s.ask != null) s.answer(false);
        const a = s.gpa.create(Ask) catch return;
        a.* = .{ .what = switch (way) {
            .restart => .restart,
            .off => .off,
            else => .leave,
        } };
        s.ask = a;
        s.end.asked(s, way);
    }

    // ── sound ────────────────────────────────────────────────────────────────────────────────

    /// From the wheel or a key: it shows for a moment how loud it is now.
    pub fn louder(s: *App, by: i32) void {
        if (s.sound.louder(by, if (s.choices().loud) 150 else 100)) s.showQuick(.sound);
    }
    pub fn mute(s: *App) void {
        const o = s.sound.now.chosen(.out) orelse return;
        s.sound.mute(.out, o.key);
        s.showQuick(.sound);
    }
    pub fn muteMic(s: *App, shown: bool) void {
        const o = s.sound.now.chosen(.in) orelse return;
        s.sound.mute(.in, o.key);
        if (shown) s.showQuick(.mic);
        s.stir();
    }
    /// From a key. It is shown once it is known (`lit`).
    pub fn brighter(s: *App, up: bool) void {
        s.lights.press(up, s.time);
        s.lit();
    }
    pub fn lit(s: *App) void {
        if (s.lights.act(s.time)) s.showQuick(.light);
    }
    fn showQuick(s: *App, what: @FieldType(@FieldType(App, "quick"), "what")) void {
        s.stir();
        if (what != .light and s.open == .sound) return;
        s.quick = .{ .until = s.time + 900 * std.time.ns_per_ms, .what = what };
    }

    // ── what is open ─────────────────────────────────────────────────────────────────────────

    /// A click on a button of the panel. `at`: its middle.
    pub fn toggle(s: *App, what: Open, at: f32) void {
        const was = s.open;
        s.close();
        if (was == what) return;
        s.open = what;
        s.at = at;
        switch (what) {
            .launcher => s.launcher.opened(s),
            .power => {
                s.way = null;
                s.end.sleeps.ask(s.env, s.live);
            },
            .memory => s.memory.opened(),
            .calendar => {
                s.calendar.opened(s.env, s.live);
                s.agenda.opened();
            },
            .sound => {
                s.sound.opened();
                s.quick.until = 0;
            },
            .internet => s.internet.opened(s.live),
            .bell => s.notes.opened(s),
            .energy, .timer => {},
            .more => s.tray.scroll = .{},
            .sharing => s.shares.scroll = .{},
            .clipboard => s.clip.opened(s),
            .none => {},
        }
        s.stir();
    }

    pub fn close(s: *App) void {
        if (s.held != null) s.letGo(false);
        s.menu = null;
        s.notes.type_(s, null);
        s.launcher.fold.gone(s);
        s.launcher.foot = .none;
        if (s.open == .internet) s.internet.closed();
        if (s.open == .clipboard) s.clip.closed();
        if (s.open == .calendar) s.agenda.stop(s);
        s.open = .none;
        s.stir();
    }

    /// All apps, opening from a dock at a side.
    fn besideDock(s: *const App) bool {
        return s.open == .launcher and s.docks() and !s.dockLow();
    }
    /// What is open stands on what is at the bottom, and grows upwards.
    pub fn popLow(s: *const App) bool {
        return !s.besideDock() and if (s.open == .launcher) s.appsLow() else s.low();
    }
    /// As high as it can be.
    pub fn popRoom(s: *const App) f32 {
        return s.screen[1] - (if (s.low()) 0 else s.high()) - s.foot() - 2 * look.gap;
    }
    /// How large what is open is, and where on the screen.
    pub fn popRect(s: *App) Rect {
        const size: [2]f32 = switch (s.open) {
            .launcher => @import("launcher.zig").sizeOf(s),
            .power => @import("power.zig").sizeOf(s),
            .memory => @import("memory.zig").sizeOf(s),
            .calendar => @import("calendar.zig").sizeOf(s),
            .sound => @import("sound.zig").sizeOf(s),
            .internet => @import("internet.zig").sizeOf(s),
            .energy => @import("energy.zig").sizeOf(s),
            .timer => @import("timer.zig").sizeOf(),
            .bell => @import("notify_view.zig").sizeOf(s),
            .more => tray_mod.sizeOf(s),
            .sharing => @import("share_view.zig").sizeOf(s),
            .clipboard => @import("clip_view.zig").sizeOf(s),
            .none => .{ 0, 0 },
        };
        // All apps open in the middle of the screen, wherever the ring is among the others. Alone it is in the corner.
        const middle = if (s.open == .launcher and s.appsLow()) s.screen[0] / 2 else s.at;
        if (s.besideDock()) {
            // Beside the dock, whether that shows already or comes with it; its upper end where the ring is.
            const far = s.dock.shape.top() + look.gap;
            const top = s.high() + look.gap;
            return .{
                .x = if (s.choices().panel.dock.edge == .left) far else s.screen[0] - far - size[0],
                .y = @max(top, @min(s.dock.shape.x, s.screen[1] - look.gap - size[1])),
                .w = size[0],
                .h = size[1],
            };
        }
        const left, const right = s.sides();
        const from = if (s.open == .bell) @import("notify_view.zig").listLeft(s) else @round(middle - size[0] / 2);
        return .{
            .x = @max(left + look.gap, @min(s.screen[0] - right - size[0] - look.gap, from)),
            .y = if (s.popLow()) s.screen[1] - s.foot() - look.gap - size[1] else s.high() + look.gap,
            .w = size[0],
            .h = size[1],
        };
    }
    /// A place on the surface of what is open, on the screen.
    pub fn toScreen(s: *const App, x: f32, y: f32) [2]f32 {
        return .{ s.pop[0] + x, s.pop[1] + y };
    }

    // ── the menu ─────────────────────────────────────────────────────────────────────────────

    fn show(s: *App, m: Menu) void {
        s.menus +%= 1;
        s.menu = m;
        s.menu.?.number = s.menus;
        s.stir();
    }

    /// The right button on an app in the launcher, at a place on the screen.
    pub fn menuInLauncher(s: *App, id: []const u8, x: f32, y: f32) void {
        var m: Menu = .{ .app = .of(id), .x = x, .y = y };
        m.add(.{ .deed = .open, .words = "Open" });
        if (folders.is(id)) {
            m.add(.{ .deed = .rename, .words = "Rename" });
            m.add(.{ .deed = .apart, .words = "Take the folder apart", .line = true });
            return s.show(m);
        }
        const app = s.apps.find(id) orelse return;
        m.add(.{ .deed = .admin, .words = "Open with sudo", .off = app.flatpak });
        m.add(.{ .deed = .favourite, .words = if (s.isFavourite(id)) "Remove from favourites" else "Add to favourites", .line = true });
        if (folders.holding(s.folderList(), id) != null) m.add(.{ .deed = .out, .words = "Take out of its folder" });
        m.add(.{ .deed = .pin, .words = s.keepWords(id) });
        m.add(.{ .deed = .folder, .words = "Show in folder", .line = true });
        s.show(m);
    }

    /// The right button on an app on the panel, or, without one, on the panel itself.
    pub fn menuOnPanel(s: *App, which: ?[]const u8, x: f32, dock: bool) void {
        const kept: Name = .of(which orelse "");
        const id: ?[]const u8 = if (which != null) kept.slice() else null;
        s.close();
        var m: Menu = .{ .app = .of(id orelse ""), .x = x, .y = null, .dock = dock };
        if (id) |i| {
            if (s.shelf.find(i)) |o| {
                m.add(.{ .deed = .file, .words = "Open" });
                m.add(.{ .deed = .beside, .words = "Show in folder", .off = o.path.len == 1 });
                m.add(.{ .deed = .pin, .words = "Unpin", .line = true });
            } else if (s.apps.find(i)) |app| {
                const remembers = s.choices().recent;
                if (s.live and remembers) s.recents.look(s.gpa, s.env, app);
                const files = if (remembers) s.recents.all.len else 0;
                for (0..files) |n| m.add(.{ .deed = .recent, .words = "", .nth = @intCast(n) });
                // One that has a single window is opened, or it is there.
                if (!s.has(i)) m.add(.{ .deed = .open, .words = "Open" }) else if (!app.single) m.add(.{ .deed = .new_window, .words = "New window" });
                if (s.windowsOf(i) > 1 and s.desk.canChoose()) m.add(.{ .deed = .all_windows, .words = "Show all windows" });
                // Its words are looked up when they are drawn: the list of apps may be another one by then.
                for (0..app.offers.len) |n| m.add(.{ .deed = .offer, .words = "", .nth = @intCast(n), .line = n == 0 and m.len > 0 });
                m.add(.{ .deed = .pin, .words = s.keepWords(i), .line = app.offers.len > 0 });
                if (files > 0) m.items[files].line = true;
            }
            if (s.has(i) and s.desk.count > 1 and s.desk.canPin()) m.add(.{ .deed = .move, .words = "Move to workspace" });
            if (s.has(i)) m.add(.{ .deed = .close, .words = if (s.windowsOf(i) > 1) "Close all" else "Close" });
        } else {
            m.add(.{ .deed = .monitor, .words = "System Monitor" });
            if (s.settings_at != null) m.add(.{ .deed = .edit, .words = "Edit panel" });
            if (dock) m.add(.{ .deed = .hide_dock, .words = if (s.choices().panel.dock.show == .hidden) "Stop hiding the dock" else "Hide the dock", .line = true });
        }
        s.show(m);
    }

    /// What is beside "Move to workspace", while that is open: a pin for all of them, and each one's number.
    pub fn sideMenu(s: *const App) ?Menu {
        const from = s.menu orelse return null;
        if (!from.side) return null;
        var m: Menu = .{ .app = from.app, .x = from.x, .y = from.y, .dock = from.dock, .number = from.number };
        const at = s.placesOf(from.app.slice());
        m.add(.{ .deed = .everywhere, .words = "", .on = at.everywhere });
        for (0..@min(s.desk.count, spaces.len)) |k| m.add(.{ .deed = .to, .words = spaces[k], .nth = @intCast(k), .on = !at.everywhere and at.on[k] });
        return m;
    }
    const spaces = blk: {
        var out: [prefs.most_spaces][]const u8 = undefined;
        for (&out, 1..) |*w, k| w.* = std.fmt.comptimePrint("{d}", .{k});
        break :blk out;
    };

    /// The windows of an app that its menu moves: those that are here, or, with none here, all it has. A window's dialogs go
    /// with it.
    const Moving = struct {
        app: *const App,
        id: []const u8,
        here: bool,
        i: usize = 0,

        fn next(m: *Moving) ?*const Window {
            const all = m.app.desk.windows.items;
            while (m.i < all.len) {
                m.i += 1;
                const w = &all[m.i - 1];
                if (!w.state.dialog and (!m.here or w.desk == m.app.desk.now) and std.mem.eql(u8, m.app.ownerOf(w), m.id)) return w;
            }
            return null;
        }
    };
    fn moving(s: *const App, id: []const u8) Moving {
        var here: Moving = .{ .app = s, .id = id, .here = true };
        return .{ .app = s, .id = id, .here = here.next() != null };
    }
    /// Where those windows are.
    fn placesOf(s: *const App, id: []const u8) struct { everywhere: bool, on: [prefs.most_spaces]bool } {
        var on: [prefs.most_spaces]bool = @splat(false);
        var every = true;
        var n: usize = 0;
        var it = s.moving(id);
        while (it.next()) |w| : (n += 1) {
            if (w.desk < on.len) on[w.desk] = true;
            every = every and w.state.everywhere;
        }
        return .{ .everywhere = every and n > 0, .on = on };
    }
    /// One of its windows is on every workspace.
    pub fn everywhere(s: *const App, id: []const u8) bool {
        if (s.desk.count < 2) return false;
        for (s.desk.windows.items) |*w| if (w.state.everywhere and std.mem.eql(u8, s.ownerOf(w), id)) return true;
        return false;
    }
    /// Moves an app to a workspace, or onto all of them; asked for that again, it is only here.
    pub fn sendTo(s: *App, id: []const u8, where: ?u8) void {
        const every = !s.placesOf(id).everywhere;
        var it = s.moving(id);
        while (it.next()) |w| if (where) |k| s.desk.moveTo(w.number, k) else s.desk.everywhere(w.number, every);
        s.stir();
    }

    fn keepWords(s: *const App, id: []const u8) []const u8 {
        return if (holds(s.pins(), id)) "Unpin" else "Pin";
    }

    /// The menu of an app in the background. Without `y`: it opens at the panel.
    pub fn menuOfTray(s: *App, i: *const tray_mod.Item, x: f32, y: ?f32) void {
        s.show(.{ .app = .of(i.is.app), .x = x, .y = y, .tray = i.is.number });
    }

    pub fn do(s: *App, deed: Deed) void {
        const m = s.menu orelse return;
        const id = m.app.slice();
        s.menu = null;
        s.stir();
        switch (deed) {
            .open => s.launcher.launch(s, id),
            .rename => s.launcher.fold.show(s, id, true),
            .apart, .out => s.sort(id, deed),
            .new_window => s.startAnother(id),
            .all_windows => {
                var numbers: [64]u32 = undefined;
                var n: usize = 0;
                for (s.desk.windows.items) |*w| if (n < numbers.len and !w.state.dialog and std.mem.eql(u8, s.ownerOf(w), id)) {
                    numbers[n] = w.number;
                    n += 1;
                };
                s.close();
                s.desk.choose(numbers[0..n]);
            },
            // Its row says which (menu.zig).
            .offer, .recent, .move, .to, .everywhere => {},
            .monitor => s.goTo("watchtower"),
            .edit => s.settings("panel"),
            .hide_dock => {
                var next = s.choices().*;
                next.panel.dock.show = if (next.panel.dock.show == .hidden) .adaptive else .hidden;
                s.store.set(next);
            },
            .admin => {
                s.close();
                const a = s.gpa.create(Ask) catch return;
                a.* = .{ .app = m.app };
                s.ask = a;
            },
            .favourite => s.sort(id, deed),
            .file => s.openLink(id),
            .beside => {
                const o = s.linked(id) orelse return;
                if (links.there(o.path)) s.showFile(o.path) else s.lost(o.name);
            },
            .pin => s.keep(if (holds(s.pins(), id)) .{ .without = id } else .{ .with = id }),
            .folder => {
                const app = s.apps.find(id) orelse return;
                s.note("folder", id);
                s.close();
                const p = sys.Path.from(app.file) catch return;
                s.run(&.{ "buzz", p.z() });
            },
            .close => for (s.desk.windows.items) |*w| {
                if (std.mem.eql(u8, s.ownerOf(w), id)) s.desk.close(w.number);
            },
            .paste, .undo, .wallpaper, .displays, .show, .copy, .remove => s.wish = deed,
        }
    }

    const Change = union(enum) { with: []const u8, without: []const u8 };

    fn changed(s: *App, a: Allocator, list: []const []const u8, change: Change) ?[]const []const u8 {
        _ = s;
        var out: std.ArrayList([]const u8) = .empty;
        out.appendSlice(a, list) catch return null;
        switch (change) {
            .with => |id| out.append(a, id) catch return null,
            .without => |id| takeOut(&out, id),
        }
        return out.items;
    }

    fn keep(s: *App, pinned: Change) void {
        var arena: std.heap.ArenaAllocator = .init(s.gpa);
        defer arena.deinit();
        var next = s.choices().*;
        // What is a favourite because it is on the panel stays one.
        next.favourites = s.favourites();
        next.pins = s.changed(arena.allocator(), s.pins(), pinned) orelse return;
        next.files = links.used(arena.allocator(), next.files, next.pins) catch return;
        s.store.set(next);
        s.stir();
    }

    /// Files were let go at place `k` of the panel.
    pub fn keepFiles(s: *App, paths: []const []const u8, k: usize) void {
        if (paths.len == 0) return;
        if (paths.len > links.most) return s.tell(.info, "Too many files", std.fmt.comptimePrint("Up to {d} can be pinned at once.", .{links.most}));
        var arena: std.heap.ArenaAllocator = .init(s.gpa);
        defer arena.deinit();
        const a = arena.allocator();
        var next = s.choices().*;
        next.favourites = next.favourites orelse next.pins[0..@min(12, next.pins.len)];
        const first = links.keep(a, &next, paths, k) catch return;
        // The place that was kept free for it is its own now.
        if (s.bar.cellOf(links.coming)) |c| if (s.bar.cellOf(first) == null) if (s.gpa.dupe(u8, first)) |id| {
            s.gpa.free(c.id);
            c.id = id;
        } else |_| {};
        s.store.set(next);
        s.stir();
    }

    /// The favourites and their folders, from the menu.
    fn sort(s: *App, id: []const u8, deed: Deed) void {
        var arena: std.heap.ArenaAllocator = .init(s.gpa);
        defer arena.deinit();
        var c: folders.Change = .{ .a = arena.allocator(), .favourites = s.favourites(), .folders = s.folderList() };
        (switch (deed) {
            .favourite => if (s.isFavourite(id)) c.without(id) else c.place(id, c.favourites.len),
            .apart => c.apart(id),
            // Beside the folder it was in.
            .out => c.place(id, if (folders.holding(c.folders, id)) |f| (placeOf(c.favourites, f.id) orelse c.favourites.len) + 1 else 0),
            else => return,
        }) catch return;
        s.sorted(&c);
    }
    pub fn sorted(s: *App, c: *const folders.Change) void {
        var next = s.choices().*;
        next.favourites = c.favourites;
        next.folders = c.folders;
        s.store.set(next);
        s.stir();
    }
    /// What a folder with these two is called by itself.
    fn nameOf(s: *const App, ids: []const []const u8) []const u8 {
        var kinds: [2]folders.Kind = @splat(.other);
        for (ids, &kinds) |id, *k| if (s.apps.find(id)) |a| {
            k.* = a.kind;
        };
        return folders.nameFor(&kinds);
    }

    // ── an app in the hand ───────────────────────────────────────────────────────────────────

    pub fn lift(s: *App, id: []const u8, from: Held.From, x: f32, y: f32) void {
        s.drop();
        s.menu = null;
        const card = s.launcher.card;
        s.held = .{ .id = .of(id), .from = from, .x = x, .y = y, .words = .init(s.gpa), .low = y >= s.pop[1] + card.y + card.h / 2 };
        s.held.?.fill(s.gpa, s.choices());
        s.stir();
    }

    /// It is over something else now, or at another place there.
    pub fn carry(s: *App, over: Held.Over, k: usize) void {
        const h = &(s.held orelse return);
        s.stir();
        if (h.over == over and h.k == k) return;
        h.over = over;
        h.k = k;
        const id = h.id.slice();
        h.fill(s.gpa, s.choices());
        switch (over) {
            .panel => putIn(s.gpa, &h.pins, id, k),
            .favourites => h.alter(s.gpa, .place, k),
            .list => switch (h.from) {
                .favourites => h.alter(s.gpa, .without, 0),
                // Out of its folder, and still a favourite.
                .folder => h.alter(s.gpa, .place, h.favourites.items.len),
                .panel, .all, .corner, .behind, .file => {},
            },
            .corner => putIn(s.gpa, &h.keep, id, k),
            .behind => takeOut(&h.keep, id),
            .nothing, .within => {},
        }
    }

    /// What shows is what stays; or, taken back, all is as it was.
    pub fn letGo(s: *App, stays: bool) void {
        const h = &(s.held orelse return);
        if (stays) {
            // A quick hand: its place counts, though nothing made way for it yet.
            if (h.next) |n| if (!n.leaves and h.onto.len == 0) s.carry(.favourites, n.k);
            if (h.onto.len > 0) return s.together();
            if (h.over != .nothing and h.over != .within) {
                var next = s.choices().*;
                next.pins = h.pins.items;
                next.favourites = h.favourites.items;
                next.folders = h.folders;
                next.tray.keep = h.keep.items;
                s.store.set(next);
            }
        }
        s.drop();
        s.stir();
    }
    /// The one in the hand and the one it was held over lie in a folder now.
    fn together(s: *App) void {
        const h = &s.held.?;
        const id = h.id;
        const onto = h.onto;
        s.drop();
        var arena: std.heap.ArenaAllocator = .init(s.gpa);
        defer arena.deinit();
        var c: folders.Change = .{ .a = arena.allocator(), .favourites = s.favourites(), .folders = s.folderList() };
        const folder = c.join(id.slice(), onto.slice(), s.nameOf(&.{ onto.slice(), id.slice() })) catch return s.stir();
        const made: Name = .of(folder);
        s.sorted(&c);
        // A new one opens, to be given a name.
        if (!folders.is(onto.slice()) and !s.launcher.every) s.launcher.fold.show(s, made.slice(), true);
    }
    fn drop(s: *App) void {
        const h = &(s.held orelse return);
        h.pins.deinit(s.gpa);
        h.favourites.deinit(s.gpa);
        h.keep.deinit(s.gpa);
        h.words.deinit();
        s.held = null;
    }

    // ── a network ────────────────────────────────────────────────────────────────────────────

    /// It is joined: null, or not, and why.
    pub fn joined(s: *App, name: []const u8, wrong: ?fault_mod.Heard) void {
        s.stir();
        if (s.ask) |a| if (a.what == .wifi and std.mem.eql(u8, a.app.slice(), name)) {
            a.failed(wrong orelse return s.answer(false), s.time);
            return;
        };
        // Its row says what is wrong, if it can be seen.
        if ((wrong orelse return).fault != .password) {
            var b: [300]u8 = undefined;
            if (s.open != .internet) s.tell(.wifi, std.fmt.bufPrint(&b, "Couldn’t connect to {s}", .{name}) catch "Couldn’t connect", if (wrong.?.why.len > 0) wrong.?.why else "It didn’t say why.");
            return;
        }
        s.askNetwork(name);
    }
    /// Its password.
    pub fn askNetwork(s: *App, name: []const u8) void {
        if (s.ask != null) return;
        const a = s.gpa.create(Ask) catch return;
        a.* = .{ .what = .wifi, .app = .of(name) };
        s.ask = a;
        s.close();
        s.stir();
    }

    /// The card in the ask place only tells what is waited for: it is at the edge, and leaves the keys to the apps.
    /// All else there wants an answer.
    pub fn waits(s: *const App) bool {
        return s.ask == null and s.end.failed.len == 0;
    }

    /// Time went by for a question, and for the end of the session. Gives back when it does again.
    pub fn asking(s: *App) ?u64 {
        s.end.step(s);
        @import("stuck.zig").step(s);
        var at: u64 = s.end.deadline(s) orelse std.math.maxInt(u64);
        if (s.ask) |a| {
            if (a.waited(s.time)) s.stir();
            if (a.what == .share and a.choose.settle(s)) s.stir();
            if (a.next(s.time)) |t| at = @min(at, t);
        }
        return if (at == std.math.maxInt(u64)) null else at;
    }

    // ── sudo ──────────────────────────────────────────────────────────────────────────────────

    /// The question goes away. True: with the password in it, it is tried first (main.zig).
    pub fn answer(s: *App, go: bool) void {
        const a = s.ask orelse return;
        if (go) if (a.way()) |way| {
            if (s.end.busy.len > 0) return;
            s.answer(false);
            return s.end.begin(s, way);
        } else if (a.what == .stuck) {
            s.desk.end(a.number);
            return s.answer(false);
        };
        if (go) {
            if (a.can()) {
                a.state = .trying;
                a.all = false;
                if (a.what == .wifi) s.internet.join(a.app.slice(), a.secret.buf[0..a.secret.len]);
            }
            return s.stir();
        }
        if (a.what == .wifi and a.state == .trying) s.internet.drop();
        a.secret.wipe();
        s.gpa.destroy(a);
        s.ask = null;
        s.stir();
    }
};

pub fn holds(list: []const []const u8, id: []const u8) bool {
    return placeOf(list, id) != null;
}
pub fn placeOf(list: []const []const u8, id: []const u8) ?usize {
    for (list, 0..) |i, k| if (std.mem.eql(u8, i, id)) return k;
    return null;
}
fn takeOut(list: *std.ArrayList([]const u8), id: []const u8) void {
    while (placeOf(list.items, id)) |k| _ = list.orderedRemove(k);
}
fn putIn(gpa: Allocator, list: *std.ArrayList([]const u8), id: []const u8, k: usize) void {
    takeOut(list, id);
    list.insert(gpa, @min(k, list.items.len), id) catch {};
}
