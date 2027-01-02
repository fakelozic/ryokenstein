//! RyOS's own signs. One rule: the thing itself is ink, and the one part that does something, or that it
//! is about, is blue. Orange is never in a sign: it is kept for what wants to be seen. What is off loses
//! its blue and is struck through, so nobody needs to see colours to know it.
//!
//! They are drawn for the size they are shown at: 20, and 16 for the small ones. Straight lines lie on
//! whole numbers. Each is painted once per size and colour, and kept.

const std = @import("std");
const zui = @import("zui");
const draw = zui.draw;
const Color = draw.Color;
const Image = draw.canvas.Image;

/// One step in making a sign. Later ones lie over earlier ones.
const Step = struct {
    /// `cut` takes away what is there, so that what is behind the sign shows.
    how: enum { ink, line, blue, blue_line, tint, faint, cut, cut_line },
    d: []const u8,
    w: f32 = 1.75,
};

fn rect(comptime x: f32, comptime y: f32, comptime w: f32, comptime h: f32, comptime r: f32) []const u8 {
    @setEvalBranchQuota(1_000_000);
    return std.fmt.comptimePrint("M{d} {d}H{d}A{d} {d} 0 0 1 {d} {d}V{d}A{d} {d} 0 0 1 {d} {d}H{d}A{d} {d} 0 0 1 {d} {d}V{d}A{d} {d} 0 0 1 {d} {d}Z", .{ x + r, y, x + w - r, r, r, x + w, y + r, y + h - r, r, r, x + w - r, y + h, x + r, r, r, x, y + h - r, y + r, r, r, x + r, y });
}
fn circle(comptime x: f32, comptime y: f32, comptime r: f32) []const u8 {
    @setEvalBranchQuota(1_000_000);
    return std.fmt.comptimePrint("M{d} {d}A{d} {d} 0 1 1 {d} {d}A{d} {d} 0 1 1 {d} {d}Z", .{ x - r, y, r, r, x + r, y, r, r, x - r, y });
}

// The speaker as Lull has it: one wave for quiet, two, three for loud. It is as high as the signs beside it, and stays
// where it is while its waves come and go. They lie around one point, three pixels from each other.
const cone: Step = .{ .how = .ink, .d = "M2 7h2.6L9 3v14l-4.4-4H2a1 1 0 0 1-1-1V8a1 1 0 0 1 1-1Z" };
const near: Step = .{ .how = .blue_line, .d = "M11 7.5a3.6 3.6 0 0 1 0 5" };
const middle: Step = .{ .how = .blue_line, .d = "M13.42 5.7a6.6 6.6 0 0 1 0 8.6" };
const far: Step = .{ .how = .blue_line, .d = "M15.74 3.8a9.6 9.6 0 0 1 0 12.4" };
const cross: Step = .{ .how = .line, .d = "m12.5 7.5 5 5M17.5 7.5l-5 5" };
const mic_body = rect(7, 2, 6, 10, 3);
const mic_foot = "M4 10a6 6 0 0 0 12 0M10 16v2";
const bell = "M4.5 8.5a5.5 5.5 0 0 1 11 0c0 2 .7 3.2 1.8 4.3 .7 .7 .3 2.2 -.8 2.2h-13c-1.1 0 -1.5 -1.5 -.8 -2.2C3.8 11.7 4.5 10.5 4.5 8.5Z";
// Eight teeth, their corners rounded. The app's icon is the same gear.
const gear = "M4.27 7.94L4.12 8.16L3.88 8.27L1.87 8.62L1.61 8.73L1.47 8.90L1.40 9.18L1.40 10.82L1.47 11.10L1.61 11.27L1.87 11.38L3.88 11.73L4.12 11.84L4.27 12.06L4.49 12.59L4.54 12.85L4.45 13.10L3.28 14.77L3.17 15.03L3.19 15.26L3.34 15.50L4.50 16.66L4.74 16.81L4.97 16.83L5.23 16.72L6.90 15.55L7.15 15.46L7.41 15.51L7.94 15.73L8.16 15.88L8.27 16.12L8.62 18.13L8.73 18.39L8.90 18.53L9.18 18.60L10.82 18.60L11.10 18.53L11.27 18.39L11.38 18.13L11.73 16.12L11.84 15.88L12.06 15.73L12.59 15.51L12.85 15.46L13.10 15.55L14.77 16.72L15.03 16.83L15.26 16.81L15.50 16.66L16.66 15.50L16.81 15.26L16.83 15.03L16.72 14.77L15.55 13.10L15.46 12.85L15.51 12.59L15.73 12.06L15.88 11.84L16.12 11.73L18.13 11.38L18.39 11.27L18.53 11.10L18.60 10.82L18.60 9.18L18.53 8.90L18.39 8.73L18.13 8.62L16.12 8.27L15.88 8.16L15.73 7.94L15.51 7.41L15.46 7.15L15.55 6.90L16.72 5.23L16.83 4.97L16.81 4.74L16.66 4.50L15.50 3.34L15.26 3.19L15.03 3.17L14.77 3.28L13.10 4.45L12.85 4.54L12.59 4.49L12.06 4.27L11.84 4.12L11.73 3.88L11.38 1.87L11.27 1.61L11.10 1.47L10.82 1.40L9.18 1.40L8.90 1.47L8.73 1.61L8.62 1.87L8.27 3.88L8.16 4.12L7.94 4.27L7.41 4.49L7.15 4.54L6.90 4.45L5.23 3.28L4.97 3.17L4.74 3.19L4.50 3.34L3.34 4.50L3.19 4.74L3.17 4.97L3.28 5.23L4.45 6.90L4.54 7.15L4.49 7.41Z";
const gauge: Step = .{ .how = .line, .d = "M4.34 15.66A8 8 0 1 1 15.66 15.66", .w = 2 };
const hub: Step = .{ .how = .blue, .d = circle(10, 12, 1.75) };
const strike = [_]Step{ .{ .how = .cut_line, .d = "m5 1 15 15", .w = 2.5 }, .{ .how = .line, .d = "m3 3 14 14" } };

const open_eye = "M2 10c2-3.6 4.7-5.5 8-5.5c3.3 0 6 1.9 8 5.5c-2 3.6-4.7 5.5-8 5.5C6.7 15.5 4 13.6 2 10Z";

/// The pin in the place of the fourth workspace: the one of the dock, lower, and solid.
const pressed = "M9.69 8.45H13.31L12.82 10.58L14.25 12.25H8.75L10.18 10.58Z";
const small = 16;
const usual = 20;

const steps = .{
    // The small ones: plain.
    .up = .{ small, .{Step{ .how = .line, .d = "m4 10 4-4 4 4" }} },
    .down = .{ small, .{Step{ .how = .line, .d = "m4 6 4 4 4-4" }} },
    .before = .{ small, .{Step{ .how = .line, .d = "m10 4-4 4 4 4" }} },
    .after = .{ small, .{Step{ .how = .line, .d = "m6 4 4 4-4 4" }} },
    .close = .{ small, .{Step{ .how = .line, .d = "m4 4 8 8M12 4l-8 8" }} },
    .check = .{ small, .{Step{ .how = .line, .d = "m3.8 8.4 2.9 2.9 5.6-6.4", .w = 2 }} },
    .hour = .{ small, .{ Step{ .how = .line, .d = circle(8, 8, 5.75), .w = 1.4 }, Step{ .how = .line, .d = "M8 5v3.2l2 1.3", .w = 1.4 } } },
    // The panel's.
    .camera = .{ usual, .{ Step{ .how = .line, .d = rect(2.6, 5, 10.4, 10, 2.2) }, Step{ .how = .blue_line, .d = "M13.2 9.2l4-2.3v6.2l-4-2.3" } } },
    .mic = .{ usual, .{ Step{ .how = .ink, .d = mic_body }, Step{ .how = .blue_line, .d = mic_foot } } },
    .mic_off = .{ usual, .{ Step{ .how = .ink, .d = mic_body }, Step{ .how = .line, .d = mic_foot }, strike[0], strike[1] } },
    .sound = .{ usual, .{ cone, near, middle, far } },
    .sound_off = .{ usual, .{ cone, cross } },
    // Its pieces, for one that changes (kit.speaker).
    .speaker = .{ usual, .{cone} },
    .wave_near = .{ usual, .{near} },
    .wave_middle = .{ usual, .{middle} },
    .wave_far = .{ usual, .{far} },
    .silent = .{ usual, .{cross} },
    .net = .{ usual, .{
        Step{ .how = .blue_line, .d = "M10 7v3M5 13v-3h10v3" },
        Step{ .how = .ink, .d = rect(7, 2, 6, 5, 1.5) },
        Step{ .how = .ink, .d = rect(2, 13, 6, 5, 1.5) },
        Step{ .how = .ink, .d = rect(12, 13, 6, 5, 1.5) },
    } },
    .net_off = .{ usual, .{
        Step{ .how = .line, .d = "M10 7v3M5 13v-3h10v3" },
        Step{ .how = .ink, .d = rect(7, 2, 6, 5, 1.5) },
        Step{ .how = .ink, .d = rect(2, 13, 6, 5, 1.5) },
        Step{ .how = .ink, .d = rect(12, 13, 6, 5, 1.5) },
        strike[0],
        strike[1],
    } },
    .wifi = .{ usual, .{
        Step{ .how = .blue_line, .d = "M2 8a11.3 11.3 0 0 1 16 0" },
        Step{ .how = .blue_line, .d = "M5 11.5a7 7 0 0 1 10 0" },
        Step{ .how = .ink, .d = circle(10, 15.5, 2) },
    } },
    .lens = .{ usual, .{
        Step{ .how = .tint, .d = circle(8.5, 8.5, 5.5) },
        Step{ .how = .line, .d = circle(8.5, 8.5, 5.5) },
        Step{ .how = .line, .d = "m13.5 13.5 3.5 3.5", .w = 2.5 },
    } },
    .power = .{ usual, .{ Step{ .how = .blue_line, .d = "M10 2v7", .w = 2.25 }, Step{ .how = .line, .d = "M6 5a7 7 0 1 0 8 0" } } },
    .gear = .{ usual, .{
        Step{ .how = .ink, .d = gear },
        Step{ .how = .cut, .d = circle(10, 10, 4) },
        Step{ .how = .blue, .d = circle(10, 10, 2.25) },
    } },
    .sliders = .{ usual, .{
        Step{ .how = .line, .d = "M2 6h6.5M17.5 6h.5M2 14h.5M11.5 14H18" },
        Step{ .how = .blue, .d = circle(13, 6, 3) },
        Step{ .how = .blue, .d = circle(7, 14, 3) },
    } },
    .bell = .{ usual, .{ Step{ .how = .ink, .d = bell }, Step{ .how = .blue_line, .d = "M8.5 18h3" } } },
    .bell_off = .{ usual, .{ Step{ .how = .ink, .d = bell }, Step{ .how = .line, .d = "M8.5 18h3" }, strike[0], strike[1] } },
    .memory = .{ usual, .{
        Step{ .how = .blue_line, .d = "M5 16v1M10 16v1M15 16v1" },
        Step{ .how = .ink, .d = rect(2, 4, 16, 10, 2) },
        Step{ .how = .cut, .d = "M5 7h2v4H5Z" },
        Step{ .how = .cut, .d = "M9 7h2v4H9Z" },
        Step{ .how = .cut, .d = "M13 7h2v4h-2Z" },
    } },
    .pin = .{ usual, .{
        Step{ .how = .ink, .d = "M6.5 2.5h7l-1 5.5 2.8 2.8a.7.7 0 0 1-.5 1.2H5.200a.7.7 0 0 1-.5-1.2L7.5 8Z" },
        Step{ .how = .line, .d = "M10 12v5.5" },
    } },
    .folder = .{ usual, .{
        Step{ .how = .blue, .d = "M2 8V5a2 2 0 0 1 2-2h3.200a2 2 0 0 1 1.400.6L10 5h6a2 2 0 0 1 2 2v1Z" },
        Step{ .how = .ink, .d = "M2 9h16v6a2 2 0 0 1-2 2H4a2 2 0 0 1-2-2Z" },
    } },
    // Settings'.
    .minimize = .{ small, .{Step{ .how = .line, .d = "M4 8h8" }} },
    .maximize = .{ small, .{Step{ .how = .line, .d = rect(4, 4, 8, 8, 1) }} },
    .restore = .{ small, .{ Step{ .how = .line, .d = rect(3, 6, 7, 7, 1) }, Step{ .how = .line, .d = "M6 3h5a2 2 0 0 1 2 2v5" } } },
    .plus = .{ small, .{Step{ .how = .line, .d = "M8 3v10M3 8h10" }} },
    .expand = .{ small, .{Step{ .how = .line, .d = "M3 6V3h3M10 3h3v3M13 10v3h-3M6 13H3v-3" }} },
    .look = .{ usual, .{
        Step{ .how = .tint, .d = circle(10, 10, 7) },
        Step{ .how = .blue_line, .d = circle(10, 10, 7) },
        Step{ .how = .ink, .d = "M10 2a8 8 0 0 1 0 16Z" },
    } },
    .panel = .{
        usual,
        .{
            // One screen in two parts: the same corners above and below, and flat ends one pixel apart.
            Step{ .how = .ink, .d = "M2 12V5a3 3 0 0 1 3-3h10a3 3 0 0 1 3 3v7h-2V5a1 1 0 0 0-1-1H5a1 1 0 0 0-1 1v7Z" },
            Step{ .how = .blue, .d = "M2 13h16v2a3 3 0 0 1-3 3H5a3 3 0 0 1-3-3Z" },
        },
    },
    .windows = .{ usual, .{
        Step{ .how = .blue, .d = "M4 2h8a2 2 0 0 1 2 2v3H8a2 2 0 0 0-2 2v4H4a2 2 0 0 1-2-2V4a2 2 0 0 1 2-2Z" },
        Step{ .how = .ink, .d = rect(7, 8, 11, 10, 2) },
    } },
    .apps = .{ usual, .{
        Step{ .how = .ink, .d = rect(2, 2, 7, 7, 2) },
        Step{ .how = .ink, .d = rect(2, 11, 7, 7, 2) },
        Step{ .how = .ink, .d = rect(11, 11, 7, 7, 2) },
        Step{ .how = .blue_line, .d = circle(14.5, 5.5, 2.6) },
    } },
    // What is plugged in: a stick with its end, and a phone.
    .stick = .{ usual, .{ Step{ .how = .ink, .d = rect(5.5, 8, 9, 10, 2) }, Step{ .how = .blue_line, .d = "M7.5 7V3h5v4" } } },
    .phone = .{ usual, .{ Step{ .how = .line, .d = rect(5.5, 2.5, 9, 15, 2.2) }, Step{ .how = .blue_line, .d = "M9 14.5h2" } } },
    .bluetooth = .{ usual, .{ Step{ .how = .line, .d = "m5.5 6.5 9 7L10 18V2l4.5 4.5-9 7" }, Step{ .how = .blue_line, .d = "M3 10h0M17 10h0", .w = 2.5 } } },
    .screen = .{ usual, .{ Step{ .how = .ink, .d = rect(2, 3, 16, 11, 2.5) }, Step{ .how = .blue_line, .d = "M6 17h8" } } },
    // How fast the computer runs: the needle says it. And a cup for one that stays awake.
    .pace = .{ usual, .{ gauge, Step{ .how = .blue_line, .d = "M10 12V7", .w = 2 }, hub } },
    .pace_low = .{ usual, .{ gauge, Step{ .how = .blue_line, .d = "M10 12 6.5 8.5", .w = 2 }, hub } },
    .pace_high = .{ usual, .{ gauge, Step{ .how = .blue_line, .d = "m10 12 3.5-3.5", .w = 2 }, hub } },
    .cup = .{ usual, .{
        Step{ .how = .ink, .d = "M3 8h11v5a4 4 0 0 1-4 4H7a4 4 0 0 1-4-4Z" },
        Step{ .how = .line, .d = "M14 9.5h1a2.25 2.25 0 0 1 0 4.5h-1.2" },
        Step{ .how = .blue_line, .d = "M6.5 3v2M10.5 3v2" },
    } },
    .battery = .{
        usual,
        .{
            Step{ .how = .line, .d = rect(2, 5, 14, 10, 2.5), .w = 2 },
            Step{ .how = .ink, .d = rect(18, 8, 2, 4, 0.8) },
            // What is left in it, as far from the case above as below.
            Step{ .how = .blue, .d = rect(4, 7, 7, 6, 0.8) },
        },
    },
    .clipboard = .{ usual, .{
        Step{ .how = .ink, .d = rect(4, 3, 12, 15, 2.5) },
        Step{ .how = .cut, .d = "M6 0h8v6H6Z" },
        Step{ .how = .cut_line, .d = "M7 10h6M7 14h3" },
        Step{ .how = .blue, .d = rect(7, 2, 6, 3, 1) },
    } },
    .keyboard = .{ usual, .{ Step{ .how = .ink, .d = rect(2, 5, 16, 11, 2.5) }, Step{ .how = .cut_line, .d = "M6 8.5h0M10 8.5h0M14 8.5h0M7 12.5h6" } } },
    .mouse = .{ usual, .{
        Step{ .how = .ink, .d = rect(4, 2, 12, 16, 6) },
        Step{ .how = .cut_line, .d = "M10 6v2.5", .w = 4 },
        Step{ .how = .blue_line, .d = "M10 6v2.5" },
    } },
    // The field, and its two buttons. The gaps are two pixels, so that they lie on whole ones.
    .touchpad = .{ usual, .{
        Step{ .how = .ink, .d = "M4.5 3h11A2.5 2.5 0 0 1 18 5.5V11H2V5.5A2.5 2.5 0 0 1 4.5 3Z" },
        Step{ .how = .blue, .d = "M2 13h7v4H4.5A2.5 2.5 0 0 1 2 14.5Z" },
        Step{ .how = .ink, .d = "M11 13h7v1.5a2.5 2.5 0 0 1-2.5 2.5H11Z" },
    } },
    .time = .{ usual, .{
        Step{ .how = .ink, .d = circle(10, 10, 8) },
        Step{ .how = .cut_line, .d = "M10 5.5V10l3 2", .w = 4 },
        Step{ .how = .blue_line, .d = "M10 5.5V10l3 2" },
    } },
    // A stopwatch: one that counts down, and not the time of day.
    .timer = .{ usual, .{
        Step{ .how = .ink, .d = circle(10, 11.5, 6.5) },
        Step{ .how = .ink, .d = rect(8, 1.5, 4, 2, 1) },
        Step{ .how = .cut_line, .d = "M10 8v3.5", .w = 4 },
        Step{ .how = .blue_line, .d = "M10 8v3.5" },
    } },
    .info = .{ usual, .{ Step{ .how = .ink, .d = circle(10, 10, 8) }, Step{ .how = .cut_line, .d = "M10 9.5V14" }, Step{ .how = .cut_line, .d = circle(10, 6, 0.4) } } },
    .words = .{ usual, .{ Step{ .how = .line, .d = "M3 5h14M3 10h14" }, Step{ .how = .blue_line, .d = "M3 15h8" } } },
    .picture = .{ usual, .{
        Step{ .how = .tint, .d = "M4.5 3h11A2.5 2.5 0 0 1 18 5.5v5.3l-2.3-2.3a2 2 0 0 0-2.8 0L10 11.4l-.9-.9a2 2 0 0 0-2.8 0L2 14.8V5.5A2.5 2.5 0 0 1 4.5 3Z" },
        Step{ .how = .ink, .d = "m2 16 5-4.8a1 1 0 0 1 1.4 0l1.6 1.6 3.6-3.6a1 1 0 0 1 1.4 0l3 3v2.3a2.5 2.5 0 0 1-2.5 2.5h-11A2.5 2.5 0 0 1 2 16Z" },
        Step{ .how = .blue, .d = circle(6.5, 6.5, 1.5) },
    } },
    .sun = .{ usual, .{
        Step{ .how = .ink, .d = circle(10, 10, 4) },
        Step{ .how = .blue_line, .d = "M10 2v1M10 17v1M2 10h1M17 10h1M4.5 4.5l.7 .7M14.8 14.8l.7 .7M15.5 4.5l-.7 .7M5.2 14.8l-.7 .7" },
    } },
    .again = .{ usual, .{ Step{ .how = .blue_line, .d = "M3 3v5h5", .w = 2 }, Step{ .how = .line, .d = "M3.5 8A7 7 0 1 1 3 11" } } },
    .leave = .{ usual, .{ Step{ .how = .line, .d = "M8 3H5a2 2 0 0 0-2 2v10a2 2 0 0 0 2 2h3" }, Step{ .how = .blue_line, .d = "M8 10h9M13.5 6.5 17 10l-3.5 3.5", .w = 2 } } },
    .padlock = .{ usual, .{ Step{ .how = .line, .d = "M6.5 9V6.5a3.5 3.5 0 0 1 7 0V9", .w = 2 }, Step{ .how = .blue, .d = rect(4, 9, 12, 8.5, 1.8) } } },
    .key = .{ usual, .{ Step{ .how = .line, .d = circle(6.5, 13.5, 3.5) }, Step{ .how = .blue_line, .d = "m9 11 8-8M13.5 6.5l3 3", .w = 2 } } },
    .person = .{ usual, .{ Step{ .how = .ink, .d = "M3 17.5a7 6.5 0 0 1 14 0Z" }, Step{ .how = .blue, .d = circle(10, 6, 3.7) } } },
    .people = .{ usual, .{
        Step{ .how = .blue, .d = "M12.5 11.2A5.5 5.5 0 0 1 18.5 16.5a.5 .5 0 0 1 -.5 .5h-3.3a8 8 0 0 0-2.2-5.8Z" },
        Step{ .how = .blue, .d = circle(13.5, 6.5, 2.7) },
        Step{ .how = .ink, .d = "M1.5 17a5.7 5.7 0 0 1 11.4 0Z" },
        Step{ .how = .ink, .d = circle(7.2, 7, 3.3) },
    } },
    .lockscreen = .{ usual, .{ Step{ .how = .line, .d = rect(2.8, 3.8, 14.4, 12.4, 1.8) }, Step{ .how = .blue_line, .d = "M8 9.8V8.5a2 2 0 0 1 4 0v1.3" }, Step{ .how = .blue, .d = rect(6.4, 9.4, 7.2, 4.4, 1) } } },
    // A bin: its lid is the part that moves.
    .play = .{ usual, .{Step{ .how = .ink, .d = "M6 4.5v11a1 1 0 0 0 1.5 .9l9-5.5a1 1 0 0 0 0-1.7l-9-5.6A1 1 0 0 0 6 4.5Z" }} },
    .pause = .{ usual, .{ Step{ .how = .ink, .d = rect(5, 4, 3.5, 12, 1) }, Step{ .how = .ink, .d = rect(11.5, 4, 3.5, 12, 1) } } },
    .next = .{ usual, .{ Step{ .how = .ink, .d = "M4 5v10a.8 .8 0 0 0 1.2 .7l7.5-5a.8 .8 0 0 0 0-1.4l-7.5-5A.8 .8 0 0 0 4 5Z" }, Step{ .how = .ink, .d = rect(14, 4, 2.5, 12, 1) } } },
    .note = .{ usual, .{ Step{ .how = .line, .d = "M7.5 14.5V5l8-1.5v9.5" }, Step{ .how = .ink, .d = circle(5.5, 14.5, 2.4) }, Step{ .how = .ink, .d = circle(13.5, 13, 2.4) } } },
    .trash = .{ usual, .{
        Step{ .how = .ink, .d = "M4 7.5h12l-.9 8.7A2 2 0 0 1 13.1 18H6.9a2 2 0 0 1-2-1.8Z" },
        Step{ .how = .cut_line, .d = "m8 10.5.25 4.5M12 10.5l-.25 4.5", .w = 1.5 },
        Step{ .how = .blue_line, .d = "M7.5 4V3.4a1.4 1.4 0 0 1 1.4-1.4h2.2a1.4 1.4 0 0 1 1.4 1.4V4", .w = 1.5 },
        Step{ .how = .blue, .d = rect(2.5, 3.75, 15, 2.25, 1.1) },
    } },
    .eye = .{ usual, .{ Step{ .how = .line, .d = open_eye }, Step{ .how = .blue, .d = circle(10, 10, 2.6) } } },
    .eye_off = .{ usual, .{ Step{ .how = .line, .d = open_eye }, Step{ .how = .ink, .d = circle(10, 10, 2.6) }, strike[0], strike[1] } },
    // Those beside the words of a menu: thin lines, and one colour, so that the words stay what is read.
    .do_open = .{ small, .{ Step{ .how = .line, .d = "M7 3H4.5A1.5 1.5 0 0 0 3 4.5v7A1.5 1.5 0 0 0 4.5 13h7a1.5 1.5 0 0 0 1.5 -1.5V9", .w = 1.4 }, Step{ .how = .blue_line, .d = "M9.5 3H13v3.5M13 3 7.5 8.5", .w = 1.4 } } },
    .do_window = .{ small, .{ Step{ .how = .line, .d = rect(2, 3, 12, 10, 1.5), .w = 1.4 }, Step{ .how = .blue_line, .d = "M8 5.7v4.6M5.7 8h4.6", .w = 1.4 } } },
    .do_windows = .{ small, .{ Step{ .how = .line, .d = rect(2, 2.7, 5, 4.4, 1), .w = 1.4 }, Step{ .how = .line, .d = rect(9, 2.7, 5, 4.4, 1), .w = 1.4 }, Step{ .how = .line, .d = rect(2, 9, 5, 4.4, 1), .w = 1.4 }, Step{ .how = .blue_line, .d = rect(9, 9, 5, 4.4, 1), .w = 1.4 } } },
    .do_private = .{ small, .{ Step{ .how = .line, .d = "M2 7.5h12M4.5 7.5l.9 -4h5.2l.9 4M7.2 11.2a.9 .9 0 0 1 1.6 0", .w = 1.4 }, Step{ .how = .blue_line, .d = circle(5.2, 11.2, 2), .w = 1.4 }, Step{ .how = .blue_line, .d = circle(10.8, 11.2, 2), .w = 1.4 } } },
    .do_settings = .{ small, .{ Step{ .how = .line, .d = "M2.5 5.2h5.7M12.3 5.2h1.2M2.5 10.8h1.2M7.8 10.8h5.7", .w = 1.4 }, Step{ .how = .blue_line, .d = circle(10.2, 5.2, 1.9), .w = 1.4 }, Step{ .how = .blue_line, .d = circle(5.8, 10.8, 1.9), .w = 1.4 } } },
    .do_person = .{ small, .{ Step{ .how = .blue_line, .d = circle(8, 5.4, 2.6), .w = 1.4 }, Step{ .how = .line, .d = "M3 13.5a5 5 0 0 1 10 0", .w = 1.4 } } },
    .do_start = .{ small, .{Step{ .how = .line, .d = "M5 3.6v8.8a.5 .5 0 0 0 .8 .4l6.8 -4.4a.5 .5 0 0 0 0 -.8L5.8 3.2a.5 .5 0 0 0 -.8 .4Z", .w = 1.4 }} },
    .do_pin = .{ small, .{ Step{ .how = .line, .d = "M5.5 2.5h5l-.7 4 2 2.2a.5 .5 0 0 1 -.4 .8H4.6a.5 .5 0 0 1 -.4 -.8l2 -2.2Z", .w = 1.4 }, Step{ .how = .blue_line, .d = "M8 11v2.5", .w = 1.4 } } },
    .do_unpin = .{ small, .{ Step{ .how = .line, .d = "M5.5 2.5h5l-.7 4 2 2.2a.5 .5 0 0 1 -.4 .8H4.6a.5 .5 0 0 1 -.4 -.8l2 -2.2ZM8 9.5v4", .w = 1.4 }, Step{ .how = .cut_line, .d = "m3.5 2 11 11", .w = 1.6 }, Step{ .how = .line, .d = "m2.5 2.5 11 11", .w = 1.4 } } },
    .do_star = .{ small, .{Step{ .how = .blue_line, .d = "M8.00 2.40L9.59 6.32L13.80 6.61L10.57 9.33L11.59 13.44L8.00 11.20L4.41 13.44L5.43 9.33L2.20 6.61L6.41 6.32Z", .w = 1.4 }} },
    .do_unstar = .{ small, .{ Step{ .how = .line, .d = "M8.00 2.40L9.59 6.32L13.80 6.61L10.57 9.33L11.59 13.44L8.00 11.20L4.41 13.44L5.43 9.33L2.20 6.61L6.41 6.32Z", .w = 1.4 }, Step{ .how = .cut_line, .d = "m3.5 2 11 11", .w = 1.6 }, Step{ .how = .line, .d = "m2.5 2.5 11 11", .w = 1.4 } } },
    // From one workspace to another.
    .do_move = .{ small, .{ Step{ .how = .line, .d = rect(2.2, 2.7, 4.6, 4.6, 1), .w = 1.4 }, Step{ .how = .line, .d = rect(2.2, 9.2, 4.6, 4.1, 1), .w = 1.4 }, Step{ .how = .line, .d = rect(9.2, 2.7, 4.6, 4.6, 1), .w = 1.4 }, Step{ .how = .blue_line, .d = "M9 9l4.5 4.5M13.5 10.2v3.3h-3.3", .w = 1.4 } } },
    // The same workspaces, one of them a pin: an app that is on all of them. Together they are a square, so that they
    // sit in the middle of a circle. The other pins are for the dock, and for a window that stays in front. Solid, for it is also a small sign over an app: lines would run into each other there.
    .all_spaces = .{ small, .{
        Step{ .how = .ink, .d = rect(1.4, 1.4, 5.6, 5.6, 1.5) },
        Step{ .how = .ink, .d = rect(9, 1.4, 5.6, 5.6, 1.5) },
        Step{ .how = .ink, .d = rect(1.4, 9, 5.6, 5.6, 1.5) },
        Step{ .how = .blue, .d = pressed },
        Step{ .how = .blue_line, .d = pressed, .w = 1.1 },
        Step{ .how = .blue_line, .d = "M11.5 12.3v1.95", .w = 1.3 },
    } },
    .do_close = .{ small, .{Step{ .how = .line, .d = "M4 4l8 8M12 4l-8 8", .w = 1.4 }} },
    .do_file = .{ small, .{ Step{ .how = .line, .d = "M4.5 2h4.7L12.5 5.3v7.2a1.5 1.5 0 0 1 -1.5 1.5H5A1.5 1.5 0 0 1 3.5 12.5V3.5A1.5 1.5 0 0 1 5 2z", .w = 1.4 }, Step{ .how = .blue_line, .d = "M9 2.2v3.3h3.3", .w = 1.4 } } },
    .do_root = .{ small, .{ Step{ .how = .line, .d = rect(3, 7, 10, 6.5, 1.5), .w = 1.4 }, Step{ .how = .blue_line, .d = "M5.2 7V5a2.8 2.8 0 0 1 5.6 0v2", .w = 1.4 } } },
    .do_folder = .{ small, .{Step{ .how = .line, .d = "M2.2 12V4.4a1.2 1.2 0 0 1 1.2 -1.2h2.8l1.6 1.8h4.8a1.2 1.2 0 0 1 1.2 1.2V12a1.2 1.2 0 0 1 -1.2 1.2H3.4a1.2 1.2 0 0 1 -1.2 -1.2Z", .w = 1.4 }} },
    .do_rename = .{ small, .{ Step{ .how = .line, .d = "M3 13l.7 -2.8L10.5 3.4a1.3 1.3 0 0 1 1.9 0l.3 .3a1.3 1.3 0 0 1 0 1.9L5.8 12.3Z", .w = 1.4 }, Step{ .how = .blue_line, .d = "M9.3 4.6l2.2 2.2", .w = 1.4 } } },
    .do_apart = .{ small, .{ Step{ .how = .line, .d = "M9.8 6.2l3.4 -3.4M10 2.8h3.2V6", .w = 1.4 }, Step{ .how = .blue_line, .d = "M6.2 9.8l-3.4 3.4M2.8 10v3.2H6", .w = 1.4 } } },
    .do_out = .{ small, .{ Step{ .how = .blue_line, .d = "M8 9.5V2.7M5.2 5.4 8 2.6l2.8 2.8", .w = 1.4 }, Step{ .how = .line, .d = "M3 9.5v2.3A1.2 1.2 0 0 0 4.2 13h7.6a1.2 1.2 0 0 0 1.2 -1.2V9.5", .w = 1.4 } } },
    .do_monitor = .{ small, .{Step{ .how = .blue_line, .d = "M1.8 8.5h2.6l1.9 -4.8 3 8.6 1.9 -3.8h3", .w = 1.4 }} },
    .do_dock = .{ small, .{ Step{ .how = .line, .d = rect(2, 3, 12, 10, 1.5), .w = 1.4 }, Step{ .how = .blue_line, .d = "M5.3 10.4h5.4", .w = 1.4 } } },
    .do_no_dock = .{ small, .{ Step{ .how = .line, .d = rect(2, 3, 12, 10, 1.5), .w = 1.4 }, Step{ .how = .line, .d = "M5.3 10.4h5.4", .w = 1.4 }, Step{ .how = .cut_line, .d = "m3.5 2 11 11", .w = 1.6 }, Step{ .how = .line, .d = "m2.5 2.5 11 11", .w = 1.4 } } },
    .do_paste = .{ small, .{ Step{ .how = .line, .d = "M6 3.5H4.7A1.2 1.2 0 0 0 3.5 4.7v7.6a1.2 1.2 0 0 0 1.2 1.2h6.6a1.2 1.2 0 0 0 1.2 -1.2V4.7a1.2 1.2 0 0 0 -1.2 -1.2H10", .w = 1.4 }, Step{ .how = .blue_line, .d = rect(6, 2.2, 4, 2.6, 0.8), .w = 1.4 } } },
    .do_undo = .{ small, .{ Step{ .how = .blue_line, .d = "M5.5 3.2 2.7 6l2.8 2.8", .w = 1.4 }, Step{ .how = .line, .d = "M3 6h6.5a3.5 3.5 0 0 1 0 7H6.5", .w = 1.4 } } },
    .do_copy = .{ small, .{ Step{ .how = .line, .d = rect(5.7, 5.7, 8, 8, 1.3), .w = 1.4 }, Step{ .how = .blue_line, .d = "M10.3 5.5V3.6A1.3 1.3 0 0 0 9 2.3H3.6A1.3 1.3 0 0 0 2.3 3.6V9a1.3 1.3 0 0 0 1.3 1.3H5.5", .w = 1.4 } } },
    .do_picture = .{ small, .{ Step{ .how = .line, .d = rect(2, 3, 12, 10, 1.5), .w = 1.4 }, Step{ .how = .blue_line, .d = circle(5.4, 6.2, 0.9), .w = 1.4 }, Step{ .how = .line, .d = "M2.5 11.5l3.3 -3.1 2.3 2 2.4 -2.5 3.1 3.1", .w = 1.4 } } },
    .do_screen = .{ small, .{ Step{ .how = .line, .d = rect(2, 2.7, 12, 8.3, 1.5), .w = 1.4 }, Step{ .how = .blue_line, .d = "M5.5 13.6h5", .w = 1.4 } } },
    .do_remove = .{ small, .{Step{ .how = .line, .d = "M2.8 4.5h10.4M6 4.3V2.9h4v1.4M4.2 4.7l.6 8.5h6.4l.6 -8.5M6.8 7.2v3.5M9.2 7.2v3.5", .w = 1.4 }} },
    .moon = .{ usual, .{
        Step{ .how = .ink, .d = "M17.5 12.4A8 8 0 1 1 7.6 2.5a6.5 6.5 0 0 0 9.9 9.9Z" },
        Step{ .how = .blue, .d = circle(14.5, 5.5, 1.5) },
    } },
};

pub const Name = std.meta.FieldEnum(@TypeOf(steps));

/// How wide it is meant to be shown.
pub fn sizeOf(name: Name) f32 {
    return switch (name) {
        inline else => |n| @field(steps, @tagName(n))[0],
    };
}

const Shape = struct {
    how: @FieldType(Step, "how"),
    w: f32,
    points: []const [2]f32,
    ends: []const u32,

    fn isLine(s: *const Shape) bool {
        return switch (s.how) {
            .ink, .blue, .tint, .cut => false,
            .line, .blue_line, .faint, .cut_line => true,
        };
    }
};

fn shapesNamed(name: Name) []const Shape {
    return switch (name) {
        inline else => |n| shapesOf(n),
    };
}

fn shapesOf(comptime name: Name) []const Shape {
    const all = comptime made: {
        @setEvalBranchQuota(1_000_000);
        const list = @field(steps, @tagName(name))[1];
        var out: [list.len]Shape = undefined;
        for (list, &out) |s, *o| {
            const t = trace(s.d);
            const points = t.points[0..t.count].*;
            const ends = t.ends[0..t.strokes].*;
            o.* = .{ .how = s.how, .w = s.w, .points = &points, .ends = &ends };
        }
        const done = out;
        break :made done;
    };
    return &all;
}

const most_px = 96;

/// Paints one, `px` pixels wide, premultiplied, into `out`.
pub fn paint(name: Name, px: u32, ink: Color, blue: Color, out: []u32) void {
    const side: f32 = @floatFromInt(px);
    const k = side / sizeOf(name);
    var sum: [most_px * most_px][4]f32 = undefined;
    @memset(sum[0 .. px * px], @splat(0));
    var cover: [most_px * most_px]f32 = undefined;
    const shapes = shapesNamed(name);
    const fit: Fit = .of(name, k);
    for (shapes) |*s| {
        covered(s, px, k, &fit, cover[0 .. px * px]);
        if (s.how == .cut or s.how == .cut_line) {
            for (sum[0 .. px * px], cover[0 .. px * px]) |*p, c| for (p) |*v| {
                v.* *= 1 - c;
            };
            continue;
        }
        const color = switch (s.how) {
            .ink, .line => ink,
            .blue, .blue_line => blue,
            .tint => blue.fade(0.3),
            .faint => blue.fade(0.45),
            else => unreachable,
        };
        for (sum[0 .. px * px], cover[0 .. px * px]) |*p, c| {
            const a = c * color.a;
            for (p, [4]f32{ color.r, color.g, color.b, 1 }) |*v, w| v.* = v.* * (1 - a) + w * a;
        }
    }
    for (out[0 .. px * px], sum[0 .. px * px]) |*o, p| {
        var v: [4]u32 = undefined;
        for (&v, p) |*b, f| b.* = @round(std.math.clamp(f, 0, 1) * 255);
        o.* = v[3] << 24 | @min(v[0], v[3]) << 16 | @min(v[1], v[3]) << 8 | @min(v[2], v[3]);
    }
}

/// How much of each pixel one step covers. zui's canvas draws it, whose crossing lines cover what they cover together.
/// Where its points lie, `fit` says.
fn covered(s: *const Shape, px: u32, k: f32, fit: *const Fit, cover: []f32) void {
    var buffer: [most_px * most_px]u32 = undefined;
    @memset(buffer[0..cover.len], 0);
    var c: draw.Canvas = .init(buffer[0..cover.len], px, px, .argb8888, .one);
    c.tone = .plain;
    c.scratch = scratch;
    var points: [Outline.most][2]f32 = undefined;
    for (points[0..s.points.len], s.points) |*to, p| to.* = .{ fit.x.move(p[0]), fit.y.move(p[1]) };
    const side: f32 = @floatFromInt(px);
    const line = s.isLine();
    c.symbol(.{ .x = 0, .y = 0, .w = side, .h = side }, .{ side, side }, points[0..s.points.len], s.ends, .{
        .fill = if (line) .transparent else .white,
        .stroke = if (line) .white else .transparent,
        .stroke_width = if (line) s.w * k else 0,
    });
    for (cover, buffer[0..cover.len]) |*v, p| v.* = @as(f32, @floatFromInt(p >> 24)) / 255;
}

/// Where the pieces of a sign go at a size that isn't a whole number of times its own: their upright and level edges
/// onto whole pixels, so a sign is as clear at 90 or 125 % as at 100 %.
///
/// All of a sign is placed at once, not each piece alone. Alone the case of the battery went half a pixel down and what
/// is in it didn't, and the gap below it was eleven times the one above. So the lengths between the edges are made
/// whole, and two that are as long as each other in the drawing stay so on the screen.
const Fit = struct {
    x: Axis,
    y: Axis,

    fn of(name: Name, k: f32) Fit {
        var fit: Fit = .{ .x = .{ .k = k }, .y = .{ .k = k } };
        // The speaker and its waves are signs of their own, and lie over each other.
        const all: []const Name = switch (name) {
            .speaker, .silent, .wave_near, .wave_middle, .wave_far => &.{.sound},
            else => &.{name},
        };
        for (all) |n| for (shapesNamed(n)) |*s| {
            const half = if (s.isLine()) s.w / 2 else 0;
            var start: usize = 0;
            for (s.ends) |end| {
                const points = s.points[start..end];
                start = end;
                for (0..points.len) |i| inline for (.{ &fit.x, &fit.y }, 0..) |axis, a| if (edgeAt(points, i, a)) |at| {
                    axis.add(at - half);
                    if (half > 0) axis.add(at + half);
                };
            }
        };
        fit.x.settle();
        fit.y.settle();
        return fit;
    }

    /// The edge that runs along this point, if one does: a straight side, or the top of a curve, which is as flat as one.
    /// `a`: 0 for an upright one.
    fn edgeAt(points: []const [2]f32, i: usize, a: usize) ?f32 {
        const ring = std.meta.eql(points[0], points[points.len - 1]);
        var long: f32 = 0;
        // How far the curve goes each way after it, and the furthest points of it itself.
        var sides: [2]f32 = .{ 0, 0 };
        var ends: [2]f32 = @splat(points[i][a]);
        for ([_]bool{ true, false }, &sides) |on, *side| {
            var at = i;
            for (0..points.len) |_| {
                const last = at == if (on) points.len - 1 else 0;
                if (last and !ring) break;
                const next = if (last) (if (on) 1 else points.len - 2) else if (on) at + 1 else at - 1;
                const off = points[next][a] - points[i][a];
                if (@abs(off) > 0.08) {
                    side.* = off;
                    break;
                }
                ends = .{ @min(ends[0], points[next][a]), @max(ends[1], points[next][a]) };
                long += @abs(points[next][1 - a] - points[at][1 - a]);
                at = next;
                if (long > 40) break;
            }
        }
        if (long < 1.2) return null;
        return if (sides[0] + sides[1] > 0) ends[0] else if (sides[0] + sides[1] < 0) ends[1] else points[i][a];
    }

    const Axis = struct {
        k: f32,
        from: [most]f32 = undefined,
        to: [most]f32 = undefined,
        n: usize = 0,

        const most = 24;

        fn add(g: *Axis, at: f32) void {
            var i: usize = 0;
            while (i < g.n and g.from[i] < at) i += 1;
            for ([_]usize{ i, i -% 1 }) |near_| if (near_ < g.n and @abs(g.from[near_] - at) < 0.2) return;
            if (g.n == most) return;
            std.mem.copyBackwards(f32, g.from[i + 1 .. g.n + 1], g.from[i..g.n]);
            g.from[i] = at;
            g.n += 1;
        }

        fn settle(g: *Axis) void {
            if (g.n == 0) return;
            var whole: [most]f32 = undefined;
            const lengths = whole[0 .. g.n - 1];
            var sum: f32 = 0;
            for (lengths, 0..) |*w, i| {
                const long = (g.from[i + 1] - g.from[i]) * g.k;
                // What is there stays there.
                w.* = if (long >= 0.5) @max(1, @round(long)) else 0;
                sum += w.*;
            }
            // All of it keeps its size. The longest give or take, where one pixel is seen least, and all that are as
            // long as that together.
            const all = (g.from[g.n - 1] - g.from[0]) * g.k;
            var limit = std.math.inf(f32);
            while (@abs(sum - all) > 0.75) {
                var longest: f32 = 0;
                for (0..lengths.len) |i| {
                    const own = g.from[i + 1] - g.from[i];
                    if (own < limit) longest = @max(longest, own);
                }
                if (longest * g.k < 2.5) break;
                limit = longest - 0.01;
                var many: f32 = 0;
                for (0..lengths.len) |i| many += @floatFromInt(@intFromBool(g.from[i + 1] - g.from[i] > limit and g.from[i + 1] - g.from[i] <= longest));
                const by: f32 = if (sum < all) 1 else -1;
                if (@abs(sum + by * many - all) >= @abs(sum - all)) continue;
                for (lengths, 0..) |*w, i| if (g.from[i + 1] - g.from[i] > limit and g.from[i + 1] - g.from[i] <= longest) {
                    w.* += by;
                };
                sum += by * many;
            }
            var at = @floor((g.from[0] + g.from[g.n - 1]) / 2 * g.k - sum / 2 + 0.5);
            for (g.to[0..g.n], 0..) |*to, i| {
                to.* = at;
                if (i < lengths.len) at += lengths[i];
            }
        }

        /// What lies between two edges goes as far as they do.
        fn move(g: *const Axis, v: f32) f32 {
            if (g.n == 0) return v * g.k;
            if (v <= g.from[0]) return g.to[0] + (v - g.from[0]) * g.k;
            for (1..g.n) |i| if (v <= g.from[i]) return g.to[i - 1] + (v - g.from[i - 1]) / (g.from[i] - g.from[i - 1]) * (g.to[i] - g.to[i - 1]);
            return g.to[g.n - 1] + (v - g.from[g.n - 1]) * g.k;
        }
    };
};

/// Where it is worked out. Two threads can't share it: the programs paint in one, but the tests play scenes in several.
pub threadlocal var scratch: *draw.canvas.Scratch = &draw.canvas.shared_scratch;

/// The ones that are painted.
pub const Kept = struct {
    gpa: std.mem.Allocator,
    have: std.AutoHashMapUnmanaged(Key, Image) = .empty,

    const Key = struct { name: Name, px: u32, ink: u32, blue: u32 };

    pub fn deinit(k: *Kept) void {
        var it = k.have.valueIterator();
        while (it.next()) |i| k.gpa.free(i.pixels);
        k.have.deinit(k.gpa);
    }

    /// There are few of them, and what was given out is good for as long as this is.
    pub fn get(k: *Kept, name: Name, px_in: u32, ink: Color, blue: Color) error{OutOfMemory}!Image {
        const px = std.math.clamp(px_in, 1, most_px);
        const key: Key = .{ .name = name, .px = px, .ink = ink.pixel(), .blue = blue.pixel() };
        const got = try k.have.getOrPut(k.gpa, key);
        if (got.found_existing) return got.value_ptr.*;
        errdefer k.have.removeByPtr(got.key_ptr);
        const pixels = try k.gpa.alloc(u32, px * px);
        paint(name, px, ink, blue, pixels);
        got.value_ptr.* = .{ .pixels = pixels, .width = px, .height = px, .id = std.hash.Wyhash.hash(7, std.mem.asBytes(&key)) | 1 };
        return got.value_ptr.*;
    }
};

const Outline = struct {
    points: [most][2]f32 = undefined,
    count: u32 = 0,
    ends: [8]u32 = undefined,
    strokes: u32 = 0,

    const most = 160;

    fn add(o: *Outline, p: [2]f32) void {
        o.points[o.count] = p;
        o.count += 1;
    }
    fn lift(o: *Outline) void {
        if (o.count == (if (o.strokes == 0) 0 else o.ends[o.strokes - 1])) return;
        o.ends[o.strokes] = o.count;
        o.strokes += 1;
    }
};

const Reader = struct {
    s: []const u8,
    i: usize = 0,

    /// The next number, or null where a letter comes next.
    fn number(r: *Reader) ?f32 {
        while (r.i < r.s.len and (r.s[r.i] == ' ' or r.s[r.i] == ',')) r.i += 1;
        const from = r.i;
        var dot = false;
        while (r.i < r.s.len) : (r.i += 1) switch (r.s[r.i]) {
            '0'...'9' => {},
            '-' => if (r.i != from) break,
            '.' => if (dot) break else {
                dot = true;
            },
            else => break,
        };
        return if (r.i == from) null else std.fmt.parseFloat(f32, r.s[from..r.i]) catch unreachable;
    }
};

/// The points of SVG path data; the commands M L H V A C Z, in both cases.
fn trace(d: []const u8) Outline {
    var o: Outline = .{};
    var r: Reader = .{ .s = d };
    var at: [2]f32 = .{ 0, 0 };
    var start = at;
    while (r.i < d.len) {
        var c = d[r.i];
        r.i += 1;
        if (c == 'z' or c == 'Z') {
            at = start;
            o.add(at);
            o.lift();
            continue;
        }
        while (r.number()) |first| {
            const by: [2]f32 = if (std.ascii.isLower(c)) at else .{ 0, 0 };
            switch (std.ascii.toLower(c)) {
                'm' => {
                    o.lift();
                    at = .{ by[0] + first, by[1] + r.number().? };
                    start = at;
                    o.add(at);
                    c -= 1; // more numbers are lines
                },
                'l' => {
                    at = .{ by[0] + first, by[1] + r.number().? };
                    o.add(at);
                },
                'h' => {
                    at[0] = by[0] + first;
                    o.add(at);
                },
                'v' => {
                    at[1] = by[1] + first;
                    o.add(at);
                },
                'a' => {
                    const radii: [2]f32 = .{ first, r.number().? };
                    _ = r.number(); // none here is turned
                    const large = r.number().? != 0;
                    const sweep = r.number().? != 0;
                    const to: [2]f32 = .{ by[0] + r.number().?, by[1] + r.number().? };
                    arc(&o, at, to, radii, large, sweep);
                    at = to;
                },
                'c' => {
                    const q: [6]f32 = .{ first, r.number().?, r.number().?, r.number().?, r.number().?, r.number().? };
                    const a = at;
                    at = .{ by[0] + q[4], by[1] + q[5] };
                    for (1..9) |i| {
                        const u = @as(f32, @floatFromInt(i)) / 8;
                        const v = 1 - u;
                        var p: [2]f32 = undefined;
                        for (&p, a, by, at, 0..) |*n, from, base, to, k| n.* = v * v * v * from + 3 * v * v * u * (base + q[k]) + 3 * v * u * u * (base + q[2 + k]) + u * u * u * to;
                        o.add(p);
                    }
                },
                else => unreachable,
            }
        }
    }
    o.lift();
    return o;
}

/// An SVG arc from `a` to `b` (its appendix on implementing them, without the turn).
fn arc(o: *Outline, a: [2]f32, b: [2]f32, radii: [2]f32, large: bool, sweep: bool) void {
    const hx = (a[0] - b[0]) / 2 / radii[0];
    const hy = (a[1] - b[1]) / 2 / radii[1];
    // Radii too small to reach grow until they do.
    const grow = @sqrt(@max(1, hx * hx + hy * hy));
    const rx = radii[0] * grow;
    const ry = radii[1] * grow;
    const x = hx / grow;
    const y = hy / grow;
    const k = @sqrt(@max(0, 1 / (x * x + y * y) - 1)) * @as(f32, if (large == sweep) -1 else 1);
    const from = std.math.atan2(y + k * x, x - k * y);
    const to = std.math.atan2(-y + k * x, -x - k * y);
    var turn = to - from;
    if (sweep and turn < 0) turn += std.math.tau;
    if (!sweep and turn > 0) turn -= std.math.tau;
    const cx = k * y * rx + (a[0] + b[0]) / 2;
    const cy = -k * x * ry + (a[1] + b[1]) / 2;
    const n: u32 = @trunc(@max(4, @ceil(@abs(turn) / std.math.tau * (12 + 2 * rx))));
    for (1..n) |i| {
        const t = from + turn * @as(f32, @floatFromInt(i)) / @as(f32, @floatFromInt(n));
        o.add(.{ cx + rx * @cos(t), cy + ry * @sin(t) });
    }
    o.add(b);
}

test "every sign fits its field, and a cut is a hole" {
    const t = std.testing;
    var out: [20 * 20]u32 = undefined;
    const ink: Color = .hex(0xffffff);
    const blue: Color = .hex(0x0000ff);
    for (std.enums.values(Name)) |n| {
        const px: u32 = @round(sizeOf(n));
        paint(n, px, ink, blue, out[0 .. px * px]);
        var seen: usize = 0;
        for (out[0 .. px * px]) |p| seen += @intFromBool(p != 0);
        try t.expect(seen > 10);
    }
    paint(.memory, 20, ink, blue, &out);
    // The chip is white, its windows clear, its feet blue.
    try t.expectEqual(@as(u32, 0xffffffff), out[5 * 20 + 8]);
    try t.expectEqual(@as(u32, 0), out[8 * 20 + 5]);
    try t.expect(out[16 * 20 + 5] & 0xffff00 == 0 and out[16 * 20 + 5] != 0);
    // What is off has no blue.
    for ([_]Name{ .mic_off, .sound_off, .net_off }) |n| {
        paint(n, 20, ink, blue, &out);
        for (out) |p| try t.expect(p >> 16 & 255 == p & 255);
    }
}

test "a sign is painted once" {
    const t = std.testing;
    var k: Kept = .{ .gpa = t.allocator };
    defer k.deinit();
    const a = try k.get(.lens, 25, .hex(0xffffff), .hex(0xff));
    const b = try k.get(.lens, 25, .hex(0xffffff), .hex(0xff));
    const c = try k.get(.lens, 25, .hex(0), .hex(0xff));
    try t.expectEqual(a.pixels.ptr, b.pixels.ptr);
    try t.expect(a.id == b.id and a.id != c.id and a.pixels.ptr != c.pixels.ptr);
}

test "level lines lie on whole pixels at every size, as thick as they are" {
    const t = std.testing;
    var out: [40 * 40]u32 = undefined;
    for (20..41) |px| {
        paint(.words, @intCast(px), .hex(0xffffff), .hex(0xffffff), out[0 .. px * px]);
        // Down through its three lines, near their beginning.
        var sum: f32 = 0;
        var soft: usize = 0;
        for (0..px) |y| {
            const a: f32 = @floatFromInt(out[y * px + px / 4] >> 24);
            sum += a / 255;
            soft += @intFromBool(a > 8 and a < 247);
        }
        try t.expectApproxEqAbs(3 * 1.75 * @as(f32, @floatFromInt(px)) / 20, sum, 0.08);
        // At most the two edges of a line are soft, and never more than the same on all three.
        try t.expect(soft <= 6);
    }
}

test "what is even in the drawing is even on the screen, at every size" {
    const t = std.testing;
    var out: [60 * 60]u32 = undefined;
    for (16..61) |px| {
        errdefer std.debug.print("{d} pixels\n", .{px});
        var b: [60]u32 = undefined;
        // The battery: from above to below through its middle there is the case, a gap, what is left in it, the same gap
        // and the case.
        paint(.battery, @intCast(px), .hex(0xffffff), .hex(0xffffff), out[0 .. px * px]);
        for (b[0..px], 0..) |*to, i| to.* = out[i * px + px * 3 / 8] >> 24;
        const line = std.mem.trim(u32, b[0..px], &.{0});
        for (0..line.len / 2) |i| try t.expectApproxEqAbs(@as(f32, @floatFromInt(line[i])), @as(f32, @floatFromInt(line[line.len - 1 - i])), 3);
        // The panel: its two parts end at the same place on both sides, and it is the same from the left and the right.
        paint(.panel, @intCast(px), .hex(0xffffff), .hex(0xffffff), out[0 .. px * px]);
        var ends: ?[2]usize = null;
        for ([_]usize{ px * 7 / 16, px * 3 / 4 }) |y| {
            const row = out[y * px ..][0..px];
            const first = std.mem.findNone(u32, row, &.{0}).?;
            const last = std.mem.findLastNone(u32, row, &.{0}).?;
            if (ends) |e| try t.expectEqual(e, .{ first, last });
            ends = .{ first, last };
            for (0..last - first + 1) |i| try t.expectApproxEqAbs(@as(f32, @floatFromInt(row[first + i] >> 24)), @as(f32, @floatFromInt(row[last - i] >> 24)), 3);
        }
    }
}

test "crossing lines cover what they cover together" {
    const t = std.testing;
    // Each is one and a half pixels thick between two pixels: three quarters of each of the four in the middle, together
    // fifteen sixteenths. The nearer one alone would leave them at three quarters.
    const s: Shape = .{ .how = .line, .w = 1.5, .points = &.{ .{ 4, 8 }, .{ 12, 8 }, .{ 8, 4 }, .{ 8, 12 } }, .ends = &.{ 2, 4 } };
    var cover: [16 * 16]f32 = undefined;
    const plain: Fit = .{ .x = .{ .k = 1 }, .y = .{ .k = 1 } };
    covered(&s, 16, 1, &plain, &cover);
    for ([_]usize{ 7 * 16 + 7, 7 * 16 + 8, 8 * 16 + 7, 8 * 16 + 8 }) |i| try t.expectApproxEqAbs(15.0 / 16.0, cover[i], 0.02);
    try t.expectApproxEqAbs(0.75, cover[7 * 16 + 5], 0.02);
}
