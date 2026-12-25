//! What finds a sound in the theme, reads it and plays it: libcanberra, as in GNOME, KDE and Cinnamon. It plays through
//! PipeWire (or PulseAudio) as an event, so it isn't in the list of apps that play something.

const std = @import("std");
const zui = @import("zui");
const Play = @import("words.zig").Play;
const sys = zui.os.sys;

const Ptr = *anyopaque;
const Word = [*:0]const u8;
const Ended = *const fn (?Ptr, u32, c_int, ?Ptr) callconv(.c) void;

const Api = struct {
    ca_context_create: *const fn (*?Ptr) callconv(.c) c_int,
    ca_context_destroy: *const fn (Ptr) callconv(.c) c_int,
    ca_context_set_driver: *const fn (Ptr, ?Word) callconv(.c) c_int,
    ca_context_play_full: *const fn (Ptr, u32, Ptr, ?Ended, ?Ptr) callconv(.c) c_int,
    ca_context_cancel: *const fn (Ptr, u32) callconv(.c) c_int,
    ca_proplist_create: *const fn (*?Ptr) callconv(.c) c_int,
    ca_proplist_destroy: *const fn (Ptr) callconv(.c) c_int,
    ca_proplist_sets: *const fn (Ptr, Word, Word) callconv(.c) c_int,
};
const lib = zui.os.Library(Api, "libcanberra.so.0");

extern "c" fn unsetenv(name: Word) c_int;
extern "c" fn alarm(seconds: c_uint) c_uint;

pub const Canberra = struct {
    /// Null: this computer has no library for it, and so no sounds.
    api: ?*const Api,
    context: ?Ptr = null,
    bell: zui.os.sync.Bell,
    /// Readable when one ended.
    fd: sys.fd_t,
    /// Which ones, a bit for each. Its thread says so.
    ones: std.atomic.Value(u32) = .init(0),
    env: sys.Environ,

    /// It keeps its address from the first `play` on.
    pub fn init(env: sys.Environ) sys.Error!Canberra {
        const bell: zui.os.sync.Bell = try .open();
        // The library behind it would ask an X server where the sound server is, and that would start one only for this.
        _ = unsetenv("DISPLAY");
        return .{ .api = lib.get() catch null, .bell = bell, .fd = bell.fd, .env = env };
    }
    pub fn deinit(c: *Canberra) void {
        c.hangUp();
        c.bell.close();
    }

    pub fn play(c: *Canberra, n: usize, what: *const Play) bool {
        // To connect, it waits for the sound server, however long. One that hangs costs us this process, and the next
        // sound begins a new one.
        _ = alarm(5);
        defer _ = alarm(0);
        const a = c.api orelse return false;
        const context = c.context orelse c.call() orelse return false;
        var list: ?Ptr = null;
        if (a.ca_proplist_create(&list) != 0) return false;
        const p = list orelse return false;
        defer _ = a.ca_proplist_destroy(p);
        set(a, p, "application.name", "RyOS");
        if (what.theme.len > 0) set(a, p, "canberra.xdg-theme.name", what.theme.slice());
        if (what.file.len > 0) {
            set(a, p, "media.filename", what.file.slice());
            set(a, p, "media.name", std.fs.path.basename(what.file.slice()));
        } else {
            set(a, p, "event.id", what.name.slice());
            set(a, p, "media.name", what.name.slice());
        }
        var loud: [16]u8 = undefined;
        // Always said, and only for this one: the sound server keeps the loudness of the last event, and gives it to every
        // app's next one that says nothing.
        set(a, p, "canberra.volume", std.fmt.bufPrint(&loud, "{d:.2}", .{decibels(what.loud)}) catch "0");
        set(a, p, "state.restore-props", "false");
        return a.ca_context_play_full(context, @intCast(n), p, onEnd, c) == 0;
    }
    fn set(a: *const Api, p: Ptr, key: Word, value: []const u8) void {
        var buf: [1100]u8 = undefined;
        if (value.len >= buf.len) return;
        @memcpy(buf[0..value.len], value);
        buf[value.len] = 0;
        _ = a.ca_proplist_sets(p, key, buf[0..value.len :0].ptr);
    }

    /// The sound server's own scale, so half of this slider sounds like half of any other.
    fn decibels(loud: u8) f32 {
        return 60 * @log10(@as(f32, @floatFromInt(@max(1, loud))) / 100);
    }

    fn call(c: *Canberra) ?Ptr {
        const a = c.api orelse return null;
        var made: ?Ptr = null;
        if (a.ca_context_create(&made) != 0) return null;
        const context = made orelse return null;
        // Without a sound server it would take the sound card for itself, and the server that comes then finds it taken.
        if (c.env.get("CANBERRA_DRIVER") == null) _ = a.ca_context_set_driver(context, "pulse");
        c.context = context;
        return context;
    }
    fn hangUp(c: *Canberra) void {
        if (c.context) |x| _ = c.api.?.ca_context_destroy(x);
        c.context = null;
    }

    pub fn stop(c: *Canberra, n: usize) void {
        // It says of this one too that it ended, before this call is over. The place may be another's by the next look.
        if (c.context) |x| _ = c.api.?.ca_context_cancel(x, @intCast(n));
        _ = c.ones.fetchAnd(~(@as(u32, 1) << @intCast(n)), .acq_rel);
    }
    pub fn over(c: *Canberra) u32 {
        _ = c.bell.take();
        return c.ones.swap(0, .acquire);
    }
    /// On the library's own thread: nothing of it may be called here.
    fn onEnd(_: ?Ptr, n: u32, _: c_int, data: ?Ptr) callconv(.c) void {
        const c: *Canberra = @ptrCast(@alignCast(data.?));
        if (n < 32) _ = c.ones.fetchOr(@as(u32, 1) << @intCast(n), .release);
        c.bell.ring();
    }
};

test "how loud, in the words of the library" {
    try std.testing.expectEqual(0, Canberra.decibels(100));
    try std.testing.expectApproxEqAbs(-18.06, Canberra.decibels(50), 0.01);
    try std.testing.expectApproxEqAbs(-120, Canberra.decibels(1), 0.01);
}
