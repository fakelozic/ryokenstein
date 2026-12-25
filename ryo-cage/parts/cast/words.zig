//! What `ryo-cast` says. Whoever starts it needs only this of it.

pub const Say = union(enum) {
    /// Apps can find it in PipeWire. `node` may be used again for something else one day, `serial` never. In pixels.
    ready: struct { node: u32, serial: u64, width: u32, height: u32 },
    /// The last word.
    over: struct { why: Why },
};
pub const Why = enum {
    /// The window was closed.
    gone,
    /// There is no PipeWire, or it ended.
    pipewire,
    /// The window program doesn't let us in, or it ended.
    desktop,
};
