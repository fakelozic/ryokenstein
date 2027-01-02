//! What was copied, as a part of its own: `words` is what it says and can be asked, `Client` how a shell asks. The program
//! (main.zig) is a `Part` on the lines of the window program and the session bus (host.zig).

const line = @import("line");
const words = @import("words.zig");

pub const Part = @import("host.zig").Part;
pub const List = @import("list.zig").List;
pub const Said = words.Said;
pub const Asked = words.Asked;
pub const Thing = words.Thing;
pub const Choices = words.Choices;
pub const What = words.What;
pub const most_things = words.most_things;
pub const most_shown = words.most_shown;
pub const most_sought = words.most_sought;
pub const most_px = words.most_px;
pub const preview_wide = words.preview_wide;
pub const preview_high = words.preview_high;
pub const Client = line.Client(Said);
/// Where it says for Settings how many there are.
pub const countPath = @import("file.zig").countPath;
/// For the tests of a shell.
pub const pretend = @import("pretend.zig");

test {
    _ = words;
    _ = @import("file.zig");
    _ = @import("work.zig");
    _ = @import("picture.zig");
    _ = @import("selection.zig");
    _ = @import("search.zig");
    _ = @import("tests.zig");
}
