//! The window of what was copied, with the real part at the other end of its line, in this program. What the part does
//! with the list has its tests there (../../../ryo-cage/parts/clipboard/tests.zig); here is what the shell makes of it.

const std = @import("std");
const zui = @import("zui");
const part = @import("clipboard");
const scenes = @import("scenes.zig");
const App = @import("app.zig").App;
const prefs = @import("prefs.zig");
const sys = zui.os.sys;
const linux = std.os.linux;
const Allocator = std.mem.Allocator;
const t = std.testing;

/// The part and the line to it, as the window program makes them. It has no folder: nothing is written.
pub const Stage = struct {
    gpa: Allocator,
    part: part.Part,
    line: part.Client,
    /// It was ended, or hasn't begun yet.
    runs: bool = false,

    /// In place: the app points into it.
    pub fn init(s: *Stage, gpa: Allocator, app: *App) !void {
        s.* = .{ .gpa = gpa, .part = undefined, .line = try .init(gpa, .empty, null) };
        errdefer s.line.deinit();
        app.clip.line = &s.line;
        errdefer app.clip.line = null;
        try s.begin();
        try s.still(app);
    }
    pub fn deinit(s: *Stage) void {
        s.end();
        s.line.deinit();
    }
    pub fn begin(s: *Stage) !void {
        try s.part.init(s.gpa, .empty, null);
        s.runs = true;
        const ends = try sys.socketPair();
        _ = s.part.server.bring(ends[0]) orelse return error.NoRoom;
        s.line.bring(ends[1]);
    }
    pub fn end(s: *Stage) void {
        if (s.runs) s.part.deinit();
        s.runs = false;
    }
    /// Apps copied this, and the newest is the first.
    pub fn list(s: *Stage) *part.List {
        return &s.part.list;
    }

    /// Both do what there is to do, until neither has anything more to say.
    pub fn still(s: *Stage, app: *App) !void {
        const late = sys.monoNs() + 10 * std.time.ns_per_s;
        while (true) {
            if (sys.monoNs() > late) return error.NeverStill;
            app.clip.agree(app);
            const work = if (s.runs) s.part.list.work.? else null;
            if (s.runs) _ = s.part.turn(sys.monoNs(), app.wall);
            app.clip.take(app);
            const idle = if (work) |w| w.still() else true;
            const in = linux.POLL.IN;
            var fds = [_]linux.pollfd{ .{ .fd = s.line.fd, .events = in, .revents = 0 }, .{ .fd = if (s.runs) s.part.server.fd else -1, .events = in, .revents = 0 }, .{ .fd = if (work) |w| w.done.fd else -1, .events = in, .revents = 0 } };
            // Only its thread is worth waiting for.
            try sys.poll(&fds, if (idle) 0 else std.time.ns_per_s);
            if (fds[2].revents != 0) _ = work.?.done.take();
            if (idle and fds[0].revents == 0 and fds[1].revents == 0 and fds[2].revents == 0) return;
        }
    }
};

/// The shell with the part, and a few things that were copied: the newest is "c".
const Tried = struct {
    fonts: zui.text.Fonts,
    app: App,
    p: scenes.Play,

    fn init(q: *Tried, choices: prefs.Prefs) !void {
        q.fonts = @import("fonts.zig").forTests();
        try scenes.begin(&q.p, &q.app, t.allocator, .{ .name = "", .choices = choices }, &q.fonts, null);
        errdefer scenes.finish(&q.p);
        const s = try q.p.copies();
        for ([_][]const u8{ "a", "b", "c" }) |w| try part.pretend.copy(s.list(), w);
        try q.p.frame();
    }
    fn deinit(q: *Tried) void {
        scenes.finish(&q.p);
    }
    fn expect(q: *Tried, want: []const []const u8) !void {
        errdefer for (q.app.clip.items.items) |i| std.debug.print("  {s}\n", .{i.words});
        try t.expectEqual(want.len, q.app.clip.items.items.len);
        for (want, q.app.clip.items.items) |w, i| try t.expectEqualStrings(w, i.words);
    }
    /// Which it was, and how it got into the app in use.
    fn expectPasted(q: *Tried, want: []const u8, how: @TypeOf(q.app.clip.pasted)) !void {
        try t.expectEqualStrings(want, q.p.clips.?.list().items.items[0].words);
        try t.expectEqual(how, q.app.clip.pasted);
        q.app.clip.pasted = .no;
    }
};

test "nothing of what was copied is in the shell while the window is closed" {
    var q: Tried = undefined;
    try q.init(.{});
    defer q.deinit();
    const c = &q.app.clip;
    try q.expect(&.{});
    q.app.toggle(.clipboard, q.app.bar.clip);
    try q.p.frame();
    try q.expect(&.{ "c", "b", "a" });
    // Something is copied meanwhile.
    try part.pretend.copy(q.p.clips.?.list(), "d");
    try q.p.frame();
    try q.expect(&.{ "d", "c", "b", "a" });
    q.app.close();
    try part.pretend.copy(q.p.clips.?.list(), "e");
    try q.p.frame();
    try q.expect(&.{});
    try t.expect(c.coming.items.len == 0 and c.look == null);
}

test "Enter before the answer is there takes the first of the answer, not of what is still seen" {
    var q: Tried = undefined;
    try q.init(.{});
    defer q.deinit();
    const c = &q.app.clip;
    q.app.toggle(.clipboard, q.app.bar.clip);
    try q.p.frame();
    // Typed and pressed at once: the part had no turn in between.
    c.field.set(t.allocator, "a", 1);
    c.search(&q.app);
    try t.expect(c.key(&q.app, .enter) and q.app.open == .clipboard);
    try q.p.frame();
    try t.expectEqual(.none, q.app.open);
    try q.expectPasted("a", .usual);
    // And Delete before it takes nothing away: nobody can know what is meant.
    q.app.toggle(.clipboard, q.app.bar.clip);
    try t.expect(!c.key(&q.app, .delete));
    try q.p.frame();
    try q.expect(&.{ "a", "c", "b" });
}

test "the part ends: what is seen stays, and a new one is asked the same again" {
    var q: Tried = undefined;
    try q.init(.{ .clip = .{ .most = 50 } });
    defer q.deinit();
    const c = &q.app.clip;
    const s = q.p.clips.?;
    q.app.toggle(.clipboard, q.app.bar.clip);
    try q.p.frame();
    try t.expectEqual(50, s.list().choices.most);
    s.end();
    try q.p.frame();
    try t.expect(!c.works() and c.told == null);
    try q.expect(&.{ "c", "b", "a" });
    // Nobody is there to take it out, so it stays.
    c.remove(&q.app, c.items.items[0]);
    try q.expect(&.{ "c", "b", "a" });
    try s.begin();
    // It keeps nothing before it knows that this is wanted.
    try s.still(&q.app);
    try part.pretend.copy(s.list(), "new");
    try q.p.frame();
    try t.expect(c.works() and s.list().choices.most == 50);
    try q.expect(&.{"new"});
}

test "what was chosen gets into the app in use the way that app takes it" {
    var q: Tried = undefined;
    try q.init(.{});
    defer q.deinit();
    const app = &q.app;
    const c = &app.clip;
    for (app.desk.windows.items) |*w| w.state.active = false;
    for ([_]struct { []const u8, @TypeOf(c.pasted) }{
        .{ "", .only_copied },   .{ "ghost-kitty", .terminal },       .{ "com.mitchellh.ghostty", .terminal }, .{ "org.kde.konsole", .terminal },
        .{ "kitty", .terminal }, .{ "org.gnome.Console", .terminal }, .{ "emacs", .only_copied },              .{ "org.gnu.emacs", .only_copied },
        .{ "folio", .usual },    .{ "stone", .usual },
    }) |w| {
        if (w[0].len > 0) try app.desk.take(1, 0, .{ .active = true }, w[0], "x");
        app.toggle(.clipboard, app.bar.clip);
        try q.p.frame();
        // The last one: it is the first afterwards.
        const last = c.items.items[2];
        var b: [8]u8 = undefined;
        const words = try std.fmt.bufPrint(&b, "{s}", .{last.words});
        c.choose(app, last);
        // Not before the part has put it there.
        try t.expectEqual(.no, c.pasted);
        try q.p.frame();
        try q.expectPasted(words, w[1]);
        if (w[1] == .usual) try t.expectEqual(.paste, app.desk.asked.what);
        if (w[1] == .terminal) try t.expectEqual(.paste_terminal, app.desk.asked.what);
    }
}

test "a picture is asked for once, comes in pieces, and is there at the size that is drawn" {
    var q: Tried = undefined;
    try q.init(.{});
    defer q.deinit();
    const c = &q.app.clip;
    const s = q.p.clips.?;
    const rgba = try t.allocator.alloc(u8, 900 * 500 * 4);
    defer t.allocator.free(rgba);
    @memset(rgba, 200);
    const png = try zui.draw.png.encode(t.allocator, 900, 500, rgba);
    defer t.allocator.free(png);
    try part.pretend.picture(s.list(), png);
    q.app.toggle(.clipboard, q.app.bar.clip);
    try q.p.frame();
    const i = c.items.items[0];
    try t.expect(i.what == .picture and i.px[0] == 900 and i.shows);
    try t.expectEqual(.there, i.preview.state);
    try t.expectEqual(@as(usize, i.preview.w) * i.preview.h, i.preview.pixels.len);
    // The list is told anew: the same picture stays, and isn't made twice.
    const id = i.preview.id;
    try part.pretend.copy(s.list(), "on top");
    try q.p.frame();
    try t.expectEqual(id, c.items.items[1].preview.id);
    // Another size is another picture.
    try t.expectEqual(null, c.previewOf(c.items.items[1], 300, 100));
    try s.still(&q.app);
    try t.expectEqual(30000, c.previewOf(c.items.items[1], 300, 100).?.pixels.len);
}

test "a part that talks nonsense does no harm" {
    var q: Tried = undefined;
    try q.init(.{});
    defer q.deinit();
    const c = &q.app.clip;
    const s = q.p.clips.?;
    q.app.toggle(.clipboard, q.app.bar.clip);
    try q.p.frame();
    s.end();
    const ends = try sys.socketPair();
    defer sys.close(ends[0]);
    s.line.bring(ends[1]);
    try s.still(&q.app);
    const said =
        \\preview number=1 w=4 h=4 y=0 dots="AAAA"
        \\blank number=7
        \\thing number=1 at=-5 what=text words="it's"
        \\thing number=2 at=1 what=picture w=4000000000 h=1 preview=yes
        \\thing what=nothing
        \\done question=99
        \\thing number=3 at=1 what=picture w=8 h=8 preview=yes
        \\done question=
        \\there
        \\
    ;
    try sys.writeAll(ends[0], said);
    try s.still(&q.app);
    // An answer to what nobody asked is none.
    try q.expect(&.{ "c", "b", "a" });
    var b: [64]u8 = undefined;
    try sys.writeAll(ends[0], try std.fmt.bufPrint(&b, "done question={d}\n", .{c.question}));
    try q.p.frame();
    // Wrong rows of a picture that was asked for: it isn't shown, and nothing waits for it.
    for (c.items.items) |i| if (i.what == .picture and i.preview.state == .coming) {
        for ([_][]const u8{ "y=5 dots=AAAA", "y=0 dots=!!", "y=0 dots=AAAA" }) |w| try sys.writeAll(ends[0], try std.fmt.bufPrint(&b, "preview number={d} w={d} h={d} {s}\n", .{ i.number, i.preview.w, i.preview.h, w }));
        try s.still(&q.app);
        try t.expectEqual(.broken, i.preview.state);
    };
    // More than there can ever be.
    for (0..part.most_things + 50) |i| {
        try sys.writeAll(ends[0], try std.fmt.bufPrint(&b, "thing number={d} at=1 what=text words=x\n", .{i + 10}));
        // The line holds only so many that nobody has read.
        if (i % 50 == 0) try s.still(&q.app);
    }
    try sys.writeAll(ends[0], try std.fmt.bufPrint(&b, "done question={d}\n", .{c.question}));
    try s.still(&q.app);
    try t.expect(c.items.items.len <= part.most_things);
    var random: std.Random.DefaultPrng = .init(t.random_seed);
    var noise: [8 << 10]u8 = undefined;
    random.random().bytes(&noise);
    try sys.writeAll(ends[0], &noise);
    try s.still(&q.app);
    try q.p.frame();
}
