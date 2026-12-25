//! Draws the lock screen into a folder (lock/scenes.zig): `zig build lock-shots -- DIR [name…]`.

const std = @import("std");

pub fn main(init: std.process.Init) !void {
    const args = try init.minimal.args.toSlice(init.arena.allocator());
    try @import("lock/scenes.zig").shots(init.gpa, init.io, .of(init.minimal.environ), args);
}
