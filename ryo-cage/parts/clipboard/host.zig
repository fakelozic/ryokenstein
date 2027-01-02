//! Keeps what was copied, for the one shell that the window program brings us a line to. The list itself is list.zig; here
//! is who asks for it and what they are told, and the search on the session bus (search.zig).

const std = @import("std");
const zui = @import("zui");
const line = @import("line");
const words = @import("words.zig");
const file = @import("file.zig");
const list = @import("list.zig");
const work = @import("work.zig");
const selection = @import("selection.zig");
const search = @import("search.zig");
const Link = @import("bus").Link;
const named = @import("pictures").named;
const List = list.List;
const Item = list.Item;
const dbus = zui.dbus;
const bus = dbus.bus;
const wl = zui.wl;
const sys = zui.os.sys;
const linux = std.os.linux;
const Allocator = std.mem.Allocator;
const ms = std.time.ns_per_ms;

/// The largest message that is read, and the largest that is sent: a few things for the search.
const sizes: dbus.conn.Sizes = .{ .in = 1 << 20, .out = 64 << 10, .scratch = 16 << 10 };
/// So long one turn listens to the bus at most.
const turn_most = 4 * ms;
/// So much of a preview goes into one line, before it is written as text. A line may have 64 KB.
const most_piece = 40 << 10;

const Tag = union(enum) {
    guid,
    name,
    /// Which process wants to know what was copied.
    search: u32,
};

/// What one guest wants to see.
const Wish = struct {
    /// It has the list open, and this is the number of its last question.
    question: ?u32 = null,
    words: line.Short(words.most_sought) = .{},
    /// The preview it waits for.
    preview: ?u64 = null,
};
pub const Server = line.Server(words.Asked, Wish);

pub const Part = struct {
    gpa: Allocator,
    conn: ?*wl.Conn,
    list: List,
    server: Server,
    link: Link,
    pending: bus.Pending(Tag, 16) = .{},
    search: search.Search = .{},
    /// What was chosen is on its way to the clipboard.
    chosen: ?struct { question: u32, number: u64 } = null,
    /// So many are in the list, as Settings was last told.
    told: ?usize = null,
    /// Where that is written. Null in tests.
    count: ?sys.Path = null,
    /// The window program is gone, and we with it.
    over: bool = false,
    object: dbus.Object = undefined,
    objects: [1]*const dbus.Object = undefined,

    /// In place: it can't move afterwards. `conn`: the line of the window program; null in tests.
    pub fn init(p: *Part, gpa: Allocator, env: sys.Environ, conn: ?*wl.Conn) !void {
        p.* = .{
            .gpa = gpa,
            .conn = conn,
            .list = .{ .gpa = gpa },
            .server = try .closed(gpa, words.name),
            .link = .{ .gpa = gpa, .env = env, .sizes = sizes },
        };
        errdefer p.server.deinit();
        errdefer p.list.deinit();
        try p.list.start(file.folderOf(env), if (conn) |c| try .init(c) else .{});
        if (conn != null) p.count = file.countPath(env);
        p.object = .{ .path = search.path, .interfaces = &.{&search.interface}, .ctx = p };
        p.objects = .{&p.object};
    }
    pub fn deinit(p: *Part) void {
        p.list.deinit();
        p.server.deinit();
        p.link.deinit();
    }

    /// Everything that happened, and all that is to be said about it. When to come again though nothing happens.
    pub fn turn(p: *Part, now: u64, wall: i64) ?u64 {
        p.list.wall = wall;
        if (p.link.found(now)) p.begin();
        if (p.link.works) p.take(sys.monoNs() + turn_most) catch p.lost(now);
        p.windows() catch {
            p.over = true;
        };
        while (p.list.work.?.next()) |n| switch (n) {
            .looked => |l| p.looked(l.number, l.w, l.h, l.pixels),
            else => p.list.take(n),
        };
        while (p.server.next()) |e| switch (e) {
            .came, .went => {},
            .asked => |a| p.does(a.from, &a.what),
        };
        const next = p.list.step(now);
        if (p.list.news) {
            p.list.news = false;
            p.server.owe();
            p.counted();
        }
        while (p.server.owed()) |g| p.tell(g);
        p.server.flush();
        if (p.conn) |c| c.flush() catch {
            p.over = true;
        };
        return next;
    }

    /// What the window program said.
    fn windows(p: *Part) !void {
        const conn = p.conn orelse return;
        while (try conn.next()) |m| if (try p.list.line.handle(m)) |e| switch (e) {
            .shell => |fd| _ = p.server.bring(fd),
            .done => |n| if (p.chosen) |c| if (c.question == n) p.there(c.number),
            else => p.list.heard(e),
        };
    }

    // ── the shell ────────────────────────────────────────────────────────────────────────────

    pub fn does(p: *Part, g: *Server.Guest, asked: *const words.Asked) void {
        const c = &p.list;
        switch (asked.*) {
            .choices => |q| c.want(q),
            .find => |q| {
                g.mine.question = q.question;
                g.mine.words = .of(q.words);
                g.owed = true;
            },
            .closed => g.mine = .{},
            .look => |q| {
                const i = c.inList(q.number);
                const form = if (i) |x| x.facts.form(.preview) else null;
                if (form == null or q.w == 0 or q.h == 0 or @max(q.w, q.h) > words.most_px) return g.say(words.Said{ .blank = .{ .number = q.number } });
                g.mine.preview = q.number;
                c.work.?.ask(.{ .look = .{ .from = i.?.from(), .form = form.?, .number = q.number, .w = q.w, .h = q.h } }) catch {};
            },
            .choose => |q| if (c.inList(q.number)) |i| p.choose(i),
            .remove => |q| if (c.inList(q.number)) |i| c.remove(i),
        }
    }

    pub fn choose(p: *Part, i: *Item) void {
        p.list.choose(i);
        // The shell pastes once it is there: its line to the window program is another one than ours.
        const question = p.list.line.whenDone() catch null;
        if (question) |n| {
            p.chosen = .{ .question = n, .number = i.number };
        } else p.there(i.number);
    }
    fn there(p: *Part, number: u64) void {
        p.chosen = null;
        for (p.server.guests.items) |g| g.say(words.Said{ .there = .{ .number = number } });
    }

    /// The list, for who has it open.
    fn tell(p: *Part, g: *Server.Guest) void {
        const question = g.mine.question orelse return;
        // Nothing is known yet, and that isn't the same as nothing.
        if (!p.list.ready) return;
        var found = p.list.look(g.mine.words.slice());
        while (found.next()) |i| g.say(words.Said{ .thing = i.told() });
        g.say(words.Said{ .done = .{ .question = question } });
    }

    fn looked(p: *Part, number: u64, w: u32, h: u32, pixels: []const u32) void {
        defer p.gpa.free(pixels);
        for (p.server.guests.items) |g| if (g.mine.preview == number) {
            g.mine.preview = null;
            p.pieces(g, number, w, h, pixels) catch g.say(words.Said{ .blank = .{ .number = number } });
        };
    }
    fn pieces(p: *Part, g: *Server.Guest, number: u64, w: u32, h: u32, pixels: []const u32) !void {
        if (pixels.len == 0) return error.NoPicture;
        const rows = @max(1, most_piece / (w * @sizeOf(u32)));
        var y: u32 = 0;
        while (y < h) : (y += rows) {
            const text = try named.textOf(p.gpa, pixels[y * w .. @min(h, y + rows) * w]);
            defer p.gpa.free(text);
            g.say(words.Said{ .preview = .{ .number = number, .w = w, .h = h, .y = y, .dots = text } });
        }
    }

    /// For Settings: how many there are.
    fn counted(p: *Part) void {
        const n = p.list.items.items.len;
        if (!p.list.ready or p.told == n) return;
        p.told = n;
        const path = p.count orelse return;
        var b: [24]u8 = undefined;
        zui.os.private_file.replaceQuick(path.slice(), std.fmt.bufPrint(&b, "{d}\n", .{n}) catch unreachable) catch {};
    }

    // ── the bus ──────────────────────────────────────────────────────────────────────────────

    pub fn begin(p: *Part) void {
        const c = &p.link.conn;
        _ = p.pending.expectFromBus(c.call(bus.bus_name, bus.bus_path, bus.bus_name, "GetId", "", .{}), .guid);
        _ = bus.addMatch(c, .{ .sender = bus.bus_name, .interface = bus.bus_name, .member = "NameOwnerChanged" });
        _ = p.pending.expectFromBus(bus.requestName(c, search.name, 0), .name);
    }
    fn lost(p: *Part, now: u64) void {
        p.link.lost(now);
        p.pending = .{};
        p.search = .{ .anybody = p.search.anybody, .number = p.search.number };
    }
    fn take(p: *Part, until: u64) !void {
        while (try p.link.next(until)) |m| {
            if (m.kind == .call) {
                const s: dbus.Server = .{ .objects = &p.objects };
                _ = s.handle(&p.link.conn, &m);
                continue;
            }
            if (bus.nameOwnerChanged(&m)) |c| {
                if (c.new.len == 0) p.search.left(c.name);
                continue;
            }
            switch (p.pending.take(&m) orelse continue) {
                .guid => p.link.welcomed(),
                .name => {},
                .search => |number| {
                    var r = m.body();
                    p.search.told(p, number, if (m.kind == .reply and std.mem.eql(u8, m.signature, "u")) r.uint32() catch null else null);
                },
            }
        }
    }

    /// Sleeps until something happens, or until this time. `end`: readable when the session ends.
    pub fn wait(p: *Part, end: sys.fd_t, until: ?u64) void {
        if (p.link.works) p.link.conn.flush() catch p.lost(sys.monoNs());
        const in = linux.POLL.IN;
        var fds = [_]linux.pollfd{
            .{ .fd = end, .events = in, .revents = 0 },
            .{ .fd = p.server.fd, .events = in, .revents = 0 },
            .{ .fd = p.list.work.?.done.fd, .events = in, .revents = 0 },
            .{ .fd = if (p.conn) |c| c.fd else -1, .events = if (p.conn) |c| c.pollEvents() else 0, .revents = 0 },
            if (p.link.works) p.link.conn.pollfd() else .{ .fd = -1, .events = 0, .revents = 0 },
        };
        var at = until;
        if (p.link.again) |a| at = @min(a, at orelse a);
        sys.poll(&fds, if (p.link.more) 0 else if (at) |a| a -| sys.monoNs() else null) catch return;
        if (fds[2].revents != 0) _ = p.list.work.?.done.take();
        if (p.link.works) p.link.conn.pump(fds[4].revents) catch p.lost(sys.monoNs());
    }
};
