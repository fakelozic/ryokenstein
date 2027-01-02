//! Which app uses a camera or the microphone, now and last, as a part of its own. `words` is what it says, `Client` how a
//! shell asks.
//!
//! Apps use them before anybody asks who did, so it always runs. It only watches: whether an app may is decided where
//! Linux keeps that (the permission store of the portals), and seen to by our script in WirePlumber.

const line = @import("line");
const words = @import("words.zig");

pub const Part = @import("host.zig").Part;
pub const Places = @import("host.zig").Places;
pub const Server = @import("host.zig").Server;
pub const Device = words.Device;
pub const One = words.One;
pub const Said = words.Said;
pub const Asked = words.Asked;
pub const most = words.most;
pub const Client = line.Client(Said);
/// Its name, for whoever asks.
pub const name = "uses";

test {
    _ = @import("list.zig");
    _ = @import("holders.zig");
    _ = @import("tests.zig");
}
