//! One line of the system's log, as `journalctl -o json` writes it, and what of it counts here. All of it may be nonsense:
//! any program can write to the log. Nothing here waits or allocates but into the arena it is given.

const std = @import("std");
const Allocator = std.mem.Allocator;
const t = std.testing;

/// What systemd-coredump calls its own lines.
pub const crash_id = "fc2e22bc6ee647b6b90729ab34a250b1";
/// Under this name the start of a session writes which RyOS it is (os/files/usr/lib/ryo/session).
pub const release_name = "ryo-release";
/// Only these are asked for. What a program was started with, and its environment, are in the log too: they are nobody's
/// business, and never read.
pub const fields = "MESSAGE,MESSAGE_ID,PRIORITY,SYSLOG_IDENTIFIER,_EXE,_COMM,_PID,COREDUMP_EXE,COREDUMP_COMM,COREDUMP_PID,COREDUMP_SIGNAL_NAME";

/// So many places of a crash are kept: enough to tell two apart, and to find it.
pub const most_places = 6;
/// Nothing that was said is kept longer.
pub const most_text = 240;

pub const Entry = struct {
    /// Microseconds since 1970.
    at: i64,
    pid: u32,
    program: []const u8,
    what: union(enum) {
        crash: struct { signal: []const u8, where: []const u8 },
        said: []const u8,
        /// From here on it is this RyOS.
        release: []const u8,
    },
};

/// Null: it is none, or has nothing to do with this.
pub fn read(a: Allocator, line: []const u8) ?Entry {
    const all = std.json.parseFromSliceLeaky(std.json.Value, a, line, .{}) catch return null;
    if (all != .object) return null;
    const o = &all.object;
    const at = std.fmt.parseInt(i64, word(o, "__REALTIME_TIMESTAMP") orelse return null, 10) catch return null;
    const says = word(o, "MESSAGE") orelse "";
    if (std.mem.eql(u8, word(o, "MESSAGE_ID") orelse "", crash_id)) return .{
        .at = at,
        .pid = number(o, "COREDUMP_PID") orelse return null,
        .program = programOf(word(o, "COREDUMP_EXE"), word(o, "COREDUMP_COMM")) orelse return null,
        .what = .{ .crash = .{ .signal = word(o, "COREDUMP_SIGNAL_NAME") orelse "?", .where = places(a, says) catch return null } },
    };
    if (says.len == 0) return null;
    const pid = number(o, "_PID") orelse return null;
    if (std.mem.eql(u8, word(o, "SYSLOG_IDENTIFIER") orelse "", release_name)) {
        const release = std.mem.trim(u8, says, " \n");
        for (release) |c| if (!std.ascii.isAlphanumeric(c) and c != '.' and c != '-') return null;
        return if (release.len == 0 or release.len > 32) null else .{ .at = at, .pid = pid, .program = release_name, .what = .{ .release = release } };
    }
    // Ours mark what is no complaint ("the screen: 1920x1080") as a notice, 5. What nobody marked comes as 6, and counts.
    const level = number(o, "PRIORITY") orelse 6;
    if (level == 5 or level == 7) return null;
    return .{
        .at = at,
        .pid = pid,
        .program = programOf(word(o, "_EXE"), word(o, "_COMM")) orelse return null,
        .what = .{ .said = says },
    };
}
fn word(o: *const std.json.ObjectMap, name: []const u8) ?[]const u8 {
    // A message that isn't text comes as a list of bytes, and one that is too long as nothing: both say nothing to us.
    return switch (o.get(name) orelse return null) {
        .string => |s| s,
        else => null,
    };
}
fn number(o: *const std.json.ObjectMap, name: []const u8) ?u32 {
    return std.fmt.parseInt(u32, word(o, name) orelse return null, 10) catch null;
}

/// The name of its file. One that an update replaced while it ran is "… (deleted)", and is still called the same.
fn programOf(exe: ?[]const u8, comm: ?[]const u8) ?[]const u8 {
    const path = std.mem.cutSuffix(u8, exe orelse comm orelse return null, " (deleted)") orelse exe orelse comm.?;
    const name = path[if (std.mem.findScalarLast(u8, path, '/')) |i| i + 1 else 0..];
    if (name.len == 0 or name.len > 64) return null;
    for (name) |c| if (c <= ' ' or c == '"' or c >= 0x7f) return null;
    return name;
}

/// Where the thread was that broke: the first list in what systemd-coredump wrote, the innermost place first.
///
///     #0  0x00007f3a8c27 n/a (ryo-panel + 0x1f2a0)
fn places(a: Allocator, says: []const u8) Allocator.Error![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    var n: usize = 0;
    var lines = std.mem.splitScalar(u8, says, '\n');
    while (lines.next()) |l| {
        const line = std.mem.trim(u8, l, " \t");
        if (line.len == 0 or line[0] != '#') {
            if (n > 0) break;
            continue;
        }
        if (n == most_places) break;
        const open = std.mem.findScalarLast(u8, line, '(') orelse continue;
        const close = std.mem.findScalarPos(u8, line, open, ')') orelse continue;
        const module, const offset = std.mem.cut(u8, line[open + 1 .. close], " + ") orelse continue;
        var words = std.mem.tokenizeScalar(u8, line[0..open], ' ');
        _ = words.next();
        _ = words.next();
        const function = words.next() orelse "n/a";
        if (n > 0) try out.appendSlice(a, ", ");
        n += 1;
        const file = module[if (std.mem.findScalarLast(u8, module, '/')) |i| i + 1 else 0..];
        if (std.mem.eql(u8, function, "n/a")) try out.print(a, "{s}+{s}", .{ file, offset }) else try out.print(a, "{s} ({s}+{s})", .{ function, file, offset });
    }
    return out.items;
}

/// What was said, without what may be a person's own: what stands between quotation marks, and places that aren't the
/// system's. Our programs put everything that isn't theirs between such marks (../README.md, "What goes wrong is said").
pub fn clean(out: *std.ArrayList(u8), a: Allocator, program: []const u8, says: []const u8) Allocator.Error!void {
    out.clearRetainingCapacity();
    var s = std.mem.trim(u8, says, " \t\r\n");
    if (std.mem.cutPrefix(u8, s, program)) |rest| if (std.mem.cutPrefix(u8, rest, ": ")) |r| {
        s = r;
    };
    var i: usize = 0;
    while (i < s.len and out.items.len < most_text) {
        const c = s[i];
        const ends: ?[]const u8 = if (c == '"') "\"" else if (std.mem.startsWith(u8, s[i..], "“")) "”" else if (c == '\'' and (i == 0 or s[i - 1] == ' ')) "'" else null;
        if (ends) |e| {
            try out.appendSlice(a, "“…”");
            const open = if (c == '"' or c == '\'') @as(usize, 1) else "“".len;
            i = if (std.mem.findPos(u8, s, i + open, e)) |at| at + e.len else s.len;
            continue;
        }
        const begins = i == 0 or std.mem.findScalar(u8, " (=:,[<", s[i - 1]) != null;
        if (begins and (c == '/' or c == '~' or std.mem.startsWith(u8, s[i..], "file:"))) {
            const end = std.mem.findAnyPos(u8, s, i, " \"'),;]>") orelse s.len;
            const path = s[i..end];
            const known = for ([_][]const u8{ "/usr/", "/etc/", "/dev/", "/proc/", "/sys/" }) |p| {
                if (std.mem.startsWith(u8, path, p)) break true;
            } else false;
            try out.appendSlice(a, if (known and std.unicode.utf8ValidateSlice(path)) path else "(a place)");
            i = end;
            continue;
        }
        const n = std.unicode.utf8ByteSequenceLength(c) catch 1;
        if (i + n > s.len or !std.unicode.utf8ValidateSlice(s[i..][0..n])) {
            i += 1;
            continue;
        }
        if (c < ' ' or c == 0x7f) try out.append(a, ' ') else try out.appendSlice(a, s[i..][0..n]);
        i += n;
    }
}

/// Adds the same for two that differ only in their numbers.
pub fn alike(out: *std.ArrayList(u8), a: Allocator, text: []const u8) Allocator.Error!void {
    for (text, 0..) |c, i| {
        if (!std.ascii.isDigit(c)) try out.append(a, c) else if (i == 0 or !std.ascii.isDigit(text[i - 1])) try out.append(a, '#');
    }
}

// ── tests ────────────────────────────────────────────────────────────────────────────────────

test "a crash and a message are read out of the log, and nothing else of it" {
    var arena: std.heap.ArenaAllocator = .init(t.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const crash = read(a,
        \\{"__REALTIME_TIMESTAMP":"1798870488444682","MESSAGE_ID":"fc2e22bc6ee647b6b90729ab34a250b1","COREDUMP_PID":"77","_PID":"9","_EXE":"/usr/lib/systemd/systemd-coredump","COREDUMP_EXE":"/usr/lib/ryo/panel/ryo-panel (deleted)","COREDUMP_SIGNAL_NAME":"SIGSEGV","COREDUMP_ENVIRON":"PASSWORD=x","MESSAGE":"Process 77 (ryo-panel) of user 1000 dumped core.\n\nStack trace of thread 77:\n#0  0x00005581 n/a (ryo-panel + 0x1f2a0)\n#1  0x00005582 draw (/usr/lib/libx.so.1 + 0x88)\n#2  bad\n\nStack trace of thread 78:\n#0  0x1 n/a (libc.so.6 + 0x1)\n"}
    ).?;
    try t.expectEqualStrings("ryo-panel", crash.program);
    try t.expectEqual(77, crash.pid);
    try t.expectEqualStrings("SIGSEGV", crash.what.crash.signal);
    try t.expectEqualStrings("ryo-panel+0x1f2a0, draw (libx.so.1+0x88)", crash.what.crash.where);
    const said = read(a,
        \\{"__REALTIME_TIMESTAMP":"5","_PID":"8","_EXE":"/usr/bin/ryo-cage","MESSAGE":"ryo-cage: no card"}
    ).?;
    try t.expectEqualStrings("ryo-cage: no card", said.what.said);
    for ([_][]const u8{
        "", "{", "[]", "{}", "7",
        \\{"__REALTIME_TIMESTAMP":"x","_PID":"8","_EXE":"/a"}
        ,
        \\{"__REALTIME_TIMESTAMP":"5","_PID":8,"_EXE":"/a"}
        ,
        \\{"__REALTIME_TIMESTAMP":"5","_PID":"8","_EXE":"/a b"}
        ,
        \\{"__REALTIME_TIMESTAMP":"5","_PID":"8"}
        ,
        \\{"__REALTIME_TIMESTAMP":"5","MESSAGE_ID":"fc2e22bc6ee647b6b90729ab34a250b1","COREDUMP_EXE":"/a"}
    }) |bad| try t.expect(read(a, bad) == null);
    // Bytes that are no text, and what a program says is no complaint.
    for ([_][]const u8{
        \\{"__REALTIME_TIMESTAMP":"5","_PID":"8","_COMM":"x","MESSAGE":[1,2,255]}
        ,
        \\{"__REALTIME_TIMESTAMP":"5","_PID":"8","_COMM":"x","PRIORITY":"5","MESSAGE":"ready"}
        ,
        \\{"__REALTIME_TIMESTAMP":"5","_PID":"8","SYSLOG_IDENTIFIER":"ryo-release","MESSAGE":"0.1.457 of /home/me"}
    }) |no| try t.expect(read(a, no) == null);
    try t.expectEqualStrings("0.1.457", read(a,
        \\{"__REALTIME_TIMESTAMP":"5","_PID":"8","SYSLOG_IDENTIFIER":"ryo-release","MESSAGE":"0.1.457"}
    ).?.what.release);
}

test "what is a person's own is never told" {
    var arena: std.heap.ArenaAllocator = .init(t.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var out: std.ArrayList(u8) = .empty;
    for ([_][2][]const u8{
        .{ "ryo-x: can't open \"/home/me/Letter to Anna.txt\": not there", "can't open “…”: not there" },
        .{ "can't open /home/me/a.txt: not there", "can't open (a place) not there" },
        .{ "file:///home/me/x and ~/y and (/run/user/1000/z)", "(a place) and (a place) and ((a place))" },
        .{ "/usr/bin/foo is missing, /etc/x too", "/usr/bin/foo is missing, /etc/x too" },
        .{ "the title “My secret plan” is too long", "the title “…” is too long" },
        .{ "an open \"quote that never ends", "an open “…”" },
        .{ "it isn't there, 'private' is", "it isn't there, “…” is" },
        .{ "two\nlines\tand \x1b[1mmore", "two lines and  [1mmore" },
        .{ "broken \xff letter", "broken  letter" },
    }) |q| {
        try clean(&out, a, "ryo-x", q[0]);
        try t.expectEqualStrings(q[1], out.items);
    }
    try clean(&out, a, "x", "ä" ++ @as([500]u8, @splat('y')));
    try t.expect(out.items.len <= most_text + 4 and std.unicode.utf8ValidateSlice(out.items));
    out.clearRetainingCapacity();
    try alike(&out, a, "12 of 3#5 ms, 7");
    try t.expectEqualStrings("# of ### ms, #", out.items);
}

test "any bytes are a line" {
    var random: std.Random.DefaultPrng = .init(t.random_seed);
    errdefer std.debug.print("seed {d}\n", .{t.random_seed});
    const r = random.random();
    var arena: std.heap.ArenaAllocator = .init(t.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const good = "{\"__REALTIME_TIMESTAMP\":\"5\",\"_PID\":\"8\",\"_EXE\":\"/usr/bin/ryo-cage\",\"MESSAGE\":\"ryo-cage: \\\"a\\\" /home/b “c”\"}";
    var out: std.ArrayList(u8) = .empty;
    for (0..3000) |_| {
        _ = arena.reset(.retain_capacity);
        out = .empty;
        const line = try a.dupe(u8, good);
        for (0..r.intRangeAtMost(usize, 1, 6)) |_| line[r.uintLessThan(usize, line.len)] = r.int(u8);
        if (read(a, line)) |e| if (e.what == .said) try clean(&out, a, e.program, e.what.said);
        try clean(&out, a, "ryo-x", line);
        try t.expect(std.unicode.utf8ValidateSlice(out.items));
    }
}
