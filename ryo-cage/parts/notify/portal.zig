//! Messages of apps in a Flatpak: they leave them at the desktop portal, and the portal gives them to us
//! (`org.freedesktop.impl.portal.Notification`). It says which app it is.

const std = @import("std");
const zui = @import("zui");
const markup = @import("markup");
const pictures = @import("pictures").named;
const words = @import("words.zig");
const note = @import("note.zig");
const standard = @import("standard.zig");
const Note = note.Note;
const dbus = zui.dbus;
const wire = dbus.wire;
const eql = std.mem.eql;
const Allocator = std.mem.Allocator;

/// Our name for the portal. Its file is /usr/share/xdg-desktop-portal/portals/ryo-notify.portal.
pub const name = "org.freedesktop.impl.portal.desktop.ryo.notify";
pub const path = "/org/freedesktop/portal/desktop";
pub const interface = "org.freedesktop.impl.portal.Notification";

/// Reads what the portal sent for this app into `n`. Pictures are made `px` × `px`.
pub fn read(n: *Note, gpa: Allocator, r: *wire.Reader, app: []const u8, id: []const u8, px: u16) !void {
    const a = n.arena.allocator();
    n.portal = .{ .app = try a.dupe(u8, app), .id = try a.dupe(u8, id) };
    n.said = try markup.plain(a, app, 200);
    var marked = false;
    var act: note.Action = .{ .key = "" };
    const end = try r.arrayEnd(8);
    while (r.pos < end) {
        try r.alignTo(8);
        const key = try r.string();
        const sig = try r.variant();
        if (eql(u8, sig, "s")) {
            const v = try r.string();
            if (eql(u8, key, "title")) {
                n.title = try markup.plain(a, v, standard.most_title);
            } else if (eql(u8, key, "markup-body")) {
                n.body = try markup.read(a, v, standard.most_body);
                marked = true;
            } else if (eql(u8, key, "body")) {
                if (!marked) n.body = try markup.shown(a, v, standard.most_body);
            } else if (eql(u8, key, "sound")) {
                // "default", or a sound of its own, which the portal sends in another way: ours takes its place.
                n.silent = eql(u8, v, "silent");
            } else if (eql(u8, key, "priority")) {
                n.urgency = if (eql(u8, v, "urgent")) .critical else if (eql(u8, v, "low")) .low else .normal;
            } else if (eql(u8, key, "default-action")) {
                if (v.len <= 256) act.key = try a.dupe(u8, v);
            } else if (eql(u8, key, "default-action-target")) {
                act.target = .{ .words = try a.dupe(u8, v[0..@min(v.len, 2000)]) };
            } else if (eql(u8, key, "icon")) try named(n, v);
        } else if (eql(u8, key, "default-action-target")) {
            act.target = try target(a, r, sig) orelse .none;
            // It can't be asked for as it should be; then the app only comes to the front.
            if (act.target == .none) act.key = "";
        } else if (eql(u8, key, "icon") and eql(u8, sig, "(sv)")) {
            try r.alignTo(8);
            const kind = try r.string();
            const inner = try r.variant();
            if (eql(u8, inner, "ay") and eql(u8, kind, "bytes")) {
                const last = try r.arrayEnd(1);
                n.picture = decoded(a, gpa, r.data[r.pos..last], px);
                r.pos = last;
            } else if (eql(u8, inner, "as") and eql(u8, kind, "themed")) {
                const last = try r.arrayEnd(4);
                while (r.pos < last) try named(n, try r.string());
            } else try r.skip(inner);
        } else if (eql(u8, key, "buttons") and eql(u8, sig, "aa{sv}")) {
            n.actions = try buttons(a, r);
        } else if (eql(u8, key, "display-hint") and eql(u8, sig, "as")) {
            const last = try r.arrayEnd(4);
            while (r.pos < last) {
                const h = try r.string();
                if (eql(u8, h, "transient")) n.transient = true else if (eql(u8, h, "tray")) n.listed = true else if (eql(u8, h, "persistent")) n.resident = true;
                // Whichever comes first: the one that shows less counts.
                if (eql(u8, h, "hide-on-lockscreen")) n.on_lock = .nothing else if (eql(u8, h, "hide-content-on-lockscreen") and n.on_lock == .all) n.on_lock = .count;
            }
        } else try r.skip(sig);
    }
    if (act.key.len > 0) n.default = act;
}

/// The first of the names it gives.
fn named(n: *Note, file: []const u8) !void {
    if (n.picture_file.len == 0 and file.len > 0 and file.len <= 1000) n.picture_file = try n.arena.allocator().dupe(u8, file);
}
fn decoded(a: Allocator, gpa: Allocator, data: []const u8, px: u16) ?note.Points {
    // The portal takes none larger.
    if (data.len > 4 << 20) return null;
    const out = a.alloc(u32, @as(usize, px) * px) catch return null;
    return if (pictures.decodeSmall(gpa, data, px, out)) .{ .px = px, .pixels = out } else null;
}

fn buttons(a: Allocator, r: *wire.Reader) ![]const note.Action {
    var list: std.ArrayList(note.Action) = .empty;
    const end = try r.arrayEnd(4);
    while (r.pos < end) {
        var act: note.Action = .{ .key = "" };
        var good = true;
        const last = try r.arrayEnd(8);
        while (r.pos < last) {
            try r.alignTo(8);
            const key = try r.string();
            const sig = try r.variant();
            if (eql(u8, key, "target")) {
                act.target = try target(a, r, sig) orelse none: {
                    good = false;
                    break :none .none;
                };
            } else if (eql(u8, sig, "s")) {
                const v = try r.string();
                if (eql(u8, key, "label")) {
                    act.label = try markup.plain(a, v, standard.most_label);
                } else if (eql(u8, key, "action") and v.len <= 256) act.key = try a.dupe(u8, v);
            } else try r.skip(sig);
        }
        if (good and act.key.len > 0 and act.label.len > 0 and list.items.len < words.most_actions) try list.append(a, act);
    }
    return list.items;
}

/// Reads what an action is to be called with. Null: something that isn't one word or number.
fn target(a: Allocator, r: *wire.Reader, sig: []const u8) !?note.Target {
    if (sig.len == 1) switch (sig[0]) {
        's' => {
            const v = try r.string();
            if (v.len > 2000) return null;
            return .{ .words = try a.dupe(u8, v) };
        },
        'b' => return .{ .number = .{ .sig = 'b', .bits = @intFromBool(try r.boolean()) } },
        'i' => return .{ .number = .{ .sig = 'i', .bits = @as(u32, @bitCast(try r.int32())) } },
        'u' => return .{ .number = .{ .sig = 'u', .bits = try r.uint32() } },
        'x' => return .{ .number = .{ .sig = 'x', .bits = @bitCast(try r.int64()) } },
        't' => return .{ .number = .{ .sig = 't', .bits = try r.uint64() } },
        else => {},
    };
    try r.skip(sig);
    return null;
}
fn write(w: *wire.Writer, t: note.Target) void {
    switch (t) {
        .none => {},
        .words => |v| {
            w.variant("s");
            w.string(v);
        },
        .number => |n| {
            w.variant(&.{n.sig});
            switch (n.sig) {
                'b' => w.boolean(n.bits != 0),
                'i' => w.int32(@bitCast(@as(u32, @truncate(n.bits)))),
                'u' => w.uint32(@truncate(n.bits)),
                'x' => w.int64(@bitCast(n.bits)),
                else => w.uint64(n.bits),
            }
        },
    }
}
fn platform(w: *wire.Writer, token: []const u8) void {
    const d = w.beginArray(8);
    if (token.len > 0) w.entry("activation-token", "s", token);
    w.endArray(d);
}

/// Something of it was pressed. What an app does itself, it is asked for directly; the rest the portal tells it.
pub fn invoke(c: *dbus.Conn, p: note.Place, act: note.Action, token: []const u8) void {
    var b: [300]u8 = undefined;
    if (std.mem.cutPrefix(u8, act.key, "app.")) |own| if (objectOf(&b, p.app)) |at| {
        var serial: u32 = 0;
        var w = c.beginCall(p.app, at, "org.freedesktop.Application", "ActivateAction", "sava{sv}", &serial);
        w.string(own);
        const a = w.beginArray(1);
        write(&w, act.target);
        w.endArray(a);
        platform(&w, token);
        _ = c.send(&w);
        return;
    };
    var w = c.signalTo(null, path, interface, "ActionInvoked", "sssav");
    w.string(p.app);
    w.string(p.id);
    w.string(act.key);
    const a = w.beginArray(1);
    write(&w, act.target);
    w.variant("a{sv}");
    platform(&w, token);
    w.endArray(a);
    _ = c.send(&w);
}

/// Where an app is on the bus by its name: "org.a-b.C" is at /org/a_b/C. Null: it can't have a name there.
fn objectOf(b: *[300]u8, app: []const u8) ?[]const u8 {
    if (app.len + 1 > b.len) return null;
    b[0] = '/';
    for (app, b[1..][0..app.len]) |c, *o| o.* = switch (c) {
        '.' => '/',
        '-' => '_',
        else => c,
    };
    const all = b[0 .. app.len + 1];
    return if (wire.validPath(all) and std.mem.findScalar(u8, app, '.') != null) all else null;
}
