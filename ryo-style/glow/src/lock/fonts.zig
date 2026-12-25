//! The lock screen's faces: the panel's, in their order, so that what is drawn with those looks the same here, and those
//! for the time.

const zui = @import("zui");
const Text = @import("../prefs.zig").Prefs.Text;
const Families = @import("../fonts.zig").Families;
const text = zui.text;

const weights = [_]u16{ 400, 500, 600, 500, 400, 600, 400, 430, 300, 480, 560 };
/// Those past the panel's own seven.
pub const time: text.FaceId = 7;
pub const seconds: text.FaceId = 8;
pub const words: text.FaceId = 9;
pub const strong: text.FaceId = 10;

fn large(i: usize) bool {
    return i == 3;
}

pub fn desktop(fonts: *text.Fonts, env: zui.os.sys.Environ, chosen: *const Text) text.desktop.Error!text.desktop.Loaded {
    var f: Families = .{};
    f.init(chosen);
    var roles: [weights.len]text.desktop.Role = undefined;
    for (&roles, weights, 0..) |*r, w, i| r.* = .{ .weight = w, .families = &f.sans, .display = large(i) };
    return text.desktop.load(fonts, env, &roles, text.desktop.limit_ns);
}

/// zui's own, the same everywhere: for the tests, and if the desktop has none.
pub fn own() text.Fonts {
    var f: text.Fonts = .{};
    for (weights, 0..) |w, i| _ = f.addVariable(zui.ui.fonts.inter_variable, &.{ .wght(@floatFromInt(w)), .opsz(if (large(i)) 32 else 14) }) catch unreachable;
    return f;
}
