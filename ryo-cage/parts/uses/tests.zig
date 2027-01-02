//! With a folder for /dev in which a camera is a file, and programs that really open it.

const std = @import("std");
const zui = @import("zui");
const words = @import("words.zig");
const uses = @import("uses.zig");
const Process = @import("apps").who.Process;
const List = @import("list.zig").List;
const sys = zui.os.sys;
const linux = std.os.linux;
const private_file = zui.os.private_file;
const t = std.testing;
const ms = std.time.ns_per_ms;

pub const Stage = struct {
    home: sys.Path,
    dev: sys.Path,
    places: uses.Places,
    part: uses.Part,
    client: uses.Client,
    now: u64 = std.time.ns_per_s,
    /// What the guest heard last, and how often everything was said.
    list: [words.most]words.One = undefined,
    len: usize = 0,
    heard: usize = 0,
    next: usize = 0,

    pub fn init(s: *Stage, gpa: std.mem.Allocator) !void {
        s.* = .{ .home = try private_file.testing_dir.make("uses"), .dev = undefined, .places = undefined, .part = undefined, .client = undefined };
        s.dev = try .join(&.{ s.home.slice(), "dev" });
        try sys.makePath(s.dev.slice(), 0o700);
        s.places = .{ .dev = s.dev.slice(), .file = try .join(&.{ s.home.slice(), "state", "uses" }), .pipes = try .join(&.{ s.home.slice(), "pipes" }) };
        try s.begin(gpa);
    }
    pub fn begin(s: *Stage, gpa: std.mem.Allocator) !void {
        s.part = try .init(gpa, try .closed(gpa, uses.name), s.places);
        s.client = try .init(gpa, .empty, null);
        const pair = try sys.socketPair();
        _ = s.part.server.bring(pair[0]).?;
        s.client.bring(pair[1]);
    }
    pub fn end(s: *Stage) void {
        s.client.deinit();
        s.part.deinit();
    }
    pub fn deinit(s: *Stage) void {
        s.end();
        private_file.testing_dir.removeTree(s.home.slice()) catch {};
    }
    pub fn camera(s: *Stage, name: []const u8) !sys.Path {
        const at: sys.Path = try .join(&.{ s.dev.slice(), name });
        sys.close(try sys.open(at.z(), .{ .ACCMODE = .WRONLY, .CREAT = true }, 0o600));
        return at;
    }
    /// The seconds on the wall are those of the clock, for reading it easily.
    pub fn after(s: *Stage, much: u64) void {
        // What the kernel said belongs to the moment before.
        s.turn();
        s.now += much * ms;
        s.turn();
    }
    pub fn turn(s: *Stage) void {
        for (0..3) |_| {
            s.part.turn(s.now, @intCast(s.now / std.time.ns_per_s));
            s.part.server.flush();
            while (s.client.next(s.now)) |e| switch (e) {
                .said => |said| switch (said) {
                    .one => |o| {
                        s.list[s.next] = o;
                        s.next += 1;
                    },
                    .done => {
                        s.len = s.next;
                        s.next = 0;
                        s.heard += 1;
                    },
                },
                else => {},
            };
        }
    }
    pub fn one(s: *Stage) !words.One {
        try t.expectEqual(1, s.len);
        return s.list[0];
    }
};

test "an app that takes a camera by itself is told while it does, and kept after" {
    var s: Stage = undefined;
    try s.init(t.allocator);
    defer s.deinit();
    s.turn();
    try t.expect(s.heard == 1 and s.len == 0);
    // Plugged in later than we began.
    const cam = try s.camera("video0");
    s.after(0);

    const f = try std.Io.Dir.cwd().openFile(t.io, cam.slice(), .{});
    var app = try std.process.spawn(t.io, .{ .argv = &.{ "sleep", "60" }, .stdin = .{ .file = f } });
    f.close(t.io);
    defer app.kill(t.io);
    s.after(500);
    // Not yet: it could only be looking which there are.
    try t.expectEqual(0, s.len);
    s.after(600);
    var o = try s.one();
    try t.expect(o.now and o.direct and o.device == .camera and o.last == 2);
    const p: Process = .look(@intCast(app.id.?));
    try t.expectEqualStrings(if (p.group.len > 0 and (p.sandboxed or !p.typed)) p.group.slice() else "sleep", o.app.slice());
    // Nothing is written, and nothing is looked for, as long as it goes on.
    const looks = s.part.looks;
    s.after(60_000);
    try t.expect(s.part.looks == looks);
    try t.expectError(error.NotFound, sys.stat(s.places.file.?.z(), false));

    app.kill(t.io);
    s.after(100);
    o = try s.one();
    try t.expect(!o.now and o.last == 62);
    // It is there again after a restart.
    s.end();
    s.heard = 0;
    try s.begin(t.allocator);
    s.turn();
    o = try s.one();
    try t.expect(!o.now and o.direct and o.last == 62);
}

test "who only looks which cameras there are isn't told" {
    var s: Stage = undefined;
    try s.init(t.allocator);
    defer s.deinit();
    const a = try s.camera("video0");
    const b = try s.camera("video1");
    _ = try s.camera("vcs1");
    s.after(0);
    try t.expectEqual(2, s.part.count);
    for (0..20) |_| for ([_]sys.Path{ a, b }) |cam| {
        sys.close(try sys.open(cam.z(), .{}, 0));
        s.after(30);
    };
    s.after(5_000);
    try t.expectEqual(0, s.len);
    // And it was looked for a few times at most, not each time.
    try t.expect(s.part.looks <= 2);
    // One that is taken out is forgotten.
    try sys.unlink(a.z());
    s.after(100);
    try t.expectEqual(1, s.part.count);
}

test "when the session ends, what is in use was used until then" {
    var s: Stage = undefined;
    try s.init(t.allocator);
    const cam = try s.camera("video0");
    s.after(0);
    const fd = try sys.open(cam.z(), .{}, 0);
    defer sys.close(fd);
    s.after(1_100);
    try t.expect((try s.one()).now);
    s.end();
    const text = try private_file.readAlloc(t.allocator, s.places.file.?.z(), 1000, null);
    defer t.allocator.free(text);
    var l: List = .{};
    l.read(text);
    try t.expect(l.len == 1 and l.items()[0].last > 1_700_000_000);
    private_file.testing_dir.removeTree(s.home.slice()) catch {};
}

test "what WirePlumber knows is told as it writes it, and nonsense isn't" {
    var s: Stage = undefined;
    try s.init(t.allocator);
    defer s.deinit();
    s.turn();
    const at: sys.Path = try .join(&.{ s.places.pipes.?.slice(), "ryo-uses" });
    try private_file.replace(at.slice(), "[ryo-uses]\nmicrophone/brave=now 50\n");
    s.after(0);
    var o = try s.one();
    try t.expect(o.now and !o.direct and o.device == .microphone and o.last == 50);
    try private_file.replace(at.slice(), "[ryo-uses]\nmicrophone/brave=90\n");
    s.after(0);
    o = try s.one();
    try t.expect(!o.now and o.last == 90);
    // Another of its files is none of ours.
    const heard = s.heard;
    const other: sys.Path = try .join(&.{ s.places.pipes.?.slice(), "default-nodes" });
    try private_file.replace(other.slice(), "x=y\n");
    s.after(0);
    try t.expectEqual(heard, s.heard);
    const much = try t.allocator.alloc(u8, 1 << 20);
    defer t.allocator.free(much);
    @memset(much, 'a');
    try private_file.replace(at.slice(), much);
    s.after(0);
    try t.expectEqual(90, (try s.one()).last);
    try private_file.replace(at.slice(), "\x00\xff[[[=\nmicrophone/=now\n");
    s.after(0);
    try t.expectEqual(0, s.len);
}
