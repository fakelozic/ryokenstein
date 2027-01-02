//! What a shell waits for, with the longest list there can be: until it has all of it when the window opens, until a
//! word is found, until a picture's preview is there, and until something chosen is on the clipboard. Only the apps and
//! the window program are pretend: `zig build bench-clipboard -Doptimize=safe`.

const std = @import("std");
const zui = @import("zui");
const clipboard = @import("clipboard");
const sys = zui.os.sys;
const linux = std.os.linux;

const gpa = std.heap.c_allocator;
const rounds = 300;
var part: clipboard.Part = undefined;
var took: [rounds]u64 = undefined;

fn say(what: []const u8) void {
    std.mem.sort(u64, &took, {}, std.sort.asc(u64));
    std.debug.print("{s}: usually {d} µs, 95 of 100 under {d}, worst {d} (lower is better)\n", .{ what, took[rounds / 2] / 1000, took[rounds * 95 / 100] / 1000, took[rounds - 1] / 1000 });
}

const Until = enum { done, there, whole };
/// Both work until this was said. Gives back how many things were told.
fn hear(c: *clipboard.Client, until: Until) !usize {
    var things: usize = 0;
    const late = sys.monoNs() + 5 * std.time.ns_per_s;
    while (sys.monoNs() < late) {
        _ = part.turn(sys.monoNs(), 1_000_000_000);
        while (c.next(0)) |event| if (event == .said) switch (event.said) {
            .thing => things += 1,
            .done => if (until == .done) return things,
            .there => if (until == .there) return things,
            .preview => |q| if (until == .whole and q.y + q.dots.len / 4 * 3 / 4 / q.w >= q.h) return things,
            .blank => return error.NoPreview,
        };
        const in = linux.POLL.IN;
        var fds = [_]linux.pollfd{ .{ .fd = part.server.fd, .events = in, .revents = 0 }, .{ .fd = c.fd, .events = in, .revents = 0 }, .{ .fd = part.list.work.?.done.fd, .events = in, .revents = 0 } };
        try sys.poll(&fds, 100 * std.time.ns_per_ms);
        if (fds[2].revents != 0) _ = part.list.work.?.done.take();
    }
    return error.NothingCame;
}

pub fn main() !void {
    try part.init(gpa, .empty, null);
    defer part.deinit();
    var c: clipboard.Client = try .init(gpa, .empty, null);
    defer c.deinit();
    const ends = try sys.socketPair();
    _ = part.server.bring(ends[0]).?;
    c.bring(ends[1]);
    _ = c.next(0);
    _ = c.ask(clipboard.Asked{ .choices = .{ .on = true, .most = clipboard.most_things, .pictures = true } });
    _ = c.ask(clipboard.Asked{ .find = .{ .question = 0 } });
    _ = try hear(&c, .done);

    const rgba = try gpa.alloc(u8, 1920 * 1080 * 4);
    defer gpa.free(rgba);
    for (rgba, 0..) |*q, i| q.* = @truncate(i / 977);
    const png = try zui.draw.png.encode(gpa, 1920, 1080, rgba);
    defer gpa.free(png);
    try clipboard.pretend.picture(&part.list, png);
    const picture = part.list.items.items[0].number;
    for (1..clipboard.most_things) |i| {
        var b: [300]u8 = undefined;
        try clipboard.pretend.copy(&part.list, try std.fmt.bufPrint(&b, "{d}: a text as long as most are that one copies, some words of a page or a message, and a bit more", .{i}));
    }
    _ = try hear(&c, .done);

    for (&took, 1..) |*q, i| {
        const began = sys.monoNs();
        _ = c.ask(clipboard.Asked{ .find = .{ .question = @intCast(i) } });
        if (try hear(&c, .done) != clipboard.most_things) return error.NotAll;
        q.* = sys.monoNs() - began;
    }
    say("the window opens and has all 500 things");
    for (&took, 1..) |*q, i| {
        const began = sys.monoNs();
        _ = c.ask(clipboard.Asked{ .find = .{ .question = @intCast(i), .words = "77: a TEXT" } });
        if (try hear(&c, .done) != 5) return error.NotFound;
        q.* = sys.monoNs() - began;
    }
    say("a word is found among 500");
    for (&took) |*q| {
        const began = sys.monoNs();
        _ = c.ask(clipboard.Asked{ .look = .{ .number = picture, .w = clipboard.preview_wide, .h = clipboard.preview_high } });
        _ = try hear(&c, .whole);
        q.* = sys.monoNs() - began;
    }
    say("the preview of a screenshot is there");
    _ = c.ask(clipboard.Asked{ .closed = {} });
    for (&took, 0..) |*q, i| {
        const began = sys.monoNs();
        _ = c.ask(clipboard.Asked{ .choose = .{ .number = part.list.items.items[1 + i % 50].number } });
        _ = try hear(&c, .there);
        q.* = sys.monoNs() - began;
    }
    say("something chosen is on the clipboard");
}
