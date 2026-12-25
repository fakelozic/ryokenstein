//! Which song is playing, as a part of its own. Players say so on the session bus, each in the same way (MPRIS); this
//! chooses the one that is meant and passes on what is asked of it.
//!
//! It is started when somebody asks, and ends by itself when nobody listens any more.

const std = @import("std");
const line = @import("line");
const words = @import("words.zig");

pub const Part = @import("host.zig").Part;
pub const Song = words.Song;
pub const Said = words.Said;
pub const Asked = words.Asked;
pub const Client = line.Client(Said);
/// Its name, for whoever asks.
pub const name = "music";

test {
    _ = @import("tests.zig");
}
