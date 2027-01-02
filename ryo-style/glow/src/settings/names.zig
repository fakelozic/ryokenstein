//! What the pages of Settings are called, and their signs. The start menu finds them by these too.

const Sign = @import("../signs.zig").Name;

pub const Page = enum { look, lock, effects, type, panel, dock, tray, wins, apps, startup, sites, net, wired, bt, sound, mixer, ways, screen, power, bell, clip, keys, shorts, shortcuts, mouse, touchpad, users, time, info, back, privacy };

pub fn title(p: Page) []const u8 {
    return switch (p) {
        .look => "Appearance",
        .lock => "Lock screen",
        .effects => "Motion",
        .type => "Text",
        .panel => "Panel",
        .dock => "Dock",
        .tray => "Background apps",
        .wins => "Windows",
        .apps => "Apps",
        .startup => "Open at login",
        .sites => "Websites as apps",
        .net => "Network",
        .wired => "Connection details",
        .bt => "Bluetooth",
        .sound => "Sound",
        .mixer => "Volume by app",
        .ways => "Device profiles",
        .screen => "Displays",
        .power => "Power",
        .bell => "Notifications",
        .clip => "Clipboard",
        .keys => "Keyboard",
        .shorts => "Text replacement",
        .shortcuts => "Keyboard shortcuts",
        .mouse => "Mouse & Touchpad",
        .touchpad => "Touchpad",
        .users => "Users",
        .time => "Time",
        .info => "About",
        .back => "Snapshots",
        .privacy => "Privacy",
    };
}
pub fn sign(p: Page) Sign {
    return switch (p) {
        .look => .look,
        .lock => .lockscreen,
        .effects => .sliders,
        .type => .words,
        .panel, .dock => .panel,
        .tray, .apps, .startup, .sites => .apps,
        .wins => .windows,
        .net, .wired => .net,
        .bt => .bluetooth,
        .sound, .mixer, .ways => .sound,
        .screen => .screen,
        .power => .battery,
        .bell => .bell,
        .clip => .clipboard,
        .keys, .shorts, .shortcuts => .keyboard,
        .mouse => .mouse,
        .touchpad => .touchpad,
        .users => .person,
        .time, .back => .time,
        .info => .info,
        .privacy => .eye,
    };
}
/// The page it hangs under.
pub fn parent(p: Page) ?Page {
    return switch (p) {
        .effects, .type => .look,
        .dock, .tray => .panel,
        .startup, .sites => .apps,
        .wired => .net,
        .mixer, .ways => .sound,
        .shorts, .shortcuts => .keys,
        .touchpad => .mouse,
        .back => .info,
        else => null,
    };
}
