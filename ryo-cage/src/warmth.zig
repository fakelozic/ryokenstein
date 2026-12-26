//! The night light: the picture gets warmer on its way from the graphics card to the display. Nothing is drawn for it,
//! so it costs nothing, and pictures of the screen stay as they are.

const std = @import("std");

/// One step of the table every colour goes through, as the kernel wants it.
pub const Step = extern struct { red: u16 = 0, green: u16 = 0, blue: u16 = 0, reserved: u16 = 0 };

/// The light of an overcast day, as displays are made for, and a light bulb: the warmest there is.
const day = 6500;
const bulb = 2500;

/// How much is left of red, green and blue. 0: all of it. 1: as warm as it gets.
pub fn left(warm: f32) [3]f32 {
    const w = std.math.clamp(warm, 0, 1);
    if (w == 0) return @splat(1);
    const now = light(day - (day - bulb) * w);
    const plain = light(day);
    var out: [3]f32 = undefined;
    for (&out, now, plain) |*o, a, b| o.* = a / b;
    const most = @max(out[0], out[1], out[2]);
    // The table is for colours as they are written, not for light.
    for (&out) |*o| o.* = std.math.pow(f32, @max(0, o.* / most), 1.0 / 2.2);
    return out;
}

/// The light of something that glows at so many kelvin, in the colours of a display. After Kim and others, 2002.
fn light(kelvin: f32) [3]f32 {
    const t = 1000 / kelvin;
    const x = if (kelvin <= 4000)
        ((-0.2661239 * t - 0.2343589) * t + 0.8776956) * t + 0.179910
    else
        ((-3.0258469 * t + 2.1070379) * t + 0.2226347) * t + 0.240390;
    const y = if (kelvin <= 2222)
        ((-1.1063814 * x - 1.34811020) * x + 2.18555832) * x - 0.20219683
    else if (kelvin <= 4000)
        ((-0.9549476 * x - 1.37418593) * x + 2.09137015) * x - 0.16748867
    else
        ((3.0817580 * x - 5.87338670) * x + 3.75112997) * x - 0.37001483;
    const a = x / y;
    const c = (1 - x - y) / y;
    return .{
        3.2404542 * a - 1.5371385 - 0.4985314 * c,
        -0.9692660 * a + 1.8760108 + 0.0415560 * c,
        0.0556434 * a - 0.2040259 + 1.0572252 * c,
    };
}

pub fn table(warm: f32, out: []Step) void {
    const k = left(warm);
    const last: f32 = @floatFromInt(@max(1, out.len - 1));
    for (out, 0..) |*s, i| {
        const v = @as(f32, @floatFromInt(i)) / last * 65535;
        s.* = .{ .red = @intFromFloat(@round(v * k[0])), .green = @intFromFloat(@round(v * k[1])), .blue = @intFromFloat(@round(v * k[2])) };
    }
}

const t_ = std.testing;

test "nothing changes at 0, and it only gets warmer from there" {
    try t_.expectEqual([3]f32{ 1, 1, 1 }, left(0));
    var before: [3]f32 = @splat(1);
    for (1..101) |i| {
        const now = left(@as(f32, @floatFromInt(i)) / 100);
        try t_.expect(now[0] == 1 and now[1] < before[1] and now[2] < before[2] and now[2] < now[1]);
        // No step anybody could see.
        try t_.expect(before[1] - now[1] < 0.02 and before[2] - now[2] < 0.03);
        before = now;
    }
    // 4500 K is #ffdbba and 6500 K #fff9fd in the usual lists: this is one next to the other.
    const half = left(0.5);
    try t_.expectApproxEqAbs(219.0 / 249.0, half[1], 0.015);
    try t_.expectApproxEqAbs(186.0 / 253.0, half[2], 0.015);
}

test "the table begins with black, ends as warm as asked, and never goes back" {
    var steps: [1024]Step = undefined;
    table(0, &steps);
    for (steps, 0..) |s, i| {
        const v: u16 = @intFromFloat(@round(@as(f32, @floatFromInt(i)) / 1023 * 65535));
        try t_.expect(s.red == v and s.green == v and s.blue == v);
    }
    table(1, &steps);
    try t_.expectEqual(Step{}, steps[0]);
    try t_.expect(steps[1023].red == 65535 and steps[1023].blue < 40000);
    for (steps[1..], steps[0..1023]) |a, b| try t_.expect(a.red >= b.red and a.green >= b.green and a.blue >= b.blue);
}
