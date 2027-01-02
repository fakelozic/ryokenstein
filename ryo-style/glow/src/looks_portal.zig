//! Tells apps whether RyOS is dark or light, its colour, and how words look. They ask the portal
//! (`org.freedesktop.portal.Settings`), and the portal asks us, so browsers and Flatpaks follow too.
//! For the fonts there is no name all desktops agree on: apps know GNOME's, so these are told by it. The one
//! accent colour there is a name for is not enough for our own apps, which have two and a light: these hear all of
//! them under a name of ours (`colors`), and dress as RyOS does.

const std = @import("std");
const zui = @import("zui");
const Bus = @import("session.zig").Bus;
const portal = @import("session.zig").portal;
const wire = zui.dbus.wire;
const bus = zui.dbus.bus;
const eql = std.mem.eql;

const its = "org.freedesktop.impl.portal.Settings";
const space = "org.freedesktop.appearance";
const gnome = "org.gnome.desktop.interface";
const ours = zui.dbus.portal.ryokenstein_namespace;
/// Qt's own reader of KDE's files (qt.zig) looks at them again when it hears this.
const kde = "org.kde.kdeglobals.General";
const spaces = [_][]const u8{ space, gnome, kde, ours };
/// In points, as GNOME has it. How large words really are is told as a part of it.
pub const points = 11;

/// What apps can know.
pub const Look = struct {
    light: bool,
    hot: [3]f64,
    colors: zui.dbus.portal.Colors,
    font: Font,
    mono: Font,
    larger: f64,
    /// 3:05 PM, and not 15:05.
    twelve: bool,

    pub fn of(app: *const @import("app.zig").App) Look {
        const t = &app.choices().text;
        return .{ .light = app.pal.light, .hot = .{ app.pal.hot.r, app.pal.hot.g, app.pal.hot.b }, .colors = @import("look.zig").told(app.pal.light, app.choices().accent), .font = .of(t.font), .mono = .of(t.mono), .larger = t.factor(), .twelve = app.choices().panel.twelve };
    }

    const Font = struct {
        buf: [most]u8 = @splat(0),
        const most = @import("prefs.zig").Prefs.Text.most;
        fn of(name: []const u8) Font {
            var f: Font = .{};
            @memcpy(f.buf[0..name.len], name);
            return f;
        }
        fn write(f: *const Font, w: *wire.Writer) void {
            var b: [most + 8]u8 = undefined;
            w.variant("s");
            w.string(std.fmt.bufPrint(&b, "{s} {d}", .{ std.mem.sliceTo(&f.buf, 0), points }) catch unreachable);
        }
    };
};

const Key = enum {
    @"color-scheme",
    @"accent-color",
    contrast,
    @"font-name",
    @"document-font-name",
    @"monospace-font-name",
    @"text-scaling-factor",
    @"clock-format",
    ColorScheme,
    colors,

    fn in(k: Key) []const u8 {
        return switch (k) {
            .@"color-scheme", .@"accent-color", .contrast => space,
            .ColorScheme => kde,
            .colors => ours,
            else => gnome,
        };
    }
    fn write(k: Key, w: *wire.Writer, look: Look) void {
        switch (k) {
            .@"color-scheme" => {
                w.variant("u");
                w.uint32(if (look.light) 2 else 1);
            },
            .@"accent-color" => {
                w.variant("(ddd)");
                w.beginStruct();
                for (look.hot) |c| w.double(c);
            },
            .contrast => {
                w.variant("u");
                w.uint32(0);
            },
            .@"font-name", .@"document-font-name" => look.font.write(w),
            .@"monospace-font-name" => look.mono.write(w),
            .@"text-scaling-factor" => {
                w.variant("d");
                w.double(look.larger);
            },
            .@"clock-format" => {
                w.variant("s");
                w.string(clockFormat(look.twelve));
            },
            .ColorScheme => {
                w.variant("s");
                w.string(@import("qt.zig").named(look.light));
            },
            .colors => look.colors.write(w),
        }
    }
};

/// How GNOME writes it, and every app that asks.
pub fn clockFormat(twelve: bool) [:0]const u8 {
    return if (twelve) "12h" else "24h";
}

pub const interface: zui.dbus.Interface = .{
    .name = its,
    .methods = &.{
        .{ .name = "Read", .in = "ss", .out = "v", .handler = read },
        .{ .name = "ReadAll", .in = "as", .out = "a{sa{sv}}", .handler = readAll },
    },
    .signals = &.{.{ .name = "SettingChanged", .args = "ssv" }},
    .properties = &.{.{ .name = "version", .signature = "u" }},
    .get = version,
};

fn version(_: *anyopaque, _: usize, w: *wire.Writer) void {
    w.uint32(1);
}

fn read(ctx: *anyopaque, call: *bus.Call) wire.Error!void {
    const s: *Bus = @ptrCast(@alignCast(ctx));
    const in = try call.args.string();
    const name = try call.args.string();
    const known = if (std.meta.stringToEnum(Key, name)) |k| (if (eql(u8, in, k.in())) k else null) else null;
    const key = known orelse return call.fail("org.freedesktop.portal.Error.NotFound", "there is no such setting");
    var w = call.reply("v");
    key.write(&w, .of(s.app));
    _ = call.send(&w);
}

fn readAll(ctx: *anyopaque, call: *bus.Call) wire.Error!void {
    const s: *Bus = @ptrCast(@alignCast(ctx));
    // None named: all are wanted. "org.freedesktop.*" is all that begin so.
    const end = try call.args.arrayEnd(4);
    var wanted: [spaces.len]bool = @splat(call.args.pos >= end);
    while (call.args.pos < end) {
        const in = try call.args.string();
        for (spaces, &wanted) |name, *o| {
            if (in.len == 0 or eql(u8, in, name) or (in[in.len - 1] == '*' and std.mem.startsWith(u8, name, in[0 .. in.len - 1]))) o.* = true;
        }
    }
    var w = call.reply("a{sa{sv}}");
    const all = w.beginArray(8);
    for (spaces, wanted) |name, want| if (want) {
        w.beginStruct();
        w.string(name);
        const list = w.beginArray(8);
        for (std.enums.values(Key)) |k| if (eql(u8, k.in(), name)) {
            w.beginStruct();
            w.string(@tagName(k));
            k.write(&w, .of(s.app));
        };
        w.endArray(list);
    };
    w.endArray(all);
    _ = call.send(&w);
}

/// Says what is different now.
pub fn changed(s: *Bus, before: Look, new: Look) void {
    var old = before;
    if (old.twelve != new.twelve) tell(s, .@"clock-format", new);
    // Nothing of what follows has to do with it.
    old.twelve = new.twelve;
    // First, so that who paints by KDE's files has them read again when the rest arrives.
    if (!std.meta.eql(old, new)) reread(s);
    if (old.light != new.light) tell(s, .@"color-scheme", new);
    if (!std.meta.eql(old.hot, new.hot)) tell(s, .@"accent-color", new);
    if (!std.meta.eql(old.colors, new.colors)) tell(s, .colors, new);
    if (!std.meta.eql(old.font, new.font)) for ([_]Key{ .@"font-name", .@"document-font-name" }) |k| tell(s, k, new);
    if (!std.meta.eql(old.mono, new.mono)) tell(s, .@"monospace-font-name", new);
    if (old.larger != new.larger) tell(s, .@"text-scaling-factor", new);
    // Whatever it is, it is in those files.
    if (!std.meta.eql(old, new)) tell(s, .ColorScheme, new);
}

/// KDE's library reads its files once and keeps them. Breeze takes the colours of menu bars from what was kept, so
/// they stayed as they were when the app was started. On this signal, which KDE's settings give out for new icons, each
/// open app reads them anew.
fn reread(s: *Bus) void {
    var w = s.link.conn.signalTo(null, "/KIconLoader", "org.kde.KIconLoader", "iconChanged", "i");
    w.int32(0);
    _ = s.link.conn.send(&w);
}

fn tell(s: *Bus, key: Key, look: Look) void {
    var w = s.link.conn.signalTo(null, portal.path, its, "SettingChanged", "ssv");
    w.string(key.in());
    w.string(@tagName(key));
    key.write(&w, look);
    _ = s.link.conn.send(&w);
}
