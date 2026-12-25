//! PipeWire, as far as we need it: pipe.c does the talking.

pub const planes = 4;

pub const Memory = extern struct {
    planes: u32,
    /// How much it is. For memory in the card nobody but the card knows; some look at it all the same.
    size: u32,
    fds: [planes]i32,
    offsets: [planes]u32,
    strides: [planes]u32,
};

pub const Rect = extern struct { x: i32, y: i32, w: i32, h: i32 };

/// The mouse pointer, for those who draw it themselves.
pub const Arrow = extern struct {
    over: bool,
    x: i32,
    y: i32,
    tip_x: i32,
    tip_y: i32,
    w: u32,
    h: u32,
    pixels: [*]const u32,
};

pub const Calls = extern struct {
    ready: *const fn (?*anyopaque, node: u32, serial: u64) callconv(.c) void,
    watched: *const fn (?*anyopaque, bool) callconv(.c) void,
    agreed: *const fn (?*anyopaque, w: u32, h: u32, modifiers: ?[*]const u64, count: u32, settled: bool, most_num: u32, most_denom: u32) callconv(.c) void,
    make: *const fn (?*anyopaque, card: bool, *Memory) callconv(.c) ?*anyopaque,
    drop: *const fn (?*anyopaque, buffer: ?*anyopaque) callconv(.c) void,
    broken: *const fn (?*anyopaque, why: ?[*:0]const u8) callconv(.c) void,
};

pub const Pipe = opaque {
    extern fn ryo_pipe_open(calls: *const Calls, who: ?*anyopaque, title: [*:0]const u8) ?*Pipe;
    extern fn ryo_pipe_close(q: *Pipe) void;
    extern fn ryo_pipe_fd(q: *Pipe) i32;
    extern fn ryo_pipe_turn(q: *Pipe) void;
    extern fn ryo_pipe_offer(q: *Pipe, w: u32, h: u32, mhz: u32, one: ?*const u64, modifiers: ?[*]const u64, count: u32) bool;
    extern fn ryo_pipe_agree(q: *Pipe, w: u32, h: u32, planes: u32, arrow: bool) bool;
    extern fn ryo_pipe_take(q: *Pipe) ?*anyopaque;
    extern fn ryo_pipe_show(q: *Pipe, buffer: *anyopaque, at: u64, news: ?[*]const Rect, count: u32, arrow: ?*const Arrow) void;
    extern fn ryo_pipe_put_back(q: *Pipe, buffer: *anyopaque) void;

    pub const open = ryo_pipe_open;
    pub const close = ryo_pipe_close;
    pub const fd = ryo_pipe_fd;
    pub const turn = ryo_pipe_turn;
    pub const offer = ryo_pipe_offer;
    pub const agree = ryo_pipe_agree;
    pub const take = ryo_pipe_take;
    pub const show = ryo_pipe_show;
    pub const putBack = ryo_pipe_put_back;
};
