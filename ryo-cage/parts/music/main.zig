//! ryo-music: which song is playing, for whoever asks. It ends when nobody does any more.

const std = @import("std");
const zui = @import("zui");
const music = @import("music");
const sys = zui.os.sys;

pub const std_options: std.Options = .{ .enable_segfault_handler = false, .allow_stack_tracing = false, .signal_stack_size = zui.os.signal_stack_size };

var part: music.Part = undefined;

pub fn main(init: std.process.Init.Minimal) !void {
    try part.init(std.heap.c_allocator, .of(init.environ));
    defer part.deinit();
    while (part.turn()) {}
}
