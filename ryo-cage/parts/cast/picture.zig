//! A buffer that a picture goes into: memory in the card, which nobody has to copy, or plain memory.

const std = @import("std");
const zui = @import("zui");
const capture = @import("capture");
const pipe = @import("pipe.zig");
const Behind = @import("behind.zig").Behind;
const sys = zui.os.sys;
const wl = zui.wl;
const p = wl.protocol;
const linux = std.os.linux;

const Dmabuf = capture.zwp_linux_dmabuf_v1;
const Params = capture.zwp_linux_buffer_params_v1;

/// The one kind of pixel everybody knows: XR24 to the card, BGRx to PipeWire, xrgb8888 to Wayland.
pub const fourcc = 0x34325258;

pub const Error = wl.Error || error{NoMemory};

const Device = opaque {};
const Object = opaque {};
extern fn gbm_create_device(fd: c_int) ?*Device;
extern fn gbm_device_destroy(*Device) void;
extern fn gbm_bo_create_with_modifiers2(*Device, w: u32, h: u32, format: u32, modifiers: [*]const u64, count: c_uint, flags: u32) ?*Object;
extern fn gbm_bo_destroy(*Object) void;
extern fn gbm_bo_get_modifier(*Object) u64;
extern fn gbm_bo_get_plane_count(*Object) c_int;
extern fn gbm_bo_get_fd_for_plane(*Object, plane: c_int) c_int;
extern fn gbm_bo_get_stride_for_plane(*Object, plane: c_int) u32;
extern fn gbm_bo_get_offset(*Object, plane: c_int) u32;
/// The card draws into it.
const rendering = 1 << 2;

/// The card that the window program draws with.
pub const Card = struct {
    fd: sys.fd_t,
    device: *Device,

    /// By its number, as the window program says it. Null: we can't use it.
    pub fn open(number: u64) ?Card {
        for (128..192) |i| {
            var buf: [32]u8 = undefined;
            const path = std.fmt.bufPrintSentinel(&buf, "/dev/dri/renderD{d}", .{i}, 0) catch unreachable;
            const fd = sys.open(path.ptr, .{ .ACCMODE = .RDWR }, 0) catch continue;
            if (numberOf(fd) == number) {
                if (gbm_create_device(fd)) |device| return .{ .fd = fd, .device = device };
            }
            sys.close(fd);
        }
        return null;
    }
    pub fn close(c: *Card) void {
        gbm_device_destroy(c.device);
        sys.close(c.fd);
    }
};

fn numberOf(fd: sys.fd_t) ?u64 {
    var st: linux.Statx = undefined;
    if (linux.errno(linux.statx(fd, "", linux.AT.EMPTY_PATH, .{ .TYPE = true }, &st)) != .SUCCESS) return null;
    const major: u64 = st.rdev_major;
    const minor: u64 = st.rdev_minor;
    return (major & 0xfffff000) << 32 | (major & 0xfff) << 8 | (minor & 0xffffff00) << 12 | (minor & 0xff);
}

/// One kind of memory in the card.
pub const Kind = struct { modifier: u64, planes: u32 };

pub const Picture = struct {
    w: u32,
    h: u32,
    memory: pipe.Memory,
    modifier: u64 = 0,
    /// Its `wl_buffer`.
    id: u32 = 0,
    behind: Behind = .{},

    pub fn close(q: *Picture) void {
        // The parts of a picture in the card may be one file, but each has a number of its own.
        for (q.memory.fds[0..q.memory.planes]) |fd| sys.close(fd);
        q.memory.planes = 0;
    }

    /// The card takes the kind it likes best of these.
    pub fn inCard(card: *const Card, w: u32, h: u32, modifiers: []const u64) error{NoMemory}!Picture {
        const bo = gbm_bo_create_with_modifiers2(card.device, w, h, fourcc, modifiers.ptr, @intCast(modifiers.len), rendering) orelse return error.NoMemory;
        defer gbm_bo_destroy(bo);
        const planes = gbm_bo_get_plane_count(bo);
        if (planes < 1 or planes > pipe.planes) return error.NoMemory;
        var q: Picture = .{ .w = w, .h = h, .modifier = gbm_bo_get_modifier(bo), .memory = std.mem.zeroes(pipe.Memory) };
        errdefer q.close();
        for (0..@intCast(planes)) |i| {
            const plane: c_int = @intCast(i);
            const fd = gbm_bo_get_fd_for_plane(bo, plane);
            if (fd < 0) return error.NoMemory;
            q.memory.fds[i] = fd;
            q.memory.planes += 1;
            q.memory.offsets[i] = gbm_bo_get_offset(bo, plane);
            q.memory.strides[i] = gbm_bo_get_stride_for_plane(bo, plane);
        }
        q.memory.size = q.memory.strides[0] *| h;
        return q;
    }

    pub fn inMemory(w: u32, h: u32) error{NoMemory}!Picture {
        const size = @as(u64, w) * h * 4;
        if (size == 0 or size > std.math.maxInt(i32)) return error.NoMemory;
        var q: Picture = .{ .w = w, .h = h, .memory = std.mem.zeroes(pipe.Memory) };
        const fd = sys.sharedMemory("ryo-cast", @intCast(size)) catch return error.NoMemory;
        q.memory.planes = 1;
        q.memory.fds[0] = fd;
        q.memory.strides[0] = w * 4;
        q.memory.size = @intCast(size);
        return q;
    }

    /// Tells the window program of memory in the card. It answers whether it can draw there.
    pub fn ask(q: *const Picture, c: *wl.Conn, dmabuf: u32) Error!u32 {
        const params = try q.described(c, dmabuf);
        try Params.create(c, params, @intCast(q.w), @intCast(q.h), fourcc, 0);
        return params;
    }

    fn described(q: *const Picture, c: *wl.Conn, dmabuf: u32) Error!u32 {
        const params = try Dmabuf.create_params(c, dmabuf);
        const m = &q.memory;
        for (m.fds[0..m.planes], m.offsets[0..m.planes], m.strides[0..m.planes], 0..) |fd, offset, stride, i| {
            try Params.add(c, params, try copyOf(fd), @intCast(i), offset, stride, @truncate(q.modifier >> 32), @truncate(q.modifier));
        }
        return params;
    }

    /// Makes its `wl_buffer`.
    pub fn show(q: *Picture, c: *wl.Conn, dmabuf: u32, shm: u32, card: bool) Error!void {
        const w: i32 = @intCast(q.w);
        const h: i32 = @intCast(q.h);
        if (card) {
            const params = try q.described(c, dmabuf);
            q.id = try Params.create_immed(c, params, w, h, fourcc, 0);
            try Params.destroy(c, params);
        } else {
            const pool = try p.wl_shm.create_pool(c, shm, try copyOf(q.memory.fds[0]), @intCast(q.memory.size));
            q.id = try p.wl_shm_pool.create_buffer(c, pool, 0, w, h, @intCast(q.memory.strides[0]), p.wl_shm.Format.xrgb8888);
            try p.wl_shm_pool.destroy(c, pool);
        }
    }
};

/// What is sent is closed after that.
fn copyOf(fd: sys.fd_t) Error!wl.Fd {
    const rc = linux.fcntl(fd, linux.F.DUPFD_CLOEXEC, 3);
    return @fromBackingInt(@as(i32, @intCast(sys.check(rc) catch return error.NoMemory)));
}
