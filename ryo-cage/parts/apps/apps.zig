//! The apps that are installed, from their .desktop files, and starting them.

const std = @import("std");
const zui = @import("zui");
const sys = zui.os.sys;
const spawn = zui.os.spawn;
const linux = std.os.linux;
pub const who = @import("who.zig");
const kinds = @import("kinds.zig");
pub const Kind = kinds.Kind;

fn read(a: std.mem.Allocator, path: [*:0]const u8, most: usize) ?[]u8 {
    return zui.os.private_file.readAlloc(a, path, most, null) catch null;
}

/// One thing an app does when asked from outside (`Actions` in its file).
pub const Offer = struct {
    words: []const u8,
    exec: []const u8,
    about: About = .other,

    /// What it is about, for a sign beside its words. Read from the action's own name, which is the same in every language.
    pub const About = enum {
        private,
        settings,
        window,
        person,
        other,

        fn of(id: []const u8) About {
            const names = [_]struct { []const u8, About }{ .{ "private", .private }, .{ "incognito", .private }, .{ "preferences", .settings }, .{ "settings", .settings }, .{ "config", .settings }, .{ "profile", .person }, .{ "account", .person }, .{ "window", .window }, .{ "new", .window } };
            for (names) |n| if (std.ascii.findIgnoreCase(id, n[0]) != null) return n[1];
            return .other;
        }
    };
};

pub const App = struct {
    /// The .desktop file's name without its ending: "org.kde.dolphin".
    id: []const u8,
    name: []const u8,
    /// Other words it can be found by.
    also: []const u8 = "",
    icon: []const u8,
    /// The .desktop file.
    file: []const u8,
    exec: []const u8,
    /// The folder it wants to start in.
    in: []const u8,
    /// What its windows call themselves, if that is something else.
    class: []const u8,
    terminal: bool,
    /// It has one window only (`SingleMainWindow`): another one can't be asked for.
    single: bool = false,
    /// What opens another window of it, if that isn't `exec` (its action "new-window").
    another: []const u8 = "",
    /// What else it offers from outside, in its own words and order: "New private window", "Settings".
    offers: []const Offer = &.{},
    /// It lives in a box of its own, and can't be given more rights.
    flatpak: bool,
    /// What it complains of goes where our own complaints go: the log. Others say too much there, and what isn't ours to keep.
    logs: bool = false,
    /// It is a terminal itself.
    emulator: bool = false,
    /// Which of a few large groups it belongs to.
    kind: Kind = .other,
};

pub const Apps = struct {
    gpa: std.mem.Allocator,
    arena: std.heap.ArenaAllocator,
    folders: []const []const u8,
    /// Each folder's watch; -1 for one that isn't there. The system makes Flatpak's with the first app from there.
    watches: []i32 = &.{},
    /// By name, for people. What isn't meant for a menu is at the end, after `shown`.
    all: []const App = &.{},
    shown: usize = 0,
    fd: sys.fd_t = -1,

    pub fn init(gpa: std.mem.Allocator, env: sys.Environ) !Apps {
        var s: Apps = .{ .gpa = gpa, .arena = .init(gpa), .folders = &.{} };
        const folders = try foldersOf(gpa, env);
        s.folders = folders;
        errdefer s.deinit();
        s.watches = try gpa.alloc(i32, folders.len);
        @memset(s.watches, -1);
        if (sys.check(linux.inotify_init1(linux.IN.NONBLOCK | linux.IN.CLOEXEC))) |fd| {
            s.fd = @intCast(fd);
            _ = s.follow();
        } else |_| {}
        s.load();
        return s;
    }

    fn watch(s: *const Apps, path: []const u8) i32 {
        const in = linux.IN;
        const at = sys.Path.from(path) catch return -1;
        const w = sys.check(linux.inotify_add_watch(s.fd, at.z(), in.MOVED_TO | in.MOVED_FROM | in.CLOSE_WRITE | in.DELETE | in.CREATE | in.MOVE_SELF | in.ONLYDIR)) catch return -1;
        return @intCast(w);
    }

    /// Watches every folder. For one that isn't there, the nearest above it that is, until it comes.
    /// True: there is one that wasn't there before.
    fn follow(s: *Apps) bool {
        var new = false;
        for (s.folders, s.watches) |f, *w| {
            const had = w.*;
            w.* = s.watch(f);
            var nearest = f;
            // Again after each step: the next one below may have come while we looked above it.
            while (w.* < 0) {
                var up = f;
                while (std.fs.path.dirname(up)) |above| {
                    up = above;
                    if (s.watch(up) >= 0) break;
                }
                w.* = s.watch(f);
                if (up.len == nearest.len) break;
                nearest = up;
            }
            if (w.* >= 0 and w.* != had) new = true;
        }
        return new;
    }

    pub fn deinit(s: *Apps) void {
        if (s.fd >= 0) sys.close(s.fd);
        s.arena.deinit();
        for (s.folders) |f| s.gpa.free(f);
        s.gpa.free(s.folders);
        s.gpa.free(s.watches);
    }

    /// Whether anything in the folders changed since the last time.
    pub fn stirred(s: *Apps) bool {
        var buf: [4096]u8 align(8) = undefined;
        var any = false;
        var heard = false;
        while (true) {
            const n = sys.read(s.fd, &buf) catch 0;
            if (n == 0) break;
            heard = true;
            var i: usize = 0;
            while (i < n) {
                const e: *align(1) const linux.inotify_event = @ptrCast(&buf[i]);
                i += @sizeOf(linux.inotify_event) + e.len;
                // What happens above a missing folder is no news.
                for (s.watches) |*w| if (w.* == e.wd or e.mask & linux.IN.Q_OVERFLOW != 0) {
                    any = true;
                    if (e.mask & linux.IN.IGNORED != 0) w.* = -1;
                };
            }
        }
        return heard and s.follow() or any;
    }

    /// Reads them all. What was handed out before is gone.
    pub fn load(s: *Apps) void {
        _ = s.arena.reset(.free_all);
        s.all = &.{};
        s.shown = 0;
        const a = s.arena.allocator();
        var all: std.ArrayList(App) = .empty;
        var hidden: std.ArrayList(App) = .empty;
        var seen: std.StringHashMapUnmanaged(void) = .empty;
        for (s.folders) |f| folder(a, f, "", &all, &hidden, &seen, 0) catch {};
        std.mem.sort(App, all.items, {}, struct {
            fn less(_: void, x: App, y: App) bool {
                return switch (std.ascii.orderIgnoreCase(x.name, y.name)) {
                    .lt => true,
                    .gt => false,
                    .eq => std.mem.lessThan(u8, x.id, y.id),
                };
            }
        }.less);
        s.shown = all.items.len;
        all.appendSlice(a, hidden.items) catch {};
        s.all = all.items;
    }

    pub fn find(s: *const Apps, id: []const u8) ?*const App {
        for (s.all) |*app| if (std.mem.eql(u8, app.id, id)) return app;
        return null;
    }

    /// Whose window it is that calls itself `name`.
    pub fn owner(s: *const Apps, name: []const u8) ?*const App {
        if (name.len == 0) return null;
        if (s.find(name)) |app| return app;
        for (s.all) |*app| if (app.class.len > 0 and std.ascii.eqlIgnoreCase(app.class, name)) return app;
        for (s.all) |*app| if (std.ascii.eqlIgnoreCase(app.id, name)) return app;
        // "dolphin" for org.kde.dolphin, and the other way round.
        for (s.all) |*app| if (std.ascii.eqlIgnoreCase(last(app.id), last(name))) return app;
        return null;
    }
};

fn last(id: []const u8) []const u8 {
    return id[if (std.mem.findScalarLast(u8, id, '.')) |i| i + 1 else 0..];
}

/// The person's own first. Flatpak's always, also where nobody told us of them.
fn foldersOf(gpa: std.mem.Allocator, env: sys.Environ) ![]const []const u8 {
    var list: std.ArrayList([]const u8) = .empty;
    const home = env.folder("HOME");
    const Add = struct {
        fn one(g: std.mem.Allocator, l: *std.ArrayList([]const u8), base: []const u8, below: []const u8) !void {
            const path = try std.fs.path.join(g, &.{ std.mem.trimEnd(u8, base, "/"), below, "applications" });
            for (l.items) |have| if (std.mem.eql(u8, have, path)) return g.free(path);
            try l.append(g, path);
        }
    };
    if (env.folder("XDG_DATA_HOME")) |d| try Add.one(gpa, &list, d, "") else if (home) |h| try Add.one(gpa, &list, h, ".local/share");
    if (home) |h| try Add.one(gpa, &list, h, ".local/share/flatpak/exports/share");
    var dirs = std.mem.splitScalar(u8, env.get("XDG_DATA_DIRS") orelse "/usr/local/share:/usr/share", ':');
    while (dirs.next()) |d| if (d.len > 0 and d[0] == '/') try Add.one(gpa, &list, d, "");
    try Add.one(gpa, &list, "/var/lib/flatpak/exports/share", "");
    return list.toOwnedSlice(gpa);
}

/// Every .desktop file below `path`; one in a folder is called "folder-name.desktop".
fn folder(a: std.mem.Allocator, path: []const u8, prefix: []const u8, all: *std.ArrayList(App), hidden: *std.ArrayList(App), seen: *std.StringHashMapUnmanaged(void), deep: usize) !void {
    const at = try sys.Path.from(path);
    const fd = try sys.open(at.z(), .{ .ACCMODE = .RDONLY, .DIRECTORY = true, .CLOEXEC = true }, 0);
    defer sys.close(fd);
    var buf: [8192]u8 align(8) = undefined;
    while (true) {
        const n = try sys.check(linux.getdents64(fd, &buf, buf.len));
        if (n == 0) return;
        var i: usize = 0;
        while (i < n) {
            const e: *align(1) linux.dirent64 = @ptrCast(&buf[i]);
            const name = std.mem.sliceTo(@as([*:0]const u8, @ptrCast(&buf[i + @offsetOf(linux.dirent64, "name")])), 0);
            const kind = e.type;
            i += e.reclen;
            if (name[0] == '.') continue;
            const full = sys.Path.join(&.{ path, name }) catch continue;
            if (!std.mem.endsWith(u8, name, ".desktop")) {
                if (deep < 3 and sys.entryKind(fd, full.z(), kind) == .directory) folder(a, full.slice(), try a.print("{s}{s}-", .{ prefix, name }), all, hidden, seen, deep + 1) catch {};
                continue;
            }
            const id = try a.print("{s}{s}", .{ prefix, name[0 .. name.len - ".desktop".len] });
            // The first one found counts, even when all it says is that the app is hidden.
            if ((try seen.getOrPut(a, id)).found_existing) continue;
            const text = read(a, full.z(), 1 << 20) orelse continue;
            var shown = true;
            if (parse(a, id, try a.dupe(u8, full.slice()), text, &shown)) |app| try (if (shown) all else hidden).append(a, app);
        }
    }
}

fn yes(text: []const u8, key: []const u8) bool {
    return std.mem.eql(u8, entry(text, key) orelse "", "true");
}

fn parse(a: std.mem.Allocator, id: []const u8, file: []const u8, text: []const u8, shown: *bool) ?App {
    if (!std.mem.eql(u8, entry(text, "Type") orelse "Application", "Application") or yes(text, "Hidden")) return null;
    const exec = plain(a, entry(text, "Exec") orelse return null) catch return null;
    shown.* = !yes(text, "NoDisplay") and ours(text) and there(entry(text, "TryExec") orelse "");
    return .{
        .id = id,
        .name = plain(a, entry(text, "Name") orelse id) catch id,
        .also = a.print("{s} {s} {s}{s}", .{ last(id), entry(text, "GenericName") orelse "", entry(text, "Keywords") orelse "", kinds.of(a, entry(text, "Categories") orelse "") catch "" }) catch "",
        .icon = entry(text, "Icon") orelse "",
        .file = file,
        .exec = exec,
        .in = entry(text, "Path") orelse "",
        .class = entry(text, "StartupWMClass") orelse "",
        .terminal = yes(text, "Terminal"),
        // The second is what GNOME's apps said before there was a word for it.
        .single = yes(text, "SingleMainWindow") or yes(text, "X-GNOME-SingleWindow"),
        .another = anotherOf(a, text) catch "",
        .offers = offersOf(a, text, exec) catch &.{},
        .flatpak = entry(text, "X-Flatpak") != null,
        .logs = yes(text, "X-Ryokenstein-Log"),
        .emulator = std.mem.find(u8, entry(text, "Categories") orelse "", "TerminalEmulator") != null,
        .kind = .of(entry(text, "Categories") orelse ""),
    };
}

/// More would be a list to read.
pub const most_offers = 6;

fn isNewWindow(id: []const u8) bool {
    return for ([_][]const u8{ "new-window", "newwindow", "new_window" }) |name| {
        if (std.ascii.eqlIgnoreCase(id, name)) break true;
    } else false;
}

/// An action's part of the file.
fn actionOf(a: std.mem.Allocator, text: []const u8, id: []const u8, key: []const u8) !?[]const u8 {
    return try plain(a, entryOf(text, try a.print("[Desktop Action {s}]", .{id}), key) orelse return null);
}

fn anotherOf(a: std.mem.Allocator, text: []const u8) ![]const u8 {
    var ids = std.mem.tokenizeAny(u8, entry(text, "Actions") orelse "", "; ");
    while (ids.next()) |id| if (isNewWindow(id)) return try actionOf(a, text, id, "Exec") orelse "";
    return "";
}

/// All but another window, for which there is a word of ours, and but what only opens the app, whatever it calls that.
fn offersOf(a: std.mem.Allocator, text: []const u8, exec: []const u8) ![]const Offer {
    var out: std.ArrayList(Offer) = .empty;
    var ids = std.mem.tokenizeAny(u8, entry(text, "Actions") orelse "", "; ");
    while (ids.next()) |id| {
        if (out.items.len == most_offers) break;
        if (isNewWindow(id)) continue;
        const words = try actionOf(a, text, id, "Name") orelse continue;
        const does = try actionOf(a, text, id, "Exec") orelse continue;
        if (words.len == 0 or does.len == 0 or std.mem.eql(u8, bare(does), bare(exec))) continue;
        try out.append(a, .{ .words = words, .exec = does, .about = .of(id) });
    }
    return out.items;
}

/// Without the place for files at its end.
fn bare(exec: []const u8) []const u8 {
    const s = std.mem.trimEnd(u8, exec, " ");
    return if (s.len > 2 and s[s.len - 2] == '%') std.mem.trimEnd(u8, s[0 .. s.len - 2], " ") else s;
}

/// Meant for every desktop, or for ours.
fn ours(text: []const u8) bool {
    var only = std.mem.tokenizeScalar(u8, entry(text, "OnlyShowIn") orelse return true, ';');
    while (only.next()) |d| if (std.mem.eql(u8, d, "Ryokenstein")) return true;
    return false;
}

/// Whether the program it needs is there.
fn there(try_exec: []const u8) bool {
    if (try_exec.len == 0 or try_exec[0] != '/') return true;
    const p = sys.Path.from(try_exec) catch return true;
    return spawn.runnable(p.z());
}

/// The value of `key` in the file's own group.
fn entry(text: []const u8, key: []const u8) ?[]const u8 {
    return entryOf(text, "[Desktop Entry]", key);
}
fn entryOf(text: []const u8, group: []const u8, key: []const u8) ?[]const u8 {
    var in = false;
    var lines = std.mem.tokenizeAny(u8, text, "\r\n");
    while (lines.next()) |line| {
        if (line[0] == '[') {
            if (in) return null;
            in = std.mem.eql(u8, std.mem.trimEnd(u8, line, " "), group);
            continue;
        }
        if (!in) continue;
        const k, const v = std.mem.cutScalar(u8, line, '=') orelse continue;
        if (std.mem.eql(u8, std.mem.trim(u8, k, " \t"), key)) return std.mem.trim(u8, v, " \t");
    }
    return null;
}

/// Takes out the file format's own backslashes (\\ is one, \s a space).
fn plain(a: std.mem.Allocator, s: []const u8) ![]const u8 {
    if (std.mem.findScalar(u8, s, '\\') == null) return s;
    var out: std.ArrayList(u8) = .empty;
    var i: usize = 0;
    while (i < s.len) : (i += 1) {
        if (s[i] != '\\' or i + 1 == s.len) {
            try out.append(a, s[i]);
            continue;
        }
        i += 1;
        switch (s[i]) {
            's' => try out.append(a, ' '),
            'n' => try out.append(a, '\n'),
            't' => try out.append(a, '\t'),
            'r' => try out.append(a, '\r'),
            '\\' => try out.append(a, '\\'),
            else => |c| try out.appendSlice(a, &.{ '\\', c }),
        }
    }
    return out.items;
}

/// Longer than any command that means something. A line of 40 KB can ask for its app's name ten thousand times.
const most_command = 64 << 10;

/// The words of an Exec line, without the places for files: nothing is opened with it.
fn split(a: std.mem.Allocator, s: []const u8, name: []const u8) ![]const [*:0]const u8 {
    return splitWith(a, s, name, null);
}
/// The same with a file in its place: as a path, or as an address where it asks for one. Without a place for it, it comes last.
fn splitWith(a: std.mem.Allocator, s: []const u8, name: []const u8, file: ?File) ![]const [*:0]const u8 {
    var out: std.ArrayList([*:0]const u8) = .empty;
    var used = false;
    var total: usize = 0;
    var i: usize = 0;
    while (i < s.len) {
        while (i < s.len and s[i] == ' ') i += 1;
        if (i == s.len) break;
        var word: std.ArrayList(u8) = .empty;
        var quoted = false;
        var empty_ok = false;
        while (i < s.len and (quoted or s[i] != ' ')) : (i += 1) switch (s[i]) {
            '"' => {
                quoted = !quoted;
                empty_ok = true;
            },
            '\\' => if (quoted and i + 1 < s.len) {
                i += 1;
                try word.append(a, s[i]);
            } else try word.append(a, '\\'),
            '%' => if (i + 1 < s.len) {
                i += 1;
                if (s[i] == '%') try word.append(a, '%');
                if (s[i] == 'c') {
                    if (total + word.items.len + name.len > most_command) return error.TooLong;
                    try word.appendSlice(a, name);
                }
                if (file) |f| if (std.mem.findScalar(u8, "fFuU", s[i]) != null) {
                    used = true;
                    try word.appendSlice(a, if (std.ascii.toLower(s[i]) == 'u') f.uri else f.path);
                };
            },
            else => |c| try word.append(a, c),
        };
        total += word.items.len;
        if (word.items.len > 0 or empty_ok) try out.append(a, try a.dupeSentinel(u8, word.items, 0));
    }
    if (file) |f| if (!used and out.items.len > 0) try out.append(a, try a.dupeSentinel(u8, f.path, 0));
    return out.items;
}

/// Terminals, and how each is told to run something. ghost-kitty is ours.
const terminals = [_][2][]const u8{ .{ "ghost-kitty", "-e" }, .{ "ghostty", "-e" }, .{ "xdg-terminal-exec", "" }, .{ "foot", "" }, .{ "kitty", "" }, .{ "alacritty", "-e" }, .{ "konsole", "-e" }, .{ "xterm", "-e" } };

/// The program and the words that start it, in `a`.
pub fn command(a: std.mem.Allocator, env: sys.Environ, app: *const App) ?[]const [*:0]const u8 {
    return commandWith(a, env, app, null);
}
const File = struct { path: []const u8, uri: []const u8 };
fn commandWith(a: std.mem.Allocator, env: sys.Environ, app: *const App, file: ?File) ?[]const [*:0]const u8 {
    const words = splitWith(a, app.exec, app.name, file) catch return null;
    if (words.len == 0) return null;
    if (!app.terminal) return words;
    var all: std.ArrayList([*:0]const u8) = .empty;
    if (chosen(a, env) catch null) |t| {
        all.appendSlice(a, t) catch return null;
        all.appendSlice(a, words) catch return null;
        return all.items;
    }
    const t = for (terminals) |t| {
        if (spawn.onPath(env, t[0]) != null) break t;
    } else return null;
    for (t) |w| if (w.len > 0) all.append(a, a.dupeSentinel(u8, w, 0) catch return null) catch return null;
    all.appendSlice(a, words) catch return null;
    return all.items;
}

/// The terminal chosen in Settings, up to where the words to run come: the first of the list that is there.
fn chosen(a: std.mem.Allocator, env: sys.Environ) !?[]const [*:0]const u8 {
    const below = "xdg-terminals.list";
    const list = if (env.folder("XDG_CONFIG_HOME")) |c| try std.fs.path.joinZ(a, &.{ c, below }) else try std.fs.path.joinZ(a, &.{ env.folder("HOME") orelse return null, ".config", below });
    const folders = try foldersOf(a, env);
    var lines = std.mem.tokenizeAny(u8, read(a, list, 1 << 16) orelse return null, "\r\n");
    while (lines.next()) |l| {
        const id = std.mem.trim(u8, l, " \t");
        if (!std.mem.endsWith(u8, id, ".desktop") or std.mem.findScalar(u8, id, '/') != null) continue;
        const text = for (folders) |f| {
            if (read(a, try std.fs.path.joinZ(a, &.{ f, id }), 1 << 20)) |t| break t;
        } else continue;
        if (yes(text, "Hidden")) continue;
        const words = try split(a, try plain(a, entry(text, "Exec") orelse continue), id);
        if (words.len == 0) continue;
        const first = std.mem.span(words[0]);
        if (if (first[0] == '/') !spawn.runnable(words[0]) else spawn.onPath(env, first) == null) continue;
        const run_word = entry(text, "X-TerminalArgExec") orelse entry(text, "TerminalArgExec") orelse "-e";
        if (run_word.len == 0) return words;
        return try std.mem.concat(a, [*:0]const u8, &.{ words, &.{try a.dupeSentinel(u8, run_word, 0)} });
    }
    return null;
}

/// Starts it. Null: it can't be.
pub fn start(gpa: std.mem.Allocator, env: sys.Environ, app: *const App) ?spawn.pid_t {
    return startWith(gpa, env, app, null);
}
/// Opens a file with it.
pub fn startFile(gpa: std.mem.Allocator, env: sys.Environ, app: *const App, path: []const u8) ?spawn.pid_t {
    var w: std.Io.Writer.Allocating = .init(gpa);
    defer w.deinit();
    w.writer.writeAll("file://") catch return null;
    for (path) |c| (if (std.ascii.isAlphanumeric(c) or std.mem.findScalar(u8, "/-_.!~*()", c) != null) w.writer.writeByte(c) else w.writer.print("%{X:0>2}", .{c})) catch return null;
    return startWith(gpa, env, app, .{ .path = path, .uri = w.written() });
}
fn startWith(gpa: std.mem.Allocator, env: sys.Environ, app: *const App, file: ?File) ?spawn.pid_t {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const argv = commandWith(arena.allocator(), env, app, file) orelse return null;
    return spawned(env, argv, app.in, "", if (app.flatpak) &(always ++ for_qt) else &always, if (app.logs) 2 else null);
}

/// Opens one more window of an app that is open already.
pub fn startAnother(gpa: std.mem.Allocator, env: sys.Environ, app: *const App) ?spawn.pid_t {
    var other = app.*;
    if (app.another.len > 0) other.exec = app.another;
    return start(gpa, env, &other);
}

/// Does what an app offers from outside.
pub fn startOffer(gpa: std.mem.Allocator, env: sys.Environ, app: *const App, offer: *const Offer) ?spawn.pid_t {
    var other = app.*;
    other.exec = offer.exec;
    return start(gpa, env, &other);
}

/// Starts what opens after they log in: what the person picked (`~/.config/autostart`), and what programs of the
/// system ask for (`/etc/xdg/autostart`). How many that were.
/// `told`: hears of each one (App.started), so that it gets a group of its own.
pub fn begin(gpa: std.mem.Allocator, env: sys.Environ, told: anytype) usize {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const list = atLogin(arena.allocator(), env) catch return 0;
    var n: usize = 0;
    for (list) |*app| if (start(gpa, env, app)) |pid| {
        told.started(pid, app.id);
        n += 1;
    };
    return n;
}

fn atLogin(a: std.mem.Allocator, env: sys.Environ) ![]App {
    var out: std.ArrayList(App) = .empty;
    const own = if (env.folder("XDG_CONFIG_HOME")) |c| try sys.Path.join(&.{ c, "autostart" }) else try sys.Path.join(&.{ env.folder("HOME") orelse return &.{}, ".config/autostart" });
    var all: std.ArrayList(App) = .empty;
    var hidden: std.ArrayList(App) = .empty;
    var seen: std.StringHashMapUnmanaged(void) = .empty;
    // Theirs first: a file of the same name there takes the place of the system's, also to turn it off.
    folder(a, own.slice(), "", &all, &hidden, &seen, 3) catch {};
    const set = env.get("XDG_CONFIG_DIRS") orelse "";
    var others = std.mem.tokenizeScalar(u8, if (set.len > 0) set else "/etc/xdg", ':');
    while (others.next()) |o| if (o[0] == '/') folder(a, (try sys.Path.join(&.{ o, "autostart" })).slice(), "", &all, &hidden, &seen, 3) catch {};
    // What isn't shown in the launcher may well be started here.
    try all.appendSlice(a, hidden.items);
    for (all.items) |app| {
        const text = read(a, (try sys.Path.from(app.file)).z(), 1 << 20) orelse continue;
        if (!ours(text) or !there(entry(text, "TryExec") orelse "")) continue;
        if (std.mem.eql(u8, entry(text, "X-GNOME-Autostart-enabled") orelse "", "false")) continue;
        try out.append(a, app);
    }
    std.mem.sort(App, out.items, {}, struct {
        fn before(_: void, x: App, y: App) bool {
            return std.mem.lessThan(u8, x.id, y.id);
        }
    }.before);
    return out.items;
}

/// Starts `argv` in the folder `in`, or at home.
pub fn run(env: sys.Environ, argv: []const [*:0]const u8, in: []const u8) ?spawn.pid_t {
    return runWith(env, argv, in, "");
}
/// What was meant for us, not for what we start.
const always = [_][]const u8{ "XDG_ACTIVATION_TOKEN", "DESKTOP_STARTUP_ID" };
/// The session tells Qt to look for KDE's files, which are ours (glow's qt.zig). A Flatpak has a Qt of its own and can't
/// see them: it asks the portal by itself, if nobody tells it otherwise.
const for_qt = [_][]const u8{ "QT_QPA_PLATFORMTHEME", "KDE_SESSION_VERSION" };
/// `token`: lets its window come to the front.
pub fn runWith(env: sys.Environ, argv: []const [*:0]const u8, in: []const u8, token: []const u8) ?spawn.pid_t {
    return spawned(env, argv, in, token, &always, null);
}
fn spawned(env: sys.Environ, argv: []const [*:0]const u8, in: []const u8, token: []const u8, without: []const []const u8, errors: ?sys.fd_t) ?spawn.pid_t {
    if (argv.len == 0 or argv.len > 63) return null;
    const first = std.mem.span(argv[0]);
    const path: sys.Path = if (std.mem.findScalar(u8, first, '/') != null) sys.Path.from(first) catch return null else spawn.onPath(env, first) orelse return null;
    // The child starts where we are: go there for a moment.
    const here = sys.open(".", .{ .ACCMODE = .RDONLY, .DIRECTORY = true, .CLOEXEC = true }, 0) catch return null;
    defer sys.close(here);
    const dir = sys.Path.from(if (in.len > 0 and in[0] == '/') in else env.folder("HOME") orelse "/") catch return null;
    _ = linux.chdir(dir.z());
    defer _ = linux.fchdir(here);
    return spawn.spawn(path.z(), argv, .{ .environ = env, .own_session = true, .stderr = errors, .remove = without, .set = if (token.len > 0) &.{.{ .name = "XDG_ACTIVATION_TOKEN", .value = token }} else &.{} }) catch null;
}

const testing = std.testing;

test {
    _ = who;
}

test "an app starts in its folder, away from us" {
    const dirs = zui.os.private_file.testing_dir;
    const dir = try dirs.make("ryo-start");
    defer dirs.removeTree(dir.slice()) catch {};
    const block = [_:null]?[*:0]const u8{ "PATH=/usr/bin:/bin", "HOME=/" };
    // A session of its own: it is its own leader.
    const pid = run(.{ .block = &block }, &.{ "sh", "-c", "[ $(ps -o sid= -p $$) = $$ ] && pwd > said" }, dir.slice()) orelse return error.NotStarted;
    try testing.expect((try spawn.wait(pid)).success());
    const file = try sys.Path.join(&.{ dir.slice(), "said" });
    const said = try zui.os.private_file.readAlloc(testing.allocator, file.z(), 1000, null);
    defer testing.allocator.free(said);
    try testing.expectEqualStrings(dir.slice(), std.mem.trimEnd(u8, said, "\n"));
    try testing.expect(run(.{ .block = &block }, &.{"no-such-program"}, "") == null);
}

test "what opens after logging in" {
    const dirs = zui.os.private_file.testing_dir;
    const dir = try dirs.make("ryo-login");
    defer dirs.removeTree(dir.slice()) catch {};
    var lines: [2][300]u8 = undefined;
    const block = [_:null]?[*:0]const u8{ "PATH=/usr/bin:/bin", "HOME=/", (try std.fmt.bufPrintSentinel(&lines[0], "XDG_CONFIG_HOME={s}", .{dir.slice()}, 0)).ptr, (try std.fmt.bufPrintSentinel(&lines[1], "XDG_CONFIG_DIRS=/none:{s}/system", .{dir.slice()}, 0)).ptr };
    const env: sys.Environ = .{ .block = &block };
    var heard: struct {
        all: [8]u8 = undefined,
        n: usize = 0,
        pub fn started(h: *@This(), pid: spawn.pid_t, id: []const u8) void {
            if (pid <= 0) return;
            h.all[h.n] = id[0];
            h.n += 1;
        }
    } = .{};
    // The system has two, before the person has such a folder.
    const system = try sys.Path.join(&.{ dir.slice(), "system/autostart" });
    try sys.makePath(system.slice(), 0o700);
    for ([_][]const u8{ "off.desktop", "z.desktop" }) |f|
        try zui.os.private_file.replace((try sys.Path.join(&.{ system.slice(), f })).slice(), "[Desktop Entry]\nName=x\nExec=true\n");
    try testing.expectEqual(2, begin(testing.allocator, env, &heard));
    const at = try sys.Path.join(&.{ dir.slice(), "autostart" });
    try sys.makePath(at.slice(), 0o700);
    for ([_][2][]const u8{
        .{ "b.desktop", "NoDisplay=true\n" },
        .{ "a.desktop", "OnlyShowIn=KDE;Ryokenstein;\n" },
        .{ "kde.desktop", "OnlyShowIn=KDE;\n" },
        .{ "off.desktop", "Hidden=true\n" },
        .{ "off2.desktop", "X-GNOME-Autostart-enabled=false\n" },
        .{ "gone.desktop", "TryExec=/no/such/program\n" },
        .{ "notes.txt", "" },
    }) |f| {
        var text: [300]u8 = undefined;
        try zui.os.private_file.replace((try sys.Path.join(&.{ at.slice(), f[0] })).slice(), try std.fmt.bufPrint(&text, "[Desktop Entry]\nName=x\nExec=true\n{s}", .{f[1]}));
    }
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const list = try atLogin(arena.allocator(), env);
    // Theirs, and what only the system has. "off" is turned off in theirs.
    try testing.expectEqual(3, list.len);
    for ([_][]const u8{ "a", "b", "z" }, list) |id, app| try testing.expectEqualStrings(id, app.id);
    try testing.expectEqual(3, begin(testing.allocator, env, &heard));
    // "off" and "z" the first time.
    try testing.expectEqualStrings("ozabz", heard.all[0..heard.n]);
}

test "the words that start an app" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const cases = [_][2][]const u8{
        .{ "firefox %u", "firefox" },
        .{ "\"/opt/My App/run\" --x=\"a \\\\\"q\\\\\"\" %F", "/opt/My App/run|--x=a \"q\"" },
        .{ "sh -c \"echo \\\\$HOME; exit\"", "sh|-c|echo $HOME; exit" },
        .{ "x %i %c 100%% \"\"", "x|App|100%|" },
        .{ "", "" },
        .{ "%", "" },
    };
    for (cases) |c| {
        const words = try split(a, try plain(a, c[0]), "App");
        var got: std.ArrayList(u8) = .empty;
        for (words, 0..) |w, i| {
            if (i > 0) try got.append(a, '|');
            try got.appendSlice(a, std.mem.span(w));
        }
        try testing.expectEqualStrings(c[1], got.items);
    }
    // With a file, where the app wants it and how.
    const file: File = .{ .path = "/a b", .uri = "file:///a%20b" };
    for ([_][2][]const u8{
        .{ "folio %F", "folio|/a b" },
        .{ "firefox --new %u x", "firefox|--new|file:///a%20b|x" },
        .{ "flatpak run --file-forwarding z @@u %U @@", "flatpak|run|--file-forwarding|z|@@u|file:///a%20b|@@" },
        .{ "gimp", "gimp|/a b" },
        .{ "", "" },
    }) |c| {
        var got: std.ArrayList(u8) = .empty;
        for (try splitWith(a, c[0], "App", file), 0..) |w, i| {
            if (i > 0) try got.append(a, '|');
            try got.appendSlice(a, std.mem.span(w));
        }
        try testing.expectEqualStrings(c[1], got.items);
    }
}

test "an app for the terminal opens in the chosen one" {
    const dirs = zui.os.private_file.testing_dir;
    const dir = try dirs.make("ryo-terminal");
    defer dirs.removeTree(dir.slice()) catch {};
    const apps = try sys.Path.join(&.{ dir.slice(), "applications" });
    try sys.makePath(apps.slice(), 0o700);
    const files = [_][2][]const u8{
        .{ "gone.desktop", "[Desktop Entry]\nExec=no-such-terminal\n" },
        .{ "good.desktop", "[Desktop Entry]\nExec=env --one=true\nX-TerminalArgExec=--\n" },
        .{ "bare.desktop", "[Desktop Entry]\nExec=/bin/sh %u\n" },
    };
    for (files) |f| try zui.os.private_file.replace((try sys.Path.join(&.{ apps.slice(), f[0] })).slice(), f[1]);
    var line: [2][300]u8 = undefined;
    const block = [_:null]?[*:0]const u8{
        "PATH=/usr/bin:/bin",
        (try std.fmt.bufPrintSentinel(&line[0], "XDG_CONFIG_HOME={s}", .{dir.slice()}, 0)).ptr,
        (try std.fmt.bufPrintSentinel(&line[1], "XDG_DATA_HOME={s}", .{dir.slice()}, 0)).ptr,
    };
    const env: sys.Environ = .{ .block = &block };
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const list = try sys.Path.join(&.{ dir.slice(), "xdg-terminals.list" });
    const cases = [_][2][]const u8{
        .{ "# bare.desktop\nnone.desktop\ngone.desktop\ngood.desktop\nbare.desktop\n", "env --one=true --" },
        .{ "bare.desktop\n", "/bin/sh -e" },
    };
    for (cases) |c| {
        try zui.os.private_file.replace(list.slice(), c[0]);
        const app: App = .{ .id = "x", .name = "X", .icon = "", .file = "", .exec = "top -d 1", .in = "", .class = "", .terminal = true, .flatpak = false };
        var got: std.ArrayList(u8) = .empty;
        for (command(a, env, &app).?) |w| try got.print(a, "{s} ", .{w});
        try testing.expectEqualStrings(try a.print("{s} top -d 1 ", .{c[1]}), got.items);
    }
    try zui.os.private_file.replace(list.slice(), "gone.desktop\n");
    try testing.expect(try chosen(a, env) == null);
}

test "apps are read from their files, and windows find their app" {
    const dirs = zui.os.private_file.testing_dir;
    const dir = try dirs.make("ryo-apps");
    defer dirs.removeTree(dir.slice()) catch {};
    const own = try sys.Path.join(&.{ dir.slice(), "own", "applications" });
    const all = try sys.Path.join(&.{ dir.slice(), "all", "applications" });
    const sub = try sys.Path.join(&.{ all.slice(), "kde" });
    for ([_][]const u8{ own.slice(), sub.slice() }) |d| try sys.makePath(d, 0o700);
    const files = [_][3][]const u8{
        .{ own.slice(), "b.desktop", "[Desktop Entry]\nName=beta\\sone\nExec=b %u\nIcon=b\nActions=hide;new-window;again;lost;x;\n[Desktop Action x]\nName[de]=Nein\nName=Settings\nExec=b --settings\n[Desktop Action new-window]\nName=New\nExec=b --new %u\n[Desktop Action hide]\nName=Private\\s window\nExec=b -p %U\n[Desktop Action again]\nName=Open it\nExec=b\n[Desktop Action other]\nName=Not named above\nExec=c\n" },
        .{ all.slice(), "b.desktop", "[Desktop Entry]\nName=Other\nExec=other\n" },
        .{ all.slice(), "org.kde.dolphin.desktop", "[Desktop Entry]\nName=Dolphin\nExec=dolphin\nStartupWMClass=Fish\nSingleMainWindow=true\n" },
        .{ all.slice(), "org.x.App.desktop", "[Desktop Entry]\nName=Alpha\nGenericName=Text Editor\nKeywords=write;note;\nExec=flatpak run org.x.App\nX-Flatpak=org.x.App\nTerminal=true\n" },
        .{ all.slice(), "helper.desktop", "[Desktop Entry]\nName=Helper\nExec=h\nNoDisplay=true\n" },
        .{ all.slice(), "kcm.desktop", "[Desktop Entry]\nName=Module\nExec=k\nOnlyShowIn=KDE;\n" },
        .{ all.slice(), "gone.desktop", "[Desktop Entry]\nName=Gone\nExec=g\nHidden=true\n" },
        .{ all.slice(), "site.desktop", "[Desktop Entry]\nType=Link\nName=Site\nURL=x\n" },
        .{ sub.slice(), "deep.desktop", "[Desktop Entry]\nName=Deep\nExec=d\n" },
    };
    for (files) |f| try zui.os.private_file.replace((try sys.Path.join(&.{ f[0], f[1] })).slice(), f[2]);
    var line: [2][300]u8 = undefined;
    const block = [_:null]?[*:0]const u8{
        (try std.fmt.bufPrintSentinel(&line[0], "XDG_DATA_HOME={s}/own", .{dir.slice()}, 0)).ptr,
        (try std.fmt.bufPrintSentinel(&line[1], "XDG_DATA_DIRS={s}/all:{0s}/none", .{dir.slice()}, 0)).ptr,
    };
    var s: Apps = try .init(testing.allocator, .{ .block = &block });
    defer s.deinit();
    // Flatpak's own folder is always looked at: only ours count here.
    var names: std.ArrayList(u8) = .empty;
    defer names.deinit(testing.allocator);
    for (s.all[0..s.shown]) |*a| if (std.mem.startsWith(u8, a.file, dir.slice())) try names.print(testing.allocator, "{s}={s} ", .{ a.id, a.name });
    try testing.expectEqualStrings("org.x.App=Alpha b=beta one kde-deep=Deep org.kde.dolphin=Dolphin ", names.items);
    try testing.expectEqualStrings("b", s.owner("B").?.id);
    // How another window is opened, and where there is only one.
    try testing.expectEqualStrings("b --new %u", s.owner("b").?.another);
    try testing.expect(!s.owner("b").?.single and s.owner("dolphin").?.single);
    try testing.expectEqualStrings("", s.owner("dolphin").?.another);
    // What it offers besides, in the order of its list. What only opens it is no offer, and neither is one without a part.
    const offers = s.owner("b").?.offers;
    try testing.expect(offers.len == 2 and s.owner("dolphin").?.offers.len == 0);
    try testing.expectEqualStrings("Private  window", offers[0].words);
    try testing.expectEqualStrings("b -p %U", offers[0].exec);
    try testing.expectEqualStrings("Settings", offers[1].words);
    try testing.expectEqual(.private, Offer.About.of("new-private-window"));
    try testing.expectEqual(.settings, Offer.About.of("Preferences"));
    try testing.expectEqual(.window, Offer.About.of("new-empty-window"));
    try testing.expectEqual(.other, Offer.About.of("mute"));
    try testing.expectEqualStrings("org.kde.dolphin", s.owner("dolphin").?.id);
    try testing.expectEqualStrings("org.kde.dolphin", s.owner("fish").?.id);
    try testing.expectEqualStrings("helper", s.owner("helper").?.id);
    try testing.expect(s.owner("gone") == null and s.owner("") == null);
    try testing.expect(s.find("org.x.App").?.flatpak and !s.find("b").?.flatpak);

    try testing.expectEqualStrings("App Text Editor write;note;", s.find("org.x.App").?.also);

    try testing.expect(!s.stirred());
    try sys.unlink((try sys.Path.join(&.{ own.slice(), "b.desktop" })).z());
    try testing.expect(s.stirred());
    s.load();
    try testing.expectEqualStrings("Other", s.find("b").?.name);
}

test "an app is found also when its folder comes later, as Flatpak's does" {
    const dirs = zui.os.private_file.testing_dir;
    const dir = try dirs.make("ryo-apps-later");
    defer dirs.removeTree(dir.slice()) catch {};
    const deep = try sys.Path.join(&.{ dir.slice(), "flatpak", "exports", "share", "applications" });
    var line: [2][300]u8 = undefined;
    const block = [_:null]?[*:0]const u8{
        (try std.fmt.bufPrintSentinel(&line[0], "XDG_DATA_HOME={s}/own", .{dir.slice()}, 0)).ptr,
        (try std.fmt.bufPrintSentinel(&line[1], "XDG_DATA_DIRS={s}/flatpak/exports/share", .{dir.slice()}, 0)).ptr,
    };
    var s: Apps = try .init(testing.allocator, .{ .block = &block });
    defer s.deinit();
    for (0..2) |_| {
        // Something else beside it is no news.
        try zui.os.private_file.replace((try sys.Path.join(&.{ dir.slice(), "other" })).slice(), "x");
        try testing.expect(!s.stirred());
        // Step by step, and then all at once.
        try sys.makePath((try sys.Path.join(&.{ dir.slice(), "flatpak" })).slice(), 0o700);
        try testing.expect(!s.stirred());
        try sys.makePath(deep.slice(), 0o700);
        try testing.expect(s.stirred());
        try zui.os.private_file.replace((try sys.Path.join(&.{ deep.slice(), "org.x.Late.desktop" })).slice(), "[Desktop Entry]\nName=Late\nExec=l\n");
        try testing.expect(s.stirred());
        s.load();
        try testing.expectEqualStrings("Late", s.find("org.x.Late").?.name);
        // It goes with its last app, and may come back.
        try dirs.removeTree((try sys.Path.join(&.{ dir.slice(), "flatpak" })).slice());
        try testing.expect(s.stirred());
        s.load();
        try testing.expect(s.find("org.x.Late") == null);
        _ = s.stirred();
    }
}

test "a command that asks for its name again and again is refused" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const long: [20_000]u8 = @splat('n');
    try testing.expectEqual(4, (try split(arena.allocator(), "a %c %c %c", &long)).len);
    try testing.expectError(error.TooLong, split(arena.allocator(), "a %c %c %c %c", &long));
    try testing.expectError(error.TooLong, split(arena.allocator(), "a %c%c%c%c", &long));
}

test "our own Settings is in the menu" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    var shown = false;
    const a = parse(arena.allocator(), "ryo-settings", "x", "[Desktop Entry]\nName=Settings\nExec=ryo-settings\nCategories=Settings;\nOnlyShowIn=Ryokenstein;\n", &shown).?;
    try testing.expectEqualStrings("Settings", a.name);
    try testing.expect(shown);
}

test {
    _ = kinds;
}
