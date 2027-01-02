//! What was copied: the list of it, finding something in it, putting it back, and what is on the clipboard
//! now. Whatever takes long is done by the thread in work.zig; selection.zig is the line to the window program. Who
//! shows the list and asks for something (host.zig) is no business of this file.
//!
//! An app that copied something only promises it, and takes the promise with it when it ends. So each thing is
//! read at once, and when its app is gone we offer it in its place, also without a history.

const std = @import("std");
const zui = @import("zui");
const words_mod = @import("words.zig");
const file = @import("file.zig");
const work_mod = @import("work.zig");
const selection = @import("selection.zig");
const Work = work_mod.Work;
const Blob = work_mod.Blob;
const Made = work_mod.Made;
const Choices = words_mod.Choices;
const Allocator = std.mem.Allocator;
const sys = zui.os.sys;
const second = std.time.ns_per_s;

/// So long after the last change it is written, and so long after the first one at the latest.
const rest = 3 * second;
const longest = 15 * second;
/// So much may wait for that; more is written at once.
const most_waiting = 32 << 20;
/// All together on the disk, and in memory: what isn't to stay, or what the disk doesn't take. The oldest go first.
const most_on_disk = 256 << 20;
const most_in_memory = 64 << 20;
pub const Item = struct {
    number: u64,
    /// When it was copied: seconds since 1970.
    at: i64,
    /// Which copy it was. It only grows, so that a slow one still finds its place.
    turn: u64,
    facts: file.Facts,
    /// All its bytes, until they are on the disk.
    blob: ?*Blob,
    disk: enum { no, asked, yes } = .no,
    /// What is searched and shown.
    words: []const u8,
    /// It is in the list. One that isn't is only on the clipboard.
    listed: bool = false,

    pub fn from(i: *const Item) work_mod.From {
        return if (i.blob) |b| .{ .memory = b.hold() } else .{ .disk = i.number };
    }
    /// What the shell is told of it.
    pub fn told(i: *const Item) words_mod.Thing {
        return .{
            .number = i.number,
            .at = i.at,
            .what = i.facts.what,
            .words = if (i.facts.what == .picture) "" else beginning(i.words),
            .color = if (i.facts.what == .text) file.colorOf(i.words) else null,
            .w = i.facts.px[0],
            .h = i.facts.px[1],
            .preview = i.facts.form(.preview) != null,
        };
    }
};

/// As much of a text as is told, in whole letters.
fn beginning(words: []const u8) []const u8 {
    var n = @min(words.len, words_mod.most_shown);
    while (n < words.len and n > 0 and words[n] & 0xc0 == 0x80) n -= 1;
    return words[0..n];
}

pub const List = struct {
    gpa: Allocator,
    line: selection.Line = .{},
    /// Null until it begins, and in tests.
    work: ?*Work = null,
    folder: ?sys.Path = null,
    /// What the person wants. Until the shell has said so nothing is read.
    choices: Choices = .{},
    known: bool = false,
    /// Seconds since 1970. Whoever calls keeps it right.
    wall: i64 = 0,
    /// The newest first.
    items: std.ArrayList(*Item) = .empty,
    /// What was kept is in the list. Until then nothing is written.
    ready: bool = false,
    next: u64 = 1,
    /// Counts what is copied.
    turn: u64 = 0,
    /// Something is different from what was told: whoever tells it takes this back.
    news: bool = false,

    // What is on the clipboard.
    /// An app has something there.
    theirs: bool = false,
    /// The last thing that was copied, if it may be offered again.
    current: ?*Item = null,
    /// Of which copy that is.
    current_turn: u64 = 0,
    /// Up to here nothing may be offered again: it was a password, or somebody emptied the clipboard.
    gone_turn: u64 = 0,
    /// Up to here nothing comes into the list any more: it was emptied.
    cleared_turn: u64 = 0,
    /// The copy that is there now.
    there_turn: u64 = 0,
    /// What we put there.
    offered: ?*Item = null,
    /// The window program said that an app emptied it.
    emptied: bool = false,
    /// The copies that are being read.
    reads: std.ArrayList(u64) = .empty,
    /// What is there waits until one of those is done, or until we know what the person wants.
    waits: bool = false,

    save_at: ?u64 = null,
    save_from: u64 = 0,

    /// With a line to the clipboard, and a thread. `folder`: where things are kept.
    pub fn start(c: *List, folder: ?sys.Path, line: selection.Line) !void {
        c.folder = folder;
        c.line = line;
        c.work = try Work.start(c.gpa, folder);
    }
    /// What isn't on the disk yet is written first.
    pub fn deinit(c: *List) void {
        if (c.save_at != null) c.save();
        if (c.work) |w| w.stop();
        c.work = null;
        if (c.offered) |i| if (!i.listed and c.current != i) c.free(i);
        if (c.current) |i| if (!i.listed) c.free(i);
        for (c.items.items) |i| c.free(i);
        c.items.deinit(c.gpa);
        c.reads.deinit(c.gpa);
    }
    fn free(c: *List, i: *Item) void {
        c.gpa.free(i.words);
        if (i.blob) |b| b.drop();
        c.gpa.destroy(i);
    }
    /// Nobody has it any more: its file goes too.
    fn release(c: *List, i: *Item) void {
        if (i.listed or c.current == i or c.offered == i) return;
        if (i.disk != .no) c.ask(.{ .remove = i.number });
        c.free(i);
    }
    fn ask(c: *List, j: work_mod.Job) void {
        if (c.work) |w| w.ask(j) catch {};
    }

    /// What the person wants, said for the first time or anew.
    pub fn want(c: *List, p: Choices) void {
        const was = c.choices;
        c.choices = p;
        c.choices.most = std.math.clamp(p.most, 1, words_mod.most_things);
        if (!c.known) {
            c.known = true;
            if (c.work == null or !p.stay) {
                c.ask(.wipe);
                c.ready = true;
            } else c.ask(.load);
            c.fetch();
        } else if (c.ready) {
            if (p.stay != was.stay) {
                if (!p.stay) c.recall();
                c.later(true);
            }
            if (p.cleared != was.cleared) c.clear();
        }
        c.news = true;
    }

    // ── what the window program says ─────────────────────────────────────────────────────────

    pub fn heard(c: *List, e: selection.Event) void {
        switch (e) {
            .there => {
                c.emptied = false;
                c.theirs = true;
                c.turn += 1;
                c.there_turn = c.turn;
                c.waits = true;
                c.fetch();
            },
            .ours => {
                c.emptied = false;
                c.theirs = false;
            },
            .nothing => {
                c.theirs = false;
                c.waits = false;
                if (c.emptied) c.forget();
                c.emptied = false;
                c.settle();
            },
            .send => |s| {
                const i = c.offered orelse return sys.close(s.fd);
                const form = i.facts.form(s.kind) orelse return sys.close(s.fd);
                if (c.work == null) return sys.close(s.fd);
                c.ask(.{ .give = .{ .from = i.from(), .form = form, .fd = s.fd } });
            },
            .cancelled => c.unoffer(),
            .emptied => c.emptied = true,
            // The line to the shell, and what was asked for: that is for the part (host.zig).
            .shell => |fd| sys.close(fd),
            .done => {},
        }
    }
    fn unoffer(c: *List) void {
        const i = c.offered orelse return;
        c.offered = null;
        c.release(i);
    }
    /// What was there up to now doesn't come back.
    fn forget(c: *List) void {
        c.gone_turn = c.turn;
        const i = c.current orelse return;
        c.current = null;
        c.later(false);
        c.release(i);
    }
    fn setCurrent(c: *List, i: *Item, turn: u64) void {
        const was = c.current;
        c.current = i;
        c.current_turn = turn;
        if (was) |w| if (w != i) c.release(w);
    }

    /// Reads what is there, as soon as there is room for it.
    fn fetch(c: *List) void {
        if (!c.known or !c.waits or c.reads.items.len >= work_mod.most_reads) return;
        c.waits = false;
        if (c.work == null) return;
        c.reads.ensureUnusedCapacity(c.gpa, 1) catch return;
        const o = &c.line.there;
        if (o.hint != .none and !c.choices.secrets) {
            const fd = c.line.askHint() catch return c.forget();
            c.work.?.ask(.{ .hint = .{ .turn = c.there_turn, .fd = fd } }) catch return c.forget();
            return c.reads.appendAssumeCapacity(c.there_turn);
        }
        c.read(o);
    }
    fn read(c: *List, o: *const selection.Offer) void {
        const main: file.Kind, const beside: [2]file.Kind, const what: file.What = if (o.comes(.uris))
            .{ .uris, .{ .files, .text }, .files }
        else if (o.comes(.text))
            .{ .text, .{ .html, .html }, .text }
        else if (o.comes(.png))
            .{ .png, .{ .html, .html }, .picture }
        else if (o.comes(.jpeg))
            .{ .jpeg, .{ .html, .html }, .picture }
        else
            // Something only its app knows how to paste.
            return;
        var ends: [work_mod.most_ends]work_mod.End = undefined;
        ends[0] = .{ .kind = main, .fd = c.line.ask(main) catch return };
        var n: usize = 1;
        for (beside[0..if (beside[0] == beside[1]) 1 else 2]) |k| if (o.comes(k)) {
            ends[n] = .{ .kind = k, .fd = c.line.ask(k) catch break };
            n += 1;
        };
        c.work.?.ask(.{ .read = .{ .turn = c.there_turn, .what = what, .ends = ends, .count = n } }) catch return;
        c.reads.appendAssumeCapacity(c.there_turn);
    }

    /// The app is gone: what it had is offered by us.
    pub fn settle(c: *List) void {
        if (c.theirs or !c.ready or c.waits) return;
        // The last one is still on its way.
        for (c.reads.items) |t| if (t == c.there_turn) return;
        const i = c.current orelse return;
        if (c.offered != i) c.offer(i, false);
    }
    fn offer(c: *List, i: *Item, picked: bool) void {
        const was = c.offered;
        c.line.put(i.facts.forms[0..i.facts.count], if (picked) .instead else .if_empty) catch return;
        c.offered = i;
        if (was) |w| if (w != i) c.release(w);
    }

    // ── what the thread says ─────────────────────────────────────────────────────────────────

    /// Takes what it is given. A preview is for whoever asked for it, and never comes here.
    pub fn take(c: *List, n: work_mod.News) void {
        switch (n) {
            .loaded => |l| c.loaded(l),
            .made => |m| {
                c.answered(m.turn);
                if (m.thing) |thing| c.made(m.turn, thing);
                c.fetch();
                c.settle();
            },
            .hint => |h| {
                c.answered(h.turn);
                if (h.secret) {
                    if (h.turn == c.there_turn) c.forget() else c.gone_turn = @max(c.gone_turn, h.turn);
                } else if (h.turn == c.there_turn and c.theirs) {
                    if (c.reads.ensureUnusedCapacity(c.gpa, 1)) c.read(&c.line.there) else |_| {}
                }
                c.fetch();
                c.settle();
            },
            .kept => |k| {
                const i = c.find(k.number) orelse return;
                // It may be asked to stay in memory again by now.
                if (i.disk != .asked) return;
                i.disk = if (k.good) .yes else .no;
                // The disk is full, or takes nothing: memory has less room.
                if (!k.good) return c.trim();
                if (i.blob) |b| b.drop();
                i.blob = null;
            },
            .looked => unreachable,
        }
    }
    pub fn answered(c: *List, turn: u64) void {
        for (c.reads.items, 0..) |t, k| if (t == turn) {
            _ = c.reads.orderedRemove(k);
            return;
        };
    }
    /// One that is shown.
    pub fn inList(c: *const List, number: u64) ?*Item {
        return for (c.items.items) |i| {
            if (i.number == number) break i;
        } else null;
    }
    fn find(c: *const List, number: u64) ?*Item {
        for (c.items.items) |i| if (i.number == number) return i;
        for ([_]?*Item{ c.current, c.offered }) |q| if (q) |i| if (i.number == number) return i;
        return null;
    }

    fn loaded(c: *List, l: file.Loaded) void {
        var mine = l;
        defer mine.deinit(c.gpa);
        c.ready = true;
        // It was emptied while we weren't there.
        const old = if (mine.cleared) |n| n != c.choices.cleared else false;
        for (mine.list) |*o| {
            c.next = @max(c.next, o.number +| 1);
            if (old) {
                c.ask(.{ .remove = o.number });
                continue;
            }
            const i = c.gpa.create(Item) catch continue;
            i.* = .{ .number = o.number, .at = if (o.at == 0) c.wall else o.at, .turn = 0, .facts = o.facts, .blob = null, .disk = .yes, .words = o.words, .listed = true };
            c.items.append(c.gpa, i) catch {
                c.gpa.destroy(i);
                continue;
            };
            o.words = &.{};
        }
        if (old) c.later(true);
        if (!old and mine.there and c.current == null and c.gone_turn == 0 and c.items.items.len > 0 and c.turn <= 1) c.setCurrent(c.items.items[0], 0);
        c.news = true;
        c.settle();
    }

    /// An app copied this. Takes what it is given.
    pub fn made(c: *List, turn: u64, m: Made) void {
        const p = &c.choices;
        const fresh = turn > c.current_turn and turn > c.gone_turn;
        const shows = p.on and turn > c.cleared_turn and (m.facts.what != .picture or p.pictures) and (m.facts.what == .picture or m.words.len > 0);
        if (!fresh and !shows) return m.deinit(c.gpa);
        const same = for (c.items.items) |q| {
            if (q.facts.same(&m.facts)) break q;
        } else null;
        const i = same orelse blk: {
            const i = c.gpa.create(Item) catch return m.deinit(c.gpa);
            i.* = .{ .number = c.next, .at = c.wall, .turn = turn, .facts = m.facts, .blob = m.blob, .words = m.words };
            c.next += 1;
            break :blk i;
        };
        if (same != null) {
            // The first thing we hear of was there before us: that is no new copy.
            const again = turn > 1 or i.turn > 0;
            // It may come with other forms now, from another app.
            const other = !eqlForms(&i.facts, &m.facts);
            if (other) {
                if (i.disk != .no) c.ask(.{ .remove = i.number });
                if (i.blob) |b| b.drop();
                c.gpa.free(i.words);
                i.number = c.next;
                c.next += 1;
                i.disk = .no;
                i.facts = m.facts;
                i.blob = m.blob;
                i.words = m.words;
            } else m.deinit(c.gpa);
            if (shows and again and turn > i.turn) {
                i.turn = turn;
                i.at = c.wall;
                c.place(i);
            }
            if (other or again) c.later(i.blob != null);
        }
        if (fresh) c.setCurrent(i, turn);
        if (same == null and shows) {
            c.items.ensureUnusedCapacity(c.gpa, 1) catch return c.release(i);
            i.listed = true;
            c.items.insertAssumeCapacity(0, i);
            c.place(i);
            // It may be the oldest of too many itself, and is gone then.
            c.trim();
            c.later(true);
        }
        c.news = true;
    }
    fn eqlForms(a: *const file.Facts, b: *const file.Facts) bool {
        if (a.count != b.count) return false;
        for (a.forms[0..a.count], b.forms[0..b.count]) |x, y| if (x.kind != y.kind or x.len != y.len) return false;
        return true;
    }
    /// Among the others by its turn.
    fn place(c: *List, i: *Item) void {
        const k = std.mem.findScalar(*Item, c.items.items, i) orelse return;
        _ = c.items.orderedRemove(k);
        const at = for (c.items.items, 0..) |q, n| {
            if (q.turn <= i.turn) break n;
        } else c.items.items.len;
        c.items.insertAssumeCapacity(at, i);
    }
    /// Lets the oldest go, when there are too many or they are too large together. Never the newest.
    fn trim(c: *List) void {
        var all: u64 = 0;
        var in_memory: u64 = 0;
        var n: usize = 0;
        for (c.items.items) |i| {
            all += i.facts.size;
            if (i.blob != null) in_memory += i.facts.size;
            if (n > 0 and (n >= c.choices.most or all > most_on_disk or in_memory > most_in_memory)) break;
            n += 1;
        }
        while (c.items.items.len > n) c.unlist(c.items.items[c.items.items.len - 1]);
    }
    fn unlist(c: *List, i: *Item) void {
        const k = std.mem.findScalar(*Item, c.items.items, i) orelse return;
        _ = c.items.orderedRemove(k);
        i.listed = false;
        c.release(i);
    }

    // ── what the person does ─────────────────────────────────────────────────────────────────

    /// Puts it on the clipboard. An app that still has it there keeps it: it knows more forms of it.
    pub fn choose(c: *List, i: *Item) void {
        if (!(c.theirs and c.current == i and c.current_turn == c.there_turn)) {
            c.turn += 1;
            c.setCurrent(i, c.turn);
            c.waits = false;
            c.theirs = false;
            c.offer(i, true);
        } else c.turn += 1;
        i.turn = c.turn;
        i.at = c.wall;
        c.place(i);
        c.later(false);
        c.news = true;
    }

    /// What is taken out of the list goes from the clipboard too, also if it is still the app's that it was copied from: it
    /// may be a password without a mark, and would be back in the list with the next start.
    pub fn remove(c: *List, i: *Item) void {
        if (c.theirs and c.current == i and c.current_turn == c.there_turn) {
            c.line.empty() catch {};
            c.gone_turn = c.turn;
        }
        c.disown(i);
        c.unlist(i);
        c.later(false);
        c.news = true;
    }
    fn disown(c: *List, i: *Item) void {
        if (c.offered == i) {
            c.line.clear() catch {};
            c.offered = null;
        }
        if (c.current == i) c.current = null;
        c.release(i);
    }

    /// Everything goes, and what an app has on the clipboard right now with it.
    fn clear(c: *List) void {
        c.line.empty() catch {};
        if (c.current) |i| c.disown(i);
        if (c.offered) |i| c.disown(i);
        c.gone_turn = c.turn;
        c.cleared_turn = c.turn;
        while (c.items.items.len > 0) c.unlist(c.items.items[c.items.items.len - 1]);
        c.later(true);
    }

    /// From the disk into memory, the newest first, as much as may be there.
    fn recall(c: *List) void {
        var sum: u64 = 0;
        var full = false;
        var k: usize = 0;
        while (k < c.items.items.len) {
            const i = c.items.items[k];
            sum += i.facts.size;
            full = full or (k > 0 and sum > most_in_memory);
            if (full or !c.bring(i)) {
                if (c.current == i) c.current = null;
                i.disk = .no;
                c.unlist(i);
            } else k += 1;
        }
        for ([_]?*Item{ c.current, c.offered }) |q| if (q) |i| if (!i.listed) {
            _ = c.bring(i);
        };
        c.ask(.wipe);
    }
    fn bring(c: *List, i: *Item) bool {
        i.disk = .no;
        if (i.blob != null) return true;
        const size: usize = @intCast(i.facts.size);
        const room = work_mod.roomFor(c.gpa, size);
        const fd = file.openThing(&(c.folder orelse return false), i.number) catch return false;
        defer sys.close(fd);
        const bytes = room.alloc(u8, size) catch return false;
        const n = file.readAt(fd, bytes, 0) catch 0;
        i.blob = if (n == size) Blob.make(c.gpa, bytes) catch null else null;
        if (i.blob == null) room.free(bytes);
        return i.blob != null;
    }

    // ── the disk ─────────────────────────────────────────────────────────────────────────────

    /// Something is to be written. `more`: there is more than before.
    fn later(c: *List, more: bool) void {
        if (!c.choices.stay or c.work == null) return;
        const now = sys.monoNs();
        if (c.save_at == null) c.save_from = now;
        c.save_at = @min(now + rest, c.save_from + longest);
        if (!more) return;
        var waiting: u64 = 0;
        for (c.items.items) |i| if (i.disk == .no) {
            waiting += i.facts.size;
        };
        if (waiting > most_waiting) c.save_at = now;
    }
    pub fn save(c: *List) void {
        c.save_at = null;
        if (!c.choices.stay or !c.ready) return;
        const list = c.gpa.alloc(file.Entry, c.items.items.len) catch return;
        defer c.gpa.free(list);
        for (c.items.items, list) |i, *e| {
            e.* = .{ .number = i.number, .at = i.at };
            if (i.disk == .no) if (i.blob) |b| {
                i.disk = .asked;
                c.ask(.{ .keep = .{ .number = i.number, .blob = b.hold() } });
            };
        }
        const there = c.current != null and list.len > 0 and c.current == c.items.items[0];
        c.ask(.{ .order = file.packIndex(c.gpa, .{ .there = there, .cleared = c.choices.cleared, .list = list }) catch return });
    }
    /// Writes, if it is time. When it wants to be called again.
    pub fn step(c: *List, now: u64) ?u64 {
        if (c.save_at) |at| if (now >= at) c.save();
        return c.save_at;
    }

    // ── finding ──────────────────────────────────────────────────────────────────────────────

    /// What has these words in it, the newest first. Without words: all there is to show.
    pub fn look(c: *const List, words: []const u8) Look {
        return .{ .list = c, .words = std.mem.trim(u8, words, " ") };
    }
    pub const Look = struct {
        list: *const List,
        words: []const u8,
        at: usize = 0,
        seen: usize = 0,

        pub fn next(l: *Look) ?*Item {
            const p = &l.list.choices;
            if (!p.on) return null;
            while (l.at < l.list.items.items.len and l.seen < p.most) {
                const i = l.list.items.items[l.at];
                l.at += 1;
                if (i.facts.what == .picture and !p.pictures) continue;
                l.seen += 1;
                if (l.words.len == 0 or has(if (i.facts.what == .picture) "screenshot picture" else i.words, l.words)) return i;
            }
            return null;
        }
    };
};

/// Whether `words` are in there, large or small.
pub fn has(all: []const u8, words: []const u8) bool {
    for (words) |b| {
        if (b >= 0x80) break;
    } else return std.ascii.findIgnoreCase(all, words) != null;
    var i: usize = 0;
    while (i < all.len) : (i += std.unicode.utf8ByteSequenceLength(all[i]) catch 1) if (starts(all[i..], words)) return true;
    return false;
}
fn starts(all: []const u8, words: []const u8) bool {
    var a: std.unicode.Utf8Iterator = .{ .bytes = all, .i = 0 };
    var b: std.unicode.Utf8Iterator = .{ .bytes = words, .i = 0 };
    while (b.nextCodepoint()) |x| if (small(a.nextCodepoint() orelse return false) != small(x)) return false;
    return true;
}
/// The small letter of a large one, in the alphabets that have them.
fn small(c: u21) u21 {
    return switch (c) {
        'A'...'Z', 0xc0...0xd6, 0xd8...0xde, 0x391...0x3a1, 0x3a3...0x3ab, 0x410...0x42f => c + 32,
        0x400...0x40f => c + 80,
        0x100...0x12f, 0x132...0x137, 0x14a...0x177, 0x460...0x481, 0x48a...0x4bf, 0x4d0...0x52f, 0x1e00...0x1e95, 0x1ea0...0x1eff => c | 1,
        0x139...0x148, 0x179...0x17e => if (c & 1 == 1) c + 1 else c,
        0x178 => 0xff,
        0x386 => 0x3ac,
        0x388...0x38a => c + 37,
        0x38c => 0x3cc,
        0x38e, 0x38f => c + 63,
        else => c,
    };
}
