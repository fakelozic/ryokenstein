//! ryo-lock: the picture of the locked screen, and the field for the password. The window program (ryo-cage) starts it
//! when the screen is to be locked.
//!
//! It isn't what keeps the screen locked: ryo-cage does that, also when this program ends, however it does, and starts it
//! again. The password is tried by another program, `ryo-password`, which asks PAM. Only its "right" opens it.

const std = @import("std");
const zui = @import("zui");
const app_mod = @import("app.zig");
const clock = @import("clock.zig");
const look = @import("look.zig");
const net = @import("net.zig");
const state = @import("lock/state.zig");
const view = @import("lock/view.zig");
const fonts_mod = @import("lock/fonts.zig");
const Behind = @import("lock/behind.zig").Behind;
const Needs = @import("lock/behind.zig").Needs;
const Minute = @import("lock/minute.zig").Minute;
const sound = @import("sound");
const waiting = @import("waiting.zig");
const people = @import("lock/people.zig");
const music = @import("music");
const Icons = @import("pictures").icons.Icons;

const surface = zui.surface;
const input = zui.input;
const runner = zui.runner;
const text = zui.text;
const sys = zui.os.sys;
const linux = std.os.linux;
const POLL = linux.POLL;
const max_outputs = @typeInfo(@FieldType(surface.lock.Lock, "slots")).array.len;

/// Less memory in every thread (see `zui.os.signal_stack_size`).
pub const std_options: std.Options = .{ .signal_stack_size = zui.os.signal_stack_size };

/// One screen: the same on each.
const Screen = struct {
    ui: zui.Ui,
    behind: Behind,
    built: [3]u32 = .{ 0, 0, 0 },
    version: u64 = 0,
    /// The light is looked at again then, unless something makes it move.
    light_at: u64 = 0,

    fn init(s: *Screen, gpa: std.mem.Allocator, needs: Needs, fonts: *const text.Fonts, root: u32) !void {
        s.* = .{ .ui = .init(gpa, .{ .fonts = fonts, .theme = &zui.ui.Theme.dark }), .behind = undefined };
        errdefer s.ui.deinit();
        try s.behind.init(needs, root);
    }
    fn deinit(s: *Screen) void {
        s.behind.deinit();
        s.ui.deinit();
    }

    fn step(s: *Screen, m: *Main, on: *surface.lock.LockSurface, loop: *surface.Loop, now: u64) !void {
        const f = &on.surface;
        const l = m.l;
        _ = f.check(now);
        const size = on.size();
        if (!f.configured or size[0] == 0) return;
        const scale = f.wanted();
        const light = l.brightness(now);
        s.behind.fit(&l.wish, size, try f.bufferSize());
        if (try s.behind.paint(m.gpa, l.env, light)) loop.wakeAt(now);
        // Nobody sees it while this isn't answered, and then nothing has to be waited for.
        if (s.behind.ready()) {
            if (now >= s.light_at or l.moving(now)) {
                try s.behind.shine(light);
                s.light_at = l.brighter(now) orelse std.math.maxInt(u64);
            }
            if (s.behind.ready()) loop.wakeAt(if (s.light_at == std.math.maxInt(u64)) null else s.light_at);
        }
        if (s.version != l.app.version) s.ui.refresh();
        s.ui.setMotion(l.app.choices().motion > 0);
        const fresh = size[0] != s.built[0] or size[1] != s.built[1] or scale.per120 != s.built[2];
        if (!f.waiting() and (fresh or s.ui.needsFrameAt(now))) {
            for (0..s.ui.buildLimit()) |_| {
                s.version = l.app.version;
                s.ui.beginFrame(.{ .size = size, .scale = scale, .now = now });
                view.build(&s.ui, l);
                const out = try s.ui.endFrame();
                f.damageChange(&out.change, .{});
                if (!s.ui.needs) break;
            }
            s.built = .{ size[0], size[1], scale.per120 };
        }
        f.animate(s.ui.animating);
        if (on.wantsFrame()) if (try on.begin()) |frame| {
            var canvas = frame.canvas();
            zui.draw.replay(&canvas, &s.ui.list, frame.redraw.items(), .{ .background = .transparent, .text = m.renderer.textRenderer() });
            try on.present(&frame);
        };
        loop.wakeAt(f.deadline());
        if (s.ui.deadline()) |t| if (t > now) loop.wakeAt(t);
        if (s.version != l.app.version and !f.waiting()) loop.wakeAt(now);
    }
};

const Main = struct {
    gpa: std.mem.Allocator,
    display: *surface.Display,
    needs: Needs,
    lock: *surface.lock.Lock,
    seat: *input.Seat,
    l: *state.Lock,
    fonts: *text.Fonts,
    renderer: text.Renderer,
    screens: [max_outputs]?*Screen = @splat(null),
    slots: struct { end: ?usize = null, net: ?usize = null, store: ?usize = null, moved: ?usize = null, minute: ?usize = null, icons: ?usize = null, pictures: ?usize = null } = .{},
    links: sys.fd_t = -1,
    waits: ?*waiting.Client = null,
    moved: clock.Moved = .{},
    minute: Minute = .{},
    cursor: ?input.cursor.Shape = null,
    /// Where the mouse was.
    mouse: [2]f32 = .{ 0, 0 },
    opened: bool = false,

    pub fn handle(m: *Main, msg: zui.wl.Message) !void {
        for (m.screens) |s| if (s) |x| if (try x.behind.handle(msg)) return;
        if (try m.display.handle(msg)) |event| {
            const change = m.lock.displayEvent(event) catch null;
            if (change) |c| switch (c) {
                .added => |i| try m.add(i),
                .removed => |i| m.drop(i),
            };
        }
        if (try m.lock.handle(msg)) |event| switch (event) {
            // Another program has it, or the login service opened it.
            .finished => m.opened = true,
            .locked, .surface => {},
        };
        if (try m.seat.handle(msg)) |event| try m.take(event);
    }

    fn add(m: *Main, i: usize) !void {
        const on = m.lock.get(i) orelse return;
        const s = try m.gpa.create(Screen);
        errdefer m.gpa.destroy(s);
        try s.init(m.gpa, m.needs, m.fonts, on.surface.id);
        m.screens[i] = s;
    }
    fn drop(m: *Main, i: usize) void {
        const s = m.screens[i] orelse return;
        s.deinit();
        m.gpa.destroy(s);
        m.screens[i] = null;
    }

    fn take(m: *Main, event: input.Event) !void {
        const l = m.l;
        const now = sys.monoNs();
        l.app.time = now;
        switch (event) {
            .key => |*k| return l.key(k, now),
            .pointer => |f| {
                if (f.moved and !f.entered) l.moved(@abs(f.x - m.mouse[0]) + @abs(f.y - m.mouse[1]), now);
                m.mouse = .{ f.x, f.y };
                if (f.entered) m.cursor = null;
                for (f.buttons()) |b| if (b.pressed) l.wake(now);
            },
            else => {},
        }
        const at = runner.stamp(event, now);
        for (&m.lock.slots, m.lock.used, m.screens) |*on, used, s| if (used) if (s) |x| {
            var buf: [runner.max_events]zui.ui.Event = undefined;
            for (runner.translate(event, on.surface.id, &buf)) |e| _ = x.ui.inputAt(e, at);
        };
    }

    fn came(loop: *surface.Loop, slot: ?usize) bool {
        return loop.ready(slot orelse return false) != 0;
    }

    pub fn update(m: *Main, loop: *surface.Loop) !void {
        const l = m.l;
        const app = &l.app;
        const now = sys.monoNs();
        app.time = now;
        // The session ends, or it isn't ours any more. In both cases nothing is opened by it.
        if (m.opened or came(loop, m.slots.end)) return loop.stop();
        if (app.sound.line) |line| {
            if (app.sound.take(now)) app.stir();
            loop.wakeAt(line.deadline());
        }
        // Nothing is being drawn here, so what was in the last pictures can go.
        app.pictures.bury();
        if (app.pictures.went) {
            app.pictures.went = false;
            app.stir();
        }
        if (l.song.line) |line| {
            const was = if (l.song.now) |*s| s.title else null;
            if (l.song.take(now)) {
                app.stir();
                // Players write one cover over the other.
                if (l.song.now) |*s| if (was == null or !std.mem.eql(u8, was.?.slice(), s.title.slice())) app.pictures.renew(s.art.slice());
            }
            loop.wakeAt(line.deadline());
        }
        if (came(loop, m.slots.pictures) and app.pictures.take()) app.stir();
        if (m.waits) |line| {
            if (l.waits.take(line, now)) app.stir();
            loop.wakeAt(line.deadline());
        }
        if (came(loop, m.slots.icons) and app.icons.?.take()) app.stir();
        if (came(loop, m.slots.net)) {
            net.drain(m.links);
            if (app.internet.net.look()) app.stir();
        }
        if (came(loop, m.slots.store) and app.store.again()) {
            l.dress();
            m.told();
        }
        if (came(loop, m.slots.moved) and m.moved.take()) m.told();
        if (came(loop, m.slots.minute)) m.told();
        while (m.seat.repeat(now)) |event| try m.take(event);
        loop.wakeAt(m.seat.deadline());
        if (app.asking()) |at| loop.wakeAt(at);
        if (l.step(now)) {
            if (m.lock.state == .locked) {
                try m.lock.unlock();
                // Whoever leaves before this was heard leaves a locked screen.
                var none: Deaf = .{};
                try m.display.conn.roundtrip(&none);
                return loop.stop();
            }
        } else loop.wakeAt(l.next());
        for (&m.lock.slots, m.lock.used, m.screens) |*on, used, s| if (used) if (s) |x| try x.step(m, on, loop, now);
        // What a press began is to be waited for from now on.
        app.end.job.wait(loop);
        l.job.wait(loop);
        // Its thread begins with the first picture.
        if (m.slots.pictures == null and app.pictures.fd() >= 0) m.slots.pictures = try loop.add(app.pictures.fd(), POLL.IN);
        loop.wakeAt(l.next());
        app.reap();
        const want: input.cursor.Shape = if (l.awake) .default else .hidden;
        if (m.cursor != want) {
            m.cursor = want;
            _ = try m.seat.setCursor(want);
        }
    }

    /// The time, and when it is looked at next.
    fn told(m: *Main) void {
        const app = &m.l.app;
        const wall: i64 = @intCast(@divFloor(sys.wallNs(), std.time.ns_per_s));
        clock.settle();
        app.now = clock.local(wall);
        app.wall = wall;
        if (app.choices().mode == .auto) m.l.dress();
        m.minute.arm(wall, if (app.choices().lock.seconds) 1 else 60);
        app.stir();
    }

    fn deinit(m: *Main) void {
        for (0..m.screens.len) |i| m.drop(i);
        if (m.links >= 0) sys.close(m.links);
        m.moved.deinit();
        m.minute.deinit();
    }
};

const Deaf = struct {
    pub const HandleError = error{};
    pub fn handle(_: *Deaf, _: zui.wl.Message) HandleError!void {}
};

pub fn main(init: std.process.Init.Minimal) !void {
    // What is typed here is nobody else's: no other program may look into this one, and nothing of it gets on the disk.
    _ = linux.prctl(@backingInt(linux.PR.SET_DUMPABLE), 0, 0, 0, 0);
    _ = linux.setrlimit(.CORE, &.{ .cur = 0, .max = 0 });
    const gpa = std.heap.c_allocator;
    const env: sys.Environ = .of(init.environ);
    const end: ?sys.fd_t = zui.os.signals.block() catch null;
    var display: surface.Display = undefined;
    try display.init(env);
    defer display.deinit();
    const needs: Needs = try .of(&display);
    // First of all it is locked, then there is time to get ready.
    var lock: surface.lock.Lock = undefined;
    try lock.init(&display, .{ .format = .argb8888 });
    defer lock.deinit();
    display.flush() catch |e| if (e != error.WouldBlock) return e;

    const l = try gpa.create(state.Lock);
    defer gpa.destroy(l);
    try l.init(gpa, env);
    defer l.deinit();
    l.app.live = true;
    l.app.time = sys.monoNs();
    l.born = l.app.time;
    // greetd starts us before anybody is in, and says where it listens. Then this is the login screen.
    const login = env.get("GREETD_SOCK") != null;
    var all: people.People = undefined;
    if (login) {
        var room: [16][]const u8 = undefined;
        all.init(env, dataFolders(env, &room));
        all.load();
        l.people = &all;
        l.name = if (all.person()) |p| p.name else .of("Nobody can log in");
        l.wear(true);
    } else l.name = who();
    l.asker = beside(env, if (login) "ryo-greet" else "ryo-password");
    var fonts: text.Fonts = .{};
    // Without the person's fonts there are zui's own: it must never be a reason not to get in.
    if (fonts_mod.desktop(&fonts, env, &l.app.choices().text)) |_| {} else |_| fonts = fonts_mod.own();
    var cache: text.GlyphCache = try .init(gpa, .{});
    defer cache.deinit();
    var seat: input.Seat = undefined;
    try seat.init(&display.conn, &display.globals, .{ .keymap = .on_focus });
    defer seat.deinit();
    var loud: ?sound.Client = sound.Client.init(gpa, env, "sound") catch null;
    defer if (loud) |*c| c.deinit();
    if (loud) |*c| l.app.sound.line = c;
    // It broke soon after it began the last time. Whatever that was, the person has to get in: only what that needs.
    const plain = login or std.mem.eql(u8, env.get("RYO_BROKE") orelse "", "1");
    l.plain = plain;
    var songs: ?music.Client = if (plain or !l.app.choices().lock.music) null else music.Client.init(gpa, env, music.name) catch null;
    defer if (songs) |*c| c.deinit();
    if (songs) |*c| l.song.line = c;
    var news: ?waiting.Client = if (plain) null else waiting.Client.init(gpa, env, waiting.name) catch null;
    defer if (news) |*c| c.deinit();
    var icons: ?Icons = if (plain) null else Icons.init(gpa, env) catch null;
    defer if (icons) |*i| i.deinit();
    if (icons) |*i| l.app.icons = i;

    var m: Main = .{ .gpa = gpa, .display = &display, .needs = needs, .lock = &lock, .seat = &seat, .l = l, .waits = if (news) |*c| c else null, .fonts = &fonts, .renderer = .{ .fonts = &fonts, .cache = &cache } };
    defer m.deinit();
    for (0..m.screens.len) |i| if (lock.get(i) != null) try m.add(i);
    _ = l.app.internet.net.look();
    var loop: surface.Loop = .init(&display.conn);
    if (end) |fd| m.slots.end = try loop.add(fd, POLL.IN);
    if (loud) |*c| _ = try loop.add(c.fd, POLL.IN);
    if (news) |*c| _ = try loop.add(c.fd, POLL.IN);
    if (songs) |*c| _ = try loop.add(c.fd, POLL.IN);
    if (icons) |*i| m.slots.icons = try loop.add(i.fd(), POLL.IN);
    if (net.watch()) |fd| {
        m.links = fd;
        m.slots.net = try loop.add(fd, POLL.IN);
    } else |_| {}
    if (l.app.store.fd >= 0) m.slots.store = try loop.add(l.app.store.fd, POLL.IN);
    m.moved = .init("/etc");
    if (m.moved.fd >= 0) m.slots.moved = try loop.add(m.moved.fd, POLL.IN);
    m.minute = .init();
    if (m.minute.fd >= 0) m.slots.minute = try loop.add(m.minute.fd, POLL.IN);
    m.told();
    try loop.run(&m);
}

/// Where the desktops are written down.
fn dataFolders(env: sys.Environ, room: *[16][]const u8) []const []const u8 {
    const words = env.get("XDG_DATA_DIRS") orelse "";
    var it = std.mem.tokenizeScalar(u8, if (words.len > 0) words else "/usr/local/share:/usr/share", ':');
    var n: usize = 0;
    while (it.next()) |one| if (n < room.len and one[0] == '/') {
        room[n] = one;
        n += 1;
    };
    return room[0..n];
}

fn who() app_mod.Name {
    const one = std.c.getpwuid(linux.getuid()) orelse return .of("You");
    return state.nameOf(if (one.gecos) |g| std.mem.span(g) else "", if (one.name) |n| std.mem.span(n) else "You");
}

/// Another program of ours: beside this one, or where programs are.
fn beside(env: sys.Environ, name: [:0]const u8) ?sys.Path {
    var buf: [4096]u8 = undefined;
    const got = linux.readlink("/proc/self/exe", &buf, buf.len);
    if (linux.errno(got) == .SUCCESS) if (std.fs.path.dirname(buf[0..got])) |dir| if (sys.Path.join(&.{ dir, name })) |p| {
        if (linux.errno(linux.access(p.z(), linux.X_OK)) == .SUCCESS) return p;
    } else |_| {};
    return zui.os.spawn.onPath(env, name);
}

test {
    _ = people;
    _ = @import("lock/sky.zig");
    _ = @import("lock/minute.zig");
    _ = @import("lock/shared.zig");
    _ = @import("lock/behind.zig");
    _ = @import("lock/tests.zig");
}
