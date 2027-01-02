//! One message as it is kept: what was said to us, and what its app has to be told.

const std = @import("std");
const words = @import("words.zig");
const markup = @import("markup");
const Allocator = std.mem.Allocator;

/// What an action is called with, for apps in a Flatpak.
pub const Target = union(enum) {
    none,
    words: []const u8,
    number: struct { sig: u8, bits: u64 },

    fn dupe(q: Target, a: Allocator) !Target {
        return if (q == .words) .{ .words = try a.dupe(u8, q.words) } else q;
    }
};
pub const Action = struct {
    key: []const u8,
    label: []const u8 = "",
    target: Target = .none,

    pub fn dupe(q: Action, a: Allocator) !Action {
        return .{ .key = try a.dupe(u8, q.key), .label = try a.dupe(u8, q.label), .target = try q.target.dupe(a) };
    }
};
pub const Reply = struct { hint: []const u8 = "Reply", send: []const u8 = "Send" };
/// Of a message that came through the portal: whose it is, and what they call it.
pub const Place = struct { app: []const u8, id: []const u8 };
/// A picture of `px` × `px` points.
pub const Points = struct { px: u16, pixels: []const u32 };

pub const Note = struct {
    /// All its words are in here.
    arena: std.heap.ArenaAllocator,
    /// Which news it was: it only grows. A guest that knows a later one knows this one.
    turn: u64 = 0,
    id: u32 = 0,
    app: []const u8 = "",
    name: []const u8 = "",
    /// What its sender called itself. Only the same one can write over it.
    said: []const u8 = "",
    icon: []const u8 = "",
    foreign: bool = false,
    title: []const u8 = "",
    body: markup.Words = .{},
    picture: ?Points = null,
    picture_file: []const u8 = "",
    default: ?Action = null,
    actions: []const Action = &.{},
    reply: ?Reply = null,
    urgency: words.Urgency = .normal,
    transient: bool = false,
    resident: bool = false,
    progress: bool = false,
    silent: bool = false,
    sound: []const u8 = "",
    sound_file: []const u8 = "",
    expire: i32 = -1,
    at: i64 = 0,
    on_lock: words.OnLock = .all,
    listed: bool = false,
    /// Who sent it on the bus, for as long as they are there.
    sender: []const u8 = "",
    portal: ?Place = null,
    sign: []const u8 = "",
    answers: bool = false,

    unread: bool = true,
    fresh: bool = true,
    up: bool = false,
    /// The number a shell gave it, and which guest that is.
    mine: u32 = 0,
    by: u32 = 0,
    /// When it came, by our clock. For those that are only for the moment, if nobody shows them.
    since: u64 = 0,

    pub fn make(gpa: Allocator) error{OutOfMemory}!*Note {
        const n = try gpa.create(Note);
        n.* = .{ .arena = .init(gpa) };
        return n;
    }
    pub fn destroy(n: *Note, gpa: Allocator) void {
        n.arena.deinit();
        gpa.destroy(n);
    }

    /// It is to be seen until somebody did something.
    pub fn waits(n: *const Note) bool {
        return n.urgency == .critical or n.expire == 0;
    }

    /// How it is told to this guest. What is put together for that comes from `a`.
    pub fn told(n: *const Note, a: Allocator, guest: u32) error{OutOfMemory}!words.Note {
        var marks: std.ArrayList(u8) = .empty;
        for (n.body.runs, 0..) |r, i| try marks.print(a, "{s}{d}:{d}", .{ if (i > 0) "," else "", r.end, @as(u8, @bitCast(r.look)) });
        var buttons: std.ArrayList(u8) = .empty;
        for (n.actions, 0..) |q, i| try buttons.print(a, "{s}{s}", .{ if (i > 0) "\n" else "", q.label });
        return .{
            .id = n.id,
            .app = n.app,
            .name = n.name,
            .icon = n.icon,
            .foreign = n.foreign,
            .title = n.title,
            .body = n.body.text,
            .marks = marks.items,
            .links = try std.mem.join(a, "\n", n.body.links),
            .picture = n.picture != null,
            .picture_file = n.picture_file,
            .click = n.default != null and (n.sender.len > 0 or n.portal != null),
            .buttons = buttons.items,
            .reply = if (n.reply) |r| r.hint else null,
            .send = if (n.reply) |r| r.send else "Send",
            .urgency = n.urgency,
            .transient = n.transient,
            .resident = n.resident,
            .progress = n.progress,
            .silent = n.silent,
            .sound = n.sound,
            .sound_file = n.sound_file,
            .expire = n.expire,
            .at = n.at,
            .on_lock = n.on_lock,
            .listed = n.listed,
            .unread = n.unread,
            .fresh = n.fresh,
            .up = n.up,
            .sign = n.sign,
            .answers = n.answers,
            .mine = if (n.by == guest) n.mine else 0,
        };
    }
};

/// What a shell makes of `marks` and `links` again. From `a`. What is broken in it is left out: then the words are plain.
pub fn wordsOf(a: Allocator, text: []const u8, marks: []const u8, links: []const u8) error{OutOfMemory}!markup.Words {
    const plain: markup.Words = .{ .text = text };
    var to: std.ArrayList([]const u8) = .empty;
    var lines = std.mem.tokenizeScalar(u8, links, '\n');
    while (lines.next()) |l| {
        if (!markup.opens(l) or to.items.len == 31) return plain;
        try to.append(a, l);
    }
    var runs: std.ArrayList(markup.Run) = .empty;
    var each = std.mem.tokenizeScalar(u8, marks, ',');
    var last: u16 = 0;
    while (each.next()) |m| {
        const end, const look = std.mem.cut(u8, m, ":") orelse return plain;
        const r: markup.Run = .{ .end = std.fmt.parseInt(u16, end, 10) catch return plain, .look = @bitCast(std.fmt.parseInt(u8, look, 10) catch return plain) };
        if (r.end < last or r.end > text.len or r.look.link > to.items.len) return plain;
        last = r.end;
        try runs.append(a, r);
    }
    return .{ .text = text, .runs = runs.items, .links = to.items };
}
