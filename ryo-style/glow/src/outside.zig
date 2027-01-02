//! Fonts for programs that aren't ours. Most ask fontconfig what "sans-serif", "system-ui" and "monospace"
//! are, so that is where the choice goes: into a file of its own in the person's fontconfig folder, as
//! fontconfig means it to be done. GTK's programs outside a Flatpak have a setting of their own (dconf);
//! those inside one, and browsers, hear it from the portal (looks_portal.zig).
//!
//! As long as nobody chose anything there is no such file, and nothing was told to anyone.

const std = @import("std");
const choices = @import("choices");
const zui = @import("zui");
const Text = @import("prefs.zig").Prefs.Text;
const points = @import("looks_portal.zig").points;
const apps = @import("apps");
const sys = zui.os.sys;
const files = zui.os.private_file;
const linux = std.os.linux;

const name = "50-ryo-text.conf";

/// Null: all is as built in.
fn words(t: *const Text, buf: []u8) ?[]const u8 {
    const built_in: Text = .{};
    if (choices.text.same(Text, t.*, built_in)) return null;
    var w: std.Io.Writer = .fixed(buf);
    write(&w, t) catch return null;
    return w.buffered();
}
fn write(w: *std.Io.Writer, t: *const Text) !void {
    try w.print(
        \\<?xml version="1.0"?>
        \\<!DOCTYPE fontconfig SYSTEM "urn:fontconfig:fonts.dtd">
        \\<!-- Written by RyOS: what is chosen in Settings, under Text (size: {t}). -->
        \\<fontconfig>
        \\
    , .{t.size});
    for ([_][]const u8{ "sans-serif", "system-ui", "monospace" }) |generic| {
        try w.print("  <alias binding=\"same\"><family>{s}</family><prefer><family>", .{generic});
        for (if (generic[0] == 'm') t.mono else t.font) |c| switch (c) {
            '&' => try w.writeAll("&amp;"),
            '<' => try w.writeAll("&lt;"),
            '>' => try w.writeAll("&gt;"),
            else => try w.writeByte(c),
        };
        try w.writeAll("</family></prefer></alias>\n");
    }
    try w.writeAll("</fontconfig>\n");
}

/// Writes down what was chosen. True: it was something else before.
fn keep(env: sys.Environ, t: *const Text) bool {
    const folder = (sys.appFolder(env, "XDG_CONFIG_HOME", ".config", "fontconfig/conf.d") catch null) orelse return false;
    const path = sys.Path.join(&.{ folder.slice(), name }) catch return false;
    var was_buf: [4096]u8 = undefined;
    var fixed: std.heap.FixedBufferAllocator = .init(&was_buf);
    const was: ?[]const u8 = files.readAlloc(fixed.allocator(), path.z(), 3000, null) catch null;
    var buf: [2048]u8 = undefined;
    const now = words(t, &buf) orelse {
        if (was == null) return false;
        return linux.errno(linux.unlink(path.z())) == .SUCCESS;
    };
    if (was) |w| if (std.mem.eql(u8, w, now)) return false;
    sys.makePath(folder.slice(), 0o755) catch return false;
    files.replace(path.slice(), now) catch return false;
    return true;
}

const tell_gtk: [*:0]const u8 =
    \\i=org.gnome.desktop.interface
    \\[ -n "$1" ] || { for k in font-name document-font-name monospace-font-name text-scaling-factor; do gsettings reset $i $k; done; exit; }
    \\gsettings set $i font-name "$1"
    \\gsettings set $i document-font-name "$1"
    \\gsettings set $i monospace-font-name "$2"
    \\gsettings set $i text-scaling-factor "$3"
;

/// After a choice, and once when the session begins: the file may be from a day when it was another.
/// Gives back the program that tells GTK's, if there is something to tell.
pub fn tell(env: sys.Environ, t: *const Text) ?zui.os.spawn.pid_t {
    if (!keep(env, t)) return null;
    var b: [3][choices.Text.most + 16]u8 = undefined;
    const none = choices.text.same(Text, t.*, .{});
    const font: [:0]const u8 = if (none) "" else std.fmt.bufPrintSentinel(&b[0], "{s} {d}", .{ t.font, points }, 0) catch return null;
    const mono = std.fmt.bufPrintSentinel(&b[1], "{s} {d}", .{ t.mono, points }, 0) catch return null;
    const larger = std.fmt.bufPrintSentinel(&b[2], "{d:.4}", .{t.size.factor()}, 0) catch return null;
    return apps.run(env, &.{ "sh", "-c", tell_gtk, "sh", font.ptr, mono.ptr, larger.ptr }, "");
}

/// GTK 3 has no word for "dark": a theme of that name is what it takes. One that somebody picked for themselves stays.
const dress_gtk: [*:0]const u8 =
    \\i=org.gnome.desktop.interface
    \\gsettings set $i color-scheme "$1"
    \\case "$(gsettings get $i gtk-theme)" in "'Adwaita'"|"'Adwaita-dark'"|"''") gsettings set $i gtk-theme "$2";; esac
    \\case "$(gsettings get $i icon-theme)" in "'Ember"*|"''") gsettings set $i icon-theme "$4";; esac
    \\gsettings set org.gnome.desktop.privacy remember-recent-files "$5"
    \\gsettings set $i clock-format "$6"
    \\case "$(gsettings get $i cursor-theme)" in "'Adwaita'"|"'Flick"*|"''") gsettings set $i cursor-theme "$3";; esac
;
/// Light or dark, the colour of the pointer, whether files are remembered, and how times are said, for GTK's programs: when the session begins, and when it changes.
pub const Dress = struct { light: bool, pointer: @FieldType(@import("choices").Mouse, "pointer"), icons: [:0]const u8 = "Ember", recent: bool = true, twelve: bool = false };
pub fn dress(env: sys.Environ, as: Dress) ?zui.os.spawn.pid_t {
    // ryo-cage's `Body.theme` says the same names.
    const pointer: [*:0]const u8 = switch (as.pointer) {
        .white => "Flick",
        .black => "Flick-Black",
    };
    const recent = if (as.recent) "true" else "false";
    const clock = @import("looks_portal.zig").clockFormat(as.twelve);
    const color, const theme = if (as.light) .{ "prefer-light", "Adwaita" } else .{ "prefer-dark", "Adwaita-dark" };
    return apps.run(env, &.{ "sh", "-c", dress_gtk, "sh", color, theme, pointer, as.icons.ptr, recent, clock.ptr }, "");
}

const testing = std.testing;

test "a choice is written once, and taken back" {
    const dir = try files.testing_dir.make("ryo-outside");
    defer files.testing_dir.removeTree(dir.slice()) catch {};
    var line: [300]u8 = undefined;
    const block = [_:null]?[*:0]const u8{(try std.fmt.bufPrintSentinel(&line, "XDG_CONFIG_HOME={s}", .{dir.slice()}, 0)).ptr};
    const env: sys.Environ = .{ .block = &block };
    const path = try sys.Path.join(&.{ dir.slice(), "fontconfig/conf.d", name });
    // Nobody chose anything: nothing is written.
    try testing.expect(!keep(env, &.{}));
    try testing.expect(linux.errno(linux.access(path.z(), linux.F_OK)) == .NOENT);
    const t: Text = .{ .font = "Black & <White>", .mono = "Hack" };
    try testing.expect(keep(env, &t));
    try testing.expect(!keep(env, &t));
    const now = try files.readAlloc(testing.allocator, path.z(), 4000, null);
    defer testing.allocator.free(now);
    try testing.expect(std.mem.find(u8, now, "<family>system-ui</family><prefer><family>Black &amp; &lt;White&gt;</family>") != null);
    try testing.expect(std.mem.find(u8, now, "<family>monospace</family><prefer><family>Hack</family>") != null);
    // Another size alone is news too, for GTK.
    try testing.expect(keep(env, &.{ .font = t.font, .mono = t.mono, .size = .large }));
    try testing.expect(keep(env, &.{}));
    try testing.expect(!keep(env, &.{}));
    try testing.expect(linux.errno(linux.access(path.z(), linux.F_OK)) == .NOENT);
}

test "GTK hears of light and dark, of our pointer and whether files are remembered, and a theme of one's own stays" {
    const dir = try files.testing_dir.make("ryo-dress");
    defer files.testing_dir.removeTree(dir.slice()) catch {};
    const tool = try sys.Path.join(&.{ dir.slice(), "gsettings" });
    // It keeps each theme in a file, and writes down what is set.
    try files.replace(tool.slice(),
        \\#!/bin/sh
        \\cd "${0%/*}" || exit 1
        \\[ "$1" = get ] && { cat "$3"; exit; }
        \\echo "$3=$4" >> said
        \\
    );
    _ = try sys.check(linux.chmod(tool.z(), 0o700));
    var line: [300]u8 = undefined;
    const block = [_:null]?[*:0]const u8{ (try std.fmt.bufPrintSentinel(&line, "PATH={s}:/usr/bin:/bin", .{dir.slice()}, 0)).ptr, "HOME=/" };
    const env: sys.Environ = .{ .block = &block };
    const theme = try sys.Path.join(&.{ dir.slice(), "gtk-theme" });
    const pointer = try sys.Path.join(&.{ dir.slice(), "cursor-theme" });
    for ([_][]const u8{ "'Adwaita'", "'Adwaita-dark'", "'Nordic'" }, [_][]const u8{ "'Adwaita'", "'Flick'", "'Bibata'" }, [_]Dress{
        .{ .light = false, .pointer = .white }, .{ .light = true, .pointer = .black, .recent = false, .twelve = true }, .{ .light = false, .pointer = .black },
    }) |was, was_pointer, as| {
        try files.replace(theme.slice(), was);
        try files.replace(pointer.slice(), was_pointer);
        try testing.expect((try zui.os.spawn.wait(dress(env, as).?)).success());
    }
    const said = try files.readAlloc(testing.allocator, (try sys.Path.join(&.{ dir.slice(), "said" })).z(), 4000, null);
    defer testing.allocator.free(said);
    try testing.expectEqualStrings("color-scheme=prefer-dark\ngtk-theme=Adwaita-dark\nremember-recent-files=true\nclock-format=24h\ncursor-theme=Flick\ncolor-scheme=prefer-light\ngtk-theme=Adwaita\nremember-recent-files=false\nclock-format=12h\ncursor-theme=Flick-Black\ncolor-scheme=prefer-dark\nremember-recent-files=true\nclock-format=24h\n", said);
}

test "the longest names fit" {
    var buf: [2048]u8 = undefined;
    const long = &@as([choices.Text.most]u8, @splat('&'));
    try testing.expect(words(&.{ .font = long, .mono = long }, &buf) != null);
}
