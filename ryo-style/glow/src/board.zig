//! ryo-board: the desktop itself, as a place to put pictures. A screenshot that was copied is pasted here with Ctrl+V,
//! moved, made larger or smaller at its corners, and found again after a restart. A right click opens a small menu, also
//! on the empty desktop: Paste, Change wallpaper, Display settings.
//!
//! What is on the screen, from below: the wallpaper, which the window program draws; one see-through pixel as large as
//! the screen that takes the mouse and the keys (`ground`); above it, only while there are pictures, one surface with
//! all of them (`paper`), which lets the mouse through. Everything lies under the windows. Without this program the
//! desktop is empty, and nothing else changes.
//!
//! board/state.zig knows where everything lies, board/files.zig has the files (in the person's Desktop folder),
//! board/shelf.zig has the dots, board/view.zig draws them. The menu is the
//! panel's own (menu.zig in sheet.zig).

const std = @import("std");
const zui = @import("zui");
const wire = @import("desk");
const app_mod = @import("app.zig");
const clock = @import("clock.zig");
const fonts_mod = @import("fonts.zig");
const photo = @import("pictures").photo;
const state = @import("board/state.zig");
const shelf_mod = @import("board/shelf.zig");
const Files = @import("board/files.zig").Files;
const view = @import("board/view.zig");
const Sheet = @import("sheet.zig").Sheet;
const view_mod = @import("view.zig");
const Tickets = @import("notify_ticket.zig").Tickets;
const App = app_mod.App;

const surface = zui.surface;
const input = zui.input;
const text = zui.text;
const runner = zui.runner;
const sys = zui.os.sys;
const POLL = std.os.linux.POLL;
const Kind = input.clipboard.Kind;

/// Less memory in every thread (see `zui.os.signal_stack_size`).
pub const std_options: std.Options = .{ .enable_segfault_handler = false, .allow_stack_tracing = false, .signal_stack_size = zui.os.signal_stack_size };

const left_button = 0x110;
const right_button = 0x111;
/// So long a program is waited for that is to come to the front, before it is started without that.
const patience = 200 * std.time.ns_per_ms;
/// So long after something happened in the Desktop folder it is looked at.
const moment = 300 * std.time.ns_per_ms;

/// The surface with the pictures.
const Paper = struct {
    layer: surface.LayerSurface,
    ui: zui.Ui,
    built: [3]u32 = .{ 0, 0, 0 },
    version: u64 = 0,

    fn init(s: *Paper, m: *Main) !void {
        s.* = .{ .layer = undefined, .ui = .init(m.gpa, .{ .fonts = m.renderer.fonts, .theme = &zui.ui.Theme.dark }) };
        errdefer s.ui.deinit();
        try s.layer.init(m.display, .{ .layer = .bottom, .namespace = "desktop", .anchor = .all, .exclusive_zone = -1, .input = &.{}, .surface = .{ .format = .argb8888 } });
    }
    fn deinit(s: *Paper) void {
        s.layer.deinit();
        s.ui.deinit();
    }

    fn step(s: *Paper, m: *Main, loop: *surface.Loop, now: u64) !void {
        const f = &s.layer.surface;
        _ = f.check(now);
        const size = s.layer.size();
        const scale = f.wanted();
        const version = m.board.version +% m.app.version;
        if (s.version != version) s.ui.refresh();
        const fresh = size[0] != s.built[0] or size[1] != s.built[1] or scale.per120 != s.built[2];
        if (f.configured and size[0] > 0 and size[1] > 0 and !f.waiting() and (fresh or s.ui.needsFrameAt(now))) {
            for (0..s.ui.buildLimit()) |_| {
                s.version = version;
                s.ui.beginFrame(.{ .size = size, .scale = scale, .now = now });
                view.view(&s.ui, m.app, &m.board, &m.shelf);
                const out = try s.ui.endFrame();
                f.damageChange(&out.change, .{});
                if (!s.ui.needs) break;
            }
            s.built = .{ size[0], size[1], scale.per120 };
        }
        f.animate(s.ui.animating);
        if (s.layer.wantsFrame()) if (try s.layer.begin()) |frame| {
            var canvas = frame.canvas();
            zui.draw.replay(&canvas, &s.ui.list, frame.redraw.items(), .{ .background = .transparent, .text = m.renderer.textRenderer() });
            try s.layer.present(&frame);
            m.shelf.end();
        };
        loop.wakeAt(f.deadline());
        // The next picture is read once the last one is on its way to the screen.
        if (f.waiting()) return;
        if (m.shelf.step()) |what| {
            switch (what) {
                .came => m.board.version += 1,
                .broken => |number| {
                    m.files.leave(number);
                    m.board.forget(number);
                },
            }
            loop.wakeAt(now);
        }
    }
};

const Main = struct {
    gpa: std.mem.Allocator,
    display: *surface.Display,
    seat: *input.Seat,
    app: *App,
    renderer: text.Renderer,
    frosts: u32,
    clipboard: input.Clipboard,
    folder: ?sys.Path,
    board: state.Board,
    files: Files,
    /// When to look at the files: whoever changes one of them has a moment to finish.
    look_at: ?u64 = null,
    loaded: bool = false,
    shelf: shelf_mod.Shelf,
    ground: surface.layer.Catcher = undefined,
    paper: ?*Paper = null,
    /// The open menu, and what takes the clicks beside it.
    menu: ?*Sheet = null,
    around: ?*surface.layer.Catcher = null,
    tickets: Tickets,
    /// A program to start, once the window program said that it may come to the front.
    start: ?struct { words: [3][*:0]const u8, count: usize, ticket: u32, until: u64 } = null,
    path: sys.Path = undefined,
    pasted: ?struct { reading: input.clipboard.Reading, kind: Kind } = null,
    /// Where the picture on its way goes.
    spot: ?[2]f32 = null,
    /// Where the last menu was opened.
    asked: [2]f32 = .{ 0, 0 },
    /// The mouse, while it is on the desktop.
    mouse: ?[2]f32 = null,
    cursor: ?input.cursor.Shape = null,
    slots: struct { clipboard: usize = 0, paste: ?usize = null, store: ?usize = null, files: ?usize = null, end: ?usize = null } = .{},

    pub fn handle(m: *Main, msg: zui.wl.Message) !void {
        if (m.frosts != 0 and msg.id == m.frosts) {
            switch (try msg.decode(wire.ryo_frost_manager_v1)) {
                .can => |e| m.app.soft = e.on != 0,
            }
            return m.app.stir();
        }
        _ = try m.display.handle(msg);
        _ = try m.ground.handle(msg);
        if (m.paper) |s| _ = try s.layer.handle(msg);
        if (m.around) |s| _ = try s.handle(msg);
        if (m.menu) |s| _ = try s.layer.handle(msg);
        try m.tickets.handle(msg);
        if (try m.seat.handle(msg)) |event| try m.take(event);
        try m.clipboard.handle(msg);
    }

    fn take(m: *Main, event: input.Event) !void {
        switch (event) {
            .key => |*k| if (k.down()) return m.key(k),
            // Something else is used now.
            .focus => |f| if (!f.in) {
                if (m.menu) |s| if (f.surface == s.id()) m.app.close();
                if (f.surface == m.ground.layer.surface.id and m.menu == null) m.board.pick(null);
            },
            .pointer => |*f| try m.point(f),
            else => {},
        }
        if (m.menu) |s| {
            var buf: [runner.max_events]zui.ui.Event = undefined;
            for (runner.translate(event, s.id(), &buf)) |e| _ = s.ui.inputAt(e, runner.stamp(event, sys.monoNs()));
        }
    }

    fn point(m: *Main, f: *const input.pointer.Frame) !void {
        const b = &m.board;
        const on = f.target();
        var want: input.cursor.Shape = .default;
        if (m.around) |s| if (on == s.layer.surface.id) {
            for (f.buttons()) |q| if (q.pressed) m.app.close();
        };
        if (on == m.ground.layer.surface.id) {
            m.mouse = if (f.surface == on) .{ f.x, f.y } else null;
            if (f.moved) b.drag(f.x, f.y);
            for (f.buttons()) |q| {
                if (q.code == left_button and q.pressed) {
                    if (b.press(q.x, q.y, f.time)) m.do(.show);
                } else if (q.code == left_button) {
                    b.release();
                } else if (q.code == right_button and q.pressed) m.open(q.x, q.y);
            }
            if (f.cancelled) b.release();
            const corner = if (b.grip) |g| g.corner else if (m.mouse) |at| if (b.hit(at[0], at[1])) |h| h.corner else null else null;
            if (corner) |c| want = if (c == 0 or c == 3) .nwse_resize else .nesw_resize;
        } else if (f.entered) m.mouse = null;
        if (f.entered or want != m.cursor) {
            m.cursor = want;
            _ = try m.seat.setCursor(want);
        }
    }

    fn key(m: *Main, k: *const input.KeyEvent) void {
        if (m.menu != null) {
            if (k.key == .escape) m.app.close();
            return;
        }
        if (k.is(.v, .{ .ctrl = true })) return m.paste(m.mouse);
        if (k.is(.z, .{ .ctrl = true })) return m.do(.undo);
        if (k.is(.c, .{ .ctrl = true })) return m.do(.copy);
        if (k.is(.x, .{ .ctrl = true })) {
            if (m.copy()) m.do(.remove);
            return;
        }
        switch (k.key) {
            .delete, .backspace => m.do(.remove),
            .enter => m.do(.show),
            .escape => m.board.pick(null),
            else => {},
        }
    }

    /// The menu of what is there.
    fn open(m: *Main, x: f32, y: f32) void {
        const b = &m.board;
        const app = m.app;
        b.release();
        var menu: app_mod.Menu = .{ .x = x, .y = y, .number = if (app.menu) |q| q.number +% 1 else 1 };
        m.asked = .{ x, y };
        if (b.hit(x, y)) |h| {
            b.pick(b.notes.items[h.at].number);
            menu.add(.{ .deed = .show, .words = "Open" });
            menu.add(.{ .deed = .copy, .words = "Copy" });
            menu.add(.{ .deed = .remove, .words = "Move to Trash", .line = true });
        } else {
            b.pick(null);
            menu.add(.{ .deed = .paste, .words = "Paste", .off = m.given() == null });
            if (b.past.items.len > 0) menu.add(.{ .deed = .undo, .words = "Undo" });
            menu.add(.{ .deed = .wallpaper, .words = "Change wallpaper", .line = true });
            menu.add(.{ .deed = .displays, .words = "Display settings" });
        }
        app.now = clock.local(@intCast(@divFloor(sys.wallNs(), std.time.ns_per_s)));
        app.dress();
        app.menu = menu;
        app.stir();
    }

    fn do(m: *Main, deed: app_mod.Deed) void {
        const b = &m.board;
        switch (deed) {
            .paste => m.paste(m.asked),
            .undo => b.undo(),
            .remove => b.remove(),
            .copy => _ = m.copy(),
            .show => {
                const n = b.note() orelse return;
                m.path = m.files.path(n.number) orelse return;
                m.run(&.{ "glance", m.path.z() });
            },
            .wallpaper => m.settings("walls"),
            .displays => m.settings("screen"),
            else => {},
        }
    }

    fn settings(m: *Main, page: [*:0]const u8) void {
        m.run(&.{ (m.app.settings_at orelse return).z(), page });
    }
    /// Starts a program that may come to the front, also when it is open already.
    fn run(m: *Main, words: []const [*:0]const u8) void {
        if (m.start) |s| m.tickets.drop(s.ticket);
        m.start = .{ .words = undefined, .count = words.len, .ticket = m.tickets.ask(""), .until = sys.monoNs() + patience };
        @memcpy(m.start.?.words[0..words.len], words);
    }
    fn begin(m: *Main, loop: *surface.Loop, now: u64) void {
        const s = &(m.start orelse return);
        const ticket = m.tickets.get(s.ticket);
        if (ticket == null and s.ticket != 0 and now < s.until) return loop.wakeAt(s.until);
        if (@import("apps").runWith(m.app.env, s.words[0..s.count], "", ticket orelse "")) |pid| m.app.started(pid, std.mem.span(s.words[0]));
        m.tickets.drop(s.ticket);
        m.start = null;
    }

    // ── the clipboard ────────────────────────────────────────────────────────────────────────

    /// What of the clipboard can lie here, the best first: a picture, or files, which may be some.
    fn given(m: *Main) ?Kind {
        for ([_]Kind{ .png, .jpeg, .uris }) |k| if (m.clipboard.has(k)) return k;
        return null;
    }

    /// From the menu it goes to where that was opened, with the keys to where the mouse is.
    fn paste(m: *Main, at: ?[2]f32) void {
        const kind = m.given() orelse return;
        m.dropPaste();
        m.spot = at;
        switch (m.clipboard.paste(kind, photo.most_file) catch .none) {
            .none => {},
            .now => |s| {
                defer m.gpa.free(s);
                m.came(s, kind);
            },
            .reading => |r| m.pasted = .{ .reading = r, .kind = kind },
        }
    }
    fn dropPaste(m: *Main) void {
        if (m.pasted) |*q| q.reading.deinit();
        m.pasted = null;
    }
    /// Takes what has come of it, and has the loop wait for the rest.
    fn pasting(m: *Main, loop: *surface.Loop, now: u64) !void {
        if (m.slots.paste) |i| loop.remove(i);
        m.slots.paste = null;
        const q = if (m.pasted) |*q| q else return;
        if (q.reading.step(now)) |whole| {
            if (!whole) {
                m.slots.paste = try loop.add(q.reading.fd, POLL.IN);
                return loop.wakeAt(q.reading.until);
            }
            m.came(q.reading.got.items, q.kind);
        } else |_| {}
        m.dropPaste();
    }

    fn came(m: *Main, bytes: []const u8, kind: Kind) void {
        if (kind != .uris) return m.put(bytes, null) catch {};
        // Files: those of them that are pictures.
        var lines = std.mem.tokenizeAny(u8, bytes, "\r\n");
        while (lines.next()) |line| {
            var rest = std.mem.cutPrefix(u8, line, "file://") orelse continue;
            rest = std.mem.cutPrefix(u8, rest, "localhost") orelse rest;
            var buf: [std.os.linux.PATH_MAX]u8 = undefined;
            if (rest.len == 0 or rest[0] != '/' or rest.len > buf.len) continue;
            @memcpy(buf[0..rest.len], rest);
            const path = sys.Path.from(std.Uri.percentDecodeInPlace(buf[0..rest.len])) catch continue;
            const data = zui.os.private_file.readAlloc(m.gpa, path.z(), photo.most_file, null) catch continue;
            defer m.gpa.free(data);
            m.put(data, path) catch {};
        }
    }

    /// A picture comes onto the desktop. `from`: the file it was.
    fn put(m: *Main, bytes: []const u8, from: ?sys.Path) !void {
        const b = &m.board;
        if (m.folder == null) return error.NoFolder;
        if (b.full()) return error.Full;
        const called: ?[]const u8 = if (from) |*p| std.fs.path.basename(p.slice()) else null;
        // One that is in the Desktop folder isn't copied into it once more.
        const here = if (from) |*p| if (m.files.desktop) |*d| std.mem.eql(u8, std.fs.path.dirname(p.slice()) orelse "/", d.slice()) else false else false;
        if (here) if (m.files.numberOf(called.?)) |number| return b.pick(number);
        const kind = photo.kindOf(bytes) orelse return error.Unknown;
        const raw = try photo.decode(m.gpa, bytes);
        defer m.gpa.free(raw.rgba);
        // The time, or one more than the last: never the same twice.
        var number: u64 = @intCast(@max(1, @divFloor(sys.wallNs(), std.time.ns_per_ms)));
        for (b.notes.items) |*n| number = @max(number, n.number + 1);
        for (b.past.items) |p| for (p) |*n| {
            number = @max(number, n.number + 1);
        };
        if (!here or !try m.files.know(number, kind, called.?)) try m.files.put(number, kind, called, bytes);
        // One dot of it is one dot of the screen, if there is room for it.
        const k = m.scale();
        try b.add(number, kind, .{ @as(f32, @floatFromInt(raw.width)) / k, @as(f32, @floatFromInt(raw.height)) / k }, m.spot);
        const at = b.notes.items[b.notes.items.len - 1];
        m.shelf.give(number, &raw, .{ @intFromFloat(@max(1, @round(at.w * k))), @intFromFloat(@max(1, @round(at.h * k))) }) catch {};
    }
    fn scale(m: *Main) f32 {
        return m.ground.layer.surface.wanted().factor();
    }

    /// The picked one goes to the clipboard. Some apps take only PNG, so any other kind goes there as both.
    fn copy(m: *Main) bool {
        const n = m.board.note() orelse return false;
        m.copied(n) catch return false;
        return true;
    }
    fn copied(m: *Main, n: *const state.Note) !void {
        const path = m.files.path(n.number) orelse return error.NoFile;
        const data = try zui.os.private_file.readAlloc(m.gpa, path.z(), photo.most_file, null);
        defer m.gpa.free(data);
        // Whoever worked on the file may have made another kind of it.
        const kind = photo.kindOf(data) orelse return error.Unknown;
        if (kind == .png) return m.clipboard.copy(.{ .png = data }, m.seat.lastSerial());
        const raw = try photo.decode(m.gpa, data);
        defer m.gpa.free(raw.rgba);
        const png = try zui.draw.png.encode(m.gpa, raw.width, raw.height, raw.rgba);
        defer m.gpa.free(png);
        try m.clipboard.copy(.{ .png = png, .jpeg = if (kind == .jpg) data else null }, m.seat.lastSerial());
    }

    // ── the surfaces ─────────────────────────────────────────────────────────────────────────

    fn stirred(loop: *const surface.Loop, slot: ?usize) bool {
        return if (slot) |i| loop.ready(i) != 0 else false;
    }
    pub fn update(m: *Main, loop: *surface.Loop) !void {
        const app = m.app;
        const now = sys.monoNs();
        app.time = now;
        if (stirred(loop, m.slots.end)) return loop.stop();
        if (loop.ready(m.slots.clipboard) != 0) m.clipboard.step(now);
        if (stirred(loop, m.slots.store) and app.store.again()) app.dress();
        while (m.seat.repeat(now)) |event| try m.take(event);
        loop.wakeAt(m.seat.deadline());
        app.reap();
        if (stirred(loop, m.slots.files) and m.files.heard()) m.look_at = now + moment;
        // Not while a hand moves one of them.
        if (m.board.grip == null) if (m.look_at) |at| if (now >= at) {
            m.look_at = null;
            m.files.look(&m.board, &m.shelf);
        } else loop.wakeAt(at);
        // What is on the clipboard is only told to whoever has the keys, and those may come after the click.
        if (app.menu) |*q| if (q.len > 0 and q.items[0].deed == .paste and q.items[0].off != (m.given() == null)) {
            q.items[0].off = !q.items[0].off;
            app.stir();
        };
        if (app.wish) |deed| {
            app.wish = null;
            m.do(deed);
        }
        try m.pasting(loop, now);
        m.begin(loop, now);
        const known = for (m.display.outputs()) |*o| {
            if (o.width <= 0) continue;
            const size: [2]f32 = .{ @floatFromInt(o.width), @floatFromInt(o.height) };
            if (!std.meta.eql(size, app.screen)) {
                app.screen = size;
                m.board.screen = size;
                m.board.version += 1;
                app.close();
            }
            break true;
        } else false;
        if (m.ground.layer.closed) return loop.stop();
        try m.ground.present();
        // Once it is known how large the screen is: pictures that lost their place are laid out on it.
        if (!m.loaded and known and m.ground.layer.surface.configured) {
            m.loaded = true;
            if (m.folder) |f| m.board.load(f, &m.files, m.scale());
        }
        try m.arrange();
        if (m.around) |s| try s.present();
        if (m.menu) |s| try s.step(app, &m.display.conn, &m.renderer, loop, now);
        // What was chosen in it closed it, and is done now.
        if (app.wish != null or (app.menu == null) != (m.menu == null)) loop.wakeAt(now);
        if (m.paper) |s| {
            try s.step(m, loop, now);
            if (s.version != m.board.version +% app.version and !s.layer.surface.waiting()) loop.wakeAt(now);
        }
        // Not while a hand moves something: the end of it is written down, once.
        if (m.loaded and m.board.changed and m.board.grip == null) if (m.folder) |f| {
            m.files.settle(&m.board);
            m.board.save(f, &m.files) catch {};
        };
    }

    fn arrange(m: *Main) !void {
        const app = m.app;
        // Nothing to show is no surface, and costs nothing.
        if (m.board.notes.items.len > 0 and m.paper == null) {
            const s = try m.gpa.create(Paper);
            errdefer m.gpa.destroy(s);
            try s.init(m);
            m.paper = s;
        } else if (m.paper) |s| if (m.board.notes.items.len == 0 or s.layer.closed) {
            m.shelf.begin();
            m.shelf.end();
            s.deinit();
            m.gpa.destroy(s);
            m.paper = null;
        };
        const w = view_mod.wanted(app, m.renderer.fonts, .menu);
        if (m.menu) |s| if (w == null or w.?.what != s.what or s.layer.closed) {
            m.dropMenu();
            if (w != null and s.layer.closed) app.close();
        };
        if (w == null or m.menu != null) return;
        const around = try m.gpa.create(surface.layer.Catcher);
        errdefer m.gpa.destroy(around);
        try around.init(m.display, .{ .layer = .overlay, .namespace = "around", .region = null });
        errdefer around.deinit();
        const s = try m.gpa.create(Sheet);
        errdefer m.gpa.destroy(s);
        try s.init(m.gpa, m.display, m.renderer.fonts, m.frosts, .menu, w.?.what, w.?.place, app, true, app.screen);
        m.around = around;
        m.menu = s;
    }
    fn dropMenu(m: *Main) void {
        if (m.menu) |s| {
            s.deinit(m.display);
            m.gpa.destroy(s);
        }
        m.menu = null;
        if (m.around) |s| {
            s.deinit();
            m.gpa.destroy(s);
        }
        m.around = null;
    }

    fn deinit(m: *Main) void {
        m.dropMenu();
        if (m.paper) |s| {
            s.deinit();
            m.gpa.destroy(s);
        }
        m.ground.deinit();
        m.dropPaste();
        m.clipboard.deinit();
        m.shelf.deinit();
        m.files.deinit();
        m.board.deinit();
    }
};

pub fn main(init: std.process.Init.Minimal) !void {
    const gpa = std.heap.c_allocator;
    const env: sys.Environ = .of(init.environ);
    // Before the first thread, so that none of them is ended by it.
    const end: ?sys.fd_t = zui.os.signals.block() catch null;
    var app: App = try .init(gpa, env);
    defer app.deinit();
    app.live = true;
    app.settings_at = @import("job.zig").ours(env, "ryo-settings");
    var fonts: text.Fonts = .{};
    _ = try fonts_mod.desktop(&fonts, env, &app.choices().text);
    var cache: text.GlyphCache = try .init(gpa, .{});
    defer cache.deinit();
    var display: surface.Display = undefined;
    try display.init(env);
    defer display.deinit();
    var seat: input.Seat = undefined;
    try seat.init(&display.conn, &display.globals, .{ .keymap = .on_focus });
    defer seat.deinit();
    const folder = state.folderOf(env);
    var m: Main = .{
        .gpa = gpa,
        .display = &display,
        .seat = &seat,
        .app = &app,
        .renderer = .{ .fonts = &fonts, .cache = &cache },
        .frosts = try display.bindRange(wire.ryo_frost_manager_v1, 2, 2) orelse 0,
        .clipboard = try .init(gpa, &display.conn, &display.globals, seat.id),
        .folder = folder,
        .board = .{ .gpa = gpa },
        .files = .init(gpa, env, folder orelse sys.Path.from("/") catch unreachable),
        .shelf = .{ .gpa = gpa, .files = undefined },
        .tickets = .{ .display = &display, .seat = &seat },
    };
    m.shelf.files = &m.files;
    try m.ground.init(&display, .{ .layer = .bottom, .namespace = "desktop", .keyboard = .on_demand, .region = null });
    defer m.deinit();
    var loop: surface.Loop = .init(&display.conn);
    m.slots.clipboard = try loop.add(m.clipboard.fd, POLL.IN);
    if (end) |fd| m.slots.end = try loop.add(fd, POLL.IN);
    if (m.files.fd >= 0) m.slots.files = try loop.add(m.files.fd, POLL.IN);
    if (app.store.watch() >= 0) m.slots.store = try loop.add(app.store.watch(), POLL.IN);
    try loop.run(&m);
}

test {
    _ = photo;
    _ = @import("board/tests.zig");
}
