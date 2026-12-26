//! What `ryo-lamp` says and can be asked: how bright the light behind each display is.

const line = @import("line");

pub const How = enum {
    /// It was asked and hasn't answered yet.
    looking,
    /// Its light can be changed.
    can,
    /// It has no way to change it from here.
    none,
    /// There is a way, but it doesn't answer. Many monitors only do once DDC/CI is turned on in their own menu.
    silent,
    /// This person's programs may not use that way.
    forbidden,
};

pub const One = struct {
    /// As the kernel and the window program call it: "HDMI-A-2".
    screen: line.Name = .{},
    how: How = .looking,
    /// In hundredths of what it can. It counts only when it can be changed.
    to: u8 = 0,
};

pub const Said = union(enum) {
    one: One,
    /// That was all of them. In it are the wishes of this guest up to this number.
    done: struct { heard: u32 = 0 },
};

/// `n`: the guest's own count of its wishes.
pub const Asked = union(enum) {
    set: struct { screen: line.Name, to: u8, n: u32 = 0 },
    /// Somebody looks at it now. It may have been changed at the monitor's own buttons, which nobody is told.
    look,
};

/// More displays aren't looked at.
pub const most = 16;
