//! What is kept on the disk: the list of messages, so that it survives a restart, and which apps ever sent one, for
//! Settings. Both are only for this account, and written rarely. Nothing in them is believed when they are read.

const std = @import("std");
const zui = @import("zui");
const words = @import("words.zig");
const markup = @import("markup");
const note = @import("note.zig");
const Kept = @import("kept.zig").Kept;
const most_heard = @import("kept.zig").most_heard;
const Note = note.Note;
const sys = zui.os.sys;
const private_file = zui.os.private_file;
const Allocator = std.mem.Allocator;

/// Numbers given out since it was last written are lost with an accident. An app may still know them.
const numbers_lost = 1000;
/// More than the most that is ever written.
const most_bytes = 4 << 20;

const List = struct {
    /// Which bus the senders were on: on another one they are strangers.
    bus: []const u8 = "",
    next: u32 = 1,
    notes: []const One = &.{},

    const One = struct {
        id: u32 = 0,
        app: []const u8 = "",
        name: []const u8 = "",
        said: []const u8 = "",
        icon: []const u8 = "",
        foreign: bool = false,
        title: []const u8 = "",
        body: []const u8 = "",
        runs: []const [2]u16 = &.{},
        links: []const []const u8 = &.{},
        default: ?[]const u8 = null,
        target: ?[]const u8 = null,
        at: i64 = 0,
        unread: bool = false,
        sender: []const u8 = "",
        portal: ?[2][]const u8 = null,
        actions: []const Act = &.{},
        reply: ?[2][]const u8 = null,
        resident: bool = false,
        on_lock: words.OnLock = .all,
        critical: bool = false,
        /// It was at the edge of the screen until somebody does something, and nobody did.
        waits: bool = false,
        sign: []const u8 = "",
        answers: bool = false,
    };
    const Act = struct { key: []const u8 = "", label: []const u8 = "", target: ?[]const u8 = null };
};
const Heard = struct { notify: []const []const u8 = &.{} };

pub const list_leaf = "notifications.zon";
pub const heard_leaf = "heard.zon";

fn pathOf(env: sys.Environ, leaf: []const u8) ?sys.Path {
    const folder = (sys.appFolder(env, "XDG_STATE_HOME", ".local/state", "ryo") catch return null) orelse return null;
    return sys.Path.join(&.{ folder.slice(), leaf }) catch null;
}

fn write(env: sys.Environ, gpa: Allocator, leaf: []const u8, what: anytype) !void {
    const path = pathOf(env, leaf) orelse return;
    var out: std.Io.Writer.Allocating = .init(gpa);
    defer out.deinit();
    std.zon.stringify.serialize(what, .{ .whitespace = false }, &out.writer) catch return error.OutOfMemory;
    try sys.makePath(path.parent().?, 0o700);
    try private_file.replaceQuick(path.slice(), out.written());
}

/// Writes what is due. `all`: everything, because we end.
pub fn step(k: *Kept, env: sys.Environ, bus: []const u8, now: u64, all: bool) void {
    if (k.save_at) |at| if (all or now >= at) {
        k.save_at = null;
        save(k, env, bus) catch {};
    };
    if (k.heard_new) {
        k.heard_new = false;
        write(env, k.gpa, heard_leaf, Heard{ .notify = k.heard.items }) catch {};
    }
}

fn save(k: *const Kept, env: sys.Environ, bus: []const u8) !void {
    var arena: std.heap.ArenaAllocator = .init(k.gpa);
    defer arena.deinit();
    const a = arena.allocator();
    var list: std.ArrayList(List.One) = .empty;
    for (k.all.items) |n| {
        // What was only for the moment is gone when we come back.
        if (n.transient) continue;
        const runs = try a.alloc([2]u16, n.body.runs.len);
        for (runs, n.body.runs) |*r, q| r.* = .{ q.end, @as(u8, @bitCast(q.look)) };
        var acts: std.ArrayList(List.Act) = .empty;
        for (n.actions) |q| if (q.target != .number) try acts.append(a, .{ .key = q.key, .label = q.label, .target = if (q.target == .words) q.target.words else null });
        const act: ?note.Action = if (n.default) |d| (if (d.target == .number) null else d) else null;
        try list.append(a, .{
            .id = n.id,
            .app = n.app,
            .name = n.name,
            .said = n.said,
            .icon = n.icon,
            .foreign = n.foreign,
            .title = n.title,
            .body = n.body.text,
            .runs = runs,
            .links = n.body.links,
            .default = if (act) |d| d.key else null,
            .target = if (act) |d| (if (d.target == .words) d.target.words else null) else null,
            .at = n.at,
            .unread = n.unread,
            .sender = n.sender,
            .portal = if (n.portal) |p| .{ p.app, p.id } else null,
            .actions = acts.items,
            .reply = if (n.reply) |r| .{ r.hint, r.send } else null,
            .resident = n.resident,
            .on_lock = n.on_lock,
            .critical = n.urgency == .critical,
            .waits = n.waits() and n.up,
            .sign = n.sign,
            .answers = n.answers,
        });
    }
    try write(env, k.gpa, list_leaf, List{ .bus = bus, .next = k.next, .notes = list.items });
}

/// What was there the last time. Gives back which bus it was on; from `a`.
pub fn load(k: *Kept, env: sys.Environ, a: Allocator) []const u8 {
    if (read(env, a, heard_leaf, Heard)) |h| for (h.notify[0..@min(h.notify.len, most_heard)]) |id| {
        if (id.len > 0 and id.len <= 200) k.learn(id) catch return "";
    };
    const l = read(env, a, list_leaf, List) orelse return "";
    for (l.notes[0..@min(l.notes.len, words.most)]) |o| {
        const n = Note.make(k.gpa) catch return "";
        const good = if (fill(n, o, l.bus.len > 0)) |_| k.find(n.id) == null else |_| false;
        if (good) if (k.all.append(k.gpa, n)) |_| continue else |_| {};
        n.destroy(k.gpa);
    }
    // The newest is the first, and the last one said.
    for (k.all.items, 0..) |n, i| n.turn = k.turn + k.all.items.len - i;
    k.turn += k.all.items.len;
    k.next = if (l.next > words.last_id - numbers_lost) 1 else @max(1, l.next + numbers_lost);
    return l.bus;
}

fn read(env: sys.Environ, a: Allocator, leaf: []const u8, comptime T: type) ?T {
    const path = pathOf(env, leaf) orelse return null;
    const bytes = private_file.readAlloc(a, path.z(), most_bytes, null) catch return null;
    const source = a.dupeSentinel(u8, bytes, 0) catch return null;
    if (!zui.os.zon.readable(source)) return null;
    @setEvalBranchQuota(4000);
    var wrong: std.zon.parse.Diagnostics = undefined;
    // A file nobody can read is as none.
    return std.zon.parse.fromSlice(T, .{ .gpa = a, .arena = a, .source = source, .diagnostics = &wrong, .ignore_unknown_fields = true }) catch null;
}

fn fill(n: *Note, o: List.One, known_bus: bool) !void {
    const a = n.arena.allocator();
    if (o.id == 0 or o.id > words.last_id or o.app.len == 0 or o.app.len > 256 or o.title.len > 1000 or o.body.len > 8000 or o.links.len > 31) return error.Bad;
    // All of it together has to fit into one line, however it is written there.
    for ([_][]const u8{ o.name, o.said, o.icon, o.sign }) |w| if (w.len > 1000) return error.Bad;
    for ([_][]const u8{ o.app, o.name, o.title, o.body }) |w| if (!std.unicode.utf8ValidateSlice(w)) return error.Bad;
    if (o.runs.len > 400) return error.Bad;
    const runs = try a.alloc(markup.Run, o.runs.len);
    var end: u16 = 0;
    for (runs, o.runs) |*r, q| {
        if (q[0] < end or q[0] > o.body.len or q[1] > 255) return error.Bad;
        end = q[0];
        r.* = .{ .end = q[0], .look = @bitCast(@as(u8, @intCast(q[1]))) };
        if (r.look.link > o.links.len) return error.Bad;
    }
    const links = try a.alloc([]const u8, o.links.len);
    var all: usize = 0;
    for (links, o.links) |*l, q| {
        all += q.len;
        if (!markup.opens(q) or all > 8000) return error.Bad;
        l.* = try a.dupe(u8, q);
    }
    n.id = o.id;
    n.app = try a.dupe(u8, o.app);
    n.name = try a.dupe(u8, o.name);
    n.said = try a.dupe(u8, o.said);
    n.icon = try a.dupe(u8, o.icon);
    n.foreign = o.foreign;
    n.title = try a.dupe(u8, o.title);
    n.body = .{ .text = try a.dupe(u8, o.body), .runs = runs, .links = links };
    if (o.default) |d| n.default = .{ .key = try a.dupe(u8, d), .target = if (o.target) |t| .{ .words = try a.dupe(u8, t) } else .none };
    n.at = o.at;
    n.unread = o.unread;
    if (known_bus) n.sender = try a.dupe(u8, o.sender);
    if (o.actions.len > words.most_actions) return error.Bad;
    const acts = try a.alloc(note.Action, o.actions.len);
    for (acts, o.actions) |*q, w| {
        if (w.label.len > 200 or !std.unicode.utf8ValidateSlice(w.label) or std.mem.findScalar(u8, w.label, '\n') != null) return error.Bad;
        q.* = .{ .key = try a.dupe(u8, w.key), .label = try a.dupe(u8, w.label), .target = if (w.target) |x| .{ .words = try a.dupe(u8, x) } else .none };
    }
    n.actions = acts;
    if (o.reply) |r| {
        for (r) |w| if (w.len > 200 or !std.unicode.utf8ValidateSlice(w)) return error.Bad;
        n.reply = .{ .hint = try a.dupe(u8, r[0]), .send = try a.dupe(u8, r[1]) };
    }
    n.resident = o.resident;
    n.on_lock = o.on_lock;
    n.sign = try a.dupe(u8, o.sign);
    n.answers = o.answers;
    if (o.critical) n.urgency = .critical;
    n.up = o.waits;
    // How long it wanted to be shown isn't written down, only that it waits.
    if (o.waits and !o.critical) n.expire = 0;
    n.fresh = false;
    if (o.portal) |p| n.portal = .{ .app = try a.dupe(u8, p[0]), .id = try a.dupe(u8, p[1]) };
}
