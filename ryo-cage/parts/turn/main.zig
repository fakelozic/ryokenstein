//! ryo-turn FROM TO [USED…]: copies the next picture of the folder FROM into TO as a wallpaper, and says what it is called there. The
//! copies in TO from before go, but for the USED ones. See turn.zig. The panel starts it when it is time.
//!
//! It is a program of its own: it reads pictures from anywhere, and a broken one may cost this program and nothing else.
//! What it needs to do so, often two hundred megabytes, is gone again after a moment.

const std = @import("std");
const zui = @import("zui");
const turn = @import("turn");
const sys = zui.os.sys;
const linux = std.os.linux;

pub const std_options: std.Options = .{ .enable_segfault_handler = false, .allow_stack_tracing = false };

pub fn main(init: std.process.Init.Minimal) u8 {
    return run(init) catch |e| {
        var b: [200]u8 = undefined;
        sys.writeAll(2, std.fmt.bufPrint(&b, "ryo-turn: {s}\n", .{@errorName(e)}) catch return 1) catch {};
        return 1;
    };
}

fn run(init: std.process.Init.Minimal) !u8 {
    // Whatever else the computer does comes first.
    _ = linux.syscall3(.setpriority, 0, 0, 10);
    var arena: std.heap.ArenaAllocator = .init(std.heap.page_allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var words = init.args.iterate();
    _ = words.skip();
    const from = words.next() orelse return usage();
    const to = words.next() orelse return usage();
    var used: std.ArrayList([]const u8) = .empty;
    while (words.next()) |w| try used.append(a, w);
    if (from.len == 0 or to.len == 0 or from[0] != '/' or to[0] != '/') return usage();
    const name = try turn.next(std.heap.page_allocator, a, try .from(from), try .from(to), used.items);
    try sys.writeAll(1, try a.print("{s}\n", .{name}));
    return 0;
}
fn usage() u8 {
    sys.writeAll(2, "usage: ryo-turn FROM TO [USED...]   (two folders, each from / on)\n") catch {};
    return 2;
}
