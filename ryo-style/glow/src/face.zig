//! A person's face: a picture of theirs, or the first letter of their name on a small sky of their own. Six skies to choose
//! from; the first one has the colours of the desktop.

const std = @import("std");
const zui = @import("zui");
const kit = @import("kit.zig");
const Pal = @import("look.zig").Pal;
const Scheme = @import("prefs.zig").Scheme;
const Me = @import("prefs.zig").Prefs.Me;
const pictures = @import("settings/pictures.zig");
const sys = zui.os.sys;
const App = @import("app.zig").App;
const newId = @import("pictures").named.newId;
const Image = zui.draw.canvas.Image;
const Color = zui.draw.Color;
const Ui = zui.Ui;

/// The low light at the left, and the wide one behind it.
const skies = [_][2]u24{ .{ 0xff541e, 0x384bff }, .{ 0xff55a3, 0x5b45e8 }, .{ 0xffc26b, 0xd8417f }, .{ 0x5cf0b0, 0x0f7a8f }, .{ 0x7fd0ff, 0x3a3fe0 }, .{ 0xc9ccdb, 0x565b78 } };
pub const many = skies.len;

/// `photo`: which picture, or 0.
const Key = struct { sky: [2]u24 = .{ 0, 0 }, px: u32, light: bool = false, photo: u64 = 0 };

/// Those that were painted. No screen shows as many at once as there is room for.
pub const Faces = struct {
    have: [40]?struct { key: Key, image: Image } = @splat(null),
    /// A picture that couldn't be read. It isn't tried again with every frame.
    lost: u64 = 0,
    next: usize = 0,

    pub fn deinit(f: *Faces, gpa: std.mem.Allocator) void {
        for (f.have) |one| if (one) |o| gpa.free(o.image.pixels);
    }
    fn get(f: *Faces, gpa: std.mem.Allocator, key: Key) !Image {
        if (f.find(key)) |image| return image;
        const pixels = try gpa.alloc(u32, @as(usize, key.px) * key.px);
        paint(pixels, key);
        return f.keep(gpa, key, pixels);
    }
    /// Null: there is no such picture any more, and the letter stands for them.
    fn photo(f: *Faces, gpa: std.mem.Allocator, env: sys.Environ, name: []const u8, px: u32) ?Image {
        if (name.len == 0) return null;
        const key: Key = .{ .px = px, .photo = std.hash.Wyhash.hash(4, name) | 1 };
        if (f.find(key)) |image| return image;
        if (f.lost == key.photo) return null;
        const pixels = gpa.alloc(u32, @as(usize, px) * px) catch return null;
        pictures.faceInto(gpa, env, name, pixels, px) catch {
            gpa.free(pixels);
            f.lost = key.photo;
            return null;
        };
        return f.keep(gpa, key, pixels);
    }
    fn find(f: *const Faces, key: Key) ?Image {
        for (f.have) |one| if (one) |o| if (std.meta.eql(o.key, key)) return o.image;
        return null;
    }
    fn keep(f: *Faces, gpa: std.mem.Allocator, key: Key, pixels: []u32) Image {
        const at = &f.have[f.next];
        f.next = (f.next + 1) % f.have.len;
        if (at.*) |o| gpa.free(o.image.pixels);
        at.* = .{ .key = key, .image = .{ .pixels = pixels, .width = key.px, .height = key.px, .id = newId() } };
        return at.*.?.image;
    }
};

fn skyOf(hue: u8, scheme: Scheme) [2]u24 {
    if (hue > 0 and hue < skies.len) return skies[hue];
    return switch (scheme) {
        .orange => skies[0],
        .pink => .{ 0xff388f, 0x5b45e8 },
        .mint => .{ 0x45dc9c, 0x0f6f7f },
        .pond => .{ 0x86bbe2, 0x2a679f },
    };
}

/// One, with its middle at `x` and `y`.
pub fn draw(ui: *Ui, app: *App, who: *const Me, name: []const u8, x: f32, y: f32, size: f32, opacity: f32) void {
    if (picture(ui, app, who, x, y, size, opacity)) return;
    const image = app.faces.get(app.gpa, .{ .sky = skyOf(who.hue, app.choices().color), .px = pixelsOf(ui, size), .light = app.pal.light }) catch |e| return ui.fail(e);
    lay(ui, image, x, y, opacity);
    var b: [4]u8 = undefined;
    kit.letter(ui, kit.style(.bold, size * 0.417), first(name, &b), x, y, Color.white.withAlpha(opacity));
}
/// Their picture, if they have one: false where something else has to stand for them.
pub fn picture(ui: *Ui, app: *App, who: *const Me, x: f32, y: f32, size: f32, opacity: f32) bool {
    lay(ui, app.faces.photo(app.gpa, app.env, who.shown(), pixelsOf(ui, size)) orelse return false, x, y, opacity);
    return true;
}
fn pixelsOf(ui: *const Ui, size: f32) u32 {
    return @intFromFloat(@max(1, @round(size * ui.info.scale.factor())));
}
fn lay(ui: *Ui, image: Image, x: f32, y: f32, opacity: f32) void {
    const side = @as(f32, @floatFromInt(image.width)) / ui.info.scale.factor();
    ui.list.image(.{ .rect = .{ .x = kit.onPixel(ui, x - side / 2), .y = kit.onPixel(ui, y - side / 2), .w = side, .h = side }, .radius = side / 2, .exponent = zui.draw.circle_exponent, .image = image, .opacity = opacity }) catch |e| ui.fail(e);
}

/// A name's first letter, large where that is known.
pub fn first(name: []const u8, b: *[4]u8) []const u8 {
    if (name.len == 0) return "";
    const n = std.unicode.utf8ByteSequenceLength(name[0]) catch return "";
    if (n > name.len) return "";
    @memcpy(b[0..n], name[0..n]);
    b[0] = if (n == 1) std.ascii.toUpper(b[0]) else b[0];
    return b[0..n];
}

/// Night, or by day a clear blue; a wide light from below the middle, and a small one at the lower left.
fn paint(pixels: []u32, key: Key) void {
    const n: f32 = @floatFromInt(key.px);
    const base = parts(if (key.light) 0x4a55b0 else 0x1b1d3a);
    const low = parts(key.sky[0]);
    const wide = parts(key.sky[1]);
    for (0..key.px) |py| for (0..key.px) |px| {
        const x = (@as(f32, @floatFromInt(px)) + 0.5) / n;
        const y = (@as(f32, @floatFromInt(py)) + 0.5) / n;
        const a = 1 - std.math.clamp((far(x - 0.6, y - 1.12, 1.05, 0.95) - 0.1) / 0.78, 0, 1);
        const b = 1 - std.math.clamp(far(x - 0.25, y - 1.04, 0.75, 0.55) / 0.8, 0, 1);
        var out: u32 = 0xff;
        for (base, wide, low) |c, w, l| {
            const v = c + (w - c) * a;
            out = out << 8 | @as(u32, @intFromFloat(@round(v + (l - v) * b)));
        }
        pixels[py * key.px + px] = out;
    };
}
fn far(x: f32, y: f32, rx: f32, ry: f32) f32 {
    return @sqrt((x / rx) * (x / rx) + (y / ry) * (y / ry));
}
fn parts(c: u24) [3]f32 {
    return .{ @floatFromInt(c >> 16), @floatFromInt(c >> 8 & 255), @floatFromInt(c & 255) };
}

const t = std.testing;

test "each face has a sky of its own, and a white letter can be read on it" {
    var f: Faces = .{};
    defer f.deinit(t.allocator);
    var seen: [many + 2]u64 = undefined;
    var n: usize = 0;
    for ([_]Scheme{ .orange, .pink, .mint }) |scheme| for (0..many) |hue| {
        if (scheme != .orange and hue > 0) continue;
        for ([_]bool{ false, true }) |light| {
            const image = try f.get(t.allocator, .{ .sky = skyOf(@intCast(hue), scheme), .px = 36, .light = light });
            // In the middle, where the letter is.
            for (12..24) |y| for (13..23) |x| {
                const c = image.pixels[y * 36 + x];
                try t.expect(zui.draw.color.contrast(.white, .hex(@truncate(c))) > 2.4);
            };
            if (light) continue;
            const sum = std.hash.Wyhash.hash(0, std.mem.sliceAsBytes(image.pixels));
            for (seen[0..n]) |s| try t.expect(s != sum);
            seen[n] = sum;
            n += 1;
        }
    };
    // The same again isn't painted again, and what was painted long ago makes room.
    const one = try f.get(t.allocator, .{ .sky = skies[0], .px = 20, .light = false });
    try t.expectEqual(one.id, (try f.get(t.allocator, .{ .sky = skies[0], .px = 20, .light = false })).id);
    for (0..100) |i| _ = try f.get(t.allocator, .{ .sky = skies[1], .px = @intCast(1 + i % 60), .light = false });
    var b: [4]u8 = undefined;
    for ([_][2][]const u8{ .{ "ann", "A" }, .{ "Émile", "É" }, .{ "李", "李" }, .{ "", "" }, .{ "\xff", "" }, .{ "\xe6", "" } }) |q| try t.expectEqualStrings(q[1], first(q[0], &b));
}
