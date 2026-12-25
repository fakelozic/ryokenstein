//! Flick, the mouse pointer, as a cursor theme: for apps that draw the pointer themselves (X11, older
//! GTK, Java) and for other desktops. The pictures are the ones ryo-cage draws (`cursor.zig`), so an app
//! has the same arrow as everything around it. Each is there twice: as pixels in many sizes (`cursors`), and as a
//! drawing for any size (`cursors_scalable`). KDE takes the drawings, also when the pointer grows because one shakes it.
//!
//!     zig build flick -- FOLDER      writes Flick and Flick-Black

const std = @import("std");
const cursor = @import("cursor.zig");
const shapes = @import("cursor_shapes.zig");
const Io = std.Io;

/// Sizes a person can choose. A theme's size counts the arrow's 24 units, not the room around it. The
/// largest is for screens that show everything four times as large.
const sizes = [_]u32{ 12, 18, 24, 30, 36, 42, 48, 54, 60, 66, 72, 96 };

/// The names of `wp_cursor_shape_v1`, its number 1 first; they come from the web's CSS.
const names = [_][:0]const u8{
    "default",       "context-menu", "help",       "pointer",    "progress",   "wait",        "cell",     "crosshair", "text",
    "vertical-text", "alias",        "copy",       "move",       "no-drop",    "not-allowed", "grab",     "grabbing",  "e-resize",
    "n-resize",      "ne-resize",    "nw-resize",  "s-resize",   "se-resize",  "sw-resize",   "w-resize", "ew-resize", "ns-resize",
    "nesw-resize",   "nwse-resize",  "col-resize", "row-resize", "all-scroll", "zoom-in",     "zoom-out", "dnd-ask",   "all-resize",
};

/// Pictures that only a theme has: the protocol doesn't know them.
const alone = [_]struct { [:0]const u8, cursor.Kind }{
    .{ "up-arrow", .up },         .{ "down-arrow", .down }, .{ "left-arrow", .left }, .{ "right-arrow", .right },     .{ "center_ptr", .center },
    .{ "color-picker", .picker }, .{ "pencil", .pencil },   .{ "draft", .pen },       .{ "right_ptr", .right_arrow }, .{ "pirate", .skull },
};

/// What X11, Qt and GTK called them before, and what that is now. The long numbers are how X11 apps ask for one of
/// their own pictures: they are made from its pixels.
const older = [_]struct { [:0]const u8, []const [:0]const u8 }{
    .{ "default", &.{ "left_ptr", "arrow", "top_left_arrow", "X_cursor", "x-cursor", "wayland-cursor" } },
    .{ "copy", &.{ "dnd-copy", "1081e37283d90000800003c07f3ef6bf", "6407b0e94181790501fd1e167b474872", "b66166c04f8c3109214a4fbd64a50fc8" } },
    .{ "alias", &.{ "link", "dnd-link", "3085a0e285430894940527032f8b26df", "640fb0e74195791501fd1ed57b41487f", "a2a266d0498c3104214a47bd64ab0fc8" } },
    .{ "pointer", &.{ "hand1", "hand2", "pointing_hand", "9d800788f1b08800ae810202380a0822", "e29285e634086352946a0e7090d73106" } },
    .{ "grab", &.{"openhand"} },
    .{ "grabbing", &.{ "closedhand", "dnd-none", "dnd-move", "4498f0e0c1937ffe01fd06f973665830", "9081237383d90e509aa00f00170e968f", "fcf21c00b30f7e3f83fe0dfd12e71cff" } },
    .{ "help", &.{ "question_arrow", "whats_this", "left_ptr_help", "5c6cd98b3f3ebcb1f9c7f1c204630408", "d9ce0ab605698f320427677b458ad60b" } },
    .{ "progress", &.{ "left_ptr_watch", "half-busy", "00000000000000020006000e7e9ffc3f", "08e8e1c95fe2fc01f976f1e063a24ccd", "3ecb610c1bf2410f44200f48c40d3599" } },
    .{ "wait", &.{"watch"} },
    .{ "text", &.{ "xterm", "ibeam" } },
    .{ "crosshair", &.{ "cross", "cross_reverse", "diamond_cross", "tcross" } },
    .{ "cell", &.{"plus"} },
    .{ "not-allowed", &.{ "forbidden", "circle", "crossed_circle", "03b6e0fcb3499374a867c041f52298f0" } },
    .{ "no-drop", &.{"dnd-no-drop"} },
    .{ "all-scroll", &.{ "fleur", "size_all" } },
    .{ "w-resize", &.{"left_side"} },
    .{ "e-resize", &.{"right_side"} },
    .{ "n-resize", &.{"top_side"} },
    .{ "s-resize", &.{"bottom_side"} },
    .{ "nw-resize", &.{"top_left_corner"} },
    .{ "ne-resize", &.{"top_right_corner"} },
    .{ "sw-resize", &.{"bottom_left_corner"} },
    .{ "se-resize", &.{"bottom_right_corner"} },
    .{ "ew-resize", &.{ "sb_h_double_arrow", "h_double_arrow", "size_hor", "size-hor" } },
    .{ "ns-resize", &.{ "sb_v_double_arrow", "v_double_arrow", "size_ver", "size-ver", "00008160000006810000408080010102" } },
    .{ "nesw-resize", &.{ "fd_double_arrow", "size_bdiag", "size-bdiag" } },
    .{ "nwse-resize", &.{ "bd_double_arrow", "size_fdiag", "size-fdiag" } },
    .{ "col-resize", &.{"split_h"} },
    .{ "row-resize", &.{"split_v"} },
    .{ "up-arrow", &.{"up_arrow"} },
};

pub fn main(init: std.process.Init) !void {
    const args = try init.minimal.args.toSlice(init.arena.allocator());
    if (args.len != 2) return error.NameTheFolder;
    var into = try Io.Dir.cwd().createDirPathOpen(init.io, args[1], .{});
    defer into.close(init.io);
    for (std.enums.values(cursor.Body)) |body| try write(init.gpa, init.io, into, body);
}

fn write(gpa: std.mem.Allocator, io: Io, into: Io.Dir, body: cursor.Body) !void {
    const folder = body.theme();
    var path: [64]u8 = undefined;
    // Names of an older one would stay.
    for ([_][]const u8{ "cursors", "cursors_scalable" }) |of| try into.deleteTree(io, try std.fmt.bufPrint(&path, "{s}/{s}", .{ folder, of }));
    var dir = try into.createDirPathOpen(io, folder, .{});
    defer dir.close(io);
    var text: [200]u8 = undefined;
    try dir.writeFile(io, .{ .sub_path = "index.theme", .data = try std.fmt.bufPrint(&text, "[Icon Theme]\nName={s}\nComment=The mouse pointer of Ryokenstein, sharp at every scale\n", .{folder}) });
    var pixels = try dir.createDirPathOpen(io, "cursors", .{});
    defer pixels.close(io);
    var drawings = try dir.createDirPathOpen(io, "cursors_scalable", .{});
    defer drawings.close(io);
    const both = [_]Io.Dir{ pixels, drawings };
    for (alone) |own| {
        try writePixels(gpa, io, pixels, own[0], own[1], body);
        try writeDrawing(gpa, io, drawings, own[0], own[1], body);
    }
    var first: std.EnumArray(cursor.Kind, ?[:0]const u8) = .initFill(null);
    for (names, 1..) |n, shape| {
        const kind = cursor.kindOf(@intCast(shape)).?;
        if (first.get(kind)) |same| {
            for (both) |of| try of.symLink(io, same, n, .{});
            continue;
        }
        try writePixels(gpa, io, pixels, n, kind, body);
        try writeDrawing(gpa, io, drawings, n, kind, body);
        first.set(kind, n);
    }
    // Straight to the picture: KDE doesn't follow a link to a link.
    for (older) |now| {
        const to = for (names, 1..) |n, shape| {
            if (std.mem.eql(u8, n, now[0])) break first.get(cursor.kindOf(@intCast(shape)).?).?;
        } else now[0];
        for (now[1]) |name| for (both) |of| try of.symLink(io, to, name, .{});
    }
}

fn writePixels(gpa: std.mem.Allocator, io: Io, dir: Io.Dir, name: []const u8, kind: cursor.Kind, body: cursor.Body) !void {
    const bytes = try file(gpa, kind, body);
    defer gpa.free(bytes);
    try dir.writeFile(io, .{ .sub_path = name, .data = bytes });
}

/// A folder with an SVG picture for each step, and a list of them: as in `svg-cursor-format.md` of KDE's Breeze.
fn writeDrawing(gpa: std.mem.Allocator, io: Io, into: Io.Dir, name: []const u8, kind: cursor.Kind, body: cursor.Body) !void {
    var dir = try into.createDirPathOpen(io, name, .{});
    defer dir.close(io);
    var list: Io.Writer.Allocating = .init(gpa);
    defer list.deinit();
    const count = cursor.steps(kind);
    for (0..count) |step| {
        var buffer: [80]u8 = undefined;
        const called = if (count == 1) try std.fmt.bufPrint(&buffer, "{s}.svg", .{name}) else try std.fmt.bufPrint(&buffer, "{s}-{d:0>2}.svg", .{ name, step + 1 });
        const shape = shapes.shapeOf(kind, @intCast(step));
        var picture: Io.Writer.Allocating = .init(gpa);
        defer picture.deinit();
        try svg(&picture.writer, shape, body);
        try dir.writeFile(io, .{ .sub_path = called, .data = picture.written() });
        try list.writer.print("{s}{{\"filename\": \"{s}\", \"nominal_size\": {d}, \"hotspot_x\": {d}, \"hotspot_y\": {d}", .{ if (step == 0) "[" else ",\n ", called, shapes.units, shape.tip[0] + shapes.room, shape.tip[1] + shapes.room });
        if (count > 1) try list.writer.print(", \"delay\": {d}", .{cursor.turn_millis});
        try list.writer.writeAll("}");
    }
    try list.writer.writeAll("]\n");
    try dir.writeFile(io, .{ .sub_path = "metadata.json", .data = list.written() });
}

/// The same picture as `Image.draw` paints: its shadow, the line, the body and what lies on it.
fn svg(w: *Io.Writer, shape: shapes.Shape, body: cursor.Body) !void {
    const side = shapes.units + 2 * shapes.room;
    try w.print("<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"{d}\" height=\"{d}\">\n", .{ side, side });
    // Its edge is in the middle of the blur, so it is drawn larger.
    try w.print("<filter id=\"soft\" filterUnits=\"userSpaceOnUse\" x=\"0\" y=\"0\" width=\"{d}\" height=\"{d}\" color-interpolation-filters=\"sRGB\"><feGaussianBlur stdDeviation=\"0.8\"/></filter>\n", .{ side, side });
    try w.writeAll("<g filter=\"url(#soft)\"><g opacity=\"0.36\">\n");
    try group(w, shape, .{ shapes.fall / 2.0, shapes.fall });
    for (shape.parts) |part| try drawn(w, part, 0, 2 * (shapes.line + 0.5));
    try w.writeAll("</g></g></g>\n");
    try group(w, shape, .{ 0, 0 });
    for (shape.parts) |part| try drawn(w, part, shapes.Paint.line.hex(body), 2 * shapes.line);
    // Two things with the same edge are both half there, and the lower one shines through: so no body under those.
    for (shape.parts) |part| if (!hidden(shape, part)) try drawn(w, part, shapes.Paint.body.hex(body), 0);
    for (shape.over) |over| try drawn(w, over[0], over[1].hex(body), 0);
    try w.writeAll("</g>\n</svg>\n");
}

/// Whether something else covers all of this part, up to its edge.
fn hidden(shape: shapes.Shape, part: shapes.Part) bool {
    return for (shape.over) |over| {
        if (std.meta.eql(part, over[0])) break true;
        if (part != .dot or over[0] != .ring) continue;
        const ring = over[0].ring;
        if (std.meta.eql(ring.at, part.dot.at) and std.math.approxEqAbs(f64, ring.r + ring.r_line, part.dot.r, 0.001)) break true;
    } else false;
}

fn group(w: *Io.Writer, shape: shapes.Shape, aside: [2]f64) !void {
    try w.print("<g transform=\"translate({d} {d})", .{ shapes.room + aside[0], shapes.room + aside[1] });
    if (shape.turn != 0) try w.print(" rotate({d} 12 12)", .{-45 * shape.turn});
    try w.writeAll("\">\n");
}

/// One part in one colour, wider by half of `more` on each side.
fn drawn(w: *Io.Writer, part: shapes.Part, colour: u24, more: f64) !void {
    switch (part) {
        .line => |l| try w.print("<path d=\"M{d} {d}L{d} {d}\" fill=\"none\" stroke=\"#{x:0>6}\" stroke-width=\"{d}\" stroke-linecap=\"round\"/>\n", .{ l.a[0], l.a[1], l.b[0], l.b[1], colour, 2 * l.r + more }),
        .corners => |c| {
            for (c, 0..) |at, i| try w.print("{s}{d:.3} {d:.3}", .{ if (i == 0) "<path d=\"M" else "L", at[0], at[1] });
            try w.print("Z\" fill=\"#{x:0>6}\"", .{colour});
            if (more > 0) try w.print(" stroke=\"#{x:0>6}\" stroke-width=\"{d}\" stroke-linejoin=\"round\"", .{ colour, more });
            try w.writeAll("/>\n");
        },
        .dot => |d| try w.print("<circle cx=\"{d}\" cy=\"{d}\" r=\"{d}\" fill=\"#{x:0>6}\"/>\n", .{ d.at[0], d.at[1], d.r + more / 2, colour }),
        .ring => |r| try w.print("<circle cx=\"{d}\" cy=\"{d}\" r=\"{d}\" fill=\"none\" stroke=\"#{x:0>6}\" stroke-width=\"{d}\"/>\n", .{ r.at[0], r.at[1], r.r, colour, 2 * r.r_line + more }),
        .arc => |a| {
            const x: shapes.Point = .{ a.r * a.half[0] * a.to[0], a.r * a.half[0] * a.to[1] };
            const y: shapes.Point = .{ -a.r * a.half[1] * a.to[1], a.r * a.half[1] * a.to[0] };
            try w.print("<path d=\"M{d:.3} {d:.3}A{d:.3} {d:.3} 0 {d} 1 {d:.3} {d:.3}\" fill=\"none\" stroke=\"#{x:0>6}\" stroke-width=\"{d}\" stroke-linecap=\"round\"/>\n", .{ a.at[0] + x[0] - y[0], a.at[1] + x[1] - y[1], a.r, a.r, @intFromBool(a.half[0] < 0), a.at[0] + x[0] + y[0], a.at[1] + x[1] + y[1], colour, 2 * a.r_line + more });
        },
    }
}

/// One shape in every size, as `Xcursor(3)` describes: a list of contents, then the pictures. What turns has several
/// in each size, one after the other, and each says how long it stays. The numbers have their small end first.
fn file(gpa: std.mem.Allocator, kind: cursor.Kind, body: cursor.Body) ![]u8 {
    const picture: u32 = 0xfffd0002;
    const steps = cursor.steps(kind);
    const count = @as(u32, sizes.len) * steps;
    const stays: u32 = if (steps > 1) cursor.turn_millis else 0;
    var images: [sizes.len * cursor.turn_steps]cursor.Image = undefined;
    var made: usize = 0;
    defer for (images[0..made]) |*i| i.deinit(gpa);
    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(gpa);
    try out.appendSlice(gpa, "Xcur");
    try numbers(gpa, &out, &.{ 16, 0x10000, count });
    var at = 16 + 12 * count;
    for (sizes) |size| for (0..steps) |step| {
        const image: cursor.Image = try .draw(gpa, kind, @intCast(step), body, size * 120 / 24);
        images[made] = image;
        made += 1;
        try numbers(gpa, &out, &.{ picture, size, at });
        at += 36 + image.width * image.height * 4;
    };
    for (images[0..made], 0..) |*i, n| {
        try numbers(gpa, &out, &.{ 36, picture, sizes[n / steps], 1, i.width, i.height, @intCast(i.tip[0]), @intCast(i.tip[1]), stays });
        try numbers(gpa, &out, i.pixels);
    }
    std.debug.assert(out.items.len == at);
    return out.toOwnedSlice(gpa);
}

fn numbers(gpa: std.mem.Allocator, out: *std.ArrayList(u8), all: []const u32) !void {
    for (all) |n| {
        var bytes: [4]u8 = undefined;
        std.mem.writeInt(u32, &bytes, n, .little);
        try out.appendSlice(gpa, &bytes);
    }
}

test "every shape has its picture, and every older name leads to one" {
    const gpa = std.testing.allocator;
    var known: std.StringHashMapUnmanaged(void) = .empty;
    defer known.deinit(gpa);
    for (names, 1..) |n, shape| {
        try std.testing.expect(cursor.kindOf(@intCast(shape)) != null);
        try known.putNoClobber(gpa, n, {});
    }
    try std.testing.expect(cursor.kindOf(names.len + 1) == null);
    for (alone) |own| try known.putNoClobber(gpa, own[0], {});
    for (older) |now| try std.testing.expect(known.contains(now[0]));
    for (older) |now| for (now[1]) |name| try known.putNoClobber(gpa, name, {});
    // Each picture is written under one name at least.
    var written: std.EnumSet(cursor.Kind) = .empty;
    for (1..names.len + 1) |shape| written.insert(cursor.kindOf(@intCast(shape)).?);
    for (alone) |own| written.insert(own[1]);
    try std.testing.expectEqual(std.enums.values(cursor.Kind).len, written.count());
}

test "a file holds each size once, where its list says, and it clicks inside the picture" {
    const gpa = std.testing.allocator;
    const bytes = try file(gpa, .arrow, .black);
    defer gpa.free(bytes);
    const at = struct {
        fn at(b: []const u8, i: usize) u32 {
            return std.mem.readInt(u32, b[i..][0..4], .little);
        }
    }.at;
    try std.testing.expectEqualStrings("Xcur", bytes[0..4]);
    try std.testing.expectEqual(sizes.len, at(bytes, 12));
    var end: usize = 16 + 12 * sizes.len;
    for (sizes, 0..) |size, i| {
        const head = at(bytes, 16 + 12 * i + 8);
        try std.testing.expectEqual(end, head);
        try std.testing.expectEqual(size, at(bytes, 16 + 12 * i + 4));
        try std.testing.expectEqual(size, at(bytes, head + 8));
        const w = at(bytes, head + 16);
        const h = at(bytes, head + 20);
        // Wayland apps on a screen of scale 2, 3 or 4 may only use a picture whose sides divide by it.
        if (size % 24 == 0) try std.testing.expect(w % (size / 24) == 0 and h % (size / 24) == 0);
        try std.testing.expect(at(bytes, head + 24) < w and at(bytes, head + 28) < h);
        // Its body is black, the line around it white.
        const tip = head + 36 + 4 * ((at(bytes, head + 28) + h / 5) * w + at(bytes, head + 24) + w / 10);
        try std.testing.expectEqual(0xff000000, at(bytes, tip));
        try std.testing.expectEqual(0, at(bytes, head + 32));
        end += 36 + w * h * 4;
    }
    try std.testing.expectEqual(end, bytes.len);
}

test "what turns has all its steps in every size, and each stays for a moment" {
    const gpa = std.testing.allocator;
    const bytes = try file(gpa, .busy, .white);
    defer gpa.free(bytes);
    const at = struct {
        fn at(b: []const u8, i: usize) u32 {
            return std.mem.readInt(u32, b[i..][0..4], .little);
        }
    }.at;
    const all = sizes.len * cursor.turn_steps;
    try std.testing.expectEqual(all, at(bytes, 12));
    for (0..all) |i| {
        const size = sizes[i / cursor.turn_steps];
        const head = at(bytes, 16 + 12 * i + 8);
        try std.testing.expectEqual(size, at(bytes, 16 + 12 * i + 4));
        try std.testing.expectEqual(size, at(bytes, head + 8));
        try std.testing.expectEqual(cursor.turn_millis, at(bytes, head + 32));
    }
}

test "nothing of the body lies under what covers it up to its edge" {
    const gpa = std.testing.allocator;
    for (std.enums.values(cursor.Kind)) |kind| {
        const shape = shapes.shapeOf(kind, 0);
        var out: Io.Writer.Allocating = .init(gpa);
        defer out.deinit();
        try svg(&out.writer, shape, .white);
        // Each part once for the shadow, once for the line, and once more unless it is covered.
        var covered: usize = 0;
        for (shape.parts) |part| covered += @intFromBool(hidden(shape, part));
        try std.testing.expectEqual(@as(usize, switch (kind) {
            .no, .no_drop, .help, .link, .copy, .move, .ew, .ns, .nesw, .nwse, .column, .row => 1,
            else => 0,
        }), covered);
        const drawn_things = std.mem.count(u8, out.written(), "<path") + std.mem.count(u8, out.written(), "<circle");
        try std.testing.expectEqual(3 * shape.parts.len - covered + shape.over.len, drawn_things);
        try std.testing.expectEqual(std.mem.count(u8, out.written(), "<g"), std.mem.count(u8, out.written(), "</g>"));
    }
}
