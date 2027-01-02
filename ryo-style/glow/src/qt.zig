//! What Qt's and KDE's programs look like. Inside they are Breeze, KDE's own style; the colours, the words and the
//! icons are RyOS's. Nothing is changed in Breeze or in them for it. They look for three files, and find ours:
//!
//! - `kdeglobals`, in every folder of `$XDG_CONFIG_DIRS`. Qt has its own reader of it, for which the session sets
//!   `QT_QPA_PLATFORMTHEME=kde` and `KDE_SESSION_VERSION=6`. What the person has in `~/.config/kdeglobals` counts more.
//! - `BreezeDark.colors` and `BreezeLight.colors`, in the folder `color-schemes` of every folder of `$XDG_DATA_DIRS`. KDE's
//!   programs take one of these two on any desktop but KDE's (KColorSchemeManager), and the first folder that has one wins.
//!
//! The session (`/usr/lib/ryo/session`) puts our two folders first in those lists. Programs that run hear of a change from
//! the portal (looks_portal.zig), so the files have to be written before that is told.

const std = @import("std");
const zui = @import("zui");
const look = @import("look.zig");
const prefs = @import("prefs.zig");
const sys = zui.os.sys;
const files = zui.os.private_file;
const Color = zui.draw.Color;
const Writer = std.Io.Writer;

/// In the state folder of the person. The session says the same names.
const folder = "ryo/looks";

/// All of it that a choice changes.
pub const Look = struct { light: bool, accent: prefs.Accent, text: *const prefs.Prefs.Text, recent: bool = true };

/// The grounds of a program, from the window's frame inwards, and the words on them.
const Tones = struct {
    /// ryo-cage's bar over a window (its style.zig), so that a menu bar under it goes on in the same colour.
    bar: Color,
    bar_idle: Color,
    /// As the list at the left and the page have it in our own apps.
    window: Color,
    page: Color,
    button: Color,
    pal: look.Pal,

    fn of(light: bool, accent: prefs.Accent) Tones {
        const p: look.Pal = .of(light, accent);
        if (!light) if (accent.set()) |s| if (s.night) |n| return .{
            .bar = .hex(n.bar),
            .bar_idle = .hex(n.bar_idle),
            .window = .hex(n.window),
            .page = .hex(n.page),
            .button = Color.hex(n.window).mix(p.ink, 0.08),
            .pal = p,
        };
        const window: Color = .hex(if (light) 0xf2f4f5 else 0x1d2123);
        return .{
            .bar = .hex(if (light) 0xebeef0 else 0x202427),
            .bar_idle = .hex(if (light) 0xf4f6f7 else 0x1a1e20),
            .window = window,
            .page = .hex(if (light) 0xffffff else 0x181b1d),
            .button = if (light) .hex(0xfbfcfd) else window.mix(p.ink, 0.08),
            .pal = p,
        };
    }
};

fn number(w: *Writer, name: []const u8, c: Color) !void {
    try w.print("{s}={d},{d},{d}\n", .{ name, byte(c.r), byte(c.g), byte(c.b) });
}
fn byte(v: f32) u8 {
    return @intFromFloat(@round(std.math.clamp(v, 0, 1) * 255));
}

/// One of KDE's sets: what lies on one kind of ground.
fn set(w: *Writer, t: *const Tones, name: []const u8, ground: Color) !void {
    const p = &t.pal;
    const picked = std.mem.eql(u8, name, "Selection");
    const ink = if (picked) p.hot_ink else p.ink;
    try w.print("[Colors:{s}]\n", .{name});
    try number(w, "BackgroundNormal", ground);
    try number(w, "BackgroundAlternate", if (picked) ground else ground.mix(p.ink, 0.03));
    try number(w, "ForegroundNormal", ink);
    try number(w, "ForegroundInactive", if (picked) ink else p.sub);
    for ([_][]const u8{ "ForegroundActive", "ForegroundLink", "ForegroundVisited" }) |n| try number(w, n, if (picked) ink else p.cool);
    for ([_][]const u8{ "ForegroundNegative", "ForegroundNeutral" }) |n| try number(w, n, if (picked) ink else p.warn);
    try number(w, "ForegroundPositive", if (picked) ink else p.good);
    for ([_][]const u8{ "DecorationFocus", "DecorationHover" }) |n| try number(w, n, p.cool);
    try w.writeByte('\n');
}

fn colors(w: *Writer, light: bool, accent: prefs.Accent) !void {
    const t: Tones = .of(light, accent);
    try set(w, &t, "Window", t.window);
    try set(w, &t, "View", t.page);
    try set(w, &t, "Button", t.button);
    try set(w, &t, "Selection", t.pal.hot);
    try set(w, &t, "Tooltip", t.pal.pop);
    try set(w, &t, "Complementary", t.bar);
    try set(w, &t, "Header", t.bar);
    try set(w, &t, "Header][Inactive", t.bar_idle);
    // What can't be used is paler, and a window that isn't in use keeps its colours, as with us.
    try w.writeAll(
        \\[ColorEffects:Disabled]
        \\ColorAmount=0
        \\ColorEffect=0
        \\ContrastAmount=0.6
        \\ContrastEffect=1
        \\IntensityAmount=0
        \\IntensityEffect=0
        \\
        \\[ColorEffects:Inactive]
        \\ChangeSelectionColor=false
        \\Enable=false
        \\
        \\[KDE]
        \\contrast=4
        \\
        \\
    );
}

/// `BreezeDark.colors` or `BreezeLight.colors`.
fn scheme(w: *Writer, light: bool, accent: prefs.Accent) !void {
    const name = if (light) "Light" else "Dark";
    try colors(w, light, accent);
    try w.print("[General]\nColorScheme=Breeze{s}\nName=RyOS {s}\n", .{ name, name });
}

/// What Qt calls the light or the dark set. It takes from the name which of both it is.
pub fn named(light: bool) []const u8 {
    return if (light) "RyoLight" else "RyoDark";
}

fn globals(w: *Writer, l: *const Look) !void {
    try colors(w, l.light, l.accent);
    try w.print("[General]\nColorScheme={s}\nwidgetStyle=breeze\n", .{named(l.light)});
    // Our words are 14 high, which is 10.5 points; the smallest are 12.
    const points = 10.5 * l.text.size.factor();
    for ([_][]const u8{ "font", "menuFont", "toolBarFont" }) |n| try font(w, n, l.text.font, points);
    try font(w, "smallestReadableFont", l.text.font, 9 * l.text.size.factor());
    try font(w, "fixed", l.text.mono, points);
    try w.print("\n[Icons]\nTheme={s}\n", .{iconsOf(l.accent)});
    // KDE's programs look here before they write down which file was opened, and so do ours (apps/shared/recent.zig in RyOS).
    if (!l.recent) try w.writeAll("\n[RecentDocuments]\nUseRecent=false\n");
}
/// The icon theme that belongs to the colours: Ember, or the one with the same drawings in quiet colours.
pub fn iconsOf(accent: prefs.Accent) [:0]const u8 {
    return if (accent.quiet()) "Ember-Muted" else "Ember";
}
/// For programs that look for the icon theme where GTK keeps it, as Files and Search do.
fn gtk(w: *Writer, l: *const Look) !void {
    try w.print("[Settings]\ngtk-icon-theme-name={s}\n", .{iconsOf(l.accent)});
}
/// As Qt 6 writes a font down (QFont::toString): 400 is "regular", and all behind it is as it is by itself.
fn font(w: *Writer, key: []const u8, name: []const u8, points: f32) !void {
    // A comma would end the name.
    if (std.mem.findAny(u8, name, ",\"\\\n") != null) return;
    try w.print("{s}={s},{d:.2},-1,5,400,0,0,0,0,0,0,0,0,0,0,1\n", .{ key, name, points });
}

/// Writes the files, if they say something else. What can't be written stays as it was.
pub fn dress(env: sys.Environ, l: Look) void {
    const top = (sys.appFolder(env, "XDG_STATE_HOME", ".local/state", folder) catch null) orelse return;
    var buf: [8192]u8 = undefined;
    for ([_]struct { []const u8, []const u8, enum { globals, gtk, dark, light } }{
        .{ "config", "kdeglobals", .globals },
        .{ "config/gtk-4.0", "settings.ini", .gtk },
        .{ "share/color-schemes", "BreezeDark.colors", .dark },
        .{ "share/color-schemes", "BreezeLight.colors", .light },
    }) |f| {
        var w: Writer = .fixed(&buf);
        (switch (f[2]) {
            .globals => globals(&w, &l),
            .gtk => gtk(&w, &l),
            .dark => scheme(&w, false, l.accent),
            .light => scheme(&w, true, l.accent),
        }) catch unreachable;
        const in = sys.Path.join(&.{ top.slice(), f[0] }) catch return;
        const path = sys.Path.join(&.{ in.slice(), f[1] }) catch return;
        var was_buf: [buf.len + 1]u8 = undefined;
        var fixed: std.heap.FixedBufferAllocator = .init(&was_buf);
        if (files.readAlloc(fixed.allocator(), path.z(), buf.len, null)) |was| {
            if (std.mem.eql(u8, was, w.buffered())) continue;
        } else |_| {}
        sys.makePath(in.slice(), 0o700) catch return;
        files.replace(path.slice(), w.buffered()) catch return;
    }
}

const testing = std.testing;

/// The value of `key` in the group `[name]`.
fn told(text: []const u8, name: []const u8, key: []const u8) ?[]const u8 {
    var here = false;
    var lines = std.mem.splitScalar(u8, text, '\n');
    while (lines.next()) |l| {
        if (l.len > 0 and l[0] == '[') here = std.mem.eql(u8, std.mem.trim(u8, l, "[]"), name);
        if (here and std.mem.startsWith(u8, l, key) and l.len > key.len and l[key.len] == '=') return l[key.len + 1 ..];
    }
    return null;
}

test "Qt's programs find our colours, words and icons, and a file is only written when it says something new" {
    const dir = try files.testing_dir.make("ryo-qt");
    defer files.testing_dir.removeTree(dir.slice()) catch {};
    var line: [300]u8 = undefined;
    const block = [_:null]?[*:0]const u8{(try std.fmt.bufPrintSentinel(&line, "XDG_STATE_HOME={s}", .{dir.slice()}, 0)).ptr};
    const env: sys.Environ = .{ .block = &block };
    const read = struct {
        fn read(d: *const sys.Path, name: []const u8, seen: *sys.Version) ![]u8 {
            return files.readAlloc(testing.allocator, (try sys.Path.join(&.{ d.slice(), folder, name })).z(), 9000, seen);
        }
    }.read;
    var seen: [4]sys.Version = undefined;
    const text: prefs.Prefs.Text = .{};
    dress(env, .{ .light = false, .accent = .pond, .text = &text });
    const dark = try read(&dir, "config/kdeglobals", &seen[0]);
    defer testing.allocator.free(dark);
    try testing.expectEqualStrings("24,27,29", told(dark, "Colors:View", "BackgroundNormal").?);
    try testing.expectEqualStrings("RyoDark", told(dark, "General", "ColorScheme").?);
    try testing.expectEqualStrings("Inter,10.50,-1,5,400,0,0,0,0,0,0,0,0,0,0,1", told(dark, "General", "font").?);
    try testing.expectEqualStrings("Ember", told(dark, "Icons", "Theme").?);
    dress(env, .{ .light = false, .accent = .muted, .text = &text });
    const muted = try read(&dir, "config/kdeglobals", &seen[1]);
    defer testing.allocator.free(muted);
    try testing.expectEqualStrings("Ember-Muted", told(muted, "Icons", "Theme").?);
    try testing.expectEqualStrings("17,18,18", told(muted, "Colors:View", "BackgroundNormal").?);
    const gtk4 = try read(&dir, "config/gtk-4.0/settings.ini", &seen[1]);
    defer testing.allocator.free(gtk4);
    try testing.expectEqualStrings("Ember-Muted", told(gtk4, "Settings", "gtk-icon-theme-name").?);
    dress(env, .{ .light = false, .accent = .pond, .text = &text });
    testing.allocator.free(try read(&dir, "config/kdeglobals", &seen[0]));
    const night = try read(&dir, "share/color-schemes/BreezeDark.colors", &seen[1]);
    defer testing.allocator.free(night);
    try testing.expectEqualStrings("24,27,29", told(night, "Colors:View", "BackgroundNormal").?);

    // The same again: nothing is written. Light: only what says which of both it is.
    dress(env, .{ .light = false, .accent = .pond, .text = &text });
    testing.allocator.free(try read(&dir, "config/kdeglobals", &seen[2]));
    try testing.expect(std.meta.eql(seen[0], seen[2]));
    const large: prefs.Prefs.Text = .{ .font = "A, B", .size = .large };
    dress(env, .{ .light = true, .accent = .pond, .text = &large });
    const light = try read(&dir, "config/kdeglobals", &seen[2]);
    defer testing.allocator.free(light);
    try testing.expectEqualStrings("255,255,255", told(light, "Colors:View", "BackgroundNormal").?);
    // A name that would break the line is left out.
    try testing.expect(told(light, "General", "font") == null and told(light, "General", "fixed") != null);
    testing.allocator.free(try read(&dir, "share/color-schemes/BreezeDark.colors", &seen[3]));
    try testing.expect(std.meta.eql(seen[1], seen[3]));
}

test "the words of Qt's programs can be read in every accent" {
    const contrast = zui.draw.color.contrast;
    for ([_]bool{ false, true }) |light| for (std.enums.values(prefs.Accent)) |a| {
        const t: Tones = .of(light, a);
        for ([_]Color{ t.bar, t.bar_idle, t.window, t.page, t.button }) |ground| {
            try testing.expect(contrast(t.pal.ink, ground) > 7 and contrast(t.pal.sub, ground) > 4.5);
            try testing.expect(contrast(t.pal.cool, ground) > 3.5);
        }
        try testing.expect(contrast(t.pal.hot_ink, t.pal.hot) > 4);
    };
}
