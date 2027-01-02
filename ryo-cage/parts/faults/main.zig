//! ryo-faults: what broke in the last month, and when.

const std = @import("std");
const zui = @import("zui");
const faults = @import("faults");
const sys = zui.os.sys;

pub const std_options: std.Options = .{ .enable_segfault_handler = false, .allow_stack_tracing = false };

pub fn main(init: std.process.Init) u8 {
    const a = init.arena.allocator();
    const args = init.minimal.args.toSlice(a) catch return no("out of memory");
    const todo = faults.arguments(args[@min(1, args.len)..]) orelse {
        std.debug.print("{s}", .{faults.usage});
        return 2;
    };
    if (todo == .help) {
        sys.writeAll(1, faults.usage) catch return 1;
        return 0;
    }
    return run(init, a, todo) catch |err| no(switch (err) {
        error.FileNotFound => "there is no journalctl, so there is no log to read.",
        error.LogClosed => "the log can't be read. Is this person in the group wheel or systemd-journal?",
        error.OutOfMemory => "out of memory",
        else => @errorName(err),
    });
}

fn run(init: std.process.Init, a: std.mem.Allocator, todo: faults.Todo) !u8 {
    const io = init.io;
    const text = std.Io.Dir.cwd().readFileAlloc(io, faults.ours_file, a, .limited(64 << 10)) catch "";
    const ours = try faults.names(a, text);
    var child = try std.process.spawn(io, .{ .argv = try faults.question(a, ours), .stdin = .ignore, .stdout = .pipe });
    defer child.kill(io);
    const now: i64 = @intCast(sys.wallNs() / std.time.ns_per_us);
    var s: faults.Sum = .{ .a = a, .now = now, .ours = ours };
    var line_arena: std.heap.ArenaAllocator = .init(init.gpa);
    defer line_arena.deinit();
    var reader = child.stdout.?.reader(io, try a.alloc(u8, faults.longest_line));
    try faults.take(&reader.interface, &line_arena, &s);
    if (!(try child.wait(io)).success()) return error.LogClosed;
    var out: std.Io.Writer.Allocating = .init(a);
    const from = now - faults.words.days * std.time.us_per_day;
    switch (todo) {
        .help => unreachable,
        .lines => try faults.lines(&out.writer, &s, from),
        .people => |only| try faults.people(&out.writer, &s, from, only),
    }
    try sys.writeAll(1, out.written());
    return 0;
}

fn no(text: []const u8) u8 {
    std.debug.print("ryo-faults: {s}\n", .{text});
    return 1;
}
