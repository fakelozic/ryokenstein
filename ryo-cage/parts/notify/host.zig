//! The service every desktop has for messages (`org.freedesktop.Notifications`), and the desktop portal's for Flatpaks.
//! Apps leave them here; guests (words.zig) hear of them, and what somebody does with one goes back to its app.
//!
//! Anybody may send anything, as fast as they like. So nothing here waits for anybody; one turn takes a few thousandths
//! of a second at most; who sends too much is told so; and what is asked twice is answered once.

const std = @import("std");
const zui = @import("zui");
const line = @import("line");
const words = @import("words.zig");
const note = @import("note.zig");
const file = @import("file.zig");
const standard = @import("standard.zig");
const portal = @import("portal.zig");
const markup = @import("markup");
const Kept = @import("kept.zig").Kept;
const Link = @import("bus").Link;
const Crowd = @import("bus").Crowd;
const Apps = @import("apps").Apps;
const who = @import("apps").who;
const named = @import("pictures").named;
const Note = note.Note;
const dbus = zui.dbus;
const wire = dbus.wire;
const bus = dbus.bus;
const sys = zui.os.sys;
const eql = std.mem.eql;
const Allocator = std.mem.Allocator;
const ms = std.time.ns_per_ms;
const second = std.time.ns_per_s;

/// The largest message that is read: a picture of 2048 × 2048, and some words. It is only address space until something
/// so large comes.
const sizes: dbus.conn.Sizes = .{ .in = 17 << 20, .out = 256 << 10, .scratch = 64 << 10 };
/// So long one turn listens to the bus at most.
const turn_most = 4 * ms;
const most_drafts = 32;
const most_jobs = 8;
/// So much is said to a guest at once; the rest once it has read that.
const most_said = 128 << 10;
/// The list of apps is let go when nobody has sent anything for this long.
const apps_rest = 30 * second;
/// What is only for the moment is gone after this if there is no shell to show it.
const moment = 10 * second;
/// Pictures are so large until a shell says how large it wants them: 36 points at twice the size.
const usual_px = 72;

const Tag = union(enum) {
    guid,
    /// Whether the name is ours.
    name,
    other,
    /// Which process sent draft number …
    process: u32,
    /// Whether the sender of job number … is still there.
    alive: u32,
};

/// A message whose app isn't known yet.
const Draft = struct { note: *Note, number: u32, hint: []const u8 };

/// Something an app is told once we know whether it is there.
const Job = struct {
    arena: std.heap.ArenaAllocator,
    number: u32,
    id: u32,
    /// Who pressed it.
    by: u32,
    sender: []const u8,
    app: []const u8,
    portal: ?note.Place,
    act: note.Action,
    go: bool,
    token: []const u8,
    until: u64,
    alive: ?bool = null,
    /// It went while it waited: its app hears that after what was pressed.
    closing: ?words.Why = null,
};

const Mine = struct {
    number: u32 = 0,
    /// Null: it hasn't asked to hear anything.
    px: ?u16 = null,
    /// It knows all up to this turn.
    knows: u64 = 0,
};
const Server = line.Server(words.Asked, Mine);
const Guest = Server.Guest;

pub const Part = struct {
    gpa: Allocator,
    env: sys.Environ,
    server: Server,
    link: Link,
    kept: Kept,
    crowd: Crowd(struct { process: ?who.Process = null }) = .{},
    pending: bus.Pending(Tag, 64) = .{},
    now: u64 = 0,
    /// Until we know which bus this is, guests are told nothing: what waits depends on it.
    ready: bool = false,
    guid: line.Name = .{},
    /// Which bus the messages from the disk were on.
    before: line.Name = .{},
    drafts: std.ArrayList(Draft) = .empty,
    jobs: std.ArrayList(*Job) = .empty,
    /// Counts drafts, jobs and guests.
    count: u32 = 0,
    px: u16 = usual_px,
    /// A shell shows none now.
    quiet: bool = false,
    /// What programs were told of `Inhibited`.
    hushed: bool = false,
    apps: ?Apps = null,
    apps_until: u64 = 0,
    /// Nobody but tests starts it beside another one.
    silent: bool = false,
    mine: dbus.Object = undefined,
    ours: dbus.Object = undefined,
    objects: [2]*const dbus.Object = undefined,

    /// In place: it can't move afterwards.
    pub fn init(p: *Part, gpa: Allocator, env: sys.Environ) line.place.Error!void {
        p.* = .{ .gpa = gpa, .env = env, .server = try .init(gpa, env, words.name), .link = .{ .gpa = gpa, .env = env, .sizes = sizes }, .kept = .{ .gpa = gpa } };
        p.mine = .{ .path = standard.path, .interfaces = &.{&messages}, .ctx = p };
        p.ours = .{ .path = portal.path, .interfaces = &.{&from_portal}, .ctx = p };
        p.objects = .{ &p.mine, &p.ours };
        var arena: std.heap.ArenaAllocator = .init(gpa);
        defer arena.deinit();
        p.before = .of(file.load(&p.kept, env, arena.allocator()));
    }
    /// What isn't on the disk yet is written first.
    pub fn deinit(p: *Part) void {
        file.step(&p.kept, p.env, p.before.slice(), p.now, true);
        p.drop();
        p.drafts.deinit(p.gpa);
        p.jobs.deinit(p.gpa);
        p.kept.deinit();
        if (p.apps) |*a| a.deinit();
        p.link.deinit();
        p.server.deinit();
    }
    /// What hangs on the bus.
    fn drop(p: *Part) void {
        for (p.drafts.items) |d| d.note.destroy(p.gpa);
        p.drafts.clearRetainingCapacity();
        for (p.jobs.items) |j| p.free(j);
        p.jobs.clearRetainingCapacity();
    }
    fn free(p: *Part, j: *Job) void {
        j.arena.deinit();
        p.gpa.destroy(j);
    }

    /// Everything there is to do, and then a wait for more. `gate`: what wakes it beside the bus; `p.server.fd` is in it.
    pub fn turn(p: *Part, gate: sys.fd_t) void {
        const next = p.work(sys.monoNs());
        p.link.wait(gate, next) catch p.lost();
    }
    /// All of it but the wait. When to come again though nothing happens.
    pub fn work(p: *Part, now: u64) ?u64 {
        p.now = now;
        if (p.link.found(now)) p.begin();
        // There is none. What was kept can be looked at all the same.
        if (!p.link.works and !p.ready) p.know("");
        if (p.link.works) p.take(sys.monoNs() + turn_most) catch p.lost();
        while (p.server.next()) |e| switch (e) {
            .came => |g| g.mine.number = p.nextNumber(),
            .went => |g| p.went(g),
            .asked => |a| p.does(a.from, &a.what),
        };
        const next = p.due();
        while (p.server.owed()) |g| p.tell(g);
        p.server.flush();
        return next;
    }

    fn nextNumber(p: *Part) u32 {
        p.count = if (p.count == std.math.maxInt(u32)) 1 else p.count + 1;
        return p.count;
    }

    // ── the bus ──────────────────────────────────────────────────────────────────────────────

    /// Says who we are. The calls wait in the buffer until the bus lets us in.
    pub fn begin(p: *Part) void {
        const c = &p.link.conn;
        _ = p.pending.expectFromBus(c.call(bus.bus_name, bus.bus_path, bus.bus_name, "GetId", "", .{}), .guid);
        // Who leaves is known at once: their wish for quiet goes with them.
        _ = bus.addMatch(c, .{ .sender = bus.bus_name, .interface = bus.bus_name, .member = "NameOwnerChanged" });
        _ = p.pending.expectFromBus(bus.requestName(c, standard.name, bus.name_flags.allow_replacement), .name);
        _ = p.pending.expectFromBus(bus.requestName(c, portal.name, 0), .other);
    }
    pub fn lost(p: *Part) void {
        p.link.lost(p.now);
        p.drop();
        p.pending = .{};
        p.crowd = .{};
        if (p.kept.hushes.items.len > 0) p.server.owe();
        p.kept.hushes.clearRetainingCapacity();
    }
    pub fn take(p: *Part, until: u64) !void {
        while (try p.link.next(until)) |m| p.message(&m);
    }

    fn message(p: *Part, m: *const wire.Message) void {
        if (m.kind == .call) {
            const s: dbus.Server = .{ .objects = &p.objects };
            _ = s.handle(&p.link.conn, m);
            return;
        }
        if (bus.nameOwnerChanged(m)) |c| {
            if (c.new.len == 0 and c.name.len > 0 and c.name[0] == ':') p.left(c.name);
            return;
        }
        const tag = p.pending.take(m) orelse return;
        p.answered(m, tag);
    }

    fn answered(p: *Part, m: *const wire.Message, tag: Tag) void {
        const good = m.kind == .reply;
        switch (tag) {
            .name => if (bus.requestNameReply(m)) |r| {
                if (!r.owned() and !p.silent) std.debug.print("ryo-notify: another program has the messages of apps; this one waits for its turn\n", .{});
            },
            .other => {},
            .guid => {
                var r = m.body();
                p.know(if (good and eql(u8, m.signature, "s")) r.string() catch "" else "");
                p.link.welcomed();
            },
            .process => |number| {
                const k = for (p.drafts.items, 0..) |*d, i| {
                    if (d.number == number) break i;
                } else return;
                const d = p.drafts.orderedRemove(k);
                var process: ?who.Process = null;
                if (good and eql(u8, m.signature, "u")) {
                    var r = m.body();
                    process = .look(r.uint32() catch 0);
                    if (p.crowd.find(d.note.sender)) |q| q.known.process = process;
                }
                p.finish(d.note, d.hint, if (process) |*q| q else null);
            },
            .alive => |number| for (p.jobs.items) |j| if (j.number == number) {
                var r = m.body();
                if (good and eql(u8, m.signature, "b")) j.alive = r.boolean() catch null;
            },
        }
    }

    /// Which bus this is. On another one the old senders are strangers, and nothing waits for somebody any more.
    fn know(p: *Part, guid: []const u8) void {
        p.ready = true;
        p.guid = .of(guid);
        if (!eql(u8, guid, p.before.slice())) for (p.kept.all.items) |n| {
            if (p.before.len > 0) n.sender = "";
            n.up = false;
        };
        p.before = p.guid;
        p.server.owe();
    }

    /// Somebody left the bus.
    fn left(p: *Part, unique: []const u8) void {
        p.crowd.left(unique);
        if (p.kept.unhush(null, unique)) p.server.owe();
    }

    // ── a message comes ──────────────────────────────────────────────────────────────────────

    fn capabilities(_: *anyopaque, call: *bus.Call) wire.Error!void {
        var w = call.reply("as");
        const a = w.beginArray(4);
        // "sound": who hears that leaves its own sound to us. Telegram does, and then only one of us makes one.
        for ([_][]const u8{ "actions", "body", "body-hyperlinks", "body-markup", "icon-static", "inhibitions", "inline-reply", "persistence", "sound" }) |c| w.string(c);
        w.endArray(a);
        _ = call.send(&w);
    }
    fn information(_: *anyopaque, call: *bus.Call) wire.Error!void {
        var w = call.reply("ssss");
        for ([_][]const u8{ "Ryokenstein", "RyOS", "1.0", "1.3" }) |c| w.string(c);
        _ = call.send(&w);
    }

    fn notifyCalled(ctx: *anyopaque, call: *bus.Call) wire.Error!void {
        const p: *Part = @ptrCast(@alignCast(ctx));
        const sender = call.message.sender;
        if (!p.crowd.may(sender, p.now)) return call.fail("org.freedesktop.Notifications.Error.ExcessNotificationGeneration", "too many messages");
        const n = Note.make(p.gpa) catch return call.fail(bus.errors.failed, "no memory");
        const got = p.read(n, &call.args, sender) catch |err| {
            n.destroy(p.gpa);
            return switch (err) {
                error.OutOfMemory => call.fail(bus.errors.failed, "no memory"),
                else => |e| e,
            };
        };
        var w = call.reply("u");
        w.uint32(n.id);
        _ = call.send(&w);
        p.identify(n, got.hint);
    }
    fn read(p: *Part, n: *Note, r: *wire.Reader, sender: []const u8) !standard.Read {
        const got = try standard.read(n, p.gpa, r, p.px);
        n.sender = try n.arena.allocator().dupe(u8, sender);
        n.at = @intCast(sys.wallNs() / second);
        n.id = if (p.replaces(got.replaces, n.said)) got.replaces else p.kept.newId();
        return got;
    }
    /// Only what the same program sent before can be replaced. A number that is free is as good as any.
    fn replaces(p: *const Part, id: u32, said: []const u8) bool {
        if (id == 0 or id > words.last_id) return false;
        if (p.kept.find(id)) |q| return eql(u8, q.said, said);
        for (p.drafts.items) |*d| if (d.note.id == id) return eql(u8, d.note.said, said);
        return true;
    }

    fn known(p: *Part) ?*const Apps {
        p.apps_until = p.now + apps_rest;
        if (p.apps == null) p.apps = Apps.init(p.gpa, p.env) catch return null;
        const a = &p.apps.?;
        if (a.stirred()) a.load();
        return a;
    }

    /// Finds out whose it is, at once or when the bus has told us.
    fn identify(p: *Part, n: *Note, hint: []const u8) void {
        if (p.known()) |apps| if (who.byHint(apps, hint) != null) return p.finish(n, hint, null);
        if (p.crowd.find(n.sender)) |q| if (q.known.process) |*process| return p.finish(n, hint, process);
        if (p.drafts.items.len >= most_drafts) return p.finish(n, hint, null);
        p.drafts.append(p.gpa, .{ .note = n, .number = p.nextNumber(), .hint = hint }) catch return p.finish(n, hint, null);
        const serial = p.link.conn.call(bus.bus_name, bus.bus_path, bus.bus_name, "GetConnectionUnixProcessID", "s", .{n.sender});
        if (!p.pending.expectFromBus(serial, .{ .process = p.count })) {
            _ = p.drafts.pop();
            p.finish(n, hint, null);
        }
    }

    fn finish(p: *Part, n: *Note, hint: []const u8, process: ?*const who.Process) void {
        const a = n.arena.allocator();
        const app = if (p.known()) |apps| who.app(apps, hint, process, n.said) else null;
        if (app) |q| {
            // Its own picture. Another one it named is what the message is about.
            const other = n.icon.len > 0 and !eql(u8, n.icon, q.icon) and !eql(u8, n.icon, q.id);
            if (other and n.picture == null and n.picture_file.len == 0) n.picture_file = n.icon;
            n.app = a.dupe(u8, q.id) catch "";
            n.name = a.dupe(u8, q.name) catch "";
            n.icon = a.dupe(u8, q.icon) catch "";
        } else {
            const given = if (n.said.len > 0) n.said else if (process) |q| (markup.plain(a, q.program.slice(), 80) catch "") else "";
            n.app = if (given.len > 0) given else "unknown";
            n.name = if (given.len > 0) given else "Unknown app";
            n.foreign = true;
        }
        for ([_]*[]const u8{ &n.icon, &n.picture_file }) |f| if (std.mem.startsWith(u8, f.*, "file:")) {
            f.* = named.pathOf(a, f.*) orelse "";
        };
        if (n.app.len == 0) return n.destroy(p.gpa);
        p.add(n);
    }
    fn add(p: *Part, n: *Note) void {
        var gone: std.ArrayList(*Note) = .empty;
        defer gone.deinit(p.gpa);
        p.kept.add(n, p.now, &gone) catch return n.destroy(p.gpa);
        for (gone.items) |q| {
            // One whose place was taken isn't gone for its app: it has the same number.
            if (q.id != n.id) p.ended(q, .expired);
            q.destroy(p.gpa);
        }
        p.server.owe();
    }

    fn close(ctx: *anyopaque, call: *bus.Call) wire.Error!void {
        const p: *Part = @ptrCast(@alignCast(ctx));
        const id = try call.args.uint32();
        for (p.drafts.items, 0..) |d, i| if (d.note.id == id) {
            p.closed(id, d.note.sender, .closed);
            d.note.destroy(p.gpa);
            _ = p.drafts.orderedRemove(i);
            return call.ok();
        };
        if (p.kept.find(id)) |n| p.remove(n, .closed);
        call.ok();
    }

    fn inhibit(ctx: *anyopaque, call: *bus.Call) wire.Error!void {
        const p: *Part = @ptrCast(@alignCast(ctx));
        const number = p.kept.hush(call.message.sender) orelse return call.fail(bus.errors.failed, "too many");
        p.server.owe();
        var w = call.reply("u");
        w.uint32(number);
        _ = call.send(&w);
    }
    fn uninhibit(ctx: *anyopaque, call: *bus.Call) wire.Error!void {
        const p: *Part = @ptrCast(@alignCast(ctx));
        if (p.kept.unhush(try call.args.uint32(), call.message.sender)) p.server.owe();
        call.ok();
    }
    fn property(ctx: *anyopaque, _: usize, w: *wire.Writer) void {
        const p: *Part = @ptrCast(@alignCast(ctx));
        w.boolean(p.isQuiet());
    }
    fn isQuiet(p: *const Part) bool {
        return p.quiet or p.kept.hushes.items.len > 0;
    }

    const messages: dbus.Interface = .{
        .name = standard.name,
        .methods = &.{
            .{ .name = "GetCapabilities", .out = "as", .handler = capabilities },
            .{ .name = "Notify", .in = standard.signature, .out = "u", .handler = notifyCalled },
            .{ .name = "CloseNotification", .in = "u", .handler = close },
            .{ .name = "GetServerInformation", .out = "ssss", .handler = information },
            .{ .name = "Inhibit", .in = "ssa{sv}", .out = "u", .handler = inhibit },
            .{ .name = "UnInhibit", .in = "u", .handler = uninhibit },
        },
        .signals = &.{
            .{ .name = "NotificationClosed", .args = "uu" },
            .{ .name = "ActionInvoked", .args = "us" },
            .{ .name = "ActivationToken", .args = "us" },
            .{ .name = "NotificationReplied", .args = "us" },
        },
        .properties = &.{.{ .name = "Inhibited", .signature = "b" }},
        .get = property,
    };

    // ── the portal ───────────────────────────────────────────────────────────────────────────

    const from_portal: dbus.Interface = .{
        .name = portal.interface,
        .methods = &.{
            .{ .name = "AddNotification", .in = "ssa{sv}", .handler = portalAdds },
            .{ .name = "RemoveNotification", .in = "ss", .handler = portalRemoves },
        },
        .signals = &.{.{ .name = "ActionInvoked", .args = "sssav" }},
        .properties = &.{ .{ .name = "SupportedOptions", .signature = "a{sv}" }, .{ .name = "version", .signature = "u" } },
        .get = portalProperty,
    };
    fn portalProperty(_: *anyopaque, index: usize, w: *wire.Writer) void {
        if (index == 0) {
            const a = w.beginArray(8);
            w.endArray(a);
            // With 1 the portal gives us pictures as bytes, not as open files.
        } else w.uint32(1);
    }
    fn portalAdds(ctx: *anyopaque, call: *bus.Call) wire.Error!void {
        const p: *Part = @ptrCast(@alignCast(ctx));
        // They all come from the portal: who sends too much is one of the apps.
        const app = try call.args.string();
        const id = try call.args.string();
        if (app.len > 200 or id.len > 300) return error.BadMessage;
        if (!p.crowd.may(if (app.len > 0) app else call.message.sender, p.now)) return call.fail(bus.errors.failed, "too many messages");
        const n = Note.make(p.gpa) catch return call.fail(bus.errors.failed, "no memory");
        portal.read(n, p.gpa, &call.args, app, id, p.px) catch |err| {
            n.destroy(p.gpa);
            return switch (err) {
                error.OutOfMemory => call.fail(bus.errors.failed, "no memory"),
                else => |e| e,
            };
        };
        call.ok();
        n.at = @intCast(sys.wallNs() / second);
        n.id = if (p.kept.findPlace(app, id)) |q| q.id else p.kept.newId();
        p.finish(n, n.said, null);
    }
    fn portalRemoves(ctx: *anyopaque, call: *bus.Call) wire.Error!void {
        const p: *Part = @ptrCast(@alignCast(ctx));
        const app = try call.args.string();
        if (p.kept.findPlace(app, try call.args.string())) |n| p.remove(n, .closed);
        call.ok();
    }

    // ── what becomes of them ─────────────────────────────────────────────────────────────────

    /// It goes, and its app hears why.
    fn remove(p: *Part, n: *Note, why: words.Why) void {
        p.ended(n, why);
        p.kept.take(n);
        p.kept.saveIn(p.now, @import("kept.zig").rest);
        n.destroy(p.gpa);
        p.server.owe();
    }
    fn ended(p: *Part, n: *const Note, why: words.Why) void {
        // First the app hears what was pressed.
        for (p.jobs.items) |j| if (j.id == n.id) {
            j.closing = why;
            return;
        };
        if (n.portal == null) p.closed(n.id, n.sender, why);
    }
    fn closed(p: *Part, id: u32, sender: []const u8, why: words.Why) void {
        if (sender.len == 0 or !p.link.works) return;
        var w = p.link.conn.signalTo(sender, standard.path, standard.name, "NotificationClosed", "uu");
        w.uint32(id);
        // As the standard counts.
        w.uint32(switch (why) {
            .expired => 1,
            .dismissed => 2,
            .closed => 3,
        });
        _ = p.link.conn.send(&w);
    }
    fn say(p: *Part, sender: []const u8, comptime member: []const u8, id: u32, text: []const u8) void {
        if (sender.len == 0 or !p.link.works) return;
        var w = p.link.conn.signalTo(sender, standard.path, standard.name, member, "us");
        w.uint32(id);
        w.string(text);
        _ = p.link.conn.send(&w);
    }

    fn does(p: *Part, g: *Guest, asked: *const words.Asked) void {
        switch (asked.*) {
            .hear => |h| {
                const px = std.math.clamp(h.px, 1, words.most_px);
                if (g.mine.px == null) g.owed = true;
                g.mine.px = px;
                p.px = px;
            },
            .shown => |s| if (p.kept.find(s.id)) |n| {
                n.fresh = false;
                if (n.up == s.up) return;
                n.up = s.up;
                // Only then the disk has to know.
                if (n.waits() and !n.transient) p.kept.saveIn(p.now, @import("kept.zig").soon);
            },
            .seen => |s| if (p.kept.find(s.id)) |n| if (n.unread) {
                n.unread = false;
                p.kept.saveIn(p.now, @import("kept.zig").rest);
            },
            .press => |q| {
                const n = p.kept.find(q.id) orelse return;
                const act = if (q.button) |i| (if (i < n.actions.len) n.actions[i] else return) else n.default orelse return;
                p.press(g, n, act, q.go, q.token orelse "") catch {};
            },
            .reply => |r| if (p.kept.find(r.id)) |n| if (n.reply != null) p.say(n.sender, "NotificationReplied", n.id, r.words),
            .close => |c| if (p.kept.find(c.id)) |n| p.remove(n, c.why),
            .quiet => |q| p.quiet = q.on,
            .loud => if (p.kept.hushes.items.len > 0) {
                p.kept.hushes.clearRetainingCapacity();
                p.server.owe();
            },
            .sent => |q| p.kept.hear(q.app, q.app, true) catch {},
            .post => |q| {
                const n = Note.make(p.gpa) catch return;
                p.post(g, n, &q) catch return n.destroy(p.gpa);
                p.add(n);
            },
        }
    }
    fn post(p: *Part, g: *const Guest, n: *Note, q: *const @FieldType(words.Asked, "post")) !void {
        if (q.app.len == 0 or q.app.len > 200 or q.sign.len > 40) return error.Bad;
        const a = n.arena.allocator();
        n.app = try a.dupe(u8, q.app);
        n.name = n.app;
        n.said = n.app;
        n.sign = try a.dupe(u8, q.sign);
        n.title = try markup.plain(a, q.title, standard.most_title);
        n.body = try markup.shown(a, q.body, standard.most_body);
        n.urgency = q.urgency;
        n.answers = q.answers;
        n.at = @intCast(sys.wallNs() / second);
        n.id = p.kept.newId();
        n.fresh = false;
        n.mine = q.mine;
        n.by = g.mine.number;
    }
    fn went(p: *Part, g: *const Guest) void {
        if (g.mine.px == null) return;
        // The next one doesn't know what this one called them. And nobody holds anything back now.
        for (p.kept.all.items) |n| if (n.by == g.mine.number) {
            n.mine = 0;
            n.by = 0;
        };
        p.quiet = false;
    }

    fn press(p: *Part, g: *const Guest, n: *const Note, act: note.Action, go: bool, token: []const u8) !void {
        if (n.sender.len == 0 and n.portal == null) return p.nobody(g.mine.number, n.app, go);
        if (!p.link.works or p.jobs.items.len >= most_jobs) return p.nobody(g.mine.number, n.app, go);
        try p.jobs.ensureUnusedCapacity(p.gpa, 1);
        const j = try p.gpa.create(Job);
        errdefer p.gpa.destroy(j);
        j.* = .{ .arena = .init(p.gpa), .number = p.nextNumber(), .id = n.id, .by = g.mine.number, .sender = "", .app = "", .portal = null, .act = undefined, .go = go, .token = "", .until = p.now + 300 * ms };
        errdefer j.arena.deinit();
        const a = j.arena.allocator();
        j.sender = try a.dupe(u8, n.sender);
        j.app = try a.dupe(u8, n.app);
        j.act = try act.dupe(a);
        j.token = try a.dupe(u8, token);
        if (n.portal) |q| {
            j.portal = .{ .app = try a.dupe(u8, q.app), .id = try a.dupe(u8, q.id) };
            j.alive = true;
        } else {
            const serial = p.link.conn.call(bus.bus_name, bus.bus_path, bus.bus_name, "NameHasOwner", "s", .{j.sender});
            if (!p.pending.expectFromBus(serial, .{ .alive = j.number })) j.alive = true;
        }
        p.jobs.appendAssumeCapacity(j);
    }
    fn nobody(p: *Part, guest: u32, app: []const u8, go: bool) void {
        if (!go) return;
        for (p.server.guests.items) |g| if (g.mine.number == guest) g.say(words.Said{ .nobody = .{ .app = app } });
    }
    /// True: it is done.
    fn done(p: *Part, j: *Job) bool {
        // A bus that says nothing for so long says nothing about the app: it is told, and if it is gone nobody hears it.
        const alive = j.alive orelse if (p.now >= j.until) true else return false;
        if (!alive) {
            // With its sender is gone what the message would have done.
            p.nobody(j.by, j.app, j.go);
            return true;
        }
        if (j.portal) |q| {
            portal.invoke(&p.link.conn, q, j.act, j.token);
            return true;
        }
        if (j.token.len > 0) p.say(j.sender, "ActivationToken", j.id, j.token);
        p.say(j.sender, "ActionInvoked", j.id, j.act.key);
        if (j.closing) |why| p.closed(j.id, j.sender, why);
        return true;
    }

    /// Does what it is time for. When to come again.
    fn due(p: *Part) ?u64 {
        var next: u64 = std.math.maxInt(u64);
        var i: usize = 0;
        while (i < p.jobs.items.len) {
            const j = p.jobs.items[i];
            if (p.done(j)) {
                _ = p.jobs.orderedRemove(i);
                p.free(j);
                continue;
            }
            next = @min(next, j.until);
            i += 1;
        }
        const heard = for (p.server.guests.items) |g| {
            if (g.mine.px != null) break true;
        } else false;
        // Somebody who never looks at them is no reason to keep what was for the moment.
        if (!heard) {
            i = p.kept.all.items.len;
            while (i > 0) {
                i -= 1;
                const n = p.kept.all.items[i];
                if (!n.transient) continue;
                if (p.now >= n.since + moment) p.remove(n, .expired) else next = @min(next, n.since + moment);
            }
        }
        const quiet = p.isQuiet();
        if (quiet != p.hushed) {
            p.hushed = quiet;
            if (p.link.works) _ = bus.propertiesChanged(&p.link.conn, &p.mine, &messages, &.{0}, &.{});
        }
        file.step(&p.kept, p.env, p.before.slice(), p.now, false);
        if (p.kept.save_at) |at| next = @min(next, at);
        if (p.apps) |*a| if (p.now >= p.apps_until) {
            a.deinit();
            p.apps = null;
        } else {
            next = @min(next, p.apps_until);
        };
        return if (next == std.math.maxInt(u64)) null else next;
    }

    // ── telling guests ───────────────────────────────────────────────────────────────────────

    fn tell(p: *Part, g: *Guest) void {
        if (g.mine.px == null or !p.ready) return;
        var arena: std.heap.ArenaAllocator = .init(p.gpa);
        defer arena.deinit();
        // The oldest first: where it stops, it goes on the next time.
        var i = p.kept.all.items.len;
        while (i > 0) {
            i -= 1;
            const n = p.kept.all.items[i];
            if (n.turn <= g.mine.knows) continue;
            if (g.wire.unread() > most_said) {
                g.owed = true;
                return;
            }
            _ = arena.reset(.retain_capacity);
            const a = arena.allocator();
            if (n.picture) |q| if (named.textOf(a, q.pixels)) |text| g.say(words.Said{ .picture = .{ .px = q.px, .points = text } }) else |_| {};
            g.say(words.Said{ .note = n.told(a, g.mine.number) catch continue });
            g.mine.knows = n.turn;
        }
        for (p.kept.all.items) |n| g.say(words.Said{ .there = .{ .id = n.id } });
        g.say(words.Said{ .hush = .{ .apps = @intCast(p.kept.hushes.items.len) } });
        g.say(@as(words.Said, .done));
    }
};
