//! What was copied, as its window shows it: finding something, picking it, taking it out. The list itself is kept by the
//! part `ryo-clipboard` (../../../ryo-cage/parts/clipboard), which the window program brings us a line to. Here is only
//! what it said last, and only while the window is open: it may be anything, also a password.

const std = @import("std");
const zui = @import("zui");
const kit = @import("kit.zig");
const words_mod = @import("notify_words.zig");
const markup = @import("markup");
const part = @import("clipboard");
const named = @import("pictures").named;
const App = @import("app.zig").App;
const Window = @import("desk.zig").Window;
const Image = zui.draw.canvas.Image;
const Allocator = std.mem.Allocator;

pub const Client = part.Client;

pub const Item = struct {
    number: u64,
    /// When it was copied: seconds since 1970.
    at: i64,
    what: part.What,
    /// Its beginning, ours. Empty for a picture.
    words: []const u8,
    color: ?u24,
    /// The dots of a picture.
    px: [2]u32,
    /// It has a preview to ask for.
    shows: bool,

    seen: markup.Words = .{},
    lay: words_mod.Lay = .{},
    preview: struct { state: enum { none, coming, there, broken } = .none, w: u32 = 0, h: u32 = 0, pixels: []const u32 = &.{}, id: u64 = 0 } = .{},
};

pub const Clip = struct {
    gpa: Allocator,
    /// Null in scenes that don't look at it.
    line: ?*Client = null,
    /// What the part knows of the person's wishes.
    told: ?part.Choices = null,

    field: zui.Field = .{},
    /// What was found, the newest first.
    items: std.ArrayList(*Item) = .empty,
    /// What the part is just telling, until it is done.
    coming: std.ArrayList(*Item) = .empty,
    /// The number of the last question, and whether the answer to it is there.
    question: u32 = 0,
    answered: bool = false,
    /// Enter was pressed before that: the first one is taken as soon as it is known.
    enter: bool = false,
    pick: ?usize = null,
    scroll: kit.Scroll = .{},
    /// The preview that comes, line by line: one at a time.
    look: ?struct { number: u64, w: u32, h: u32, pixels: []u32, rows: u32 = 0 } = null,
    /// Pixels that may still be in a picture that is shown.
    dead: std.ArrayList([]const u32) = .empty,
    /// What was done last, for the tests.
    pasted: enum { no, usual, terminal, only_copied } = .no,

    pub fn deinit(c: *Clip) void {
        c.empty();
        c.items.deinit(c.gpa);
        c.coming.deinit(c.gpa);
        c.field.deinit(c.gpa);
        c.bury();
        c.dead.deinit(c.gpa);
    }
    fn free(c: *Clip, i: *Item) void {
        c.dropPreview(i);
        c.gpa.free(i.words);
        c.gpa.destroy(i);
    }
    fn drop(c: *Clip, list: *std.ArrayList(*Item)) void {
        for (list.items) |i| c.free(i);
        list.clearRetainingCapacity();
    }
    fn empty(c: *Clip) void {
        c.drop(&c.items);
        c.drop(&c.coming);
        c.dropLook();
    }
    fn dropPreview(c: *Clip, i: *Item) void {
        if (i.preview.pixels.len > 0) c.dead.append(c.gpa, i.preview.pixels) catch return;
        i.preview = .{};
    }
    fn dropLook(c: *Clip) void {
        if (c.look) |l| c.gpa.free(l.pixels);
        c.look = null;
    }
    /// Between two pictures: nothing shows them any more.
    pub fn bury(c: *Clip) void {
        for (c.dead.items) |p| c.gpa.free(p);
        c.dead.clearRetainingCapacity();
    }
    fn ask(c: *Clip, asked: part.Asked) bool {
        return if (c.line) |l| l.ask(asked) else false;
    }
    /// There is somebody who knows what was copied.
    pub fn works(c: *const Clip) bool {
        return if (c.line) |l| l.wire != null else false;
    }

    // ── what the part says ───────────────────────────────────────────────────────────────────

    pub fn take(c: *Clip, app: *App) void {
        const l = c.line orelse return;
        while (l.next(app.time)) |event| switch (event) {
            .began => {
                c.agree(app);
                if (app.open == .clipboard) c.find();
            },
            .ended => {
                c.told = null;
                // What is shown stays until there is another answer, but nothing is on its way any more.
                c.drop(&c.coming);
                c.dropLook();
                for (c.items.items) |i| if (i.preview.state == .coming) {
                    i.preview = .{};
                };
                c.answered = false;
                app.stir();
            },
            .said => |*said| c.hear(app, said),
        };
    }
    /// When `take` has something to do though nothing was said.
    pub fn deadline(c: *const Clip) ?u64 {
        return (c.line orelse return null).deadline();
    }

    fn hear(c: *Clip, app: *App, said: *const part.Said) void {
        switch (said.*) {
            .thing => |*q| if (app.open == .clipboard) c.came(q) catch {},
            .done => |q| c.done(app, q.question),
            .preview => |q| c.rows(app, &.{ .number = q.number, .w = q.w, .h = q.h, .y = q.y }, q.dots),
            .blank => |q| c.seen(app, q.number, &.{}),
            .there => c.paste(app),
        }
    }
    /// What was said is only there until the next thing is.
    fn came(c: *Clip, q: *const part.Thing) error{OutOfMemory}!void {
        // More than there can be is nonsense.
        if (c.coming.items.len == part.most_things) return;
        try c.coming.ensureUnusedCapacity(c.gpa, 1);
        const i = try c.gpa.create(Item);
        errdefer c.gpa.destroy(i);
        const words = try c.gpa.dupe(u8, if (std.unicode.utf8ValidateSlice(q.words)) q.words else "");
        i.* = .{ .number = q.number, .at = q.at, .what = q.what, .words = words, .color = q.color, .px = .{ q.w, q.h }, .shows = q.preview, .seen = .{ .text = words } };
        c.coming.appendAssumeCapacity(i);
    }
    /// The answer is whole. To an older question it counts for nothing.
    fn done(c: *Clip, app: *App, question: u32) void {
        if (app.open != .clipboard or question != c.question) return c.drop(&c.coming);
        // Said anew because something changed: what was picked stays picked, and no preview is made twice.
        const picked = if (c.pick) |p| (if (p < c.items.items.len) c.items.items[p].number else null) else null;
        c.pick = null;
        for (c.coming.items, 0..) |i, k| {
            if (i.number == picked) c.pick = k;
            for (c.items.items) |o| if (o.number == i.number) std.mem.swap(@FieldType(Item, "preview"), &i.preview, &o.preview);
        }
        std.mem.swap(std.ArrayList(*Item), &c.items, &c.coming);
        c.drop(&c.coming);
        c.answered = true;
        app.stir();
        if (c.enter) {
            c.enter = false;
            _ = c.key(app, .enter);
        }
    }

    const Rows = struct { number: u64, w: u32, h: u32, y: u32 };
    fn rows(c: *Clip, app: *App, q: *const Rows, dots: []const u8) void {
        const l = if (c.look) |*l| l else return;
        if (l.number != q.number or l.w != q.w or l.h != q.h or l.rows != q.y) return;
        const n = named.pointsInto(l.pixels[l.rows * l.w ..], dots) orelse return c.seen(app, q.number, &.{});
        if (n == 0 or n % l.w != 0) return c.seen(app, q.number, &.{});
        l.rows += @intCast(n / l.w);
        if (l.rows < l.h) return;
        const pixels = l.pixels;
        l.pixels = &.{};
        c.seen(app, q.number, pixels);
    }
    /// A preview is there; without pixels it can't be shown.
    fn seen(c: *Clip, app: *App, number: u64, pixels: []const u32) void {
        const l = c.look orelse return c.gpa.free(pixels);
        if (l.number != number) return c.gpa.free(pixels);
        c.dropLook();
        const i = for (c.items.items) |i| {
            if (i.number == number and i.preview.state == .coming and i.preview.w == l.w and i.preview.h == l.h) break i;
        } else {
            app.stir();
            return c.gpa.free(pixels);
        };
        i.preview.state = if (pixels.len > 0) .there else .broken;
        i.preview.pixels = pixels;
        i.preview.id = named.newId();
        // And the next one is asked for.
        app.stir();
    }

    // ── what it is told ──────────────────────────────────────────────────────────────────────

    /// The part knows what the person wants.
    pub fn agree(c: *Clip, app: *const App) void {
        const p = &app.choices().clip;
        const wish: part.Choices = .{ .on = p.on, .stay = p.stay, .most = p.most, .pictures = p.pictures, .secrets = p.secrets, .cleared = p.cleared };
        if (c.told) |t| if (std.meta.eql(t, wish)) return;
        if (c.ask(.{ .choices = wish })) c.told = wish;
    }
    fn find(c: *Clip) void {
        c.question +%= 1;
        c.answered = false;
        const words = c.sought();
        _ = c.ask(.{ .find = .{ .question = c.question, .words = words[0..@min(words.len, part.most_sought)] } });
    }
    fn sought(c: *const Clip) []const u8 {
        return std.mem.trim(u8, c.field.text(), " ");
    }

    /// Puts it on the clipboard. It gets into the app in use as soon as it is there (`paste`).
    pub fn choose(c: *Clip, app: *App, i: *const Item) void {
        _ = c.ask(.{ .choose = .{ .number = i.number } });
        app.note("copy", i.words[0..@min(i.words.len, 200)]);
        app.close();
    }
    /// Something the person chose, here or in the search, is on the clipboard now.
    fn paste(c: *Clip, app: *App) void {
        const w = app.desk.active();
        const how: Paste = if (w) |q| pasteOf(app, q) else .nothing;
        c.pasted = switch (how) {
            .usual => .usual,
            .terminal => .terminal,
            .nothing => .only_copied,
        };
        if (how != .nothing) app.desk.paste(w.?.number, how == .terminal);
    }

    /// Out of the list, and off the clipboard.
    pub fn remove(c: *Clip, app: *App, i: *Item) void {
        const k = std.mem.findScalar(*Item, c.items.items, i) orelse return;
        if (!c.ask(.{ .remove = .{ .number = i.number } })) return;
        _ = c.items.orderedRemove(k);
        c.free(i);
        const n = c.items.items.len;
        if (c.pick) |p| c.pick = if (n == 0) null else @min(n - 1, if (k < p) p - 1 else p);
        app.stir();
    }

    // ── the window ───────────────────────────────────────────────────────────────────────────

    pub fn opened(c: *Clip, app: *App) void {
        c.field.set(c.gpa, "", 0);
        c.scroll = .{};
        c.pick = null;
        c.enter = false;
        c.find();
        app.stir();
    }
    /// Nothing of it stays with us.
    pub fn closed(c: *Clip) void {
        c.empty();
        c.pick = null;
        c.enter = false;
        c.answered = false;
        _ = c.ask(.closed);
    }
    /// Something was typed. What was there stays until the answer comes.
    pub fn search(c: *Clip, app: *App) void {
        c.pick = null;
        c.enter = false;
        c.scroll.to = 0;
        c.scroll.at.jump(0) catch {};
        c.find();
        app.stir();
    }
    pub fn searching(c: *const Clip) bool {
        return c.sought().len > 0;
    }

    pub const Key = enum { up, down, page_up, page_down, enter, delete };

    /// True: it was for the list, not for the field.
    pub fn key(c: *Clip, app: *App, k: Key) bool {
        if (!c.answered) {
            // What is seen is the answer to another question.
            if (k == .enter) c.enter = true;
            return k != .delete;
        }
        const n = c.items.items.len;
        if (k == .delete) {
            const p = c.pick orelse return false;
            if (p < n) c.remove(app, c.items.items[p]);
            c.reveal(app);
            return true;
        }
        if (n == 0) return true;
        if (k == .enter) {
            c.choose(app, c.items.items[@min(n - 1, c.pick orelse 0)]);
            return true;
        }
        c.pick = if (c.pick) |p| switch (k) {
            .up => p -| 1,
            .down => @min(n - 1, p + 1),
            .page_up => p -| page,
            .page_down => @min(n - 1, p + page),
            else => unreachable,
        } else 0;
        c.reveal(app);
        app.stir();
        return true;
    }
    /// About as many as are seen at once.
    const page = 8;
    /// The picked one comes into sight.
    fn reveal(c: *Clip, app: *App) void {
        const p = c.pick orelse return;
        const s = &c.scroll;
        const y = @import("clip_view.zig").placeOf(app, p);
        s.to = if (y[0] < s.to) y[0] else if (y[1] > s.to + s.area.h) y[1] - s.area.h else s.to;
    }

    /// The preview at this size, if it is there already.
    pub fn previewOf(c: *Clip, i: *Item, w: u32, h: u32) ?Image {
        const q = &i.preview;
        if (q.state != .none and (q.w != w or q.h != h)) c.dropPreview(i);
        switch (q.state) {
            .there => return .{ .pixels = q.pixels, .width = w, .height = h, .id = q.id },
            .coming, .broken => return null,
            .none => {},
        }
        if (!i.shows or c.look != null or @max(w, h) > part.most_px) return null;
        const pixels = c.gpa.alloc(u32, w * h) catch return null;
        if (!c.ask(.{ .look = .{ .number = i.number, .w = w, .h = h } })) {
            c.gpa.free(pixels);
            return null;
        }
        c.look = .{ .number = i.number, .w = w, .h = h, .pixels = pixels };
        q.* = .{ .state = .coming, .w = w, .h = h };
        return null;
    }
};

const Paste = enum { usual, terminal, nothing };

/// How a window takes what is pasted. A terminal wants Shift too; and where Ctrl+V means something else,
/// it is only copied.
fn pasteOf(app: *const App, w: *const Window) Paste {
    const known = app.apps.owner(w.app);
    if (known) |a| if (a.emulator) return .terminal;
    for ([_][]const u8{ w.app, if (known) |a| a.id else w.app }) |id| {
        const name = id[if (std.mem.findScalarLast(u8, id, '.')) |i| i + 1 else 0..];
        for (terminals) |n| if (std.ascii.eqlIgnoreCase(n, name)) return .terminal;
        for ([_][]const u8{ "emacs", "gvim", "neovide" }) |n| if (std.ascii.startsWithIgnoreCase(name, n)) return .nothing;
    }
    return .usual;
}
/// Those that don't always say so themselves.
const terminals = [_][]const u8{ "ghost-kitty", "ghostty", "konsole", "kitty", "foot", "footclient", "alacritty", "wezterm", "ptyxis", "console", "terminal", "gnome-terminal", "gnome-terminal-server", "xfce4-terminal", "terminator", "tilix", "yakuake", "blackbox", "rio", "contour", "st", "urxvt" };

test {
    _ = @import("clip_tests.zig");
}
