//! Every shortcut of the desktop: those a person can change (`own`), those of the workspaces, and those that always stay as
//! they are (`fixed`). Settings shows the first two. `ryo-settings --shortcuts` says all of them, one in each line, for
//! programs that want to show a person's own keys (the app Tips).
//!
//! What they do is decided in the window program (ryo-cage/src/shortcuts.zig). Another one there is told here.

const std = @import("std");
const line = @import("line");
const Prefs = @import("../prefs.zig").Prefs;
const Writer = std.Io.Writer;

pub const own = [_]struct { field: []const u8, title: []const u8, words: []const u8 = "", of: enum { desktop, window } = .desktop }{
    .{ .field = "search", .title = "Open search" },
    .{ .field = "clipboard", .title = "Clipboard history" },
    .{ .field = "capture", .title = "Take a screenshot", .words = "capture grab screengrab" },
    .{ .field = "colour", .title = "Copy a colour from the screen", .words = "color picker pipette eyedropper hex" },
    .{ .field = "desktop", .title = "Show desktop" },
    .{ .field = "lock", .title = "Lock the screen" },
    .{ .field = "settings", .title = "Open Settings" },
    .{ .field = "files", .title = "Open Files", .words = "folders file manager explorer" },
    .{ .field = "browser", .title = "Open the browser", .words = "web internet" },
    .{ .field = "terminal", .title = "Open the terminal", .words = "console command" },
    .{ .field = "overview", .title = "Show all windows", .words = "overview expose mission control switch", .of = .window },
    .{ .field = "close", .title = "Close window", .words = "quit exit app", .of = .window },
    .{ .field = "fullscreen", .title = "Full screen", .words = "fullscreen window", .of = .window },
    .{ .field = "maximize", .title = "Maximize window", .words = "large fill", .of = .window },
    .{ .field = "minimize", .title = "Minimize window", .words = "hide", .of = .window },
};

pub const Fixed = struct { id: []const u8, title: []const u8, keys: []const u8 };

/// Those of the workspaces, as many as there are. `a` is only asked for words.
pub fn spaces(a: std.mem.Allocator, c: *const Prefs) ![4]Fixed {
    const many = c.desks();
    const numbers = if (many > 9) "1–9, 0" else try a.print("1–{d}", .{if (many > 1) many else c.spaces.count});
    return .{
        .{ .id = "space", .title = "Go to a workspace", .keys = try a.print("Super + {s}", .{numbers}) },
        .{ .id = "space-beside", .title = "Next or previous workspace", .keys = "Super + Ctrl + ← or →" },
        .{ .id = "space-send", .title = "Send window to a workspace", .keys = try a.print("Super + Shift + {s}", .{numbers}) },
        .{ .id = "space-take", .title = "Switch workspace and take the window along", .keys = "Super + Ctrl + Shift + ← or →" },
    };
}

/// These nobody can change. They are beside the ones above, where both do the same.
const fixed_desktop = [_]Fixed{
    .{ .id = "menu", .title = "Open the app menu", .keys = "Super" },
    .{ .id = "news", .title = "Notifications", .keys = "Super + N" },
    .{ .id = "print", .title = "Take a screenshot", .keys = "Print" },
    .{ .id = "print-screen", .title = "Screenshot of the whole screen at once", .keys = "Shift + Print" },
    .{ .id = "print-window", .title = "Screenshot of the window in use at once", .keys = "Alt + Print" },
};
const fixed_window = [_]Fixed{
    .{ .id = "next", .title = "Next window", .keys = "Alt + Tab" },
    .{ .id = "next-same", .title = "Next window of the same app", .keys = "Alt + `" },
    .{ .id = "half", .title = "Window on one half of the screen", .keys = "Super + ← or →" },
    .{ .id = "half-high", .title = "Window on the upper or lower half", .keys = "Super + ↑ or ↓" },
    .{ .id = "before", .title = "Window as it was before", .keys = "Super + Backspace" },
    .{ .id = "beside", .title = "Go to the window beside this one", .keys = "Super + Alt + ← or →" },
    .{ .id = "close-too", .title = "Close window", .keys = "Alt + F4" },
    .{ .id = "end", .title = "End an app that hangs", .keys = "Super + Ctrl + Escape" },
};

/// One in each line, then `done`. Keys that nobody gave are empty, and a PC with one workspace has no keys for more.
pub const Said = union(enum) {
    key: struct { id: []const u8, of: enum { desktop, windows, workspaces }, title: []const u8, keys: []const u8 },
    done,
};

pub fn write(w: *Writer, a: std.mem.Allocator, c: *const Prefs) !void {
    inline for (own) |q| try line.write(w, Said{ .key = .{ .id = q.field, .of = if (q.of == .window) .windows else .desktop, .title = q.title, .keys = @field(c.keys, q.field) } });
    for (fixed_desktop) |q| try line.write(w, Said{ .key = .{ .id = q.id, .of = .desktop, .title = q.title, .keys = q.keys } });
    for (fixed_window) |q| try line.write(w, Said{ .key = .{ .id = q.id, .of = .windows, .title = q.title, .keys = q.keys } });
    if (c.desks() > 1) for (try spaces(a, c)) |q| try line.write(w, Said{ .key = .{ .id = q.id, .of = .workspaces, .title = q.title, .keys = q.keys } });
    try line.write(w, @as(Said, .done));
}

test "all shortcuts are said, with a person's own keys, and none for workspaces that aren't there" {
    const t = std.testing;
    var arena: std.heap.ArenaAllocator = .init(t.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var out: Writer.Allocating = .init(a);
    var c: Prefs = .{};
    c.keys.search = "Ctrl + Alt + F";
    c.keys.desktop = "";
    try write(&out.writer, a, &c);
    const all = out.written();
    for ([_][]const u8{
        "key id=search of=desktop title=\"Open search\" keys=\"Ctrl + Alt + F\"\n",
        "key id=desktop of=desktop title=\"Show desktop\" keys=\"\"\n",
        "key id=half of=windows title=\"Window on one half of the screen\" keys=\"Super + ← or →\"\n",
        "key id=space of=workspaces title=\"Go to a workspace\" keys=\"Super + 1–6\"\n",
    }) |w| try t.expect(std.mem.find(u8, all, w) != null);
    try t.expect(std.mem.endsWith(u8, all, "\ndone\n"));
    // Nobody is called twice: who reads it finds each by its name.
    var ids: std.array_hash_map.String(void) = .empty;
    var each = std.mem.tokenizeScalar(u8, all, '\n');
    while (each.next()) |l| if (std.mem.cutPrefix(u8, l, "key id=")) |rest| {
        const got = try ids.getOrPut(a, std.mem.cutScalar(u8, rest, ' ').?[0]);
        try t.expect(!got.found_existing);
    };
    c.spaces.on = false;
    out.clearRetainingCapacity();
    try write(&out.writer, a, &c);
    try t.expect(std.mem.find(u8, out.written(), "workspaces") == null);
}
