//! The wallpaper changes by itself: every hour, every day or at every login, out of a folder the person chose. When it is time,
//! ryo-turn (ryo-cage/parts/turn) makes a copy of the next picture, and that becomes the wallpaper, as if it had been chosen in Settings.
//! The window program fades it in.
//!
//! Nothing is written down about it but the wallpaper itself: its copy says when it came, and which picture is next.

const std = @import("std");
const zui = @import("zui");
const turn = @import("turn");
const clock = @import("clock.zig");
const job = @import("job.zig");
const pictures = @import("settings/pictures.zig");
const App = @import("app.zig").App;
const Name = @import("app.zig").Name;
const sys = zui.os.sys;
const own = pictures.own;

/// After one that failed: the folder may be on a drive that isn't there now.
const wait = std.time.s_per_hour;

pub const Turns = struct {
    job: job.Job = .{},
    /// The person logged in just now, and there was none since.
    began: bool = false,
    /// The folder of the last look: another one counts at once. Null: there was none yet.
    folder: ?u64 = null,
    /// Not before then, in seconds since 1970.
    not_before: i64 = 0,
    /// What the wallpaper was when it began, and out of which folder the next one comes. Whoever chooses meanwhile has the last word.
    was: Name = .{},
    from: u64 = 0,

    pub fn deinit(s: *Turns, gpa: std.mem.Allocator) void {
        s.job.deinit(gpa);
    }

    /// Called with everything that happens, and at least once a minute.
    /// True: there is another wallpaper now.
    pub fn step(s: *Turns, app: *App) bool {
        if (s.job.step(app.gpa)) |good| if (s.done(app, good)) return true;
        if (app.live and s.asks(app)) s.begin(app);
        return false;
    }
    fn begin(s: *Turns, app: *App) void {
        const c = app.choices();
        s.was = .of(c.wallName());
        s.from = hash(c.wall.turn.folder);
        // Until it is there, and if it doesn't come.
        s.not_before = app.wall + wait;
        const program = job.ours(app.env, "ryo-turn") orelse return;
        const to = pictures.folder(app.env) orelse return;
        var arena: std.heap.ArenaAllocator = .init(app.gpa);
        defer arena.deinit();
        const a = arena.allocator();
        var argv: std.ArrayList([*:0]const u8) = .empty;
        argv.appendSlice(a, &.{ program.z(), a.dupeSentinel(u8, c.wall.turn.folder, 0) catch return, to.z() }) catch return;
        // What is seen now, or can be, stays: on the desktop until the new one has faded in, and on the lock screen.
        for ([_][]const u8{ c.wall.name, c.lock.wall }) |n| if (std.mem.cutPrefix(u8, n, own)) |file| argv.append(a, a.dupeSentinel(u8, file, 0) catch return) catch return;
        _ = s.job.start(app.env, argv.items, "");
    }

    /// Whether it is time for another one.
    fn asks(s: *Turns, app: *const App) bool {
        const c = app.choices();
        const q = &c.wall.turn;
        if (!q.on or q.folder.len == 0 or s.job.runs()) return false;
        const folder = hash(q.folder);
        if (s.folder == null) s.folder = folder;
        const other = folder != s.folder.?;
        // Nobody sees it: a game or a film fills the screen, or it is locked. It comes when they are back.
        if (app.away or app.desk.covered()) return false;
        if (!other and app.wall < s.not_before) return false;
        s.folder = folder;
        return other or turn.due(q.every, came(app, c.wall.name), app.wall, clock.offset(app.wall), s.began);
    }
    /// When this wallpaper came by itself. 0: it didn't.
    fn came(app: *const App, name: []const u8) i64 {
        const file = std.mem.cutPrefix(u8, name, own) orelse return 0;
        if (turn.copied(file) == null) return 0;
        const at = sys.Path.join(&.{ (pictures.folder(app.env) orelse return 0).slice(), file }) catch return 0;
        return @intCast(@divFloor(turn.madeAt(at) orelse return 0, std.time.ns_per_s));
    }
    fn hash(folder: []const u8) u64 {
        return std.hash.Wyhash.hash(0, folder);
    }

    fn done(s: *Turns, app: *App, good: bool) bool {
        const file = std.mem.trimEnd(u8, s.job.said.items, "\n");
        if (!good or turn.copied(file) == null or std.mem.findScalar(u8, file, '/') != null) return false;
        s.not_before = 0;
        s.began = false;
        var p = app.choices().*;
        // Somebody chose something else while it was made.
        if (!p.wall.turn.on or hash(p.wall.turn.folder) != s.from or !std.mem.eql(u8, p.wallName(), s.was.slice())) return false;
        var b: [300]u8 = undefined;
        // Not with `setWall`, which ends this.
        p.wall.name = std.fmt.bufPrint(&b, own ++ "{s}", .{file}) catch return false;
        app.store.set(p);
        app.stir();
        return true;
    }
};

const t = std.testing;

test "the wallpaper changes when it is time, when somebody is there to see it, and not over what was chosen meanwhile" {
    const private_file = zui.os.private_file;
    const dirs = private_file.testing_dir;
    const dir = try dirs.make("ryo-turns");
    defer dirs.removeTree(dir.slice()) catch {};
    var line: [300]u8 = undefined;
    const block = [_:null]?[*:0]const u8{(try std.fmt.bufPrintSentinel(&line, "XDG_DATA_HOME={s}", .{dir.slice()}, 0)).ptr};
    var app: App = try .init(t.allocator, .{ .block = &block });
    defer app.deinit();
    const s = &app.turns;
    const now: i64 = @intCast(sys.wallNs() / std.time.ns_per_s);
    app.wall = now;
    try t.expect(!s.asks(&app));
    var p = app.choices().*;
    p.wall.turn = .{ .on = true };
    app.store.set(p);
    try t.expect(!s.asks(&app));
    p.wall.turn = .{ .on = true, .folder = "/photos", .every = .hour };
    app.store.set(p);
    app.away = true;
    try t.expect(!s.asks(&app));
    app.away = false;
    // There is none out of a folder yet.
    try t.expect(s.asks(&app));

    // What the program says is the wallpaper, if it is one of those.
    const say = struct {
        fn say(turns: *Turns, a: *App, words: []const u8) !void {
            turns.was = .of(a.choices().wallName());
            turns.from = Turns.hash(a.choices().wall.turn.folder);
            turns.job.said.clearRetainingCapacity();
            try turns.job.said.appendSlice(t.allocator, words);
        }
    }.say;
    const name = "turn-00000000000000ab-Sea.png";
    for ([_][]const u8{ "", "words\n", "turn-00000000000000ab-../../x.png\n" }) |bad| {
        try say(s, &app, bad);
        try t.expect(!s.done(&app, true));
        try t.expectEqualStrings("", app.choices().wall.name);
    }
    try say(s, &app, name ++ "\n");
    try t.expect(!s.done(&app, false));
    try t.expectEqualStrings("", app.choices().wall.name);
    try t.expect(s.done(&app, true));
    try t.expectEqualStrings(own ++ name, app.choices().wall.name);
    try t.expect(app.choices().wall.turn.on);

    // It has just come: not again before the hour is over. Another folder counts at once, and only once.
    const walls = pictures.folder(app.env).?;
    try sys.makePath(walls.slice(), 0o700);
    try private_file.replace((try sys.Path.join(&.{ walls.slice(), name })).slice(), "dots");
    try t.expect(!s.asks(&app));
    app.wall = now + 3601;
    try t.expect(s.asks(&app));
    // One that failed isn't tried with every step.
    s.not_before = app.wall + wait;
    try t.expect(!s.asks(&app));
    p = app.choices().*;
    p.wall.turn.folder = "/other";
    app.store.set(p);
    try t.expect(s.asks(&app));
    try t.expect(!s.asks(&app));
    s.not_before = 0;
    app.wall = now;
    p = app.choices().*;
    p.wall.turn.every = .login;
    app.store.set(p);
    try t.expect(!s.asks(&app));
    s.began = true;
    try t.expect(s.asks(&app));

    // Chosen by hand while the next one was made: it stays, and nothing changes by itself any more.
    try say(s, &app, "turn-00000000000000ac-Hill.png\n");
    p = app.choices().*;
    p.setWall("#336698");
    app.store.set(p);
    try t.expect(!s.done(&app, true));
    try t.expectEqualStrings("#336698", app.choices().wall.name);
    try t.expect(!app.choices().wall.turn.on and !s.asks(&app));
}
