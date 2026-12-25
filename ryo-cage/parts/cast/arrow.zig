//! The mouse pointer by itself, for those who watch and draw it over the film themselves, as browsers do: where it is,
//! and what it looks like. The window program says the first and draws the second into a small buffer of ours whenever
//! it changes.

const std = @import("std");
const zui = @import("zui");
const capture = @import("capture");
const pipe = @import("pipe.zig");
const sys = zui.os.sys;
const wl = zui.wl;
const p = wl.protocol;
const linux = std.os.linux;
const Allocator = std.mem.Allocator;

const Manager = capture.ext_image_copy_capture_manager_v1;
const Session = capture.ext_image_copy_capture_session_v1;
const Frame = capture.ext_image_copy_capture_frame_v1;
const Alone = capture.ext_image_copy_capture_cursor_session_v1;

pub const Error = wl.Error || error{NoMemory};
/// Nobody's pointer is larger.
const most = 1024;

pub const Arrow = struct {
    id: u32 = 0,
    session: u32 = 0,
    frame: u32 = 0,
    state: enum { none, asked, ready, failed } = .none,
    /// What the window program wants its buffer to be.
    size: [2]u32 = .{ 0, 0 },
    told: bool = false,
    buffer: u32 = 0,
    fd: sys.fd_t = -1,
    made: [2]u32 = .{ 0, 0 },
    /// Where it clicks in the picture that comes next.
    next_tip: [2]i32 = .{ 0, 0 },

    over: bool = false,
    at: [2]i32 = .{ 0, 0 },
    tip: [2]i32 = .{ 0, 0 },
    w: u32 = 0,
    h: u32 = 0,
    pixels: std.ArrayList(u32) = .empty,
    /// Those who watch don't know all of this yet.
    news: bool = false,

    pub fn deinit(a: *Arrow, gpa: Allocator) void {
        a.pixels.deinit(gpa);
        if (a.fd >= 0) sys.close(a.fd);
        a.fd = -1;
    }

    pub fn begin(a: *Arrow, c: *wl.Conn, manager: u32, source: u32, mouse: u32) Error!void {
        a.id = try Manager.create_pointer_cursor_session(c, manager, source, mouse);
        a.session = try Alone.get_capture_session(c, a.id);
        a.told = false;
        a.over = false;
        a.news = true;
    }

    pub fn stop(a: *Arrow, c: *wl.Conn) Error!void {
        if (a.id == 0) return;
        try a.drop(c);
        try Session.destroy(c, a.session);
        try Alone.destroy(c, a.id);
        a.id = 0;
        a.session = 0;
    }

    fn drop(a: *Arrow, c: *wl.Conn) Error!void {
        if (a.frame != 0) try Frame.destroy(c, a.frame);
        a.frame = 0;
        a.state = .none;
    }

    /// Whether this was for us.
    pub fn handle(a: *Arrow, m: wl.Message) wl.Error!bool {
        if (try m.as(Alone)) |e| if (m.id == a.id) switch (e) {
            .enter => a.over = true,
            .leave => {
                a.over = false;
                a.news = true;
            },
            .position => |x| {
                a.at = .{ x.x, x.y };
                a.news = true;
            },
            .hotspot => |x| a.next_tip = .{ x.x, x.y },
        };
        if (try m.as(Session)) |e| if (m.id == a.session) {
            switch (e) {
                .buffer_size => |x| a.size = .{ x.width, x.height },
                .done => a.told = true,
                else => {},
            }
            return true;
        };
        if (try m.as(Frame)) |e| if (m.id == a.frame) {
            switch (e) {
                .ready => a.state = .ready,
                .failed => a.state = .failed,
                else => {},
            }
            return true;
        };
        return false;
    }

    pub fn step(a: *Arrow, c: *wl.Conn, gpa: Allocator, shm: u32) Error!void {
        if (a.id == 0) return;
        switch (a.state) {
            .asked => return,
            .none => {},
            .ready => {
                try a.read(gpa);
                a.tip = a.next_tip;
                a.news = true;
                try a.drop(c);
            },
            // It has another size meanwhile, and that is said.
            .failed => {
                try a.drop(c);
                a.told = false;
            },
        }
        if (!a.told) return;
        if (!std.meta.eql(a.made, a.size)) try a.make(c, shm);
        if (a.buffer == 0) return;
        a.frame = try Session.create_frame(c, a.session);
        try Frame.attach_buffer(c, a.frame, a.buffer);
        try Frame.damage_buffer(c, a.frame, 0, 0, @intCast(a.made[0]), @intCast(a.made[1]));
        try Frame.capture(c, a.frame);
        a.state = .asked;
    }

    fn make(a: *Arrow, c: *wl.Conn, shm: u32) Error!void {
        if (a.buffer != 0) try p.wl_buffer.destroy(c, a.buffer);
        a.buffer = 0;
        if (a.fd >= 0) sys.close(a.fd);
        a.fd = -1;
        a.made = a.size;
        const w, const h = a.size;
        if (w == 0 or h == 0 or w > most or h > most) return;
        a.fd = sys.sharedMemory("ryo-cast pointer", w * h * 4) catch return error.NoMemory;
        const pool = try p.wl_shm.create_pool(c, shm, try copyOf(a.fd), @intCast(w * h * 4));
        a.buffer = try p.wl_shm_pool.create_buffer(c, pool, 0, @intCast(w), @intCast(h), @intCast(w * 4), p.wl_shm.Format.argb8888);
        try p.wl_shm_pool.destroy(c, pool);
    }

    /// A copy: the window program may draw the next one at any time.
    fn read(a: *Arrow, gpa: Allocator) Error!void {
        const w, const h = a.made;
        a.pixels.resize(gpa, w * h) catch return error.NoMemory;
        const bytes = std.mem.sliceAsBytes(a.pixels.items);
        var done: usize = 0;
        while (done < bytes.len) {
            const got = sys.check(linux.pread(a.fd, bytes[done..].ptr, bytes.len - done, @intCast(done))) catch |err| switch (err) {
                error.Interrupted => continue,
                else => return error.NoMemory,
            };
            if (got == 0) return error.NoMemory;
            done += got;
        }
        a.w = w;
        a.h = h;
    }

    /// As it is told to PipeWire.
    pub fn words(a: *const Arrow) pipe.Arrow {
        return .{ .over = a.over and a.pixels.items.len > 0, .x = a.at[0], .y = a.at[1], .tip_x = a.tip[0], .tip_y = a.tip[1], .w = a.w, .h = a.h, .pixels = a.pixels.items.ptr };
    }
};

/// What is sent is closed after that.
pub fn copyOf(fd: sys.fd_t) Error!wl.Fd {
    const rc = linux.fcntl(fd, linux.F.DUPFD_CLOEXEC, 3);
    return @fromBackingInt(@as(i32, @intCast(sys.check(rc) catch return error.NoMemory)));
}
