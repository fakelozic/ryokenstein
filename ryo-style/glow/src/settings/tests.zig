//! Settings used as a person does, with pretend hands: what the design's own checks look for, and what they
//! never tried.

const std = @import("std");
const choices = @import("choices");
const zui = @import("zui");
const pages = @import("pages.zig");
const keylist = @import("keylist.zig");
const state = @import("state.zig");
const hands = @import("hands.zig");
const files = @import("files.zig");
const scenes = @import("scenes.zig");
const pictures = @import("pictures.zig");
const kit = @import("../kit.zig");
const view = @import("view.zig");
const prefs = @import("../prefs.zig");
const things = @import("things.zig");
const options = @import("options");
const Play = scenes.Play;
const Page = pages.Page;
const Id = state.Id;
const What = pages.What;
const sys = zui.os.sys;
const t = std.testing;
const ms = std.time.ns_per_ms;
const second = std.time.ns_per_s;

fn play() !*Play {
    const p = try t.allocator.create(Play);
    errdefer t.allocator.destroy(p);
    try p.init(t.allocator, 1);
    try p.draw();
    return p;
}
fn done(p: *Play) void {
    p.deinit();
    t.allocator.destroy(p);
}

fn row(p: *Play, what: What) !*const pages.Row {
    for (p.s.rowsNow()) |g| for (g.rows) |*r| if (r.id.what == what) return r;
    return error.NoSuchRow;
}

test "the pages: by hand, back and on again, and by the way they belong to each other" {
    const p = try play();
    defer done(p);
    const s = &p.s;
    try t.expectEqual(.look, s.page);
    try t.expect(!s.canTravel(-1) and !s.canTravel(1));
    try p.clickAt(120, 147);
    try t.expectEqual(.panel, s.page);
    s.go(.look);
    s.go(.panel);
    try p.draw();
    try p.click(.{ .what = .jump, .n = @backingInt(Page.tray) });
    try t.expectEqual(.tray, s.page);
    try p.press(.left, .{ .alt = true });
    try t.expectEqual(.panel, s.page);
    try p.press(.right, .{ .alt = true });
    try t.expectEqual(.tray, s.page);
    try p.click(.{ .what = .crumb });
    try t.expectEqual(.panel, s.page);
    // Another way from the middle: what lay ahead is gone.
    try p.press(.left, .{ .alt = true });
    try p.press(.left, .{ .alt = true });
    try t.expectEqual(.panel, s.page);
    s.go(.sound);
    try t.expect(!s.canTravel(1));
    // More pages than are remembered: the oldest go.
    for (0..50) |i| s.go(if (i % 2 == 0) .net else .bell);
    while (s.canTravel(-1)) s.travel(-1);
    try p.draw();
    try t.expect(s.page == .net or s.page == .bell);
}

test "with the keys alone: through the list, a page, its choices and its sliders" {
    const p = try play();
    defer done(p);
    const s = &p.s;
    try p.press(.tab, .{});
    try t.expect(s.focused(.{ .what = .search }));
    try p.press(.tab, .{});
    try t.expect(s.focused(.{ .what = .nav }) and s.ringed);
    try p.press(.down, .{});
    try p.press(.down, .{});
    try t.expectEqual(.wins, s.page);
    try t.expect(s.focused(.{ .what = .nav }));
    try p.press(.end, .{});
    try t.expectEqual(.info, s.page);
    try p.press(.down, .{});
    try t.expectEqual(.info, s.page);
    try p.press(.home, .{});
    try p.press(.up, .{});
    try t.expectEqual(.look, s.page);
    try p.press(.tab, .{});
    try t.expect(s.focused(.{ .what = .mode }));
    try p.press(.left, .{});
    try t.expectEqual(.light, s.choices().mode);
    try p.press(.left, .{});
    try t.expectEqual(.light, s.choices().mode);
    try p.press(.end, .{});
    try t.expectEqual(.auto, s.choices().mode);
    try p.press(.tab, .{});
    // Pond isn't one of these, so it begins with the first.
    try t.expect(s.focused(.{ .what = .accent }));
    try p.press(.right, .{});
    try t.expectEqual(.blue, s.choices().accent);
    try p.press(.right, .{});
    try p.press(.right, .{});
    try t.expectEqual(.green, s.choices().accent);
    // And the two colours together.
    try p.press(.tab, .{});
    try t.expect(s.focused(.{ .what = .accents }));
    try p.press(.right, .{});
    try t.expectEqual(.pond, s.choices().accent);
    // And the sets.
    try p.press(.tab, .{});
    try t.expect(s.focused(.{ .what = .sets }));
    try p.press(.right, .{});
    try t.expectEqual(.black_satin, s.choices().accent);
    try p.press(.end, .{});
    try t.expectEqual(.muted, s.choices().accent);
    try p.press(.right, .{});
    try t.expectEqual(.muted, s.choices().accent);
    // Wallpapers: the arrows go about, space chooses.
    try p.press(.tab, .{});
    try t.expect(s.focus.?.what == .all);
    try p.press(.tab, .{});
    try t.expect(s.focus.?.what == .wall);
    try p.press(.right, .{});
    try p.press(.right, .{});
    const was = s.choices().wallName();
    try p.press(.space, .{});
    try t.expect(!std.mem.eql(u8, was, s.choices().wallName()));
    // Back with Shift, all the way round.
    const all = s.stops.items.len;
    const from = s.focus.?;
    for (0..all) |_| try p.press(.tab, .{ .shift = true });
    try t.expect(s.focused(from));

    s.go(.keys);
    try p.draw();
    s.focus = .{ .what = .repeat };
    const rate = s.choices().keyboard.rate;
    try p.press(.right, .{});
    try p.press(.up, .{});
    try p.press(.left, .{});
    // It is written down when no more keys follow.
    try t.expectEqual(rate, s.choices().keyboard.rate);
    p.h.advance(400 * ms);
    try p.draw();
    try t.expectEqual(rate + 1, s.choices().keyboard.rate);
}

test "every stop of every page is reached once, is in sight then, and has a ring" {
    const p = try play();
    defer done(p);
    const s = &p.s;
    scenes.radio(s);
    for (std.enums.values(Page)) |page| {
        if (!pages.there(s, page)) continue;
        s.go(page);
        try p.draw();
        var seen: std.AutoHashMapUnmanaged(u64, void) = .empty;
        defer seen.deinit(t.allocator);
        for (0..s.stops.items.len) |_| {
            try p.press(.tab, .{});
            const id = s.focus.?;
            errdefer std.debug.print("{t}: {t} {d}\n", .{ page, id.what, id.n });
            try t.expect(!(try seen.getOrPut(t.allocator, @as(u64, @backingInt(id.what)) << 56 ^ id.n)).found_existing);
            const r = for (s.stops.items) |q| {
                if (s.focused(q.id)) break q.r;
            } else return error.Lost;
            const area = s.scroll.area;
            if (r.x >= area.x) try t.expect(r.y >= area.y - 1 and r.bottom() <= area.bottom() + 1);
        }
    }
}

test "the search finds what is meant" {
    const p = try play();
    defer done(p);
    const s = &p.s;
    try p.press(.f, .{ .ctrl = true });
    try p.write("passwords");
    // Only the clipboard has to do with them.
    try t.expectEqual(1, s.hits.len);
    // What belongs to a switch that is off leads to the switch.
    s.set(.{ .what = .clip_on }, .{ .on = false });
    try p.press(.f, .{ .ctrl = true });
    try p.write("include images");
    try t.expect(s.hits.len >= 1 and s.hits[0].page == .clip);
    try p.press(.enter, .{});
    try p.draw();
    try t.expect(s.page == .clip and s.found != null);
    s.set(.{ .what = .clip_on }, .{ .on = true });
    for ([_]struct { []const u8, Page, What }{
        .{ "turn off animations", .effects, .motion },
        .{ "125%", .screen, .scale },
        .{ "mouse speed", .mouse, .speed },
        .{ "blue light", .screen, .night },
        .{ "dns", .wired, .dns },
        .{ "walpaper", .look, .wall },
        .{ "browser", .apps, .web },
        .{ "after the screen turns off", .lock, .lock_dark },
        .{ "large clock", .lock, .lock_layout },
        .{ "seconds", .panel, .seconds },
        .{ "clock font", .panel, .clock },
        .{ "corner", .bell, .corner },
        .{ "slack", .bell, .mute },
    }) |q| {
        errdefer std.debug.print("\"{s}\": {d} found, first {t} {t}\n", .{ q[0], s.hits.len, if (s.hits.len > 0) s.hits[0].page else .look, if (s.hits.len > 0) s.hits[0].row.id.what else .value });
        try p.press(.f, .{ .ctrl = true });
        try p.write(q[0]);
        try t.expect(s.hits.len > 0);
        const at = for (s.hits, 0..) |*h, i| {
            if (h.page == q[1] and h.row.id.what == q[2]) break i;
        } else return error.NotFound;
        try t.expect(at < 3);
        for (0..at) |_| try p.press(.down, .{});
        try p.press(.enter, .{});
        try t.expectEqual(q[1], s.page);
        try t.expectEqual(q[2], s.found.?.id.what);
        try t.expect(s.focused(s.found.?.id));
        try t.expectEqual(0, s.field.text().len);
    }
    try p.press(.f, .{ .ctrl = true });
    try p.write("zzqqx");
    try t.expectEqual(0, s.hits.len);
    try p.press(.enter, .{});
    try p.press(.escape, .{});
    try t.expectEqual(0, s.field.text().len);
    try t.expectEqual(.bell, s.page);
    // The page goes down to it, also when what was there before was short.
    try p.press(.f, .{ .ctrl = true });
    try p.write("menus");
    try p.press(.enter, .{});
    for (0..3) |_| try p.draw();
    try t.expectEqual(What.windows, s.found.?.id.what);
    try t.expect(s.scroll.most > 0 and s.scroll.to > s.scroll.most / 2);
}

test "the dock grows while its slider is moved, and what it does with the mouse waits until that is let go" {
    const p = try play();
    defer done(p);
    const s = &p.s;
    s.go(.dock);
    const size: Id = .{ .what = .dock_size };
    s.slid(size, 40, false);
    s.tick(s.app.time + 59 * std.time.ns_per_ms);
    try t.expect(s.choices().panel.dock.size != 40);
    s.slid(size, 44, false);
    s.tick(s.app.time + 1 * std.time.ns_per_ms);
    try t.expectEqual(44, s.choices().panel.dock.size);
    const grow: Id = .{ .what = .dock_grow };
    const was = s.choices().panel.dock.grow;
    s.slid(grow, 90, false);
    s.tick(s.app.time + 5 * std.time.ns_per_s);
    try t.expectEqual(was, s.choices().panel.dock.grow);
    s.slid(grow, 90, true);
    try t.expectEqual(90, s.choices().panel.dock.grow);
}

test "the night light, and a computer that can't have one" {
    const p = try play();
    defer done(p);
    const s = &p.s;
    s.go(.screen);
    try p.draw();
    try t.expect(!(try row(p, .night)).off and (try row(p, .warmth)).off);
    s.set(.{ .what = .night }, .{ .on = true });
    try p.draw();
    try t.expect(s.choices().night.on and !(try row(p, .warmth)).off);
    s.set(.{ .what = .warmth }, .{ .number = 80 });
    try t.expectEqual(80, s.choices().night.warmth);
    // It says why, and keeps what was chosen for a display that can.
    s.can_warm = false;
    s.stir();
    try p.draw();
    const r = try row(p, .night);
    try t.expect(r.off and r.reason and !r.kind.toggle and (try row(p, .warmth)).off);
    try t.expect(s.choices().night.on);
}

test "what is grey stays where it is, does nothing, and shows the way to its switch" {
    const p = try play();
    defer done(p);
    const s = &p.s;
    s.go(.panel);
    try p.draw();
    const seconds = try p.where(.{ .what = .seconds });
    const as = try p.where(.{ .what = .memory_as });
    s.set(.{ .what = .memory }, .{ .pick = 2 });
    try p.draw();
    try t.expectEqual(.never, s.choices().panel.memory_when);
    try t.expectEqual(seconds.y, (try p.where(.{ .what = .seconds })).y);
    try t.expect((try row(p, .memory_as)).off);
    try p.clickAt(as.right() - 20, as.y + as.h / 2);
    try t.expectEqual(.meter, s.choices().panel.memory);
    try p.press(.f, .{ .ctrl = true });
    try p.write((try row(p, .memory_as)).alone());
    try t.expect(s.hits[0].owner != null);
    try p.press(.enter, .{});
    try t.expectEqual(What.memory, s.found.?.id.what);
    try t.expect(std.mem.startsWith(u8, s.snack.words.slice(), "First turn on"));
    s.set(.{ .what = .memory }, .{ .pick = 1 });
    try p.draw();
    const again = try p.where(.{ .what = .memory_as });
    try p.clickAt(again.right() - 20, again.y + again.h / 2);
    try t.expectEqual(.number, s.choices().panel.memory);
    // Off and on again: it is as it was.
    for ([_]usize{ 2, 0 }) |k| s.set(.{ .what = .memory }, .{ .pick = k });
    try t.expectEqual(.number, s.choices().panel.memory);
}

test "with every switch off, nothing grey can be used on any page" {
    const p = try play();
    defer done(p);
    const s = &p.s;
    var grey: usize = 0;
    for (std.enums.values(Page)) |page| {
        if (!pages.there(s, page)) continue;
        s.go(page);
        var on: [64]Id = undefined;
        var n: usize = 0;
        for (s.rowsNow()) |g| for (g.rows) |*r| if (r.kind == .toggle and r.kind.toggle) {
            on[n] = r.id;
            n += 1;
        };
        for (on[0..n]) |id| s.set(id, .{ .on = false });
        try p.draw();
        for (s.rowsNow()) |g| for (g.rows) |*r| if (r.off) {
            grey += 1;
            for (s.stops.items) |q| if (q.id.eql(r.id)) {
                std.debug.print("{s}: “{s}” is grey and can be used\n", .{ @tagName(page), r.label });
                return error.GreyIsUsed;
            };
        };
    }
    try t.expect(grey >= 5);
}

test "picking what the display does already asks nothing" {
    const p = try play();
    defer done(p);
    const s = &p.s;
    s.go(.screen);
    try p.draw();
    const now = s.displayNow().?;
    const scale = std.mem.findScalar(u16, &choices.Display.scales, now.scale).?;
    s.set(.{ .what = .scale }, .{ .pick = scale });
    try t.expect(s.dialog == null and s.choices().trial == null);
    const o = s.screenNow().?;
    var arena: std.heap.ArenaAllocator = .init(t.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    for (o.sizes(a), 0..) |one, i| if (one[0] == now.width and one[1] == now.height) s.set(.{ .what = .size }, .{ .pick = i });
    for (o.rates(a, .{ now.width, now.height }), 0..) |one, i| if (one == now.rate) s.set(.{ .what = .rate }, .{ .pick = i });
    try t.expect(s.dialog == null and s.choices().trial == null);
}

test "a display is only changed when it is said to stay" {
    const p = try play();
    defer done(p);
    const s = &p.s;
    s.go(.screen);
    try p.draw();
    s.set(.{ .what = .scale }, .{ .pick = 3 });
    try p.draw();
    try t.expectEqual(125, s.choices().trial.?.scale);
    try t.expect(std.mem.endsWith(u8, s.dialog.?.words.slice(), "if you do nothing."));
    p.h.advance(14 * second + ms);
    try p.draw();
    try t.expect(std.mem.endsWith(u8, s.dialog.?.words.slice(), "if you do nothing."));
    p.h.advance(second);
    try p.draw();
    try t.expect(s.dialog == null and s.choices().trial == null and s.choices().displays.len == 0);

    s.set(.{ .what = .scale }, .{ .pick = 4 });
    try p.draw();
    // Nothing under the question can be pressed.
    try p.clickAt(120, 277);
    try t.expectEqual(.screen, s.page);
    try p.press(.escape, .{});
    try t.expect(s.dialog == null and s.choices().displays.len == 0);

    s.set(.{ .what = .scale }, .{ .pick = 4 });
    try p.draw();
    try p.click(.{ .what = .yes });
    try t.expect(s.dialog == null and s.choices().trial == null);
    try t.expectEqual(150, s.choices().displays[0].scale);
    try t.expectEqualStrings("DP-1", s.choices().displays[0].name);
    p.h.advance(20 * second);
    try p.draw();
    try t.expectEqual(150, s.choices().displays[0].scale);
}

test "brightness is the display's own: it counts while it is moved, and is grey with a reason where it can't be changed" {
    const p = try play();
    defer done(p);
    const s = &p.s;
    try s.screens.append(s.app.gpa, .{ .id = 2, .name = .of("HDMI-A-1") });
    try s.screens.append(s.app.gpa, .{ .id = 3, .name = .of("DP-2") });
    try s.screens.append(s.app.gpa, .{ .id = 4, .name = .of("DP-7") });
    s.go(.screen);
    try p.draw();
    const id: Id = .{ .what = .brightness };
    var r = try row(p, .brightness);
    try t.expect(!r.off and r.help.len == 0);
    try t.expectEqual(80, r.kind.range.now);
    s.slid(id, 41.6, false);
    try t.expect(s.held == null and s.lamps.find("DP-1").?.to == 42);
    s.nudged(id, 43);
    s.slid(id, 0, true);
    try t.expectEqual(0, (try row(p, .brightness)).kind.range.now);
    try t.expect((try row(p, .brightness)).kind.range.zero == null);
    // It is nothing that is written down.
    try t.expectEqual(0, s.choices().displays.len);

    for ([_]struct { usize, []const u8 }{ .{ 1, "buttons on the display" }, .{ 2, "DDC/CI" }, .{ 3, "" } }) |q| {
        s.set(.{ .what = .monitor }, .{ .pick = q[0] });
        try p.draw();
        r = try row(p, .brightness);
        try t.expect(r.off and std.mem.find(u8, r.help, q[1]) != null and (q[1].len > 0 or r.help.len == 0));
        s.set(id, .{ .number = 50 });
        // Neither the mouse nor the keys get at it.
        for (s.stops.items) |o| try t.expect(!o.id.eql(id));
    }
    try t.expectEqual(0, s.lamps.find("HDMI-A-1").?.to);
}

test "a list: opened, gone through with the keys, letters, the mouse; whatever else is pressed closes it" {
    const p = try play();
    defer done(p);
    const s = &p.s;
    s.go(.apps);
    try p.draw();
    s.focus = .{ .what = .web };
    try p.press(.down, .{});
    try t.expect(s.menu != null);
    // It starts at what is chosen.
    const now = (try row(p, .web)).kind.select.now.?;
    try t.expect(now > 0);
    try t.expectEqual(now, s.menu.?.at);
    try p.press(.escape, .{});
    try t.expect(s.menu == null);
    try p.press(.space, .{});
    try p.write("libre");
    try t.expectEqualStrings("LibreWolf", (try row(p, .web)).kind.select.names[s.menu.?.at]);
    try p.press(.enter, .{});
    try t.expect(s.menu == null);
    try t.expectEqualStrings("LibreWolf", (try row(p, .web)).kind.select.names[(try row(p, .web)).kind.select.now.?]);
    try p.click(.{ .what = .web });
    try t.expect(s.menu != null);
    const r = s.menu.?.r;
    try p.clickAt(r.x + 20, r.bottom() + 4 + 4 + 16);
    try t.expect(s.menu == null);
    try t.expectEqual(0, (try row(p, .web)).kind.select.now.?);
    try p.click(.{ .what = .web });
    try p.clickAt(120, 277);
    try t.expect(s.menu == null);
    try t.expectEqual(.apps, s.page);
    // A long one goes to the end and stays inside the window.
    s.go(.time);
    try p.draw();
    s.openMenu(.{ .what = .zone });
    try p.draw();
    try p.press(.end, .{});
    try t.expectEqual((try row(p, .zone)).kind.select.names.len - 1, s.menu.?.at);
    try t.expect(s.menu.?.scroll.to == s.menu.?.scroll.most);
    try p.press(.tab, .{});
    try t.expect(s.menu == null);
}

test "the clipboard: every row counts, and all of it is cleared only after a yes" {
    const p = try play();
    defer done(p);
    const s = &p.s;
    s.go(.clip);
    try p.draw();
    const c = &s.app.store.now.clip;
    try p.click(.{ .what = .clip_pictures });
    try p.click(.{ .what = .clip_stay });
    try p.click(.{ .what = .clip_secrets });
    try t.expect(!c.pictures and !c.stay and c.secrets);
    s.set(.{ .what = .clip_most }, .{ .pick = 2 });
    try t.expectEqual(500, c.most);
    try t.expectEqualStrings("17 items in history", (try row(p, .clip_clear)).help);
    const before = c.cleared;
    for ([_]zui.input.Key{ .escape, .enter }) |k| {
        try p.click(.{ .what = .clip_clear });
        try t.expectEqual(.clear, s.dialog.?.what);
        try t.expectEqual(before, c.cleared);
        if (k == .enter) {
            // Nobody chose anything yet: it only comes to Cancel.
            try p.press(.enter, .{});
            try t.expect(s.dialog != null and s.focused(.{ .what = .no }) and c.cleared == before);
            try p.press(.tab, .{});
            try t.expect(s.focused(.{ .what = .yes }));
        }
        try p.press(k, .{});
        try t.expect(s.dialog == null);
    }
    try t.expect(c.cleared == before + 1 and s.copies == 0);
    try p.draw();
    // Nothing to clear any more.
    try t.expect(!(try row(p, .clip_clear)).kind.button.ready);
    try p.click(.{ .what = .clip_on });
    try t.expect(!c.on);
}

test "a shortcut of one's own" {
    const p = try play();
    defer done(p);
    const s = &p.s;
    const n = for (keylist.own, 0..) |q, i| {
        if (std.mem.eql(u8, q.field, "settings")) break i;
    } else unreachable;
    s.go(.shortcuts);
    try p.draw();
    try p.click(.{ .what = .keys, .n = n });
    try t.expect(s.dialog.?.what == .keys and !s.dialog.?.ready);
    try p.press(.j, .{});
    try t.expect(!s.dialog.?.ready);
    try t.expectEqualStrings("Add Ctrl, Alt or Super.", s.dialog.?.words.slice());
    // A large letter alone would never be typed again.
    try p.press(.j, .{ .shift = true });
    try t.expect(!s.dialog.?.ready);
    try p.press(.d, .{ .super = true });
    try t.expect(!s.dialog.?.ready);
    try t.expect(std.mem.find(u8, s.dialog.?.words.slice(), "Already used for “") != null);
    try p.press(.enter, .{});
    try t.expect(s.dialog != null);
    // Keys that mean something else everywhere else in here.
    try p.press(.q, .{ .ctrl = true });
    try t.expectEqualStrings("Ctrl + Q", s.dialog.?.words.slice());
    // It always says what the keys are for.
    try t.expect(std.mem.startsWith(u8, s.dialog.?.title.slice(), "Shortcut for "));
    try t.expect(!s.asks.close);
    try p.press(.page_up, .{ .super = true, .shift = true });
    try t.expectEqualStrings("Super + Shift + Page Up", s.dialog.?.words.slice());
    // A sign as the window program reads it, not as xkb calls it.
    try p.press(.comma, .{ .super = true });
    try t.expectEqualStrings("Super + ,", s.dialog.?.words.slice());
    try p.press(.j, .{ .ctrl = true });
    try p.press(.enter, .{});
    try t.expect(s.dialog == null);
    try t.expectEqualStrings("Ctrl + J", s.choices().keys.settings);
    // Closing a window with other keys.
    try p.click(for (keylist.own, 0..) |q, i| {
        if (std.mem.eql(u8, q.field, "close")) break .{ .what = .keys, .n = i };
    } else unreachable);
    try p.press(.f, .{ .super = true });
    try t.expectEqualStrings("Already used for “Maximize window”.", s.dialog.?.words.slice());
    try p.press(.enter, .{ .super = true });
    try t.expectEqualStrings("Already used for “Open the terminal”.", s.dialog.?.words.slice());
    try p.press(.j, .{ .super = true });
    try p.press(.enter, .{});
    try t.expectEqualStrings("Super + J", s.choices().keys.close);
    try p.click(.{ .what = .reset_keys });
    try p.click(.{ .what = .yes });
    try t.expectEqualStrings("Super + I", s.choices().keys.settings);
    try t.expectEqualStrings("Super + Q", s.choices().keys.close);
}

test "an address becomes an app that is pinned, a wrong one stays to be put right, and a removed one leaves its places" {
    const p = try play();
    defer done(p);
    const s = &p.s;
    // What ryo-site would do and say, and what it was asked for.
    const helper = try sys.Path.join(&.{ p.dir.slice(), "ryo-site" });
    try zui.os.private_file.replace(helper.slice(),
        \\#!/bin/sh
        \\echo "$@" >>"$HOME/asked"
        \\case $1:$2 in
        \\  add:paper.com) printf 'made\nryo-site-paper.com\nThe Paper\n' ;;
        \\  remove:*) rm "$HOME/share/applications/$2.desktop"; echo gone ;;
        \\  *) echo nowhere; exit 1 ;;
        \\esac
    );
    try t.expectEqual(.SUCCESS, std.os.linux.errno(std.os.linux.chmod(helper.z(), 0o700)));
    s.sites.program = helper;
    const Wait = struct {
        fn ends(q: *Play) !void {
            for (0..3000) |_| {
                try q.frame();
                if (!q.s.sites.job.runs()) return q.draw();
                sys.sleepNs(std.time.ns_per_ms);
            }
            return error.TooSlow;
        }
    };
    s.go(.sites);
    try p.draw();
    try p.click(.{ .what = .site });
    try p.write("papre.com");
    try p.press(.enter, .{});
    try Wait.ends(p);
    try t.expectEqualStrings("No website answers there. Check the address and your internet.", s.snack.words.slice());
    try t.expectEqualStrings("papre.com", s.sites.words());
    // Put right, with the button this time.
    try p.click(.{ .what = .site });
    try p.press(.a, .{ .ctrl = true });
    try p.write("paper.com");
    const before = s.choices().pins.len;
    try p.click(.{ .what = .site_add });
    try Wait.ends(p);
    try t.expectEqual(0, s.sites.words().len);
    try t.expectEqual(before + 1, s.choices().pins.len);
    try t.expectEqualStrings("ryo-site-paper.com", s.choices().pins[before]);
    try p.website("The Paper", "paper.com");
    try p.draw();
    try p.click(.{ .what = .site_remove, .n = kit.hash("ryo-site-paper.com") });
    try Wait.ends(p);
    try t.expectEqual(before, s.choices().pins.len);
    const asked = try zui.os.private_file.readAlloc(t.allocator, (try sys.Path.join(&.{ p.dir.slice(), "asked" })).z(), 1000, null);
    defer t.allocator.free(asked);
    try t.expectEqualStrings("add papre.com helium\nadd paper.com helium\nremove ryo-site-paper.com\n", asked);
}

test "a short word is added with Enter, replaced by another of the same name, refused with a space, and removed" {
    const p = try play();
    defer done(p);
    const s = &p.s;
    s.go(.shorts);
    try p.draw();
    try p.click(.{ .what = .short });
    try p.write(" addr ");
    try p.press(.enter, .{});
    try p.write("12 Long Road");
    try p.press(.enter, .{});
    try p.draw();
    try t.expectEqual(1, s.choices().keyboard.short.len);
    try t.expectEqualStrings("addr", s.choices().keyboard.short[0].from);
    try t.expectEqualStrings("12 Long Road", s.choices().keyboard.short[0].to);
    // The next one can be typed right away, here with the button.
    try p.write("sig");
    try p.click(.{ .what = .short_to });
    try p.write("Best wishes");
    try p.click(.{ .what = .short_add });
    try p.draw();
    try p.write("addr");
    try p.press(.enter, .{});
    try p.write("somewhere else");
    try p.press(.enter, .{});
    try t.expectEqual(2, s.choices().keyboard.short.len);
    try t.expectEqualStrings("somewhere else", s.choices().keyboard.short[0].to);
    // What can't be stays in the fields, to be put right.
    try p.draw();
    try p.write("my home");
    try p.press(.enter, .{});
    try p.write("here");
    try p.press(.enter, .{});
    try t.expectEqual(2, s.choices().keyboard.short.len);
    try t.expectEqualStrings("The short text can’t have a space in it.", s.snack.words.slice());
    try t.expectEqualStrings("my home", s.shorts.from.slice());
    s.shorts.from.typed("a" ++ &@as([40]u8, @splat('b')));
    try t.expect(s.shorts.wrong() != null);
    try p.draw();
    try p.click(.{ .what = .short_remove, .n = kit.hash("addr") });
    try t.expectEqual(1, s.choices().keyboard.short.len);
    try t.expectEqualStrings("sig", s.choices().keyboard.short[0].from);
}

test "a press beside a name that is typed is as good as Enter" {
    const p = try play();
    defer done(p);
    const s = &p.s;
    for ([_]enum { page, list, title, other }{ .page, .list, .title, .other }, [_][]const u8{ "Ann B", "Ann C", "Ann D", "Ann E" }) |where, name| {
        s.go(.users);
        try p.draw();
        try p.click(.{ .what = .me_name });
        try t.expect(s.editing != null);
        // In the field itself it goes on.
        try p.click(.{ .what = .me_name });
        try t.expect(s.editing != null);
        // Nothing was changed, so nothing is.
        const was = s.accounts.me().name;
        const area = s.scroll.area;
        try p.clickAt(area.x + 4, area.bottom() - 6);
        try t.expect(s.editing == null and s.focus == null);
        try t.expectEqualStrings(was.slice(), s.accounts.me().name.slice());
        try p.click(.{ .what = .me_name });
        try p.press(.a, .{ .ctrl = true });
        try p.write(name);
        switch (where) {
            .page => try p.clickAt(area.x + 4, area.bottom() - 6),
            .list => try p.clickAt(area.x / 2, area.bottom() - 6),
            .title => try p.clickAt(area.x + area.w / 2, 12),
            .other => try p.click(.{ .what = .me_login }),
        }
        // Another field is the one that is typed in then.
        if (where == .other) try t.expectEqual(.me_login, s.editing.?.what) else try t.expect(s.editing == null);
        try t.expectEqualStrings(name, s.accounts.me().name.slice());
    }
}

test "mouse acceleration is off until it is turned on, and says no more than its name" {
    const p = try play();
    defer done(p);
    const s = &p.s;
    s.go(.mouse);
    try p.draw();
    const r = try row(p, .accelerate);
    try t.expect(!r.kind.toggle and r.help.len == 0);
    try t.expect(s.choices().mouse.constant);
    try p.click(.{ .what = .accelerate });
    try t.expect((try row(p, .accelerate)).kind.toggle and !s.choices().mouse.constant);
}

test "without workspaces their shortcuts are grey, and there is only one" {
    const p = try play();
    defer done(p);
    const s = &p.s;
    s.go(.shortcuts);
    try p.draw();
    const keys = try row(p, .space_keys);
    try t.expect(!keys.off);
    try t.expectEqualStrings("Super + 1–6", keys.kind.fixed);
    try t.expectEqual(6, s.choices().desks());
    s.go(.panel);
    try p.draw();
    try p.click(.{ .what = .spaces_on });
    try t.expectEqual(1, s.choices().desks());
    // How many there were is kept, for when they come back.
    try t.expectEqual(6, s.choices().spaces.count);
    s.go(.shortcuts);
    try p.draw();
    var grey: usize = 0;
    for (s.rowsNow()) |g| for (g.rows) |*r| {
        try t.expectEqual(r.kind == .fixed, r.off);
        grey += @intFromBool(r.off);
    };
    try t.expectEqual(4, grey);
}

test "where the computer can't sleep, no page speaks of it" {
    const p = try play();
    defer done(p);
    const s = &p.s;
    s.go(.power);
    try p.draw();
    _ = try row(p, .sleep);
    s.set(.{ .what = .button }, .{ .pick = 1 });
    try t.expectEqual(.off, s.choices().rest.button);
    s.app.end.sleeps.can = false;
    s.stir();
    try p.draw();
    try t.expectError(error.NoSuchRow, row(p, .sleep));
    try t.expectEqual(0, (try row(p, .button)).kind.choice.now);
    s.set(.{ .what = .button }, .{ .pick = 1 });
    try t.expectEqual(.nothing, s.choices().rest.button);
    s.set(.{ .what = .button }, .{ .pick = 0 });
    try t.expectEqual(.off, s.choices().rest.button);
    s.go(.lock);
    try p.draw();
    try t.expectError(error.NoSuchRow, row(p, .lock_sleep));
}

test "who somebody is: their sky, with the mouse and the keys, and their name" {
    const p = try play();
    defer done(p);
    const s = &p.s;
    s.go(.users);
    try p.draw();
    // The skies lie beside each other, and are told apart.
    const first = for (s.stops.items) |q| {
        if (q.id.what == .hue) break q.r;
    } else return error.NoSkies;
    try p.clickAt(first.x + 17 + 3 * 42, first.y + 17);
    try t.expectEqual(3, s.choices().me.hue);
    try p.press(.right, .{});
    try p.press(.right, .{});
    try p.press(.right, .{});
    try t.expectEqual(5, s.choices().me.hue);
    try p.press(.home, .{});
    try t.expectEqual(0, s.choices().me.hue);
    try p.click(.{ .what = .me_name });
    try p.press(.a, .{ .ctrl = true });
    try p.write("Annie: Lee");
    try p.press(.enter, .{});
    try t.expectEqualStrings("Ann Lee", s.accounts.me().name.slice());
    try p.press(.enter, .{});
    try p.press(.a, .{ .ctrl = true });
    try p.write("Zoë");
    try p.press(.enter, .{});
    try t.expectEqualStrings("Zoë", s.accounts.me().name.slice());
    // What they log in with: only names that every program takes, and nobody else's.
    for ([_][]const u8{ "Annie", "ann lee", "sam" }) |no| {
        try p.click(.{ .what = .me_login });
        try p.press(.a, .{ .ctrl = true });
        try p.write(no);
        try p.press(.enter, .{});
        try t.expectEqualStrings("ann", s.loginSoon());
    }
    try p.click(.{ .what = .me_login });
    try p.press(.a, .{ .ctrl = true });
    try p.write("annie");
    try p.press(.enter, .{});
    // It waits for the next start.
    try t.expectEqualStrings("annie", s.loginSoon());
    try t.expectEqualStrings("ann", s.accounts.me().login.slice());
    // The one there is now takes it back.
    try p.click(.{ .what = .me_login });
    try p.press(.a, .{ .ctrl = true });
    try p.write("ann");
    try p.press(.enter, .{});
    try t.expectEqual(0, s.next_login.len);
    // Without the service nothing can be typed that nobody would keep.
    s.accounts.all[0].path = .{};
    s.stir();
    try p.draw();
    for (s.stops.items) |q| try t.expect(q.id.what != .me_name);
}

test "wallpapers that change by themselves begin with a folder, and end where one is chosen by hand" {
    const p = try play();
    defer done(p);
    const s = &p.s;
    s.go(.look);
    try p.draw();
    const q = &s.app.store.now.wall.turn;
    // Without a folder the switch asks for one first. Who chooses none leaves it off.
    try p.click(.{ .what = .turn });
    try t.expect(s.asks.folder and !q.on);
    s.asks.folder = false;
    try t.expectEqual(null, s.turnPictures());
    s.turnFrom("/nowhere/at/all");
    try p.draw();
    try t.expect(q.on and std.mem.eql(u8, "/nowhere/at/all", q.folder));
    try t.expectEqual(null, s.turnPictures());
    const photos = try sys.Path.join(&.{ p.dir.slice(), "photos" });
    try sys.makePath(photos.slice(), 0o700);
    s.turnFrom(photos.slice());
    try t.expectEqual(false, s.turnPictures());
    const inside = try sys.Path.join(&.{ photos.slice(), "trip" });
    try sys.makePath(inside.slice(), 0o700);
    try zui.os.private_file.replace((try sys.Path.join(&.{ inside.slice(), "Sea.JPG" })).slice(), "dots");
    // It is looked at when the page is opened, not with every picture.
    try t.expectEqual(false, s.turnPictures());
    s.go(.panel);
    s.go(.look);
    try t.expectEqual(true, s.turnPictures());
    try p.draw();
    try p.click(.{ .what = .turn });
    try t.expect(!q.on and q.folder.len > 0);
    try p.click(.{ .what = .turn });
    try t.expect(q.on and !s.asks.folder);
    // Another colour leaves it, a wallpaper chosen by hand ends it.
    s.set(.{ .what = .accent }, .{ .pick = 2 });
    try t.expect(q.on);
    try t.expectEqualStrings("Sea", pictures.titleOf("own:turn-0123456789abcdef-Sea.png"));
    s.set(.{ .what = .wall }, .{ .pick = s.threeNow()[1] });
    try t.expect(!q.on);
}

test "a picture of their own: kept small, a sky instead of it, back again, another one, and one that is no picture" {
    const p = try play();
    defer done(p);
    const s = &p.s;
    s.go(.users);
    try p.draw();
    const me = &s.app.store.now.me;
    // The button asks for one picture, not for wallpapers.
    try p.click(.{ .what = .face });
    try t.expect(s.asks.face and !s.asks.choose);
    s.asks.face = false;
    try p.bringFace("one", 0xffc80000);
    var first: [100]u8 = undefined;
    const one = try std.fmt.bufPrint(&first, "{s}", .{me.photo});
    try t.expect(one.len > 0 and !me.letter);
    var dots: [64]u32 = undefined;
    try pictures.faceInto(t.allocator, s.app.env, one, &dots, 8);
    for (dots) |x| try t.expectEqual(0xffc80000, x);
    // It isn't a wallpaper, and it stands before the skies.
    try t.expectEqual(0, s.pictures.mine);
    const skies = for (s.stops.items) |q| {
        if (q.id.what == .hue) break q.r;
    } else return error.NoSkies;
    try p.clickAt(skies.x + 17 + 42, skies.y + 17);
    try t.expect(me.letter and me.hue == 0 and me.shown().len == 0);
    try t.expectEqualStrings(one, me.photo);
    try p.press(.right, .{});
    try t.expect(me.letter and me.hue == 1);
    try p.press(.home, .{});
    try t.expectEqualStrings(one, me.shown());
    // Another one takes its place, and only that one is kept.
    try p.bringFace("two", 0xff0000c8);
    try t.expect(!std.mem.eql(u8, one, me.photo));
    try t.expectError(error.NotFound, pictures.faceInto(t.allocator, s.app.env, one, &dots, 8));
    try pictures.faceInto(t.allocator, s.app.env, me.photo, &dots, 8);
    try t.expectEqual(0xff0000c8, dots[9]);
    // What is no picture changes nothing.
    const two: @TypeOf(s.app.launcher.who.name) = .of(me.photo);
    const at = try zui.os.sys.Path.join(&.{ p.dir.slice(), "words.png" });
    try zui.os.private_file.replace(at.slice(), "words");
    s.pictures.addFace(at);
    try p.draw();
    try t.expectEqualStrings(two.slice(), me.shown());
    // Nothing outside its folder is ever opened.
    try t.expectError(error.NoName, pictures.faceInto(t.allocator, s.app.env, "../../words.png", &dots, 8));
}

test "words that are typed: with a caret, by hand and by key, and given up with Escape" {
    const p = try play();
    defer done(p);
    const s = &p.s;
    s.go(.info);
    try p.draw();
    try p.click(.{ .what = .name });
    try t.expect(s.editing != null);
    try p.press(.a, .{ .ctrl = true });
    try p.write("Attic");
    try p.press(.escape, .{});
    try t.expect(s.editing == null);
    try t.expectEqualStrings("Studio PC", s.pc.name.slice());
    try p.press(.enter, .{});
    try t.expect(s.editing != null);
    try p.press(.a, .{ .ctrl = true });
    try p.write("Attic");
    try p.press(.enter, .{});
    try t.expectEqualStrings("Attic", s.pc.name.slice());
    // Empty it stays what it was.
    try p.press(.enter, .{});
    try p.press(.a, .{ .ctrl = true });
    try p.press(.backspace, .{});
    try p.press(.tab, .{});
    try t.expectEqualStrings("Attic", s.pc.name.slice());
    // Pasted with a line's end.
    try p.press(.f, .{ .ctrl = true });
    hands.paste(s, "mint\n");
    try p.draw();
    try t.expectEqualStrings("mint", s.field.text());
    try t.expect(s.hits.len > 0);
    try p.press(.a, .{ .ctrl = true });
    try t.expectEqual(.cut, p.keyDown(.x, .{ .ctrl = true }, .pressed));
    hands.cut(s);
    try p.draw();
    try t.expectEqual(0, s.hits.len);
}

test "a slider writes once, when it is let go" {
    const p = try play();
    defer done(p);
    const s = &p.s;
    s.go(.mouse);
    try p.draw();
    const r = try p.where(.{ .what = .speed });
    const was = s.choices().mouse.speed;
    const y = r.y + r.h / 2;
    p.h.move(r.x + 8, y);
    p.h.press(r.x + 8, y);
    try p.draw();
    p.h.move(r.right() - 1, y);
    try p.draw();
    try t.expectEqual(was, s.choices().mouse.speed);
    try t.expect(s.held != null);
    p.h.release(r.right() - 1, y);
    try p.draw();
    const top = (try row(p, .speed)).kind.range.high;
    try t.expectEqual(top, @as(f32, @floatFromInt(s.choices().mouse.speed)));
    // Never past its ends.
    s.focus = .{ .what = .speed };
    try p.press(.right, .{});
    p.h.advance(second);
    try p.draw();
    try t.expectEqual(top, @as(f32, @floatFromInt(s.choices().mouse.speed)));
}

test "the plate between two choices is slid by hand" {
    const p = try play();
    defer done(p);
    const s = &p.s;
    s.go(.panel);
    try p.draw();
    const r = try p.where(.{ .what = .spaces_as });
    const y = r.y + r.h / 2;
    p.h.move(r.x + 30, y);
    p.h.press(r.x + 30, y);
    try p.draw();
    p.h.move(r.x + 60, y);
    try p.draw();
    p.h.move(r.right() - 5, y);
    try p.draw();
    try t.expectEqual(.dots, s.choices().spaces.show);
    p.h.release(r.right() - 5, y);
    try p.draw();
    try t.expectEqual(.numbers, s.choices().spaces.show);
}

test "how menus look is chosen by its picture" {
    const p = try play();
    defer done(p);
    const s = &p.s;
    const r = try p.where(.{ .what = .windows });
    for ([_]f32{ 0.75, 0.25 }, [_]@TypeOf(s.choices().windows){ .solid, .glass }) |part, wanted| {
        const at = [2]f32{ r.x + r.w * part, r.y + r.h / 2 };
        p.h.move(at[0], at[1]);
        p.h.press(at[0], at[1]);
        try p.draw();
        p.h.release(at[0], at[1]);
        try p.draw();
        try t.expectEqual(wanted, s.choices().windows);
    }
}

test "a wallpaper seen large: another one, taken, or left alone" {
    const p = try play();
    defer done(p);
    const s = &p.s;
    const was: @import("../app.zig").Name = .of(s.choices().wallName());
    // It comes up under the mouse, or when the keys are there.
    const ours: Id = .{ .what = .large, .n = kit.hash(was.slice()) };
    try p.click(.{ .what = .wall, .n = ours.n });
    try t.expect(s.viewer == null);
    for (0..40) |_| if (!s.focused(ours)) try p.press(.tab, .{});
    try p.press(.enter, .{});
    try t.expect(s.viewer != null);
    try p.press(.right, .{});
    try p.press(.escape, .{});
    try t.expect(s.viewer == null);
    try t.expectEqualStrings(was.slice(), s.choices().wallName());
    // The keys are where they were.
    try t.expect(s.focused(ours));
    try p.press(.enter, .{});
    try p.press(.left, .{});
    try p.press(.enter, .{});
    try t.expect(s.viewer == null);
    try t.expect(!std.mem.eql(u8, was.slice(), s.choices().wallName()));
}

test "the three on the first page: they stay where they are until one comes back" {
    const p = try play();
    defer done(p);
    const s = &p.s;
    const all = s.wallsNow();
    const before = s.threeNow()[0..3].*;
    try t.expectEqualStrings("still", all[before[0]].slice());
    const third: Id = .{ .what = .wall, .n = kit.hash(all[before[2]].slice()) };
    try p.click(third);
    try t.expectEqualStrings(all[before[2]].slice(), s.choices().wallName());
    try t.expectEqualSlices(usize, &before, s.threeNow());
    s.go(.panel);
    s.go(.look);
    try p.draw();
    try t.expectEqualSlices(usize, &.{ before[2], before[0], before[1] }, s.threeNow());
    // A name in the file that is nobody's: the first of ours stands there.
    var c = s.choices().*;
    c.wall.name = "own:gone.png";
    c.wall.used = &.{ "nobody", "own:gone.png" };
    s.app.store.set(c);
    s.go(.panel);
    s.go(.look);
    try p.draw();
    try t.expectEqualStrings("still", all[s.threeNow()[0]].slice());
}

test "all wallpapers: the parts of the list, the search, the keys, and one's own taken away and brought back" {
    const p = try play();
    defer done(p);
    const s = &p.s;
    try p.walls(.{ 1320, 900 });
    const ours = s.wallsNow().len;
    try t.expectEqual(ours, s.shelfNow().len);
    try t.expectEqual(1, s.shelved(.used));
    try t.expectEqual(0, s.shelved(.own));
    // One alone is used at once; of many, none.
    try p.bring(&.{"Beach"});
    try t.expectEqualStrings("Beach", pictures.titleOf(s.choices().wallName()));
    try t.expectEqual(.own, s.shelf);
    try p.bring(&.{ "Hill", "Lake", "Town" });
    try t.expectEqual(4, s.shelfNow().len);
    try t.expectEqual(ours + 4, s.wallsNow().len);
    // The search looks at the part that is shown.
    _ = p.keyDown(.f, .{ .ctrl = true }, .pressed);
    try p.write("LAK");
    try t.expectEqual(1, s.shelfNow().len);
    try p.press(.down, .{});
    try p.press(.enter, .{});
    try t.expectEqualStrings("Lake", pictures.titleOf(s.choices().wallName()));
    // The one in use goes: another takes its place, and with Undo it is there again.
    s.clearSearch();
    try p.draw();
    s.focus = .{ .what = .wall, .n = kit.hash(s.choices().wallName()) };
    const lake: @import("../app.zig").Name = .of(s.choices().wallName());
    try p.press(.delete, .{});
    try t.expectEqual(3, s.shelfNow().len);
    try t.expectEqualStrings("still", s.choices().wallName());
    try t.expect(s.focus.?.what == .wall and s.focus.?.n != kit.hash(lake.slice()));
    try p.click(.{ .what = .undo });
    try t.expectEqual(4, s.shelfNow().len);
    try t.expectEqualStrings(lake.slice(), s.choices().wallName());
    // The arrows go from picture to picture, up and down by a whole row.
    s.shelve(.all);
    try p.draw();
    const at = struct {
        fn at(q: *state.Settings) usize {
            return for (q.order.items, 0..) |i, j| {
                if (kit.hash(q.wallsNow()[i].slice()) == q.focus.?.n) break j;
            } else 99;
        }
    }.at;
    s.focus = .{ .what = .wall, .n = kit.hash(s.wallsNow()[s.order.items[0]].slice()) };
    try p.draw();
    try p.press(.right, .{});
    try p.press(.right, .{});
    try t.expectEqual(2, at(s));
    try t.expect(s.columns > 2);
    try p.press(.down, .{});
    try t.expectEqual(2 + s.columns, at(s));
    try p.press(.up, .{});
    try p.press(.left, .{});
    try t.expectEqual(1, at(s));
    try p.press(.end, .{});
    try p.press(.right, .{});
    try t.expectEqual(ours + 3, at(s));
    // One of ours stays, whatever is pressed.
    s.shelve(.all);
    try p.draw();
    s.focus = .{ .what = .wall, .n = kit.hash("still") };
    try p.press(.delete, .{});
    try t.expectEqual(ours + 4, s.wallsNow().len);
    // Tab: the pictures are one stop, and never two times.
    var walls_seen: usize = 0;
    s.focus = null;
    try p.draw();
    for (0..20) |_| {
        try p.press(.tab, .{});
        if (s.focus.?.what == .wall) walls_seen += 1;
        if (s.focus.?.what == .search and walls_seen > 0) break;
    }
    try t.expectEqual(1, walls_seen);
    try p.press(.escape, .{});
    try t.expect(s.asks.close);
}

test "the lock screen: what is chosen there, and a wallpaper of its own" {
    const p = try play();
    defer done(p);
    const s = &p.s;
    var first = s.choices().*;
    first.wall.name = "horizon";
    s.app.store.set(first);
    s.go(.lock);
    try p.draw();
    const names = (try row(p, .lock_layout)).kind.minis.names;
    try t.expectEqualStrings("Side by side", names[@backingInt(@as(@TypeOf(s.choices().lock.layout), .beside))]);
    try t.expectEqualStrings("Large clock", names[@backingInt(@as(@TypeOf(s.choices().lock.layout), .large))]);
    // The cards from left to right are the layouts as the lock screen itself knows them.
    const r = try p.where(.{ .what = .lock_layout });
    for ([_]struct { f32, @TypeOf(s.choices().lock.layout) }{ .{ 0.5, .large }, .{ 0.84, .small }, .{ 0.16, .beside } }) |q| {
        try p.clickAt(r.x + r.w * q[0], r.y + r.h / 2);
        try t.expectEqual(q[1], s.choices().lock.layout);
    }
    try t.expect(!s.choices().lock.seconds and s.choices().lock.sleep);
    try p.click(.{ .what = .lock_seconds });
    try p.click(.{ .what = .lock_sleep });
    try t.expect(s.choices().lock.seconds and !s.choices().lock.sleep);
    // The words of messages only on their word, and only if there are messages.
    try t.expect(s.choices().lock.messages and !s.choices().lock.previews and !(try row(p, .lock_previews)).off);
    try p.click(.{ .what = .lock_previews });
    try t.expect(s.choices().lock.previews);
    try p.click(.{ .what = .lock_messages });
    try t.expect(!s.choices().lock.messages and (try row(p, .lock_previews)).off);
    try t.expect(s.choices().lock.music);
    try p.click(.{ .what = .lock_music });
    try t.expect(!s.choices().lock.music);
    for (pages.locks, 0..) |q, i| {
        s.set(.{ .what = .lock_dark }, .{ .pick = i });
        try t.expectEqual(q, s.choices().lock.dark);
    }
    // One of its own begins as the desktop's, and the desktop keeps what it has.
    try t.expectError(error.NoSuchRow, row(p, .wall));
    const desktop: @import("../app.zig").Name = .of(s.choices().wallName());
    try p.click(.{ .what = .lock_same });
    try t.expectEqualStrings(desktop.slice(), s.choices().lock.wall);
    const other = s.wallsNow()[s.threeNow()[2]];
    try p.click(.{ .what = .wall, .n = kit.hash(other.slice()) });
    try t.expectEqualStrings(other.slice(), s.choices().lock.wall);
    try t.expectEqualStrings(desktop.slice(), s.choices().wallName());
    // On the desktop's page it is the desktop's that is marked and changed.
    s.go(.look);
    try p.draw();
    try t.expectEqualStrings(desktop.slice(), s.wallNow());
    s.go(.lock);
    try p.draw();
    try t.expectEqualStrings(other.slice(), s.wallNow());
    try p.click(.{ .what = .lock_same });
    try t.expectEqualStrings("", s.choices().lock.wall);
    try t.expectError(error.NoSuchRow, row(p, .wall));
}

test "all wallpapers, for the desktop or for the lock screen: one's own goes from both and comes back to both" {
    const p = try play();
    defer done(p);
    const s = &p.s;
    try p.walls(.{ 1320, 900 });
    try p.bring(&.{"Beach"});
    const beach: @import("../app.zig").Name = .of(s.choices().wallName());
    try t.expectEqualStrings("", s.choices().lock.wall);
    const r = try p.where(.{ .what = .whom });
    try p.clickAt(r.right() - 20, r.y + r.h / 2);
    try t.expect(s.for_lock);
    // It has none of its own yet: the desktop's is marked.
    try t.expectEqualStrings(beach.slice(), s.wallNow());
    try p.bring(&.{"Hill"});
    const hill: @import("../app.zig").Name = .of(s.choices().lock.wall);
    try t.expectEqualStrings("Hill", pictures.titleOf(hill.slice()));
    try t.expectEqualStrings(beach.slice(), s.choices().wallName());
    // The lock screen's own goes: it has the desktop's again.
    s.focus = .{ .what = .wall, .n = kit.hash(hill.slice()) };
    try p.press(.delete, .{});
    try t.expectEqualStrings("", s.choices().lock.wall);
    try t.expectEqualStrings(beach.slice(), s.choices().wallName());
    try p.click(.{ .what = .undo });
    try t.expectEqualStrings(hill.slice(), s.choices().lock.wall);
    try t.expectEqualStrings(beach.slice(), s.choices().wallName());
    // One that both have.
    var c = s.choices().*;
    c.lock.wall = c.wallName();
    s.app.store.set(c);
    try p.draw();
    s.focus = .{ .what = .wall, .n = kit.hash(beach.slice()) };
    try p.press(.delete, .{});
    try t.expectEqualStrings("", s.choices().lock.wall);
    try t.expectEqualStrings("still", s.choices().wallName());
    try p.click(.{ .what = .undo });
    try t.expectEqualStrings(beach.slice(), s.choices().lock.wall);
    try t.expectEqualStrings(beach.slice(), s.choices().wallName());
}

test "fonts and the size of words" {
    const p = try play();
    defer done(p);
    const s = &p.s;
    defer kit.setLarger(1);
    s.go(.type);
    try p.draw();
    try p.click(.{ .what = .font });
    try p.write("noto");
    try p.press(.enter, .{});
    try t.expectEqualStrings("Noto Sans", s.choices().text.font);
    try t.expectEqual(2, (try row(p, .font)).kind.select.now);
    // Another size counts at once, for every word there is.
    const words = "Everything is measured";
    const style = @import("parts.zig").faces.label;
    const was = kit.measure(&p.fonts, style, words);
    s.set(.{ .what = .text_size }, .{ .pick = 2 });
    try t.expectApproxEqRel(was * 16.0 / 14.0, kit.measure(&p.fonts, style, words), 0.001);
    // One that isn't here any more: the list says what stands in for it.
    var c = s.choices().*;
    c.text.font = "Taken away";
    s.app.store.set(c);
    s.stir();
    try p.draw();
    try t.expectEqual(1, (try row(p, .font)).kind.select.now);
    s.go(.look);
    try p.draw();
    for (s.rowsNow()) |g| for (g.rows) |r| if (r.kind == .jump and r.kind.jump.page == .type) try t.expectEqualStrings("Inter", r.kind.jump.value);
    // As long as nobody said what there is, nothing is offered.
    try s.families.hear("");
    s.go(.type);
    try p.draw();
    try t.expectError(error.NoSuchRow, row(p, .font));
}

test "every page with the largest words, in the smallest window" {
    const p = try play();
    defer done(p);
    const s = &p.s;
    defer kit.setLarger(1);
    scenes.radio(s);
    s.set(.{ .what = .side }, .{ .pick = 1 });
    s.set(.{ .what = .text_size }, .{ .pick = 2 });
    try p.h.resize(@import("view.zig").min_size);
    for (std.enums.values(Page)) |page| {
        if (!pages.there(s, page)) continue;
        errdefer std.debug.print("{t}\n", .{page});
        s.go(page);
        try p.draw();
        for (s.stops.items) |q| try t.expect(q.r.x >= 0 and q.r.right() <= 600.5);
    }
}

test "the page that is open is in sight in the list, in a window of any height" {
    const p = try play();
    defer done(p);
    const s = &p.s;
    const sees = struct {
        fn sees(q: *Play) !bool {
            var b: [40]u8 = undefined;
            const r = (try q.h.handle(try std.fmt.bufPrint(&b, "page{x}", .{@backingInt(q.s.page)}))).rect;
            return r.y >= q.s.nav.area.y and r.bottom() <= q.s.nav.area.bottom();
        }
    }.sees;
    s.go(pages.list[pages.list.len - 1].page);
    try p.draw();
    try t.expect(s.nav.most == 0 and try sees(p));
    try p.h.resize(@import("view.zig").min_size);
    try p.draw();
    try t.expect(s.nav.most > 100 and try sees(p));
    // By hand it goes where it likes, and stays there.
    s.nav.wheel(&s.app, -1000);
    try p.draw();
    try t.expect(s.nav.to == 0 and !try sees(p));
    s.go(.look);
    try p.draw();
    try t.expect(try sees(p));
}

test "a narrow window: the list closes, and the search box opens over the page" {
    const p = try play();
    defer done(p);
    const s = &p.s;
    const rail = &s.rail;
    try p.h.resize(.{ 761, 700 });
    try p.draw();
    try t.expectEqual(252, s.scroll.area.x);
    try p.h.resize(.{ 760, 700 });
    try p.frame();
    // In one movement, not with a jump.
    p.h.advance(60 * ms);
    try p.frame();
    try t.expect(s.scroll.area.x > 56 and s.scroll.area.x < 252);
    try p.draw();
    try t.expectEqual(56, s.scroll.area.x);
    try t.expectEqual(0, rail.words.target);
    const top = s.scroll.area.y;
    // Its signs are pressed as its rows are.
    try p.clickAt(28, 147);
    try t.expectEqual(.panel, s.page);
    try p.clickAt(28, 62);
    try t.expect(s.focused(.{ .what = .search }) and s.scroll.area.y > top);
    const box = for (s.stops.items) |q| {
        if (q.id.what == .search) break q.r;
    } else return error.NotThere;
    try t.expectEqual(742, box.w);
    try p.write("zzzzz");
    // While there are words in it, a press beside it closes nothing.
    try p.clickAt(400, 690);
    try t.expect(s.scroll.area.y > top and s.field.text().len == 5);
    try p.press(.escape, .{});
    try p.press(.escape, .{});
    try t.expectEqual(top, s.scroll.area.y);
    try p.clickAt(28, 62);
    try p.clickAt(400, 690);
    try t.expect(s.focus == null and s.scroll.area.y == top);
    // Wide again: all of it is back.
    try p.h.resize(@import("view.zig").start_size);
    try p.draw();
    try t.expect(s.scroll.area.x == 252 and rail.words.target == 1);
}

test "the time zone: a password is asked for only if one would help" {
    const p = try play();
    defer done(p);
    const s = &p.s;
    s.go(.time);
    try p.draw();
    const hear = struct {
        fn hear(q: *@TypeOf(p.*), said: []const u8) !void {
            q.s.job.said.clearRetainingCapacity();
            try q.s.job.said.appendSlice(q.s.app.gpa, said);
            q.s.ended(false);
            try q.draw();
        }
    }.hear;
    s.doing = .zone;
    s.want = .of("Europe/Lisbon");
    s.zone = s.want;
    try hear(p, "Failed to set time zone: Invalid time zone");
    try t.expect(s.dialog == null);
    try t.expectEqual(.nothing, s.doing);
    try t.expectEqualStrings("", s.want.slice());
    // The row says again how it really is.
    try t.expect(!std.mem.eql(u8, "Europe/Lisbon", s.zone.slice()));
    try t.expectEqualStrings("Couldn’t change the time zone. Try again.", s.snack.words.slice());
    s.doing = .zone;
    s.want = .of("Europe/Lisbon");
    try hear(p, "Failed to set time zone: Interactive authentication required.");
    const a = &s.dialog.?.ask;
    try t.expect(a.state == .waits);
    try hear(p, "Sorry, try again.\nsudo: 1 incorrect password attempt");
    try t.expect(a.state == .wrong and a.fault == .password and a.tries == 1);
    // It was right, but the other program failed.
    try hear(p, "\x06Failed to set time zone: Input/output error");
    try t.expect(a.fault == .broken and a.tries == 1 and s.doing == .zone);
    s.answer(false);
    try t.expect(s.doing == .nothing);
}

test "another password: its question, and that it goes with all that was typed" {
    const p = try play();
    defer done(p);
    const s = &p.s;
    const q = &s.change_password;
    // From the menu behind the name in the panel.
    s.bring("nothing");
    try t.expect(s.dialog == null);
    s.bring("password");
    try t.expect(s.page == .users and s.dialog.?.what == .password);
    s.answer(false);
    try p.draw();
    try p.click(.{ .what = .password });
    const d = &s.dialog.?;
    try t.expect(d.what == .password and !d.ready and s.focus == null);
    try t.expectEqualStrings("Change your password", d.title.slice());
    try p.write("old");
    try t.expect(d.ready);
    // Nobody is there who could try it: that isn't the person's mistake.
    try p.press(.enter, .{});
    try t.expect(d.ask.state == .wrong and d.ask.fault == .unchecked and d.ask.tries == 0 and q.step == .now);
    q.step = .new;
    try p.write("new one");
    try p.press(.enter, .{});
    try t.expect(q.step == .again and d.ask.secret.len == 0);
    try t.expectEqualStrings("Confirm your new password", d.title.slice());
    try p.write("another");
    try p.press(.enter, .{});
    try t.expect(q.step == .new and d.ask.state == .wrong and s.dialog != null);
    try t.expectEqualStrings("Choose a new password", d.title.slice());
    // While it is being changed there is no way back: it ends in a moment.
    try p.write("new one");
    try p.press(.enter, .{});
    d.ask.state = .trying;
    try p.press(.escape, .{});
    try t.expect(s.dialog != null);
    d.ask.state = .waits;
    try p.press(.escape, .{});
    try t.expect(s.dialog == null and q.step == .now and q.new.len == 0);
    for (q.new.buf) |c| try t.expectEqual(0, c);
}

test "to be logged in without a password is asked for with one" {
    const p = try play();
    defer done(p);
    const s = &p.s;
    s.go(.users);
    s.doing = .itself;
    s.itself = true;
    s.want = .of("on");
    s.job.said.clearRetainingCapacity();
    try s.job.said.appendSlice(s.app.gpa, "Interactive authentication required.");
    s.ended(false);
    try t.expect(s.dialog.?.what == .admin and s.doing == .itself);
    try t.expectEqualStrings("Turn on automatic login?", s.dialog.?.title.slice());
    try p.draw();
    s.answer(false);
    try t.expect(s.doing == .nothing and s.want.len == 0);
    s.doing = .itself;
    s.ended(true);
    try t.expect(s.dialog == null and s.doing == .nothing);
}

test "going back is asked for with its day, and with a password" {
    const p = try play();
    defer done(p);
    const s = &p.s;
    s.go(.back);
    try p.draw();
    s.asking(.go_back, "11");
    const d = &s.dialog.?;
    try t.expect(d.what == .admin and d.secret and std.mem.startsWith(u8, d.title.slice(), "Go back to ") and std.mem.endsWith(u8, d.title.slice(), "?"));
    try t.expectEqualStrings("Go back", d.yes);
    try p.draw();
    s.answer(false);
    try t.expect(s.doing == .nothing and s.dialog == null);
    // One that is gone meanwhile.
    s.asking(.go_back, "12");
    try t.expect(s.dialog == null and s.doing == .nothing);
    // A system without them has the page, and says so; "About" doesn't lead there.
    s.app.gpa.free(s.backs.?);
    s.backs = null;
    s.stir();
    try p.draw();
    s.go(.info);
    try p.draw();
    for (s.rowsNow()) |g| for (g.rows) |r| try t.expect(r.kind != .jump);
}

test "the network: a password that is wrong, then right" {
    const p = try play();
    defer done(p);
    const s = &p.s;
    scenes.radio(s);
    s.go(.net);
    try p.draw();
    const name = "Garden";
    const i = &s.app.internet;
    i.joining = .of(name);
    s.app.joined(name, .{ .fault = .password });
    i.joined = .{ .name = .of(name), .wrong = .{ .fault = .password } };
    try p.draw();
    try t.expect(s.dialog.?.what == .wifi and !s.dialog.?.ready);
    try p.press(.enter, .{});
    try t.expect(s.dialog.?.ask.state == .waits);
    try p.write("wrong one");
    try t.expect(s.dialog.?.ready);
    try p.press(.enter, .{});
    try t.expect(s.dialog.?.ask.state == .trying);
    // While it is tried it can't be tried again.
    try p.press(.enter, .{});
    try t.expect(s.dialog != null);
    i.asks = .{};
    i.joined = .{ .name = .of(name), .wrong = .{ .fault = .password } };
    try p.draw();
    try t.expect(s.dialog.?.ask.state == .wrong and s.dialog.?.ask.all);
    try p.write("right one");
    try p.press(.enter, .{});
    i.joined = .{ .name = .of(name), .wrong = null };
    try p.draw();
    try t.expect(s.dialog == null);
    // Taken back while it is tried: it ends there.
    s.app.joined(name, .{ .fault = .password });
    i.joined = .{ .name = .of(name), .wrong = .{ .fault = .password } };
    try p.draw();
    try p.write("word");
    try p.press(.enter, .{});
    try t.expect(i.asks.join);
    try p.press(.escape, .{});
    try t.expect(s.dialog == null and !i.asks.join and i.joining.len == 0);
}

test "a question that comes while another is open" {
    const p = try play();
    defer done(p);
    const s = &p.s;
    scenes.radio(s);
    s.go(.screen);
    try p.draw();
    s.set(.{ .what = .scale }, .{ .pick = 3 });
    try t.expect(s.dialog.?.what == .display and s.choices().trial != null);
    // The network didn't work out meanwhile: that is said, and the question stays.
    const i = &s.app.internet;
    i.joining = .of("Garden");
    s.app.joined("Garden", .{ .fault = .password });
    i.joined = .{ .name = .of("Garden"), .wrong = .{ .fault = .password } };
    try p.draw();
    try t.expect(s.dialog.?.what == .display);
    try t.expectEqualStrings("Couldn’t connect to Garden. Try again.", s.snack.words.slice());
    // One that has to be asked puts the display back first.
    s.open(.{ .what = .forget, .title = .of("x"), .words = .{}, .yes = "x" });
    try t.expect(s.dialog.?.what == .forget and s.choices().trial == null);
    s.answer(false);
    try t.expect(s.dialog == null);
}

test "every page in every size and look: nothing outside the window, and a part drawn anew is as the whole" {
    const p = try play();
    defer done(p);
    const s = &p.s;
    scenes.radio(s);
    for ([_][2]u32{ @import("view.zig").start_size, .{ 600, 480 }, .{ 900, 1400 } }) |size| {
        try p.h.resize(size);
        for (std.enums.values(Page)) |page| {
            if (!pages.there(s, page)) continue;
            errdefer std.debug.print("{t} at {d}x{d}\n", .{ page, size[0], size[1] });
            s.go(page);
            try p.draw();
            try p.h.expectFullRedraw();
            for (s.stops.items) |q| try t.expect(q.r.x >= 0 and q.r.right() <= @as(f32, @floatFromInt(size[0])) + 0.5);
            // The first thing on it, changed.
            const id = for (s.stops.items) |q| {
                if (q.r.x > s.scroll.area.x and q.id.what != .crumb and q.id.what != .jump and q.id.what != .name) break q.id;
            } else continue;
            s.focus = id;
            s.ringed = true;
            s.act = .{ .id = id, .act = .more };
            s.stir();
            try p.draw();
            try p.h.expectFullRedraw();
            if (s.dialog != null) s.answer(false);
            s.menu = null;
        }
    }
}

test "without motion nothing slides, and nothing moves at rest" {
    const p = try play();
    defer done(p);
    const s = &p.s;
    p.h.ui.setMotion(false);
    s.set(.{ .what = .motion }, .{ .pick = 0 });
    try t.expectEqual(0, s.choices().motion);
    try p.frame();
    try p.frame();
    try t.expect(!p.h.ui.animating);
    s.set(.{ .what = .mode }, .{ .pick = 0 });
    try p.frame();
    try p.frame();
    try t.expect(!p.h.ui.animating);
    try t.expectEqual(null, s.deadline());
}

test "all of it is kept for next time, and another Settings sees it" {
    const p = try play();
    defer done(p);
    p.s.set(.{ .what = .accent }, .{ .pick = 6 });
    p.s.set(.{ .what = .side }, .{ .pick = 1 });
    p.s.set(.{ .what = .keep, .n = kit.hash("slack") }, .{ .on = true });
    p.s.set(.{ .what = .mute, .n = kit.hash("slack") }, .{ .on = false });
    p.s.set(.{ .what = .heard, .n = kit.hash("slack") }, .{ .on = true });
    p.s.set(.{ .what = .corner }, .{ .pick = 0 });
    var other: state.Settings = undefined;
    try other.init(t.allocator, p.s.app.env);
    defer other.deinit();
    const c = other.choices();
    try t.expectEqual(.pink, c.accent);
    try t.expectEqual(.bottom, c.panel.side);
    try t.expectEqual(.bottom_right, c.notify.place.?);
    try t.expect(pages.has(c.tray.keep, "slack") and pages.has(c.notify.muted, "slack") and pages.has(c.notify.through, "slack"));
}

test "a new wallpaper is on the small screen of Displays in the very next picture" {
    const p = try play();
    defer done(p);
    const s = &p.s;
    // Chosen here, and chosen by another program while this page is open.
    for ([_]bool{ false, true }) |elsewhere| {
        s.go(.screen);
        try p.draw();
        const before = try t.allocator.dupe(u32, p.h.pixels);
        defer t.allocator.free(before);
        const other = for (s.wallsNow(), 0..) |*w, i| {
            if (!std.mem.eql(u8, w.slice(), s.choices().wallName())) break i;
        } else return error.OnlyOne;
        if (elsewhere) {
            var there: state.Settings = undefined;
            try there.init(t.allocator, s.app.env);
            defer there.deinit();
            there.set(.{ .what = .wall }, .{ .pick = other });
            // What the window does when it hears that the file is a new one.
            try t.expect(s.app.store.again());
            s.dress();
        } else s.set(.{ .what = .wall }, .{ .pick = other });
        try p.frame();
        const first = try t.allocator.dupe(u32, p.h.pixels);
        defer t.allocator.free(first);
        try t.expect(!std.mem.eql(u32, before, first));
        try p.draw();
        try t.expectEqualSlices(u32, first, p.h.pixels);
    }
}

/// What is seen of the small pictures of `what` now, one copy for each.
fn small(p: *Play, what: What, n: usize, out: [][]u32) !void {
    const r = try p.where(.{ .what = what });
    const across: usize = view.start_size[0];
    const each = (r.w - 14 * @as(f32, @floatFromInt(n - 1))) / @as(f32, @floatFromInt(n));
    for (out[0..n], 0..) |*o, i| {
        // Without the outline of the chosen one.
        const left: usize = @intFromFloat(@ceil(r.x + (each + 14) * @as(f32, @floatFromInt(i)) + 4));
        const wide: usize = @intFromFloat(each - 9);
        const top: usize = @intFromFloat(@ceil(r.y + 4));
        const high: usize = @intFromFloat(r.h - 9);
        o.* = try t.allocator.alloc(u32, wide * high);
        for (0..high) |y| @memcpy(o.*[y * wide ..][0..wide], p.h.pixels[(top + y) * across + left ..][0..wide]);
    }
}

test "what is chosen beside small pictures is seen in every one of them at once" {
    const p = try play();
    defer done(p);
    const s = &p.s;
    for ([_]struct { Page, What, usize, What }{
        .{ .lock, .lock_layout, 3, .lock_seconds },
        .{ .lock, .lock_layout, 3, .lock_messages },
        .{ .lock, .lock_layout, 3, .lock_previews },
        .{ .lock, .lock_layout, 3, .lock_music },
        .{ .bell, .corner, 2, .words },
    }) |q| {
        const page, const what, const n, const one = q;
        s.go(page);
        try p.draw();
        var before: [3][]u32 = undefined;
        try small(p, what, n, &before);
        defer for (before[0..n]) |b| t.allocator.free(b);
        for ([_]bool{ false, true }) |back| {
            const on = switch ((try row(p, one)).kind) {
                .toggle => |v| v,
                else => return error.NoToggle,
            };
            s.set(.{ .what = one }, .{ .on = !on });
            try p.frame();
            var after: [3][]u32 = undefined;
            try small(p, what, n, &after);
            defer for (after[0..n]) |b| t.allocator.free(b);
            for (before[0..n], after[0..n]) |b, a| if (std.mem.eql(u32, b, a) != back) {
                std.debug.print("{t}, {s}\n", .{ one, if (back) "back again" else "changed" });
                return error.NotSeen;
            };
        }
    }
}

test "the small lock screens say what time it is, and only they ask for it" {
    const p = try play();
    defer done(p);
    const s = &p.s;
    try t.expect(!s.clocked);
    s.go(.lock);
    s.set(.{ .what = .lock_seconds }, .{ .on = true });
    try p.draw();
    try t.expect(s.clocked);
    var before: [3][]u32 = undefined;
    try small(p, .lock_layout, 3, &before);
    defer for (before) |b| t.allocator.free(b);
    s.app.now.second += 1;
    s.stir();
    try p.draw();
    var after: [3][]u32 = undefined;
    try small(p, .lock_layout, 3, &after);
    defer for (after) |b| t.allocator.free(b);
    for (before, after) |b, a| try t.expect(!std.mem.eql(u32, b, a));
    // Out of sight they need no time.
    _ = try p.where(.{ .what = .lock_now });
    p.s.scroll.wheel(&s.app, 5000);
    try p.draw();
    const r = for (s.stops.items) |q| {
        if (q.id.what == .lock_layout) break q.r;
    } else return error.NotThere;
    try t.expectEqual(r.bottom() > s.scroll.area.y, s.clocked);
    s.go(.look);
    try p.draw();
    try t.expect(!s.clocked);
}

test "the place of messages: choosing one sends a message there, and so does the button beside its name" {
    const p = try play();
    defer done(p);
    const s = &p.s;
    // With the panel at the bottom they come at the lower right, unless one says otherwise.
    var c = s.choices().*;
    c.panel.side = .bottom;
    s.app.store.set(c);
    s.go(.bell);
    try p.draw();
    try t.expect(!s.asks.note);
    const r = try p.where(.{ .what = .corner });
    try p.clickAt(r.right() - 20, r.y + 20);
    try t.expect(s.choices().notify.place.? == .top_right and s.asks.note);
    s.asks.note = false;
    // The same place once more changes nothing.
    try p.clickAt(r.right() - 20, r.y + 20);
    try t.expect(!s.asks.note);
    try p.click(.{ .what = .note });
    try t.expect(s.asks.note);
    s.asks.note = false;
    s.focus = .{ .what = .corner };
    try p.press(.left, .{});
    try t.expect(s.choices().notify.place.? == .bottom_right and s.asks.note);
}

test "how loud it is can be heard after a slider or a key, for the output only" {
    const p = try play();
    defer done(p);
    const s = &p.s;
    s.go(.sound);
    try p.draw();
    const tap = &s.app.sound.tap;
    s.slid(.{ .what = .out }, 50, false);
    s.slid(.{ .what = .out }, 55, false);
    try t.expect(!tap.done and tap.due == null and tap.from.?.volume == 62);
    s.slid(.{ .what = .out }, 55, true);
    try t.expect(tap.done and s.app.sound.now.chosen(.out).?.volume == 55);
    s.app.chimes.listen(&s.app);
    // Its apps play something here.
    try t.expect(tap.from == null and s.app.chimes.count == 0);
    for (s.app.sound.now.slice()) |*o| if (o.kind == .app) {
        o.muted = true;
    };
    s.nudged(.{ .what = .out }, 60);
    s.nudged(.{ .what = .out }, 65);
    try t.expect(!tap.done and tap.due != null);
    s.app.time = tap.due.?;
    s.app.chimes.listen(&s.app);
    try t.expectEqual(1, s.app.chimes.count);
    // The microphone and one app: nothing to hear.
    s.slid(.{ .what = .in }, 20, true);
    s.nudged(.{ .what = .in }, 25);
    for (s.app.sound.now.slice()) |*o| if (o.kind == .app) {
        s.slid(.{ .what = .volume, .n = o.key }, 20, true);
        o.muted = true;
    };
    s.app.time += second;
    s.app.chimes.listen(&s.app);
    try t.expectEqual(1, s.app.chimes.count);
    // Not so loud as it could be any more: nobody moved a slider.
    s.app.sound.now.chosen(.out).?.volume = 130;
    s.set(.{ .what = .loud }, .{ .on = false });
    s.app.time += second;
    s.app.chimes.listen(&s.app);
    try t.expect(s.app.sound.now.chosen(.out).?.volume == 100 and s.app.chimes.count == 1);
}

test "how a sound device is used is chosen on a page of its own, and each app that records has a slider" {
    const p = try play();
    defer done(p);
    const s = &p.s;
    s.go(.ways);
    try p.draw();
    // The second of the three. Each choice belongs to its own device.
    const card = s.app.sound.now.cardsNow()[1].key;
    s.set(.{ .what = .way, .n = card }, .{ .pick = 1 });
    const asked = s.app.sound.last.?.way;
    try t.expect(asked.card == card and asked.to == 2);
    for (s.app.sound.now.waysNow()) |*w| {
        if (w.card == card) try t.expectEqual(w.key == 2, w.on);
        if (w.card != card and w.on) try t.expectEqual(@as(u64, if (w.card == s.app.sound.now.cardsNow()[0].key) 4 else 2), w.key);
    }
    // One that isn't there any more.
    s.set(.{ .what = .way, .n = 999 }, .{ .pick = 1 });
    s.set(.{ .what = .way, .n = card }, .{ .pick = 77 });
    try t.expectEqual(asked, s.app.sound.last.?.way);
    s.go(.mixer);
    try p.draw();
    s.slid(.{ .what = .recording, .n = 7 }, 20, true);
    try t.expect(s.app.sound.now.find(.rec, 7).?.volume == 20 and s.app.sound.now.find(.app, 7).?.volume == 65);
}

test "each sound of the desktop has its slider and its speaker, and is heard once as loud as it is now" {
    const p = try play();
    defer done(p);
    const s = &p.s;
    s.go(.sound);
    try p.draw();
    const c = &s.app.chimes;
    const all = [_]struct { What, []const u8 }{ .{ .own_sound, "audio-volume-change" }, .{ .message_sound, "message-new-instant" } };
    for (all) |q| {
        const id: Id = .{ .what = q[0] };
        c.count = 0;
        // While it is moved, nothing is written down and nothing is heard.
        s.slid(id, 70, false);
        s.slid(id, 30, false);
        try p.draw();
        try t.expect(c.count == 0);
        s.slid(id, 30, true);
        try t.expect(c.count == 1 and c.last.loud == 30);
        try t.expectEqualStrings(q[1], c.last.name.slice());
        // Off, silently; and on again as it was.
        s.set(id, .press);
        try t.expectEqual(1, c.count);
        s.set(id, .press);
        try t.expect(c.count == 2 and c.last.loud == 30);
        // All the way down is off, and its speaker brings it back.
        s.slid(id, 0, true);
        try t.expectEqual(2, c.count);
        s.set(id, .press);
        try t.expect(c.count == 3 and c.last.loud == 50);
        // Off, and moved: on.
        s.set(id, .press);
        s.slid(id, 40, true);
        try t.expect(c.count == 4 and c.last.loud == 40);
    }
    const now = s.app.choices().sounds;
    try t.expect(now.interaction and now.messages);
    try t.expect(now.loud.interaction == 40 and now.loud.messages == 40);
    // With the keys: once, after the last of them.
    c.count = 0;
    s.nudged(.{ .what = .message_sound }, 41);
    s.nudged(.{ .what = .message_sound }, 42);
    try t.expectEqual(0, c.count);
    s.tick(s.app.time + second);
    try t.expect(c.count == 1 and c.last.loud == 42);
    // An alarm can't be turned off here, and only its beginning is played.
    s.slid(.{ .what = .alarm_sound }, 0, true);
    try t.expectEqual(10, s.app.choices().sounds.loud.alarm);
    try t.expect(c.count == 2 and c.last.long > 0 and c.last.loud == 10);
}

test "a volume is as far along its line as its number says, also one that can't go down to nothing" {
    const p = try play();
    defer done(p);
    const s = &p.s;
    s.go(.sound);
    try p.draw();
    const l = &s.app.choices().sounds.loud;
    for ([_]What{ .message_sound, .alarm_sound }, [_]u8{ 0, 10 }) |what, least| for ([_]f32{ 0.5, 0.25, 0 }, [_]u8{ 50, 25, least }) |part, want| {
        const r = try p.where(.{ .what = what });
        try p.clickAt(r.x + 2 + (r.w - 4) * part, r.y + r.h / 2);
        try p.draw();
        try t.expectEqual(want, if (what == .alarm_sound) l.alarm else l.messages);
    };
}

test "the plate under a choice slides straight along, on every page and at every size of the window" {
    const p = try play();
    defer done(p);
    const s = &p.s;
    for ([_]u32{ 0, 1, 2, 3, 5 }) |more| {
        try p.h.resize(.{ @import("view.zig").start_size[0] + more, @import("view.zig").start_size[1] });
        for ([_]struct { pages.Page, What }{ .{ .panel, .fill }, .{ .panel, .clock }, .{ .panel, .spaces_as }, .{ .look, .windows } }) |x| {
            s.go(x[0]);
            try p.draw();
            const r = p.where(.{ .what = x[1] }) catch continue;
            const x0: usize = @intFromFloat(r.x + 14);
            const x1: usize = @intFromFloat(r.right() - 14);
            const y0: usize = @intFromFloat(r.y + 1.9);
            // The first and the last pixel row of the plate.
            var first: ?[2]usize = null;
            for ([_]f32{ r.right() - 20, r.x + 20 }) |to| {
                p.h.move(to, r.y + r.h / 2);
                try p.draw();
                p.h.press(to, r.y + r.h / 2);
                try p.frame();
                p.h.release(to, r.y + r.h / 2);
                for (0..40) |_| {
                    try p.frame();
                    p.h.advance(8 * std.time.ns_per_ms);
                    const flat = p.h.pixel(x0, y0);
                    var top: usize = 99;
                    var low: usize = 0;
                    for (y0..y0 + 31) |y| for (x0..x1) |q| if (p.h.pixel(q, y) != flat) {
                        top = @min(top, y - y0);
                        low = @max(low, y - y0);
                    };
                    if (first) |f| try t.expectEqual(f, [2]usize{ top, low }) else first = .{ top, low };
                }
            }
        }
    }
}

test "what the search of the desktop is told is what Settings has" {
    const p = try play();
    defer done(p);
    var arena: std.heap.ArenaAllocator = .init(t.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var out: std.Io.Writer.Allocating = .init(a);
    try things.write(&p.s, a, &out.writer);
    const now = out.written();
    const path = try a.print("{s}/../share/ryo-settings.things", .{options.looks});
    const meant = sys.Environ.of(std.testing.environ).get("RYO_MEANT") orelse "";
    var each = std.mem.splitScalar(u8, meant, ',');
    while (each.next()) |w| if (std.mem.eql(u8, w, "things") or std.mem.eql(u8, w, "all")) try std.Io.Dir.cwd().writeFile(t.io, .{ .sub_path = path, .data = now });
    const then = try std.Io.Dir.cwd().readFileAlloc(t.io, path, a, .limited(1 << 20));
    if (!std.mem.eql(u8, now, then)) {
        std.debug.print("Settings has other rows than share/ryo-settings.things says: zig build test-settings -Dmeant=things\n", .{});
        return error.OtherThings;
    }
    // Each of them can be gone to, and is seen there.
    var lines = std.mem.tokenizeScalar(u8, now, '\n');
    while (lines.next()) |line| {
        const with = std.mem.sliceTo(line, '\t');
        errdefer std.debug.print("{s}\n", .{with});
        try t.expectEqual(3, std.mem.countScalar(u8, line, '\t'));
        const at = things.placeOf(with).?;
        p.s.go(.look);
        p.s.bring(with);
        if (!pages.there(&p.s, at.page)) continue;
        try t.expectEqual(at.page, p.s.page);
        if (at.row) |_| try t.expect(p.s.found != null);
    }
}

test "a place nobody knows is none, and a page this computer hasn't is said to be missing" {
    for ([_][]const u8{ "", "nowhere", "mouse/", "mouse/nothing", "mouse/shake.x", "mouse/shake/more", "/", "shortcuts/keys.-1" }) |w| try t.expectEqual(null, things.placeOf(w));
    try t.expect(things.placeOf("shortcuts/keys.3").?.row.?.eql(.{ .what = .keys, .n = 3 }));
    const p = try play();
    defer done(p);
    p.s.bring("nowhere/at.all");
    try t.expectEqual(.look, p.s.page);
    p.s.heard.tray = &.{};
    p.s.bring("tray");
    try t.expectEqual(.panel, p.s.page);
    try t.expectEqualStrings("Background apps isn’t available on this computer.", p.s.snack.words.slice());
    // Nothing that is gone is lit, and the page is there.
    p.s.bring("shortcuts/keys.999");
    try t.expectEqual(.shortcuts, p.s.page);
    try t.expectEqual(null, p.s.found);
}

test "privacy: what an app may is said to the store, and one that can't be stopped alone has no switch" {
    const p = try play();
    defer done(p);
    const s = &p.s;
    s.go(.privacy);
    try p.draw();
    const key = @import("../kit.zig").hash;
    const q = &s.privacy.rights;
    // One that takes the camera by itself says so in place of a switch.
    const obs = try rowOf(p, .camera_app, key("obs"));
    try t.expect(obs.kind == .value and std.mem.find(u8, obs.help, "can’t be turned off alone") != null);
    const call = try rowOf(p, .microphone_app, key("com.discordapp.Discord"));
    try t.expect(call.kind.toggle and call.now.len > 0 and call.help.len == 0);
    try p.click(call.id);
    try t.expectEqual(false, q.of(.microphone, "com.discordapp.Discord"));
    // All of them: theirs stay as they are, and are grey.
    try p.click(.{ .what = .microphone });
    try t.expectEqual(false, q.of(.microphone, "*"));
    try p.draw();
    try t.expect((try rowOf(p, .microphone_app, key("firefox"))).off and (try rowOf(p, .microphone_app, key("firefox"))).kind.toggle);
    try t.expect((try rowOf(p, .microphone_app, key("com.discordapp.Discord"))).now.len == 0);
    try p.click(.{ .what = .camera });
    try t.expectEqual(false, s.privacy.cameras);
    // A camera that isn't on USB stays with who had it open. The page doesn't say that nobody films.
    try p.draw();
    const still = try rowOf(p, .camera_app, key("obs"));
    try t.expect(!still.off and std.mem.eql(u8, still.now, "Still in use") and std.mem.find(u8, still.help, "Close the app") != null);
    // No longer in use, so it says when it was, before why it can't be stopped alone.
    _ = s.privacy.hear(.{ .one = .{ .device = .camera, .app = .of("obs"), .last = 1798033920, .direct = true } });
    _ = s.privacy.hear(.done);
    s.stir();
    try p.draw();
    const then = (try rowOf(p, .camera_app, key("obs"))).help;
    try t.expect(std.mem.startsWith(u8, then, "Last used ") and std.mem.endsWith(u8, then, "Only the switch above stops it."));
    // A PC on which cameras can't be turned off as a whole has no switch that does nothing.
    s.privacy.cameras = null;
    s.stir();
    try p.draw();
    try t.expect((try row(p, .camera)).kind == .value);
    try t.expect(std.mem.endsWith(u8, (try rowOf(p, .camera_app, key("obs"))).help, "It takes the camera without asking, so it can’t be turned off here."));
}

test "privacy: who may record the screen is asked again, and files aren't remembered any more" {
    const p = try play();
    defer done(p);
    const s = &p.s;
    s.go(.privacy);
    try p.draw();
    try p.click((try row(p, .records)).id);
    try t.expectEqual(0, s.privacy.rights.film_count);
    try p.draw();
    try t.expectError(error.NoSuchRow, rowOf(p, .records, null));
    try p.click(.{ .what = .recent });
    try t.expect(!s.choices().recent);
    try p.click(.{ .what = .recent_clear });
    try p.draw();
    try t.expectEqual(.clear_recent, s.dialog.?.what);
}
fn rowOf(p: *Play, what: What, n: ?u64) !*const pages.Row {
    for (p.s.rowsNow()) |g| for (g.rows) |*r| if (r.id.what == what and (n == null or r.id.n == n.?)) return r;
    return error.NoSuchRow;
}
