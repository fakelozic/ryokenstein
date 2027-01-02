//! Messages of apps, as a part of its own: `words` is what it says and can be asked, `Client` how a shell asks. The
//! program (main.zig) is a `Part` on the session bus (host.zig).

const std = @import("std");
const line = @import("line");
const words = @import("words.zig");

pub const Part = @import("host.zig").Part;
pub const Said = words.Said;
pub const Asked = words.Asked;
pub const Note = words.Note;
pub const Urgency = words.Urgency;
pub const OnLock = words.OnLock;
pub const Why = words.Why;
pub const name = words.name;
pub const most = words.most;
pub const most_actions = words.most_actions;
pub const most_px = words.most_px;
pub const last_id = words.last_id;
pub const Client = line.Client(Said);
/// What a shell makes of `Note.marks` and `Note.links`.
pub const wordsOf = @import("note.zig").wordsOf;
/// Where apps find it. For tests, and for whoever sends one.
pub const standard = @import("standard.zig");
pub const portal = @import("portal.zig");
/// For the tests of a shell.
pub const pretend = @import("pretend.zig");

test {
    _ = words;
    _ = @import("tests.zig");
}
