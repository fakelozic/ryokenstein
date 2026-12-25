//! Flick, the mouse pointer, as a cursor theme: for apps that draw the pointer themselves (X11, older
//! GTK, Java) and for other desktops. The pictures are the ones ryo-cage draws (`cursor.zig`), so an app
//! has the same arrow as everything around it.
//!
//!     zig build flick -- FOLDER      writes Flick, Flick-Black, Flick-Ember and Flick-Ember-Black

const std = @import("std");
const cursor = @import("cursor.zig");
const Io = std.Io;

/// Sizes a person can choose. A theme's size counts the arrow's 24 units, not the room around it. The
/// largest are for screens that show everything two, three or four times as large.
const sizes = [_]u32{ 24, 30, 36, 42, 48, 60, 72, 96 };

/// The names of `wp_cursor_shape_v1`, its number 1 first; they come from the web's CSS.
const names = [_][:0]const u8{
    "default",       "context-menu", "help",       "pointer",    "progress",   "wait",        "cell",     "crosshair", "text",
    "vertical-text", "alias",        "copy",       "move",       "no-drop",    "not-allowed", "grab",     "grabbing",  "e-resize",
    "n-resize",      "ne-resize",    "nw-resize",  "s-resize",   "se-resize",  "sw-resize",   "w-resize", "ew-resize", "ns-resize",
    "nesw-resize",   "nwse-resize",  "col-resize", "row-resize", "all-scroll", "zoom-in",     "zoom-out", "dnd-ask",   "all-resize",
};

/// Pictures that only a theme has: the protocol doesn't know them.
const alone = [_]struct { [:0]const u8, cursor.Kind }{.{ "up_arrow", .up }};

/// What X11, Qt and GTK called them before, each with its name above.
const older = [_][2][:0]const u8{
    .{ "left_ptr", "default" },             .{ "arrow", "default" },                 .{ "top_left_arrow", "default" },
    .{ "X_cursor", "default" },             .{ "dnd-none", "default" },              .{ "dnd-move", "default" },
    .{ "dnd-copy", "copy" },                .{ "dnd-link", "alias" },                .{ "link", "alias" },
    .{ "hand1", "pointer" },                .{ "hand2", "pointer" },                 .{ "pointing_hand", "pointer" },
    .{ "openhand", "grab" },                .{ "closedhand", "grabbing" },           .{ "question_arrow", "help" },
    .{ "whats_this", "help" },              .{ "left_ptr_help", "help" },            .{ "left_ptr_watch", "progress" },
    .{ "half-busy", "progress" },           .{ "watch", "wait" },                    .{ "xterm", "text" },
    .{ "ibeam", "text" },                   .{ "cross", "crosshair" },               .{ "cross_reverse", "crosshair" },
    .{ "diamond_cross", "crosshair" },      .{ "tcross", "crosshair" },              .{ "plus", "cell" },
    .{ "forbidden", "not-allowed" },        .{ "circle", "not-allowed" },            .{ "crossed_circle", "not-allowed" },
    .{ "dnd-no-drop", "no-drop" },          .{ "fleur", "all-scroll" },              .{ "size_all", "all-scroll" },
    .{ "left_side", "w-resize" },           .{ "right_side", "e-resize" },           .{ "top_side", "n-resize" },
    .{ "bottom_side", "s-resize" },         .{ "top_left_corner", "nw-resize" },     .{ "top_right_corner", "ne-resize" },
    .{ "bottom_left_corner", "sw-resize" }, .{ "bottom_right_corner", "se-resize" }, .{ "sb_h_double_arrow", "ew-resize" },
    .{ "size_hor", "ew-resize" },           .{ "h_double_arrow", "ew-resize" },      .{ "sb_v_double_arrow", "ns-resize" },
    .{ "size_ver", "ns-resize" },           .{ "v_double_arrow", "ns-resize" },      .{ "fd_double_arrow", "nesw-resize" },
    .{ "size_bdiag", "nesw-resize" },       .{ "bd_double_arrow", "nwse-resize" },   .{ "size_fdiag", "nwse-resize" },
    .{ "split_h", "col-resize" },           .{ "split_v", "row-resize" },            .{ "up-arrow", "up_arrow" },
    .{ "center_ptr", "up_arrow" },          .{ "color-picker", "crosshair" },        .{ "pencil", "crosshair" },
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
    try into.deleteTree(io, try std.fmt.bufPrint(&path, "{s}/cursors", .{folder}));
    var dir = try into.createDirPathOpen(io, folder, .{});
    defer dir.close(io);
    var text: [200]u8 = undefined;
    try dir.writeFile(io, .{ .sub_path = "index.theme", .data = try std.fmt.bufPrint(&text, "[Icon Theme]\nName={s}\nComment=The mouse pointer of Ryokenstein, sharp at every scale\n", .{folder}) });
    var cursors = try dir.createDirPathOpen(io, "cursors", .{});
    defer cursors.close(io);
    for (alone) |own| {
        const bytes = try file(gpa, own[1], body);
        defer gpa.free(bytes);
        try cursors.writeFile(io, .{ .sub_path = own[0], .data = bytes });
    }
    var first: std.EnumArray(cursor.Kind, ?[:0]const u8) = .initFill(null);
    for (names, 1..) |n, shape| {
        const kind = cursor.kindOf(@intCast(shape)).?;
        if (first.get(kind)) |same| {
            try cursors.symLink(io, same, n, .{});
            continue;
        }
        const bytes = try file(gpa, kind, body);
        defer gpa.free(bytes);
        try cursors.writeFile(io, .{ .sub_path = n, .data = bytes });
        first.set(kind, n);
    }
    for (older) |pair| try cursors.symLink(io, pair[1], pair[0], .{});
}

/// One picture in every size, as `Xcursor(3)` describes: a list of contents, then the pictures. The numbers
/// have their small end first.
fn file(gpa: std.mem.Allocator, kind: cursor.Kind, body: cursor.Body) ![]u8 {
    const picture: u32 = 0xfffd0002;
    var images: [sizes.len]cursor.Image = undefined;
    var made: usize = 0;
    defer for (images[0..made]) |*i| i.deinit(gpa);
    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(gpa);
    try out.appendSlice(gpa, "Xcur");
    try numbers(gpa, &out, &.{ 16, 0x10000, sizes.len });
    var at: u32 = 16 + 12 * sizes.len;
    for (sizes, &images) |size, *image| {
        image.* = try .draw(gpa, kind, body, size * 120 / 24);
        made += 1;
        try numbers(gpa, &out, &.{ picture, size, at });
        at += 36 + image.width * image.height * 4;
    }
    for (sizes, &images) |size, *i| {
        try numbers(gpa, &out, &.{ 36, picture, size, 1, i.width, i.height, @intCast(i.tip[0]), @intCast(i.tip[1]), 0 });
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
    for (1..names.len + 1) |shape| try std.testing.expect(cursor.kindOf(@intCast(shape)) != null);
    try std.testing.expect(cursor.kindOf(names.len + 1) == null);
    for (older, 0..) |pair, i| {
        const known = for (names) |n| {
            if (std.mem.eql(u8, n, pair[1])) break true;
        } else std.mem.eql(u8, alone[0][0], pair[1]);
        try std.testing.expect(known);
        for (names) |n| try std.testing.expect(!std.mem.eql(u8, n, pair[0]));
        for (older[0..i]) |p| try std.testing.expect(!std.mem.eql(u8, p[0], pair[0]));
    }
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
        end += 36 + w * h * 4;
    }
    try std.testing.expectEqual(end, bytes.len);
}
