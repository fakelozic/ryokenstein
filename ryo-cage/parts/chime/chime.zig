//! Plays one short sound: that a message came, how loud it is now. `ask` is how others ask for one, and they don't wait.
//!
//! It is started when somebody asks, and ends by itself when nobody did for a while. So without sounds nothing runs.
//! The same sound never plays over itself: one asked for meanwhile plays once more after it, or in its place when it is to
//! be louder or quieter than the one that plays. And none plays late.

const std = @import("std");
const zui = @import("zui");
const line = @import("line");
const words = @import("words.zig");
const sys = zui.os.sys;
const ms = std.time.ns_per_ms;

pub const Canberra = @import("canberra.zig").Canberra;
pub const Asked = words.Asked;
pub const Play = words.Play;
/// Its name, for whoever asks.
pub const name = "chime";

/// One that was asked for longer ago isn't played.
pub const fresh = 1000 * ms;
/// So many different ones at once.
pub const most = 4;
/// A sound for something that happened is short. An app's own file that isn't is cut off here.
pub const longest = 10_000 * ms;
/// It stays that long after the last one: the next one plays sooner.
pub const linger = 25_000 * ms;

/// True: somebody will play it, if it can be played. It never waits.
pub fn ask(env: sys.Environ, what: Play) bool {
    var said = what;
    if (said.at == 0) said.at = sys.monoNs();
    var buf: [4096]u8 = undefined;
    var w: std.Io.Writer = .fixed(&buf);
    line.write(&w, Asked{ .play = said }) catch return false;
    const fd = line.place.call(env, name) catch return false;
    defer sys.close(fd);
    sys.writeAll(fd, w.buffered()) catch return false;
    return true;
}

/// Between those who ask and what can play. `Player`: `play(n, what)` begins number n and says whether it did, `stop(n)`
/// ends it at once and says no more of it, `over()` tells which ones ended by themselves, `fd` is readable when one did.
pub fn Part(comptime Player: type) type {
    return struct {
        const Self = @This();

        const Now = struct { key: u64, what: Play, until: u64, again: ?u64 = null };

        server: line.Server(Asked, struct {}),
        player: *Player,
        now: [most]?Now = @splat(null),
        /// When it ends if nothing more is asked.
        end: u64,

        pub fn init(gpa: std.mem.Allocator, env: sys.Environ, player: *Player) line.place.Error!Self {
            return .{ .server = try .init(gpa, env, name), .player = player, .end = sys.monoNs() + linger };
        }
        pub fn deinit(p: *Self) void {
            p.server.deinit();
        }

        /// Does what there is to do. Null: nothing is left. Else, when it is to be asked again though nothing came.
        pub fn step(p: *Self, now: u64) ?u64 {
            var over = p.player.over();
            while (over != 0) : (over &= over - 1) p.ended(@ctz(over), now);
            while (p.server.next()) |event| switch (event) {
                .asked => |a| p.asked(&a.what.play, now),
                .came, .went => {},
            };
            p.server.flush();
            var at: u64 = std.math.maxInt(u64);
            for (&p.now, 0..) |*slot, n| if (slot.*) |*s| {
                if (now >= s.until) {
                    p.player.stop(n);
                    slot.* = null;
                    continue;
                }
                at = @min(at, s.until);
                p.end = now + linger;
            };
            // Whoever stays, a person with `ryo-ask` for example, keeps it.
            if (p.server.guests.items.len > 0) p.end = now + linger;
            return if (now >= p.end) null else @min(at, p.end);
        }

        fn asked(p: *Self, what: *const Play, now: u64) void {
            const at = if (what.at == 0) now else what.at;
            // A time that hasn't come yet is nobody's.
            if (at > now +| fresh or now -| at > fresh or !allowed(what)) return;
            const key = std.hash.Wyhash.hash(what.file.len, if (what.file.len > 0) what.file.slice() else what.name.slice());
            for (&p.now, 0..) |*slot, n| if (slot.*) |*s| if (s.key == key) {
                if (s.what.loud == what.loud) {
                    s.again = at;
                    return;
                }
                p.player.stop(n);
                return p.begin(n, key, what, now);
            };
            for (&p.now, 0..) |*slot, n| if (slot.* == null) return p.begin(n, key, what, now);
        }
        fn begin(p: *Self, n: usize, key: u64, what: *const Play, now: u64) void {
            const it: Now = .{ .key = key, .what = what.*, .until = now + if (what.long > 0) @min(longest, what.long * @as(u64, ms)) else longest };
            p.now[n] = if (p.player.play(n, &it.what)) it else null;
        }
        fn ended(p: *Self, n: usize, now: u64) void {
            const s = if (n < most) p.now[n] orelse return else return;
            p.now[n] = null;
            const at = s.again orelse return;
            if (now -| at <= fresh) p.begin(n, s.key, &s.what, now);
        }
    };
}

/// Apps send these: a name is no way to a file, and a file is one that lies on the disk.
fn allowed(what: *const Play) bool {
    if (what.loud == 0 or std.mem.findScalar(u8, what.theme.slice(), '/') != null) return false;
    if (what.file.len == 0) return what.name.len > 0 and std.mem.findScalar(u8, what.name.slice(), '/') == null;
    if (!std.fs.path.isAbsolute(what.file.slice())) return false;
    const path = sys.Path.from(what.file.slice()) catch return false;
    // Something that never ends, or that waits to be written to, isn't one.
    return (sys.stat(path.z(), true) catch return false).kind == .file;
}

test {
    _ = words;
    _ = @import("canberra.zig");
    _ = @import("tests.zig");
}
