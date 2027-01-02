//! Pretend apps that send messages, on a pretend bus, with the real part between them and whoever shows them. For the
//! tests here and those of a shell, and for `bench.zig`.

const std = @import("std");
const builtin = @import("builtin");
const zui = @import("zui");
const line = @import("line");
const Part = @import("host.zig").Part;
const standard = @import("standard.zig");
const portal = @import("portal.zig");
const wire = zui.dbus.wire;
const bus = zui.dbus.bus;
const FakeBus = zui.dbus.testing.FakeBus;
const sys = zui.os.sys;
const eql = std.mem.eql;
const ms = std.time.ns_per_ms;
const second = std.time.ns_per_s;
/// Tests look for leaks; `bench.zig` measures what the program does.
const gpa = if (builtin.is_test) std.testing.allocator else std.heap.c_allocator;

pub const App = struct { id: []const u8, name: []const u8, icon: []const u8 = "" };

pub const Stage = struct {
    room: line.place.Room,
    lines: [4][160]u8 = undefined,
    block: [4:null]?[*:0]const u8 = undefined,
    part: Part,
    fake: FakeBus = .{},
    now: u64 = 1000 * second,
    /// What apps were told, one line each.
    told: std.ArrayList(u8) = .empty,
    /// The last answer to a call.
    answer: [4096]u8 = undefined,
    answer_len: usize = 0,
    /// The bus doesn't say who is there.
    mute: bool = false,
    /// Which bus this is. Another one after the part began anew: a new login, and every sender a stranger.
    guid: []const u8 = "0123456789abcdef0123456789abcdef",

    /// In place: it can't move afterwards. `installed`: the apps of this computer.
    pub fn init(s: *Stage, installed: []const App) !void {
        s.* = .{ .room = undefined, .part = undefined };
        try s.room.init();
        errdefer s.room.deinit();
        const dir = s.room.dir.slice();
        for (&s.lines, &s.block, [_][2][]const u8{ .{ "XDG_RUNTIME_DIR", "" }, .{ "XDG_STATE_HOME", "/state" }, .{ "XDG_DATA_HOME", "/data" }, .{ "XDG_DATA_DIRS", "/none" } }) |*l, *b, q| b.* = (try std.fmt.bufPrintSentinel(l, "{s}={s}{s}", .{ q[0], dir, q[1] }, 0)).ptr;
        const apps = try sys.Path.join(&.{ dir, "data/applications" });
        try sys.makePath(apps.slice(), 0o700);
        for (installed) |a| {
            var b: [600]u8 = undefined;
            var leaf: [200]u8 = undefined;
            try zui.os.private_file.replace((try sys.Path.join(&.{ apps.slice(), try std.fmt.bufPrint(&leaf, "{s}.desktop", .{a.id}) })).slice(), try std.fmt.bufPrint(&b, "[Desktop Entry]\nType=Application\nName={s}\nExec={s}\nIcon={s}\n", .{ a.name, a.id, a.icon }));
        }
        try s.start();
    }
    pub fn deinit(s: *Stage) void {
        s.stop();
        s.told.deinit(gpa);
        s.room.deinit();
    }
    pub fn env(s: *const Stage) sys.Environ {
        return .{ .block = &s.block };
    }

    /// The part begins, and ends.
    pub fn start(s: *Stage) !void {
        try s.part.init(gpa, s.env());
        errdefer s.part.deinit();
        s.part.silent = true;
        const l = &s.part.link;
        try l.prepare();
        s.fake = .{};
        try s.fake.start(&l.conn, .{ .in = l.in, .out = l.out, .scratch = l.scratch });
        l.works = true;
        l.again = null;
        s.part.now = s.now;
        s.part.begin();
        while (try s.turn()) {}
    }
    pub fn stop(s: *Stage) void {
        s.fake.stop(&s.part.link.conn);
        s.part.link.works = false;
        s.part.deinit();
    }
    /// It ends without a word: what it hadn't written is lost.
    pub fn crash(s: *Stage) void {
        s.part.kept.save_at = null;
        s.part.kept.heard_new = false;
        s.stop();
    }

    /// Everybody does what there is to do. False: there was nothing.
    pub fn turn(s: *Stage) !bool {
        var any = false;
        const conn = &s.part.link.conn;
        while (try s.fake.pending()) {
            any = true;
            const m = try s.fake.receive();
            if (eql(u8, m.member, "GetConnectionUnixProcessID")) {
                s.fake.failWith(&m, "org.freedesktop.DBus.Error.UnixProcessIdUnknown", "no");
            } else if (s.mute and eql(u8, m.member, "NameHasOwner")) {
                // Nobody answers.
            } else if (eql(u8, m.member, "GetId")) {
                var w = s.fake.reply(&m, "s");
                w.string(s.guid);
                s.fake.send(&w);
            } else if (!s.fake.serveBus(&m)) try s.heard(&m);
        }
        var fds = [_]std.os.linux.pollfd{ conn.pollfd(), .{ .fd = s.part.server.fd, .events = std.os.linux.POLL.IN, .revents = 0 } };
        try sys.poll(&fds, 0);
        if (fds[0].revents != 0 or fds[1].revents != 0) any = true;
        try conn.pump(fds[0].revents);
        _ = s.part.work(s.now);
        try conn.flush();
        return any or try s.fake.pending();
    }
    pub fn still(s: *Stage) !void {
        while (try s.turn()) {}
    }
    /// So much later, and all is still again.
    pub fn wait(s: *Stage, much: u64) !void {
        s.now += much * ms;
        try s.still();
    }

    /// An app hears something.
    fn heard(s: *Stage, m: *const wire.Message) !void {
        if (m.kind == .reply or m.kind == .failure) {
            s.answer_len = @min(m.data.len, s.answer.len);
            @memcpy(s.answer[0..s.answer_len], m.data[0..s.answer_len]);
            return;
        }
        // To everybody, except what the portal passes on.
        if (m.kind == .signal and m.destination.len == 0 and !eql(u8, m.path, portal.path)) return;
        try s.told.print(gpa, "{s} {s}", .{ m.destination, m.member });
        var r = m.body();
        for (m.signature) |c| switch (c) {
            's', 'o' => try s.told.print(gpa, " {s}", .{try r.string()}),
            'u' => try s.told.print(gpa, " {d}", .{try r.uint32()}),
            else => break,
        };
        try s.told.append(gpa, '\n');
        if (m.wantsReply()) {
            var w = s.fake.replyFrom(m.destination, m, "");
            s.fake.send(&w);
        }
    }
    /// What apps were told since the last time.
    pub fn expect(s: *Stage, words: []const u8) !void {
        try std.testing.expectEqualStrings(words, s.told.items);
        s.told.clearRetainingCapacity();
    }
    pub fn reply(s: *Stage) !wire.Message {
        return wire.parse(s.answer[0..s.answer_len]);
    }

    pub const Sent = struct {
        from: []const u8 = ":1.20",
        name: []const u8 = "Pretend",
        replaces: u32 = 0,
        icon: []const u8 = "",
        title: []const u8 = "Hello",
        body: []const u8 = "",
        actions: []const []const u8 = &.{},
        hint: []const u8 = "",
        urgency: ?u8 = null,
        transient: bool = false,
        resident: bool = false,
        value: ?i32 = null,
        silent: bool = false,
        sound: []const u8 = "",
        sound_file: []const u8 = "",
        expire: i32 = -1,
        picture: ?[6]i32 = null,
        picture_bytes: usize = 0,
    };
    /// An app sends one. Gives back the number it gets, or an error.
    pub fn send(s: *Stage, q: Sent) !u32 {
        s.post(q);
        try s.still();
        return s.numbered();
    }
    /// The number the last one got.
    pub fn numbered(s: *Stage) !u32 {
        const m = try s.reply();
        if (m.kind == .failure) return error.Refused;
        var r = m.body();
        return r.uint32();
    }
    pub fn post(s: *Stage, q: Sent) void {
        var serial: u32 = 0;
        var w = s.fake.callFrom(q.from, standard.path, standard.name, "Notify", standard.signature, &serial);
        w.string(q.name);
        w.uint32(q.replaces);
        w.string(q.icon);
        w.string(q.title);
        w.string(q.body);
        const a = w.beginArray(4);
        for (q.actions) |x| w.string(x);
        w.endArray(a);
        const h = w.beginArray(8);
        if (q.hint.len > 0) w.entry("desktop-entry", "s", q.hint);
        if (q.urgency) |u| w.entry("urgency", "y", u);
        if (q.transient) w.entry("transient", "b", true);
        if (q.resident) w.entry("resident", "b", true);
        if (q.value) |v| w.entry("value", "i", v);
        if (q.silent) w.entry("suppress-sound", "b", true);
        if (q.sound.len > 0) w.entry("sound-name", "s", q.sound);
        if (q.sound_file.len > 0) w.entry("sound-file", "s", q.sound_file);
        if (q.picture) |i| {
            w.beginStruct();
            w.string("image-data");
            w.variant("(iiibiiay)");
            w.beginStruct();
            for (i[0..3]) |v| w.int32(v);
            w.boolean(i[3] != 0);
            for (i[4..6]) |v| w.int32(v);
            const bytes = w.beginArray(1);
            for (0..q.picture_bytes) |k| w.byte(@truncate(k));
            w.endArray(bytes);
        }
        w.endArray(h);
        w.int32(q.expire);
        s.fake.send(&w);
    }
    /// A Flatpak's message, as the portal passes it on.
    pub fn portalSends(s: *Stage, app: []const u8, id: []const u8, title: []const u8, body: []const u8, action: []const u8, hints: []const []const u8) !void {
        var serial: u32 = 0;
        var w = s.fake.callFrom(":1.50", portal.path, portal.interface, "AddNotification", "ssa{sv}", &serial);
        w.string(app);
        w.string(id);
        const a = w.beginArray(8);
        w.entry("title", "s", title);
        if (body.len > 0) w.entry("body", "s", body);
        if (action.len > 0) {
            w.entry("default-action", "s", action);
            w.entry("default-action-target", "s", @as([]const u8, "here"));
        }
        if (hints.len > 0) {
            w.beginStruct();
            w.string("display-hint");
            w.variant("as");
            const list = w.beginArray(4);
            for (hints) |h| w.string(h);
            w.endArray(list);
        }
        w.endArray(a);
        s.fake.send(&w);
        try s.still();
    }
    pub fn portalRemoves(s: *Stage, app: []const u8, id: []const u8) !void {
        _ = try s.call(":1.50", portal.path, portal.interface, "RemoveNotification", "ss", .{ app, id });
    }

    pub fn call(s: *Stage, from: []const u8, path: []const u8, interface: []const u8, member: []const u8, comptime signature: []const u8, args: anytype) !wire.Message {
        var serial: u32 = 0;
        var w = s.fake.callFrom(from, path, interface, member, signature, &serial);
        inline for (0..args.len) |k| w.value(signature[k .. k + 1], args[k]);
        // What only some calls carry at the end: hints, always none here.
        if (comptime std.mem.endsWith(u8, signature, "a{sv}")) w.endArray(w.beginArray(8));
        s.fake.send(&w);
        s.answer_len = 0;
        try s.still();
        return s.reply();
    }
    pub fn leaves(s: *Stage, unique: []const u8) !void {
        var w = s.fake.signal(bus.bus_name, bus.bus_path, bus.bus_name, "NameOwnerChanged", "sss");
        for ([_][]const u8{ unique, unique, "" }) |q| w.string(q);
        s.fake.send(&w);
        try s.still();
    }
};
