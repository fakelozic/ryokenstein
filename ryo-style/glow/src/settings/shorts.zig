//! Short words that the window program makes long ones while they are typed (`ryo-cage/src/grow.zig`): what stands in
//! the two fields of their page, and what is wrong with it.

const std = @import("std");
const Short = @import("../prefs.zig").Prefs.Short;

/// As `Short` in ryo-cage's `grow.zig` has them, in letters.
pub const longest = 32;
pub const longest_to = 500;

pub const Shorts = struct {
    from: Words(longest * 4) = .{},
    to: Words(longest_to * 4) = .{},

    fn Words(comptime room: usize) type {
        return struct {
            buf: [room]u8 = undefined,
            len: usize = 0,
            /// More was typed than there is room for.
            over: bool = false,

            pub fn slice(w: *const @This()) []const u8 {
                return w.buf[0..w.len];
            }
            pub fn typed(w: *@This(), text: []const u8) void {
                const s = std.mem.trim(u8, text, " \t");
                w.over = s.len > room;
                if (w.over) return;
                w.len = s.len;
                @memcpy(w.buf[0..s.len], s);
            }
        };
    }

    /// Words for people, or null: it can be added.
    pub fn wrong(q: *const Shorts) ?[]const u8 {
        const from = q.from.slice();
        if (std.mem.findAny(u8, from, " \t") != null) return "The short text can’t have a space in it.";
        if (q.from.over or letters(from) > longest) return std.fmt.comptimePrint("The short text can have {d} letters at most.", .{longest});
        if (q.to.over or letters(q.to.slice()) > longest_to) return std.fmt.comptimePrint("The long text can have {d} letters at most.", .{longest_to});
        return null;
    }
    fn letters(s: []const u8) usize {
        return std.unicode.utf8CountCodepoints(s) catch s.len;
    }

    /// All of them with this one. One that was there with the same short word is replaced.
    pub fn with(q: *const Shorts, a: std.mem.Allocator, old: []const Short) ![]const Short {
        const one: Short = .{ .from = q.from.slice(), .to = q.to.slice() };
        for (old, 0..) |s, i| if (std.mem.eql(u8, s.from, one.from)) {
            const all = try a.dupe(Short, old);
            all[i] = one;
            return all;
        };
        return std.mem.concat(a, Short, &.{ old, &.{one} });
    }
};
