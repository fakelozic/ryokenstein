//! The messages that wait, for the lock screen. The panel has them, and tells over a line of its own only what may be read
//! there: with previews off that is which app and how many, and the words never leave the panel.
//!
//! Whoever listens stands before a locked screen. Nobody has an app before them then, so all that comes meanwhile waits.

const std = @import("std");
const zui = @import("zui");
const line = @import("line");
const markup = @import("markup");
const signs = @import("signs.zig");
const Note = @import("notify.zig").Note;
const app_mod = @import("app.zig");
const App = app_mod.App;
const sys = zui.os.sys;

/// Its name among the lines in `$XDG_RUNTIME_DIR/ryo/`.
pub const name = "waiting";
/// So many apps are told, and so many messages with their words.
pub const most_apps = 6;
pub const most_words = 3;

/// The apps, and the messages if their words may be read, the newest first; then `done`. All of it again whenever
/// something is different.
pub const Said = union(enum) {
    app: Few,
    one: One,
    /// So many messages wait, also those that weren't told.
    done: struct { all: u32 = 0 },
};
pub const Icon = line.Short(1024);
/// How many of one app.
pub const Few = struct {
    name: line.Short(80) = .{},
    /// Its picture, by its .desktop file. What only the sender told us isn't looked at before somebody is in.
    icon: Icon = .{},
    /// One of our own.
    sign: ?signs.Name = null,
    count: u32 = 0,
};
pub const One = struct {
    name: line.Short(80) = .{},
    icon: Icon = .{},
    sign: ?signs.Name = null,
    title: line.Short(240) = .{},
    words: line.Short(400) = .{},
    /// Seconds since 1970.
    at: i64 = 0,
};

const Asked = union(enum) { none };
pub const Client = line.Client(Said);

/// The panel's side.
pub const Teller = struct {
    const Server = line.Server(Asked, struct {});

    /// Null: another panel has the line, and tells.
    server: ?Server = null,
    /// What was told last, and which picture of ours it belongs to.
    told: u64 = 0,
    version: ?u64 = null,

    pub fn init(gpa: std.mem.Allocator, env: sys.Environ) Teller {
        return .{ .server = Server.init(gpa, env, name) catch null };
    }
    pub fn deinit(q: *Teller) void {
        if (q.server) |*s| s.deinit();
    }
    /// For the loop: readable when `step` has something to do. -1: never.
    pub fn fd(q: *const Teller) sys.fd_t {
        return if (q.server) |*s| s.fd else -1;
    }

    pub fn step(q: *Teller, app: *App) void {
        const s = if (q.server) |*s| s else return;
        while (s.next()) |_| {}
        const away = s.guests.items.len > 0;
        if (away != app.away) {
            app.away = away;
            q.version = null;
            // What came to the app that is in front again now is seen there.
            if (!away) {
                app.notes.looked(app);
                app.stir();
            }
        }
        if (!away) return;
        if (q.version != app.version) {
            q.version = app.version;
            var h: std.hash.Wyhash = .init(0);
            say(app, Sum{ .h = &h });
            const sum = h.final();
            if (sum != q.told) s.owe();
            q.told = sum;
        }
        while (s.owed()) |g| say(app, g);
        s.flush();
    }
    const Sum = struct {
        h: *std.hash.Wyhash,
        fn say(q: Sum, what: Said) void {
            var b: [4096]u8 = undefined;
            var w: std.Io.Writer = .fixed(&b);
            line.write(&w, what) catch {};
            q.h.update(w.buffered());
        }
    };
};

/// Whether it is there for somebody who comes back: not what was only for a moment, or is seen elsewhere.
fn waits(app: *const App, n: *const Note) bool {
    return n.unread and !n.transient and !n.answers and !n.progress and !n.listed and n.on_lock != .nothing and !app_mod.holds(app.choices().notify.muted, n.app);
}

pub fn say(app: *const App, to: anytype) void {
    const c = &app.choices().lock;
    var all: u32 = 0;
    if (c.messages) {
        const notes = app.notes.all.items;
        var apps: usize = 0;
        for (notes, 0..) |n, i| if (waits(app, n)) {
            all += 1;
            const before = for (notes[0..i]) |q| {
                if (waits(app, q) and std.mem.eql(u8, q.app, n.app)) break true;
            } else false;
            if (before or apps == most_apps) continue;
            apps += 1;
            var f: Few = .{ .name = .of(n.name), .icon = .of(if (n.foreign) "" else n.icon), .sign = n.sign };
            for (notes[i..]) |q| f.count += @intFromBool(waits(app, q) and std.mem.eql(u8, q.app, n.app));
            to.say(Said{ .app = f });
        };
        var words: usize = 0;
        if (c.previews) for (notes) |n| if (waits(app, n) and n.on_lock == .all and words < most_words) {
            words += 1;
            to.say(Said{ .one = .{
                .name = .of(n.name),
                .icon = .of(if (n.foreign) "" else n.icon),
                .sign = n.sign,
                .title = .of(oneLine(n.title.text)),
                .words = .of(oneLine(n.body.text)),
                .at = n.at,
            } });
        };
    }
    to.say(Said{ .done = .{ .all = all } });
}
fn oneLine(words: []const u8) []const u8 {
    const all = std.mem.trim(u8, words, " \t\r\n");
    return std.mem.trimEnd(u8, all[0 .. std.mem.findAny(u8, all, "\r\n") orelse all.len], " \t");
}

/// The lock screen's side: what waits, as it was told last.
pub const Heard = struct {
    now: List = .{},
    coming: List = .{},

    pub const List = struct {
        apps: [most_apps]Few = undefined,
        few: usize = 0,
        words: [most_words]One = undefined,
        ones: usize = 0,
        all: u32 = 0,
    };

    /// True: something is different.
    pub fn take(q: *Heard, l: *Client, now: u64) bool {
        var news = false;
        while (l.next(now)) |event| switch (event) {
            .began => {},
            // The panel ended by accident, and is there again in a moment, with the same messages.
            .ended => q.coming = .{},
            .said => |said| switch (said) {
                .app => |a| if (q.coming.few < most_apps) {
                    q.coming.apps[q.coming.few] = a;
                    q.coming.few += 1;
                },
                .one => |o| if (q.coming.ones < most_words) {
                    q.coming.words[q.coming.ones] = o;
                    q.coming.ones += 1;
                },
                .done => |d| {
                    q.coming.all = d.all;
                    q.now = q.coming;
                    q.coming = .{};
                    news = true;
                },
            },
        };
        return news;
    }
};
