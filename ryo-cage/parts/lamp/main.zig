//! ryo-lamp: how bright each display is, for whoever asks. It ends when nobody does any more.

const std = @import("std");
const zui = @import("zui");
const lamp = @import("lamp");

pub const std_options: std.Options = .{ .enable_segfault_handler = false, .allow_stack_tracing = false, .signal_stack_size = zui.os.signal_stack_size };

pub fn main(init: std.process.Init.Minimal) !void {
    var wires: lamp.Wires = .{};
    var part: lamp.Part(lamp.Wires) = try .init(std.heap.c_allocator, .of(init.environ), &wires, "");
    defer part.deinit();
    while (part.turn()) {}
}
