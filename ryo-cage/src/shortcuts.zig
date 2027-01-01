//! Keys that are for the window program and not for the app in use. They are the ones KDE has on
//! this computer, so hands don't have to learn new ones.

const std = @import("std");
const Edges = @import("arrange.zig").Edges;
const Press = @import("shell.zig").Press;
const Still = @import("still.zig");

pub const Mods = packed struct(u4) { shift: bool = false, ctrl: bool = false, alt: bool = false, meta: bool = false };

pub const Way = enum { left, right, up, down };

pub const Action = union(enum) {
    tile: Edges,
    maximize,
    minimize,
    restore,
    fullscreen,
    close,
    /// The next click ends an app that hangs.
    kill,
    /// Through the windows, the one used last first.
    walk: struct { back: bool = false, same_app: bool = false },
    /// All windows side by side, to click one.
    overview,
    /// Everything away, and back.
    bare,
    /// Another workspace, by its number from 0, or one further.
    go: u8,
    step: Way,
    /// The same, and the window comes along.
    send: u8,
    take: Way,
    /// The window next to this one.
    beside: Way,
    /// The screen is locked.
    lock,
    /// Something of the panel's, if there is one.
    panel: Press,
    /// A picture of the screen, if there is a program that takes it. `at_once`: without choosing.
    capture: struct { way: Still.Way, at_once: bool = false },
};

const sym = struct {
    const tab = 0xff09;
    const back_tab = 0xfe20;
    const escape = 0xff1b;
    const enter = 0xff0d;
    const backspace = 0xff08;
    const left = 0xff51;
    const up = 0xff52;
    const right = 0xff53;
    const down = 0xff54;
    const page_up = 0xff55;
    const page_down = 0xff56;
    const f1 = 0xffbe;
    const print = 0xff61;
    const sys_req = 0xff15;
};

pub const escape = sym.escape;
/// The button on the computer itself, and the keys some keyboards have for sleep.
pub const power = 0x1008ff2a;
pub const sleep = 0x1008ff2f;
pub const sleep_too = 0x1008ffa7;

pub fn wayOf(s: u32) ?Way {
    return switch (s) {
        sym.left => .left,
        sym.right => .right,
        sym.up => .up,
        sym.down => .down,
        else => null,
    };
}

/// The keys that take what is chosen.
pub fn takes(s: u32) bool {
    return s == sym.enter or s == 0xff8d or s == ' ';
}

/// A key with others held down: "Super + Shift + S".
pub const Combo = struct {
    mods: Mods,
    /// What the key means without Shift, as xkb numbers it.
    sym: u32,

    const names = .{
        .{ "Space", ' ' },     .{ "Tab", sym.tab },             .{ "Enter", sym.enter }, .{ "Return", sym.enter },    .{ "Escape", sym.escape },   .{ "Esc", sym.escape },
        .{ "Left", sym.left }, .{ "Right", sym.right },         .{ "Up", sym.up },       .{ "Down", sym.down },       .{ "Page Up", sym.page_up }, .{ "Page Down", sym.page_down },
        .{ "Home", 0xff50 },   .{ "End", 0xff57 },              .{ "Insert", 0xff63 },   .{ "Delete", 0xffff },       .{ "Print", 0xff61 },        .{ "Pause", 0xff13 },
        .{ "Menu", 0xff67 },   .{ "Backspace", sym.backspace }, .{ "Plus", '+' },        .{ "Keypad Enter", 0xff8d },
    };

    /// Null: empty, or nothing that a keyboard has.
    pub fn read(text: []const u8) ?Combo {
        var c: Combo = .{ .mods = .{}, .sym = 0 };
        var parts = std.mem.splitSequence(u8, text, " + ");
        while (parts.next()) |raw| {
            const part = std.mem.trim(u8, raw, " ");
            // The key itself is the last one.
            if (c.sym != 0) return null;
            if (is(part, "Super") or is(part, "Meta")) {
                c.mods.meta = true;
            } else if (is(part, "Ctrl") or is(part, "Control")) {
                c.mods.ctrl = true;
            } else if (is(part, "Alt")) {
                c.mods.alt = true;
            } else if (is(part, "Shift")) {
                c.mods.shift = true;
            } else c.sym = symOf(part) orelse return null;
        }
        return if (c.sym == 0) null else c;
    }

    fn symOf(name: []const u8) ?u32 {
        inline for (names) |x| if (is(name, x[0])) return x[1];
        if (name.len > 1 and name.len <= 3 and (name[0] == 'F' or name[0] == 'f')) if (std.fmt.parseInt(u8, name[1..], 10)) |n| {
            return if (n >= 1 and n <= 24) @as(u32, sym.f1) + n - 1 else null;
        } else |_| {};
        if (name.len == 0 or name.len != std.unicode.utf8ByteSequenceLength(name[0]) catch return null) return null;
        const c: u32 = std.unicode.utf8Decode(name) catch return null;
        // Letters mean their small form; beyond Latin-1 xkb adds a mark.
        return if (c < 0x20) null else if (c < 0x80) std.ascii.toLower(@intCast(c)) else if (c <= 0xff) (if (c >= 0xc0 and c <= 0xde and c != 0xd7) c + 0x20 else c) else c | 0x1000000;
    }

    fn is(a: []const u8, b: []const u8) bool {
        return std.ascii.eqlIgnoreCase(a, b);
    }
};

/// Those a person can change in Settings. Null: none.
pub const Own = struct {
    search: ?Combo = .{ .mods = .{ .meta = true }, .sym = ' ' },
    desktop: ?Combo = .{ .mods = .{ .meta = true }, .sym = 'd' },
    settings: ?Combo = .{ .mods = .{ .meta = true }, .sym = 'i' },
    clipboard: ?Combo = .{ .mods = .{ .meta = true }, .sym = 'v' },
    lock: ?Combo = .{ .mods = .{ .meta = true }, .sym = 'l' },
    capture: ?Combo = .{ .mods = .{ .meta = true, .shift = true }, .sym = 's' },
    close: ?Combo = .{ .mods = .{ .meta = true }, .sym = 'q' },
    fullscreen: ?Combo = .{ .mods = .{ .meta = true, .shift = true }, .sym = 'f' },
    maximize: ?Combo = .{ .mods = .{ .meta = true }, .sym = 'f' },
    minimize: ?Combo = .{ .mods = .{ .meta = true }, .sym = sym.page_down },
    /// The apps that open folders, pages of the web, and commands: those chosen in Settings.
    files: ?Combo = .{ .mods = .{ .meta = true }, .sym = 'e' },
    browser: ?Combo = .{ .mods = .{ .meta = true }, .sym = 'b' },
    terminal: ?Combo = .{ .mods = .{ .meta = true }, .sym = sym.enter },
    overview: ?Combo = .{ .mods = .{ .meta = true }, .sym = 'w' },
    colour: ?Combo = .{ .mods = .{ .meta = true, .shift = true }, .sym = 'c' },

    /// They go before all others. The newest are last here: where somebody had given these keys to something else
    /// before there were such, it stays that way.
    pub fn find(o: *const Own, m: Mods, s: u32, count: u8) ?Action {
        inline for (.{ .{ "search", Action{ .panel = .search } }, .{ "desktop", Action.bare }, .{ "settings", Action{ .panel = .settings } }, .{ "clipboard", Action{ .panel = .clipboard } }, .{ "lock", Action.lock }, .{ "capture", Action{ .capture = .{ .way = .area } } }, .{ "close", Action.close }, .{ "fullscreen", Action.fullscreen }, .{ "maximize", Action.maximize }, .{ "minimize", Action.minimize }, .{ "files", Action{ .panel = .files } }, .{ "browser", Action{ .panel = .browser } }, .{ "terminal", Action{ .panel = .terminal } }, .{ "overview", Action.overview }, .{ "colour", Action{ .capture = .{ .way = .colour } } } }) |x| {
            if (@field(o, x[0])) |c| if (c.sym == s and c.mods == m) return x[1];
        }
        return builtIn(m, s, count);
    }
};

/// `s` is what the key means without Shift and the like. `count` is how many workspaces there are: with a single one
/// there is nowhere to go, and those keys are the apps'.
fn builtIn(m: Mods, s: u32, count: u8) ?Action {
    const meta: Mods = .{ .meta = true };
    const meta_shift: Mods = .{ .meta = true, .shift = true };
    const meta_ctrl: Mods = .{ .meta = true, .ctrl = true };
    const is = struct {
        fn is(a: Mods, b: Mods) bool {
            return a == b;
        }
    }.is;
    switch (s) {
        sym.tab, sym.back_tab => {
            var rest = m;
            rest.shift = false;
            if (is(rest, .{ .alt = true }) or is(rest, meta)) return .{ .walk = .{ .back = m.shift or s == sym.back_tab } };
            return null;
        },
        '`' => {
            var rest = m;
            rest.shift = false;
            return if (is(rest, .{ .alt = true }) or is(rest, meta)) .{ .walk = .{ .back = m.shift, .same_app = true } } else null;
        },
        // The keys on many keyboards that are for nothing else.
        0x1008ff13 => return .{ .panel = .louder },
        0x1008ff11 => return .{ .panel = .quieter },
        0x1008ff12 => return .{ .panel = .mute },
        0x1008ffb2 => return .{ .panel = .mute_mic },
        0x1008ff02 => return .{ .panel = .brighter },
        0x1008ff03 => return .{ .panel = .darker },
        // KDE's, and with Alt GNOME's.
        sym.print, sym.sys_req => {
            if (is(m, .{}) or is(m, meta_shift)) return .{ .capture = .{ .way = .area } };
            if (is(m, .{ .shift = true })) return .{ .capture = .{ .way = .screen, .at_once = true } };
            if (is(m, meta) or is(m, .{ .alt = true })) return .{ .capture = .{ .way = .window, .at_once = true } };
            return null;
        },
        else => {},
    }
    if (wayOf(s)) |way| {
        if (is(m, meta)) return .{ .tile = switch (way) {
            .left => .{ .left = true },
            .right => .{ .right = true },
            .up => .{ .top = true },
            .down => .{ .bottom = true },
        } };
        if (count > 1) {
            if (is(m, meta_ctrl)) return .{ .step = way };
            if (is(m, .{ .meta = true, .ctrl = true, .shift = true })) return .{ .take = way };
        }
        if (is(m, .{ .meta = true, .alt = true })) return .{ .beside = way };
        return null;
    }
    if (s >= sym.f1 and s < sym.f1 + 12) {
        const n = s - sym.f1;
        if (is(m, .{ .alt = true }) and n == 3) return .close;
        if (n < 4 and count > 1 and n < count and (is(m, meta) or is(m, .{ .ctrl = true }))) return .{ .go = @intCast(n) };
        return null;
    }
    if (is(m, meta)) switch (s) {
        sym.page_up => return .maximize,
        sym.backspace => return .restore,
        'n' => return .{ .panel = .news },
        else => {},
    };
    if (is(m, meta_ctrl) and s == sym.escape) return .kill;
    if (s >= '0' and s <= '9') {
        // As they lie on the keyboard: 0 is the tenth.
        const n: u8 = if (s == '0') 9 else @intCast(s - '1');
        if (count < 2 or n >= count) return null;
        if (is(m, meta)) return .{ .go = n };
        if (is(m, meta_shift)) return .{ .send = n };
    }
    return null;
}

test "KDE's keys do what they do in KDE, and nothing else is taken from apps" {
    const t = std.testing;
    const own: Own = .{};
    const find = struct {
        fn find(m: Mods, s: u32, count: u8) ?Action {
            return own.find(m, s, count);
        }
    }.find;
    const meta: Mods = .{ .meta = true };
    try t.expectEqual(Edges{ .left = true }, find(meta, sym.left, 6).?.tile);
    try t.expectEqual(Action.maximize, find(meta, 'f', 6).?);
    try t.expectEqual(Action.fullscreen, find(.{ .meta = true, .shift = true }, 'f', 6).?);
    try t.expectEqual(@as(u8, 5), find(meta, '6', 6).?.go);
    try t.expectEqual(null, find(meta, '7', 6));
    try t.expectEqual(null, find(meta, '0', 9));
    try t.expectEqual(@as(u8, 9), find(meta, '0', 10).?.go);
    try t.expectEqual(Press.search, find(meta, ' ', 6).?.panel);
    try t.expectEqual(Press.louder, find(.{ .shift = true }, 0x1008ff13, 6).?.panel);
    try t.expectEqual(Press.darker, find(.{}, 0x1008ff03, 6).?.panel);
    try t.expectEqual(@as(u8, 2), find(.{ .meta = true, .shift = true }, '3', 6).?.send);
    try t.expectEqual(Way.right, find(.{ .meta = true, .ctrl = true }, sym.right, 6).?.step);
    try t.expectEqual(Action.close, find(.{ .alt = true }, sym.f1 + 3, 6).?);
    try t.expect(find(.{ .alt = true, .shift = true }, sym.tab, 6).?.walk.back);
    // Ctrl+Tab, F-keys, letters and Ctrl+Shift+arrows belong to the app.
    for ([_]struct { Mods, u32 }{
        .{ .{ .ctrl = true }, sym.tab },          .{ .{}, sym.f1 + 3 },                       .{ .{}, 'f' },
        .{ .{ .ctrl = true }, 'f' },              .{ .{ .ctrl = true, .shift = true }, 'q' }, .{ .{ .ctrl = true, .shift = true }, sym.left },
        .{ .{ .ctrl = true }, sym.f1 + 4 },       .{ .{ .alt = true }, sym.left },            .{ .{ .shift = true }, sym.left },
        .{ .{ .meta = true, .alt = true }, 'f' }, .{ .{}, sym.escape },                       .{ .{ .ctrl = true }, '1' },
    }) |x| try t.expectEqual(null, find(x[0], x[1], 6));
    // Without workspaces none of their keys is ours.
    for ([_]struct { Mods, u32 }{
        .{ meta, '1' },                                 .{ .{ .meta = true, .shift = true }, '1' },                     .{ .{ .ctrl = true }, sym.f1 },
        .{ .{ .meta = true, .ctrl = true }, sym.left }, .{ .{ .meta = true, .ctrl = true, .shift = true }, sym.right }, .{ meta, sym.f1 },
    }) |x| {
        try t.expect(find(x[0], x[1], 2) != null);
        try t.expectEqual(null, find(x[0], x[1], 1));
    }
}

test "a person's own keys are read from words, and go before ours" {
    const t = std.testing;
    try t.expectEqual(Combo{ .mods = .{ .meta = true, .shift = true }, .sym = 's' }, Combo.read("Super + Shift + S").?);
    try t.expectEqual(Combo{ .mods = .{ .ctrl = true, .alt = true }, .sym = 0xffff }, Combo.read("ctrl + Alt + Delete").?);
    try t.expectEqual(Combo{ .mods = .{}, .sym = sym.f1 + 11 }, Combo.read("F12").?);
    try t.expectEqual(@as(u32, 'f'), Combo.read("Super + F").?.sym);
    try t.expectEqual(@as(u32, 0xfc), Combo.read("Super + Ü").?.sym);
    try t.expectEqual(@as(u32, 0x1000907), Combo.read("Super + इ").?.sym);
    // As Settings writes them.
    for ("-=,./;'`\\[]") |c| try t.expectEqual(@as(u32, c), Combo.read(&[_]u8{ 'A', 'l', 't', ' ', '+', ' ', c }).?.sym);
    for ([_][]const u8{ "Return", "Keypad Enter", "Backspace", "Page Up", "Menu", "Insert", "Plus" }) |name| try t.expect(Combo.read(name) != null);
    for ([_][]const u8{ "", "Super", "Super + ", "S + Super", "Super + F25", "Super + Nothing", " + ", "\xff" }) |bad| try t.expectEqual(null, Combo.read(bad));
    const meta: Mods = .{ .meta = true };
    const own: Own = .{ .search = Combo.read("Super + F"), .desktop = null, .clipboard = Combo.read("Ctrl + Alt + H") };
    try t.expectEqual(Press.clipboard, (Own{}).find(meta, 'v', 6).?.panel);
    try t.expectEqual(Press.clipboard, own.find(.{ .ctrl = true, .alt = true }, 'h', 6).?.panel);
    try t.expectEqual(null, own.find(meta, 'v', 6));
    try t.expectEqual(Press.search, own.find(meta, 'f', 6).?.panel);
    try t.expectEqual(null, own.find(meta, 'd', 6));
    try t.expectEqual(null, own.find(meta, ' ', 6));
    try t.expectEqual(Press.settings, own.find(meta, 'i', 6).?.panel);
    // The apps used most. Somebody who has one of these keys for something else keeps it.
    for ([_]struct { u32, Press }{ .{ 'e', .files }, .{ 'b', .browser }, .{ sym.enter, .terminal } }) |x| {
        try t.expectEqual(x[1], own.find(meta, x[0], 6).?.panel);
        try t.expectEqual(null, own.find(.{}, x[0], 6));
    }
    try t.expectEqual(Press.clipboard, (Own{ .clipboard = Combo.read("Super + E") }).find(meta, 'e', 6).?.panel);
    // What a window does can be on other keys, and the old ones are the apps' then. Alt+F4 always closes one.
    const big: Mods = .{ .meta = true, .shift = true };
    const mine: Own = .{ .close = Combo.read("Super + W"), .fullscreen = Combo.read("F11"), .maximize = null, .minimize = Combo.read("Super + M") };
    try t.expectEqual(Action.close, own.find(meta, 'q', 6).?);
    try t.expectEqual(null, own.find(big, 'q', 6));
    try t.expectEqual(Action.close, mine.find(meta, 'w', 6).?);
    try t.expectEqual(Action.close, mine.find(.{ .alt = true }, sym.f1 + 3, 6).?);
    try t.expectEqual(Action.fullscreen, mine.find(.{}, sym.f1 + 10, 6).?);
    try t.expectEqual(Action.minimize, mine.find(meta, 'm', 6).?);
    for ([_]struct { Mods, u32 }{ .{ meta, 'q' }, .{ big, 'f' }, .{ meta, 'f' }, .{ meta, sym.page_down } }) |x| try t.expectEqual(null, mine.find(x[0], x[1], 6));
}
