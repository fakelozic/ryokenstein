//! What apps may see and hear, who did, and which files are remembered. Nothing of it is decided or kept here: who used what
//! says the part `uses`, what an app may is in the store every desktop has for that (rights.zig), and cameras as a whole
//! are turned off by RyOS, as root (os/files/usr/lib/ryo/camera there).

const std = @import("std");
const zui = @import("zui");
const uses = @import("uses");
const rights = @import("rights.zig");
const Job = @import("../job.zig").Job;
const sys = zui.os.sys;
const linux = std.os.linux;
const Allocator = std.mem.Allocator;
const eql = std.mem.eql;

pub const Device = uses.Device;
pub const everyone = rights.everyone;

const helper = "/usr/lib/ryo/camera";
/// It is there while cameras are off.
const off_rule = "/etc/udev/rules.d/72-ryo-camera.rules";

/// An app in the list of a device.
pub const App = struct {
    /// As the store calls it.
    key: []const u8,
    may: bool,
    /// It took the camera straight from Linux, and nothing but turning off all cameras keeps it from that.
    direct: bool = false,
    now: bool = false,
    /// Null: it isn't known to have used it.
    last: ?i64 = null,

    fn before(_: void, a: App, b: App) bool {
        if (a.now != b.now) return a.now;
        if (a.last != b.last) return (a.last orelse -1) > (b.last orelse -1);
        return std.mem.lessThan(u8, a.key, b.key);
    }
};

pub const Privacy = struct {
    rights: rights.Rights,
    /// Null in tests.
    line: ?*uses.Client = null,
    used: [uses.most]uses.One = undefined,
    used_count: usize = 0,
    coming: [uses.most]uses.One = undefined,
    came: usize = 0,
    /// Null: they can't be turned off as a whole here.
    cameras: ?bool = null,
    job: Job = .{},

    pub fn deinit(p: *Privacy, gpa: Allocator) void {
        p.rights.deinit();
        p.job.deinit(gpa);
    }
    /// Somebody looks at the page.
    pub fn look(p: *Privacy, env: sys.Environ) void {
        p.rights.start(env);
        p.lookAtCameras();
    }
    fn lookAtCameras(p: *Privacy) void {
        const can = linux.errno(linux.access(helper, linux.X_OK)) == .SUCCESS;
        p.cameras = if (can) linux.errno(linux.access(off_rule, linux.F_OK)) != .SUCCESS else null;
    }

    /// True: there is something else to show.
    pub fn take(p: *Privacy, now: u64) bool {
        const l = p.line orelse return false;
        var any = false;
        while (l.next(now)) |e| switch (e) {
            .began, .ended => p.came = 0,
            .said => |said| any = p.hear(said) or any,
        };
        return any;
    }
    pub fn hear(p: *Privacy, said: uses.Said) bool {
        switch (said) {
            .one => |o| if (p.came < p.coming.len) {
                p.coming[p.came] = o;
                p.came += 1;
            },
            .done => {
                p.used = p.coming;
                p.used_count = p.came;
                p.came = 0;
                return true;
            },
        }
        return false;
    }

    /// Every app that used it or that somebody decided about: who uses it now, then who did last. In `a`.
    pub fn apps(p: *const Privacy, a: Allocator, device: Device) ![]const App {
        var out: std.ArrayList(App) = .empty;
        for (p.used[0..p.used_count]) |*o| {
            if (o.device != device) continue;
            const one: App = .{ .key = o.app.slice(), .may = p.rights.of(device, o.app.slice()) orelse true, .direct = o.direct, .now = o.now, .last = o.last };
            // It did both: then what it does by itself is what counts.
            for (out.items) |*x| {
                if (!eql(u8, x.key, one.key)) continue;
                x.direct = x.direct or one.direct;
                x.now = x.now or one.now;
                x.last = @max(x.last.?, one.last.?);
                break;
            } else try out.append(a, one);
        }
        for (p.rights.all[0..p.rights.count]) |*r| {
            if (r.device != device or eql(u8, r.app.slice(), everyone) or r.app.len == 0) continue;
            for (out.items) |*x| {
                if (eql(u8, x.key, r.app.slice())) break;
            } else try out.append(a, .{ .key = r.app.slice(), .may = r.may });
        }
        std.mem.sort(App, out.items, {}, App.before);
        return out.items;
    }
    /// Each app that may record the screen without asking, once.
    pub fn films(p: *const Privacy, a: Allocator) ![]const []const u8 {
        var out: std.ArrayList([]const u8) = .empty;
        for (p.rights.films[0..p.rights.film_count]) |*f| {
            for (out.items) |x| {
                if (eql(u8, x, f.app.slice())) break;
            } else try out.append(a, f.app.slice());
        }
        return out.items;
    }
    /// Whether apps get anything from it at all.
    pub fn on(p: *const Privacy, device: Device) bool {
        return switch (device) {
            .camera => p.cameras orelse true,
            .microphone => p.rights.of(.microphone, everyone) orelse true,
        };
    }

    /// For every app. False: it can't be done.
    pub fn setAll(p: *Privacy, env: sys.Environ, live: bool, device: Device, to: bool) bool {
        switch (device) {
            .microphone => p.rights.set(.microphone, everyone, to),
            .camera => {
                if (p.cameras == null or p.job.runs()) return false;
                // systemd does it as root, and polkit asks for the password where one is needed: that window is ours too.
                if (live and !p.job.start(env, &.{ "systemctl", "start", if (to) "ryo-camera@on.service" else "ryo-camera@off.service" }, "")) return false;
                p.cameras = to;
            },
        }
        return true;
    }
    /// True: it is known now whether cameras are on.
    pub fn step(p: *Privacy, gpa: Allocator) bool {
        // Whatever it said: the rule is there or not.
        _ = p.job.step(gpa) orelse return false;
        p.lookAtCameras();
        return true;
    }
};

const t = std.testing;

test "the list of a device: who uses it first, and who was decided about without ever using it last" {
    var p: Privacy = .{ .rights = .{ .gpa = t.allocator } };
    defer p.deinit(t.allocator);
    var arena: std.heap.ArenaAllocator = .init(t.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    for ([_]uses.One{
        .{ .device = .camera, .app = .of("obs"), .last = 50 },
        .{ .device = .camera, .app = .of("obs"), .last = 70, .direct = true },
        .{ .device = .camera, .app = .of("call"), .last = 20, .now = true },
        .{ .device = .microphone, .app = .of("brave"), .last = 90 },
    }) |o| try t.expect(!p.hear(.{ .one = o }));
    try t.expectEqual(0, (try p.apps(a, .camera)).len);
    try t.expect(p.hear(.done));
    p.rights.pretend(&.{
        .{ .device = .camera, .app = .of("call"), .may = false },
        .{ .device = .camera, .app = .of("never"), .may = false },
        .{ .device = .microphone, .app = .of("*"), .may = false },
    }, &.{ "obs", "call", "obs" });
    const all = try p.apps(a, .camera);
    try t.expectEqual(3, all.len);
    try t.expectEqualDeep(App{ .key = "call", .may = false, .now = true, .last = 20 }, all[0]);
    try t.expectEqualDeep(App{ .key = "obs", .may = true, .direct = true, .last = 70 }, all[1]);
    try t.expectEqualDeep(App{ .key = "never", .may = false }, all[2]);
    try t.expectEqual(1, (try p.apps(a, .microphone)).len);
    try t.expect(!p.on(.microphone) and p.on(.camera));
    try t.expectEqual(2, (try p.films(a)).len);
    _ = p.setAll(.empty, false, .microphone, true);
    try t.expect(p.on(.microphone) and !p.setAll(.empty, false, .camera, false));
}
