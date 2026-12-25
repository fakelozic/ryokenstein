//! The part with a pretend player behind it, and real askers.

const std = @import("std");
const line = @import("line");
const chime = @import("chime.zig");
const sys = @import("zui").os.sys;
const t = std.testing;
const ms = std.time.ns_per_ms;

const Player = struct {
    began: [40]struct { n: usize, what: chime.Play } = undefined,
    count: usize = 0,
    stopped: usize = 0,
    ended: u32 = 0,
    works: bool = true,

    pub fn play(p: *Player, n: usize, what: *const chime.Play) bool {
        if (!p.works) return false;
        p.began[p.count] = .{ .n = n, .what = what.* };
        p.count += 1;
        return true;
    }
    pub fn stop(p: *Player, _: usize) void {
        p.stopped += 1;
    }
    pub fn over(p: *Player) u32 {
        defer p.ended = 0;
        return p.ended;
    }
    fn last(p: *Player) []const u8 {
        return p.began[p.count - 1].what.name.slice();
    }
};

const There = struct {
    room: line.place.Room,
    player: Player = .{},
    part: chime.Part(Player),

    fn init(s: *There) !void {
        s.player = .{};
        try s.room.init();
        s.part = try .init(t.allocator, s.room.env(), &s.player);
    }
    fn deinit(s: *There) void {
        s.part.deinit();
        s.room.deinit();
    }
    fn ask(s: *There, name: []const u8, at: u64) !void {
        try t.expect(chime.ask(s.room.env(), .{ .name = .of(name), .at = at }));
    }
};

test "one sound for each time it is asked for, and never the same one over itself" {
    var s: There = undefined;
    try s.init();
    defer s.deinit();
    const now = sys.monoNs();
    try s.ask("message-new-instant", now);
    _ = s.part.step(now).?;
    try t.expect(s.player.count == 1 and s.player.began[0].n == 0);
    // Three more while it plays: one after it, not three.
    for (0..3) |i| try s.ask("message-new-instant", now + i);
    _ = s.part.step(now + 100 * ms);
    try t.expectEqual(1, s.player.count);
    // Another sound doesn't wait for it.
    try s.ask("audio-volume-change", now + 1);
    _ = s.part.step(now + 200 * ms);
    try t.expect(s.player.count == 2 and s.player.began[1].n == 1);
    s.player.ended = 0b11;
    _ = s.part.step(now + 700 * ms);
    try t.expect(s.player.count == 3);
    try t.expectEqualStrings("message-new-instant", s.player.last());
    s.player.ended = 1;
    _ = s.part.step(now + 1400 * ms);
    try t.expectEqual(3, s.player.count);
}

test "one that is louder or quieter takes the place of the one that plays, and one can be cut short" {
    var s: There = undefined;
    try s.init();
    defer s.deinit();
    const env = s.room.env();
    const now = sys.monoNs();
    try t.expect(chime.ask(env, .{ .name = .of("bell"), .loud = 80, .long = 3000, .at = now }));
    try t.expectEqual(now + 3000 * ms, s.part.step(now).?);
    try t.expect(chime.ask(env, .{ .name = .of("bell"), .loud = 30, .long = 3000, .at = now }));
    try t.expectEqual(now + 3100 * ms, s.part.step(now + 100 * ms).?);
    try t.expect(s.player.count == 2 and s.player.stopped == 1);
    try t.expect(s.player.began[1].n == 0 and s.player.began[1].what.loud == 30);
    _ = s.part.step(now + 3100 * ms);
    try t.expect(s.player.stopped == 2 and s.part.now[0] == null);
    // Nothing is what is asked for.
    try t.expect(chime.ask(env, .{ .name = .of("bell"), .loud = 0, .at = now + 3100 * ms }));
    _ = s.part.step(now + 3100 * ms);
    try t.expectEqual(2, s.player.count);
}

test "none comes late" {
    var s: There = undefined;
    try s.init();
    defer s.deinit();
    const now = sys.monoNs();
    // Asked for while nobody was there to play it.
    try s.ask("audio-volume-change", now);
    _ = s.part.step(now + 1001 * ms);
    try t.expectEqual(0, s.player.count);
    // A clock that isn't ours.
    try s.ask("audio-volume-change", std.math.maxInt(u64));
    _ = s.part.step(now);
    try t.expectEqual(0, s.player.count);
    // One waited behind one that took too long.
    try s.ask("a", now);
    _ = s.part.step(now);
    try s.ask("a", now);
    _ = s.part.step(now);
    s.player.ended = 1;
    _ = s.part.step(now + 1100 * ms);
    try t.expectEqual(1, s.player.count);
}

test "what apps send: no ways to files, no endless files, not too long, not too many" {
    var s: There = undefined;
    try s.init();
    defer s.deinit();
    const env = s.room.env();
    const now = sys.monoNs();
    for ([_]chime.Play{
        .{ .name = .of("../../home/me/secret") },
        .{},
        .{ .name = .of("bell"), .theme = .of("../x") },
        .{ .file = .of("/dev/zero") },
        .{ .file = .of("relative.wav") },
        .{ .file = .of("/there/is/none.wav") },
        .{ .file = .of("/tmp") },
    }) |bad| try t.expect(chime.ask(env, bad));
    const fd = try line.place.call(env, chime.name);
    try sys.writeAll(fd, "play name=\nplay at=x\n\x00\xff\nplay\nsing name=bell\n");
    sys.close(fd);
    _ = s.part.step(now);
    try t.expectEqual(0, s.player.count);
    // A file goes before the name.
    try t.expect(chime.ask(env, .{ .name = .of("bell"), .file = .of("/proc/self/exe") }));
    _ = s.part.step(now);
    try t.expect(s.player.count == 1 and s.player.began[0].what.file.len > 0);
    // It is cut off, and its place is free again.
    _ = s.part.step(now + chime.longest);
    try t.expect(s.player.stopped == 1 and s.part.now[0] == null);
    for (0..6) |i| try s.ask(&.{@as(u8, 'a') + @as(u8, @intCast(i))}, now);
    _ = s.part.step(now);
    try t.expectEqual(1 + chime.most, s.player.count);
}

test "it ends when nobody asks any more, and not before" {
    var s: There = undefined;
    try s.init();
    defer s.deinit();
    s.player.works = false;
    const now = sys.monoNs();
    try s.ask("bell", now);
    try t.expect(s.part.step(now) != null);
    // It couldn't be played, and is forgotten.
    try t.expect(s.part.now[0] == null);
    s.player.works = true;
    try s.ask("bell", now);
    try t.expectEqual(now + chime.longest, s.part.step(now).?);
    s.player.ended = 1;
    try t.expectEqual(now + chime.linger, s.part.step(now).?);
    try t.expect(s.part.step(now + chime.linger - 1) != null);
    // A person who looks on keeps it there.
    const fd = try line.place.call(s.room.env(), chime.name);
    _ = s.part.step(now + 1);
    try t.expect(s.part.step(now + 2 * chime.linger) != null);
    sys.close(fd);
    try t.expect(s.part.step(now + 2 * chime.linger) != null);
    try t.expect(s.part.step(now + 3 * chime.linger) == null);
}

test "nobody there: whoever asks goes on" {
    var room: line.place.Room = undefined;
    try room.init();
    defer room.deinit();
    try t.expect(!chime.ask(room.env(), .{ .name = .of("bell") }));
}
