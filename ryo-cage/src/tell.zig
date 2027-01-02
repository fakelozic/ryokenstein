//! What the window program says on stderr, which is the system's log once somebody is logged in. A complaint is counted
//! there by `ryo-faults` (../parts/faults); a note isn't.

const std = @import("std");
const linux = std.os.linux;

/// Something went wrong.
pub fn complain(comptime fmt: []const u8, args: anytype) void {
    std.debug.print("ryo-cage: " ++ fmt ++ "\n", args);
}

/// How things are, for whoever looks into it. systemd takes the mark away again, and a terminal doesn't get it.
pub fn note(comptime fmt: []const u8, args: anytype) void {
    std.debug.print("{s}ryo-cage: " ++ fmt ++ "\n", .{if (toLog()) "<5>" else ""} ++ args);
}

/// systemd's log is a socket; a terminal and a file are not.
fn toLog() bool {
    const once = struct {
        var is: enum { unknown, yes, no } = .unknown;
    };
    if (once.is == .unknown) {
        var it: linux.Statx = undefined;
        const ok = linux.errno(linux.statx(2, "", linux.AT.EMPTY_PATH, .{ .TYPE = true }, &it)) == .SUCCESS;
        once.is = if (ok and linux.S.ISSOCK(it.mode)) .yes else .no;
    }
    return once.is == .yes;
}
