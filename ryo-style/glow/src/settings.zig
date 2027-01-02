//! Settings: what the panel, the windows and this PC do, and how they look. `ryo-settings [page]` opens it, or
//! brings the one that is open to that page; `ryo-settings walls` is the window with all wallpapers. settings/state.zig knows what there is, settings/view.zig draws it,
//! and this file is the window: its loop, and all it hears from outside.

const std = @import("std");
const zui = @import("zui");
const wire = @import("desk");
const clock = @import("clock.zig");
const Minute = @import("lock/minute.zig").Minute;
const net = @import("net.zig");
const state = @import("settings/state.zig");
const things = @import("settings/things.zig");
const pages = @import("settings/pages.zig");
const apps_mod = @import("apps");
const book = @import("settings/book.zig");
const view = @import("settings/view.zig");
const hands = @import("settings/hands.zig");
const fonts_mod = @import("settings/fonts.zig");
const all_fonts = @import("fonts.zig");
const Loaded = all_fonts.Loaded;
const pictures = @import("settings/pictures.zig");
const Screen = @import("settings/screens.zig").Screen;
const Talk = @import("settings/talk.zig").Talk;
const one_mod = @import("settings/one.zig");
const Icons = @import("pictures").icons.Icons;
const sound = @import("sound");
const lamp = @import("lamp");
const uses = @import("uses");
const Settings = state.Settings;

const text = zui.text;
const draw = zui.draw;
const surface = zui.surface;
const input = zui.input;
const runner = zui.runner;
const sys = zui.os.sys;
const p = zui.wl.protocol;
const Ui = zui.Ui;
const POLL = std.os.linux.POLL;
/// Our window's own corners; what it draws at its edge is its own too.
const own: surface.Chrome = .{ .outline = null, .radius = @import("look.zig").window, .exponent = @import("look.zig").exponent };
const ms = std.time.ns_per_ms;
const second = std.time.ns_per_s;

/// Less memory in every thread (see `zui.os.signal_stack_size`).
pub const std_options: std.Options = .{ .enable_segfault_handler = false, .allow_stack_tracing = false, .signal_stack_size = zui.os.signal_stack_size };

const app_id = "ryo-settings";
/// The most of a paste that is looked at.
const most_pasted = 1 << 16;
const button = struct {
    const left = 0x110;
    const right = 0x111;
    const back = 0x113;
    const forward = 0x114;
};

const Main = struct {
    gpa: std.mem.Allocator,
    env: sys.Environ,
    display: *surface.Display,
    seat: *input.Seat,
    window: surface.Toplevel = undefined,
    ui: Ui,
    renderer: text.Renderer,
    s: *Settings,
    icons: ?*Icons,
    talk: Talk,
    one: one_mod.One,
    clipboard: input.Clipboard,
    pasted: ?input.clipboard.Reading = null,
    /// Asks how loud everything is, from when somebody looks at the page of it.
    loud: ?sound.Client = null,
    /// And how bright the displays are.
    bright: ?lamp.Client = null,
    /// And who uses the camera and the microphone.
    uses: ?uses.Client = null,
    late_fonts: text.desktop.Late,
    fonts: *text.Fonts,
    loaded: Loaded,
    cache: *text.GlyphCache,
    /// Where the kernel says that the connection changed, or -1.
    links: sys.fd_t = -1,
    /// Says what the display can do.
    shows: u32 = 0,
    /// It was asked to be as large as the screen, for a wallpaper.
    whole: bool = false,
    /// Lets every key come here while a shortcut is chosen.
    all_keys: u32 = 0,
    all_keys_on: u32 = 0,
    /// Gives our window a name for others. The window for choosing a file is hung on it that way: it stays in front of ours,
    /// and never gets lost behind it.
    exporter: u32 = 0,
    exported: u32 = 0,
    /// Such a window is wanted, and waits for the name.
    wants_files: ?Talk.What = null,
    chrome: surface.Chrome = own,
    edge: u32 = 0,
    shape: input.Shape = .default,
    built: [3]u32 = .{ 0, 0, 0 },
    seen: u64 = 0,
    /// Tells when the next minute or second begins, and which of them was asked for: 0 none, -1 it was told and has to be asked again.
    minute: Minute = .{},
    every: i64 = 0,
    /// Files of apps come one after the other while something is being installed.
    apps_at: ?u64 = null,
    slots: struct {
        store: ?usize = null,
        accounts: ?usize = null,
        rights: ?usize = null,
        apps: ?usize = null,
        icons: ?usize = null,
        net: ?usize = null,
        bus: ?usize = null,
        talk: ?usize = null,
        adding: ?usize = null,
        making: ?usize = null,
        one: ?usize = null,
        clipboard: ?usize = null,
        paste: ?usize = null,
        minute: ?usize = null,
    } = .{},

    // ── what the desktop says ────────────────────────────────────────────────────────────────

    pub fn handle(m: *Main, msg: zui.wl.Message) !void {
        // The last turn may be long ago, and what is done now is timed from now.
        m.s.app.time = sys.monoNs();
        if (m.shows != 0 and msg.id == m.shows) {
            switch (try msg.decode(wire.ryo_display_v1)) {
                .can => |e| m.s.can_warm = e.warm != 0,
            }
            return m.s.stir();
        }
        if (m.exported != 0 and msg.id == m.exported) {
            switch (try msg.decode(wire.zxdg_exported_v2)) {
                .handle => |e| {
                    var b: [300]u8 = undefined;
                    m.askFiles(std.fmt.bufPrint(&b, "wayland:{s}", .{e.handle}) catch "");
                },
            }
            return;
        }
        for (m.s.screens.items) |*o| if (o.id == msg.id) {
            if (o.hear(m.gpa, try msg.decode(p.wl_output))) m.s.stir();
            return;
        };
        if (msg.id == m.display.globals.registry) switch (try msg.decode(p.wl_registry)) {
            .global => |g| if (std.mem.eql(u8, g.interface, p.wl_output.name)) try m.plug(g.name, g.version),
            .global_remove => |g| m.unplug(g.name),
        };
        _ = try m.display.handle(msg);
        if (try m.window.handle(msg)) |event| switch (event) {
            .close => m.s.asks.close = true,
            .token => |t| m.openWalls(t),
            else => {},
        };
        if (try m.seat.handle(msg)) |event| try m.take(event);
        try m.clipboard.handle(msg);
    }

    /// Opens a window for choosing files, or none if one is open: that one is in front of ours.
    fn chooseFiles(m: *Main, what: Talk.What) !void {
        if (m.talk.choosing or m.wants_files != null) return;
        m.wants_files = what;
        if (m.exporter == 0) return m.askFiles("");
        try m.unname();
        m.exported = try wire.zxdg_exporter_v2.export_toplevel(&m.display.conn, m.exporter, m.window.surface.id);
    }
    fn askFiles(m: *Main, parent: []const u8) void {
        const what = m.wants_files orelse return;
        m.wants_files = null;
        m.talk.choose(m.env, what, parent);
        m.s.stir();
    }
    fn unname(m: *Main) !void {
        if (m.exported == 0) return;
        try wire.zxdg_exported_v2.destroy(&m.display.conn, m.exported);
        m.exported = 0;
    }

    /// The window with all wallpapers is this program once more. `token` lets it come to the front.
    fn openWalls(m: *Main, token: []const u8) void {
        var b: [std.os.linux.PATH_MAX]u8 = undefined;
        const n = sys.check(std.os.linux.readlink("/proc/self/exe", &b, b.len)) catch return;
        const path = sys.Path.from(b[0..n]) catch return;
        const pid = apps_mod.runWith(m.env, &.{ path.z(), "walls", if (m.s.forLock()) "lock" else "desktop" }, "", token) orelse return m.s.say("Couldn’t open Wallpapers. Try again.", .{});
        m.s.app.started(pid, app_id);
    }

    /// A display: all it can do is told to one that asks for itself.
    fn plug(m: *Main, global: u32, version: u32) !void {
        const c = &m.display.conn;
        const id = try p.wl_registry.bind(c, m.display.globals.registry, p.wl_output, @min(version, 4), global);
        try m.s.screens.append(m.gpa, .{ .id = id, .global = global });
    }
    fn unplug(m: *Main, global: u32) void {
        for (m.s.screens.items, 0..) |*o, i| if (o.global == global) {
            p.wl_output.release(&m.display.conn, o.id) catch {};
            o.deinit(m.gpa);
            _ = m.s.screens.orderedRemove(i);
            return m.s.stir();
        };
    }

    fn take(m: *Main, event: input.Event) !void {
        const s = m.s;
        const window = m.window.surface.id;
        switch (event) {
            .key => |*k| {
                if (k.surface == window) m.key(k);
                return;
            },
            .pointer => |*f| {
                if (f.left != 0) m.edge = 0;
                if (f.surface == window) m.edge = m.chrome.edgeAt(&m.window, f.x, f.y);
                if (f.moved) s.pointed = true;
                if (f.entered) m.shape = .hidden;
                // The edges resize before anything inside sees the press.
                if (m.edge != 0 and f.pressed(button.left)) return m.window.resize(m.seat.id, m.seat.lastSerial(), m.edge);
                if (f.target() == window) {
                    hands.wheel(s, f.x, f.y, f.scroll.steps120[1], f.scroll.dy);
                    if (f.pressed(button.back)) hands.travel(s, -1);
                    if (f.pressed(button.forward)) hands.travel(s, 1);
                    if (f.pressed(button.right) and f.y < view.head and s.dialog == null) try m.window.showMenu(m.seat.id, m.seat.lastSerial(), @intFromFloat(f.x), @intFromFloat(f.y));
                }
            },
            .focus => s.recount(),
            else => {},
        }
        var buf: [runner.max_events]zui.ui.Event = undefined;
        const at = runner.stamp(event, sys.monoNs());
        for (runner.translate(event, window, &buf)) |e| _ = m.ui.inputAt(e, at);
    }

    /// An arrow for an edge, a caret over words that can be typed.
    fn point(m: *Main) !void {
        const want: input.Shape = input.Shape.forEdge(m.edge) orelse if (m.s.over_words) .text else .default;
        if (want == m.shape) return;
        m.shape = want;
        _ = try m.seat.setCursor(want);
    }

    fn key(m: *Main, k: *const input.KeyEvent) void {
        switch (hands.key(m.s, k)) {
            .nothing => {},
            .paste => m.paste(),
            .copy, .cut => |what| {
                const f = hands.typed(m.s) orelse return;
                m.clipboard.copy(.{ .text = f.picked() }, m.seat.lastSerial()) catch return;
                if (what == .cut) hands.cut(m.s);
            },
        }
    }

    fn paste(m: *Main) void {
        m.dropPaste();
        switch (m.clipboard.paste(.text, most_pasted) catch .none) {
            .none => {},
            .now => |words| {
                defer m.gpa.free(words);
                hands.paste(m.s, words);
            },
            .reading => |r| m.pasted = r,
        }
    }
    fn dropPaste(m: *Main) void {
        if (m.pasted) |*r| r.deinit();
        m.pasted = null;
    }
    /// Takes what has come of it, and has the loop wait for the rest.
    fn pasting(m: *Main, loop: *surface.Loop, now: u64) !void {
        try listen(loop, &m.slots.paste, -1, 0);
        const r = if (m.pasted) |*r| r else return;
        if (r.step(now)) |whole| {
            if (!whole) {
                loop.wakeAt(r.until);
                return listen(loop, &m.slots.paste, r.fd, POLL.IN);
            }
            hands.paste(m.s, r.got.items);
        } else |_| {}
        m.dropPaste();
    }

    // ── one turn ─────────────────────────────────────────────────────────────────────────────

    fn came(loop: *surface.Loop, slot: ?usize) i16 {
        return loop.ready(slot orelse return 0);
    }
    /// From now on the loop waits for this one there, or for nothing (-1).
    fn listen(loop: *surface.Loop, slot: *?usize, fd: sys.fd_t, events: i16) !void {
        if (slot.*) |i| loop.remove(i);
        slot.* = if (fd >= 0) try loop.add(fd, events) else null;
    }

    pub fn update(m: *Main, loop: *surface.Loop) !void {
        const s = m.s;
        const now = sys.monoNs();
        s.tick(now);
        try m.heard(loop, now);
        while (m.seat.repeat(now)) |event| try m.take(event);
        try m.pasting(loop, now);
        s.step();
        s.job.wait(loop);
        s.families.job.wait(loop);
        s.sites.job.wait(loop);
        s.privacy.job.wait(loop);
        s.change_password.job.wait(loop);
        s.app.reap();
        try m.asked(loop, now);
        if (s.asks.close) return loop.stop();

        const f = &m.window.surface;
        _ = f.check(now);
        const states = m.window.states;
        if (s.whole != states.fullscreen) {
            s.whole = states.fullscreen;
            if (!s.whole) s.leaving = null;
            s.stir();
        }
        if (states.activated and !s.active) s.pictures.ready = false;
        const square = !surface.Chrome.rounded(&m.window);
        if (s.maximized != states.maximized or s.square != square or s.active != states.activated) {
            if (s.square != square) m.ui.invalidate();
            s.maximized = states.maximized;
            s.square = square;
            s.active = states.activated;
            s.stir();
        }
        const scale = f.wanted();
        const size = m.window.size();
        // Another font was chosen, here or elsewhere.
        const want: Loaded = .of(&s.choices().text);
        if (!std.meta.eql(want, m.loaded) and !f.waiting()) {
            m.loaded = want;
            if (all_fonts.exchange(m.fonts, m.cache, m.env, &s.choices().text, fonts_mod.desktop)) |late| m.late_fonts = late;
            m.ui.invalidate();
            s.stir();
        }
        const fresh = size[0] != m.built[0] or size[1] != m.built[1] or scale.per120 != m.built[2];
        if (s.app.version != m.seen) m.ui.refresh();
        const ready = f.configured and size[0] > 0 and size[1] > 0 and !states.suspended and !f.waiting();
        const before = s.app.version;
        if (ready and (fresh or m.ui.needsFrameAt(now))) {
            if (m.build(size, scale, now)) |_| {
                m.built = .{ size[0], size[1], scale.per120 };
                try m.chrome.markOpaque(&m.window, true);
            } else |e| {
                if (e != error.OutOfMemory) return e;
                // The last picture stays, and it tries again.
                m.ui.refresh();
                loop.wakeAt(now + second / 2);
            }
        }
        try m.point();
        f.animate(m.ui.animating);
        if (m.window.wantsFrame()) if (try begin(&m.window, loop, now)) |frame| {
            var canvas = frame.canvas();
            const redraw = frame.redraw.items();
            draw.replay(&canvas, &m.ui.list, redraw, .{ .background = .transparent, .text = m.renderer.textRenderer() });
            m.chrome.finish(&m.window, frame.pixels, frame.width, frame.height, frame.scale, redraw);
            try m.window.present(&frame);
        };
        m.listenTime();
        // What was done in a view counts at once, not with the next event: it is seen already when the view
        // was made in several rounds, but `step` hasn't had its turn.
        if (s.app.version != before) loop.wakeAt(now);
        if (s.app.version != m.seen and !states.suspended and !f.waiting()) loop.wakeAt(now);
        if (s.asks.any()) loop.wakeAt(now);
        loop.wakeAt(f.deadline());
        loop.wakeAt(m.seat.deadline());
        loop.wakeAt(s.deadline());
        if (!states.suspended) if (m.ui.deadline()) |t| if (t > now) loop.wakeAt(t);
    }

    /// News from everything but the desktop.
    fn heard(m: *Main, loop: *surface.Loop, now: u64) !void {
        const s = m.s;
        const app = &s.app;
        if (came(loop, m.slots.one) != 0) if (m.one.hear()) |w| {
            if (s.window == .walls) {
                s.for_lock = std.mem.eql(u8, w.page.slice(), "lock");
                s.stir();
            } else if (s.dialog == null) s.bring(w.page.slice());
            if (w.token.len > 0) try m.window.activate(w.token.slice());
        };
        if (came(loop, m.slots.store) != 0 and app.store.again()) {
            // The other window may have added one.
            s.pictures.ready = false;
            s.dress();
        }
        if (came(loop, m.slots.apps) != 0 and app.apps.stirred()) m.apps_at = now + 300 * ms;
        if (m.apps_at) |at| if (now >= at) {
            m.apps_at = null;
            app.apps.load();
            if (m.icons) |icons| icons.renew();
            s.defaults.stale();
            s.starts.ready = false;
            s.stir();
        } else loop.wakeAt(at);
        if (came(loop, m.slots.icons) != 0 and m.icons.?.take()) s.stir();
        if (came(loop, m.slots.clipboard) != 0) m.clipboard.step(now);
        if (m.late_fonts.count > 0) _ = m.late_fonts.reap();

        if (m.loud == null and (s.page == .sound or s.field.text().len > 0)) if (sound.Client.init(m.gpa, app.env, "sound") catch null) |c| {
            m.loud = c;
            app.sound.line = &m.loud.?;
            _ = try loop.add(c.fd, POLL.IN);
        };
        if (m.loud) |*l| {
            if (app.sound.take(now)) s.stir();
            app.sound.listen(s.page == .sound);
            loop.wakeAt(l.deadline());
        }
        if (m.bright == null and (s.page == .screen or s.field.text().len > 0)) if (lamp.Client.init(m.gpa, app.env, lamp.name) catch null) |c| {
            m.bright = c;
            s.lamps.line = &m.bright.?;
            _ = try loop.add(c.fd, POLL.IN);
        };
        if (m.bright) |*l| {
            if (s.lamps.take(now)) s.stir();
            s.lamps.look(if (s.page == .screen and s.active) s.visit else null);
            loop.wakeAt(l.deadline());
        }
        if (m.uses == null and s.page == .privacy) if (uses.Client.init(m.gpa, app.env, uses.name) catch null) |c| {
            m.uses = c;
            s.privacy.line = &m.uses.?;
            _ = try loop.add(c.fd, POLL.IN);
        };
        if (m.uses) |*l| {
            if (s.privacy.take(now)) s.stir();
            loop.wakeAt(l.deadline());
        }
        app.chimes.listen(app);
        loop.wakeAt(app.chimes.deadline(app));

        const open = s.online();
        const i = &app.internet;
        if (came(loop, m.slots.net) != 0) {
            net.drain(m.links);
            if (i.changed(open)) {
                if (open) s.next_net = .look;
                s.stir();
            }
        }
        i.step(app, now, open and !m.window.states.suspended);
        i.job.wait(loop);
        if (!m.window.states.suspended) loop.wakeAt(i.deadline(now, open));

        if (app.end.sleeps.step(m.gpa, app.env, app.live)) s.stir();
        app.end.sleeps.job.wait(loop);
        if (s.bus.step(came(loop, m.slots.bus), now)) s.stir();
        if (s.bus.trouble) |words| {
            s.bus.trouble = null;
            s.say("{s}", .{words});
        }
        try listen(loop, &m.slots.bus, if (s.bus.conn) |*c| c.fd else -1, if (s.bus.conn) |*c| c.pollEvents() else 0);
        loop.wakeAt(s.bus.deadline());

        if (s.accounts.step(came(loop, m.slots.accounts))) s.stir();
        if (s.accounts.trouble) |words| {
            s.accounts.trouble = null;
            s.say("{s}", .{words});
        }
        try listen(loop, &m.slots.accounts, if (s.accounts.conn) |*c| c.fd else -1, if (s.accounts.conn) |*c| c.pollEvents() else 0);

        const r = &s.privacy.rights;
        if (r.step(came(loop, m.slots.rights))) s.stir();
        if (r.trouble) |words| {
            r.trouble = null;
            s.say("{s}", .{words});
        }
        try listen(loop, &m.slots.rights, if (r.conn) |*c| c.fd else -1, if (r.conn) |*c| c.pollEvents() else 0);

        if (came(loop, m.slots.adding) != 0) if (s.pictures.news()) |got| s.added(&got);

        m.told(came(loop, m.slots.minute) != 0);
    }

    /// The time, for the small lock screens, and because all looks different by day and by night. `again`: a new
    /// minute began, or whatever is waited for.
    fn told(m: *Main, again: bool) void {
        const s = m.s;
        const app = &s.app;
        if (again) {
            m.every = -1;
            // This PC may be somewhere else now.
            clock.settle();
        }
        const was = app.now;
        app.now = clock.local(@intCast(@divFloor(sys.wallNs(), second)));
        if (app.now.hour != was.hour and s.choices().mode == .auto) s.dress();
        if (s.clocked and (app.now.minute != was.minute or app.now.hour != was.hour or s.choices().lock.seconds and app.now.second != was.second)) s.stir();
    }
    /// Asks to be told again, only as often as somebody can see it: with nothing to say about the time, never.
    fn listenTime(m: *Main) void {
        const s = m.s;
        // Hours don't begin at the same time everywhere, but always at a quarter.
        const every: i64 = if (s.clocked and !m.window.states.suspended) (if (s.choices().lock.seconds) 1 else 60) else if (s.choices().mode == .auto) 15 * 60 else 0;
        if (every == m.every) return;
        m.every = every;
        m.minute.arm(@intCast(@divFloor(sys.wallNs(), second)), every);
    }

    /// What the pages want of the window, and of the session's bus.
    fn asked(m: *Main, loop: *surface.Loop, now: u64) !void {
        const s = m.s;
        const a = s.asks;
        s.asks = .{ .close = a.close };
        if (a.minimize) try m.window.minimize();
        if (a.maximize) try m.window.setMaximized(!m.window.states.maximized);
        if (a.move) try m.window.move(m.seat.id, m.seat.lastSerial());
        if (a.walls) {
            if (m.display.activation == 0) m.openWalls("") else try m.window.requestToken(.{ .serial = m.seat.lastSerial(), .seat = m.seat.id }, app_id);
        }
        if (m.whole != (s.viewer != null)) {
            m.whole = s.viewer != null;
            try m.window.setFullscreen(m.whole);
        }
        if (s.screens.items.len > 0) if (s.screens.items[0].now) |mode| {
            s.dots = .{ @intCast(mode.width), @intCast(mode.height) };
        };
        if (a.again) {
            // The window program shows how a window opens: with this one.
            const size = m.window.size();
            m.hide();
            try m.show(if (m.window.states.maximized) m.room() else size);
        }
        if (a.note and !m.talk.send(m.env, now)) s.say("Couldn’t send the test notification. Try again.", .{});
        if (a.choose) try m.chooseFiles(.walls);
        if (a.face) try m.chooseFiles(.face);
        if (a.folder) try m.chooseFiles(.folder);
        const revents = came(loop, m.slots.talk);
        while (m.talk.step(m.env, if (m.talk.conn != null) revents else 0, now)) |n| switch (n) {
            .sent => |good| if (!good) s.say("Couldn’t send the test notification. Try again.", .{}) else if (s.choices().notify.quiet or pages.has(s.choices().notify.muted, app_id)) s.say("Banners are off. Open Notifications on the panel.", .{}),
            .chosen => if (m.talk.picked.items.len > 0 and m.talk.what == .folder) {
                const folder = m.talk.picked.items[0];
                m.talk.picked.clearAndFree(m.gpa);
                s.turnFrom(folder.slice());
            } else if (m.talk.picked.items.len > 0) {
                const face = m.talk.what == .face;
                const n_ = if (face) 1 else m.talk.picked.items.len;
                if (face) s.pictures.addFace(m.talk.picked.items[0]) else s.pictures.add(m.talk.picked.items);
                m.talk.picked.clearAndFree(m.gpa);
                // Until they are there.
                if (n_ == 1) s.sayFor(600, "Adding image…", .{}) else s.sayFor(600, "Adding {d} images…", .{n_});
            },
            .unable => s.say("Couldn’t open the file chooser. Try again.", .{}),
        };
        try listen(loop, &m.slots.talk, if (m.talk.conn) |*c| c.fd else -1, if (m.talk.conn) |*c| c.pollEvents() else 0);
        try listen(loop, &m.slots.adding, s.pictures.fd(), POLL.IN);
        try listen(loop, &m.slots.making, s.pictures.makingFd(), POLL.IN);
        m.talk.job.wait(loop);
        loop.wakeAt(m.talk.deadline());

        // Where a short word is written down it has to stay short.
        const all = if (s.dialog) |*d| d.what == .keys else s.editing != null and s.editing.?.what == .short;
        if (all and m.all_keys != 0 and m.all_keys_on == 0) {
            m.all_keys_on = try wire.zwp_keyboard_shortcuts_inhibit_manager_v1.inhibit_shortcuts(&m.display.conn, m.all_keys, m.window.surface.id, m.seat.id);
        } else if (!all) try m.letKeys();
    }
    fn letKeys(m: *Main) !void {
        if (m.all_keys_on == 0) return;
        try wire.zwp_keyboard_shortcuts_inhibitor_v1.destroy(&m.display.conn, m.all_keys_on);
        m.all_keys_on = 0;
    }

    // ── the window ───────────────────────────────────────────────────────────────────────────

    /// How large it opens: as designed, or as the smallest display has room for beside the panel.
    fn room(m: *Main) [2]u32 {
        if (m.s.window == .walls) {
            // Room for many pictures, but the desktop is still seen round it.
            var size = book.largest;
            for (m.display.outputs()) |*o| {
                if (o.width > 0) size[0] = @min(size[0], @as(u32, @intCast(o.width)) * 92 / 100);
                if (o.height > 0) size[1] = @min(size[1], @as(u32, @intCast(o.height)) * 86 / 100);
            }
            return .{ @max(size[0], book.min_size[0]), @max(size[1], book.min_size[1]) };
        }
        var size = view.start_size;
        for (m.display.outputs()) |*o| {
            if (o.width > 0) size[0] = @min(size[0], @as(u32, @intCast(o.width)) -| 40);
            if (o.height > 0) size[1] = @min(size[1], @as(u32, @intCast(o.height)) -| 100);
        }
        return .{ @max(size[0], view.min_size[0]), @max(size[1], view.min_size[1]) };
    }
    fn show(m: *Main, size: [2]u32) !void {
        const walls = m.s.window == .walls;
        try m.window.init(m.display, .{
            .title = if (walls) "Wallpapers" else "Settings",
            .app_id = app_id,
            .size = size,
            .min_size = if (walls) book.min_size else view.min_size,
            // It gets higher, never wider.
            .max_size = if (walls) .{ 0, 0 } else .{ view.start_size[0], 0 },
            .decorations = .client,
            .surface = .{ .format = .argb8888 },
        });
        m.chrome = own;
        m.built = .{ 0, 0, 0 };
        m.edge = 0;
        m.ui.invalidate();
    }
    fn hide(m: *Main) void {
        m.letKeys() catch {};
        m.unname() catch {};
        m.wants_files = null;
        m.window.deinit();
    }

    fn build(m: *Main, size: [2]u32, scale: draw.Scale, now: u64) !void {
        m.ui.setMotion(m.s.choices().motion > 0);
        for (0..m.ui.buildLimit()) |_| {
            m.seen = m.s.app.version;
            m.ui.beginFrame(.{ .size = size, .scale = scale, .now = now });
            view.build(&m.ui, m.s);
            const out = m.ui.endFrame() catch |err| {
                if (err == error.DuplicateId) std.log.err("two things have the id of \"{s}\"", .{m.ui.duplicate()});
                return err;
            };
            m.window.surface.damageChange(&out.change, m.chrome.edges(&m.window));
            if (!m.ui.needs) break;
        }
    }

    /// What the next picture is drawn into. A new size needs a file of its own from Linux, which may
    /// have none to spare: the last picture stays, and it tries again.
    fn begin(window: *surface.Toplevel, loop: *surface.Loop, now: u64) !?surface.Frame {
        return window.begin() catch |e| switch (e) {
            error.Failed, error.WouldBlock, error.Interrupted => {
                loop.wakeAt(now + second / 2);
                return null;
            },
            else => return e,
        };
    }
};

/// For programs that show them (the app Tips). No window.
fn sayShortcuts(gpa: std.mem.Allocator, env: sys.Environ) !void {
    var store: @import("prefs.zig").Store = .init(gpa, env);
    defer store.deinit();
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    var out: std.Io.Writer.Allocating = .init(arena.allocator());
    try @import("settings/keylist.zig").write(&out.writer, arena.allocator(), &store.now);
    try sys.writeAll(1, out.written());
}

pub fn main(init: std.process.Init.Minimal) !void {
    const gpa = std.heap.c_allocator;
    const env: sys.Environ = .of(init.environ);
    var words = init.args.iterate();
    _ = words.skip();
    var walls = false;
    // Whose wallpaper it is for.
    var whom: []const u8 = "";
    // What it shows at first: a page, or a question on one.
    var to: []const u8 = "";
    if (words.next()) |w| if (std.mem.eql(u8, w, "walls")) {
        walls = true;
        whom = words.next() orelse "desktop";
    } else if (std.mem.eql(u8, w, "--shortcuts")) {
        return sayShortcuts(gpa, env);
    } else {
        to = w;
        if (!std.mem.eql(u8, w, "password") and things.placeOf(w) == null) {
            try sys.writeAll(2, "usage: ryo-settings [page]\n       ryo-settings --shortcuts   every shortcut of the desktop, one in each line\npages: walls password");
            for (std.enums.values(pages.Page)) |q| {
                try sys.writeAll(2, " ");
                try sys.writeAll(2, @tagName(q));
            }
            try sys.writeAll(2, "\n");
            std.process.exit(2);
        }
    };

    var one = switch (one_mod.One.start(env, if (walls) "-walls" else "", &.{ .page = .of(if (walls) whom else to), .token = .of(env.get("XDG_ACTIVATION_TOKEN") orelse "") })) {
        .told => return,
        .first => |o| o,
    };
    defer one.deinit();

    var display: surface.Display = undefined;
    try display.init(env);
    defer display.deinit();
    var seat: input.Seat = undefined;
    try seat.init(&display.conn, &display.globals, .{ .keymap = .on_focus });
    defer seat.deinit();

    var fonts: text.Fonts = .{};
    var cache: text.GlyphCache = try .init(gpa, .{});
    defer cache.deinit();
    const s = try gpa.create(Settings);
    defer gpa.destroy(s);
    try s.init(gpa, env);
    s.app.askForLayout();
    defer s.deinit();
    s.app.live = true;
    const loaded = try fonts_mod.desktop(&fonts, env, &s.choices().text);
    fonts.emoji = text.desktop.emoji(env);
    if (walls) {
        s.window = .walls;
        s.for_lock = std.mem.eql(u8, whom, "lock");
        s.columns = 1;
        s.pictures.sweep();
        // What is chosen is in sight.
        s.reveal = true;
        s.focus = .{ .what = .wall, .n = @import("kit.zig").hash(s.wallNow()) };
    }
    s.app.time = sys.monoNs();
    var icons: ?Icons = Icons.init(gpa, env) catch null;
    defer if (icons) |*i| i.deinit();
    if (icons) |*i| s.app.wear(i);
    s.bus.start(env);
    _ = s.app.internet.net.look();

    var m: Main = .{
        .gpa = gpa,
        .env = env,
        .display = &display,
        .seat = &seat,
        .ui = .init(gpa, .{ .fonts = &fonts, .theme = &zui.ui.Theme.dark }),
        .renderer = .{ .fonts = &fonts, .cache = &cache },
        .s = s,
        .icons = if (icons) |*i| i else null,
        .talk = .init(gpa),
        .one = one,
        .clipboard = try .init(gpa, &display.conn, &display.globals, seat.id),
        .late_fonts = loaded.late,
        .fonts = &fonts,
        .loaded = .of(&s.choices().text),
        .cache = &cache,
        .shows = try display.bindRange(wire.ryo_display_v1, 1, 1) orelse 0,
        .all_keys = try display.bindRange(wire.zwp_keyboard_shortcuts_inhibit_manager_v1, 1, 1) orelse 0,
        .exporter = try display.bindRange(wire.zxdg_exporter_v2, 1, 1) orelse 0,
    };
    defer m.ui.deinit();
    defer m.clipboard.deinit();
    defer m.dropPaste();
    defer m.talk.deinit();
    defer if (m.links >= 0) sys.close(m.links);
    defer if (m.loud) |*l| {
        s.app.sound.line = null;
        l.deinit();
    };
    defer if (m.bright) |*l| {
        s.lamps.line = null;
        l.deinit();
    };
    for (display.globals.list[0..display.globals.count]) |*g| if (std.mem.eql(u8, g.interface(), p.wl_output.name)) try m.plug(g.name, g.version);
    const asked_for: ?pages.Page = if (std.mem.eql(u8, to, "password")) .users else std.meta.stringToEnum(pages.Page, to);
    if (asked_for) |q| {
        s.page = q;
        s.trail[0] = q;
    }
    s.go(s.page);
    s.bring(to);
    try m.show(m.room());
    defer m.hide();

    var loop: surface.Loop = .init(&display.conn);
    m.slots.clipboard = try loop.add(m.clipboard.fd, POLL.IN);
    if (net.watch()) |fd| {
        m.links = fd;
        m.slots.net = try loop.add(fd, POLL.IN);
    } else |_| {}
    m.minute = .init();
    defer m.minute.deinit();
    if (m.minute.fd >= 0) m.slots.minute = try loop.add(m.minute.fd, POLL.IN);
    if (one.fd >= 0) m.slots.one = try loop.add(one.fd, POLL.IN);
    if (s.app.store.fd >= 0) m.slots.store = try loop.add(s.app.store.fd, POLL.IN);
    if (s.app.apps.fd >= 0) m.slots.apps = try loop.add(s.app.apps.fd, POLL.IN);
    if (icons) |*i| m.slots.icons = try loop.add(i.fd(), POLL.IN);
    try loop.run(&m);
    // A display that is only tried out doesn't stay.
    if (s.choices().trial != null) s.answer(false);
}

test {
    _ = state;
    _ = pages;
    _ = view;
    _ = hands;
    _ = pictures;
    _ = one_mod;
    _ = @import("settings/search.zig");
    _ = @import("settings/keylist.zig");
    _ = @import("settings/fonts.zig");
    _ = @import("settings/families.zig");
    _ = @import("settings/sites.zig");
    _ = @import("settings/pal.zig");
    _ = @import("settings/files.zig");
    _ = @import("settings/pc.zig");
    _ = @import("settings/bus.zig");
    _ = @import("settings/accounts.zig");
    _ = @import("settings/rights.zig");
    _ = @import("settings/privacy.zig");
    _ = @import("settings/change.zig");
    _ = @import("settings/talk.zig");
    _ = @import("settings/screens.zig");
    _ = @import("settings/scenes.zig");
    _ = @import("settings/tests.zig");
}
