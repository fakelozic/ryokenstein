//! A card's own volume that can't be believed.
//!
//! A device at USB says how much quieter each step of its own volume is. Some say nonsense: a headset with 100 steps says
//! that all of them together are 0.39 dB, which nobody could hear. The sound server believes it. For half as loud it takes
//! the lowest step, does the rest by itself, and nothing is heard at all: the lowest step is silence. Only at 100 % there
//! is sound.
//!
//! Used in another way ("digital"), the server leaves that volume alone, and the card stays as quiet as it was.
//!
//! So such a volume is set to its loudest once, when the card comes, and then left alone in every way the card is used:
//! the server makes it quieter by itself, as it does for cards that have no volume at all.

const std = @import("std");
const zui = @import("zui");
const sound = @import("sound");
const sys = zui.os.sys;
const abi = sound.alsa.abi;
const does = sound.alsa.does;
const linux = std.os.linux;

/// For udev, and from it for PipeWire.
pub const says = "ACP_PROFILE_SET=ryo-own-volume.conf\n";

/// How loud the steps of a volume are, as its card says it, in hundredths of a dB.
pub const Span = struct { steps: i64, low: i32, high: i32 };

/// So many steps are there to be heard. 3 dB from one end to the other is hardly any difference.
pub fn nonsense(s: Span) bool {
    return s.steps >= 10 and @as(i64, s.high) - s.low < 300;
}

pub fn open(number: u8) ?sys.fd_t {
    var b: [32]u8 = undefined;
    const path = std.fmt.bufPrintSentinel(&b, "/dev/snd/controlC{d}", .{number}, 0) catch return null;
    return sys.open(path.ptr, .{ .ACCMODE = .RDWR, .NONBLOCK = true, .CLOEXEC = true }, 0) catch null;
}

/// True: it has such a volume, and that is at its loudest now.
pub fn full(fd: sys.fd_t) bool {
    var ids: [256]abi.Id = undefined;
    var all: abi.List = .{ .space = ids.len, .ids = &ids };
    if (!does(fd, abi.elem_list, &all)) return false;
    var any = false;
    for (ids[0..@min(all.used, ids.len)]) |id| {
        // Not how loud one hears oneself, and only what makes the whole card louder.
        const m = sound.alsa.meaning(std.mem.sliceTo(&id.name, 0)) orelse continue;
        if (id.iface != abi.mixer or m.what != .volume) continue;
        var info: abi.Info = .{ .id = .{ .numid = id.numid } };
        if (!does(fd, abi.elem_info, &info) or info.type != abi.integer or info.count == 0 or info.count > 128) continue;
        const wanted = abi.read_write | abi.says_loudness;
        if (info.access & wanted != wanted) continue;
        var said: Said = .{ .id = id.numid };
        if (!does(fd, abi.tlv_read, &said)) continue;
        const ends = said.ends() orelse continue;
        if (!nonsense(.{ .steps = info.range.max - info.range.min, .low = ends[0], .high = ends[1] })) continue;
        var v: abi.Value = .{ .id = .{ .numid = id.numid } };
        @memset(v.values[0..info.count], info.range.max);
        if (does(fd, abi.elem_write, &v)) any = true;
    }
    return any;
}

/// What the kernel says of a volume's loudness: a kind, a length, and what belongs to that.
const Said = extern struct {
    id: u32,
    length: u32 = @sizeOf([16]u32),
    words: [16]u32 = @splat(0),

    /// The quietest and the loudest. Cards at USB say it in this way, and no other.
    fn ends(s: *const Said) ?[2]i32 {
        const min_max = 4;
        const min_max_mute = 5;
        if (s.words[0] != min_max and s.words[0] != min_max_mute or s.words[1] < 8) return null;
        return .{ @bitCast(s.words[2]), @bitCast(s.words[3]) };
    }
};

const t = std.testing;

test "a hundred steps that nobody could hear are nonsense, and real ones aren't" {
    // The headset it was found with.
    try t.expect(nonsense(.{ .steps = 100, .low = 0, .high = 39 }));
    try t.expect(!nonsense(.{ .steps = 37, .low = -1287, .high = 562 }));
    try t.expect(!nonsense(.{ .steps = 87, .low = -6525, .high = 0 }));
    // A switch with a few steps is no volume.
    try t.expect(!nonsense(.{ .steps = 3, .low = 0, .high = 200 }));
    // Numbers as large as they come.
    try t.expect(!nonsense(.{ .steps = 100, .low = std.math.minInt(i32), .high = std.math.maxInt(i32) }));
    // The wrong way round.
    try t.expect(nonsense(.{ .steps = 100, .low = 100, .high = -100 }));
}

test "what the kernel says is read, and what is something else isn't" {
    var s: Said = .{ .id = 4 };
    s.words[0..4].* = .{ 4, 8, 0, 39 };
    try t.expectEqual([2]i32{ 0, 39 }, s.ends().?);
    s.words[0..4].* = .{ 5, 8, @bitCast(@as(i32, -1287)), 562 };
    try t.expectEqual([2]i32{ -1287, 562 }, s.ends().?);
    // A scale, as built-in cards say it: those are right.
    s.words[0..4].* = .{ 1, 8, @bitCast(@as(i32, -6525)), 75 };
    try t.expectEqual(null, s.ends());
    try t.expectEqual(null, (Said{ .id = 4 }).ends());
}
