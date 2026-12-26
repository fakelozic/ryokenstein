//! Who can log in on this computer, and which desktops there are. Only the login screen needs it: the lock screen knows
//! whose it is. Whoever was there last is there again; everybody else is behind "Switch user".

const std = @import("std");
const zui = @import("zui");
const Name = @import("../app.zig").Name;
const nameOf = @import("state.zig").nameOf;
const sys = zui.os.sys;
const linux = std.os.linux;
const private_file = zui.os.private_file;

/// More than this one doesn't choose from pictures.
pub const most = 24;
const most_desktops = 12;

pub const Person = struct {
    /// What they are called when they log in, and what people call them.
    login: Name,
    name: Name,
    uid: u32,
    /// Their sky, and their picture (face.zig).
    hue: u8 = 0,
    photo: Name = .{},
};

/// Something that can be started for somebody who logs in.
pub const Desktop = struct {
    /// Its .desktop file without the ending. Empty: only a text screen.
    id: Name = .{},
    title: Name = .of("Terminal only"),
    /// As a shell reads it.
    command: @import("line").Short(1024) = .of("exec \"${SHELL:-/bin/sh}\" -l"),
    /// What apps ask it by: "GNOME", or "ubuntu:GNOME".
    known_as: Name = .{},
    /// For X11, as Cinnamon, MATE and i3 are. It brings an X server of its own.
    x11: bool = false,

    /// By this it is remembered: both kinds have an "xfce", and only one of them ends so.
    fn mark(d: *const Desktop) []const u8 {
        return if (d.x11) " x11" else "";
    }
    fn is(d: *const Desktop, id: []const u8, x11: bool) bool {
        return d.x11 == x11 and std.mem.eql(u8, d.id.slice(), id);
    }
};

/// It starts an X server and then a desktop in it. Null: it isn't installed, and no desktop for X11 can start.
pub fn starter() ?[]const u8 {
    const at = "/usr/bin/startx";
    return if (linux.errno(linux.access(at, linux.X_OK)) == .SUCCESS) at else null;
}

pub const People = struct {
    all: [most]Person = undefined,
    len: usize = 0,
    /// Null: it is still to be said who.
    who: ?usize = null,
    /// The keys are on this one meanwhile.
    at: usize = 0,
    /// Somebody wanted to see all of them, and sees them again when nobody logs in.
    listed: bool = false,
    desktops: [most_desktops]Desktop = undefined,
    count: usize = 0,
    desktop: usize = 0,
    /// Where it is kept who was there last.
    folder: ?sys.Path = null,
    /// Where they lay down how it looks for them (shared.zig).
    looks: []const u8 = @import("shared.zig").place,

    /// `data`: the folders with "wayland-sessions" and "xsessions" in them, the one that counts most first. `startx`: see
    /// `starter`.
    pub fn init(q: *People, env: sys.Environ, data: []const []const u8, startx: ?[]const u8) void {
        q.* = .{ .folder = sys.appFolder(env, "XDG_STATE_HOME", ".local/state", "ryo") catch null };
        for (data) |folder| q.look(folder, null);
        if (startx) |x| for (data) |folder| q.look(folder, x);
        // By their names, however the disk has them.
        std.mem.sort(Desktop, q.desktops[0..q.count], {}, struct {
            fn before(_: void, a: Desktop, b: Desktop) bool {
                return std.ascii.lessThanIgnoreCase(a.title.slice(), b.title.slice());
            }
        }.before);
        // It is always there: without any desktop somebody can still repair one.
        q.desktops[q.count] = .{};
        q.count += 1;
    }

    /// Everybody the system knows, wherever it has them from.
    pub fn load(q: *People) void {
        var b: [32 << 10]u8 = undefined;
        const from, const to = range(readFile("/etc/login.defs", &b) orelse "");
        std.c.setpwent();
        defer std.c.endpwent();
        while (std.c.getpwent()) |one| {
            if (one.uid < from or one.uid > to) continue;
            q.add(one.uid, span(one.name), span(one.gecos), span(one.shell));
        }
        q.faces();
        q.remember();
    }
    /// How each of them looks, as they chose.
    pub fn faces(q: *People) void {
        var room: [96 << 10]u8 = undefined;
        for (q.all[0..q.len]) |*p| {
            var a: std.heap.FixedBufferAllocator = .init(&room);
            const me = @import("shared.zig").lookOf(a.allocator(), q.looks, p.uid).me;
            p.hue = me.hue;
            p.photo = .of(me.photo);
        }
    }
    fn span(words: ?[*:0]const u8) []const u8 {
        return if (words) |w| std.mem.span(w) else "";
    }

    /// An account for a program has no shell that lets anybody in.
    pub fn add(q: *People, uid: u32, login: []const u8, whole: []const u8, shell: []const u8) void {
        const last = std.fs.path.basename(shell);
        if (q.len == most or login.len == 0 or login.len > 255 or std.mem.eql(u8, last, "nologin") or std.mem.eql(u8, last, "false")) return;
        for (q.all[0..q.len]) |*p| if (std.mem.eql(u8, p.login.slice(), login)) return;
        q.all[q.len] = .{ .login = .of(login), .name = nameOf(whole, login), .uid = uid };
        q.len += 1;
    }

    pub fn person(q: *const People) ?*const Person {
        const i = q.who orelse return null;
        return if (i < q.len) &q.all[i] else null;
    }

    // ── who was there last ───────────────────────────────────────────────────────────────────

    /// Who was there last, and with which desktop. The first time, the first of each.
    pub fn remember(q: *People) void {
        var b: [1024]u8 = undefined;
        const text = if (q.path()) |p| readFile(p.z(), &b) orelse "" else "";
        var lines = std.mem.splitScalar(u8, text, '\n');
        const login = lines.next() orelse "";
        const desktop = lines.next() orelse "";
        q.at = for (q.all[0..q.len], 0..) |*p, i| {
            if (std.mem.eql(u8, p.login.slice(), login)) break i;
        } else 0;
        q.who = if (q.len > 0) q.at else null;
        q.desktop = for (q.desktops[0..q.count], 0..) |*d, i| {
            // "Terminal only" was for once: nobody finds back from a black screen by themselves.
            if (d.id.len > 0 and std.mem.startsWith(u8, desktop, d.id.slice()) and std.mem.eql(u8, desktop[d.id.len..], d.mark())) break i;
        } else for (q.desktops[0..q.count], 0..) |*d, i| {
            if (d.is("ryokenstein", false)) break i;
        } else 0;
    }
    pub fn keep(q: *const People) void {
        const p = q.person() orelse return;
        const at = q.path() orelse return;
        sys.makePath(q.folder.?.slice(), 0o700) catch {};
        var b: [600]u8 = undefined;
        private_file.replace(at.slice(), std.fmt.bufPrint(&b, "{s}\n{s}{s}\n", .{ p.login.slice(), q.desktops[q.desktop].id.slice(), q.desktops[q.desktop].mark() }) catch return) catch {};
    }
    fn path(q: *const People) ?sys.Path {
        const folder = &(q.folder orelse return null);
        return sys.Path.join(&.{ folder.slice(), "last" }) catch null;
    }

    // ── the desktops ─────────────────────────────────────────────────────────────────────────

    fn look(q: *People, data: []const u8, startx: ?[]const u8) void {
        const folder = sys.Path.join(&.{ data, if (startx == null) "wayland-sessions" else "xsessions" }) catch return;
        const fd = sys.open(folder.z(), .{ .DIRECTORY = true }, 0) catch return;
        defer sys.close(fd);
        var buf: [8192]u8 align(8) = undefined;
        while (true) {
            const n = sys.check(linux.getdents64(fd, &buf, buf.len)) catch return;
            if (n == 0) return;
            var i: usize = 0;
            while (i < n) {
                const e: *align(1) const linux.dirent64 = @ptrCast(&buf[i]);
                const name = std.mem.span(@as([*:0]const u8, @ptrCast(&e.name)));
                i += e.reclen;
                const id = std.mem.cutSuffix(u8, name, ".desktop") orelse continue;
                if (id.len == 0 or id.len > 200) continue;
                const file = sys.Path.join(&.{ folder.slice(), name }) catch continue;
                var text: [32 << 10]u8 = undefined;
                q.offer(id, readFile(file.z(), &text) orelse continue, startx);
            }
        }
    }
    pub fn offer(q: *People, id: []const u8, text: []const u8, startx: ?[]const u8) void {
        if (q.count == most_desktops - 1) return;
        for (q.desktops[0..q.count]) |*d| if (d.is(id, startx != null)) return;
        var d: Desktop = .{ .id = .of(id), .title = .of(id), .command = .{}, .x11 = startx != null };
        var in = false;
        var lines = std.mem.splitScalar(u8, text, '\n');
        while (lines.next()) |raw| {
            const line = std.mem.trim(u8, raw, " \t\r");
            if (line.len > 0 and line[0] == '[') in = std.mem.eql(u8, line, "[Desktop Entry]");
            if (!in) continue;
            const key, const rest = std.mem.cutScalar(u8, line, '=') orelse continue;
            const value = std.mem.trim(u8, rest, " \t");
            const what = std.meta.stringToEnum(enum { Name, Exec, DesktopNames, Hidden, NoDisplay }, std.mem.trimEnd(u8, key, " \t")) orelse continue;
            switch (what) {
                .Name => if (value.len > 0 and std.unicode.utf8ValidateSlice(value)) {
                    d.title = .of(value);
                },
                // Longer than there is room for would be another command.
                .Exec => if (value.len <= d.command.buf.len) {
                    d.command = .of(value);
                },
                .DesktopNames => {
                    d.known_as = .of(std.mem.trimEnd(u8, value, ";"));
                    std.mem.replaceScalar(u8, d.known_as.buf[0..d.known_as.len], ';', ':');
                },
                .Hidden, .NoDisplay => if (std.mem.eql(u8, value, "true")) return,
            }
        }
        if (d.command.len == 0) return;
        var b: [1200]u8 = undefined;
        if (startx) |x| {
            // Only what begins with a slash is a program to it, all else belongs to its own. No "exec": greetd puts one before it.
            const whole = std.fmt.bufPrint(&b, "{s} /usr/bin/env {s}", .{ x, d.command.slice() }) catch return;
            if (whole.len > d.command.buf.len) return;
            d.command = .of(whole);
        }
        // Two with one name are told apart.
        for (q.desktops[0..q.count]) |*o| if (d.x11 and std.mem.eql(u8, o.title.slice(), d.title.slice())) {
            d.title = .of(std.fmt.bufPrint(&b, "{s} (X11)", .{o.title.slice()}) catch return);
            break;
        };
        q.desktops[q.count] = d;
        q.count += 1;
    }
    pub fn another(q: *People) void {
        q.desktop = (q.desktop + 1) % q.count;
    }
};

/// The first and the last number a person can have, as the system hands them out.
pub fn range(text: []const u8) struct { u32, u32 } {
    var from: u32 = 1000;
    var to: u32 = 60_000;
    var lines = std.mem.splitScalar(u8, text, '\n');
    while (lines.next()) |line| {
        var words = std.mem.tokenizeAny(u8, line, " \t\r");
        const key = words.next() orelse continue;
        const value = std.fmt.parseInt(u32, words.next() orelse continue, 10) catch continue;
        if (std.mem.eql(u8, key, "UID_MIN")) from = value;
        if (std.mem.eql(u8, key, "UID_MAX")) to = value;
    }
    return .{ from, to };
}

fn readFile(path: [*:0]const u8, buf: []u8) ?[]const u8 {
    const fd = sys.open(path, .{}, 0) catch return null;
    defer sys.close(fd);
    var n: usize = 0;
    while (n < buf.len) {
        const got = sys.read(fd, buf[n..]) catch return null;
        if (got == 0) break;
        n += got;
    }
    return buf[0..n];
}

const t = std.testing;

test "people are those who can log in, by the name people use" {
    var q: People = .{};
    q.add(1000, "ann", "Ann Lee,Room 3,,", "/bin/bash");
    q.add(1001, "ben", "", "/usr/bin/fish");
    q.add(1002, "print", "Printer", "/usr/bin/nologin");
    q.add(1003, "ftp", "", "/bin/false");
    q.add(1004, "", "Nobody", "/bin/sh");
    q.add(1005, "ann", "Twice", "/bin/sh");
    q.add(1006, "cat", "\xff\xfe", "");
    try t.expectEqual(3, q.len);
    try t.expectEqualStrings("Ann Lee", q.all[0].name.slice());
    try t.expectEqualStrings("ben", q.all[1].name.slice());
    try t.expectEqualStrings("cat", q.all[2].name.slice());
    var b: [8]u8 = undefined;
    for (0..100) |i| q.add(@intCast(2000 + i), try std.fmt.bufPrint(&b, "u{d}", .{i}), "", "/bin/sh");
    try t.expectEqual(most, q.len);
    try t.expectEqual(.{ 1000, 60_000 }, range(""));
    try t.expectEqual(.{ 500, 2000 }, range("# UID_MIN 7\nUID_MIN\t\t 500\nSYS_UID_MIN 3\nUID_MAX 2000 # last\nUID_MAX x\n"));
}

test "the desktops that are installed, and always a text screen" {
    const Dir = private_file.testing_dir;
    const dir = try Dir.make("ryo-people");
    defer Dir.removeTree(dir.slice()) catch {};
    const at = try sys.Path.join(&.{ dir.slice(), "wayland-sessions" });
    try sys.makePath(at.slice(), 0o700);
    for ([_][2][]const u8{
        .{ "ryokenstein.desktop", "[Desktop Entry]\nName=RyOS\nExec=/usr/lib/ryo/session\nDesktopNames=Ryokenstein\n" },
        .{ "gnome.desktop", "# x\n[Desktop Entry]\r\nName[de]=Nein\nName = GNOME\nExec=gnome-session --a \"b c\"\nDesktopNames=ubuntu;GNOME;\n[Other]\nExec=no\n" },
        .{ "gone.desktop", "[Desktop Entry]\nName=Gone\nExec=x\nHidden=true\n" },
        .{ "empty.desktop", "[Desktop Entry]\nName=Empty\n" },
        .{ "readme.txt", "[Desktop Entry]\nName=Text\nExec=x\n" },
    }) |f| try private_file.replace((try sys.Path.join(&.{ at.slice(), f[0] })).slice(), f[1]);
    var word: [600]u8 = undefined;
    const block = [_:null]?[*:0]const u8{(try std.fmt.bufPrintSentinel(&word, "XDG_STATE_HOME={s}/state", .{dir.slice()}, 0)).ptr};
    const env: sys.Environ = .{ .block = &block };
    var q: People = undefined;
    q.init(env, &.{ "/nowhere", dir.slice(), dir.slice() }, null);
    try t.expectEqual(3, q.count);
    try t.expectEqualStrings("GNOME", q.desktops[0].title.slice());
    try t.expectEqualStrings("gnome-session --a \"b c\"", q.desktops[0].command.slice());
    try t.expectEqualStrings("ubuntu:GNOME", q.desktops[0].known_as.slice());
    try t.expectEqualStrings("RyOS", q.desktops[1].title.slice());
    try t.expectEqualStrings("Terminal only", q.desktops[2].title.slice());
    // The first time: the first person, and our own desktop.
    q.add(1000, "ann", "", "/bin/sh");
    q.add(1001, "ben", "", "/bin/sh");
    q.remember();
    try t.expect(q.who == 0 and q.desktop == 1);
    q.who = 1;
    q.another();
    q.another();
    try t.expectEqual(0, q.desktop);
    q.keep();
    q.who = 0;
    q.desktop = 1;
    q.remember();
    try t.expect(q.who == 1 and q.desktop == 0);
    // A text screen isn't what comes by itself the next time.
    q.desktop = 2;
    q.keep();
    q.remember();
    try t.expect(q.who == 1 and q.desktop == 1);
    // That person is gone, and the desktop too.
    q.len = 1;
    q.count = 1;
    q.remember();
    try t.expect(q.who == 0 and q.desktop == 0);
    // Nobody at all.
    q.init(.{ .block = &.{null} }, &.{}, null);
    q.remember();
    q.keep();
    try t.expect(q.who == null and q.person() == null and q.count == 1);
}

test "desktops for X11 come with an X server, beside those of the same name" {
    const wayland = "[Desktop Entry]\nName=Xfce\nExec=startxfce4 --wayland\n";
    const x11 = "[Desktop Entry]\nName=Xfce\nExec=startxfce4\nDesktopNames=XFCE\n";
    const Dir = private_file.testing_dir;
    const dir = try Dir.make("ryo-x11");
    defer Dir.removeTree(dir.slice()) catch {};
    for ([_][2][]const u8{ .{ "wayland-sessions", wayland }, .{ "xsessions", x11 } }) |f| {
        const at = try sys.Path.join(&.{ dir.slice(), f[0] });
        try sys.makePath(at.slice(), 0o700);
        try private_file.replace((try sys.Path.join(&.{ at.slice(), "xfce.desktop" })).slice(), f[1]);
    }
    var word: [600]u8 = undefined;
    const block = [_:null]?[*:0]const u8{(try std.fmt.bufPrintSentinel(&word, "XDG_STATE_HOME={s}/state", .{dir.slice()}, 0)).ptr};
    const env: sys.Environ = .{ .block = &block };
    var q: People = undefined;
    // Without an X server there is only the one that can start.
    q.init(env, &.{dir.slice()}, null);
    try t.expectEqual(2, q.count);
    q.init(env, &.{ dir.slice(), dir.slice() }, "/usr/bin/startx");
    try t.expectEqual(3, q.count);
    try t.expectEqualStrings("Xfce", q.desktops[0].title.slice());
    try t.expectEqualStrings("Xfce (X11)", q.desktops[1].title.slice());
    try t.expectEqualStrings("/usr/bin/startx /usr/bin/env startxfce4", q.desktops[1].command.slice());
    try t.expectEqualStrings("xfce", q.desktops[1].id.slice());
    q.add(1000, "ann", "", "/bin/sh");
    for ([_]usize{ 1, 0 }) |i| {
        q.who = 0;
        q.desktop = i;
        q.keep();
        q.desktop = 2;
        q.remember();
        try t.expectEqual(i, q.desktop);
    }
}
