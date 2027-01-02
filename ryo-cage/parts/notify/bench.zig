//! What a message costs: until its app has the answer, until whoever shows it has heard of it, and what a full list costs a
//! shell that begins anew. Only the apps and the bus are pretend: `zig build bench-notify -Doptimize=safe`.

const std = @import("std");
const zui = @import("zui");
const notify = @import("notify");
const sys = zui.os.sys;

const gpa = std.heap.c_allocator;
var stage: notify.pretend.Stage = undefined;
var took: [1000]u64 = undefined;

/// Reads until a message came, or until all there is was told. Gives back how many messages that were.
fn hear(c: *notify.Client, one: bool) !usize {
    var notes: usize = 0;
    var still: usize = 0;
    while (still < 100) {
        still += 1;
        while (c.next(0)) |event| if (event == .said) {
            still = 0;
            if (event.said == .note) notes += 1;
            if (one and notes > 0) return notes;
            if (!one and event.said == .done) return notes;
        };
        if (try stage.turn()) still = 0;
    }
    return error.NothingCame;
}

fn say(what: []const u8, all: []u64) void {
    std.mem.sort(u64, all, {}, std.sort.asc(u64));
    std.debug.print("{s}: usually {d} µs, 95 of 100 under {d}, worst {d} (lower is better)\n", .{ what, all[all.len / 2] / 1000, all[all.len * 95 / 100] / 1000, all[all.len - 1] / 1000 });
}

pub fn main() !void {
    const s = &stage;
    try s.init(&.{.{ .id = "slack", .name = "Slack" }});
    defer s.deinit();
    var c: notify.Client = try .init(gpa, s.env(), notify.name);
    defer c.deinit();
    _ = c.next(0);
    _ = c.ask(notify.Asked{ .hear = .{ .px = 36 } });
    _ = try hear(&c, false);

    for ([_]bool{ false, true }) |picture| {
        for (&took) |*q| {
            s.now += 200 * std.time.ns_per_ms;
            const began = sys.monoNs();
            s.post(.{ .hint = "slack", .title = "Someone", .body = "Are you coming to <b>lunch</b>?", .actions = &.{ "default", "", "yes", "Yes" }, .picture = if (picture) .{ 64, 64, 256, 1, 8, 4 } else null, .picture_bytes = if (picture) 64 * 64 * 4 else 0 });
            _ = try hear(&c, true);
            q.* = sys.monoNs() - began;
        }
        say(if (picture) "a message with a picture is sent, and the shell has it" else "a message is sent, and the shell has it", &took);
    }
    for (took[0..100]) |*q| {
        var late: notify.Client = try .init(gpa, s.env(), notify.name);
        defer late.deinit();
        _ = late.next(0);
        const began = sys.monoNs();
        _ = late.ask(notify.Asked{ .hear = .{ .px = 36 } });
        if (try hear(&late, false) != notify.most) return error.NotAll;
        q.* = sys.monoNs() - began;
    }
    say("a shell begins anew and hears of 100 messages with pictures", took[0..100]);
}
