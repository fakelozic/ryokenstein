//! With monitors that are made up, and a /sys made of folders.

const std = @import("std");
const pretend = @import("pretend.zig");
const words = @import("words.zig");
const screens = @import("screens.zig");
const Monitor = pretend.Monitor;
const Stage = pretend.Stage;
const Listener = pretend.Listener;
const card = pretend.card;
const t = std.testing;

/// A card like NVIDIA's: it doesn't say which wires go where.
fn nvidia(s: *Stage, all: []Monitor) !void {
    try s.init(all);
    try s.plug("DP-1", null);
    try s.plug("HDMI-A-1", &all[0]);
    try s.wire("6", "/sys/devices/pci0000:00/0000:00:1f.4", "SMBus I801 adapter at 0000:00:1f.4");
    try s.wire("7", card, "NVIDIA i2c adapter 1 at 1:00.0");
    try s.wire("8", card, "NVIDIA i2c adapter 5 at 1:00.0");
    try s.wire("10", card, "NVIDIA i2c adapter 7 at 1:00.0");
}

test "a monitor's light is found, told and changed" {
    var all = [_]Monitor{.{ .wires = 10, .now = 57 }};
    var s: Stage = undefined;
    try nvidia(&s, &all);
    try s.begin();
    defer s.deinit();
    var l: Listener = try .init(&s);
    defer l.deinit();
    try l.expect(&s, 0, "HDMI-A-1 looking");
    try l.expect(&s, 60, "HDMI-A-1 can 57");
    try l.set(&s, "HDMI-A-1", 30);
    // It is told at once what is meant, and the monitor a moment later.
    try l.expect(&s, 0, "HDMI-A-1 can 30");
    try t.expect(l.heard == 1 and all[0].told == 0);
    try l.expect(&s, 60, "HDMI-A-1 can 30");
    try t.expect(all[0].now == 30 and all[0].told == 1);
    try l.expect(&s, 3000, "HDMI-A-1 can 30");
    // Once to know it, and once to see that it did it. Then it is left in peace.
    try t.expectEqual(2, all[0].asked);
    try l.after(&s, 20_000);
    try t.expect(all[0].asked == 2 and all[0].told == 1 and !all[0].hurried);
    // The same again is nothing, and so is a display that isn't there.
    try l.set(&s, "HDMI-A-1", 30);
    try l.set(&s, "DP-9", 10);
    try l.after(&s, 1000);
    try t.expect(all[0].told == 1 and l.heard == 3);
    // Too much is as much as there is.
    try l.set(&s, "HDMI-A-1", 200);
    try l.expect(&s, 100, "HDMI-A-1 can 100");
    try t.expectEqual(100, all[0].now);
}

test "of a slider that is moved only some steps get through, and the last one always" {
    var all = [_]Monitor{.{ .wires = 10, .now = 100 }};
    var s: Stage = undefined;
    try nvidia(&s, &all);
    try s.begin();
    defer s.deinit();
    var l: Listener = try .init(&s);
    defer l.deinit();
    try l.after(&s, 100);
    // Two seconds long, sixty times a second.
    for (0..120) |i| {
        try l.set(&s, "HDMI-A-1", @intCast(99 - i / 2));
        try t.expectEqual(99 - i / 2, l.all[0].to);
        try l.after(&s, 16);
        try t.expectEqual(99 - i / 2, l.all[0].to);
    }
    try l.after(&s, 100);
    try t.expectEqual(40, all[0].now);
    try t.expect(all[0].told >= 4 and all[0].told <= 7);
    // It never went back on the way.
    const from = l.steps.items.len;
    try l.after(&s, 3000);
    for (l.steps.items[1..], l.steps.items[0 .. l.steps.items.len - 1], 1..) |a, b, i| if (b != 0) try t.expect(a <= b or i >= from);
    try t.expectEqual(40, l.all[0].to);
    try t.expect(!all[0].hurried);
}

test "one that only says yes is told as it is" {
    var all = [_]Monitor{.{ .wires = 10, .now = 80, .does = .nothing }};
    var s: Stage = undefined;
    try nvidia(&s, &all);
    try s.begin();
    defer s.deinit();
    var l: Listener = try .init(&s);
    defer l.deinit();
    try l.after(&s, 100);
    try l.set(&s, "HDMI-A-1", 20);
    try l.expect(&s, 1000, "HDMI-A-1 can 20");
    // Asked a second time, for some are slow to say it.
    try l.expect(&s, 1200, "HDMI-A-1 can 80");
    try t.expectEqual(1, all[0].told);
    all[0].does = .lies;
    try l.set(&s, "HDMI-A-1", 60);
    try l.expect(&s, 2500, "HDMI-A-1 can 25");
}

test "what was changed at the monitor's own buttons is seen when somebody looks" {
    var all = [_]Monitor{.{ .wires = 10 }};
    var s: Stage = undefined;
    try nvidia(&s, &all);
    try s.begin();
    defer s.deinit();
    var l: Listener = try .init(&s);
    defer l.deinit();
    try l.expect(&s, 5000, "HDMI-A-1 can 50");
    all[0].now = 90;
    try l.expect(&s, 5000, "HDMI-A-1 can 50");
    try t.expect(l.client.ask(words.Asked{ .look = {} }));
    try l.expect(&s, 100, "HDMI-A-1 can 90");
    // Not again and again.
    const before = all[0].asked;
    for (0..10) |_| try t.expect(l.client.ask(words.Asked{ .look = {} }));
    try l.after(&s, 200);
    try t.expectEqual(before, all[0].asked);
}

test "one that stumbles is asked again, and one that never answers is left alone" {
    var all = [_]Monitor{.{ .wires = 10, .bad = 3 }};
    var s: Stage = undefined;
    try nvidia(&s, &all);
    try s.begin();
    defer s.deinit();
    var l: Listener = try .init(&s);
    defer l.deinit();
    try l.expect(&s, 100, "HDMI-A-1 looking");
    try l.expect(&s, 900, "HDMI-A-1 can 50");
    // It is turned off at its button.
    all[0].does = .mute;
    try l.set(&s, "HDMI-A-1", 20);
    try l.expect(&s, 1500, "HDMI-A-1 silent");
    // Nothing is asked of it then.
    try l.set(&s, "HDMI-A-1", 10);
    try l.expect(&s, 100, "HDMI-A-1 silent");
    // Back soon, it is found by itself.
    all[0].does = .right;
    try l.expect(&s, 3000, "HDMI-A-1 can 50");
    all[0].does = .mute;
    try t.expect(l.client.ask(words.Asked{ .look = {} }));
    try l.expect(&s, 40_000, "HDMI-A-1 silent");
    // It has given up, and rests until somebody looks.
    try t.expect(s.part.screens[0].look == null);
    all[0].does = .right;
    try l.expect(&s, 10_000, "HDMI-A-1 silent");
    try t.expect(l.client.ask(words.Asked{ .look = {} }));
    try l.expect(&s, 100, "HDMI-A-1 can 50");
}

test "a monitor that can't, one that lies, one without wires, and wires we may not use" {
    var all = [_]Monitor{ .{ .wires = 10, .does = .unknown }, .{ .wires = 8, .maker = .{ 0x4c, 0x2d }, .name = "Odyssey G5", .serial = 2 }, .{ .wires = 77, .serial = 3 } };
    var s: Stage = undefined;
    try nvidia(&s, &all);
    try s.plug("DP-2", &all[1]);
    try s.plug("DP-3", &all[2]);
    try s.begin();
    defer s.deinit();
    var l: Listener = try .init(&s);
    defer l.deinit();
    try l.expect(&s, 200, "DP-2 none, DP-3 none, HDMI-A-1 none");
    try t.expect(all[1].asked == 0 and all[2].asked == 0);
    s.wires.allowed = false;
    s.part.said("change@/x\x00ACTION=change\x00SUBSYSTEM=drm\x00HOTPLUG=1\x00");
    try l.expect(&s, 1000, "DP-2 none, DP-3 forbidden, HDMI-A-1 forbidden");
}

test "every monitor has its own wires, also two that are the same" {
    var all = [_]Monitor{ .{ .wires = 8, .now = 10 }, .{ .wires = 10, .now = 20 }, .{ .wires = 7, .now = 30, .serial = 9 } };
    var s: Stage = undefined;
    try nvidia(&s, &all);
    try s.plug("HDMI-A-2", &all[1]);
    try s.plug("HDMI-A-3", &all[2]);
    try s.begin();
    defer s.deinit();
    var l: Listener = try .init(&s);
    defer l.deinit();
    try l.after(&s, 200);
    var seen: [3]bool = @splat(false);
    for (l.all[0..l.count]) |o| seen[o.to / 10 - 1] = true;
    try t.expect(l.count == 3 and seen[0] and seen[1] and seen[2]);
    try t.expectEqual(30, l.all[2].to);
}

test "a driver that knows the wires isn't second-guessed, and nobody else's are touched" {
    var all = [_]Monitor{ .{ .wires = 4, .now = 33, .most = 255 }, .{ .wires = 6 } };
    var s: Stage = undefined;
    try s.init(&all);
    try s.plug("DP-1", &all[0]);
    try s.wire("4", card, "AMDGPU DM i2c hw bus 0");
    try s.wire("5", card, "AMDGPU SMU 0");
    try s.wire("6", "/sys/devices/pci0000:00/0000:00:1f.4", "SMBus I801 adapter at 0000:00:1f.4");
    try s.belongs("DP-1", "4");
    try s.begin();
    defer s.deinit();
    var l: Listener = try .init(&s);
    defer l.deinit();
    // 33 of 255.
    try l.expect(&s, 200, "DP-1 can 13");
    try t.expect(s.wires.who_asked == 0 and all[1].asked == 0);
    try l.set(&s, "DP-1", 50);
    try l.expect(&s, 1000, "DP-1 can 50");
    try t.expectEqual(128, all[0].now);
}

test "a built-in light goes through logind, never quite out, and says as many hundredths as it was given" {
    var none = [_]Monitor{};
    var s: Stage = undefined;
    try s.init(&none);
    var me: Monitor = .{ .wires = 0 };
    try s.plug("eDP-1", &me);
    // Three ways to one light, and that of another card.
    try s.light("other_bl", "/sys/devices/pci0000:00/0000:02:00.0/drm/card0/card0-eDP-2", "raw\n", "1\n", "9\n");
    try s.light("intel_backlight", card ++ "/drm/card1/card1-eDP-1", "raw\n", "4\n", "7\n");
    try s.begin();
    defer s.deinit();
    var l: Listener = try .init(&s);
    defer l.deinit();
    try l.expect(&s, 100, "eDP-1 can 57");
    try l.set(&s, "eDP-1", 40);
    try l.expect(&s, 2000, "eDP-1 can 40");
    try l.set(&s, "eDP-1", 0);
    try l.expect(&s, 2000, "eDP-1 can 0");
    try t.expectEqualStrings("SetBrightness backlight intel_backlight 3\nSetBrightness backlight intel_backlight 1\n", s.lit.items);
    // The keys of the computer itself changed it.
    try s.file(card ++ "/drm/card1/card1-eDP-1/intel_backlight", "brightness", "7\n");
    s.part.said("change@/x\x00ACTION=change\x00SUBSYSTEM=backlight\x00SOURCE=hotkey\x00");
    try l.expect(&s, 20, "eDP-1 can 100");
    // The computer's own way goes before the card's.
    try s.light("acpi_video0", "/sys/devices/virtual/backlight", "firmware\n", "50\n", "100\n");
    s.part.said("change@/x\x00SUBSYSTEM=drm\x00");
    try l.expect(&s, 1000, "eDP-1 can 50");
}

test "a cable that is pulled and put in again" {
    var all = [_]Monitor{ .{ .wires = 10, .now = 57 }, .{ .wires = 8, .now = 5, .serial = 2 } };
    var s: Stage = undefined;
    try nvidia(&s, &all);
    try s.begin();
    defer s.deinit();
    var l: Listener = try .init(&s);
    defer l.deinit();
    try l.expect(&s, 100, "HDMI-A-1 can 57");
    const plugged = "change@/x\x00ACTION=change\x00SUBSYSTEM=drm\x00HOTPLUG=1\x00";
    try s.plug("HDMI-A-1", null);
    s.part.said(plugged);
    try l.expect(&s, 1000, "");
    // Another monitor.
    try s.plug("HDMI-A-1", &all[1]);
    s.part.said(plugged);
    try l.expect(&s, 1000, "HDMI-A-1 can 5");
    // The same news without anything new isn't told to anybody.
    const times = l.times;
    s.part.said(plugged);
    s.part.said("nonsense");
    s.part.said("");
    try l.expect(&s, 2000, "HDMI-A-1 can 5");
    try t.expectEqual(times, l.times);
}

test "it ends when nobody asks any more, and not before" {
    var all = [_]Monitor{.{ .wires = 10 }};
    var s: Stage = undefined;
    try nvidia(&s, &all);
    try s.begin();
    defer s.deinit();
    {
        var l: Listener = try .init(&s);
        defer l.deinit();
        try l.after(&s, 60_000);
        // The last wish of somebody who leaves is heard too.
        try l.set(&s, "HDMI-A-1", 12);
    }
    try s.wait(20_000);
    try t.expectEqual(12, all[0].now);
    try t.expectError(error.Ended, s.wait(10_000));
}

test "whatever a monitor says, it stays in its bounds" {
    var random: std.Random.DefaultPrng = .init(7);
    const r = random.random();
    var all = [_]Monitor{.{ .wires = 10 }};
    var s: Stage = undefined;
    try nvidia(&s, &all);
    try s.begin();
    defer s.deinit();
    var l: Listener = try .init(&s);
    defer l.deinit();
    try l.after(&s, 100);
    for (0..400) |_| {
        const m = &all[0];
        m.now = r.int(u16);
        m.most = if (r.boolean()) r.int(u16) else r.uintLessThan(u16, 12);
        m.does = r.enumValue(@TypeOf(m.does));
        m.bad = r.uintLessThan(usize, 5);
        if (r.boolean()) try l.set(&s, "HDMI-A-1", r.int(u8)) else _ = l.client.ask(words.Asked{ .look = {} });
        try l.after(&s, r.uintLessThan(u64, 3000));
        for (l.all[0..l.count]) |o| try t.expect(o.to <= 100);
    }
    try t.expect(!all[0].hurried);
}
