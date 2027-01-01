//! Websites that somebody made apps of. ryo-site does it; here is what is typed, and how it went.

const std = @import("std");
const zui = @import("zui");
const site = @import("site");
const apps = @import("apps");
const job_mod = @import("../job.zig");
const Name = @import("../app.zig").Name;
const sys = zui.os.sys;

pub const Sites = struct {
    job: job_mod.Job = .{},
    program: ?sys.Path = null,
    /// What stands in the field. It stays there until it went well.
    buf: [site.address.longest]u8 = undefined,
    len: usize = 0,

    pub const End = union(enum) {
        made: struct { id: Name, name: Name },
        gone,
        /// Why it didn't go: words for people.
        not: []const u8,
    };

    pub fn words(q: *const Sites) []const u8 {
        return q.buf[0..q.len];
    }
    pub fn typed(q: *Sites, text: []const u8) void {
        const s = std.mem.trim(u8, text, " \t");
        if (s.len > q.buf.len) return;
        q.len = s.len;
        @memcpy(q.buf[0..s.len], s);
    }

    /// Null: it is on its way.
    pub fn add(q: *Sites, env: sys.Environ, browser: []const u8) ?End {
        if (q.len == 0 or q.job.runs()) return null;
        return q.start(env, &.{ "add", q.words(), browser });
    }
    pub fn remove(q: *Sites, env: sys.Environ, id: []const u8) ?End {
        if (q.job.runs()) return null;
        return q.start(env, &.{ "remove", id });
    }
    fn start(q: *Sites, env: sys.Environ, args: []const []const u8) ?End {
        const broken: End = .{ .not = "Couldn’t do that." };
        const at = q.program orelse job_mod.ours(env, "ryo-site") orelse return broken;
        var room: [site.address.longest + 300]u8 = undefined;
        var fixed: std.heap.FixedBufferAllocator = .init(&room);
        var argv: [4][*:0]const u8 = undefined;
        argv[0] = at.z();
        for (args, argv[1..][0..args.len]) |x, *o| o.* = fixed.allocator().dupeSentinel(u8, x, 0) catch return broken;
        return if (q.job.start(env, argv[0 .. args.len + 1], "")) null else broken;
    }

    pub fn step(q: *Sites, gpa: std.mem.Allocator) ?End {
        _ = q.job.step(gpa) orelse return null;
        defer q.job.said.clearAndFree(gpa);
        return q.hear(q.job.said.items);
    }
    fn hear(q: *Sites, said: []const u8) End {
        var lines = std.mem.splitScalar(u8, said, '\n');
        const how = lines.first();
        if (std.mem.eql(u8, how, "gone")) return .gone;
        if (std.mem.eql(u8, how, "made")) {
            const id = lines.next() orelse "";
            const name = lines.next() orelse "";
            if (site.ours(id) and name.len > 0) {
                q.len = 0;
                return .{ .made = .{ .id = .of(id), .name = .of(name) } };
            }
        }
        const why = [_][2][]const u8{
            .{ "address", "That isn’t the address of a website. Try youtube.com" },
            .{ "nowhere", "No website answers there. Check the address and your internet." },
            .{ "browser", "This needs Chromium or a browser like it." },
        };
        for (why) |w| if (std.mem.eql(u8, how, w[0])) return .{ .not = w[1] };
        return .{ .not = "Couldn’t do that." };
    }
};

/// The address an app of ours opens, as people write it. Empty: it isn't one of ours.
pub fn addressOf(x: *const apps.App) []const u8 {
    if (!site.ours(x.id)) return "";
    const from = (std.mem.find(u8, x.exec, "--app=") orelse return "") + "--app=".len;
    const all = x.exec[from .. std.mem.findScalarPos(u8, x.exec, from, '"') orelse x.exec.len];
    const start = (std.mem.find(u8, all, "://") orelse return "") + 3;
    const s = std.mem.trimEnd(u8, all[start..], "/");
    return std.mem.cutPrefix(u8, s, "www.") orelse s;
}

test "how it went, in words" {
    const t = std.testing;
    var q: Sites = .{};
    q.typed(" paper.com ");
    try t.expectEqualStrings("paper.com", q.words());
    try t.expect(q.hear("nowhere\n") == .not and q.len > 0);
    for ([_][]const u8{ "", "made\n", "made\nfirefox\nFirefox\n", "broken\n" }) |bad| try t.expectEqualStrings("Couldn’t do that.", q.hear(bad).not);
    const made = q.hear("made\nryo-site-paper.com\nThe Paper\n").made;
    try t.expectEqualStrings("The Paper", made.name.slice());
    try t.expectEqual(0, q.len);
}
