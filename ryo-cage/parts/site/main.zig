//! ryo-site: makes an app of a website, or takes it away. Settings starts it.
//!
//!     ryo-site add youtube.com [BROWSER]     BROWSER: the app that opens links, "brave-browser"
//!     ryo-site remove ryo-site-youtube.com
//!
//! The first line it says is how it went, one word. After "made" come the app's id and its name, a line each.

const std = @import("std");
const zui = @import("zui");
const apps = @import("apps");
const site = @import("site");
const sys = zui.os.sys;

pub const std_options: std.Options = .{ .enable_segfault_handler = false, .allow_stack_tracing = false };

pub fn main(init: std.process.Init.Minimal) u8 {
    zui.os.signals.ignorePipe();
    var arena: std.heap.ArenaAllocator = .init(std.heap.c_allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const args = init.args.toSlice(a) catch return 1;
    const env: sys.Environ = .of(init.environ);
    var out: [1200]u8 = undefined;
    const said = work(a, env, args[@min(1, args.len)..], &out) catch |err| switch (err) {
        error.NoAddress => "address\n",
        error.NoBrowser => "browser\n",
        error.NotThere => "nowhere\n",
        error.Usage => {
            std.debug.print("ryo-site add ADDRESS [BROWSER], or ryo-site remove APP\n", .{});
            return 2;
        },
        else => "broken\n",
    };
    sys.writeAll(1, said) catch return 1;
    return if (std.mem.startsWith(u8, said, "made") or std.mem.startsWith(u8, said, "gone")) 0 else 1;
}

fn work(a: std.mem.Allocator, env: sys.Environ, args: []const [:0]const u8, out: []u8) ![]const u8 {
    if (args.len < 2) return error.Usage;
    if (std.mem.eql(u8, args[0], "remove")) {
        try site.remove(env, args[1]);
        return "gone\n";
    }
    if (!std.mem.eql(u8, args[0], "add")) return error.Usage;
    var all: apps.Apps = try .init(std.heap.c_allocator, env);
    defer all.deinit();
    const made = try site.add(a, env, &all, args[1], if (args.len > 2) args[2] else "");
    return std.fmt.bufPrint(out, "made\n{s}\n{s}\n", .{ made.id, made.name });
}
