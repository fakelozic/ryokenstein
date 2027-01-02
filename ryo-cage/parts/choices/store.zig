//! The choices of one program: read when it starts and each time the file changes, and changed in it one by one, so that
//! nobody loses what another wrote a moment ago. `T` is a struct whose fields all have a value to begin with.

const std = @import("std");
const zui = @import("zui");
const text = @import("text.zig");
const File = @import("file.zig").File;
const sys = zui.os.sys;
const private_file = zui.os.private_file;
const linux = std.os.linux;
const Allocator = std.mem.Allocator;

pub fn Store(comptime T: type) type {
    return struct {
        gpa: Allocator,
        /// Null: there is no place for it, and what is chosen lasts as long as the program.
        file: ?File,
        /// What the words of `now` lie in.
        arena: std.heap.ArenaAllocator,
        now: T = .{},
        /// What the file held when it was last read or written.
        seen: u64 = 0,

        const Self = @This();

        pub fn init(gpa: Allocator, env: sys.Environ, name: []const u8) Self {
            // Watched before it is read, so a change in between isn't missed.
            var s: Self = .{ .gpa = gpa, .file = File.find(env, null, name) catch null, .arena = .init(gpa) };
            _ = s.read();
            return s;
        }

        pub fn deinit(s: *Self) void {
            if (s.file) |*f| f.close();
            s.arena.deinit();
        }

        /// What to wait for, or -1.
        pub fn watch(s: *const Self) sys.fd_t {
            return if (s.file) |f| f.watch else -1;
        }

        /// Something changed in the folder. True: the choices are others now.
        pub fn again(s: *Self) bool {
            if (s.file) |*f| f.stirred();
            return s.read();
        }

        fn read(s: *Self) bool {
            const file = &(s.file orelse return false);
            var arena: std.heap.ArenaAllocator = .init(s.gpa);
            const a = arena.allocator();
            const got = got: {
                // One that can't be read at the moment, or has a mistake in it: what was chosen before stays.
                const words = file.read(a) catch break :got null;
                // None: nobody chose anything.
                const there = words orelse nothing;
                const print = mark(there);
                if (print == s.seen) break :got null;
                s.seen = print;
                break :got text.read(T, a, there, null) catch null;
            } orelse {
                arena.deinit();
                return false;
            };
            s.take(arena, got);
            return true;
        }

        fn take(s: *Self, arena: std.heap.ArenaAllocator, now: T) void {
            s.arena.deinit();
            s.arena = arena;
            s.now = now;
        }

        /// Changes something, and keeps it. The lists may lie anywhere. Another program may have changed
        /// something else a moment ago: only what is different in `next` is changed in the file.
        pub fn set(s: *Self, next: T) void {
            // One after the other, whoever writes.
            const lock = s.wait();
            defer if (lock) |fd| sys.close(fd);
            var arena: std.heap.ArenaAllocator = .init(s.gpa);
            const kept, const words = s.changed(arena.allocator(), &next) catch {
                arena.deinit();
                return;
            };
            s.take(arena, kept);
            s.seen = mark(words);
            const file = &(s.file orelse return);
            private_file.replace(file.path.slice(), words) catch {};
        }

        fn changed(s: *Self, a: Allocator, next: *const T) !struct { T, [:0]const u8 } {
            const none: T = .{};
            const words = whole: {
                const old = (if (s.file) |*f| f.read(a) catch null else null) orelse break :whole try text.change(T, a, nothing, &none, next);
                break :whole text.change(T, a, old, &s.now, next) catch |err| {
                    if (err != error.Broken) return err;
                    // Nobody can read it, but a person may still want what is in it.
                    s.aside(old);
                    break :whole try text.change(T, a, nothing, &none, next);
                };
            };
            return .{ try text.read(T, a, words, null), words };
        }

        fn aside(s: *const Self, words: []const u8) void {
            const file = &(s.file orelse return);
            var buf: [linux.PATH_MAX]u8 = undefined;
            const path = std.fmt.bufPrint(&buf, "{s}.broken", .{file.path.slice()}) catch return;
            private_file.replace(path, words) catch {};
        }

        fn wait(s: *const Self) ?sys.fd_t {
            const file = &(s.file orelse return null);
            const path = sys.Path.join(&.{ (file.path.parent() orelse return null), ".settings.lock" }) catch return null;
            const fd = private_file.forLock(path.z()) catch return null;
            const alone = 2; // LOCK_EX
            while (linux.errno(linux.flock(fd, alone)) == .INTR) {}
            return fd;
        }
    };
}

/// A file in which nobody chose anything.
const nothing = ".{}\n";

/// Never 0: that is what nobody has read yet.
fn mark(words: []const u8) u64 {
    return std.hash.Wyhash.hash(0, words) | 1;
}

const t = std.testing;
const choices = @import("choices.zig");

/// As a shell has them: some that are everybody's, and its own.
const Trial = struct {
    accent: choices.Accent = .pond,
    motion: u16 = 130,
    pins: []const []const u8 = &.{ "buzz", "folio", "tally" },
    favourites: ?[]const []const u8 = null,
    panel: struct { side: enum { dock, bottom } = .dock, seconds: bool = false } = .{},
    keyboard: choices.Keyboard = .{},
    mouse: choices.Mouse = .{},
    displays: []const choices.Display = &.{},
    trial: ?choices.Display = null,

    pub fn sane(p: *Trial) void {
        p.motion = @min(p.motion, choices.slowest);
    }
};

/// A folder of its own for each test, and where it says that it is.
const Room = struct {
    dir: sys.Path,
    line: [300]u8 = undefined,
    block: [1:null]?[*:0]const u8 = undefined,

    fn init(r: *Room, name: []const u8) !void {
        r.dir = try private_file.testing_dir.make(name);
        r.block = .{(try std.fmt.bufPrintSentinel(&r.line, "XDG_CONFIG_HOME={s}", .{r.dir.slice()}, 0)).ptr};
    }
    fn deinit(r: *Room) void {
        private_file.testing_dir.removeTree(r.dir.slice()) catch {};
    }
    fn store(r: *const Room) Store(Trial) {
        return .init(t.allocator, .{ .block = &r.block }, choices.file_name);
    }
    fn at(r: *const Room, name: []const u8) !sys.Path {
        return sys.Path.join(&.{ r.dir.slice(), "ryo", name });
    }
    fn write(r: *const Room, words: []const u8) !void {
        try private_file.replace((try r.at(choices.file_name)).slice(), words);
    }
    fn expect(r: *const Room, name: []const u8, words: []const []const u8, not: []const []const u8) !void {
        const all = try private_file.readAlloc(t.allocator, (try r.at(name)).z(), 4000, null);
        defer t.allocator.free(all);
        for (words) |w| try t.expect(std.mem.find(u8, all, w) != null);
        for (not) |w| try t.expect(std.mem.find(u8, all, w) == null);
    }
};

test "what is chosen is kept, and another's change is seen once" {
    var room: Room = undefined;
    try room.init("ryo-choices");
    defer room.deinit();
    var a = room.store();
    defer a.deinit();
    var b = room.store();
    defer b.deinit();
    try t.expectEqual(.dock, a.now.panel.side);

    var next = a.now;
    next.panel.side = .bottom;
    next.pins = &.{ "one", "tw\"o" };
    a.set(next);
    try t.expectEqualStrings("tw\"o", a.now.pins[1]);
    // Its own change is no news.
    try t.expect(!a.again());
    try t.expect(b.again());
    try t.expect(!b.again());
    try t.expect(b.now.panel.side == .bottom and b.now.pins.len == 2 and b.now.favourites == null);

    // What is left out is as built in; numbers that make no sense are pulled in; a mistake changes nothing.
    try room.write(".{ .mouse = .{ .double = 9 }, .motion = 60000, .accent = .green, .trial = .{ .name = \"A\", .scale = 1 } }");
    try t.expect(b.again());
    try t.expect(b.now.mouse.double == 200 and b.now.motion == 1000 and b.now.accent == .green and b.now.panel.side == .dock and b.now.trial.?.scale == 75);
    try room.write(".{ .accent = .green, ");
    try t.expect(!b.again());
    try t.expect(b.now.accent == .green and b.now.motion == 1000);
    // One that nobody can read is put aside, and what was chosen before stays with what is chosen now.
    next = b.now;
    next.pins = &.{"one"};
    b.set(next);
    try t.expect(b.now.accent == .green and b.now.motion == 1000 and b.now.pins.len == 1);
    try room.expect(choices.file_name ++ ".broken", &.{".{ .accent = .green, "}, &.{});
    // A word this version doesn't know costs only itself, and stays.
    try room.write(".{ .accent = .violet, .motion = 200 }");
    try t.expect(b.again());
    try t.expect(b.now.accent == (Trial{}).accent and b.now.motion == 200);
}

test "without the file nobody has chosen anything" {
    var room: Room = undefined;
    try room.init("ryo-choices-gone");
    defer room.deinit();
    var s = room.store();
    defer s.deinit();
    try t.expect(s.watch() >= 0 and !s.again());
    try room.write(".{ .motion = 200 }");
    try t.expect(s.again());
    try sys.unlink((try room.at(choices.file_name)).z());
    var fds = [_]linux.pollfd{.{ .fd = s.watch(), .events = linux.POLL.IN, .revents = 0 }};
    try sys.poll(&fds, 0);
    try t.expect(fds[0].revents != 0);
    try t.expect(s.again());
    try t.expectEqual(130, s.now.motion);
}

test "what nobody chose isn't written, and what a newer version wrote stays" {
    var room: Room = undefined;
    try room.init("ryo-choices-only");
    defer room.deinit();
    var s = room.store();
    defer s.deinit();
    var next = s.now;
    next.pins = &.{"folio"};
    s.set(next);
    // The window program's design has a pace of its own, which counts as long as nobody chose one.
    try room.expect(choices.file_name, &.{"folio"}, &.{ "layout", "motion" });
    try room.write(".{ .tomorrow = .{ .x = 3 }, .accent = .violet, .displays = .{.{ .name = \"A\", .scale = 65530 }} }");
    try t.expect(s.again());
    try t.expectEqual(200, s.now.displays[0].scale);
    next = s.now;
    next.keyboard.layout = "de";
    s.set(next);
    try room.expect(choices.file_name, &.{ ".tomorrow = .{ .x = 3 }", ".accent = .violet", "\"de\"" }, &.{});
}

test "two programs change different things, and nothing is lost" {
    var room: Room = undefined;
    try room.init("ryo-choices-two");
    defer room.deinit();
    var panel = room.store();
    defer panel.deinit();
    var settings = room.store();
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
    try t.expect(text.same(Trial, settings.now, panel.now));
}

test "many write at the same time" {
    var room: Room = undefined;
    try room.init("ryo-choices-many");
    defer room.deinit();
    const Writer = struct {
        fn mouse(r: *const Room) void {
            var s = r.store();
            defer s.deinit();
            for (1..41) |i| {
                var n = s.now;
                n.mouse.speed = @intCast(i);
                s.set(n);
            }
        }
        fn keys(r: *const Room) void {
            var s = r.store();
            defer s.deinit();
            for (11..51) |i| {
                var n = s.now;
                n.keyboard.rate = @intCast(i);
                s.set(n);
            }
        }
    };
    const one = try std.Thread.spawn(.{}, Writer.mouse, .{&room});
    const two = try std.Thread.spawn(.{}, Writer.keys, .{&room});
    one.join();
    two.join();
    var s = room.store();
    defer s.deinit();
    try t.expect(s.now.mouse.speed == 40 and s.now.keyboard.rate == 50);
}
