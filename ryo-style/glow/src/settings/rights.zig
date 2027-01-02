//! What apps may do, where every Linux desktop keeps it: the permission store of the portals, on the session's bus. For the
//! microphone and cameras (table "devices") an app has "yes" or "no" there, and "*" stands for all of them. Whoever gives the
//! sound and the pictures looks there: WirePlumber, with our script for the microphone (ryo-cage/parts/uses). In the table
//! "screencast" is who may record the screen without asking again.

const std = @import("std");
const zui = @import("zui");
const Name = @import("../app.zig").Name;
const Device = @import("uses").Device;
const dbus = zui.dbus;
const wire = dbus.wire;
const sys = zui.os.sys;
const Allocator = std.mem.Allocator;
const eql = std.mem.eql;

const service = "org.freedesktop.impl.portal.PermissionStore";
const root = "/org/freedesktop/impl/portal/PermissionStore";
const devices = "devices";
const screens = "screencast";
/// Every app.
pub const everyone = "*";

pub const Right = struct { device: Device, app: Name, may: bool };
/// One answer that counts for good. An app may have several, for different windows.
const Film = struct { id: Name, app: Name };

pub const Rights = struct {
    gpa: Allocator,
    conn: ?dbus.Conn = null,
    buffers: dbus.conn.Buffers = undefined,
    pending: dbus.bus.Pending(Tag, 80) = .{},
    begun: bool = false,
    all: [64]Right = undefined,
    count: usize = 0,
    films: [64]Film = undefined,
    film_count: usize = 0,
    /// What could not be done, once, for people.
    trouble: ?[]const u8 = null,

    const Tag = union(enum) { device: Device, list, film: Name, change };

    pub fn deinit(q: *Rights) void {
        q.close();
    }
    fn close(q: *Rights) void {
        const c = &(q.conn orelse return);
        c.close();
        q.buffers.free(q.gpa);
        q.conn = null;
        q.pending.clear();
    }

    /// Somebody looks.
    pub fn start(q: *Rights, env: sys.Environ) void {
        if (q.begun) return;
        q.begun = true;
        const address = dbus.conn.Address.parse(env.get("DBUS_SESSION_BUS_ADDRESS") orelse return) catch return;
        q.buffers = dbus.conn.Buffers.alloc(q.gpa, .{ .in = 64 << 10, .out = 16 << 10, .scratch = 8 << 10 }) catch return;
        var c: dbus.Conn = .init(q.buffers);
        c.connect(address) catch return q.buffers.free(q.gpa);
        q.conn = c;
        q.ask();
    }
    fn ask(q: *Rights) void {
        _ = dbus.bus.addMatch(&q.conn.?, .{ .sender = service, .interface = service, .member = "Changed" });
        for (std.enums.values(Device)) |d| q.look(d);
        q.list();
    }
    fn look(q: *Rights, device: Device) void {
        _ = q.pending.expect(q.conn.?.call(service, root, service, "Lookup", "ss", .{ devices, @tagName(device) }), .{ .device = device });
    }
    fn list(q: *Rights) void {
        _ = q.pending.expect(q.conn.?.call(service, root, service, "List", "s", .{screens}), .list);
    }

    /// Null: nobody said anything about it.
    pub fn of(q: *const Rights, device: Device, app: []const u8) ?bool {
        for (q.all[0..q.count]) |*r| if (r.device == device and eql(u8, r.app.slice(), app)) return r.may;
        return null;
    }

    // ── what a person wants ──────────────────────────────────────────────────────────────────

    /// It counts from now on, also for an app that is using it just now.
    pub fn set(q: *Rights, device: Device, app: []const u8, may: bool) void {
        q.put(device, app, may);
        const c = &(q.conn orelse return);
        var w = c.writer();
        const serial = c.nextSerial();
        wire.begin(&w, .call, 0, serial, .{ .destination = service, .path = root, .interface = service, .member = "SetPermission", .signature = "sbssas" });
        w.string(devices);
        w.boolean(true);
        w.string(@tagName(device));
        w.string(app);
        const words = w.beginArray(4);
        w.string(if (may) "yes" else "no");
        w.endArray(words);
        _ = q.pending.expect(if (c.send(&w)) serial else null, .change);
    }
    /// It has to ask again before it records the screen.
    pub fn askAgain(q: *Rights, app: []const u8) void {
        var i = q.film_count;
        while (i > 0) {
            i -= 1;
            const f = q.films[i];
            if (!eql(u8, f.app.slice(), app)) continue;
            q.dropFilm(i);
            if (q.conn) |*c| _ = q.pending.expect(c.call(service, root, service, "Delete", "ss", .{ screens, f.id.slice() }), .change);
        }
    }
    fn put(q: *Rights, device: Device, app: []const u8, may: bool) void {
        for (q.all[0..q.count]) |*r| if (r.device == device and eql(u8, r.app.slice(), app)) {
            r.may = may;
            return;
        };
        if (q.count == q.all.len) return;
        q.all[q.count] = .{ .device = device, .app = .of(app), .may = may };
        q.count += 1;
    }
    fn dropFilm(q: *Rights, i: usize) void {
        q.film_count -= 1;
        q.films[i] = q.films[q.film_count];
    }

    // ── what comes back ──────────────────────────────────────────────────────────────────────

    /// True: something is different now.
    pub fn step(q: *Rights, revents: i16) bool {
        const c = &(q.conn orelse return false);
        if (revents != 0) c.pump(revents) catch {
            q.close();
            return true;
        };
        var any = false;
        while (c.next() catch {
            q.close();
            return true;
        }) |m| any = (q.heard(&m) catch false) or any;
        return any;
    }
    fn heard(q: *Rights, m: *const wire.Message) !bool {
        if (m.kind == .reply or m.kind == .failure) return q.answered(m);
        if (!m.is(service, "Changed") or !eql(u8, m.signature, "ssbva{sas}")) return false;
        var r = m.body();
        const table = try r.string();
        const id = try r.string();
        const gone = try r.boolean();
        try r.skip(try r.variant());
        if (eql(u8, table, devices)) {
            try q.takes(std.meta.stringToEnum(Device, id) orelse return false, if (gone) null else &r);
            return true;
        }
        if (!eql(u8, table, screens)) return false;
        for (q.films[0..q.film_count], 0..) |*f, i| if (eql(u8, f.id.slice(), id)) {
            q.dropFilm(i);
            break;
        };
        if (!gone) try q.takesFilm(.of(id), &r);
        return true;
    }
    fn answered(q: *Rights, m: *const wire.Message) !bool {
        const tag = q.pending.take(m) orelse return false;
        const good = m.kind == .reply;
        var r = m.body();
        switch (tag) {
            // Nobody decided anything about it yet, and that is an error for the store.
            .device => |d| try q.takes(d, if (good and eql(u8, m.signature, "a{sas}v")) &r else null),
            .list => {
                q.film_count = 0;
                if (!good or !eql(u8, m.signature, "as")) return false;
                const end = try r.arrayEnd(4);
                while (r.pos < end) {
                    const id = try r.string();
                    _ = q.pending.expect(q.conn.?.call(service, root, service, "Lookup", "ss", .{ screens, id }), .{ .film = .of(id) });
                }
                return false;
            },
            .film => |id| {
                if (!good or !eql(u8, m.signature, "a{sas}v")) return false;
                try q.takesFilm(id, &r);
            },
            .change => {
                if (good) return false;
                q.trouble = "Couldn’t change that. Try again.";
                for (std.enums.values(Device)) |d| q.look(d);
                q.list();
            },
        }
        return true;
    }
    /// What is said about a device takes the place of what was. `said`: each app and its words.
    fn takes(q: *Rights, device: Device, said: ?*wire.Reader) !void {
        var i = q.count;
        while (i > 0) {
            i -= 1;
            if (q.all[i].device != device) continue;
            q.count -= 1;
            q.all[i] = q.all[q.count];
        }
        const r = said orelse return;
        const end = try r.arrayEnd(8);
        while (r.pos < end) {
            try r.alignTo(8);
            const app = try r.string();
            const words = try r.arrayEnd(4);
            var may = true;
            while (r.pos < words) if (eql(u8, try r.string(), "no")) {
                may = false;
            };
            q.put(device, app, may);
        }
    }
    fn takesFilm(q: *Rights, id: Name, r: *wire.Reader) !void {
        const end = try r.arrayEnd(8);
        while (r.pos < end) {
            try r.alignTo(8);
            const app = try r.string();
            const words = try r.arrayEnd(4);
            while (r.pos < words) _ = try r.string();
            if (q.film_count == q.films.len) return;
            q.films[q.film_count] = .{ .id = id, .app = .of(app) };
            q.film_count += 1;
        }
    }
    /// For pictures and tests: as if the store had said so.
    pub fn pretend(q: *Rights, all: []const Right, films: []const []const u8) void {
        for (all) |*r| q.put(r.device, r.app.slice(), r.may);
        for (films, q.films[0..films.len]) |app, *f| f.* = .{ .id = .of(app), .app = .of(app) };
        q.film_count = films.len;
    }
};

const t = std.testing;
const fakes = dbus.testing;

test "what the store says, what is changed in it, and what it refuses" {
    const S = struct {
        var mem: fakes.TestBuffers = .{};
        var q: Rights = undefined;
        var f: fakes.FakeBus = .{};
        fn hear() !bool {
            while (true) {
                const m = try fakes.nextOf(&q.conn.?);
                // The bus itself has something to say too.
                if (eql(u8, m.sender, ":1.5")) return q.heard(&m);
            }
        }
        fn rights(w: *wire.Writer, all: []const [2][]const u8) void {
            const list = w.beginArray(8);
            for (all) |a| {
                w.beginStruct();
                w.string(a[0]);
                const words = w.beginArray(4);
                w.string(a[1]);
                w.endArray(words);
            }
            w.endArray(list);
        }
        fn nothing(w: *wire.Writer) void {
            w.variant("y");
            w.byte(0);
        }
    };
    const q = &S.q;
    const f = &S.f;
    q.* = .{ .gpa = t.allocator, .begun = true };
    q.conn = @as(@typeInfo(@TypeOf(q.conn)).optional.child, undefined);
    try f.start(&q.conn.?, S.mem.buffers());
    defer f.stop(&q.conn.?);
    q.ask();
    // Nobody decided anything about cameras, and about the microphone somebody did.
    var m = try f.receiveOther();
    try t.expect(m.is(service, "Lookup"));
    f.failFrom(":1.5", &m, "org.freedesktop.portal.Error.NotFound", "");
    m = try f.receiveOther();
    var w = f.replyFrom(":1.5", &m, "a{sas}v");
    S.rights(&w, &.{ .{ "org.x.Call", "no" }, .{ "obs", "yes" } });
    S.nothing(&w);
    f.send(&w);
    m = try f.receiveOther();
    try t.expect(m.is(service, "List"));
    w = f.replyFrom(":1.5", &m, "as");
    const ids = w.beginArray(4);
    for ([_][]const u8{ "one", "two" }) |id| w.string(id);
    w.endArray(ids);
    f.send(&w);
    for (0..3) |_| _ = try S.hear();
    for (0..2) |_| {
        m = try f.receiveOther();
        w = f.replyFrom(":1.5", &m, "a{sas}v");
        S.rights(&w, &.{.{ "obs", "yes" }});
        S.nothing(&w);
        f.send(&w);
        try t.expect(try S.hear());
    }
    try t.expect(q.of(.microphone, "org.x.Call") == false and q.of(.microphone, "obs") == true);
    try t.expect(q.of(.camera, "obs") == null and q.film_count == 2);

    // Changed here, and told to the store.
    q.set(.microphone, "obs", false);
    try t.expect(q.of(.microphone, "obs") == false);
    m = try f.receiveOther();
    try t.expect(m.is(service, "SetPermission") and eql(u8, m.signature, "sbssas"));
    var r = m.body();
    try t.expectEqualStrings("devices", try r.string());
    try t.expect(try r.boolean());
    try t.expectEqualStrings("microphone", try r.string());
    try t.expectEqualStrings("obs", try r.string());
    _ = try r.arrayEnd(4);
    try t.expectEqualStrings("no", try r.string());
    // It can't: so it is asked how it really is.
    f.failFrom(":1.5", &m, "x.No", "");
    try t.expect(try S.hear());
    try t.expect(q.trouble != null);
    for (0..3) |_| {
        m = try f.receiveOther();
        f.failFrom(":1.5", &m, "x.NotFound", "");
        _ = try S.hear();
    }
    try t.expectEqual(0, q.count);

    // Another program changed something.
    w = f.signal(":1.5", root, service, "Changed", "ssbva{sas}");
    w.string("devices");
    w.string("camera");
    w.boolean(false);
    S.nothing(&w);
    S.rights(&w, &.{.{ "*", "no" }});
    f.send(&w);
    try t.expect(try S.hear());
    try t.expect(q.of(.camera, everyone) == false);

    // Each of its answers goes, and nobody else's.
    q.pretend(&.{}, &.{ "obs", "call", "obs" });
    q.askAgain("obs");
    try t.expect(q.film_count == 1 and eql(u8, q.films[0].app.slice(), "call"));
    for (0..2) |_| {
        m = try f.receiveOther();
        try t.expect(m.is(service, "Delete"));
    }
}
