//! The wires to the monitors, as the kernel has them: /dev/i2c-N. They are open only for the moment something is said,
//! so that other programs can use them too.

const std = @import("std");
const zui = @import("zui");
const ddc = @import("ddc.zig");
const sys = zui.os.sys;
const linux = std.os.linux;

pub const Error = error{ NotAllowed, Failed };

const Message = extern struct { address: u16, flags: u16, len: u16, bytes: [*]u8 };
const All = extern struct { messages: [*]Message, count: u32 };
const reads: u16 = 1;
/// I2C_RDWR.
const transfer = 0x0707;

pub const Wires = struct {
    pub fn write(_: *Wires, number: u16, bytes: []const u8) Error!void {
        // The kernel only reads them.
        var one = [_]Message{.{ .address = ddc.address, .flags = 0, .len = @intCast(bytes.len), .bytes = @constCast(bytes.ptr) }};
        return carry(number, &one);
    }
    pub fn read(_: *Wires, number: u16, into: []u8) Error!void {
        var one = [_]Message{.{ .address = ddc.address, .flags = reads, .len = @intCast(into.len), .bytes = into.ptr }};
        return carry(number, &one);
    }
    /// What the monitor at its end says of itself.
    pub fn who(_: *Wires, number: u16, into: *[128]u8) Error!void {
        var from = [1]u8{0};
        var both = [_]Message{ .{ .address = ddc.about, .flags = 0, .len = 1, .bytes = &from }, .{ .address = ddc.about, .flags = reads, .len = 128, .bytes = into } };
        return carry(number, &both);
    }

    pub fn clock(_: *Wires) u64 {
        return sys.monoNs();
    }

    fn carry(number: u16, messages: []Message) Error!void {
        var buf: [32]u8 = undefined;
        const path = std.fmt.bufPrintSentinel(&buf, "/dev/i2c-{d}", .{number}, 0) catch unreachable;
        // One that isn't there: the module for them isn't loaded, which is ours to set up as the right is.
        const fd = sys.open(path.ptr, .{ .ACCMODE = .RDWR }, 0) catch |err| return if (err == error.NotFound or sys.last == .ACCES or sys.last == .PERM) error.NotAllowed else error.Failed;
        defer sys.close(fd);
        const all: All = .{ .messages = messages.ptr, .count = @intCast(messages.len) };
        const n = sys.check(linux.ioctl(fd, transfer, @intFromPtr(&all))) catch return error.Failed;
        if (n != messages.len) return error.Failed;
    }
};
