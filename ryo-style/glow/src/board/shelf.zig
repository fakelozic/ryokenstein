//! The dots of the pictures on the desktop, as large as they are shown and no larger: a screenful of photos would take
//! hundreds of megabytes. One that is to be shown in another size is read from its file once more.

const std = @import("std");
const zui = @import("zui");
const photo = @import("../photo.zig");
const state = @import("state.zig");
const Image = zui.draw.canvas.Image;
const Allocator = std.mem.Allocator;
const sys = zui.os.sys;

const most_file = photo.most_file;

pub const Shown = struct {
    number: u64,
    image: Image,
    /// Parts of it are see-through: it has no edge and no shadow then, or they would be seen in it.
    clear: bool,
    /// Asked for in the last picture of the desktop.
    asked: bool = true,
};

const Want = struct { number: u64, kind: state.Kind, size: [2]u32 };

pub const Shelf = struct {
    gpa: Allocator,
    folder: sys.Path,
    have: std.ArrayList(Shown) = .empty,
    /// Those to be read, at most one for each.
    wants: std.ArrayList(Want) = .empty,
    made: u64 = 0,

    pub fn deinit(s: *Shelf) void {
        for (s.have.items) |*h| s.gpa.free(h.image.pixels);
        s.have.deinit(s.gpa);
        s.wants.deinit(s.gpa);
    }

    /// Before the desktop is drawn.
    pub fn begin(s: *Shelf) void {
        for (s.have.items) |*h| h.asked = false;
        s.wants.clearRetainingCapacity();
    }
    /// The picture, `size` in dots. While it isn't there in that size it is the one before, or null. `settled`: it won't
    /// have another size with the next move of the mouse.
    pub fn get(s: *Shelf, n: *const state.Note, size: [2]u32, settled: bool) ?*const Shown {
        const h = for (s.have.items) |*h| {
            if (h.number == n.number) break h;
        } else null;
        const right = if (h) |q| q.image.width == size[0] and q.image.height == size[1] else false;
        if (!right and (settled or h == null)) s.wants.append(s.gpa, .{ .number = n.number, .kind = n.kind, .size = size }) catch {};
        if (h) |q| q.asked = true;
        return h;
    }
    /// After it was drawn, and nothing draws what isn't there any more.
    pub fn end(s: *Shelf) void {
        var i: usize = 0;
        while (i < s.have.items.len) {
            if (s.have.items[i].asked) i += 1 else s.gpa.free(s.have.swapRemove(i).image.pixels);
        }
    }

    /// Reads one of those that are wanted, a few hundredths of a second for a large one. Gives back what came of it, or
    /// null when there is nothing left to do. A `broken` one is put aside.
    pub fn step(s: *Shelf) ?union(enum) { came, broken: u64 } {
        const w = s.wants.pop() orelse return null;
        s.read(w) catch |e| {
            if (e == error.OutOfMemory) return .came;
            state.aside(s.folder, &note(w));
            return .{ .broken = w.number };
        };
        return .came;
    }
    fn note(w: Want) state.Note {
        return .{ .number = w.number, .kind = w.kind, .x = 0, .y = 0, .w = 1, .h = 1 };
    }
    fn read(s: *Shelf, w: Want) !void {
        const n = note(w);
        var b: [32]u8 = undefined;
        const at = try sys.Path.join(&.{ s.folder.slice(), n.file(&b) });
        const data = try zui.os.private_file.readAlloc(s.gpa, at.z(), most_file, null);
        defer s.gpa.free(data);
        const raw = try photo.decode(s.gpa, data);
        defer s.gpa.free(raw.rgba);
        try s.give(w.number, &raw, w.size);
    }

    /// One that is read already.
    pub fn give(s: *Shelf, number: u64, raw: *const photo.Raw, size: [2]u32) !void {
        const from = try s.gpa.alloc(u32, @as(usize, raw.width) * raw.height);
        defer s.gpa.free(from);
        var solid: u8 = 255;
        for (from, 0..) |*p, i| {
            const c = raw.rgba[i * 4 ..][0..4];
            solid = @min(solid, c[3]);
            p.* = @as(u32, c[3]) << 24 | @as(u32, part(c[0], c[3])) << 16 | @as(u32, part(c[1], c[3])) << 8 | part(c[2], c[3]);
        }
        const out = try s.gpa.alloc(u32, @as(usize, size[0]) * size[1]);
        errdefer s.gpa.free(out);
        if (size[0] == raw.width and size[1] == raw.height) @memcpy(out, from) else try zui.draw.resize.resize(s.gpa, out, size[0], size[1], .{ .pixels = from, .width = raw.width, .height = raw.height }, zui.draw.resize.crisp);
        s.made += 1;
        const new: Shown = .{ .number = number, .clear = solid < 250, .image = .{ .pixels = out, .width = size[0], .height = size[1], .id = s.made } };
        for (s.have.items) |*h| if (h.number == number) {
            s.gpa.free(h.image.pixels);
            h.* = new;
            return;
        };
        try s.have.append(s.gpa, new);
    }
    /// What the drawing takes: multiplied by how solid it is.
    fn part(c: u8, a: u8) u8 {
        return @intCast((@as(u32, c) * a + 127) / 255);
    }
};
