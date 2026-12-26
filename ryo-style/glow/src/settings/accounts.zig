//! Who has an account on this PC, and what each is called: the service every desktop asks for that (AccountsService).
//! It isn't asked before somebody looks at the page "Users", and it asks for a password itself where one is needed
//! (polkit). Without it there is only who is logged in, by the name the system has.

const std = @import("std");
const zui = @import("zui");
const Name = @import("../app.zig").Name;
const nameOf = @import("../lock/state.zig").nameOf;
const dbus = zui.dbus;
const wire = dbus.wire;
const sys = zui.os.sys;
const linux = std.os.linux;
const Allocator = std.mem.Allocator;

const service = "org.freedesktop.Accounts";
const root = "/org/freedesktop/Accounts";
const user_i = "org.freedesktop.Accounts.User";
const props_i = dbus.bus.properties_interface;
/// A name is typed, and may be as long as this.
pub const most_name = 100;

pub const Person = struct {
    path: Name = .{},
    uid: u32 = 0,
    login: Name = .{},
    /// What people call them.
    name: Name = .{},
    /// A picture of them, by its file. Empty: none.
    picture: Name = .{},
    /// Can use sudo.
    trusted: bool = false,
    /// What was told of them is here.
    known: bool = false,
};

pub const Accounts = struct {
    gpa: Allocator,
    conn: ?dbus.Conn = null,
    buffers: dbus.conn.Buffers = undefined,
    pending: dbus.bus.Pending(Tag, 40) = .{},
    /// It was asked for once, whether it is there or not.
    begun: bool = false,
    /// The first one is who is logged in.
    all: [24]Person = undefined,
    count: usize = 0,
    /// What could not be done, once, for people.
    trouble: ?[]const u8 = null,

    const Tag = union(enum) { mine, list, one: Name, name: Name, picture };

    pub fn init(gpa: Allocator) Accounts {
        return .{ .gpa = gpa };
    }
    pub fn deinit(q: *Accounts) void {
        q.close();
    }
    fn close(q: *Accounts) void {
        const c = &(q.conn orelse return);
        c.close();
        q.buffers.free(q.gpa);
        q.conn = null;
        q.pending.clear();
        // Nobody answers for them any more.
        q.count = @min(q.count, 1);
        q.all[0].path = .{};
    }

    /// Somebody looks. `live`: without it (in the tests) nobody is asked.
    pub fn start(q: *Accounts, env: sys.Environ, live: bool) void {
        if (q.begun) return;
        q.begun = true;
        q.myself();
        if (!live) return;
        _ = sys.stat("/usr/share/dbus-1/system-services/" ++ service ++ ".service", true) catch return;
        const address = dbus.conn.Address.parse(env.get("DBUS_SYSTEM_BUS_ADDRESS") orelse "unix:path=/run/dbus/system_bus_socket") catch return;
        q.buffers = dbus.conn.Buffers.alloc(q.gpa, .{ .in = 64 << 10, .out = 8 << 10, .scratch = 8 << 10 }) catch return;
        var c: dbus.Conn = .init(q.buffers);
        c.connect(address) catch return q.buffers.free(q.gpa);
        q.conn = c;
        q.ask();
    }
    fn myself(q: *Accounts) void {
        const who: @import("../who.zig").Who = .look();
        q.all[0] = .{ .uid = linux.getuid(), .login = who.login, .name = who.name, .trusted = who.sudo };
        q.count = 1;
    }
    fn ask(q: *Accounts) void {
        const c = &q.conn.?;
        _ = dbus.bus.addMatch(c, .{ .sender = service, .interface = service });
        _ = dbus.bus.addMatch(c, .{ .sender = service, .interface = user_i, .member = "Changed" });
        _ = q.pending.expect(c.call(service, root, service, "FindUserById", "x", .{@as(i64, q.all[0].uid)}), .mine);
        _ = q.pending.expect(c.call(service, root, service, "ListCachedUsers", "", .{}), .list);
    }
    fn look(q: *Accounts, path: []const u8) void {
        _ = q.pending.expect(q.conn.?.call(service, path, props_i, "GetAll", "s", .{user_i}), .{ .one = .of(path) });
    }

    pub fn me(q: *Accounts) *Person {
        return &q.all[0];
    }
    /// Everybody else.
    pub fn others(q: *const Accounts) []const Person {
        return q.all[@min(1, q.count)..q.count];
    }

    // ── what a person wants ──────────────────────────────────────────────────────────────────

    /// What they are called. It is theirs, so nobody is asked for a password.
    pub fn rename(q: *Accounts, to: []const u8) void {
        const m = q.me();
        const was = m.name;
        m.name = .of(to);
        const c = &(q.conn orelse return);
        _ = q.pending.expect(c.call(service, m.path.slice(), user_i, "SetRealName", "s", .{to}), .{ .name = was });
    }
    /// The service makes its own copy of the file. Empty: no picture.
    pub fn picture(q: *Accounts, file: []const u8) void {
        const m = q.me();
        const c = &(q.conn orelse return);
        _ = q.pending.expect(c.call(service, m.path.slice(), user_i, "SetIconFile", "s", .{file}), .picture);
    }
    /// Whether it can be changed at all.
    pub fn can(q: *const Accounts) bool {
        return q.count > 0 and q.all[0].path.len > 0;
    }

    // ── what comes back ──────────────────────────────────────────────────────────────────────

    /// True: something is different now.
    pub fn step(q: *Accounts, revents: i16) bool {
        const c = &(q.conn orelse return false);
        if (revents != 0) c.pump(revents) catch {
            q.close();
            return true;
        };
        var any = false;
        while (c.next() catch {
            q.close();
            return true;
        }) |m| any = q.hear(&m) or any;
        return any;
    }
    fn hear(q: *Accounts, m: *const wire.Message) bool {
        return q.heard(m) catch false;
    }
    fn heard(q: *Accounts, m: *const wire.Message) !bool {
        if (m.kind == .reply or m.kind == .failure) return q.answered(m);
        if (m.is(user_i, "Changed")) {
            q.look(m.path);
            return false;
        }
        if (!std.mem.eql(u8, m.signature, "o")) return false;
        var r = m.body();
        if (m.is(service, "UserAdded")) q.look(try r.objectPath());
        if (m.is(service, "UserDeleted")) {
            const path = try r.objectPath();
            for (q.others(), 1..) |*p, i| if (std.mem.eql(u8, p.path.slice(), path)) {
                std.mem.copyForwards(Person, q.all[i .. q.count - 1], q.all[i + 1 .. q.count]);
                q.count -= 1;
                return true;
            };
        }
        return false;
    }

    fn answered(q: *Accounts, m: *const wire.Message) !bool {
        const tag = q.pending.take(m) orelse return false;
        const good = m.kind == .reply;
        var r = m.body();
        switch (tag) {
            .mine => {
                if (!good or !std.mem.eql(u8, m.signature, "o")) return false;
                q.me().path = .of(try r.objectPath());
                q.look(q.me().path.slice());
                return true;
            },
            .list => {
                if (!good or !std.mem.eql(u8, m.signature, "ao")) return false;
                const end = try r.arrayEnd(4);
                while (r.pos < end) {
                    const path = try r.objectPath();
                    if (!std.mem.eql(u8, path, q.me().path.slice())) q.look(path);
                }
                return false;
            },
            .one => |path| return good and std.mem.eql(u8, m.signature, "a{sv}") and try q.isNow(path.slice(), &r),
            .name => |was| {
                if (good) return false;
                q.me().name = was;
                q.trouble = "Couldn’t change your name. Try again.";
            },
            .picture => {
                // Ours shows it all the same: only other desktops don't.
                if (!good and !@import("builtin").is_test) std.log.warn("the accounts service didn't take the picture: {s}", .{m.error_name});
                return false;
            },
        }
        return true;
    }

    fn isNow(q: *Accounts, path: []const u8, r: *wire.Reader) !bool {
        var p: Person = .{ .path = .of(path), .known = true };
        var whole: Name = .{};
        var system = false;
        const end = try r.arrayEnd(8);
        while (r.pos < end) {
            try r.alignTo(8);
            const key = std.meta.stringToEnum(enum { Uid, UserName, RealName, IconFile, AccountType, SystemAccount }, try r.string());
            const sig = try r.variant();
            const want: []const u8 = if (key) |k| switch (k) {
                .Uid => "t",
                .AccountType => "i",
                .SystemAccount => "b",
                else => "s",
            } else "";
            if (!std.mem.eql(u8, sig, want)) {
                try r.skip(sig);
                continue;
            }
            switch (key.?) {
                .Uid => p.uid = std.math.cast(u32, try r.uint64()) orelse return false,
                .UserName => p.login = .of(try r.string()),
                .RealName => whole = .of(try r.string()),
                .IconFile => {
                    const file = try r.string();
                    // It names one also when there is none.
                    if (file.len > 0 and file.len <= p.picture.buf.len and file[0] == '/') {
                        const at = try sys.Path.from(file);
                        if (sys.stat(at.z(), true)) |_| p.picture = .of(file) else |_| {}
                    }
                },
                .AccountType => p.trusted = try r.int32() == 1,
                .SystemAccount => system = try r.boolean(),
            }
        }
        p.name = nameOf(whole.slice(), p.login.slice());
        if (std.mem.eql(u8, path, q.me().path.slice())) {
            q.all[0] = p;
            return true;
        }
        if (system or p.login.len == 0) return false;
        for (q.all[1..q.count]) |*o| if (std.mem.eql(u8, o.path.slice(), path)) {
            o.* = p;
            return true;
        };
        if (q.count == q.all.len) return false;
        q.all[q.count] = p;
        q.count += 1;
        return true;
    }
};

const t = std.testing;
const fakes = dbus.testing;

test "the people of this PC, as the service tells them" {
    const S = struct {
        var mem: fakes.TestBuffers = .{};
        var q: Accounts = undefined;
        var f: fakes.FakeBus = .{};
        fn hearAll() !bool {
            while (true) {
                const m = try fakes.nextOf(&q.conn.?);
                if (q.hear(&m)) return true;
            }
        }
        fn tell(m: *const wire.Message, uid: u64, login: []const u8, name: []const u8, system: bool) void {
            var w = f.replyFrom(":1.7", m, "a{sv}");
            const all = w.beginArray(8);
            w.entry("Uid", "t", uid);
            w.entry("UserName", "s", login);
            w.entry("RealName", "s", name);
            w.entry("IconFile", "s", if (uid == 1001) @as([]const u8, "/nowhere/face") else "/etc/hostname");
            w.entry("AccountType", "i", @as(i32, if (system) 0 else 1));
            w.entry("SystemAccount", "b", system);
            w.entry("Language", "s", "");
            w.endArray(all);
            f.send(&w);
        }
    };
    const q = &S.q;
    const f = &S.f;
    q.* = .init(t.allocator);
    // Without the service there is still who is logged in.
    q.start(.{ .block = &.{null} }, false);
    try t.expect(q.count == 1 and q.me().uid == linux.getuid() and q.me().name.len > 0 and !q.can());
    q.rename("Nobody hears it");
    q.conn = @as(@typeInfo(@TypeOf(q.conn)).optional.child, undefined);
    try f.start(&q.conn.?, S.mem.buffers());
    defer f.stop(&q.conn.?);
    q.ask();
    var m = try f.receiveOther();
    try t.expect(m.is(service, "FindUserById"));
    var w = f.replyFrom(":1.7", &m, "o");
    w.string("/u/me");
    f.send(&w);
    m = try f.receiveOther();
    try t.expect(m.is(service, "ListCachedUsers"));
    w = f.replyFrom(":1.7", &m, "ao");
    const all = w.beginArray(4);
    for ([_][]const u8{ "/u/me", "/u/sam", "/u/print" }) |p| w.string(p);
    w.endArray(all);
    f.send(&w);
    try t.expect(try S.hearAll() and q.can());
    m = try f.receiveOther();
    try t.expect(m.is(props_i, "GetAll") and std.mem.eql(u8, m.path, "/u/me"));
    S.tell(&m, linux.getuid(), "ann", "Ann Lee,,,", false);
    try t.expect(try S.hearAll());
    try t.expect(q.me().trusted and q.me().known);
    try t.expectEqualStrings("Ann Lee", q.me().name.slice());
    try t.expectEqualStrings("/etc/hostname", q.me().picture.slice());
    m = try f.receiveOther();
    S.tell(&m, 1001, "sam", "", false);
    try t.expect(try S.hearAll());
    m = try f.receiveOther();
    S.tell(&m, 30, "print", "Printer", true);
    // Somebody else changed something: it is looked at again.
    var sig = f.signal(":1.7", "/u/sam", user_i, "Changed", "");
    f.send(&sig);
    for (0..2) |_| {
        const n = try fakes.nextOf(&q.conn.?);
        try t.expect(!q.hear(&n));
    }
    try t.expectEqual(1, q.others().len);
    try t.expectEqualStrings("sam", q.others()[0].name.slice());
    try t.expectEqual(0, q.others()[0].picture.len);
    m = try f.receiveOther();
    S.tell(&m, 1001, "sam", "Sam", false);
    try t.expect(try S.hearAll());
    try t.expect(q.others().len == 1 and std.mem.eql(u8, q.others()[0].name.slice(), "Sam"));

    // What wasn't changed after all is as it was.
    q.rename("Annie");
    try t.expectEqualStrings("Annie", q.me().name.slice());
    m = try f.receiveOther();
    try t.expect(m.is(user_i, "SetRealName"));
    f.failFrom(":1.7", &m, "x.No", "");
    try t.expect(try S.hearAll());
    try t.expect(q.trouble != null and std.mem.eql(u8, q.me().name.slice(), "Ann Lee"));

    sig = f.signal(":1.7", root, service, "UserDeleted", "o");
    sig.string("/u/sam");
    f.send(&sig);
    try t.expect(try S.hearAll());
    try t.expectEqual(0, q.others().len);
}
