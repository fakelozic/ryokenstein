//! Where things are on the lock screen, for each of its layouts. Settings draws them small.

const Layout = @FieldType(@import("../prefs.zig").Prefs.Lock, "layout");

/// Where things are, from the screen's size: the design is in hundredths of it.
pub const Places = struct {
    big: f32,
    /// The upper edge of the time's line, and the middle of the date's.
    time: f32,
    date: f32,
    /// The middle of the person's line, and the upper edge of the field.
    man: f32,
    ask: f32,
    /// The left edge of all, or the middle.
    x: f32,
    middle: bool,
    date_size: f32 = 25,

    pub fn of(layout: Layout, w: f32, h: f32) Places {
        const vw = w / 100;
        const vh = h / 100;
        switch (layout) {
            .beside => {
                const big = @min(11.6 * vw, 22 * vh);
                // On a low screen it begins higher, so that the field and its line are there whole.
                const top = @max(16, @min(27 * vh, h - 0.8 * big - 236));
                const end = top + 0.8 * big;
                return .{ .big = big, .time = top, .date = end + 40, .man = end + 108, .ask = end + 150, .x = 9 * vw, .middle = false };
            },
            .large => {
                const big = @min(17 * vw, 32 * vh);
                return .{ .big = big, .time = 17 * vh, .date = 17 * vh + 0.8 * big + 42, .man = h - 212, .ask = h - 184, .x = w / 2, .middle = true };
            },
            .small => {
                const big = @min(6 * vw, 11 * vh);
                return .{ .big = big, .time = 8 * vh, .date = 8 * vh + 0.8 * big + 30, .man = h - 212, .ask = h - 184, .x = w / 2, .middle = true, .date_size = 18 };
            },
        }
    }
};
