//! The panel of RyOS, first design: the bar, the launcher and all else that opens from it. The window
//! program (ryo-cage --panel) starts it, and tells it of windows and keys.

const std = @import("std");
const zui = @import("zui");
const look = @import("look.zig");
const clock = @import("clock.zig");
const Timer = @import("timer.zig").Timer;
const wire = @import("desk");
const desk = @import("desk.zig");
const lamp = @import("lamp");
const hands = @import("hands.zig");
const view_mod = @import("view.zig");
const hold = @import("hold.zig");
const app_mod = @import("app.zig");
const fonts_mod = @import("fonts.zig");
const outside = @import("outside.zig");
const qt = @import("qt.zig");
const looks = @import("looks_portal.zig");
const sheet_mod = @import("sheet.zig");
const Icons = @import("pictures").icons.Icons;
const gpu = @import("gpu.zig");
const Stats = @import("stats.zig").Stats;
const Admin = @import("admin.zig").Admin;
const Job = @import("job.zig").Job;
const Agent = @import("polkit.zig").Agent;
const Scopes = @import("scopes.zig").Scopes;
const net = @import("net.zig");
const sound = @import("sound");
const tray = @import("tray");
const Bus = @import("session.zig").Bus;
const mail = @import("mail.zig");
const Tickets = @import("notify_ticket.zig").Tickets;
const Copies = @import("clip.zig").Client;
const Teller = @import("waiting.zig").Teller;
const shared = @import("lock/shared.zig");
const Carry = @import("carry.zig").Carry;
const PowerBus = @import("settings/bus.zig").Bus;

const App = app_mod.App;
const Sheet = sheet_mod.Sheet;
const Kind = sheet_mod.Kind;
const surface = zui.surface;
const input = zui.input;
const runner = zui.runner;
const text = zui.text;
const sys = zui.os.sys;
const POLL = std.os.linux.POLL;

/// Less memory in every thread (see `zui.os.signal_stack_size`).
pub const std_options: std.Options = .{ .enable_segfault_handler = false, .allow_stack_tracing = false, .signal_stack_size = zui.os.signal_stack_size };

/// The most of a paste that is looked at.
const most_pasted = 1 << 16;
const second = std.time.ns_per_s;

const Main = struct {
    gpa: std.mem.Allocator,
    display: *surface.Display,
    seat: *input.Seat,
    app: *App,
    renderer: text.Renderer,
    frosts: u32,
    sheets: std.enums.EnumArray(Kind, ?*Sheet) = .initFill(null),
    clipboard: input.Clipboard,
    pasted: ?input.clipboard.Reading = null,
    paste_slot: ?usize = null,
    /// Files on their way to the panel, or from it.
    carry: Carry = undefined,
    carry_slot: ?usize = null,
    /// The last press of the left button, which the desktop wants to know of.
    pressed: u32 = 0,
    stats: *Stats,
    admin: *Admin,
    agent: *Agent,
    /// What GTK was told last.
    dressed: ?outside.Dress = null,
    /// And how all looked when it was written down for Qt.
    painted: ?looks.Look = null,
    remembers: bool = true,
    scopes: *Scopes,
    bus: *Bus,
    waiting: *Teller,
    shared: shared.Teller = .{},
    tickets: *Tickets,
    slots: struct { store: ?usize = null, apps: ?usize = null, icons: ?usize = null, clipboard: usize = 0, stats: usize = 0, admin: ?usize = null, agent: [2]?usize = .{ null, null }, bus: ?usize = null, net: ?usize = null, usb: ?usize = null, ping: ?usize = null, session: ?usize = null, helpers: ?usize = null, end: ?usize = null } = .{},
    /// The threads for pictures and for the clipboard, and the parts, in one place: the loop has only so many.
    /// -1: none.
    helpers: sys.fd_t = -1,
    pictures: bool = false,
    /// Where the kernel says that the connection changed, or -1.
    links: sys.fd_t = -1,
    /// The kernel's news of what is plugged in.
    usb: sys.fd_t = -1,
    /// A key for sound or light that is held: which one, and when it counts again.
    held: ?struct { key: desk.Press, at: u64 } = null,
    /// How bright the displays are. Only while somebody uses the keys for that.
    lamps: ?lamp.Client = null,
    late_fonts: text.desktop.Late,
    fonts: *text.Fonts,
    loaded: fonts_mod.Loaded,
    cache: *text.GlyphCache,
    /// The next whole second.
    tick: u64 = 0,
    /// Files of apps come one after the other while something is being installed.
    apps_at: ?u64 = null,
    minute: u8 = 99,
    moved: clock.Moved = .{},
    cursor: input.cursor.Shape = .default,
    /// What waits until the desktop's services are there: the apps that open at login, and a command.
    coming: ?struct { apps: bool, after: ?[*:0]const u8 } = null,
    command: Job = .{},

    /// An app that asked for them before would bring up the portal without us, and would be told nothing of how all looks.
    fn come(m: *Main) void {
        const c = m.coming orelse return;
        if (!m.bus.ready()) return;
        m.coming = null;
        const app = m.app;
        if (c.apps) _ = @import("apps").begin(m.gpa, app.env, app);
        if (c.after) |words| if (!m.command.start(app.env, &.{ "/bin/sh", "-c", words }, "")) std.log.warn("can't start \"{s}\"", .{words});
    }

    pub fn handle(m: *Main, msg: zui.wl.Message) !void {
        const app = m.app;
        // The last turn may be long ago, and what a key shows is timed from now.
        app.time = sys.monoNs();
        if (try app.desk.handle(msg)) |news| {
            switch (news) {
                .changed => {
                    app.notes.looked(app);
                    app.stir();
                },
                .elsewhere => app.close(),
                .clipboard => |fd| app.clip.line.?.bring(fd),
                .woke => {
                    _ = app.internet.net.look();
                    m.minute = 99;
                    m.ticked(app.time);
                },
                .key => |k| if (!k.down) {
                    if (m.held) |h| if (h.key == .louder or h.key == .quieter) app.sound.tap.end();
                    m.held = null;
                } else switch (k.press) {
                    .louder, .quieter, .brighter, .darker => {
                        m.notch(k.press);
                        m.held = .{ .key = k.press, .at = sys.monoNs() + 250 * std.time.ns_per_ms };
                    },
                    .mute => app.mute(),
                    .mute_mic => app.muteMic(true),
                    .news => app.toggle(.bell, app.bar.bell),
                    .launcher => app.toggle(.launcher, app.bar.start),
                    .settings => app.settings(null),
                    .clipboard => app.toggle(.clipboard, app.bar.clip),
                    .search => {
                        app.close();
                        app.run(&.{"scout"});
                    },
                    .files => app.startFor(.files),
                    .browser => app.startFor(.web),
                    .terminal => app.startFor(.term),
                    else => {},
                },
            }
            return;
        }
        if (m.frosts != 0 and msg.id == m.frosts) {
            switch (try msg.decode(wire.ryo_frost_manager_v1)) {
                .can => |e| app.soft = e.on != 0,
            }
            return app.stir();
        }
        _ = try m.display.handle(msg);
        for (std.enums.values(Kind)) |k| if (m.sheets.get(k)) |s| {
            _ = try s.layer.handle(msg);
        };
        try m.tickets.handle(msg);
        if (try m.seat.handle(msg)) |event| try m.take(event);
        try m.clipboard.handle(msg);
        if (m.clipboard.takeDrag()) |e| try m.carry.carried(app, e, if (e == .over) m.kindOf(e.over.surface) else null);
        if (m.clipboard.takeIncoming()) |e| try m.carry.visited(app, e, if (e == .over) m.kindOf(e.over.surface) else null);
    }

    fn take(m: *Main, given: input.Event) !void {
        const app = m.app;
        var event = given;
        const at = runner.stamp(event, sys.monoNs());
        if (event == .key) return m.key(&event.key);
        if (event == .pointer) {
            const f = &event.pointer;
            for (f.buttons()) |b| if (b.pressed and b.code == left_button) {
                m.pressed = b.serial;
            };
            m.carry.point(app, f);
            hands.point(app, m.kindOf(f.surface), f.x, f.y);
            for (f.buttons()) |b| if (b.pressed) if (m.kindOf(f.surface)) |k| {
                if (b.code == right_button) hands.secondary(app, k, b.x, b.y);
                if (b.code == middle_button) hands.middle(app, k, b.x, b.y);
                if (b.code == left_button and hands.primary(app, k)) return;
            };
            if (f.scroll.dy != 0 or f.scroll.steps120[1] != 0) if (m.kindOf(f.surface)) |k| hands.wheel(app, k, f.x, f.scroll.steps120[1], f.scroll.dy);
        }
        for (std.enums.values(Kind)) |k| if (m.sheets.get(k)) |s| {
            var buf: [runner.max_events]zui.ui.Event = undefined;
            for (runner.translate(event, s.id(), &buf)) |e| _ = s.ui.inputAt(e, at);
        };
        if (event == .pointer) {
            const want: input.cursor.Shape = if (app.held != null) .grabbing else .default;
            if (event.pointer.entered or want != m.cursor) {
                m.cursor = want;
                _ = try m.seat.setCursor(want);
            }
        }
    }

    const left_button = 0x110;
    const right_button = 0x111;
    const middle_button = 0x112;

    fn kindOf(m: *Main, id: u32) ?Kind {
        for (std.enums.values(Kind)) |k| if (m.sheets.get(k)) |s| if (s.id() == id) return k;
        return null;
    }

    fn key(m: *Main, k: *const input.KeyEvent) void {
        switch (hands.key(m.app, k)) {
            .nothing => {},
            .paste => m.paste(),
            .copy, .cut => |what| {
                const f = m.app.field() orelse return;
                m.clipboard.copy(.{ .text = f.picked() }, m.seat.lastSerial()) catch return;
                if (what == .copy) return;
                f.put(m.gpa, "");
                m.app.typed();
            },
        }
    }

    fn paste(m: *Main) void {
        m.dropPaste();
        switch (m.clipboard.paste(.text, most_pasted) catch .none) {
            .none => {},
            .now => |s| {
                defer m.gpa.free(s);
                m.pastedText(s);
            },
            .reading => |r| m.pasted = r,
        }
    }
    fn pastedText(m: *Main, s: []const u8) void {
        if (m.app.ask) |a| {
            a.add(std.mem.trim(u8, s, "\r\n"));
            return m.app.stir();
        }
        const f = m.app.field() orelse return;
        f.paste(m.gpa, s);
        m.app.typed();
    }
    fn dropPaste(m: *Main) void {
        if (m.pasted) |*r| r.deinit();
        m.pasted = null;
    }
    /// Takes what has come of it, and has the loop wait for the rest.
    fn pasting(m: *Main, loop: *surface.Loop, now: u64) !void {
        if (m.paste_slot) |i| loop.remove(i);
        m.paste_slot = null;
        const r = if (m.pasted) |*r| r else return;
        if (r.step(now)) |whole| {
            if (!whole) {
                m.paste_slot = try loop.add(r.fd, POLL.IN);
                return loop.wakeAt(r.until);
            }
            m.pastedText(r.got.items);
        } else |_| {}
        m.dropPaste();
    }

    fn came(loop: *surface.Loop, slot: ?usize) bool {
        return loop.ready(slot orelse return false) != 0;
    }

    /// One step of a key that can be held.
    fn notch(m: *Main, k: desk.Press) void {
        switch (k) {
            .louder, .quieter => m.app.louder(if (k == .louder) 5 else -5),
            .brighter, .darker => m.app.brighter(k == .brighter),
            else => {},
        }
    }

    /// Asks how bright the displays are from the first press on, and stops when the keys have rested for a while.
    fn lights(m: *Main, loop: *surface.Loop, now: u64) !void {
        const l = &m.app.lights;
        if (!l.wanted(now)) {
            if (m.lamps) |*c| {
                l.* = .{};
                c.deinit();
                m.lamps = null;
            }
            return;
        }
        if (m.lamps == null) {
            // Without it no display can be changed, which is said at once.
            m.lamps = lamp.Client.init(m.gpa, m.app.env, lamp.name) catch {
                l.patience = 0;
                m.app.lit();
                return loop.wakeAt(l.deadline());
            };
            l.lamps.line = &m.lamps.?;
            try m.hear(m.lamps.?.fd);
        }
        _ = l.lamps.take(now);
        m.app.lit();
        loop.wakeAt(m.lamps.?.deadline());
        loop.wakeAt(l.deadline());
    }

    pub fn update(m: *Main, loop: *surface.Loop) !void {
        const app = m.app;
        const now = sys.monoNs();
        app.time = now;
        // Nothing is being drawn here, so what was in the last pictures can go.
        app.notes.bury();
        app.tray.bury();
        app.clip.bury();
        app.pictures.bury();
        if (app.pictures.went) {
            app.pictures.went = false;
            app.stir();
        }
        if (m.held) |*h| {
            if (now >= h.at) {
                m.notch(h.key);
                h.at = now + 60 * std.time.ns_per_ms;
            }
            loop.wakeAt(h.at);
        }
        try m.lights(loop, now);
        if (app.quick.until > now) loop.wakeAt(app.quick.until);
        if (app.dock.step(app)) |at| loop.wakeAt(at);
        if (@import("hold.zig").step(app)) |at| loop.wakeAt(at);
        if (@import("menu.zig").step(app)) |at| loop.wakeAt(at);
        // The session ends: what isn't on the disk yet is written on the way out.
        if (came(loop, m.slots.end)) return loop.stop();
        if (app.sound.line) |l| {
            if (app.sound.take(now)) app.stir();
            loop.wakeAt(l.deadline());
        }
        if (app.energy.bus) |b| if (b.conn) |*c| {
            // What waits to go out goes with the next event: these are a few short words.
            const events = (c.pollEvents() & POLL.OUT) | if (came(loop, m.slots.helpers)) @as(i16, POLL.IN) else 0;
            if (b.step(events, now)) app.stir();
        };
        app.chimes.listen(app);
        loop.wakeAt(app.chimes.deadline(app));
        app.mail.take(app);
        loop.wakeAt(app.mail.deadline());
        app.clip.take(app);
        loop.wakeAt(app.clip.deadline());
        app.tray.take(app);
        loop.wakeAt(app.tray.deadline());
        m.connected(loop, now);
        if (came(loop, m.slots.usb)) app.plugged.heard(m.usb, now);
        if (app.plugged.step(app)) |at| loop.wakeAt(at);
        if (came(loop, m.slots.store) and app.store.again()) m.chosen();
        if (came(loop, m.slots.apps) and app.apps.stirred()) m.apps_at = now + 300 * std.time.ns_per_ms;
        if (m.apps_at) |at| if (now >= at) {
            m.apps_at = null;
            app.apps.load();
            if (app.icons) |icons| icons.renew();
            app.desk.given.clear();
            app.launcher.search(app);
        } else loop.wakeAt(at);
        if (came(loop, m.slots.icons) and app.icons.?.take()) app.stir();
        app.giveIcons();
        if (came(loop, m.slots.helpers)) {
            if (m.moved.take()) {
                m.minute = 99;
                m.tick = now;
                app.stir();
            }
            if (app.pictures.take()) app.stir();
            app.trail.heard(now);
        }
        if (app.trail.at) |at| if (now >= at) app.follow() else loop.wakeAt(at);
        if (app.asking()) |at| loop.wakeAt(at);
        app.end.wait(loop);
        // The portal tells Qt's programs to look again: what they find has to be there before.
        m.dressOthers();
        m.bus.step(app, loop, &m.slots.session);
        m.come();
        if (m.command.step(m.gpa) == false) std.log.warn("what was to follow the start of the panel failed", .{});
        m.command.wait(loop);
        if (app.notes.step(app)) |at| loop.wakeAt(at);
        if (app.away or came(loop, m.slots.helpers)) m.waiting.step(app);
        const counted = came(loop, m.slots.stats);
        if (counted) {
            app.memory.more = m.stats.take();
            if (app.open == .memory) app.stir();
        }
        app.memory.card.step(app, counted);
        if (app.calendar.step(app.gpa, app.env, app.live, app.timer.busy())) {
            app.timer.fresh = true;
            app.stir();
        }
        if (app.timer.step(app)) m.tick = now;
        {
            var other = false;
            if (app.agenda.step(app, now, &other)) |at| loop.wakeAt(at);
            if (other) app.stir();
        }
        app.agenda.job.wait(loop);
        app.agenda.deed.wait(loop);
        app.calendar.job.wait(loop);
        app.timer.job.wait(loop);
        // The login screen shows the new one too.
        if (app.turns.step(app)) m.share();
        app.turns.job.wait(loop);
        if (came(loop, m.slots.clipboard)) m.clipboard.step(now);
        try m.admin.step(app, loop, &m.slots.admin);
        m.agent.step(app, loop, &m.slots.agent);
        m.scopes.step(app, loop, &m.slots.bus);
        if (m.late_fonts.count > 0) _ = m.late_fonts.reap();
        while (m.seat.repeat(now)) |event| try m.take(event);
        try m.pasting(loop, now);
        // Sooner, if something was opened that moves with the seconds.
        if (now >= m.tick or now + beat(app) < m.tick) m.ticked(now);
        loop.wakeAt(m.tick);
        app.reap();
        if (app.running.next(now)) |at| loop.wakeAt(at);

        m.stats.want(app.open == .memory or app.memory.card.asks(app));
        const before = app.version;
        _ = try m.arrange();
        for (std.enums.values(Kind)) |k| if (m.sheets.get(k)) |s| try s.step(app, &m.display.conn, &m.renderer, loop, now);
        if (app.copy) |*c| {
            m.clipboard.copy(.{ .text = c.slice() }, m.seat.lastSerial()) catch {};
            app.copy = null;
        }
        if (m.carry_slot) |i| loop.remove(i);
        m.carry_slot = null;
        if (try m.carry.step(app, now)) |w| {
            m.carry_slot = try loop.add(w.fd, POLL.IN);
            loop.wakeAt(w.until);
        }
        if (app.pulled) |id| {
            app.pulled = null;
            if (m.sheets.get(if (app.docked()) .dock else .bar)) |s| {
                // The button comes up somewhere else.
                _ = s.ui.inputAt(.pointer_cancel, now);
                const side = if (app.docked()) app.dock.shape.icon else @min(@as(f32, @floatFromInt(app.choices().panel.icons)), app.high() - 8);
                try m.carry.pull(app, id.slice(), &s.layer.surface, m.pressed, side);
                app.stir();
            }
        }
        // What a view did may open or close something: at once, not with the next event.
        if (try m.arrange()) for (std.enums.values(Kind)) |k| if (m.sheets.get(k)) |s| try s.step(app, &m.display.conn, &m.renderer, loop, now);
        for (std.enums.values(Kind)) |k| if (m.sheets.get(k)) |s| if (s.version != app.version and !s.layer.surface.waiting()) loop.wakeAt(now);
        // A view may have begun something that is to be waited for from now on.
        if (app.version != before) loop.wakeAt(now);
        // What was pressed goes out now.
        if (m.bus.due()) |at| loop.wakeAt(at);
        loop.wakeAt(app.mail.due(app));
        loop.wakeAt(app.tray.due(app));
        m.bus.flush();
        for (std.enums.values(Kind)) |k| if (view_mod.deckOf(k)) |i| if (m.sheets.get(k)) |s| try s.keys(app.notes.typing == i);
        // Its thread begins with the first picture.
        if (!m.pictures and app.pictures.fd() >= 0) {
            m.pictures = true;
            try m.hear(app.pictures.fd());
        }
        loop.wakeAt(m.seat.deadline());
    }

    /// Waits for one more helper too.
    fn hear(m: *Main, fd: sys.fd_t) !void {
        var event: std.os.linux.epoll_event = .{ .events = std.os.linux.EPOLL.IN, .data = .{ .fd = fd } };
        _ = try sys.check(std.os.linux.epoll_ctl(m.helpers, std.os.linux.EPOLL.CTL_ADD, fd, &event));
    }

    /// The internet: news of it, and what is asked while its window is open.
    fn connected(m: *Main, loop: *surface.Loop, now: u64) void {
        const app = m.app;
        const i = &app.internet;
        const open = app.open == .internet;
        if (came(loop, m.slots.net)) {
            net.drain(m.links);
            if (i.changed(open)) app.stir();
        }
        if (came(loop, m.slots.ping)) i.ping.hear(now);
        i.step(app, now, open);
        i.job.wait(loop);
        i.trial_job.wait(loop);
        if (m.slots.ping) |s| loop.remove(s);
        m.slots.ping = if (i.ping.fd >= 0) loop.add(i.ping.fd, POLL.IN) catch null else null;
        if (i.deadline(now, open)) |at| loop.wakeAt(at);
    }

    /// The settings are others now.
    fn chosen(m: *Main) void {
        const app = m.app;
        app.dress();
        app.clip.agree(app);
        if (app.desk.count != app.choices().desks()) app.desk.setCount(app.choices().desks());
        const t = &app.choices().text;
        const want: fonts_mod.Loaded = .of(t);
        if (!std.meta.eql(want, m.loaded)) {
            m.loaded = want;
            if (fonts_mod.exchange(m.fonts, m.cache, app.env, t, fonts_mod.desktop)) |late| m.late_fonts = late;
            for (std.enums.values(Kind)) |k| if (m.sheets.get(k)) |s| s.ui.invalidate();
        }
        m.tellOthers();
        m.share();
    }
    /// The login screen.
    fn share(m: *Main) void {
        var size: [2]u32 = .{ 0, 0 };
        for (m.display.outputs()) |*o| {
            const s: [2]u32 = .{ @intCast(@max(0, o.mode[0])), @intCast(@max(0, o.mode[1])) };
            if (@as(u64, s[0]) * s[1] > @as(u64, size[0]) * size[1]) size = s;
        }
        if (size[0] > 0 and size[0] <= 8192 and size[1] <= 8192) m.shared.tell(m.gpa, m.app.env, shared.place, m.app.choices(), size);
    }
    /// Programs that aren't ours.
    fn tellOthers(m: *Main) void {
        if (outside.tell(m.app.env, &m.app.choices().text)) |pid| m.app.started(pid, "gsettings");
    }

    /// Light or dark, which may come with the hour, and the pointer.
    fn dressOthers(m: *Main) void {
        const all: looks.Look = .of(m.app);
        const remembers = m.app.choices().recent;
        if (m.painted == null or !std.meta.eql(m.painted.?, all) or m.remembers != remembers) {
            m.remembers = remembers;
            m.painted = all;
            qt.dress(m.app.env, .{ .light = m.app.pal.light, .accent = m.app.choices().accent, .text = &m.app.choices().text, .recent = remembers });
        }
        const as: outside.Dress = .{ .light = m.app.pal.light, .pointer = m.app.choices().mouse.pointer, .icons = qt.iconsOf(m.app.choices().accent), .recent = remembers, .twelve = m.app.choices().panel.twelve };
        if (m.dressed) |was| if (std.meta.eql(was, as)) return;
        m.dressed = as;
        if (outside.dress(m.app.env, as)) |pid| m.app.started(pid, "gsettings");
    }

    /// How often the time and the memory are looked at. What is always shown moves with every second. Whether it runs
    /// low is asked less often.
    fn beat(app: *const App) u64 {
        const c = &app.choices().panel;
        const watch = c.memory_when;
        if (c.seconds or watch == .always or app.memory.low and watch == .low or app.open == .memory or app.open == .internet or app.open == .calendar or app.open == .timer) return second;
        return if (watch == .low) 10 * second else 60 * second;
    }

    /// A second went by, or longer if nobody could see the seconds.
    fn ticked(m: *Main, now: u64) void {
        const app = m.app;
        const wall = sys.wallNs();
        const c = app.choices().panel;
        const watch = c.memory_when;
        const step = beat(app);
        const w: u64 = @intCast(@max(0, wall));
        m.tick = now + step - w % step;
        app.now = clock.local(@intCast(w / second));
        app.wall = @intCast(w / second);
        app.wall_ms = @intCast(w / std.time.ns_per_ms);
        const other = app.now.minute != m.minute;
        if (other) {
            m.minute = app.now.minute;
            clock.settle();
            app.now = clock.local(@intCast(w / second));
            if (app.choices().mode == .auto) app.dress();
        }
        // Its minutes aren't those of the clock.
        if (Timer.next(app)) |ms| m.tick = @min(m.tick, now + @as(u64, @intCast(ms)) * std.time.ns_per_ms);
        const timer = app.timer.other(app);
        app.timer.over(app);
        app.agenda.ticked(app);
        const was = app.memory.low;
        if (watch != .never or app.open == .memory) {
            var buf: [4096]u8 = undefined;
            if (sys.open("/proc/meminfo", .{ .ACCMODE = .RDONLY, .CLOEXEC = true }, 0)) |fd| {
                defer sys.close(fd);
                app.memory.second(buf[0 .. sys.read(fd, &buf) catch 0]);
                // The picture of the last minute begins when somebody looks.
                if (step != second) app.memory.began = false;
            } else |_| {}
        }
        if (!app.internet.testing()) {
            app.internet.net.count(now);
            app.internet.ping.ask(now);
        }
        // Whether it runs low is asked in between, and mostly there is nothing new to see.
        if (step != 10 * second or other or timer or app.memory.low != was) app.stir();
    }

    // ── the surfaces ─────────────────────────────────────────────────────────────────────────

    /// The surfaces that should be there. True: some came or went.
    fn arrange(m: *Main) !bool {
        const app = m.app;
        for (m.display.outputs()) |*o| if (o.width > 0) {
            const size: [2]f32 = .{ @floatFromInt(o.width), @floatFromInt(o.height) };
            if (!std.meta.eql(size, app.screen)) {
                app.screen = size;
                app.close();
                m.share();
            }
            break;
        };
        if (m.sheets.get(.bar)) |s| {
            const scale = s.layer.surface.wanted().factor();
            if (scale != app.scale) {
                app.scale = scale;
                app.stir();
            }
        }
        var any = false;
        for (std.enums.values(Kind)) |k| {
            const w = view_mod.wanted(app, m.renderer.fonts, k);
            const have = m.sheets.get(k);
            if (have) |s| if (w == null or w.?.what != s.what or s.layer.closed) {
                s.deinit(m.display);
                m.gpa.destroy(s);
                m.sheets.set(k, null);
                hold.gone(app, k);
                any = true;
            };
            const q = w orelse continue;
            if (m.sheets.get(k)) |s| {
                if (k == .dock) try s.settle(app, q.place) else if (k != .bar) try s.moveTo(q.place, app.screen);
                continue;
            }
            const s = try m.gpa.create(Sheet);
            errdefer m.gpa.destroy(s);
            try s.init(m.gpa, m.display, m.renderer.fonts, m.frosts, k, q.what, q.place, app, app.desk.covered(), app.screen);
            m.sheets.set(k, s);
            any = true;
        }
        return any;
    }

    fn deinit(m: *Main) void {
        for (std.enums.values(Kind)) |k| if (m.sheets.get(k)) |s| {
            s.deinit(m.display);
            m.gpa.destroy(s);
        };
        m.dropPaste();
        m.command.deinit(m.gpa);
        m.carry.deinit();
        if (m.lamps) |*c| c.deinit();
        m.clipboard.deinit();
        if (m.links >= 0) sys.close(m.links);
        if (m.usb >= 0) sys.close(m.usb);
        if (m.helpers >= 0) sys.close(m.helpers);
        m.moved.deinit();
        m.shared.deinit();
    }
};

pub fn main(init: std.process.Init.Minimal) !void {
    const gpa = std.heap.c_allocator;
    const env: sys.Environ = .of(init.environ);
    var words = init.args.iterate();
    _ = words.next();
    // `--ready COMMAND`: for the shell, once whatever it starts finds the services of the desktop.
    var after: ?[*:0]const u8 = null;
    while (words.next()) |w| {
        if (std.mem.eql(u8, w, gpu.helper_word)) return gpu.help();
        if (std.mem.eql(u8, w, "--ready")) after = words.next() orelse break;
    }
    // Before the first thread, so that none of them is ended by it.
    const end: ?sys.fd_t = zui.os.signals.block() catch null;
    defer if (end) |fd| sys.close(fd);
    var app: App = try .init(gpa, env);
    defer app.deinit();
    app.live = true;
    var fonts: text.Fonts = .{};
    const loaded = try fonts_mod.desktop(&fonts, env, &app.choices().text);
    fonts.emoji = text.desktop.emoji(env);
    var cache: text.GlyphCache = try .init(gpa, .{});
    defer cache.deinit();
    var icons: ?Icons = Icons.init(gpa, env) catch null;
    defer if (icons) |*i| i.deinit();
    if (icons) |*i| app.wear(i);

    var display: surface.Display = undefined;
    try display.init(env);
    defer display.deinit();
    var seat: input.Seat = undefined;
    try seat.init(&display.conn, &display.globals, .{ .keymap = .on_focus });
    defer seat.deinit();
    var stats: Stats = try .init(gpa, env);
    defer stats.deinit();
    var loud: sound.Client = try .init(gpa, env, "sound");
    defer loud.deinit();
    app.sound.line = &loud;
    var power: PowerBus = .init(gpa);
    defer power.deinit();
    power.startPower(env);
    app.energy.bus = &power;
    var admin: Admin = .{};
    defer admin.deinit();
    var agent: Agent = undefined;
    agent.init(gpa, env);
    defer agent.deinit();
    agent.app = &app;
    var scopes: Scopes = .init(gpa, env);
    defer scopes.deinit();
    var tickets: Tickets = .{ .display = &display, .seat = &seat };
    var behind: tray.Client = try .init(gpa, env, "tray");
    defer behind.deinit();
    app.tray.line = &behind;
    app.tray.tickets = &tickets;
    var letters: mail.Client = try .init(gpa, env, "notify");
    defer letters.deinit();
    app.mail.line = &letters;
    app.mail.tickets = &tickets;
    // Nobody can call it by a name: the window program brings the line (`Main.handle`).
    var copies: Copies = try .init(gpa, env, null);
    defer copies.deinit();
    app.clip.line = &copies;
    var waiting: Teller = .init(gpa, env);
    defer waiting.deinit();
    var session: Bus = undefined;
    session.init(gpa, env);
    defer session.deinit();
    session.app = &app;
    app.settings_at = @import("job.zig").ours(env, "ryo-settings");
    var m: Main = .{
        .gpa = gpa,
        .display = &display,
        .seat = &seat,
        .app = &app,
        .renderer = .{ .fonts = &fonts, .cache = &cache },
        .frosts = try display.bindRange(wire.ryo_frost_manager_v1, 2, 2) orelse 0,
        .clipboard = try .init(gpa, &display.conn, &display.globals, seat.id),
        .stats = &stats,
        .admin = &admin,
        .agent = &agent,
        .scopes = &scopes,
        .bus = &session,
        .waiting = &waiting,
        .tickets = &tickets,
        .late_fonts = loaded.late,
        .fonts = &fonts,
        .loaded = .of(&app.choices().text),
        .cache = &cache,
    };
    m.carry = .{ .clipboard = &m.clipboard, .display = &display, .share = .{ .gpa = gpa, .env = env } };
    defer m.deinit();
    if (try display.bindRange(wire.ryo_desk_v1, 1, 14)) |id| {
        app.desk.id = id;
        app.desk.conn = &display.conn;
        app.desk.setCount(app.choices().desks());
    }
    app.time = sys.monoNs();
    _ = app.internet.net.look();
    m.ticked(app.time);
    m.tellOthers();
    m.dressOthers();
    m.share();
    var loop: surface.Loop = .init(&display.conn);
    m.slots.clipboard = try loop.add(m.clipboard.fd, POLL.IN);
    m.slots.stats = try loop.add(stats.done.fd, POLL.IN);
    if (net.watch()) |fd| {
        m.links = fd;
        m.slots.net = try loop.add(fd, POLL.IN);
    } else |_| {}
    app.plugged.start();
    if (@import("plugged.zig").watch()) |fd| {
        m.usb = fd;
        m.slots.usb = try loop.add(fd, POLL.IN);
    } else |_| {}
    m.helpers = @intCast(try sys.check(std.os.linux.epoll_create1(std.os.linux.EPOLL.CLOEXEC)));
    m.slots.helpers = try loop.add(m.helpers, POLL.IN);
    app.shares.helpers = m.helpers;
    app.grabs.helpers = m.helpers;
    m.moved = .init("/etc");
    if (m.moved.fd >= 0) try m.hear(m.moved.fd);
    app.timer.news = .init(app.env, "noon", false);
    if (app.timer.news.fd >= 0) try m.hear(app.timer.news.fd);
    app.agenda.folder = .init(app.env, "calendars", true);
    if (app.agenda.folder.fd >= 0) try m.hear(app.agenda.folder.fd);
    if (app.trail.fd >= 0) try m.hear(app.trail.fd);
    for ([_]sys.fd_t{ loud.fd, letters.fd, copies.fd, behind.fd, waiting.fd(), if (power.conn) |*c| c.fd else -1 }) |fd| if (fd >= 0) try m.hear(fd);
    if (end) |fd| m.slots.end = try loop.add(fd, POLL.IN);
    // Not again when only the panel had to be started anew.
    app.turns.began = std.mem.eql(u8, env.get("RYO_JUST_BEGAN") orelse "", "1");
    m.coming = .{ .apps = app.turns.began, .after = after };
    app.chimes.began(&app);
    if (app.store.fd >= 0) m.slots.store = try loop.add(app.store.fd, POLL.IN);
    if (app.apps.fd >= 0) m.slots.apps = try loop.add(app.apps.fd, POLL.IN);
    if (icons) |*i| m.slots.icons = try loop.add(i.fd(), POLL.IN);
    try loop.run(&m);
}

test {
    _ = @import("fonts.zig");
    _ = @import("bar.zig");
    _ = @import("links.zig");
    _ = @import("trail.zig");
    _ = @import("turns.zig");
    _ = @import("carry.zig");
    _ = @import("who.zig");
    _ = @import("entries.zig");
    _ = outside;
    _ = @import("notify_words.zig");
    _ = @import("starts.zig");
    _ = @import("deeds.zig");
    _ = looks;
    _ = qt;
    _ = @import("notify_ticket.zig");
    _ = @import("session.zig");
    _ = @import("mail.zig");
    _ = @import("notify_tests.zig");
    _ = @import("share_tests.zig");
    _ = @import("grabs_tests.zig");
    _ = @import("clip.zig");
    _ = @import("clip_view.zig");
    _ = @import("tray.zig");
    _ = @import("tray_tests.zig");
    _ = @import("awake.zig");
    _ = @import("behind.zig");
    _ = @import("signs.zig");
    _ = @import("look.zig");
    _ = @import("face.zig");
    _ = @import("prefs.zig");
    _ = @import("desk.zig");
    _ = @import("lights.zig");
    _ = @import("stuck.zig");
    _ = @import("clock.zig");
    _ = @import("calendar.zig");
    _ = @import("memory.zig");
    _ = @import("energy.zig");
    _ = @import("timer.zig");
    _ = @import("agenda.zig");
    _ = @import("folder.zig");
    _ = @import("pins.zig");
    _ = @import("stats.zig");
    _ = @import("sound.zig");
    _ = @import("chimes.zig");
    _ = @import("net.zig");
    _ = @import("plugged.zig");
    _ = @import("job.zig");
    _ = @import("internet.zig");
    _ = @import("gpu.zig");
    _ = @import("folders.zig");
    _ = @import("fold.zig");
    _ = @import("launcher.zig");
    _ = @import("admin.zig");
    _ = @import("polkit.zig");
    _ = @import("polkit_words.zig");
    _ = @import("fault.zig");
    _ = @import("polkit_tests.zig");
    _ = @import("scopes.zig");
    _ = @import("scenes.zig");
}
