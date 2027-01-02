//! The text of a file with choices in it, such as `settings.zon`: reads it, and changes single entries. Everything
//! else in the text stays as it is: what a newer version put there, what has a mistake, and what a person wrote
//! beside it. What nobody chose isn't written, so whoever else reads the file can tell that nobody did.

const std = @import("std");
const zui = @import("zui");
const Allocator = std.mem.Allocator;
const Ast = std.zig.Ast;
const Zoir = std.zig.Zoir;

/// Who is told what in the file isn't understood, and where.
pub const Told = struct {
    to: *std.Io.Writer,
    /// What the file is called.
    name: []const u8,
    /// The file is also for others, who have names in it that aren't known here. They are no mistake.
    shared: bool = false,

    fn say(q: Told, notes: *const std.zon.parse.Diagnostics) void {
        // One that has no room for more has heard enough.
        q.to.print("{f}\n", .{notes.fmt(q.name)}) catch {};
    }
};

const Text = struct {
    ast: Ast,
    zoir: Zoir,
    fn of(a: Allocator, text: [:0]const u8, told: ?Told) error{ OutOfMemory, Broken }!Text {
        if (!zui.os.zon.readable(text)) {
            if (told) |q| q.to.print("{s}: nothing to read, or it lies too deep in itself\n", .{q.name}) catch {};
            return error.Broken;
        }
        const ast = try Ast.parse(a, text, .{ .mode = .zon });
        const zoir = try std.zig.ZonGen.generate(a, ast, .{ .parse_str_lits = false });
        if (!zoir.hasCompileErrors()) return .{ .ast = ast, .zoir = zoir };
        if (told) |q| {
            // Only Zig's own reader can put the place of it into words.
            var notes: std.zon.parse.Diagnostics = undefined;
            if (std.zon.parse.fromSlice(struct {}, .{ .gpa = a, .arena = a, .source = text, .diagnostics = &notes, .ignore_unknown_fields = true })) |_| {} else |err| switch (err) {
                error.OutOfMemory => return error.OutOfMemory,
                error.ParseZon => q.say(&notes),
            }
        }
        return error.Broken;
    }
    fn under(x: *const Text, node: Zoir.Node.Index, name: []const u8) ?Zoir.Node.Index {
        switch (node.get(&x.zoir)) {
            .struct_literal => |s| for (s.names, 0..) |n, i| if (std.mem.eql(u8, n.get(&x.zoir), name)) return s.vals.at(@intCast(i)),
            else => {},
        }
        return null;
    }
    /// From its first byte to after its last.
    fn span(x: *const Text, node: Zoir.Node.Index) [2]usize {
        const n = node.getAstNode(&x.zoir);
        const last = x.ast.lastToken(n);
        return .{ x.ast.tokenStart(x.ast.firstToken(n)), x.ast.tokenStart(last) + x.ast.tokenSlice(last).len };
    }
};

/// All of it lies in `a`, an arena. An entry that isn't understood counts as not chosen, and only that one: after the way
/// back from an update the file may have words of the newer version. Every struct that has `sane` has its say at the end.
pub fn read(T: type, a: Allocator, text: [:0]const u8, told: ?Told) error{ OutOfMemory, Broken }!T {
    const x = try Text.of(a, text, told);
    var c: T = .{};
    try take(T, a, &x, .root, &c, told);
    try mend(T, a, &c);
    return c;
}

fn take(T: type, a: Allocator, x: *const Text, node: Zoir.Node.Index, to: *T, told: ?Told) error{OutOfMemory}!void {
    const info = @typeInfo(T).@"struct";
    const names = switch (node.get(&x.zoir)) {
        .struct_literal => |s| s.names,
        .empty_literal => return,
        // Zig's own words for that.
        else => {
            _ = try one(T, a, x, node, told);
            return;
        },
    };
    if (told) |q| if (!q.shared) for (names) |n| {
        const name = n.get(&x.zoir);
        const known = inline for (info.field_names) |has| {
            if (std.mem.eql(u8, has, name)) break true;
        } else false;
        if (!known) q.to.print("{s}: there is no \"{s}\" here\n", .{ q.name, name }) catch {};
    };
    inline for (info.field_names, info.field_types) |name, F| if (x.under(node, name)) |its| {
        if (@typeInfo(F) == .@"struct") try take(F, a, x, its, &@field(to, name), told) else if (try one(F, a, x, its, told)) |v| @field(to, name) = v;
    };
}

fn one(F: type, a: Allocator, x: *const Text, node: Zoir.Node.Index, told: ?Told) error{OutOfMemory}!?F {
    var notes: std.zon.parse.Diagnostics = undefined;
    return std.zon.parse.fromZoir(F, .{ .arena = a, .ast = &x.ast, .zoir = &x.zoir, .node = node, .diagnostics = &notes, .ignore_unknown_fields = true }) catch |err| switch (err) {
        error.OutOfMemory => error.OutOfMemory,
        error.ParseZon => {
            if (told) |q| q.say(&notes);
            return null;
        },
    };
}

/// Whatever the file said, afterwards these are values that work.
fn mend(T: type, a: Allocator, v: *T) error{OutOfMemory}!void {
    switch (@typeInfo(T)) {
        .@"struct" => |s| {
            inline for (s.field_names, s.field_types) |name, F| try mend(F, a, &@field(v, name));
            if (@hasDecl(T, "sane")) v.sane();
        },
        .optional => |o| if (v.*) |*its| try mend(o.child, a, its),
        .pointer => |p| if (@typeInfo(p.child) == .@"struct") {
            const own = try a.dupe(p.child, v.*);
            for (own) |*its| try mend(p.child, a, its);
            v.* = own;
        },
        else => {},
    }
}

/// The same once more, all of it in `a`.
pub fn copy(T: type, a: Allocator, v: T) error{OutOfMemory}!T {
    switch (@typeInfo(T)) {
        .pointer => |p| {
            const out = try a.alloc(p.child, v.len);
            for (out, v) |*o, i| o.* = try copy(p.child, a, i);
            return out;
        },
        .@"struct" => |s| {
            var out = v;
            inline for (s.field_names) |f| @field(out, f) = try copy(@FieldType(T, f), a, @field(v, f));
            return out;
        },
        .optional => |o| return if (v) |its| try copy(o.child, a, its) else null,
        else => return v,
    }
}

/// `text` with every entry changed that is different between `was` and `next`, and nothing else.
pub fn change(T: type, a: Allocator, text: [:0]const u8, was: *const T, next: *const T) error{ OutOfMemory, Broken }![:0]const u8 {
    var out = text;
    try differences(T, a, &out, &.{}, was, next);
    return out;
}

fn differences(T: type, a: Allocator, text: *[:0]const u8, comptime path: []const []const u8, was: *const T, next: *const T) error{ OutOfMemory, Broken }!void {
    const info = @typeInfo(T).@"struct";
    inline for (info.field_names, info.field_types) |name, F| {
        const here = path ++ &[_][]const u8{name};
        const old, const new = .{ &@field(was, name), &@field(next, name) };
        if (@typeInfo(F) == .@"struct") {
            try differences(F, a, text, here, old, new);
        } else if (!same(F, old.*, new.*)) {
            var w: std.Io.Writer.Allocating = .init(a);
            std.zon.stringify.serialize(new.*, .{ .whitespace = false }, &w.writer) catch return error.OutOfMemory;
            text.* = try put(a, text.*, here, w.written());
        }
    }
}

fn put(a: Allocator, text: [:0]const u8, path: []const []const u8, value: []const u8) error{ OutOfMemory, Broken }![:0]const u8 {
    const x = try Text.of(a, text, null);
    var node: Zoir.Node.Index = .root;
    for (path, 0..) |name, i| {
        if (x.under(node, name)) |its| {
            node = its;
            continue;
        }
        // Not there yet: it comes first in what is around it.
        var w: std.Io.Writer.Allocating = .init(a);
        const say = &w.writer;
        put: {
            for (path[i..], 0..) |n, k| say.print("{s}.{f} = ", .{ if (k == 0) "" else ".{ ", std.zig.fmtId(n) }) catch break :put;
            say.writeAll(value) catch break :put;
            for (path[i + 1 ..]) |_| say.writeAll(" }") catch break :put;
            const from, const to = x.span(node);
            switch (node.get(&x.zoir)) {
                .struct_literal, .empty_literal => {
                    const open = from + (std.mem.findScalar(u8, text[from..to], '{') orelse return error.Broken) + 1;
                    return try std.fmt.allocPrintSentinel(a, "{s}\n    {s},{s}", .{ text[0..open], w.written(), text[open..] }, 0);
                },
                // Something else has its place.
                else => return try std.fmt.allocPrintSentinel(a, "{s}.{{ {s} }}{s}", .{ text[0..from], w.written(), text[to..] }, 0),
            }
        }
        return error.OutOfMemory;
    }
    const from, const to = x.span(node);
    return try std.fmt.allocPrintSentinel(a, "{s}{s}{s}", .{ text[0..from], value, text[to..] }, 0);
}

/// Whether two values say the same, wherever their words lie.
pub fn same(T: type, a: T, b: T) bool {
    switch (@typeInfo(T)) {
        .pointer => |p| {
            if (a.len != b.len) return false;
            for (a, b) |x, y| if (!same(p.child, x, y)) return false;
            return true;
        },
        .optional => |o| return if (a == null or b == null) a == null and b == null else same(o.child, a.?, b.?),
        .@"struct" => |s| {
            inline for (s.field_names) |f| if (!same(@FieldType(T, f), @field(a, f), @field(b, f))) return false;
            return true;
        },
        else => return a == b,
    }
}

const t = std.testing;

const Trial = struct {
    mode: enum { dark, light } = .dark,
    speed: u16 = 130,
    keyboard: struct { layout: []const u8 = "us", rate: u8 = 35 } = .{},
    pins: []const []const u8 = &.{},
    place: ?enum { left, right } = null,
};

test "only what was changed is written, and nothing else in the file is touched" {
    var arena: std.heap.ArenaAllocator = .init(t.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const none: Trial = .{};
    var next = none;
    next.pins = &.{ "buzz", "a \"b\"" };
    try t.expectEqualStrings(".{\n    .pins = .{\"buzz\",\"a \\\"b\\\"\"},}", try change(Trial, a, ".{}", &none, &next));
    // A later version's entry, a mistake, and a person's words stay.
    const text = ".{ // mine\n    .tomorrow = .{ .x = 3 },\n    .mode = .violet,\n    .keyboard = .{ .rate = 9, .side = 1 }, .speed = 7 }";
    const was = try read(Trial, a, text, null);
    try t.expect(was.mode == .dark and was.speed == 7 and was.keyboard.rate == 9);
    next = was;
    next.keyboard.layout = "de";
    next.speed = 0;
    const out = try change(Trial, a, text, &was, &next);
    for ([_][]const u8{ "// mine", ".tomorrow = .{ .x = 3 }", ".mode = .violet", ".side = 1", ".rate = 9", ".layout = \"de\"", ".speed = 0" }) |w| try t.expectEqual(1, std.mem.count(u8, out, w));
    try t.expect(same(Trial, next, try read(Trial, a, out, null)));
    // What has its place, but is something else.
    const odd = try change(Trial, a, ".{ .keyboard = 4 }", &none, &.{ .keyboard = .{ .layout = "fr" } });
    try t.expectEqualStrings("fr", (try read(Trial, a, odd, null)).keyboard.layout);
    for ([_][:0]const u8{ "", ".{", ".{ .mode = }", "}", ".{ .mode = " ++ @as([100_000]u8, @splat('-')) ++ "1 }" }) |broken| {
        try t.expectError(error.Broken, read(Trial, a, broken, null));
        try t.expectError(error.Broken, change(Trial, a, broken, &none, &next));
    }
}

test "who asks is told what isn't understood and where, and the rest counts" {
    var arena: std.heap.ArenaAllocator = .init(t.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var buf: [2000]u8 = undefined;
    const Case = struct { [:0]const u8, []const u8, bool };
    for ([_]Case{
        .{ ".{ .speed = 7 }", "", true },
        .{ ".{ .speed = 7,\n .mode = .violet }", "x.zon:2:11: error: ", true },
        .{ ".{ .speed = 7, .keyboard = .de }", "x.zon:1:", true },
        .{ ".{ .speed = 7, .tomorrow = 1 }", "x.zon: there is no \"tomorrow\" here\n", false },
        .{ ".{ .speed = 7, .keyboard = .{ .side = 1 } }", "x.zon: there is no \"side\" here\n", false },
    }) |q| for ([_]bool{ false, true }) |shared| {
        var to: std.Io.Writer = .fixed(&buf);
        const got = try read(Trial, a, q[0], .{ .to = &to, .name = "x.zon", .shared = shared });
        try t.expectEqual(7, got.speed);
        if (shared and !q[2]) try t.expectEqualStrings("", to.buffered()) else try t.expect(std.mem.startsWith(u8, to.buffered(), q[1]));
        try t.expectEqual(q[1].len == 0 or (shared and !q[2]), to.buffered().len == 0);
    };
    for ([_][:0]const u8{ "", ".{ .speed = 7" }) |broken| {
        var to: std.Io.Writer = .fixed(&buf);
        try t.expectError(error.Broken, read(Trial, a, broken, .{ .to = &to, .name = "x.zon" }));
        try t.expect(std.mem.startsWith(u8, to.buffered(), "x.zon:"));
    }
}
