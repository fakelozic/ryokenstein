//! Apps that go on in the background, as a part of its own: `words` is what it says and can be asked, `Client` how a
//! shell asks. The program (main.zig) is a `Part` on the session bus (host.zig).

const line = @import("line");
const words = @import("words.zig");

pub const Part = @import("host.zig").Part;
pub const Item = words.Item;
pub const Row = words.Row;
pub const Status = words.Status;
pub const Said = words.Said;
pub const Asked = words.Asked;
pub const Click = words.Click;
pub const most = words.most;
pub const most_rows = words.most_rows;
pub const most_px = words.most_px;
pub const Client = line.Client(Said);
/// For tests.
pub const pretend = @import("pretend.zig");

test {
    _ = words;
    _ = @import("facts.zig");
    _ = @import("menu.zig");
    _ = @import("tests.zig");
}
