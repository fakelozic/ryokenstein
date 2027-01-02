//! What was copied, for the search: it asks on the session bus by words, as GNOME's shell asks its apps
//! (`org.gnome.Shell.SearchProvider2`), and has one of them pasted.
//!
//! What was copied is nobody else's business. An app in a Flatpak can't ask at all, since the bus doesn't let it; of the others
//! only the search is told anything: the program `scout` in the folder of the window program, which started us.

const std = @import("std");
const zui = @import("zui");
const list = @import("list.zig");
const List = list.List;
const Part = @import("host.zig").Part;
const Unique = @import("bus").Unique;
const wire = zui.dbus.wire;
const bus = zui.dbus.bus;
const linux = std.os.linux;

pub const name = "org.ryokenstein.Clipboard";
pub const path = "/org/ryokenstein/Clipboard";
const program = "scout";
/// The newest of those that fit.
const most = 4;
/// So much of a text is told.
const most_told = 400;
/// So much of it stands before the first word that was found, if that is further in.
const lead = 24;

pub const interface: bus.Interface = .{
    .name = "org.gnome.Shell.SearchProvider2",
    .methods = &.{
        .{ .name = "GetInitialResultSet", .in = "as", .out = "as", .handler = initial },
        .{ .name = "GetSubsearchResultSet", .in = "asas", .out = "as", .handler = narrower },
        .{ .name = "GetResultMetas", .in = "as", .out = "aa{sv}", .handler = metas },
        .{ .name = "ActivateResult", .in = "sasu", .handler = activate },
        .{ .name = "LaunchSearch", .in = "asu", .handler = launch },
    },
};

/// The words asked for, kept until the bus has said who asks.
const Words = struct {
    buf: [1024]u8 = undefined,
    len: usize = 0,

    fn read(r: *wire.Reader) wire.Error!Words {
        var w: Words = .{};
        const end = try r.arrayEnd(4);
        while (r.pos < end) {
            const s = std.mem.trim(u8, try r.string(), " ");
            // More than this nobody types.
            if (s.len == 0 or w.len + s.len + 1 > w.buf.len) continue;
            @memcpy(w.buf[w.len..][0..s.len], s);
            w.buf[w.len + s.len] = 0;
            w.len += s.len + 1;
        }
        return w;
    }
    fn each(w: *const Words) std.mem.TokenIterator(u8, .scalar) {
        return std.mem.tokenizeScalar(u8, w.buf[0..w.len], 0);
    }
};

pub const Search = struct {
    /// Somebody who was looked at, and is the search.
    known: Unique = .{},
    /// Who asked before that was clear. One at a time: there is one search.
    waits: ?struct { caller: bus.Caller, words: Words } = null,
    /// Which question to the bus is about the one who waits.
    number: u32 = 0,
    /// What was asked for last, for where a text begins.
    words: Words = .{},
    /// Only for tests: whoever asks is the search.
    anybody: bool = false,

    /// The bus says which process it is.
    pub fn told(f: *Search, s: *Part, number: u32, process: ?u32) void {
        if (number != f.number) return;
        const w = f.waits orelse return;
        f.waits = null;
        if (!f.anybody and !isSearch(process orelse 0)) return w.caller.fail(&s.link.conn, bus.errors.access_denied, "only for the search");
        f.known = .of(w.caller.sender());
        f.words = w.words;
        var out = w.caller.reply(&s.link.conn, "as");
        numbers(&s.list, &f.words, &out);
        _ = s.link.conn.send(&out);
    }
    pub fn left(f: *Search, unique: []const u8) void {
        if (std.mem.eql(u8, f.known.slice(), unique)) f.known = .{};
        if (f.waits) |*w| if (std.mem.eql(u8, w.caller.sender(), unique)) {
            f.waits = null;
        };
    }
};

fn isSearch(process: u32) bool {
    var mine: [4096]u8 = undefined;
    var its: [4096]u8 = undefined;
    var at: [40]u8 = undefined;
    const own = link(std.fmt.bufPrintSentinel(&at, "/proc/{d}/exe", .{linux.getppid()}, 0) catch return false, &mine) orelse return false;
    const other = link(std.fmt.bufPrintSentinel(&at, "/proc/{d}/exe", .{process}, 0) catch return false, &its) orelse return false;
    return same(own, other);
}
fn same(own: []const u8, other: []const u8) bool {
    return std.mem.eql(u8, std.fs.path.basename(other), program) and std.mem.eql(u8, std.fs.path.dirname(own) orelse return false, std.fs.path.dirname(other) orelse return false);
}
fn link(at: [:0]const u8, buf: *[4096]u8) ?[]const u8 {
    const n = linux.readlink(at.ptr, buf, buf.len);
    return if (linux.errno(n) == .SUCCESS) buf[0..n] else null;
}

fn initial(ctx: *anyopaque, call: *bus.Call) wire.Error!void {
    return look(@ptrCast(@alignCast(ctx)), call);
}
fn narrower(ctx: *anyopaque, call: *bus.Call) wire.Error!void {
    // All is looked through again. It is little.
    try call.args.skip("as");
    return look(@ptrCast(@alignCast(ctx)), call);
}
fn look(s: *Part, call: *bus.Call) wire.Error!void {
    const f = &s.search;
    const words: Words = try .read(&call.args);
    if (f.known.len > 0 and std.mem.eql(u8, f.known.slice(), call.message.sender)) {
        f.words = words;
        var w = call.reply("as");
        numbers(&s.list, &f.words, &w);
        _ = call.send(&w);
        return;
    }
    // Typed on before the bus had answered: the later words count.
    const again = if (f.waits) |*w| std.mem.eql(u8, w.caller.sender(), call.message.sender) else false;
    if (f.waits) |*w| (if (again) w.caller else call.later()).fail(&s.link.conn, bus.errors.failed, "somebody else is being answered");
    if (f.waits != null and !again) return;
    f.waits = .{ .caller = call.later(), .words = words };
    if (again) return;
    f.number +%= 1;
    const serial = s.link.conn.call(bus.bus_name, bus.bus_path, bus.bus_name, "GetConnectionUnixProcessID", "s", .{call.message.sender});
    if (!s.pending.expectFromBus(serial, .{ .search = f.number })) f.told(s, f.number, null);
}

/// Which ones have all the words in them, the newest first.
fn numbers(c: *const List, words: *const Words, w: *wire.Writer) void {
    const all = w.beginArray(4);
    defer w.endArray(all);
    if (words.len == 0) return;
    var n: usize = 0;
    var all_of = c.look("");
    while (all_of.next()) |i| {
        if (n == most) break;
        if (i.facts.what == .picture) continue;
        var it = words.each();
        while (it.next()) |x| {
            if (!list.has(i.words, x)) break;
        } else {
            var b: [20]u8 = undefined;
            w.string(std.fmt.bufPrint(&b, "{d}", .{i.number}) catch unreachable);
            n += 1;
        }
    }
}
fn itemAt(c: *const List, id: []const u8) ?*list.Item {
    return c.inList(std.fmt.parseInt(u64, id, 10) catch return null);
}

/// For who is known by now. Null: somebody else, who was told so.
fn forSearch(ctx: *anyopaque, call: *bus.Call) ?*Part {
    const s: *Part = @ptrCast(@alignCast(ctx));
    if (s.search.known.len > 0 and std.mem.eql(u8, s.search.known.slice(), call.message.sender)) return s;
    call.fail(bus.errors.access_denied, "only for the search");
    return null;
}

fn metas(ctx: *anyopaque, call: *bus.Call) wire.Error!void {
    const s = forSearch(ctx, call) orelse return;
    var w = call.reply("aa{sv}");
    const all = w.beginArray(4);
    const end = try call.args.arrayEnd(4);
    var n: usize = 0;
    while (call.args.pos < end) {
        const id = try call.args.string();
        const i = itemAt(&s.list, id) orelse continue;
        if (n == most) break;
        n += 1;
        var b: [most_told + 8]u8 = undefined;
        const one = w.beginArray(8);
        w.entry("id", "s", id);
        w.entry("name", "s", part(i.words, &s.search.words, &b));
        w.entry("x-time", "x", i.at);
        w.endArray(one);
    }
    w.endArray(all);
    _ = call.send(&w);
}
/// So much of a text that the first word is in sight.
fn part(text: []const u8, words: *const Words, buf: *[most_told + 8]u8) []const u8 {
    var it = words.each();
    const first = it.next() orelse "";
    const at = std.ascii.findIgnoreCase(text, first) orelse 0;
    var from = if (at > 2 * lead) at - lead else 0;
    while (from > 0 and text[from] & 0xc0 == 0x80) from -= 1;
    var to = @min(text.len, from + most_told);
    while (to > from and to < text.len and text[to] & 0xc0 == 0x80) to -= 1;
    return std.fmt.bufPrint(buf, "{s}{s}", .{ if (from > 0) "\u{2026}" else "", text[from..to] }) catch unreachable;
}

fn activate(ctx: *anyopaque, call: *bus.Call) wire.Error!void {
    const s = forSearch(ctx, call) orelse return;
    if (itemAt(&s.list, try call.args.string())) |i| s.choose(i);
    call.ok();
}
fn launch(_: *anyopaque, call: *bus.Call) wire.Error!void {
    call.ok();
}

test "only the search that lies beside the window program is told" {
    const t = std.testing;
    try t.expect(same("/usr/bin/ryo-cage", "/usr/bin/scout"));
    for ([_][]const u8{ "/usr/bin/scouts", "/tmp/scout", "/usr/bin/scout (deleted)", "scout", "" }) |x| try t.expect(!same("/usr/bin/ryo-cage", x));
    try t.expect(!isSearch(0) and !isSearch(@intCast(linux.getpid())));
}

test "the word that was looked for is in sight, and letters stay whole" {
    const t = std.testing;
    var w: Words = .{ .len = 4 };
    @memcpy(w.buf[0..4], "red\x00");
    var b: [most_told + 8]u8 = undefined;
    try t.expectEqualStrings("a red mouse", part("a red mouse", &w, &b));
    try t.expectEqualStrings("\u{2026}ööööööööööööred mouse", part("öööööööööööööööööööööööööööööööred mouse", &w, &b));
    const long = part("red " ++ comptime &@as([800]u8, @splat('x')), &w, &b);
    try t.expectEqual(most_told, long.len);
}
