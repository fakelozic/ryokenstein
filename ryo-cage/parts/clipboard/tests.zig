//! The list as a whole, without a window program: what apps do is said by hand. And the part with a shell at its line.

const std = @import("std");
const zui = @import("zui");
const line = @import("line");
const words_mod = @import("words.zig");
const file = @import("file.zig");
const list_mod = @import("list.zig");
const work_mod = @import("work.zig");
const pretend = @import("pretend.zig");
const host = @import("host.zig");
const List = list_mod.List;
const Item = list_mod.Item;
const Choices = words_mod.Choices;
const thing = pretend.thing;
const copy = pretend.copy;
const sys = zui.os.sys;
const private_file = zui.os.private_file;
const dbus = zui.dbus;
const FakeBus = dbus.testing.FakeBus;
const linux = std.os.linux;
const search = @import("search.zig");
const eql = std.mem.eql;
const t = std.testing;

/// As it is when nobody has changed anything.
const usual: Choices = .{ .on = true, .stay = true, .most = 100, .pictures = true };

/// A list with its folder.
const Box = struct {
    list: List,
    home: sys.Path,
    choices: Choices = usual,

    fn init(d: *Box, name: []const u8) !void {
        d.* = .{ .home = try private_file.testing_dir.make(name), .list = .{ .gpa = t.allocator, .wall = 1_000_000_000 } };
    }
    fn deinit(d: *Box) void {
        d.list.deinit();
        private_file.testing_dir.removeTree(d.home.slice()) catch {};
    }
    fn begin(d: *Box) !void {
        try d.list.start(d.home, .{});
        d.list.want(d.choices);
        // The first news is what was kept.
        if (d.choices.stay) try d.news();
    }
    /// It begins without a thread: nothing is read or written.
    fn alone(d: *Box) void {
        d.list.want(d.choices);
    }
    /// It ends and begins again.
    fn again(d: *Box) !void {
        d.list.deinit();
        d.list = .{ .gpa = t.allocator, .wall = 1_000_000_000 };
        try d.begin();
    }
    fn news(d: *Box) !void {
        const w = d.list.work.?;
        const end = sys.monoNs() + 5 * std.time.ns_per_s;
        while (sys.monoNs() < end) {
            var fds = [1]std.os.linux.pollfd{.{ .fd = w.done.fd, .events = std.os.linux.POLL.IN, .revents = 0 }};
            try sys.poll(&fds, end -| sys.monoNs());
            _ = w.done.take();
            var any = false;
            while (w.next()) |n| {
                any = true;
                d.list.take(n);
            }
            if (any) return;
        }
        return error.NothingCame;
    }
    fn expect(d: *Box, want: []const []const u8) !void {
        errdefer for (d.list.items.items) |i| std.debug.print("  {s}\n", .{i.words});
        try t.expectEqual(want.len, d.list.items.items.len);
        for (want, d.list.items.items) |w, i| try t.expectEqualStrings(w, i.words);
    }
};

test "what goes is gone from the disk too, at once" {
    var d: Box = undefined;
    try d.init("clip-gone");
    defer d.deinit();
    const c = &d.list;
    for ([_]enum { taken, cleared, not_kept, pushed_out }{ .taken, .cleared, .not_kept, .pushed_out }) |how| {
        try d.begin();
        for ([_][]const u8{ "a", "b" }) |w| try copy(c, w);
        c.save();
        while (c.items.items[0].disk != .yes or c.items.items[1].disk != .yes) try d.news();
        const old = [_]u64{ c.items.items[0].number, c.items.items[1].number };
        for (old) |n| sys.close(try file.openThing(&d.home, n));
        // An app has something else there by now.
        c.heard(.there);
        c.made(c.turn, try thing(t.allocator, .text, "c", null));
        c.remove(c.items.items[0]);
        switch (how) {
            .taken => for (0..2) |_| c.remove(c.items.items[0]),
            .cleared => {
                d.choices.cleared += 1;
                c.want(d.choices);
            },
            .not_kept => {
                d.choices.stay = false;
                c.want(d.choices);
                try d.expect(&.{ "b", "a" });
            },
            .pushed_out => {
                d.choices.most = 1;
                d.list.want(d.choices);
                try copy(c, "d");
            },
        }
        // Its thread does what it was told, and ends.
        c.deinit();
        for (old) |n| try t.expectError(error.NotFound, file.openThing(&d.home, n));
        d.choices = usual;
        d.choices.cleared += 1;
        c.* = .{ .gpa = t.allocator };
    }
}

test "the longest list is kept over a restart" {
    var d: Box = undefined;
    try d.init("clip-long");
    defer d.deinit();
    d.choices.most = 500;
    try d.begin();
    for (0..520) |i| {
        var b: [8]u8 = undefined;
        try copy(&d.list, try std.fmt.bufPrint(&b, "{d}", .{i}));
    }
    try d.again();
    try t.expectEqual(500, d.list.items.items.len);
    for (d.list.items.items, 0..) |i, k| {
        var b: [8]u8 = undefined;
        try t.expectEqualStrings(try std.fmt.bufPrint(&b, "{d}", .{519 - k}), i.words);
    }
}

test "one that comes when there are enough newer ones isn't kept" {
    var d: Box = undefined;
    try d.init("clip-late");
    defer d.deinit();
    const c = &d.list;
    d.choices.most = 3;
    try d.begin();
    d.list.heard(.there);
    const late = d.list.turn;
    for ([_][]const u8{ "a", "b", "c" }) |w| try copy(c, w);
    d.list.made(late, try thing(t.allocator, .text, "late", null));
    try d.expect(&.{ "c", "b", "a" });
    try t.expectEqualStrings("c", d.list.current.?.words);
}

test "the newest is first, the same thing is there once, and no more than was chosen" {
    var d: Box = undefined;
    try d.init("clip-list");
    defer d.deinit();
    const c = &d.list;
    d.alone();
    d.choices.most = 50;
    d.list.want(d.choices);
    for ([_][]const u8{ "a", "b", "c", "a", "  a", " \n" }) |w| try copy(c, w);
    // "  a" is another thing, though it looks the same. What can't be seen isn't in the list, but can be pasted.
    try d.expect(&.{ "a", "a", "c", "b" });
    try t.expect(c.current != null and !c.current.?.listed);
    c.wall += 100;
    try copy(c, "b");
    try d.expect(&.{ "b", "a", "a", "c" });
    try t.expectEqual(c.wall, c.items.items[0].at);
    // One that was slow finds its place, and isn't what is on the clipboard.
    c.heard(.there);
    const slow = c.turn;
    try copy(c, "quick");
    c.made(slow, try thing(t.allocator, .text, "slow", null));
    try d.expect(&.{ "quick", "slow", "b", "a", "a", "c" });
    try t.expectEqualStrings("quick", c.current.?.words);
    for (0..60) |i| {
        var b: [8]u8 = undefined;
        try copy(c, try std.fmt.bufPrint(&b, "n{d}", .{i}));
    }
    try t.expectEqual(50, c.items.items.len);
    try t.expectEqualStrings("n10", c.items.items[49].words);
    // Now with another form: it moves up and has it.
    c.heard(.there);
    c.made(c.turn, try thing(t.allocator, .text, "n30", .{ .kind = .html, .bytes = "<b>n30</b>" }));
    try t.expectEqual(50, c.items.items.len);
    try t.expect(c.items.items[0].facts.form(.html) != null and std.mem.eql(u8, c.items.items[0].words, "n30"));
}

test "large things push out the oldest, but never the one just copied" {
    var d: Box = undefined;
    try d.init("clip-large");
    defer d.deinit();
    const c = &d.list;
    d.choices.stay = false;
    d.alone();
    const long = try t.allocator.alloc(u8, 15 << 20);
    defer t.allocator.free(long);
    @memset(long, 'x');
    for (0..6) |i| {
        long[0] = 'a' + @as(u8, @intCast(i));
        try copy(&d.list, long);
    }
    try t.expectEqual(4, c.items.items.len);
    try t.expectEqual('f', c.items.items[0].words[0]);
}

test "what was copied outlives its app, unless it was emptied or is a secret" {
    var d: Box = undefined;
    try d.init("clip-outlive");
    defer d.deinit();
    const c = &d.list;
    d.alone();
    for ([_]bool{ true, false }) |on| {
        d.choices.on = on;
        d.list.want(d.choices);
        try copy(c, "one");
        try t.expectEqual(null, c.offered);
        c.heard(.nothing);
        try t.expectEqualStrings("one", c.offered.?.words);
        c.heard(.ours);
        // Another app copies: ours goes.
        try copy(c, "two");
        c.heard(.cancelled);
        try t.expectEqual(null, c.offered);
        // It ends before all of it is read: the older one doesn't come back meanwhile.
        c.heard(.there);
        c.reads.append(t.allocator, c.turn) catch unreachable;
        c.heard(.nothing);
        try t.expectEqual(null, c.offered);
        c.answered(c.turn);
        c.made(c.turn, try thing(t.allocator, .text, "three", null));
        c.settle();
        try t.expectEqualStrings("three", c.offered.?.words);
        // Emptied by an app: it stays empty.
        try copy(c, "four");
        c.heard(.cancelled);
        c.emptied = true;
        c.heard(.nothing);
        try t.expect(c.offered == null and c.current == null);
    }
    try d.expect(&.{ "four", "three", "two", "one" });
}

test "choosing puts it on the clipboard; removing takes it from both" {
    var d: Box = undefined;
    try d.init("clip-choose");
    defer d.deinit();
    const c = &d.list;
    d.alone();
    for ([_][]const u8{ "a", "b", "c" }) |w| try copy(c, w);
    c.choose(c.items.items[1]);
    try d.expect(&.{ "b", "c", "a" });
    try t.expect(c.offered == c.items.items[0]);
    // One the app itself still offers stays the app's: it knows more forms of it.
    try copy(c, "d");
    c.heard(.cancelled);
    c.choose(c.items.items[0]);
    try t.expect(c.offered == null);
    c.choose(c.items.items[1]);
    c.heard(.ours);
    // Out of the list, and off the clipboard, for it is ours.
    const first = c.offered.?;
    try t.expect(first == c.items.items[0]);
    c.remove(first);
    try t.expect(c.offered == null and c.current == null and c.items.items.len == 3);
    c.heard(.nothing);
    try t.expectEqual(null, c.offered);
}

test "what is removed while its app still has it doesn't come back, not with a new start either" {
    var d: Box = undefined;
    try d.init("clip-removed");
    defer d.deinit();
    const c = &d.list;
    try d.begin();
    for ([_][]const u8{ "stays", "a password without a mark" }) |w| try copy(c, w);
    c.remove(c.items.items[0]);
    // Its app goes, or it is asked for once more: nothing of it is left to give.
    c.heard(.nothing);
    try t.expect(c.offered == null and c.current == null);
    // One that was still on its way comes too late.
    try d.expect(&.{"stays"});
    try d.again();
    try d.expect(&.{"stays"});
    // What an app copied since isn't touched by removing something else.
    try copy(c, "new");
    c.remove(c.items.items[1]);
    try t.expect(c.theirs and c.current == c.items.items[0]);
}

test "a disk that takes nothing doesn't fill the memory" {
    var d: Box = undefined;
    try d.init("clip-full");
    defer d.deinit();
    const c = &d.list;
    try d.begin();
    // A file where the folder should be: no right to write there, as on a full disk.
    try private_file.testing_dir.removeTree(d.home.slice());
    try private_file.replace(d.home.slice(), "x");
    defer sys.removeIfThere(d.home.z()) catch {};
    const long = try t.allocator.alloc(u8, 15 << 20);
    defer t.allocator.free(long);
    @memset(long, 'x');
    for (0..12) |i| {
        long[0] = 'a' + @as(u8, @intCast(i));
        try copy(c, long);
        c.save();
        while (c.items.items[0].disk == .asked) try d.news();
        var held: u64 = 0;
        for (c.items.items) |q| held += if (q.blob != null) q.facts.size else 0;
        try t.expect(held <= 64 << 20);
    }
    try t.expectEqual('l', c.items.items[0].words[0]);
}

test "nothing is read before we know what the person wants, and then what is there is" {
    var d: Box = undefined;
    try d.init("clip-first");
    defer d.deinit();
    const c = &d.list;
    c.heard(.there);
    try t.expect(c.waits and c.reads.items.len == 0);
    d.alone();
    try t.expect(!c.waits);
    // With the list off it still outlives its app, and is in no list.
    var off = d.choices;
    off.on = false;
    c.want(off);
    try copy(c, "only for now");
    c.heard(.nothing);
    try t.expect(c.items.items.len == 0 and c.offered != null);
}

test "what was kept is there after a restart, and is gone when Settings says so" {
    var d: Box = undefined;
    try d.init("clip-again");
    defer d.deinit();
    const c = &d.list;
    try d.begin();
    try copy(c, "one");
    d.list.heard(.there);
    c.made(c.turn, try thing(t.allocator, .files, "file:///a/two.txt", null));
    try t.expect(c.save_at != null);
    // Not before a while: many copies are one write.
    try t.expect(c.step(sys.monoNs()) != null);
    try t.expectEqual(.absent, std.meta.activeTag(sys.versionAt(file.pathOf(&d.home, 1).?.z())));
    try d.again();
    try d.expect(&.{ "two.txt", "one" });
    try t.expect(c.items.items[0].blob == null and c.items.items[1].disk == .yes);
    // The clipboard was empty: the newest is there again.
    try t.expect(c.offered == c.items.items[0]);
    // What an app had there before us isn't a new copy.
    try d.again();
    const at = c.items.items[1].at;
    c.wall += 500;
    c.heard(.there);
    c.made(c.turn, try thing(t.allocator, .text, "one", null));
    try d.expect(&.{ "two.txt", "one" });
    try t.expectEqual(at, c.items.items[1].at);
    // Not to be kept: the files go, the list stays while we run.
    d.choices.stay = false;
    c.want(d.choices);
    try t.expect(c.items.items[0].blob != null and c.items.items.len == 2);
    try d.again();
    try d.expect(&.{});
    // Kept again, then emptied from Settings while we run, and while we don't.
    d.choices.stay = true;
    c.want(d.choices);
    for (0..2) |k| {
        try copy(c, "three");
        c.save();
        while (c.items.items[0].disk != .yes) try d.news();
        try t.expect(c.items.items[0].blob == null);
        d.choices.cleared += 1;
        if (k == 0) c.want(d.choices) else {
            c.deinit();
            c.* = .{ .gpa = t.allocator };
            // As it was on the disk before.
            const x = try file.packIndex(t.allocator, .{ .cleared = d.choices.cleared - 1, .list = &.{.{ .number = 3, .at = 1 }} });
            defer t.allocator.free(x);
            try file.writeIndex(&d.home, x);
            try d.begin();
        }
        try d.expect(&.{});
    }
}

test "a password is never read, unless somebody wants that" {
    var d: Box = undefined;
    try d.init("clip-secret");
    defer d.deinit();
    const c = &d.list;
    try d.begin();
    try copy(c, "before");
    // With a line that leads nowhere nothing can be asked: that counts as a secret too.
    c.line.there = .{ .id = 5, .hint = .usual };
    c.heard(.there);
    try t.expect(c.current == null and c.reads.items.len == 0);
    c.heard(.nothing);
    try t.expect(c.offered == null);
    try d.expect(&.{"before"});
    // The word of the app itself.
    for ([_][]const u8{ "secret", "other" }) |word| {
        c.line.there = .{};
        try copy(c, "again");
        c.turn += 1;
        c.there_turn = c.turn;
        c.theirs = true;
        const ends = try work_mod.pipe();
        try c.reads.append(t.allocator, c.turn);
        try c.work.?.ask(.{ .hint = .{ .turn = c.turn, .fd = ends[0] } });
        try sys.writeAll(ends[1], word);
        sys.close(ends[1]);
        try d.news();
        try t.expectEqual(0, c.reads.items.len);
        try t.expectEqual(word[0] == 's', c.current == null);
    }
}

test "finding, in any alphabet" {
    for ([_]struct { []const u8, []const u8, bool }{
        .{ "Hello World", "world", true }, .{ "Hello", "hello world", false },
        .{ "GRÜSSE", "grüsse", true },
        .{ "Übermut", "über", true },
        .{ "Привет", "ПРИВЕТ", true },
        .{ "Čeština Žluť", "žluť", true },
        .{ "ΑΒΓ", "βγ", true },
        .{ "naïve", "naive", false },
        .{ "x\u{fffd}y", "Y", true },      .{ "a", "", true },
        .{ "日本語", "本", true },
        .{ "Ё", "ё", true },
    }) |c| try t.expectEqual(c[2], list_mod.has(c[0], c[1]));
}

test "whatever is copied, chosen, taken away and chosen anew: nothing is lost track of" {
    var random: std.Random.DefaultPrng = .init(t.random_seed);
    errdefer std.debug.print("seed {d}\n", .{t.random_seed});
    const r = random.random();
    var d: Box = undefined;
    try d.init("clip-any");
    defer d.deinit();
    const c = &d.list;
    try d.begin();
    d.choices.most = 12;
    d.list.want(d.choices);
    // Copied, and still on their way.
    var late: std.ArrayList(u64) = .empty;
    defer late.deinit(t.allocator);
    for (0..3000) |_| {
        var b: [8]u8 = undefined;
        const words = try std.fmt.bufPrint(&b, "{d}", .{r.uintLessThan(u8, 80)});
        const some: ?*Item = if (c.items.items.len > 0) c.items.items[r.uintLessThan(usize, c.items.items.len)] else null;
        switch (r.uintLessThan(u8, 22)) {
            0...6 => try copy(c, words),
            7 => {
                c.heard(.there);
                try late.append(t.allocator, c.turn);
            },
            8 => if (late.items.len > 0) {
                const n = late.swapRemove(r.uintLessThan(usize, late.items.len));
                c.made(n, try thing(t.allocator, .text, words, if (r.boolean()) .{ .kind = .html, .bytes = "x" } else null));
                c.settle();
            },
            9 => c.heard(.nothing),
            10 => {
                c.emptied = true;
                c.heard(.nothing);
            },
            11 => if (c.offered != null) c.heard(.ours),
            12 => c.heard(.cancelled),
            13, 14 => if (some) |i| c.choose(i),
            15 => if (some) |i| c.remove(i),
            16 => c.save(),
            17 => while (c.work.?.next()) |n| c.take(n),
            18 => if (r.uintLessThan(u8, 10) == 0) {
                d.choices.stay = !d.choices.stay;
                c.want(d.choices);
            },
            19 => if (r.uintLessThan(u8, 20) == 0) {
                d.choices.cleared += 1;
                c.want(d.choices);
            },
            20 => if (r.uintLessThan(u8, 40) == 0) try d.again(),
            else => {
                d.choices.on = r.uintLessThan(u8, 5) > 0;
                d.list.want(d.choices);
                const ends = try work_mod.pipe();
                sys.close(ends[0]);
                c.heard(.{ .send = .{ .kind = .text, .fd = ends[1] } });
            },
        }
        // Where something else is there, or nothing, ours was taken away.
        if (c.theirs or c.current == null) c.heard(.cancelled);
        try t.expect(c.items.items.len <= 12);
        for (c.items.items, 0..) |i, k| {
            try t.expect(i.listed and (i.blob != null or i.disk == .yes));
            if (k > 0) try t.expect(c.items.items[k - 1].turn >= i.turn);
            for (c.items.items[0..k]) |o| try t.expect(!o.facts.same(&i.facts) and o.number != i.number);
        }
        try t.expect(c.offered == null or c.offered == c.current);
    }
    // All that is still in the list can be read again from the disk.
    d.choices.stay = true;
    c.want(d.choices);
    const n = c.items.items.len;
    try d.again();
    try t.expectEqual(n, c.items.items.len);
    var buf: [64 << 10]u8 = undefined;
    for (c.items.items) |i| {
        const fd = try file.openThing(&d.home, i.number);
        defer sys.close(fd);
        const got = buf[0..try file.readAt(fd, &buf, 0)];
        try t.expectEqualDeep(i.facts, file.facts(got, got.len).?);
    }
}

// ── with a shell, and the search ─────────────────────────────────────────────────────────────

/// The part without a window program, a shell at its line, and a pretend bus.
const Stage = struct {
    room: line.place.Room,
    block: [2:null]?[*:0]const u8 = undefined,
    lines: [2][160]u8 = undefined,
    part: host.Part,
    shell: line.Client(words_mod.Said),
    fake: FakeBus = .{},
    answer: [16 << 10]u8 = undefined,
    answer_len: usize = 0,
    /// What the shell was told, a line each.
    told: std.ArrayList(u8) = .empty,
    wall: i64 = 1_000_000_000,
    asked: u32 = 0,

    fn init(s: *Stage) !void {
        s.* = .{ .room = undefined, .part = undefined, .shell = undefined };
        try s.room.init();
        errdefer s.room.deinit();
        for (&s.lines, &s.block, [_][]const u8{ "XDG_RUNTIME_DIR", "XDG_STATE_HOME" }) |*l, *b, q| b.* = (try std.fmt.bufPrintSentinel(l, "{s}={s}", .{ q, s.room.dir.slice() }, 0)).ptr;
        s.shell = try .init(t.allocator, .empty, null);
        errdefer s.shell.deinit();
        try s.begin();
    }
    fn deinit(s: *Stage) void {
        s.end();
        s.shell.deinit();
        s.told.deinit(t.allocator);
        s.room.deinit();
    }
    fn begin(s: *Stage) !void {
        try s.part.init(t.allocator, .{ .block = &s.block }, null);
        errdefer s.part.deinit();
        const l = &s.part.link;
        try l.prepare();
        s.fake = .{};
        try s.fake.start(&l.conn, .{ .in = l.in, .out = l.out, .scratch = l.scratch });
        l.works = true;
        l.again = null;
        s.part.begin();
        // As the window program does when it has both.
        const ends = try sys.socketPair();
        _ = s.part.server.bring(ends[0]).?;
        s.shell.bring(ends[1]);
        try s.turn();
    }
    fn end(s: *Stage) void {
        s.fake.stop(&s.part.link.conn);
        s.part.link.works = false;
        s.part.deinit();
    }

    /// Everybody does what there is to do, until this much was said by the thread too.
    fn turn(s: *Stage) !void {
        const w = s.part.list.work.?;
        var idle: u32 = 0;
        while (idle < 3) {
            var any = false;
            while (try s.fake.pending()) {
                any = true;
                const m = try s.fake.receive();
                if (std.mem.eql(u8, m.member, "GetConnectionUnixProcessID")) {
                    s.fake.failWith(&m, "org.freedesktop.DBus.Error.UnixProcessIdUnknown", "no");
                } else if (!s.fake.serveBus(&m) and (m.kind == .reply or m.kind == .failure)) {
                    s.answer_len = m.data.len;
                    @memcpy(s.answer[0..m.data.len], m.data);
                }
            }
            const conn = &s.part.link.conn;
            var fds = [_]linux.pollfd{ conn.pollfd(), .{ .fd = s.part.server.fd, .events = linux.POLL.IN, .revents = 0 }, .{ .fd = w.done.fd, .events = linux.POLL.IN, .revents = 0 }, .{ .fd = s.shell.fd, .events = linux.POLL.IN, .revents = 0 } };
            // The thread has a moment to do what it was told.
            try sys.poll(&fds, if (idle == 2) 20 * std.time.ns_per_ms else 0);
            for (fds) |f| any = any or f.revents != 0;
            try conn.pump(fds[0].revents);
            if (fds[2].revents != 0) _ = w.done.take();
            _ = s.part.turn(sys.monoNs(), s.wall);
            try conn.flush();
            while (s.shell.next(sys.monoNs())) |e| {
                any = true;
                switch (e) {
                    .began => try s.told.appendSlice(t.allocator, "began\n"),
                    .ended => try s.told.appendSlice(t.allocator, "ended\n"),
                    .said => |q| try s.heard(&q),
                }
            }
            idle = if (any) 0 else idle + 1;
        }
    }
    fn heard(s: *Stage, q: *const words_mod.Said) !void {
        const o = &s.told;
        switch (q.*) {
            .thing => |x| {
                try o.print(t.allocator, "{d} {t} \"{s}\"", .{ x.number, x.what, x.words });
                if (x.color) |c| try o.print(t.allocator, " #{x:0>6}", .{c});
                if (x.what == .picture) try o.print(t.allocator, " {d}x{d} {}", .{ x.w, x.h, x.preview });
                try o.append(t.allocator, '\n');
            },
            .done => |x| {
                try t.expectEqual(s.asked, x.question);
                try o.appendSlice(t.allocator, "done\n");
            },
            .preview => |x| try o.print(t.allocator, "preview {d} {d}x{d} at {d}, {d}\n", .{ x.number, x.w, x.h, x.y, x.dots.len }),
            .blank => |x| try o.print(t.allocator, "blank {d}\n", .{x.number}),
            .there => |x| try o.print(t.allocator, "there {d}\n", .{x.number}),
        }
    }
    fn ask(s: *Stage, asks: words_mod.Asked) !void {
        if (asks == .find) s.asked = asks.find.question;
        try t.expect(s.shell.ask(asks));
        try s.turn();
    }
    fn expect(s: *Stage, want: []const u8) !void {
        try t.expectEqualStrings(want, s.told.items);
        s.told.clearRetainingCapacity();
    }
    fn reply(s: *Stage) !dbus.wire.Message {
        return dbus.wire.parse(s.answer[0..s.answer_len]);
    }
};

test "a shell is told the list when it asks, and again when it changes, until it has closed it" {
    var s: Stage = undefined;
    try s.init();
    defer s.deinit();
    const c = &s.part.list;
    try s.turn();
    try s.expect("began\n");
    // Nothing is known yet: that isn't the same as nothing.
    try s.ask(.{ .find = .{ .question = 1 } });
    try s.expect("");
    try s.ask(.{ .choices = usual });
    try s.expect("done\n");
    try copy(c, "one \"two\"\nthree");
    try copy(c, "#3366ff");
    try pretend.give(c, try thing(t.allocator, .files, "file:///a/b%20c.txt", null));
    try s.turn();
    try s.expect("3 files \"b c.txt\"\n2 text \"#3366ff\" #3366ff\n1 text \"one \"two\" three\"\ndone\n");
    try s.ask(.{ .find = .{ .question = 2, .words = " TWO " } });
    try s.expect("1 text \"one \"two\" three\"\ndone\n");
    // Chosen: it is on the clipboard, and now the newest.
    try s.ask(.{ .find = .{ .question = 3 } });
    s.told.clearRetainingCapacity();
    try s.ask(.{ .choose = .{ .number = 1 } });
    try t.expect(std.mem.startsWith(u8, s.told.items, "there 1\n1 text"));
    try t.expectEqual(1, c.offered.?.number);
    s.told.clearRetainingCapacity();
    try s.ask(.{ .remove = .{ .number = 1 } });
    try s.expect("3 files \"b c.txt\"\n2 text \"#3366ff\" #3366ff\ndone\n");
    // What isn't there is nobody's.
    for ([_]words_mod.Asked{ .{ .remove = .{ .number = 1 } }, .{ .choose = .{ .number = 77 } } }) |x| try s.ask(x);
    try s.expect("");
    try s.ask(.{ .look = .{ .number = 3, .w = 10, .h = 10 } });
    try s.expect("blank 3\n");
    try s.ask(.closed);
    try copy(c, "secretly");
    try s.turn();
    try s.expect("");
    // A new shell has a new line, and the old one ends.
    const ends = try sys.socketPair();
    _ = s.part.server.bring(ends[0]).?;
    s.shell.bring(ends[1]);
    try s.turn();
    try s.expect("ended\nbegan\n");
    try t.expectEqual(1, s.part.server.guests.items.len);
}

test "a preview comes in pieces that fit into a line, and is whole" {
    var s: Stage = undefined;
    try s.init();
    defer s.deinit();
    const c = &s.part.list;
    try s.ask(.{ .choices = usual });
    const gpa = t.allocator;
    const data = try @import("picture.zig").made(gpa, 1920, 1080);
    defer gpa.free(data);
    const got = @import("picture.zig").read(gpa, .png, data).?;
    defer gpa.free(got.preview.?);
    try pretend.give(c, try work_mod.assemble(gpa, .picture, got.px, &.{ .{ .kind = .png, .bytes = data }, .{ .kind = .preview, .bytes = got.preview.? } }));
    try s.ask(.{ .find = .{ .question = 1, .words = "screen" } });
    try t.expectEqualStrings("began\n1 picture \"\" 1920x1080 true\ndone\n", s.told.items);
    for ([_]u32{ 1, 2, 3 }) |scale| {
        s.told.clearRetainingCapacity();
        const w = words_mod.preview_wide * scale;
        const h = words_mod.preview_high * scale;
        try s.ask(.{ .look = .{ .number = 1, .w = w, .h = h } });
        var rows: u32 = 0;
        var it = std.mem.tokenizeScalar(u8, s.told.items, '\n');
        while (it.next()) |l| {
            var b: [64]u8 = undefined;
            const start = try std.fmt.bufPrint(&b, "preview 1 {d}x{d} at {d}, ", .{ w, h, rows });
            try t.expect(std.mem.startsWith(u8, l, start));
            const bytes = try std.fmt.parseInt(u32, l[start.len..], 10) / 4 * 3;
            rows += bytes / (w * 4);
        }
        try t.expectEqual(h, rows);
    }
    s.told.clearRetainingCapacity();
    for ([_][2]u32{ .{ 0, 5 }, .{ 5, 0 }, .{ 1 << 20, 5 } }) |q| try s.ask(.{ .look = .{ .number = 1, .w = q[0], .h = q[1] } });
    try s.expect("blank 1\nblank 1\nblank 1\n");
}

test "nonsense from a shell, and one that goes in the middle, change nothing" {
    var s: Stage = undefined;
    try s.init();
    defer s.deinit();
    try s.ask(.{ .choices = usual });
    try copy(&s.part.list, "stays");
    const ends = try sys.socketPair();
    _ = s.part.server.bring(ends[0]).?;
    var random: std.Random.DefaultPrng = .init(t.random_seed);
    var b: [4096]u8 = undefined;
    random.random().bytes(&b);
    try sys.writeAll(ends[1], &b);
    try sys.writeAll(ends[1], "\nchoose number=-1\nlook number=1 w=x h=1\nremove\nchoices on=maybe\nfind\nfind question=1 words=");
    try s.turn();
    sys.close(ends[1]);
    try s.turn();
    try t.expectEqual(1, s.part.server.guests.items.len);
    try t.expectEqualStrings("stays", s.part.list.items.items[0].words);
    try t.expect(s.part.list.choices.on);
}

/// The search asks for what was copied. What it says: numbers and texts, or an error.
fn asked(s: *Stage, from: []const u8, member: []const u8, words: []const []const u8, out: *std.ArrayList(u8)) ![]const u8 {
    var serial: u32 = 0;
    var w = s.fake.callFrom(from, search.path, search.interface.name, member, "as", &serial);
    const a = w.beginArray(4);
    for (words) |x| w.string(x);
    w.endArray(a);
    s.fake.send(&w);
    s.answer_len = 0;
    try s.turn();
    out.clearRetainingCapacity();
    const m = try s.reply();
    if (m.kind == .failure) return m.error_name;
    var r = m.body();
    const end = try r.arrayEnd(4);
    while (r.pos < end) {
        if (eql(u8, m.signature, "as")) {
            try out.print(t.allocator, "{s} ", .{try r.string()});
            continue;
        }
        const last = try r.arrayEnd(8);
        while (r.pos < last) {
            try r.alignTo(8);
            const key = try r.string();
            const sig = try r.variant();
            if (eql(u8, key, "name")) try out.print(t.allocator, "{s}; ", .{try r.string()}) else try r.skip(sig);
        }
    }
    return out.items;
}

test "the search is told what was copied, by all its words, and has it pasted; nobody else is" {
    var s: Stage = undefined;
    try s.init();
    defer s.deinit();
    const c = &s.part.list;
    try s.ask(.{ .choices = usual });
    for ([_][]const u8{ "the red mouse", "a blue mouse", "Red door", "mouse pad" }) |w| try copy(c, w);
    var b: std.ArrayList(u8) = .empty;
    defer b.deinit(t.allocator);
    const denied = "org.freedesktop.DBus.Error.AccessDenied";
    try t.expectEqualStrings(denied, try asked(&s, ":1.50", "GetInitialResultSet", &.{"mouse"}, &b));
    try t.expectEqualStrings(denied, try asked(&s, ":1.50", "GetResultMetas", &.{"1"}, &b));

    s.part.search.anybody = true;
    try t.expectEqualStrings("4 2 1 ", try asked(&s, ":1.51", "GetInitialResultSet", &.{"MOUSE"}, &b));
    try t.expectEqualStrings("1 ", try asked(&s, ":1.51", "GetInitialResultSet", &.{ "red", "mouse" }, &b));
    try t.expectEqualStrings("", try asked(&s, ":1.51", "GetInitialResultSet", &.{ "red", "pad" }, &b));
    try t.expectEqualStrings("", try asked(&s, ":1.51", "GetInitialResultSet", &.{" "}, &b));
    try t.expectEqualStrings("the red mouse; ", try asked(&s, ":1.51", "GetResultMetas", &.{ "1", "99", "x" }, &b));
    // It was let in, not everybody.
    s.part.search.anybody = false;
    try t.expectEqualStrings(denied, try asked(&s, ":1.52", "GetResultMetas", &.{"1"}, &b));
    try t.expectEqualStrings(denied, try asked(&s, ":1.52", "GetInitialResultSet", &.{"mouse"}, &b));
    try t.expectEqualStrings("3 ", try asked(&s, ":1.51", "GetInitialResultSet", &.{"door"}, &b));

    var serial: u32 = 0;
    for ([_][]const u8{ ":1.52", ":1.51" }, [_][]const u8{ "mouse pad", "the red mouse" }) |from, first| {
        var w = s.fake.callFrom(from, search.path, search.interface.name, "ActivateResult", "sasu", &serial);
        w.string("1");
        w.endArray(w.beginArray(4));
        w.uint32(0);
        s.fake.send(&w);
        try s.turn();
        try t.expectEqualStrings(first, c.items.items[0].words);
    }
    // It left the bus; whoever gets its name is looked at again. And without a history there is nothing to find.
    var gone = s.fake.signal("org.freedesktop.DBus", "/org/freedesktop/DBus", "org.freedesktop.DBus", "NameOwnerChanged", "sss");
    for ([_][]const u8{ ":1.51", ":1.51", "" }) |x| gone.string(x);
    s.fake.send(&gone);
    try s.turn();
    try t.expectEqualStrings(denied, try asked(&s, ":1.51", "GetInitialResultSet", &.{"mouse"}, &b));
    s.part.search.anybody = true;
    var off = usual;
    off.on = false;
    try s.ask(.{ .choices = off });
    try t.expectEqualStrings("", try asked(&s, ":1.51", "GetInitialResultSet", &.{"mouse"}, &b));
    // What was chosen there, the shell pastes.
    try t.expect(std.mem.find(u8, s.told.items, "there 1\n") != null and std.mem.count(u8, s.told.items, "there") == 1);
}
