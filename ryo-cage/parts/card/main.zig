//! ryo-card NUMBER: udev asks it about a sound card at USB that was just plugged in. What it prints, udev keeps and tells
//! PipeWire. It prints nothing for a card that is as it should be.

const std = @import("std");
const card = @import("card");

pub const std_options: std.Options = .{ .enable_segfault_handler = false, .allow_stack_tracing = false };

pub fn main(init: std.process.Init.Minimal) u8 {
    var args = init.args.iterate();
    _ = args.skip();
    const number = std.fmt.parseInt(u8, args.next() orelse "", 10) catch {
        std.debug.print("ryo-card: which card? It wants a number, as in /dev/snd/controlC0\n", .{});
        return 2;
    };
    const fd = card.open(number) orelse {
        std.debug.print("ryo-card: there is no card {d}\n", .{number});
        return 1;
    };
    // The set is the usual one. Its name is how our rule for WirePlumber knows the card (50-ryo.conf).
    if (card.full(fd)) _ = std.os.linux.write(1, card.says, card.says.len);
    return 0;
}
