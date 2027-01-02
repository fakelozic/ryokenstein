//! Apps that copy something, without a window program: what they do is said by hand. For the tests here and those of a shell.

const std = @import("std");
const zui = @import("zui");
const file = @import("file.zig");
const work_mod = @import("work.zig");
const picture_mod = @import("picture.zig");
const List = @import("list.zig").List;
const Allocator = std.mem.Allocator;

pub fn thing(gpa: Allocator, what: file.What, bytes: []const u8, beside: ?file.Part) !work_mod.Made {
    var parts: [2]file.Part = .{ .{ .kind = switch (what) {
        .text => .text,
        .files => .uris,
        .picture => .png,
    }, .bytes = bytes }, undefined };
    if (beside) |b| parts[1] = b;
    const size = file.head_size + bytes.len + if (beside) |b| b.bytes.len else 0;
    const all = try file.pack(work_mod.roomFor(gpa, size), what, .{ 0, 0 }, parts[0..if (beside == null) 1 else 2]);
    return .{ .facts = file.facts(all, all.len).?, .blob = try .make(gpa, all), .words = try file.wordsOf(gpa, what, bytes) };
}

/// An app copies a text, and it is read at once.
pub fn copy(c: *List, words: []const u8) !void {
    return give(c, try thing(c.gpa, .text, words, null));
}
/// Or something else.
pub fn give(c: *List, made: work_mod.Made) !void {
    c.heard(.there);
    c.made(c.turn, made);
}
/// An app copies a picture, a PNG. It has its preview at once.
pub fn picture(c: *List, png: []const u8) !void {
    const seen = picture_mod.read(c.gpa, .png, png) orelse return error.NoPicture;
    defer if (seen.preview) |b| c.gpa.free(b);
    const parts = [_]file.Part{ .{ .kind = .png, .bytes = png }, .{ .kind = .preview, .bytes = seen.preview orelse "" } };
    return give(c, try work_mod.assemble(c.gpa, .picture, seen.px, parts[0..if (seen.preview == null) 1 else 2]));
}
/// Or one that is too large for that.
pub fn hugePicture(c: *List, px: [2]u32) !void {
    return give(c, try work_mod.assemble(c.gpa, .picture, px, &.{.{ .kind = .png, .bytes = "\x89PNG and more" }}));
}
