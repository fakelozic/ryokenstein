//! The messages there are, newest first, and what else outlives a moment: which apps ever sent one, and which want it
//! quiet. Every app can send anything, so everything here has a limit. It knows of no bus and of no shell.

const std = @import("std");
const line = @import("line");
const words = @import("words.zig");
const Note = @import("note.zig").Note;
const Allocator = std.mem.Allocator;
const second = std.time.ns_per_s;
const eql = std.mem.eql;

/// So long after the first change it is written, with all that changed since: small things, and a new message.
pub const rest = 20 * second;
pub const soon = second;
pub const most_heard = 64;
const most_hushes = 32;

/// An app that wants no messages shown, a film for example.
const Hush = struct { number: u32, sender: line.Name };

pub const Kept = struct {
    gpa: Allocator,
    all: std.ArrayList(*Note) = .empty,
    /// Counts the news.
    turn: u64 = 0,
    next: u32 = 1,
    hushes: std.ArrayList(Hush) = .empty,
    heard: std.ArrayList([]const u8) = .empty,
    /// When the list on the disk is written next, and whether the apps are to be.
    save_at: ?u64 = null,
    heard_new: bool = false,

    pub fn deinit(k: *Kept) void {
        for (k.all.items) |n| n.destroy(k.gpa);
        for (k.heard.items) |h| k.gpa.free(h);
        k.all.deinit(k.gpa);
        k.hushes.deinit(k.gpa);
        k.heard.deinit(k.gpa);
    }

    pub fn find(k: *const Kept, id: u32) ?*Note {
        for (k.all.items) |n| if (n.id == id) return n;
        return null;
    }
    pub fn findPlace(k: *const Kept, app: []const u8, id: []const u8) ?*Note {
        for (k.all.items) |n| if (n.portal) |p| if (eql(u8, p.app, app) and eql(u8, p.id, id)) return n;
        return null;
    }
    pub fn newId(k: *Kept) u32 {
        while (true) {
            const id = k.next;
            k.next = if (k.next >= words.last_id) 1 else k.next + 1;
            if (k.find(id) == null) return id;
        }
    }

    pub fn saveIn(k: *Kept, now: u64, wait: u64) void {
        k.save_at = @min(k.save_at orelse std.math.maxInt(u64), now + wait);
    }

    /// One came, and belongs to the list from here on. With the number of one that is there, it takes its place. Gives
    /// back those that had to go for it, in `gone`: they are the caller's. When this fails, `n` still is, too.
    pub fn add(k: *Kept, n: *Note, now: u64, gone: *std.ArrayList(*Note)) error{OutOfMemory}!void {
        try k.all.ensureUnusedCapacity(k.gpa, 1);
        try gone.ensureUnusedCapacity(k.gpa, 2);
        if (!n.answers) try k.hear(n.app, n.name, n.foreign);
        k.turn += 1;
        n.turn = k.turn;
        n.since = now;
        var again = true;
        if (k.find(n.id)) |q| {
            // The same words once more, or how far something is: that is no news for the disk.
            again = !n.progress and !(eql(u8, q.title, n.title) and eql(u8, q.body.text, n.body.text));
            if (!again) n.unread = q.unread;
            // A shell that never saw the first one finds this one as new.
            if (!q.fresh) n.fresh = false;
            n.up = q.up;
            k.take(q);
            gone.appendAssumeCapacity(q);
        }
        k.all.insertAssumeCapacity(0, n);
        if (k.all.items.len > words.most) {
            const old = k.surplus();
            k.take(old);
            gone.appendAssumeCapacity(old);
        }
        k.saveIn(now, if (again and !n.transient) soon else rest);
    }
    /// Takes it out of the list. It is the caller's.
    pub fn take(k: *Kept, n: *Note) void {
        _ = k.all.orderedRemove(std.mem.findScalar(*Note, k.all.items, n) orelse return);
    }

    /// The oldest one of the app that has the most.
    fn surplus(k: *const Kept) *Note {
        var best: *Note = k.all.items[k.all.items.len - 1];
        var count: usize = 0;
        for (k.all.items) |n| {
            var c: usize = 0;
            var last = n;
            for (k.all.items) |q| if (eql(u8, q.app, n.app)) {
                c += 1;
                last = q;
            };
            if (c >= count) {
                count = c;
                best = last;
            }
        }
        return best;
    }

    /// An app sent something, `name` is what it is called.
    pub fn hear(k: *Kept, id: []const u8, name: []const u8, foreign: bool) error{OutOfMemory}!void {
        // What it was called before it was an app of this computer: it would stand there twice.
        if (!foreign and !eql(u8, name, id)) for (k.heard.items, 0..) |h, i| if (eql(u8, h, name)) {
            k.gpa.free(k.heard.orderedRemove(i));
            k.heard_new = true;
            break;
        };
        if (id.len == 0 or id.len > 200 or k.heard.items.len >= most_heard) return;
        for (k.heard.items) |h| if (eql(u8, h, id)) return;
        try k.learn(id);
        k.heard_new = true;
    }
    pub fn learn(k: *Kept, id: []const u8) error{OutOfMemory}!void {
        const mine = try k.gpa.dupe(u8, id);
        errdefer k.gpa.free(mine);
        try k.heard.append(k.gpa, mine);
    }

    // ── asking for quiet ─────────────────────────────────────────────────────────────────────

    /// Null: too many already.
    pub fn hush(k: *Kept, sender: []const u8) ?u32 {
        if (k.hushes.items.len == most_hushes) return null;
        var number: u32 = 1;
        for (k.hushes.items) |h| number = @max(number, h.number +| 1);
        k.hushes.append(k.gpa, .{ .number = number, .sender = .of(sender) }) catch return null;
        return number;
    }
    /// Only whoever asked can take it back. Without a number: all of theirs. True: there was something.
    pub fn unhush(k: *Kept, number: ?u32, sender: []const u8) bool {
        const before = k.hushes.items.len;
        var i = before;
        while (i > 0) {
            i -= 1;
            const h = &k.hushes.items[i];
            if (eql(u8, h.sender.slice(), sender) and (number == null or number.? == h.number)) _ = k.hushes.orderedRemove(i);
        }
        return k.hushes.items.len != before;
    }
};
