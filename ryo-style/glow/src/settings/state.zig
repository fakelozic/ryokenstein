//! What Settings knows, and what happens when something is chosen. The pages (pages.zig) say what there is,
//! the views draw it, and everything that is pressed, typed or found comes here.

const std = @import("std");
const zui = @import("zui");
const look = @import("../look.zig");
const kit = @import("../kit.zig");
const prefs = @import("../prefs.zig");
const app_mod = @import("../app.zig");
const chimes = @import("../chimes.zig");
const internet = @import("../internet.zig");
const Job = @import("../job.zig").Job;
const Families = @import("families.zig").Families;
const Sites = @import("sites.zig").Sites;
const site = @import("site");
const fault = @import("../fault.zig");
const pages = @import("pages.zig");
const keylist = @import("keylist.zig");
const things = @import("things.zig");
const search = @import("search.zig");
const snapshots = @import("back.zig");
const files = @import("files.zig");
const walls = @import("walls");
const turn = @import("turn");
const pictures = @import("pictures.zig");
const faces = @import("../face.zig");
const screens = @import("screens.zig");
const Lamps = @import("../lamps.zig").Lamps;
const bus = @import("near");
const Accounts = @import("accounts.zig").Accounts;
const privacy = @import("privacy.zig");
const Privacy = privacy.Privacy;
const recent = @import("recent");
const Change = @import("change.zig").Change;
const Tint = @import("pal.zig").Tint;
const Pc = @import("pc.zig").Pc;

const App = app_mod.App;
const Name = app_mod.Name;
const Prefs = prefs.Prefs;
const Page = pages.Page;
const What = pages.What;
const Ui = zui.Ui;
const Rect = zui.draw.Rect;
const Track = zui.motion.Track;
const sys = zui.os.sys;
const Allocator = std.mem.Allocator;
const ms = std.time.ns_per_ms;
const second = std.time.ns_per_s;

/// What a control on a page is known by.
pub const Id = struct {
    what: What,
    n: u64 = 0,

    pub fn eql(a: Id, b: Id) bool {
        return a.what == b.what and a.n == b.n;
    }
};

pub const Value = union(enum) { on: bool, pick: usize, number: f32, press, words: []const u8 };

/// Something that can be reached with Tab.
pub const Stop = struct { id: Id, r: Rect };
pub const Act = enum { press, less, more, up, down, first, last };

/// The plate under a choice: where it is, and whether it is in the hand.
pub const Slide = struct { x: Track = .{}, w: Track = .{}, held: ?f32 = null, from: f32 = 0, chosen: ?usize = null, ready: bool = false };

/// What one control needs from picture to picture.
pub const Widget = struct {
    track: Track = .{},
    slide: Slide = .{},
    ready: bool = false,
    /// How wide the widest of its names is, and for which names.
    wide: f32 = 0,
    measured: u64 = std.math.maxInt(u64),
};

/// The list that a choice opens.
pub const Menu = struct {
    id: Id,
    at: usize,
    /// Opened with a key: the list begins at the choice then too.
    scroll: kit.Scroll = .{},
    fresh: bool = true,
    /// The keys moved in it: what they are on comes into sight.
    follow: bool = false,
    r: Rect = .{ .x = 0, .y = 0, .w = 0, .h = 0 },
    typed: Name = .{},
    typed_at: u64 = 0,
};

/// Another program, in English, with its complaints. And one behind sudo, which makes our mark first (fault.zig).
const aloud: [*:0]const u8 = "export LC_ALL=C; exec \"$@\" 2>&1";
const marked: [*:0]const u8 = "printf '\\006'; exec \"$@\"";
const press_them = "Press a key combination.";

pub const Dialog = struct {
    what: enum { display, forget, keys, reset_keys, wifi, admin, password, clear, clear_recent },
    title: Name,
    words: Name = .{},
    yes: []const u8,
    no: []const u8 = "Cancel",
    /// Whether "yes" can be pressed.
    ready: bool = true,
    /// It says no by itself then.
    until: u64 = 0,
    /// It wants a password, which is in `ask` then. There the rest of its state is too.
    secret: bool = false,
    ask: @import("../app.zig").Ask = .{},
    /// The shortcut, or the network, it is about.
    about: Name = .{},
};

/// What the window with all wallpapers shows.
pub const Shelf = enum {
    all,
    used,
    own,
    landscape,
    abstract,
    illustration,
    solid,

    pub fn title(q: Shelf) []const u8 {
        return switch (q) {
            .all => "All",
            .used => "Recently used",
            .own => "Added by you",
            .landscape => "Landscape",
            .abstract => "Abstract",
            .illustration => "Illustration",
            .solid => "Solid colours",
        };
    }
};

pub const Settings = struct {
    app: App,
    /// All wallpapers are a window of their own, run by a second one of this program.
    window: enum { settings, walls } = .settings,
    shelf: Shelf = .all,
    /// What is on it now, as it was searched for, and in how many columns.
    order: std.ArrayList(usize) = .empty,
    columns: usize = 3,
    tint: Tint = undefined,

    page: Page = .look,
    /// The window with all wallpapers chooses the lock screen's.
    for_lock: bool = false,
    trail: [32]Page = @splat(.look),
    trail_len: usize = 1,
    trail_at: usize = 0,
    /// Goes up when another page is shown.
    visit: u32 = 0,
    scroll: kit.Scroll = .{},
    nav: kit.Scroll = .{},
    /// What the list at the left brought into sight last: this page, in a list so high.
    nav_seen: struct { page: ?Page = null, high: f32 = 0 } = .{},
    /// The list at the left closes when the window gets narrow.
    rail: struct { ready: bool = false, wide: Track = .{}, words: Track = .{}, search: Track = .{} } = .{},

    field: zui.Field = .{},
    hits: []const search.Hit = &.{},
    cursor: usize = 0,
    found: ?struct { id: Id, at: u64, seen: bool = false } = null,

    /// What has the keys. `ringed`: it was reached with them, so it is shown.
    focus: ?Id = null,
    ringed: bool = false,
    act: ?struct { id: Id, act: Act } = null,
    stops: std.ArrayList(Stop) = .empty,
    /// The one with the keys comes into sight.
    reveal: bool = false,
    /// The mouse moved since the last key.
    pointed: bool = false,
    /// The last press on the title bar: two of them make the window large.
    title_at: u64 = 0,
    /// It is held by its title bar, and can go along.
    title_held: bool = false,
    /// How high the whole page is, and where its bar was taken.
    page_high: f32 = 0,
    /// How high what is in each of its sections is.
    section_high: [24]f32 = @splat(0),
    bar_from: f32 = 0,
    /// The words that are typed on a page, and which row they are in.
    edit: zui.Field = .{},
    editing: ?Id = null,

    widgets: std.AutoHashMapUnmanaged(u64, *Widget) = .empty,
    /// A slider is moved: the number counts at once, and is written down when it is let go.
    held: ?struct { id: Id, value: f32, at: u64 } = null,
    menu: ?Menu = null,
    dialog: ?Dialog = null,
    /// The wallpaper that is seen as large as the screen; and the one that is made ready for that.
    viewer: ?Name = null,
    wanted: ?Name = null,
    /// Since when, and whether the window has the whole screen by now.
    viewer_at: u64 = 0,
    whole: bool = false,
    /// Until it has its own size again, what was seen last stays.
    leaving: ?Name = null,
    /// The dots of the screen, as far as is known.
    dots: ?[2]u32 = null,
    /// What had the keys before a question or a large picture took them.
    before: ?Id = null,
    /// What was found in the folder the wallpapers come from, and since which visit.
    turn_seen: ?struct { visit: u32, folder: u64, any: ?bool } = null,
    /// The three wallpapers on the first page, and since which visit.
    three: [3]Name = @splat(.{}),
    three_at: [3]usize = @splat(0),
    three_of: ?u32 = null,
    /// `undo`: a wallpaper was taken away, and was the one of the desktop, or wasn't.
    snack: struct { words: Name = .{}, until: u64 = 0, undo: ?struct { desktop: bool, lock: bool } = null } = .{},

    /// The rows of the page that is shown, made anew when anything changed.
    rows: std.heap.ArenaAllocator,
    groups: []const pages.Group = &.{},
    rows_of: ?struct { page: Page, version: u64 } = null,
    hits_arena: std.heap.ArenaAllocator,

    // ── what lies outside the settings file ──────────────────────────────────────────────────
    defaults: files.Defaults,
    starts: files.Starts,
    pictures: pictures.Pictures,
    pc: Pc = .{},
    screens: std.ArrayList(screens.Screen) = .empty,
    lamps: Lamps = .{},
    /// Whether the night light does anything here.
    can_warm: bool = false,
    /// The one the page "Displays" is about.
    screen: usize = 0,
    bus: bus.Bus,
    /// Who has an account here, once somebody looks.
    accounts: Accounts,
    privacy: Privacy,
    /// Another password, while the question for it is open.
    change_password: Change = .{},
    lists: std.heap.ArenaAllocator,
    zones: []const []const u8 = &.{},
    layouts: []const files.Layout = &.{},
    heard: files.Heard = .{},
    zone: Name = .{},
    places: usize = 0,
    /// So many things are in the clipboard's list.
    copies: usize = 0,
    net: Net = .{},
    families: Families,
    /// Websites that are to be apps.
    sites: Sites = .{},
    /// A short word that is to grow.
    shorts: @import("shorts.zig").Shorts = .{},
    /// Another program that changes what only it may.
    job: Job = .{},
    doing: enum { nothing, zone, name, itself, login, net, snapshot, go_back, dont_go } = .nothing,
    /// The computer logs this person in by itself when it starts. Null: that isn't to be had.
    itself: ?bool = null,
    /// The name to log in with can be changed, and what it will be from the next start on.
    renames: bool = false,
    next_login: Name = .{},
    /// What RyOS can go back to. Null: it can't.
    backs: ?[]const snapshots.Snapshot = null,
    /// What it is asked for: a time zone, a name.
    want: Name = .{},
    /// It was refused, and is tried again with a password.
    locked: bool = false,
    next_net: ?NetWish = null,

    // What only the window can do (settings.zig).
    asks: struct {
        close: bool = false,
        minimize: bool = false,
        maximize: bool = false,
        move: bool = false,
        again: bool = false,
        note: bool = false,
        choose: bool = false,
        face: bool = false,
        walls: bool = false,
        folder: bool = false,

        pub fn any(a: @This()) bool {
            return a.close or a.minimize or a.maximize or a.move or a.again or a.note or a.choose or a.face or a.walls or a.folder;
        }
    } = .{},
    maximized: bool = false,
    /// It meets the sides of the screen: no round corners, and no edge of its own.
    square: bool = false,
    /// The mouse is on words that can be typed.
    over_words: bool = false,
    /// A small lock screen is in sight, and says what time it is.
    clocked: bool = false,
    size: [2]f32 = .{ 1080, 820 },
    active: bool = true,

    pub const Net = struct {
        ready: bool = false,
        /// Null: NetworkManager has no say in it.
        metered: ?bool = null,
        known: ?bool = null,
    };
    const NetWish = union(enum) { look, metered: bool, known: bool, leave: Name };

    /// In place: its address is kept.
    pub fn init(s: *Settings, gpa: Allocator, env: sys.Environ) !void {
        s.* = .{
            .app = try .init(gpa, env),
            .rows = .init(gpa),
            .hits_arena = .init(gpa),
            .defaults = .init(gpa),
            .starts = .init(gpa),
            .pictures = .{ .gpa = gpa, .env = env },
            .bus = .init(gpa),
            .accounts = .init(gpa),
            .privacy = .{ .rights = .{ .gpa = gpa } },
            .lists = .init(gpa),
            .families = .{ .arena = .init(gpa) },
        };
        s.dress();
    }
    pub fn deinit(s: *Settings) void {
        const gpa = s.app.gpa;
        s.shut();
        s.field.deinit(gpa);
        s.edit.deinit(gpa);
        s.stops.deinit(gpa);
        s.forget();
        s.widgets.deinit(gpa);
        s.rows.deinit();
        s.hits_arena.deinit();
        s.defaults.deinit();
        s.starts.deinit();
        s.pictures.deinit();
        s.order.deinit(gpa);
        s.bus.deinit();
        s.accounts.deinit();
        s.privacy.deinit(gpa);
        s.change_password.end();
        s.change_password.job.deinit(gpa);
        for (s.screens.items) |*o| o.deinit(gpa);
        s.screens.deinit(gpa);
        s.job.deinit(gpa);
        s.families.deinit(gpa);
        s.sites.job.deinit(gpa);
        s.lists.deinit();
        if (s.backs) |old| s.app.gpa.free(old);
        s.app.deinit();
    }

    pub fn choices(s: *const Settings) *const Prefs {
        return s.app.choices();
    }
    pub fn stir(s: *Settings) void {
        s.app.stir();
    }

    /// The colours, after a choice.
    pub fn dress(s: *Settings) void {
        s.app.dress();
        s.tint = .of(s.app.pal.light, s.choices().accent);
    }
    pub fn wall(s: *const Settings) walls.Look {
        return .{ .light = s.app.pal.light, .accent = s.choices().accent };
    }

    /// Kept, and seen by everything that reads it. Here first: the file comes after.
    fn change(s: *Settings, next: Prefs) void {
        s.app.store.set(next);
        s.dress();
    }

    /// Pictures were added. One alone is meant to be used at once; many are only put there.
    pub fn added(s: *Settings, got: *const pictures.Added) void {
        s.snack = .{};
        if (got.face) return s.faced(got);
        if (got.good == 1 and got.bad == 0) s.useOwn(got.last.slice());
        if (got.good > 0) s.shelve(.own);
        if (got.bad == 1) s.sayFor(8, "Couldn’t add one image. Try PNG, JPEG or WebP.", .{}) else if (got.bad > 1) s.sayFor(8, "Couldn’t add {d} images. Try PNG, JPEG or WebP.", .{got.bad});
        s.stir();
    }
    /// The person has another picture.
    fn faced(s: *Settings, got: *const pictures.Added) void {
        if (got.good == 0) return s.sayFor(8, "Couldn’t open the picture. Try PNG, JPEG or WebP.", .{});
        var p = s.choices().*;
        p.me.photo = got.last.slice();
        p.me.letter = false;
        s.knownBy(p);
        pictures.keepFace(s.app.env, got.last.slice());
    }
    /// The login screens of other desktops, and theirs on this one, have it from the accounts service.
    fn knownBy(s: *Settings, p: Prefs) void {
        const before: Name = .of(s.choices().me.shown());
        s.change(p);
        const m = &s.choices().me;
        // One that another desktop gave them stays while only a sky is chosen.
        if (std.mem.eql(u8, before.slice(), m.shown())) return;
        if (m.shown().len == 0) return s.accounts.picture("");
        const at = sys.Path.join(&.{ (pictures.faces(s.app.env) orelse return).slice(), m.photo }) catch return;
        s.accounts.picture(at.slice());
    }
    fn useOwn(s: *Settings, file: []const u8) void {
        var b: [300]u8 = undefined;
        s.useWall(std.fmt.bufPrint(&b, pictures.own ++ "{s}", .{file}) catch return);
    }
    /// Another part of the wallpapers is shown.
    pub fn shelve(s: *Settings, to: Shelf) void {
        s.shelf = to;
        s.field.set(s.app.gpa, "", 0);
        s.scroll = .{};
        s.stir();
    }
    /// Sorts out what is on the shelf, as it was searched for.
    pub fn shelfNow(s: *Settings) []const usize {
        s.order.clearRetainingCapacity();
        const words = std.mem.trim(u8, s.field.text(), " ");
        const all = s.wallsNow();
        var used: [Prefs.Wall.most_used][]const u8 = undefined;
        const n = s.usedNow(&used);
        for (0..if (s.shelf == .used) n else all.len) |j| {
            const i = if (s.shelf == .used) s.wallThere(used[j]) orelse continue else j;
            if (s.shelf != .used and !lies(s.shelf, all[i].kind)) continue;
            if (words.len > 0 and std.ascii.findIgnoreCase(pictures.titleOf(all[i].slice()), words) == null) continue;
            s.order.append(s.app.gpa, i) catch break;
        }
        return s.order.items;
    }
    /// Those that were used, the one that is seen now first, also when nobody ever chose one.
    fn usedNow(s: *const Settings, out: *[Prefs.Wall.most_used][]const u8) usize {
        out[0] = s.wallNow();
        var n: usize = 1;
        for (s.choices().wall.used) |u| if (n < out.len and !std.mem.eql(u8, u, out[0])) {
            out[n] = u;
            n += 1;
        };
        return n;
    }
    fn lies(shelf: Shelf, kind: pictures.Kind) bool {
        return switch (shelf) {
            .all => true,
            .used => false,
            .own => kind == .own,
            .landscape => kind == .landscape,
            .abstract => kind == .abstract,
            .illustration => kind == .illustration,
            .solid => kind == .solid,
        };
    }
    /// How many there are on it, whatever is searched for.
    pub fn shelved(s: *Settings, shelf: Shelf) usize {
        var n: usize = 0;
        if (shelf == .used) {
            var used: [Prefs.Wall.most_used][]const u8 = undefined;
            for (used[0..s.usedNow(&used)]) |u| n += @intFromBool(s.wallThere(u) != null);
        } else for (s.wallsNow()) |*w| n += @intFromBool(lies(shelf, w.kind));
        return n;
    }
    /// The desktop's wallpaper is never one that isn't there.
    fn takeAway(s: *Settings, n: u64) void {
        const at = for (s.wallsNow(), 0..) |*w, i| {
            if (w.kind == .own and kit.hash(w.slice()) == n) break i;
        } else return;
        const name = s.wallsNow()[at].name;
        const was = std.mem.eql(u8, name.slice(), s.choices().wallName());
        const was_lock = std.mem.eql(u8, name.slice(), s.choices().lock.wall);
        // The keys go on with its neighbour.
        const next: ?Name = for (s.order.items, 0..) |i, j| {
            if (i == at) break if (j + 1 < s.order.items.len) s.wallsNow()[s.order.items[j + 1]].name else if (j > 0) s.wallsNow()[s.order.items[j - 1]].name else null;
        } else null;
        if (!s.pictures.remove(name.slice()[pictures.own.len..])) return s.say("Couldn’t remove the wallpaper. Try again.", .{});
        if (was or was_lock) {
            var p = s.choices().*;
            if (was) p.wall.name = "";
            // Without its own it has the desktop's.
            if (was_lock) p.lock.wall = "";
            s.change(p);
        }
        s.focus = if (next) |*q| .{ .what = .wall, .n = kit.hash(q.slice()) } else null;
        s.sayFor(8, "Removed “{s}”. The original file is unchanged.", .{pictures.titleOf(name.slice())});
        s.snack.undo = .{ .desktop = was, .lock = was_lock };
    }
    fn undo(s: *Settings) void {
        const was = s.snack.undo orelse return;
        s.snack = .{};
        const file = s.pictures.restore() orelse return s.say("Couldn’t restore the wallpaper. Add the image again.", .{});
        if (was.desktop or was.lock) {
            var b: [300]u8 = undefined;
            const name = std.fmt.bufPrint(&b, "{s}{s}", .{ pictures.own, file.slice() }) catch return;
            var p = s.choices().*;
            if (was.desktop) p.wall.name = name;
            if (was.lock) p.lock.wall = name;
            s.change(p);
        }
        s.stir();
    }

    // ── where one is ─────────────────────────────────────────────────────────────────────────

    /// Somebody wants to see this: a page, or a question on one.
    pub fn bring(s: *Settings, to: []const u8) void {
        const asks = std.mem.eql(u8, to, "password");
        const at: things.Place = if (asks) .{ .page = .users } else things.placeOf(to) orelse return;
        s.viewer = null;
        if (!pages.there(s, at.page)) {
            // Somebody looked for what this computer doesn't have, or what is off.
            s.go(pages.parent(at.page) orelse .net);
            return s.say("{s} isn’t available on this computer.", .{pages.title(at.page)});
        }
        s.go(at.page);
        if (asks) s.askChange();
        const id = at.row orelse return;
        _ = s.hits_arena.reset(.retain_capacity);
        if (search.rowAt(s, s.hits_arena.allocator(), at.page, id) catch null) |h| s.reach(&h);
    }
    pub fn go(s: *Settings, page: Page) void {
        if (page != s.page) {
            if (s.trail_at + 1 == s.trail.len) {
                std.mem.copyForwards(Page, s.trail[0 .. s.trail.len - 1], s.trail[1..]);
                s.trail_at -= 1;
            }
            s.trail_at += 1;
            s.trail[s.trail_at] = page;
            s.trail_len = s.trail_at + 1;
        }
        s.show(page);
    }
    fn show(s: *Settings, page: Page) void {
        s.settle();
        s.leaveField();
        if (page != s.page or s.field.text().len > 0) s.scroll = .{};
        s.page = page;
        s.visit += 1;
        s.field.set(s.app.gpa, "", 0);
        s.hits = &.{};
        s.cursor = 0;
        s.menu = null;
        s.found = null;
        s.focus = null;
        s.forget();
        s.opened();
        s.stir();
    }
    /// What a page needs from outside, read when it is seen.
    fn opened(s: *Settings) void {
        if (!s.app.live) return;
        switch (s.page) {
            .panel, .tray, .bell => {
                _ = s.lists.reset(.retain_capacity);
                s.zones = &.{};
                s.layouts = &.{};
                s.heard = files.heard(s.lists.allocator(), s.app.env);
            },
            .users => {
                s.accounts.start(s.app.env, true);
                s.itself = files.loginsItself(s.accounts.me().login.slice());
                s.renames = files.canRename();
                s.next_login = files.nextName(s.accounts.me().uid);
            },
            .info, .back => s.lookBack(),
            .wins => s.places = files.places(s.app.gpa, s.app.env),
            .clip => s.recount(),
            .privacy => s.privacy.look(s.app.env),
            .look => if (s.families.sans.len == 0) s.families.look(s.app.env),
            .type => s.families.look(s.app.env),
            .net, .wired => {
                s.app.internet.asks.look = true;
                s.app.internet.asks.scan = s.page == .net;
                s.next_net = .look;
            },
            else => {},
        }
    }
    /// Something may have been copied while nobody was here.
    pub fn recount(s: *Settings) void {
        if (!s.app.live or s.page != .clip) return;
        const n = files.copies(s.app.env);
        if (n == s.copies) return;
        s.copies = n;
        s.stir();
    }
    pub fn online(s: *const Settings) bool {
        return s.field.text().len == 0 and switch (s.page) {
            .net, .wired => true,
            else => false,
        };
    }

    pub fn canTravel(s: *const Settings, by: i2) bool {
        if (s.field.text().len > 0) return by < 0;
        return if (by < 0) s.trail_at > 0 else s.trail_at + 1 < s.trail_len;
    }
    pub fn travel(s: *Settings, by: i2) void {
        if (!s.canTravel(by)) return;
        if (s.field.text().len > 0) return s.show(s.page);
        if (by < 0) s.trail_at -= 1 else s.trail_at += 1;
        s.show(s.trail[s.trail_at]);
    }

    /// The rows of the page that is shown.
    pub fn rowsNow(s: *Settings) []const pages.Group {
        if (s.rows_of) |r| if (r.page == s.page and r.version == s.app.version) return s.groups;
        _ = s.rows.reset(.retain_capacity);
        s.groups = pages.of(s, s.rows.allocator(), s.page) catch &.{};
        s.rows_of = .{ .page = s.page, .version = s.app.version };
        return s.groups;
    }

    // ── the search ───────────────────────────────────────────────────────────────────────────

    pub fn searched(s: *Settings) void {
        if (s.window == .walls) {
            s.scroll = .{};
            return s.stir();
        }
        if (s.app.live and s.families.sans.len == 0) s.families.look(s.app.env);
        _ = s.hits_arena.reset(.retain_capacity);
        s.hits = search.find(s, s.hits_arena.allocator(), s.field.text()) catch &.{};
        s.cursor = 0;
        s.scroll = .{};
        s.menu = null;
        s.stir();
    }
    /// Goes to what was found. What is grey points to the switch that wakes it.
    pub fn hit(s: *Settings, i: usize) void {
        if (i >= s.hits.len) return;
        s.reach(&s.hits[i]);
    }
    fn reach(s: *Settings, h: *const search.Hit) void {
        const row = h.row;
        if (row.kind == .jump) return s.go(row.kind.jump.page);
        const id: Id = if (h.owner) |o| o.id else row.id;
        const owner: ?Name = if (h.owner) |o| .of(o.label) else null;
        s.go(h.page);
        if (owner) |o| s.say("First turn on {s}.", .{o.slice()});
        s.found = .{ .id = id, .at = s.app.time };
        s.focus = id;
        s.ringed = false;
        s.stir();
    }

    pub fn clearSearch(s: *Settings) void {
        s.field.set(s.app.gpa, "", 0);
        s.searched();
    }

    pub fn openMenu(s: *Settings, id: Id) void {
        s.settle();
        s.leaveField();
        const now = @import("view.zig").choicesOf(s, id) orelse return;
        s.menu = .{ .id = id, .at = now.now orelse 0 };
        s.pointed = false;
        s.stir();
    }

    /// Another wallpaper seen large, the one that is seen taken (0), or none any more.
    pub fn lookOn(s: *Settings, by: ?i32) void {
        const name = &(s.viewer orelse return);
        const all = s.wallsNow();
        const at: usize = for (all, 0..) |*w, i| {
            if (std.mem.eql(u8, w.slice(), name.slice())) break i;
        } else 0;
        if (by == 0 and !std.mem.eql(u8, name.slice(), s.wallNow())) s.set(.{ .what = .wall }, .{ .pick = at });
        if (by == null or by == 0) {
            s.leaving = s.viewer;
            s.viewer = null;
            s.wanted = null;
            s.viewer_at = s.app.time;
            s.focus = s.before;
        } else s.wanted = all[@intCast(@mod(@as(i32, @intCast(at)) + by.?, @as(i32, @intCast(all.len))))].name;
        s.stir();
    }

    /// So long the window may take to become as large as the screen, or as small as it was.
    const patience = 300 * ms;
    /// The wallpaper that fills the window now.
    pub fn viewing(s: *const Settings) ?*const Name {
        const late = !s.app.live or s.app.time >= s.viewer_at + patience;
        if (s.viewer) |*name| return if (s.whole or late) name else null;
        return if (s.leaving != null and s.whole and !late) &s.leaving.? else null;
    }
    /// Makes one as large as the screen: also while the mouse is only on its button, so it is there with the click.
    /// True: it is there.
    pub fn foresee(s: *Settings, name: []const u8) bool {
        const k = s.app.scale;
        const dots = s.dots orelse [2]u32{ @intFromFloat(@ceil(s.size[0] * k)), @intFromFloat(@ceil(s.size[1] * k)) };
        return s.pictures.fetch(name, &s.wall(), dots[0], dots[1]);
    }
    /// One that is wanted is shown when it is made.
    fn sight(s: *Settings) void {
        if (s.pictures.stepped()) s.stir();
        const name = &(s.wanted orelse return);
        if (!s.foresee(name.slice())) return;
        if (s.viewer == null) {
            s.viewer_at = s.app.time;
            s.before = s.focus;
            s.focus = null;
        }
        s.viewer = name.*;
        s.wanted = null;
        s.stir();
    }

    // ── what is held from picture to picture ─────────────────────────────────────────────────

    pub fn widget(s: *Settings, id: Id) *Widget {
        const key = @as(u64, @backingInt(id.what)) << 56 ^ id.n;
        if (s.widgets.get(key)) |w| return w;
        const w = s.app.gpa.create(Widget) catch return &spare;
        w.* = .{};
        s.widgets.put(s.app.gpa, key, w) catch {
            s.app.gpa.destroy(w);
            return &spare;
        };
        return w;
    }
    var spare: Widget = .{};
    fn forget(s: *Settings) void {
        var it = s.widgets.valueIterator();
        while (it.next()) |w| s.app.gpa.destroy(w.*);
        s.widgets.clearRetainingCapacity();
    }

    // ── keys that move about ─────────────────────────────────────────────────────────────────

    /// Tells of a control that can be reached. What a key does to it now, if it does.
    pub fn stop(s: *Settings, id: Id, r: Rect) ?Act {
        s.stops.append(s.app.gpa, .{ .id = id, .r = r }) catch {};
        const a = s.act orelse return null;
        if (!a.id.eql(id)) return null;
        s.act = null;
        return a.act;
    }
    pub fn focused(s: *const Settings, id: Id) bool {
        return s.focus != null and s.focus.?.eql(id);
    }
    pub fn take(s: *Settings, id: Id) void {
        s.focus = id;
        s.ringed = false;
    }
    pub fn tabbed(s: *Settings, back: bool) void {
        const all = s.stops.items;
        if (all.len == 0) return;
        const at: ?usize = for (all, 0..) |q, i| {
            if (s.focused(q.id)) break i;
        } else null;
        var next = if (at) |i| (if (back) (i + all.len - 1) % all.len else (i + 1) % all.len) else if (back) all.len - 1 else 0;
        // Hundreds of wallpapers are one stop, at the one that is chosen; the arrows go about in them.
        if (s.window == .walls and all[next].id.what == .wall) {
            const in = if (s.focus) |id| id.what == .wall or id.what == .large or id.what == .remove else false;
            const own_card = in and s.focus.?.what != .wall and s.focus.?.n == all[next].id.n;
            if (in and !own_card) {
                while (all[next].id.what == .wall) next = if (back) (next + all.len - 1) % all.len else (next + 1) % all.len;
            } else if (!in) {
                const chosen = kit.hash(s.wallNow());
                for (all, 0..) |q, i| if (q.id.what == .wall) {
                    if (all[next].id.what != .wall or q.id.n == chosen or i < next and all[next].id.n != chosen) next = i;
                };
            }
        }
        s.settle();
        s.leaveField();
        s.focus = all[next].id;
        s.ringed = true;
        s.reveal = true;
        if (s.focus.?.what == .search) s.field.pickAll() else s.enterField(all[next].id);
        s.stir();
    }

    // ── words that are typed on a page ───────────────────────────────────────────────────────

    pub fn enterField(s: *Settings, id: Id) void {
        // A field without the keys is left again with the next picture.
        if (!s.focused(id)) s.take(id);
        if (s.editing != null and s.editing.?.eql(id)) return;
        s.leaveField();
        const now = switch (id.what) {
            .name => s.pc.name.slice(),
            .me_name => s.accounts.me().name.slice(),
            .me_login => s.loginSoon(),
            .trying => "",
            .site => s.sites.words(),
            .short => s.shorts.from.slice(),
            .short_to => s.shorts.to.slice(),
            else => return,
        };
        s.edit.set(s.app.gpa, now, now.len);
        if (id.what == .trying) s.edit.pickAll();
        s.editing = id;
        s.stir();
    }
    /// What they log in with, or will from the next start on.
    pub fn loginSoon(s: *Settings) []const u8 {
        return if (s.next_login.len > 0) s.next_login.slice() else s.accounts.me().login.slice();
    }
    pub fn leaveField(s: *Settings) void {
        const id = s.editing orelse return;
        s.editing = null;
        switch (id.what) {
            .site => s.sites.typed(s.edit.text()),
            .short => s.shorts.from.typed(s.edit.text()),
            .short_to => s.shorts.to.typed(s.edit.text()),
            else => {},
        }
        if (id.what == .name or id.what == .me_name or id.what == .me_login) {
            const words = std.mem.trim(u8, s.edit.text(), " ");
            const was = switch (id.what) {
                .name => s.pc.name.slice(),
                .me_login => s.loginSoon(),
                else => s.accounts.me().name.slice(),
            };
            if (words.len > 0 and !std.mem.eql(u8, words, was)) s.set(id, .{ .words = words });
        }
        s.stir();
    }

    /// What would show them. Null: nothing here can.
    pub fn siteBrowser(s: *Settings) ?site.Browser {
        const d = &s.defaults;
        // The apps may be others since it was last read.
        d.look(s.app.env, &s.app.apps);
        const web = d.can.get(.web);
        const now = d.now.get(.web) orelse web.len;
        return site.browserOf(&s.app.apps, if (now < web.len) web[now].id else "");
    }
    fn siteEnd(s: *Settings, end: ?Sites.End) void {
        defer s.stir();
        switch (end orelse return) {
            .gone => s.say("Removed", .{}),
            .not => |why| s.sayFor(8, "{s}", .{why}),
            .made => |m| {
                var p = s.choices().*;
                if (!pages.has(p.pins, m.id.slice())) {
                    const all = s.app.gpa.alloc([]const u8, p.pins.len + 1) catch return;
                    defer s.app.gpa.free(all);
                    @memcpy(all[0..p.pins.len], p.pins);
                    all[p.pins.len] = m.id.slice();
                    p.pins = all;
                    s.change(p);
                }
                s.sayFor(6, "{s} is an app now. It is in the dock.", .{m.name.slice()});
            },
        }
    }

    // ── what is shown for a moment ───────────────────────────────────────────────────────────

    pub fn say(s: *Settings, comptime words: []const u8, args: anytype) void {
        var b: [256]u8 = undefined;
        const line = std.fmt.bufPrint(&b, words, args) catch return;
        s.snack = .{ .words = .of(line), .until = s.app.time + 2700 * ms };
        s.stir();
    }
    /// For so many seconds: there is more to read, or something to do about it.
    pub fn sayFor(s: *Settings, long: u64, comptime words: []const u8, args: anytype) void {
        s.say(words, args);
        s.snack.until = s.app.time + long * second;
    }

    /// The next moment something here changes by itself.
    pub fn deadline(s: *const Settings) ?u64 {
        var at: u64 = std.math.maxInt(u64);
        if (s.snack.until > s.app.time) at = @min(at, s.snack.until);
        if ((s.viewer != null and !s.whole or s.leaving != null) and s.viewer_at + patience > s.app.time) at = @min(at, s.viewer_at + patience);
        if (s.held) |h| at = @min(at, h.at);
        if (s.dialog) |*d| if (d.until > 0) {
            at = @min(at, d.until - (d.until -| s.app.time -| 1) / second * second);
        } else if (d.ask.next(s.app.time)) |t| {
            at = @min(at, t);
        };
        return if (at == std.math.maxInt(u64)) null else at;
    }
    /// Time went by.
    pub fn tick(s: *Settings, now: u64) void {
        const before = s.app.time;
        s.app.time = now;
        if (s.snack.until > before and s.snack.until <= now) s.stir();
        if (s.viewer_at + patience > before and s.viewer_at + patience <= now) s.stir();
        if (s.held) |h| if (now >= h.at) s.settle();
        if (s.dialog) |*d| if (d.until > 0) {
            if (now >= d.until) return s.answer(false);
            if ((d.until - before + second - 1) / second != (d.until - now + second - 1) / second) s.counted();
        } else if (d.ask.waited(now)) s.stir();
    }

    // ── choosing ─────────────────────────────────────────────────────────────────────────────

    /// A slider is moved. `let`: it was let go.
    pub fn slid(s: *Settings, id: Id, value: f32, let: bool) void {
        // How loud it is counts while it is moved, and how bright.
        if (id.what == .out or id.what == .in or id.what == .volume) {
            s.louder(id, value);
            if (let and id.what == .out) s.app.sound.tap.end();
            return;
        }
        if (id.what == .brightness) return s.set(id, .{ .number = value });
        if (s.held) |h| if (!h.id.eql(id)) s.settle();
        // Some are chosen by looking at what they do: they count while they are moved, now and then.
        const by: u64 = if (watched(id.what)) |often| (if (s.held) |h| h.at else s.app.time + often) else std.math.maxInt(u64);
        s.held = .{ .id = id, .value = value, .at = if (let) s.app.time else by };
        if (let) s.settle();
        s.stir();
    }
    fn watched(what: What) ?u64 {
        return switch (what) {
            .warmth => 100 * ms,
            .dock_size => 60 * ms,
            else => null,
        };
    }
    /// The same with a key: more of them may follow.
    pub fn nudged(s: *Settings, id: Id, value: f32) void {
        if (id.what == .out or id.what == .in or id.what == .volume) {
            s.louder(id, value);
            if (id.what == .out) s.app.sound.tap.soon(s.app.time);
            return;
        }
        if (id.what == .brightness) return s.set(id, .{ .number = value });
        if (s.held) |h| if (!h.id.eql(id)) s.settle();
        s.held = .{ .id = id, .value = value, .at = s.app.time + 300 * ms };
        s.stir();
    }
    fn louder(s: *Settings, id: Id, value: f32) void {
        if (id.what == .out) if (s.app.sound.now.chosen(.out)) |o| s.app.sound.tap.begin(o);
        s.set(id, .{ .number = value });
    }
    /// One of the desktop's own sounds is louder or quieter now, or its speaker was pressed. It is heard as it is now.
    fn sounds(s: *Settings, of: chimes.Of, v: Value) void {
        var p = s.choices().*;
        const now: u8 = switch (of) {
            inline else => |w| now: {
                const loud = &@field(p.sounds.loud, @tagName(w));
                if (v == .number) loud.* = @min(100, rounded(u8, v));
                if (w == .alarm) {
                    loud.* = @max(loud.*, prefs.Prefs.Loud.least_alarm);
                    break :now loud.*;
                }
                const on = &@field(p.sounds, @tagName(w));
                // Setting it to something is wanting to hear it.
                on.* = if (v == .number) loud.* > 0 else !(on.* and loud.* > 0);
                if (on.* and loud.* == 0) loud.* = 50;
                break :now if (on.*) loud.* else 0;
            },
        };
        s.change(p);
        if (now > 0) s.app.chimes.tried(&s.app, of);
    }
    /// Writes down what was moved last.
    pub fn settle(s: *Settings) void {
        const h = s.held orelse return;
        s.held = null;
        s.set(h.id, .{ .number = h.value });
    }

    fn rounded(T: type, v: Value) T {
        return @intFromFloat(std.math.clamp(@round(v.number), 0, std.math.maxInt(T)));
    }

    pub fn set(s: *Settings, id: Id, v: Value) void {
        var p = s.choices().*;
        const E = struct {
            fn pick(T: type, at: usize) T {
                return std.enums.values(T)[at];
            }
        };
        switch (id.what) {
            .mode => p.mode = ([_]@import("choices").Mode{ .light, .dark, .auto })[v.pick],
            .accent => p.accent = prefs.Accent.ones[@min(v.pick, prefs.Accent.ones.len - 1)],
            .accents => p.accent = prefs.Accent.twos[@min(v.pick, prefs.Accent.twos.len - 1)],
            .sets => p.accent = prefs.Accent.sets[@min(v.pick, prefs.Accent.sets.len - 1)],
            .through => p.through = E.pick(@TypeOf(p.through), v.pick),
            .windows => p.windows = E.pick(@TypeOf(p.windows), v.pick),
            .wall => {
                const all = s.wallsNow();
                if (v.pick >= all.len) return;
                const name = all[v.pick].name;
                return s.useWall(name.slice());
            },
            .whom => {
                s.for_lock = v.pick == 1;
                return s.stir();
            },
            .lock_layout => p.lock.layout = E.pick(@TypeOf(p.lock.layout), v.pick),
            // Its own begins as what is there now.
            .turn => {
                // It begins with the folder, and not at all without one.
                if (v.on and p.wall.turn.folder.len == 0) {
                    s.asks.folder = true;
                    return s.stir();
                }
                p.wall.turn.on = v.on;
            },
            .turn_folder => {
                s.asks.folder = true;
                return s.stir();
            },
            .turn_every => p.wall.turn.every = E.pick(@TypeOf(p.wall.turn.every), v.pick),
            .lock_same => p.lock.wall = if (v.on) "" else p.wallName(),
            .lock_seconds => p.lock.seconds = v.on,
            .lock_messages => p.lock.messages = v.on,
            .lock_previews => p.lock.previews = v.on,
            .lock_music => p.lock.music = v.on,
            .lock_dark => p.lock.dark = pages.locks[v.pick],
            .lock_sleep => p.lock.sleep = v.on,
            .lock_now => {
                // The window program hears it from the login service.
                s.app.run(&.{ "loginctl", "lock-session" });
                return;
            },
            .site_add => return s.siteEnd(s.sites.add(s.app.env, if (s.siteBrowser()) |b| b.app.id else "")),
            .short_add => {
                const q = &s.shorts;
                if (q.from.len == 0 or q.to.len == 0) return;
                if (q.wrong()) |why| return s.sayFor(6, "{s}", .{why});
                const all = q.with(s.app.gpa, p.keyboard.short) catch return;
                defer s.app.gpa.free(all);
                p.keyboard.short = all;
                s.change(p);
                q.* = .{};
                // The next one can be typed at once.
                return s.enterField(.{ .what = .short });
            },
            .short_remove => {
                const all = s.app.gpa.alloc(@import("choices").Short, p.keyboard.short.len) catch return;
                defer s.app.gpa.free(all);
                var n: usize = 0;
                for (p.keyboard.short) |x| if (kit.hash(x.from) != id.n) {
                    all[n] = x;
                    n += 1;
                };
                p.keyboard.short = all[0..n];
                return s.change(p);
            },
            .site_remove => {
                for (s.app.apps.all) |*x| if (site.ours(x.id) and kit.hash(x.id) == id.n) {
                    // Its places go with it: nothing would ever stand there again.
                    const without = struct {
                        fn without(list: []const []const u8, name: []const u8, out: [][]const u8) []const []const u8 {
                            var n: usize = 0;
                            for (list) |o| if (!std.mem.eql(u8, o, name)) {
                                out[n] = o;
                                n += 1;
                            };
                            return out[0..n];
                        }
                    }.without;
                    const room = s.app.gpa.alloc([]const u8, p.pins.len + if (p.favourites) |f| f.len else 0) catch return;
                    defer s.app.gpa.free(room);
                    const end = s.sites.remove(s.app.env, x.id);
                    if (end == null) {
                        const many = p.pins.len;
                        p.pins = without(p.pins, x.id, room[0..many]);
                        if (p.favourites) |f| p.favourites = without(f, x.id, room[many..]);
                        s.change(p);
                    }
                    return s.siteEnd(end);
                };
                return;
            },
            .motion => p.motion = pages.speeds[v.pick],
            .open => p.open = E.pick(@TypeOf(p.open), v.pick),
            .demo => {
                if (p.motion == 0 or p.open == .instant) return s.say("Windows open instantly", .{});
                s.asks.again = true;
                return s.stir();
            },
            .icons => p.panel.icons = ([_]u8{ 20, 24, 28 })[v.pick],
            .font => {
                if (v.pick >= s.families.sans.len) return;
                p.text.font = s.families.sans[v.pick];
            },
            .mono => {
                if (v.pick >= s.families.mono.len) return;
                p.text.mono = s.families.mono[v.pick];
            },
            .text_size => p.text.size = E.pick(@TypeOf(p.text.size), v.pick),
            .side => p.panel.side = E.pick(prefs.Side, v.pick),
            .dock_on => p.panel.dock.on = v.on,
            .dock_edge => p.panel.dock.edge = E.pick(prefs.Prefs.Panel.Dock.Edge, v.pick),
            .dock_fill => p.panel.dock.fill = E.pick(prefs.Fill, v.pick),
            .dock_show => p.panel.dock.show = E.pick(@TypeOf(p.panel.dock.show), v.pick),
            .dock_size => p.panel.dock.size = rounded(u8, v),
            .dock_grow => p.panel.dock.grow = rounded(u8, v),
            .fill => (if (p.panel.side == .dock) &p.panel.bar else &p.panel.low).* = E.pick(prefs.Fill, v.pick),
            .memory => p.panel.memory_when = E.pick(@TypeOf(p.panel.memory_when), v.pick),
            .memory_as => p.panel.memory = E.pick(Prefs.Panel.Memory, v.pick),
            .date => p.panel.date = v.on,
            .seconds => p.panel.seconds = v.on,
            .twelve => p.panel.twelve = v.pick == 0,
            .clock => p.panel.clock = if (v.pick == 0) .mono else .text,
            .keep => return s.listed(.keep, id.n, v.on),
            .mute => return s.listed(.mute, id.n, !v.on),
            .heard => return s.listed(.through, id.n, v.on),
            .place => p.place = E.pick(@TypeOf(p.place), v.pick),
            .forget => return s.open(.{ .what = .forget, .title = .of("Forget all saved window positions?"), .yes = "Forget all" }),
            .focus => p.focus = E.pick(@TypeOf(p.focus), v.pick),
            .snap => p.snap = v.on,
            .overview => p.overview.on = v.on,
            .overview_all => p.overview.all = v.pick == 1,
            .spaces_on => p.spaces.on = v.on,
            .spaces => p.spaces.count = @intCast(v.pick + 1),
            .spaces_as => p.spaces.show = E.pick(@TypeOf(p.spaces.show), v.pick),
            .launcher => p.launcher = E.pick(@TypeOf(p.launcher), v.pick),
            .web, .files, .pics, .film, .write, .term => {
                const use = std.meta.stringToEnum(files.Use, @tagName(id.what)).?;
                if (!s.defaults.choose(s.app.env, use, v.pick)) s.say("Couldn’t save the default app. Try again.", .{});
                return s.stir();
            },
            .starts => {
                for (s.app.apps.all[0..s.app.apps.shown]) |*a| if (kit.hash(a.id) == id.n) {
                    if (!s.starts.set(s.app.env, a, v.on)) s.say("Couldn’t change which apps open at login. Try again.", .{});
                    return s.stir();
                };
                return;
            },
            .radio => {
                s.app.internet.setRadio(v.on);
                return s.stir();
            },
            .dns => {
                s.app.internet.setDns(E.pick(internet.Dns, v.pick));
                return s.stir();
            },
            .metered => {
                s.net.metered = v.on;
                s.next_net = .{ .metered = v.on };
                return s.stir();
            },
            .known => {
                s.net.known = v.on;
                s.next_net = .{ .known = v.on };
                return s.stir();
            },
            .network => {
                const i = &s.app.internet;
                for (i.spots[0..i.count]) |*q| if (kit.hash(q.name.slice()) == id.n) {
                    if (q.on) {
                        q.on = false;
                        s.next_net = .{ .leave = q.name };
                    } else i.join(q.name.slice(), "");
                    return s.stir();
                };
                return;
            },
            .bluetooth => {
                s.bus.setOn(v.on);
                return s.stir();
            },
            .device => {
                for (s.bus.devices[0..s.bus.count]) |*d| if (kit.hash(d.path.slice()) == id.n) {
                    s.bus.use(d.path.slice());
                    return s.stir();
                };
                return;
            },
            .find => {
                s.bus.look(s.app.time);
                return s.stir();
            },
            .out_device, .in_device => {
                const kind: @FieldType(@import("../sound.zig").One, "kind") = if (id.what == .out_device) .out else .in;
                s.app.sound.choose(kind, id.n);
                return s.stir();
            },
            .pin_device => return s.pinDevice(id.n),
            .out, .in => {
                const o = s.app.sound.now.chosen(if (id.what == .out) .out else .in) orelse return;
                if (v == .number) s.app.sound.set(o.kind, o.key, rounded(u16, v)) else s.app.sound.mute(o.kind, o.key);
                return s.stir();
            },
            .volume => {
                if (v == .number) s.app.sound.set(.app, id.n, rounded(u16, v)) else s.app.sound.mute(.app, id.n);
                return s.stir();
            },
            .recording => {
                if (v == .number) s.app.sound.set(.rec, id.n, rounded(u16, v)) else s.app.sound.mute(.rec, id.n);
                return s.stir();
            },
            .way => {
                var i: usize = 0;
                for (s.app.sound.now.waysNow()) |*w| if (w.card == id.n) {
                    if (i == v.pick) {
                        s.app.sound.use(w.card, w.key);
                        return s.stir();
                    }
                    i += 1;
                };
                return;
            },
            .own_sound => return s.sounds(.interaction, v),
            .message_sound => return s.sounds(.messages, v),
            .alarm_sound => return s.sounds(.alarm, v),
            .loud => {
                p.loud = v.on;
                if (!v.on) if (s.app.sound.now.chosen(.out)) |o| if (o.volume > 100) s.app.sound.set(.out, o.key, 100);
            },
            .monitor => {
                s.screen = v.pick;
                return s.stir();
            },
            .size, .rate, .scale => return s.tryDisplay(id.what, v.pick),
            .brightness => {
                const o = s.screenNow() orelse return;
                s.lamps.set(o.name.slice(), @min(100, rounded(u8, v)));
                return s.stir();
            },
            .power => {
                s.bus.setMode(E.pick(bus.Mode, v.pick));
                return s.stir();
            },
            .dark => p.rest.dark = pages.darks[v.pick],
            .sleep => p.rest.sleep = pages.sleeps[v.pick],
            .button => p.rest.button = E.pick(@TypeOf(p.rest.button), v.pick + @intFromBool(!s.app.end.sleeps.can)),
            .quiet => p.notify.quiet = v.on,
            .group => p.notify.group = v.on,
            .words => p.notify.words = v.on,
            .stay => p.notify.stay = rounded(u8, v),
            .corner => {
                p.notify.place = if (v.pick == 1) .top_right else .bottom_right;
                // One comes right there, so the place is seen and not only named.
                s.asks.note = true;
            },
            .note => {
                s.asks.note = true;
                return s.stir();
            },
            .clip_on => p.clip.on = v.on,
            .clip_most => p.clip.most = ([_]u16{ 50, 100, 500 })[v.pick],
            .clip_pictures => p.clip.pictures = v.on,
            .clip_stay => p.clip.stay = v.on,
            .clip_secrets => p.clip.secrets = !v.on,
            .clip_clear => return s.open(.{ .what = .clear, .title = .of("Clear clipboard and history?"), .words = .of("This can’t be undone."), .yes = "Clear all" }),
            .camera, .microphone => {
                if (!s.privacy.setAll(s.app.env, s.app.live, if (id.what == .camera) .camera else .microphone, v.on)) return s.say("Couldn’t change that. Try again.", .{});
                return s.stir();
            },
            .camera_app, .microphone_app => {
                const device: privacy.Device = if (id.what == .camera_app) .camera else .microphone;
                var arena: std.heap.ArenaAllocator = .init(s.app.gpa);
                defer arena.deinit();
                for (s.privacy.apps(arena.allocator(), device) catch return) |*u| if (kit.hash(u.key) == id.n) s.privacy.rights.set(device, u.key, v.on);
                return s.stir();
            },
            .records => {
                var arena: std.heap.ArenaAllocator = .init(s.app.gpa);
                defer arena.deinit();
                for (s.privacy.films(arena.allocator()) catch return) |app_| if (kit.hash(app_) == id.n) s.privacy.rights.askAgain(app_);
                return s.stir();
            },
            .recent => p.recent = v.on,
            .recent_clear => return s.open(.{ .what = .clear_recent, .title = .of("Clear recent files?"), .words = .of("The list of files you opened is emptied, in all apps. The files themselves stay."), .yes = "Clear" }),
            .layout => p.keyboard.layout = s.layoutsNow()[v.pick].name,
            .delay => p.keyboard.delay = rounded(u16, v),
            .repeat => p.keyboard.rate = rounded(u8, v),
            .keys => return s.open(.{ .what = .keys, .title = titled("Shortcut for {s}", keylist.own[id.n].title), .words = .of(press_them), .yes = "Save", .ready = false, .about = .of(keylist.own[id.n].field) }),
            .reset_keys => return s.open(.{ .what = .reset_keys, .title = .of("Restore default shortcuts?"), .words = .of("This replaces your own shortcuts."), .yes = "Restore" }),
            .main => p.mouse.main = E.pick(@TypeOf(p.mouse.main), v.pick),
            .pointer => p.mouse.pointer = E.pick(@TypeOf(p.mouse.pointer), v.pick),
            .night => p.night.on = v.on,
            .warmth => p.night.warmth = rounded(u8, v),
            .speed => p.mouse.speed = rounded(u8, v),
            .accelerate => p.mouse.constant = !v.on,
            .double => p.mouse.double = rounded(u16, v),
            .wheel => p.mouse.scroll = rounded(u8, v),
            .natural => p.mouse.natural = v.on,
            .shake => p.mouse.find = v.on,
            .tap => p.touchpad.tap = v.on,
            .typing => p.touchpad.typing = v.on,
            .zone => return s.ask(.zone, s.zonesNow()[v.pick]),
            .name => return s.ask(.name, v.words),
            // After the skies comes the picture.
            .hue => {
                p.me.letter = v.pick < faces.many;
                if (p.me.letter) p.me.hue = @intCast(v.pick);
                if (p.me.photo.len == 0) p.me.letter = false;
                return s.knownBy(p);
            },
            .face => {
                s.asks.face = true;
                return;
            },
            .password => return s.askChange(),
            .no_password => return s.ask(.itself, if (v.on) "on" else "off"),
            .snapshot => return s.ask(.snapshot, "Taken by you"),
            .dont_go => return s.ask(.dont_go, "stay"),
            .go_back => {
                var b: [16]u8 = undefined;
                return s.ask(.go_back, std.fmt.bufPrint(&b, "{d}", .{id.n}) catch return);
            },
            .me_name => {
                // The system keeps more than the name in that line, with commas between.
                if (std.mem.findAny(u8, v.words, ",:=") != null) return s.say("Use a name without commas, colons or equals signs.", .{});
                s.accounts.rename(v.words);
                return s.stir();
            },
            .me_login => {
                if (files.noName(v.words)) |why| return s.say("{s}", .{why});
                for (s.accounts.others()) |*o| if (std.mem.eql(u8, o.login.slice(), v.words)) return s.say("Somebody else has this username.", .{});
                return s.ask(.login, v.words);
            },
            .add => {
                s.asks.choose = true;
                return s.stir();
            },
            .remove => return s.takeAway(id.n),
            .undo => return s.undo(),
            .large => {
                s.wanted = for (s.wallsNow()) |*w| {
                    if (kit.hash(w.slice()) == id.n) break w.name;
                } else return;
                return s.stir();
            },
            .all => {
                s.asks.walls = true;
                return s.stir();
            },
            .jump, .hush, .trying, .site, .short, .short_to, .value, .other, .space_keys, .search, .nav, .back, .forward, .clear, .crumb, .minimize, .maximize, .close, .yes, .no, .before, .after, .done => return,
        }
        s.change(p);
    }

    /// Whose wallpaper is chosen here: the lock screen's on its page, and in the other window as it says there.
    pub fn forLock(s: *const Settings) bool {
        return if (s.window == .walls) s.for_lock else s.page == .lock;
    }
    /// The one that is seen now, the desktop's or the lock screen's.
    pub fn wallNow(s: *const Settings) []const u8 {
        const c = s.choices();
        return if (s.forLock() and c.lock.wall.len > 0) c.lock.wall else c.wallName();
    }

    /// All wallpapers: the person's own first.
    pub fn wallsNow(s: *Settings) []const pictures.Wall {
        return s.pictures.all();
    }
    fn wallThere(s: *Settings, name: []const u8) ?usize {
        for (s.wallsNow(), 0..) |*w, i| if (std.mem.eql(u8, w.slice(), name)) return i;
        return null;
    }
    /// The three to choose from on the first page: those used last, and then the first of ours. They stay
    /// where they are while the page is open, so nothing moves away under the mouse.
    pub fn threeNow(s: *Settings) []const usize {
        const now = s.wallThere(s.wallNow()) orelse s.wallThere(s.choices().firstWall()) orelse return &.{};
        const good = s.three_of == s.visit and for (s.three[0..], 0..) |*n, i| {
            s.three_at[i] = s.wallThere(n.slice()) orelse break false;
        } else true;
        if (good) for (s.three_at) |i| if (i == now) return &s.three_at;
        s.three_at[0] = now;
        var n: usize = 1;
        const all = s.wallsNow();
        var used: [Prefs.Wall.most_used][]const u8 = undefined;
        const many = s.usedNow(&used);
        for (0..many + all.len) |i| {
            if (n == 3) break;
            const next = if (i < many) s.wallThere(used[i]) orelse continue else i - many;
            // One's own are only here when they were used.
            if (i >= many and all[next].kind == .own) continue;
            if (std.mem.findScalar(usize, s.three_at[0..n], next) != null) continue;
            s.three_at[n] = next;
            n += 1;
        }
        for (&s.three, s.three_at[0..]) |*o, i| o.* = all[i].name;
        s.three_of = s.visit;
        return s.three_at[0..n];
    }
    /// It is the wallpaper now, and the first among those used last.
    fn useWall(s: *Settings, name: []const u8) void {
        var p = s.choices().*;
        var before: [Prefs.Wall.most_used][]const u8 = undefined;
        var list: [Prefs.Wall.most_used][]const u8 = undefined;
        list[0] = name;
        var n: usize = 1;
        for (before[0..s.usedNow(&before)]) |u| if (n < list.len and !std.mem.eql(u8, u, name)) {
            list[n] = u;
            n += 1;
        };
        if (s.forLock()) p.lock.wall = name else p.setWall(name);
        p.wall.used = list[0..n];
        s.change(p);
    }

    /// The folder the wallpapers are to come from was chosen: they do, from now on.
    pub fn turnFrom(s: *Settings, folder: []const u8) void {
        var p = s.choices().*;
        p.wall.turn.folder = folder;
        p.wall.turn.on = true;
        s.turn_seen = null;
        s.change(p);
    }
    /// Whether there are pictures in that folder. Null: it isn't there. It is looked at once each time the page is opened.
    pub fn turnPictures(s: *Settings) ?bool {
        const folder = s.choices().wall.turn.folder;
        const key = kit.hash(folder);
        if (s.turn_seen) |*q| if (q.visit == s.visit and q.folder == key) return q.any;
        const got = if (sys.Path.from(folder)) |f| turn.any(s.app.gpa, f) else |_| null;
        s.turn_seen = .{ .visit = s.visit, .folder = key, .any = got };
        return got;
    }

    pub fn zonesNow(s: *Settings) []const []const u8 {
        if (s.zone.len == 0) s.zone = files.zoneNow();
        if (s.zones.len == 0) s.zones = files.zones(s.lists.allocator(), s.lists.allocator().dupe(u8, s.zone.slice()) catch "");
        return s.zones;
    }
    pub fn layoutsNow(s: *Settings) []const files.Layout {
        if (s.layouts.len == 0) s.layouts = files.layouts(s.lists.allocator());
        return s.layouts;
    }

    /// Puts an app into one of the lists, or takes it out.
    fn listed(s: *Settings, which: enum { keep, mute, through }, n: u64, in: bool) void {
        var arena: std.heap.ArenaAllocator = .init(s.app.gpa);
        defer arena.deinit();
        const a = arena.allocator();
        var p = s.choices().*;
        const list = switch (which) {
            .keep => &p.tray.keep,
            .mute => &p.notify.muted,
            .through => &p.notify.through,
        };
        const known = if (which == .keep) s.heard.tray else s.heard.notify;
        var out: std.ArrayList([]const u8) = .empty;
        for (list.*) |id| if (kit.hash(id) != n) out.append(a, id) catch return;
        if (in) for (known) |id| if (kit.hash(id) == n) {
            out.append(a, id) catch return;
            break;
        };
        list.* = out.items;
        s.change(p);
    }

    /// Puts a device of the sound into the sound menu, or takes it out. The names of those that aren't there now stay.
    fn pinDevice(s: *Settings, n: u64) void {
        const name = for (s.app.sound.now.items()) |*o| {
            if (o.kind != .app and pages.deviceKey(o) == n) break o.id.slice();
        } else return;
        if (name.len == 0) return;
        var arena: std.heap.ArenaAllocator = .init(s.app.gpa);
        defer arena.deinit();
        const a = arena.allocator();
        var p = s.choices().*;
        var out: std.ArrayList([]const u8) = .empty;
        for (p.sounds.pins) |id| if (!std.mem.eql(u8, id, name)) out.append(a, id) catch return;
        if (out.items.len == p.sounds.pins.len) out.append(a, name) catch return;
        p.sounds.pins = out.items;
        s.change(p);
    }

    // ── displays ─────────────────────────────────────────────────────────────────────────────

    pub fn screenNow(s: *Settings) ?*screens.Screen {
        if (s.screens.items.len == 0) return null;
        s.screen = @min(s.screen, s.screens.items.len - 1);
        return &s.screens.items[s.screen];
    }
    /// What is chosen for it, or tried out.
    pub fn displayNow(s: *Settings) ?@import("choices").Display {
        const o = s.screenNow() orelse return null;
        const c = s.choices();
        if (c.trial) |d| if (std.mem.eql(u8, d.name, o.name.slice())) return d;
        for (c.displays) |d| if (std.mem.eql(u8, d.name, o.name.slice())) return d;
        const m = o.mode(null);
        return .{ .name = o.name.slice(), .width = m.width, .height = m.height, .rate = m.rate };
    }
    fn tryDisplay(s: *Settings, what: What, pick: usize) void {
        const o = s.screenNow() orelse return;
        var d = s.displayNow().?;
        const m = o.mode(&d);
        var arena: std.heap.ArenaAllocator = .init(s.app.gpa);
        defer arena.deinit();
        const a = arena.allocator();
        d.width = m.width;
        d.height = m.height;
        d.rate = m.rate;
        const before = d;
        switch (what) {
            .size => {
                const all = o.sizes(a);
                if (pick >= all.len) return;
                d.width = all[pick][0];
                d.height = all[pick][1];
                // The rate that is nearest to the one there was.
                const rates = o.rates(a, all[pick]);
                var best = rates[0];
                for (rates) |r| if (@max(r, m.rate) - @min(r, m.rate) < @max(best, m.rate) - @min(best, m.rate)) {
                    best = r;
                };
                d.rate = best;
            },
            .rate => {
                const rates = o.rates(a, .{ m.width, m.height });
                if (pick >= rates.len) return;
                d.rate = rates[pick];
            },
            .scale => {
                if (pick >= @import("choices").Display.scales.len) return;
                d.scale = @import("choices").Display.scales[pick];
            },
            else => return,
        }
        // What is in use already was picked again: there is nothing to try, and nothing to ask.
        if (std.meta.eql(before, d)) return;
        var p = s.choices().*;
        p.trial = d;
        s.change(p);
        s.open(.{ .what = .display, .title = .of("Keep these settings?"), .yes = "Keep", .no = "Go back", .until = s.app.time + 15 * second });
        s.counted();
    }
    fn keepDisplay(s: *Settings, d: @import("choices").Display) void {
        var arena: std.heap.ArenaAllocator = .init(s.app.gpa);
        defer arena.deinit();
        const a = arena.allocator();
        var p = s.choices().*;
        var out: std.ArrayList(@import("choices").Display) = .empty;
        for (p.displays) |o| if (!std.mem.eql(u8, o.name, d.name)) out.append(a, o) catch return;
        out.append(a, d) catch return;
        p.displays = out.items;
        p.trial = null;
        s.change(p);
    }
    /// The question says how much time is left.
    fn counted(s: *Settings) void {
        const d = &(s.dialog orelse return);
        if (d.what != .display) return;
        const o = s.screenNow() orelse return;
        const now = s.displayNow() orelse return;
        const m = o.mode(&now);
        var arena: std.heap.ArenaAllocator = .init(s.app.gpa);
        defer arena.deinit();
        const a = arena.allocator();
        // How long that takes counts down beside it.
        d.words = .of(a.print("{s} at {s}, {d}%. It goes back by itself if you do nothing.", .{ screens.dots(a, .{ m.width, m.height }), screens.hertz(a, m.rate, o.rates(a, .{ m.width, m.height })), now.scale }) catch return);
        s.stir();
    }

    // ── questions ────────────────────────────────────────────────────────────────────────────

    pub fn open(s: *Settings, d: Dialog) void {
        s.settle();
        // A display that is only tried out doesn't stay behind another question.
        if (s.dialog) |*o| if (o.what == .display) s.answer(false);
        s.shut();
        s.menu = null;
        if (s.dialog == null) s.before = s.focus;
        s.focus = null;
        s.dialog = d;
        s.stir();
    }
    /// It goes away, with what was typed in it.
    fn shut(s: *Settings) void {
        const d = &(s.dialog orelse return);
        d.ask.secret.wipe();
        if (d.what == .password) s.change_password.end();
        s.dialog = null;
        s.focus = s.before;
        s.stir();
    }
    /// Asks for a password, for a network or for the PC.
    fn askSecret(s: *Settings, what: @FieldType(Dialog, "what"), title: Name, yes: []const u8, about: []const u8) void {
        s.open(.{ .what = what, .title = title, .yes = yes, .secret = true, .ready = false, .about = .of(about), .ask = .{ .what = if (what == .wifi) .wifi else .admin } });
    }

    /// Another password for whoever is logged in.
    fn askChange(s: *Settings) void {
        const q = &s.change_password;
        q.end();
        if (s.app.live) {
            q.asker = @import("../job.zig").ours(s.app.env, "ryo-password");
            q.changer = @import("../job.zig").ours(s.app.env, "ryo-passwd");
        }
        s.askSecret(.password, .{}, "", "");
        s.turned();
    }
    /// Its question says what is asked for now.
    fn turned(s: *Settings) void {
        const d = &s.dialog.?;
        const w = s.change_password.words();
        d.title = .of(w.title);
        d.words = .of(w.words);
        d.yes = w.yes;
        d.ready = d.ask.can();
        s.stir();
    }

    pub fn answer(s: *Settings, yes: bool) void {
        const d = &(s.dialog orelse return);
        if (yes and !d.ready) return;
        const trying = d.ask.state == .trying;
        if (trying and yes) return;
        const about = d.about;
        switch (d.what) {
            .display => {
                if (yes) {
                    if (s.choices().trial) |new| s.keepDisplay(new);
                } else {
                    var p = s.choices().*;
                    p.trial = null;
                    s.change(p);
                }
            },
            .forget => if (yes) {
                if (!s.app.live or files.forgetPlaces(s.app.env)) s.places = 0 else s.say("Couldn’t forget the window positions. Try again.", .{});
            },
            .keys => if (yes) {
                var p = s.choices().*;
                inline for (@typeInfo(@import("choices").Keys).@"struct".field_names) |f| if (std.mem.eql(u8, f, about.slice())) {
                    @field(p.keys, f) = d.words.slice();
                    s.change(p);
                    break;
                };
            },
            .reset_keys => if (yes) {
                var p = s.choices().*;
                p.keys = .{};
                s.change(p);
            },
            // The panel has them, and hears of it through the choices.
            .clear => if (yes) {
                var p = s.choices().*;
                p.clip.cleared +%= 1;
                s.change(p);
                s.copies = 0;
            },
            .clear_recent => if (yes) {
                if (s.app.live and !recent.clear(s.app.env)) return s.say("Couldn’t clear the list. Try again.", .{});
                s.say("Cleared", .{});
            },
            .wifi => {
                if (yes) {
                    d.ask.state = .trying;
                    d.ask.all = false;
                    d.ready = false;
                    s.app.internet.join(about.slice(), d.ask.secret.buf[0..d.ask.secret.len]);
                    return s.stir();
                }
                if (trying) s.app.internet.drop();
            },
            .password => {
                const q = &s.change_password;
                if (yes) {
                    q.enter(s.app.env, &d.ask, s.app.time);
                    return s.turned();
                }
                // The new one is on its way: it ends in a moment, and says how.
                if (q.step == .again and trying) return;
            },
            .admin => {
                if (yes) {
                    d.ask.state = .trying;
                    d.ready = false;
                    s.locked = true;
                    return s.stir();
                }
                s.job.stop();
                s.locked = false;
                s.doing = .nothing;
                s.asWas();
            },
        }
        s.shut();
    }

    /// Keys pressed while a shortcut is chosen. `wrong`: why they can't be one.
    pub fn bound(s: *Settings, words: []const u8, wrong: ?[]const u8) void {
        const d = &(s.dialog orelse return);
        d.ready = false;
        defer s.stir();
        if (wrong) |w| {
            d.words = .of(w);
            return;
        }
        const k = &s.choices().keys;
        inline for (keylist.own) |q| if (!std.mem.eql(u8, q.field, d.about.slice()) and std.mem.eql(u8, @field(k, q.field), words)) {
            var b: [256]u8 = undefined;
            d.words = .of(std.fmt.bufPrint(&b, "Already used for “{s}”.", .{q.title}) catch "");
            return;
        };
        d.words = .of(words);
        d.ready = true;
    }

    // ── what others do for us ────────────────────────────────────────────────────────────────

    /// Changes the PC's time zone or name.
    fn ask(s: *Settings, what: @FieldType(Settings, "doing"), value: []const u8) void {
        if (value.len == 0) return;
        s.want = .of(value);
        s.locked = false;
        switch (what) {
            .zone => s.zone = .of(value),
            .name => s.pc.name = .of(value),
            .itself => s.itself = std.mem.eql(u8, value, "on"),
            .login => s.next_login = if (std.mem.eql(u8, value, s.accounts.me().login.slice())) .{} else .of(value),
            .snapshot, .go_back, .dont_go => {},
            .nothing, .net => unreachable,
        }
        s.stir();
        if (!s.app.live) return;
        s.job.stop();
        s.doing = what;
        // Those always want a password.
        if (rights(what)) s.askWord() else s.begin("");
    }
    /// The rows say again how it is.
    fn asWas(s: *Settings) void {
        s.zone = .{};
        s.want = .{};
        s.pc.ready = false;
        if (s.itself != null and s.app.live) s.itself = files.loginsItself(s.accounts.me().login.slice());
        if (s.app.live) s.next_login = files.nextName(s.accounts.me().uid);
        if (s.app.live and s.page == .back) s.lookBack();
    }
    /// As if it had just been pressed, for tests and pictures: there no program is started.
    pub fn asking(s: *Settings, what: @FieldType(Settings, "doing"), value: []const u8) void {
        s.want = .of(value);
        s.doing = what;
        s.askWord();
    }
    fn rights(what: @FieldType(Settings, "doing")) bool {
        return switch (what) {
            .itself, .login, .snapshot, .go_back, .dont_go => true,
            else => false,
        };
    }
    fn lookBack(s: *Settings) void {
        if (s.backs) |old| s.app.gpa.free(old);
        s.backs = snapshots.look(s.app.gpa);
    }
    /// "Go back to 26 December, 14:02?"
    fn backTo(s: *const Settings) ?Name {
        const n = std.fmt.parseInt(u32, s.want.slice(), 10) catch return null;
        for (s.backs orelse return null) |*q| if (q.number == n) {
            var b: [64]u8 = undefined;
            var fixed: std.heap.FixedBufferAllocator = .init(&b);
            return titled("Go back to {s}?", pages.moment(fixed.allocator(), q.at, s.choices().panel.twelve) catch return null);
        };
        return null;
    }
    /// The password for what is wanted.
    fn askWord(s: *Settings) void {
        var words: []const u8 = "";
        var title: Name = .{};
        const w: [2][]const u8 = switch (s.doing) {
            .zone => .{ "Change the time zone?", "Change time zone" },
            .name => .{ "Change the device name?", "Change device name" },
            .itself => if (s.itself.?) .{ "Turn on automatic login?", "Turn on" } else .{ "Turn off automatic login?", "Turn off" },
            .login => login: {
                if (s.next_login.len == 0) break :login .{ "Keep your username?", "Keep" };
                title = titled("Change your username to “{s}”?", s.next_login.slice());
                words = "It changes when you restart. Your home folder keeps its name.";
                break :login .{ title.slice(), "Change username" };
            },
            .snapshot => .{ "Take a snapshot?", "Take snapshot" },
            .dont_go => .{ "Stay with RyOS as it is?", "Stay" },
            .go_back => go: {
                title = s.backTo() orelse return s.ended(false);
                words = "It happens when you restart. Your own files stay as they are.";
                break :go .{ title.slice(), "Go back" };
            },
            .nothing, .net => unreachable,
        };
        s.askSecret(.admin, .of(w[0]), w[1], "");
        s.dialog.?.words = .of(words);
    }
    fn begin(s: *Settings, secret: []const u8) void {
        const v = sys.Path.from(s.want.slice()) catch return;
        const zone = s.doing == .zone;
        const way: [*:0]const u8 = switch (s.doing) {
            .snapshot => "take",
            .go_back => "go",
            else => "stay",
        };
        const good = if (s.doing == .snapshot or s.doing == .go_back or s.doing == .dont_go)
            s.job.start(s.app.env, &.{ "sh", "-c", aloud, "sh", "sudo", "-S", "-k", "-p", "", "sh", "-c", marked, "sh", "ryo-back", way, v.z() }, secret)
        else if (s.doing == .itself or s.doing == .login)
            s.job.start(s.app.env, &.{ "sh", "-c", aloud, "sh", "sudo", "-S", "-k", "-p", "", "sh", "-c", marked, "sh", if (s.doing == .login) files.username else files.no_password, v.z() }, secret)
        else if (secret.len == 0)
            s.job.start(s.app.env, if (zone) &.{ "sh", "-c", aloud, "sh", "timedatectl", "--no-ask-password", "set-timezone", v.z() } else &.{ "sh", "-c", aloud, "sh", "hostnamectl", "--no-ask-password", "set-hostname", "--", v.z() }, "")
        else
            s.job.start(s.app.env, if (zone) &.{ "sh", "-c", aloud, "sh", "sudo", "-S", "-k", "-p", "", "sh", "-c", marked, "sh", "timedatectl", "set-timezone", v.z() } else &.{ "sh", "-c", aloud, "sh", "sudo", "-S", "-k", "-p", "", "sh", "-c", marked, "sh", "hostnamectl", "set-hostname", "--", v.z() }, secret);
        if (good) return;
        // What the last one said is no answer to this.
        s.job.said.clearRetainingCapacity();
        s.ended(false);
    }
    pub fn ended(s: *Settings, good: bool) void {
        const what = s.doing;
        s.doing = .nothing;
        switch (what) {
            .nothing => {},
            .net => if (good and s.job.said.items.len > 0) s.heardNet(s.job.said.items),
            .zone, .name, .itself, .login, .snapshot, .go_back, .dont_go => {
                if (good) {
                    s.shut();
                    @import("../clock.zig").settle();
                    s.asWas();
                } else if (s.dialog != null and s.dialog.?.what == .admin) {
                    const d = &s.dialog.?;
                    var b: [80]u8 = undefined;
                    d.ask.failed(fault.sudo(&b, s.job.said.items), s.app.time);
                    s.doing = what;
                } else if (!fault.wantsPassword(s.job.said.items)) {
                    // No password would help. The row says again how it is.
                    s.say("Couldn’t change the {s}. Try again.", .{if (what == .zone) "time zone" else "device name"});
                    s.asWas();
                } else {
                    s.doing = what;
                    s.askWord();
                }
            },
        }
        s.stir();
    }

    /// Takes what the other programs said, and lets the next one begin.
    pub fn step(s: *Settings) void {
        s.sight();
        if (s.privacy.step(s.app.gpa)) s.stir();
        if (s.families.step(s.app.gpa)) if (s.field.text().len > 0) s.searched() else s.stir();
        if (s.job.step(s.app.gpa)) |good| s.ended(good);
        if (s.sites.step(s.app.gpa)) |end| s.siteEnd(end);
        // Its question is open as long as that runs.
        if (s.dialog) |*d| if (d.what == .password) switch (s.change_password.stepped(s.app.gpa, &d.ask, s.app.time)) {
            .nothing => {},
            .something => s.turned(),
            .changed => {
                s.shut();
                s.say("Password changed", .{});
            },
        };
        if (s.locked and !s.job.runs()) {
            s.locked = false;
            const k = &s.dialog.?.ask.secret;
            defer k.wipe();
            k.buf[k.len] = '\n';
            s.begin(k.buf[0 .. k.len + 1]);
        }
        // The panel's part of it opens a question of its own. Here it is one of ours.
        const secret = s.app.ask != null;
        if (secret) s.app.answer(false);
        if (s.app.internet.joined) |j| {
            s.app.internet.joined = null;
            const name = j.name.slice();
            const d: ?*Dialog = if (s.dialog) |*d| (if (d.what == .wifi and d.ask.state == .trying) d else null) else null;
            if (j.wrong == null) {
                if (d != null) s.shut();
            } else if (d) |q| {
                q.ask.failed(j.wrong.?, s.app.time);
                q.ready = q.ask.secret.len > 0;
            } else if (secret and s.dialog == null) {
                s.askSecret(.wifi, titled("Connect to {s}?", name), "Connect", name);
            } else s.say("Couldn’t connect to {s}. Try again.", .{name});
            s.stir();
        }
        if (!s.app.live or s.job.runs() or s.doing != .nothing) return;
        const w = s.next_net orelse return;
        s.next_net = null;
        const link = sys.Path.from(s.app.internet.net.link.name.slice()) catch return;
        s.doing = .net;
        const good = switch (w) {
            .look => s.job.start(s.app.env, &.{ "sh", "-c", net_look, "sh", link.z() }, ""),
            .metered => |on| s.job.start(s.app.env, &.{ "sh", "-c", net_metered, "sh", link.z(), if (on) "yes" else "no" }, ""),
            .known => |on| s.job.start(s.app.env, &.{ "sh", "-c", net_known, "sh", if (on) "yes" else "no" }, ""),
            .leave => |name| blk: {
                const n = sys.Path.from(name.slice()) catch return;
                break :blk s.job.start(s.app.env, &.{ "nmcli", "connection", "down", "id", n.z() }, "");
            },
        };
        if (!good) s.doing = .nothing;
    }
    fn titled(comptime words: []const u8, name: []const u8) Name {
        var b: [256]u8 = undefined;
        return .of(std.fmt.bufPrint(&b, words, .{name}) catch name);
    }

    /// "yes" or "no" or nothing, for each of the two.
    pub fn heardNet(s: *Settings, said: []const u8) void {
        var lines = std.mem.splitScalar(u8, said, '\n');
        s.net = .{ .ready = true, .metered = yesNo(lines.next() orelse ""), .known = yesNo(lines.next() orelse "") };
    }
    fn yesNo(w: []const u8) ?bool {
        return if (std.mem.startsWith(u8, w, "yes")) true else if (std.mem.startsWith(u8, w, "no")) false else null;
    }
};

/// $1: the link. Says whether it is paid for by what goes through, and whether known Wi-Fi is joined by itself.
const net_look: [*:0]const u8 =
    \\export LC_ALL=C.UTF-8
    \\id=; [ -n "$1" ] && id=$(nmcli -g GENERAL.CON-UUID device show "$1" 2>/dev/null)
    \\[ -n "$id" ] && { m=$(nmcli -g connection.metered connection show uuid "$id"); [ "$m" = yes ] && echo yes || echo no; } || echo
    \\nmcli -t -f UUID,TYPE,AUTOCONNECT connection show 2>/dev/null | awk -F: '$2 ~ /wireless/ { n++; if ($3 == "yes") y++ } END { if (n) print (y ? "yes" : "no"); else print "" }'
;
const net_metered: [*:0]const u8 =
    \\export LC_ALL=C.UTF-8
    \\id=$(nmcli -g GENERAL.CON-UUID device show "$1") && [ -n "$id" ] || exit 1
    \\nmcli connection modify uuid "$id" connection.metered "$2" && nmcli device reapply "$1" >/dev/null
    \\exit 0
;
const net_known: [*:0]const u8 =
    \\export LC_ALL=C.UTF-8
    \\nmcli -t -f UUID,TYPE connection show | awk -F: '$2 ~ /wireless/ { print $1 }' | while read -r id; do nmcli connection modify uuid "$id" connection.autoconnect "$1"; done
    \\exit 0
;
