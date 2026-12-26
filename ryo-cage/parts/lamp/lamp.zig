//! How bright each display is, as a part of its own: its real light, never darker colours in its place. `words` is what
//! it says and can be asked, `Client` how a shell asks.
//!
//! It is started when somebody asks, and ends by itself when nobody listens any more. A display keeps its brightness
//! itself, also when it was off, so nothing is written down here.

const line = @import("line");
const words = @import("words.zig");

pub const Part = @import("host.zig").Part;
pub const Wires = @import("wires.zig").Wires;
pub const How = words.How;
pub const One = words.One;
pub const Said = words.Said;
pub const Asked = words.Asked;
pub const most = words.most;
pub const Client = line.Client(Said);
/// Its name, for whoever asks.
pub const name = "lamp";

test {
    _ = @import("ddc.zig");
    _ = @import("tests.zig");
}
