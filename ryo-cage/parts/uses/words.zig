//! What `ryo-uses` says: which app uses a camera or the microphone now, and which did when.

const line = @import("line");

pub const Device = enum { camera, microphone };

pub const One = struct {
    device: Device,
    /// What the app is called where Linux keeps what an app may do: its name in a sandbox, or its program's.
    app: line.Name = .{},
    /// It took the camera by itself and not through PipeWire, so nothing can keep it from this app alone.
    direct: bool = false,
    now: bool = false,
    /// In seconds since 1970: when it began, and afterwards when it ended.
    last: i64 = 0,
};

pub const Said = union(enum) {
    one: One,
    /// That was all of them.
    done,
};

/// Everything once more. It is said by itself whenever something is different.
pub const Asked = union(enum) { again };

/// More aren't kept: those that used something longest ago go.
pub const most = 64;
