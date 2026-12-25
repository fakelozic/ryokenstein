//! What asking for a sound costs, and the part's turn. `zig build bench-chime -Doptimize=safe`

const std = @import("std");
const zui = @import("zui");
const line = @import("line");
const chime = @import("chime");
const sys = zui.os.sys;

const Silent = struct {
    began: usize = 0,
    ended: u32 = 0,
    pub fn play(p: *Silent, n: usize, _: *const chime.Play) bool {
        p.began += 1;
        p.ended |= @as(u32, 1) << @intCast(n);
        return true;
    }
    pub fn stop(_: *Silent, _: usize) void {}
    pub fn over(p: *Silent) u32 {
        defer p.ended = 0;
        return p.ended;
    }
};

pub fn main() !void {
    var room: line.place.Room = undefined;
    try room.init();
    defer room.deinit();
    var player: Silent = .{};
    var part: chime.Part(Silent) = try .init(std.heap.c_allocator, room.env(), &player);
    defer part.deinit();
    const n = 20_000;
    var asking: u64 = 0;
    const began = sys.monoNs();
    for (0..n) |_| {
        const from = sys.monoNs();
        _ = chime.ask(room.env(), .{ .name = .of("message-new-instant"), .theme = .of("ryos") });
        asking += sys.monoNs() - from;
        _ = part.step(sys.monoNs());
        _ = part.step(sys.monoNs());
    }
    std.debug.print("asked for a sound: {d} ns; asked, read and begun: {d} ns ({d} of {d} played)\n", .{ asking / n, (sys.monoNs() - began) / n, player.began, n });
}
