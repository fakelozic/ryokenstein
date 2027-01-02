//! A message as apps send it over the bus (`org.freedesktop.Notifications`), read. It may hold anything, so every length
//! has an end here, and what makes no sense is left out.

const std = @import("std");
const zui = @import("zui");
const markup = @import("markup");
const pictures = @import("pictures").named;
const words = @import("words.zig");
const note = @import("note.zig");
const Note = note.Note;
const wire = zui.dbus.wire;
const eql = std.mem.eql;
const Allocator = std.mem.Allocator;

pub const name = "org.freedesktop.Notifications";
pub const path = "/org/freedesktop/Notifications";
pub const signature = "susssasa{sv}i";

/// The most of a title and of the words that is kept.
pub const most_title = 300;
pub const most_body = 2000;
pub const most_label = 60;

/// What it says of itself beside the message: which one it takes the place of (0: none), and the .desktop file it names.
pub const Read = struct { replaces: u32, hint: []const u8 = "" };

/// Reads what was sent into `n`. Pictures are made `px` × `px`.
pub fn read(n: *Note, gpa: Allocator, r: *wire.Reader, px: u16) !Read {
    const a = n.arena.allocator();
    n.said = try markup.plain(a, try r.string(), 80);
    var out: Read = .{ .replaces = try r.uint32() };
    const icon = try r.string();
    n.title = try markup.plain(a, try r.string(), most_title);
    n.body = try markup.read(a, try r.string(), most_body);

    const actions = try r.arrayEnd(4);
    var list: std.ArrayList(note.Action) = .empty;
    while (r.pos < actions) {
        const key = try r.string();
        if (r.pos >= actions) break;
        const label = try r.string();
        if (key.len == 0 or key.len > 256) continue;
        const act: note.Action = .{ .key = try a.dupe(u8, key), .label = try markup.plain(a, label, most_label) };
        if (eql(u8, key, "default")) {
            n.default = act;
        } else if (eql(u8, key, "inline-reply")) {
            n.reply = .{ .send = if (act.label.len > 0 and act.label.len <= 16 and !eql(u8, act.label, "Reply")) act.label else "Send" };
        } else if (act.label.len > 0 and list.items.len < words.most_actions) try list.append(a, act);
    }
    n.actions = list.items;

    var best: enum { none, old, path, data } = .none;
    const hints = try r.arrayEnd(8);
    while (r.pos < hints) {
        try r.alignTo(8);
        const key = try r.string();
        const sig = try r.variant();
        if (eql(u8, sig, "s")) {
            const v = try r.string();
            if (eql(u8, key, "desktop-entry")) {
                if (v.len <= 256) out.hint = try a.dupe(u8, v);
            } else if (eql(u8, key, "image-path") or eql(u8, key, "image_path")) {
                if (best != .data and v.len > 0 and v.len <= 1000) {
                    n.picture_file = try a.dupe(u8, v);
                    best = .path;
                }
            } else if (eql(u8, key, "sound-name")) {
                if (v.len <= 200) n.sound = try a.dupe(u8, v);
            } else if (eql(u8, key, "sound-file")) {
                if (v.len <= 1000) n.sound_file = try a.dupe(u8, v);
            } else if (eql(u8, key, "x-kde-reply-placeholder-text")) {
                if (n.reply) |*q| if (v.len > 0) {
                    q.hint = try markup.plain(a, v, 60);
                };
            } else if (eql(u8, key, "x-kde-reply-submit-button-text")) {
                if (n.reply) |*q| if (v.len > 0 and v.len <= 16) {
                    q.send = try markup.plain(a, v, 16);
                };
            }
        } else if (eql(u8, sig, "(iiibiiay)")) {
            const kind: @TypeOf(best) = if (eql(u8, key, "image-data") or eql(u8, key, "image_data")) .data else if (eql(u8, key, "icon_data")) .old else .none;
            const image = try pointsOf(r);
            if (kind == .none or @backingInt(kind) <= @backingInt(best)) continue;
            if (fitted(a, gpa, image, px)) |p| {
                n.picture = p;
                best = kind;
            }
        } else if (try numberOf(r, sig)) |v| {
            if (eql(u8, key, "urgency")) {
                n.urgency = switch (v) {
                    0 => .low,
                    2 => .critical,
                    else => .normal,
                };
            } else if (eql(u8, key, "transient")) {
                n.transient = v != 0;
            } else if (eql(u8, key, "suppress-sound")) {
                n.silent = v != 0;
            } else if (eql(u8, key, "resident")) {
                n.resident = v != 0;
            } else if (eql(u8, key, "value")) n.progress = true;
        } else try r.skip(sig);
    }
    if (best == .path) n.picture = null;
    n.expire = @max(-1, try r.int32());
    // The older way to name a picture. It is the app's own if we don't know the app (host.zig).
    if (icon.len > 0 and icon.len <= 1000) n.icon = try a.dupe(u8, icon);
    return out;
}

const Image = struct { w: i32, h: i32, stride: i32, bits: i32, channels: i32, data: []const u8 };
fn pointsOf(r: *wire.Reader) wire.Error!Image {
    try r.alignTo(8);
    const w = try r.int32();
    const h = try r.int32();
    const stride = try r.int32();
    _ = try r.boolean();
    const bits = try r.int32();
    const channels = try r.int32();
    const last = try r.arrayEnd(1);
    defer r.pos = last;
    return .{ .w = w, .h = h, .stride = stride, .bits = bits, .channels = channels, .data = r.data[r.pos..last] };
}
fn fitted(a: Allocator, gpa: Allocator, p: Image, px: u16) ?note.Points {
    if (p.w <= 0 or p.h <= 0 or p.stride <= 0 or p.bits != 8 or p.channels < 3 or p.channels > 4) return null;
    const got = pictures.fit(gpa, p.data, @intCast(p.w), @intCast(p.h), @intCast(p.stride), @intCast(p.channels), .rgba, px) orelse return null;
    // What it took to make them isn't kept with the message, only they are.
    defer gpa.free(got);
    return .{ .px = px, .pixels = a.dupe(u32, got) catch return null };
}

/// A number of any kind, or null: it is something else, and still there.
fn numberOf(r: *wire.Reader, sig: []const u8) wire.Error!?i64 {
    if (sig.len != 1) return null;
    return switch (sig[0]) {
        'y' => try r.byte(),
        'b' => @intFromBool(try r.boolean()),
        'n' => try r.int16(),
        'q' => try r.uint16(),
        'i' => try r.int32(),
        'u' => try r.uint32(),
        'x' => try r.int64(),
        't' => std.math.lossyCast(i64, try r.uint64()),
        else => null,
    };
}
