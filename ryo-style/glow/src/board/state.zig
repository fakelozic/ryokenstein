//! The pictures that lie on the desktop: which they are, where, and what the mouse does to them. Nothing here knows a
//! screen or a window; board.zig brings what happens, view.zig draws it.
//!
//! Each picture is a file in the person's Desktop folder (files.zig). Which they are is in `board`, in a folder of our own:
//! a line of words for each one from the lowest to the highest: number, kind, x, y, width, height, the file's name; then a
//! line "end". Until 2027 the pictures were in that folder too, and had no names: those move when they are found.
//!
//! The files are what counts, not the list: only a list that is there from its first line to "end" may say that one of the
//! old ones isn't wanted any more. Otherwise every picture comes back onto the desktop.

const std = @import("std");
const zui = @import("zui");
const Rect = zui.draw.Rect;
const sys = zui.os.sys;
const private_file = zui.os.private_file;
const photo = @import("pictures").photo;
const files_mod = @import("files.zig");
const Files = files_mod.Files;
const linux = std.os.linux;

/// What its file is.
pub const Kind = photo.Kind;

pub const Note = struct {
    /// Never used twice.
    number: u64,
    kind: Kind,
    /// Where it lies, in units from the top left corner of the screen.
    x: f32,
    y: f32,
    w: f32,
    h: f32,

    pub fn rect(n: *const Note) Rect {
        return .{ .x = n.x, .y = n.y, .w = n.w, .h = n.h };
    }
    fn holds(n: *const Note, x: f32, y: f32) bool {
        return x >= n.x and y >= n.y and x < n.x + n.w and y < n.y + n.h;
    }
};

/// What a picture without a name is called in the folder of the list.
pub fn fileName(buf: *[32]u8, number: u64, kind: Kind) []const u8 {
    return std.fmt.bufPrint(buf, "{x}.{t}", .{ number, kind }) catch unreachable;
}

/// A corner to pull at: bit 0 is the right side, bit 1 the lower one.
pub const Corner = u2;
pub const Hit = struct { at: usize, corner: ?Corner = null };

/// How close to a corner the mouse pulls at it.
const near = 12;
/// So far the mouse has to go before something moves: a hand is never quite still while it clicks.
const loose = 3;
/// Two clicks within this many milliseconds are a double click.
const twice = 400;
/// The most of the screen a new picture takes, each way.
const share = 0.4;
/// The least a picture is wide or high, and how much of one stays on the screen.
const least = 32;
const most_notes = 200;
const most_past = 40;
const list_name = "board";
/// The last line of a whole list.
const list_end = "end";

pub const Board = struct {
    gpa: std.mem.Allocator,
    /// From the lowest to the highest.
    notes: std.ArrayList(Note) = .empty,
    /// The one with the ring, by its number.
    picked: ?u64 = null,
    screen: [2]f32 = .{ 1920, 1080 },
    /// How it was before each of the last changes, the oldest first.
    past: std.ArrayList([]Note) = .empty,
    grip: ?Grip = null,
    clicked: struct { number: u64 = 0, at: u32 = 0 } = .{},
    /// Goes up whenever something looks different.
    version: u64 = 1,
    /// It has to be written down.
    changed: bool = false,
    /// Every picture in the folder is on the desktop, or was taken away by hand.
    whole: bool = true,

    const Grip = struct { number: u64, corner: ?Corner, from: [2]f32, was: Note, moving: bool = false };

    pub fn deinit(b: *Board) void {
        b.notes.deinit(b.gpa);
        for (b.past.items) |p| b.gpa.free(p);
        b.past.deinit(b.gpa);
    }

    pub fn find(b: *Board, number: u64) ?usize {
        for (b.notes.items, 0..) |*n, i| if (n.number == number) return i;
        return null;
    }
    pub fn note(b: *Board) ?*Note {
        return &b.notes.items[b.find(b.picked orelse return null) orelse return null];
    }

    /// Where it is shown. On a smaller screen than it was put on a part of it is always in reach.
    pub fn shown(b: *const Board, n: *const Note) Note {
        var out = n.*;
        out.x = std.math.clamp(n.x, @min(least, b.screen[0] / 2) - n.w, b.screen[0] - @min(least, b.screen[0] / 2));
        out.y = std.math.clamp(n.y, @min(least, b.screen[1] / 2) - n.h, b.screen[1] - @min(least, b.screen[1] / 2));
        return out;
    }

    /// What is at a place: the highest one, and its corner if the mouse is at one.
    pub fn hit(b: *const Board, x: f32, y: f32) ?Hit {
        var i = b.notes.items.len;
        while (i > 0) {
            i -= 1;
            const n = b.shown(&b.notes.items[i]);
            // On a small one the corners leave the middle to be moved.
            const r = @min(near, @min(n.w, n.h) / 3);
            for (0..4) |k| {
                const c: Corner = @intCast(k);
                const cx = if (c & 1 != 0) n.x + n.w else n.x;
                const cy = if (c & 2 != 0) n.y + n.h else n.y;
                if (@abs(x - cx) <= r and @abs(y - cy) <= r) return .{ .at = i, .corner = c };
            }
            if (n.holds(x, y)) return .{ .at = i };
        }
        return null;
    }

    pub fn pick(b: *Board, number: ?u64) void {
        if (std.meta.eql(b.picked, number)) return;
        b.picked = number;
        b.version += 1;
    }

    // ── the mouse ────────────────────────────────────────────────────────────────────────────

    /// The left button went down. True: it was a double click, on the picked one.
    pub fn press(b: *Board, x: f32, y: f32, time: u32) bool {
        const h = b.hit(x, y) orelse {
            b.pick(null);
            b.clicked = .{};
            return false;
        };
        const n = b.notes.orderedRemove(h.at);
        b.notes.appendAssumeCapacity(n);
        if (h.at + 1 != b.notes.items.len) {
            b.version += 1;
            b.changed = true;
        }
        b.pick(n.number);
        if (h.corner == null and b.clicked.number == n.number and time -% b.clicked.at <= twice) {
            b.clicked = .{};
            return true;
        }
        b.clicked = .{ .number = n.number, .at = time };
        b.grip = .{ .number = n.number, .corner = h.corner, .from = .{ x, y }, .was = b.shown(&n) };
        return false;
    }

    /// The mouse went on with the button down.
    pub fn drag(b: *Board, x: f32, y: f32) void {
        const g = if (b.grip) |*g| g else return;
        const dx = x - g.from[0];
        const dy = y - g.from[1];
        if (!g.moving) {
            if (@abs(dx) < loose and @abs(dy) < loose) return;
            g.moving = true;
            b.clicked = .{};
            b.keep();
        }
        const n = &b.notes.items[b.find(g.number) orelse return];
        const w = g.was;
        n.* = w;
        if (g.corner) |c| {
            const right = c & 1 != 0;
            const low = c & 2 != 0;
            // As far as the mouse went along the line through both corners.
            const by = ((if (right) dx else -dx) * w.w + (if (low) dy else -dy) * w.h) / (w.w * w.w + w.h * w.h);
            const small = @min(1, least / @min(w.w, w.h));
            const large = @max(1, @min(b.screen[0] / w.w, b.screen[1] / w.h));
            const k = std.math.clamp(1 + by, small, large);
            n.w = w.w * k;
            n.h = w.h * k;
            if (!right) n.x = w.x + w.w - n.w;
            if (!low) n.y = w.y + w.h - n.h;
        } else {
            n.x += dx;
            n.y += dy;
            n.* = b.shown(n);
        }
        b.version += 1;
    }

    /// The button is up again.
    pub fn release(b: *Board) void {
        const g = b.grip orelse return;
        b.grip = null;
        if (!g.moving) return;
        b.changed = true;
        b.version += 1;
    }

    // ── changes ──────────────────────────────────────────────────────────────────────────────

    /// How it is now can come back.
    fn keep(b: *Board) void {
        const now = b.gpa.dupe(Note, b.notes.items) catch return;
        if (b.past.items.len == most_past) b.gpa.free(b.past.orderedRemove(0));
        b.past.append(b.gpa, now) catch b.gpa.free(now);
    }

    /// Room for one more picture.
    pub fn full(b: *const Board) bool {
        return b.notes.items.len >= most_notes;
    }

    /// A new one of `size`, in units, around a place, or in the middle of the screen. A large one is made smaller.
    pub fn add(b: *Board, number: u64, kind: Kind, size: [2]f32, at: ?[2]f32) !void {
        if (b.full()) return error.Full;
        try b.notes.ensureUnusedCapacity(b.gpa, 1);
        b.keep();
        b.place(number, kind, size, at);
        b.picked = number;
    }
    /// There is room for it.
    fn place(b: *Board, number: u64, kind: Kind, size: [2]f32, at: ?[2]f32) void {
        const s = b.screen;
        const k = @max(@min(1, @min(s[0] * share / size[0], s[1] * share / size[1])), least / @max(size[0], size[1]));
        const w = @max(1, size[0] * k);
        const h = @max(1, size[1] * k);
        const middle = at orelse .{ s[0] / 2, s[1] / 2 };
        const edge = 8;
        var x = std.math.clamp(@round(middle[0] - w / 2), edge, @max(edge, s[0] - w - edge));
        var y = std.math.clamp(@round(middle[1] - h / 2), edge, @max(edge, s[1] - h - edge));
        // Not exactly over another one: that would look as if nothing had come.
        for (b.notes.items) |_| {
            const same = for (b.notes.items) |*n| {
                if (@abs(n.x - x) < 1 and @abs(n.y - y) < 1) break true;
            } else false;
            if (!same) break;
            x += 24;
            y += 24;
        }
        b.notes.appendAssumeCapacity(.{ .number = number, .kind = kind, .x = x, .y = y, .w = w, .h = h });
        b.changed = true;
        b.version += 1;
    }

    /// Takes the picked one away.
    pub fn remove(b: *Board) void {
        const i = b.find(b.picked orelse return) orelse return;
        b.grip = null;
        b.keep();
        _ = b.notes.orderedRemove(i);
        b.picked = null;
        b.changed = true;
        b.version += 1;
    }

    /// One that can't be shown, without a way back.
    pub fn forget(b: *Board, number: u64) void {
        const i = b.find(number) orelse return;
        if (b.grip) |g| if (g.number == number) {
            b.grip = null;
        };
        _ = b.notes.orderedRemove(i);
        if (b.picked == number) b.picked = null;
        b.changed = true;
        b.version += 1;
    }

    /// Takes the last change back.
    pub fn undo(b: *Board) void {
        const was = b.past.pop() orelse return;
        defer b.gpa.free(was);
        b.grip = null;
        b.notes.clearRetainingCapacity();
        b.notes.appendSlice(b.gpa, was) catch return;
        if (b.picked) |n| if (b.find(n) == null) {
            b.picked = null;
        };
        b.changed = true;
        b.version += 1;
    }

    // ── on the disk ──────────────────────────────────────────────────────────────────────────

    /// Writes it down if it changed.
    pub fn save(b: *Board, folder: sys.Path, files: *const Files) !void {
        if (!b.changed) return;
        var out: std.Io.Writer.Allocating = .init(b.gpa);
        defer out.deinit();
        for (b.notes.items) |*n| {
            try out.writer.print("{x} {t} {d:.1} {d:.1} {d:.1} {d:.1}", .{ n.number, n.kind, n.x, n.y, n.w, n.h });
            if (files.all.getPtr(n.number)) |f| if (f.at == .desktop) {
                try out.writer.writeByte(' ');
                try std.Uri.Component.percentEncode(&out.writer, f.name.slice(), oneWord);
            };
            try out.writer.writeByte('\n');
        }
        if (b.whole) try out.writer.writeAll(list_end ++ "\n");
        const at = try sys.Path.join(&.{ folder.slice(), list_name });
        try sys.makePath(folder.slice(), 0o700);
        try private_file.replace(at.slice(), out.written());
        b.changed = false;
    }

    fn oneWord(c: u8) bool {
        return c > ' ' and c != '%' and c != 0x7f;
    }

    /// Reads what was written down, and puts the folder in order: with a whole list the old pictures that aren't in it go,
    /// otherwise they come back. `dots`: so many of the screen are one unit.
    pub fn load(b: *Board, folder: sys.Path, files: *Files, dots: f32) void {
        b.whole = b.read(folder, files) catch false;
        b.version += 1;
        var others: std.ArrayList(Note) = .empty;
        defer others.deinit(b.gpa);
        b.unlisted(folder, &others) catch {
            b.whole = false;
        };
        if (b.whole) {
            for (others.items) |*n| if (path(folder, n)) |p| sys.removeIfThere(p.z()) catch {};
            return;
        }
        // The oldest first, as they came.
        std.mem.sort(Note, others.items, {}, struct {
            fn before(_: void, x: Note, y: Note) bool {
                return x.number < y.number;
            }
        }.before);
        b.whole = true;
        for (others.items, 0..) |*n, i| b.bringBack(files, n, i, dots) catch {
            b.whole = false;
        };
        b.strays(files, others.items.len, dots) catch {
            b.whole = false;
        };
        b.changed = true;
    }
    /// Those that were in the Desktop folder already.
    fn strays(b: *Board, files: *Files, from: usize, dots: f32) !void {
        var names: std.ArrayList(files_mod.Name) = .empty;
        defer names.deinit(b.gpa);
        try files.strays(&names);
        std.mem.sort(files_mod.Name, names.items, {}, struct {
            fn before(_: void, x: files_mod.Name, y: files_mod.Name) bool {
                return std.mem.lessThan(u8, x.slice(), y.slice());
            }
        }.before);
        for (names.items, from..) |*name, i| {
            const kind = std.meta.stringToEnum(Kind, std.mem.trimStart(u8, std.fs.path.extension(name.slice()), ".")) orelse continue;
            var number: u64 = 1;
            for (files.all.keys()) |k| number = @max(number, k + 1);
            if (!try files.know(number, kind, name.slice())) continue;
            b.show(files, number, kind, i, dots) catch |e| {
                files.leave(number);
                if (e == error.Full or e == error.OutOfMemory) return e;
            };
        }
    }
    /// True: all of the list is there. A line that makes no sense is left out.
    fn read(b: *Board, folder: sys.Path, files: *Files) !bool {
        const at = try sys.Path.join(&.{ folder.slice(), list_name });
        const text = try private_file.readAlloc(b.gpa, at.z(), 1 << 18, null);
        defer b.gpa.free(text);
        var lines = std.mem.tokenizeScalar(u8, text, '\n');
        var good = true;
        while (lines.next()) |line| {
            if (std.mem.eql(u8, line, list_end)) return good and lines.next() == null;
            const n, const name = parse(line) orelse {
                good = false;
                continue;
            };
            if (b.find(n.number) != null) continue;
            if (b.full()) return false;
            try b.notes.ensureUnusedCapacity(b.gpa, 1);
            if (name.len > 0) {
                var buf: [3 * 255]u8 = undefined;
                if (name.len > buf.len) continue;
                @memcpy(buf[0..name.len], name);
                // Thrown away while nobody looked: it is gone from here, too.
                if (!try files.know(n.number, n.kind, std.Uri.percentDecodeInPlace(buf[0..name.len]))) {
                    b.changed = true;
                    continue;
                }
            } else {
                const there = try files.bring(n.number, n.kind);
                if (!there or files.all.get(n.number).?.at == .desktop) b.changed = true;
                if (!there) continue;
            }
            b.notes.appendAssumeCapacity(n);
        }
        return false;
    }
    /// One whose place is lost: they are laid out in rows.
    fn bringBack(b: *Board, files: *Files, n: *const Note, i: usize, dots: f32) !void {
        if (b.full()) return error.Full;
        if (!try files.bring(n.number, n.kind)) return;
        b.show(files, n.number, n.kind, i, dots) catch |e| {
            if (e != error.OutOfMemory) return files.leave(n.number);
            // It isn't on the desktop, but nobody took it away.
            _ = files.all.orderedRemove(n.number);
            return e;
        };
    }
    fn show(b: *Board, files: *const Files, number: u64, kind: Kind, i: usize, dots: f32) !void {
        if (b.full()) return error.Full;
        try b.notes.ensureUnusedCapacity(b.gpa, 1);
        const p = files.path(number) orelse return error.NoFile;
        const data = try private_file.readAlloc(b.gpa, p.z(), photo.most_file, null);
        defer b.gpa.free(data);
        const raw = try photo.decode(b.gpa, data);
        defer b.gpa.free(raw.rgba);
        // Three beside each other, and two rows of them.
        const column: f32 = @floatFromInt(i % 3);
        const row: f32 = @floatFromInt(i / 3 % 2);
        b.place(number, kind, .{ @as(f32, @floatFromInt(raw.width)) / dots, @as(f32, @floatFromInt(raw.height)) / dots }, .{ b.screen[0] * (column + 0.5) / 3, b.screen[1] * (row + 0.5) / 2 });
    }
    /// And the rest of the line: the file's name, or nothing.
    fn parse(line: []const u8) ?struct { Note, []const u8 } {
        var it = std.mem.tokenizeScalar(u8, line, ' ');
        const number = std.fmt.parseInt(u64, it.next() orelse return null, 16) catch return null;
        const kind = std.meta.stringToEnum(Kind, it.next() orelse return null) orelse return null;
        var v: [4]f32 = undefined;
        for (&v) |*f| {
            f.* = std.fmt.parseFloat(f32, it.next() orelse return null) catch return null;
            if (!(@abs(f.*) < 100_000)) return null;
        }
        if (v[2] < 1 or v[3] < 1) return null;
        return .{ .{ .number = number, .kind = kind, .x = v[0], .y = v[1], .w = v[2], .h = v[3] }, it.next() orelse "" };
    }

    /// The pictures in the folder that aren't in the list. Only files called as ours are.
    fn unlisted(b: *Board, folder: sys.Path, to: *std.ArrayList(Note)) !void {
        const dir = sys.open(folder.z(), .{ .ACCMODE = .RDONLY, .DIRECTORY = true, .CLOEXEC = true }, 0) catch |e| return if (e == error.FileNotFound) {} else e;
        defer sys.close(dir);
        var buf: [4096]u8 align(8) = undefined;
        while (true) {
            const n = try sys.check(linux.getdents64(dir, &buf, buf.len));
            if (n == 0) return;
            var i: usize = 0;
            while (i < n) {
                const e: *align(1) linux.dirent64 = @ptrCast(&buf[i]);
                const name = std.mem.sliceTo(@as([*:0]const u8, @ptrCast(&buf[i + @offsetOf(linux.dirent64, "name")])), 0);
                i += e.reclen;
                const dot = std.mem.findScalar(u8, name, '.') orelse continue;
                const number = std.fmt.parseInt(u64, name[0..dot], 16) catch continue;
                const kind = std.meta.stringToEnum(Kind, name[dot + 1 ..]) orelse continue;
                if (b.find(number) == null) try to.append(b.gpa, .{ .number = number, .kind = kind, .x = 0, .y = 0, .w = 1, .h = 1 });
            }
        }
    }
};

fn path(folder: sys.Path, n: *const Note) ?sys.Path {
    var name: [32]u8 = undefined;
    return sys.Path.join(&.{ folder.slice(), fileName(&name, n.number, n.kind) }) catch null;
}
/// A picture that can't be read may still be all there is of it: it stays in the folder, under a name that isn't one of
/// ours.
pub fn aside(folder: sys.Path, number: u64, kind: Kind) void {
    const from = path(folder, &.{ .number = number, .kind = kind, .x = 0, .y = 0, .w = 1, .h = 1 }) orelse return;
    var buf: [4096 + 8]u8 = undefined;
    const to = std.fmt.bufPrintSentinel(&buf, "{s}.broken", .{from.slice()}, 0) catch return;
    sys.rename(from.z(), to.ptr) catch {};
}

/// Where the list is kept.
pub fn folderOf(env: sys.Environ) ?sys.Path {
    if (env.folder("XDG_DATA_HOME")) |d| return sys.Path.join(&.{ d, "ryo/board" }) catch null;
    return sys.Path.join(&.{ env.folder("HOME") orelse return null, ".local/share/ryo/board" }) catch null;
}
