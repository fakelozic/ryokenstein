//! What the login screen may know of a person before they are in: their colours, wallpaper, text, mouse and keyboard, so
//! that it already is theirs. Their home is closed to it, so the panel lays a copy of just that where it can look:
//! `/var/lib/ryo/people/1000/`. It is no secret, and nothing of what they do is in it.
//!
//! Anybody can write in there, so nothing in it is believed: only a file that belongs to that person counts, only the
//! choices named here are taken from it, and a photo is bare dots, which nothing has to be unpacked for.

const std = @import("std");
const zui = @import("zui");
const entries = @import("../entries.zig");
const Prefs = @import("../prefs.zig").Prefs;
const Pictures = @import("../settings/pictures.zig").Pictures;
const pictures = @import("../settings/pictures.zig");
const own = pictures.own;
const Name = @import("../app.zig").Name;
const sys = zui.os.sys;
const linux = std.os.linux;
const private_file = zui.os.private_file;
const Allocator = std.mem.Allocator;

/// Made when the computer starts (`os/files/usr/lib/tmpfiles.d/ryo.conf`). Where it isn't, nothing is shared.
pub const place = "/var/lib/ryo/people";
const most_text = 64 << 10;

/// Of all that somebody chose, what is seen or felt at the login screen.
fn told(p: *const Prefs) Prefs {
    return .{
        .mode = p.mode,
        .color = p.color,
        .windows = p.windows,
        .motion = p.motion,
        .text = p.text,
        .me = .{ .hue = p.me.hue, .photo = p.me.shown() },
        .panel = .{ .twelve = p.panel.twelve },
        // The lock screen's own, if it has one.
        .wall = .{ .name = if (p.lock.wall.len > 0) p.lock.wall else p.wall.name },
        .mouse = p.mouse,
        .touchpad = p.touchpad,
        .keyboard = p.keyboard,
        .rest = p.rest,
        .lock = .{ .layout = p.lock.layout, .seconds = p.lock.seconds },
        .displays = p.displays,
    };
}

// ── the panel's side ─────────────────────────────────────────────────────────────────────────

pub const Teller = struct {
    /// What was written last.
    seen: u64 = 0,
    photo: ?std.Thread = null,

    pub fn deinit(q: *Teller) void {
        if (q.photo) |one| one.join();
    }

    /// Lays it down if it is another now. `size`: the largest screen, in its own dots.
    pub fn tell(q: *Teller, gpa: Allocator, env: sys.Environ, base: []const u8, prefs: *const Prefs, size: [2]u32) void {
        q.put(gpa, env, base, prefs, size) catch {};
    }
    fn put(q: *Teller, gpa: Allocator, env: sys.Environ, base: []const u8, prefs: *const Prefs, size: [2]u32) !void {
        var arena: std.heap.ArenaAllocator = .init(gpa);
        defer arena.deinit();
        const a = arena.allocator();
        const next = told(prefs);
        const text = try entries.change(Prefs, a, ".{}\n", &.{}, &next);
        const sum = std.hash.Wyhash.hash(1, text) | 1;
        if (sum == q.seen) return;
        const at = try folder(base, linux.getuid());
        _ = sys.check(linux.mkdir(at.z(), 0o755)) catch |err| if (err != error.AlreadyExists) return err;
        const file = try sys.Path.join(&.{ at.slice(), "settings.zon" });
        const same = if (private_file.readAlloc(a, file.z(), most_text, null)) |old| std.mem.eql(u8, old, text) else |_| false;
        if (!same) try lay(&file, text);
        q.seen = sum;
        face(gpa, env, &at, next.me.photo) catch {};

        const wall = try sys.Path.join(&.{ at.slice(), "wall" });
        if (q.photo) |one| one.join();
        q.photo = null;
        if (!std.mem.startsWith(u8, next.wall.name, own)) return sys.removeIfThere(wall.z());
        // It takes a tenth of a second and many millions of dots: only for another photo, and beside all else.
        if (Photo.open(&wall, linux.getuid(), next.wall.name)) |p| {
            sys.close(p.fd);
            if (std.meta.eql(p.head.size, size)) return;
        } else |_| {}
        q.photo = try std.Thread.spawn(.{ .stack_size = 1 << 20 }, Photo.write, .{ gpa, env, wall, Name.of(next.wall.name), size });
    }
};

/// Their picture, if they have one: small enough to be laid down at once.
fn face(gpa: Allocator, env: sys.Environ, at: *const sys.Path, name: []const u8) !void {
    const file = try sys.Path.join(&.{ at.slice(), "face" });
    if (name.len == 0) return sys.removeIfThere(file.z());
    if (Photo.open(&file, linux.getuid(), name)) |p| return sys.close(p.fd) else |_| {}
    const side = pictures.face_side;
    const all, const pixels = try Photo.room(gpa, .{ side, side });
    defer gpa.free(all);
    pictures.faceInto(gpa, env, name, pixels, side) catch return sys.removeIfThere(file.z());
    try Photo.put(&file, name, .{ side, side }, all);
}

fn folder(base: []const u8, uid: u32) !sys.Path {
    var b: [16]u8 = undefined;
    return sys.Path.join(&.{ base, std.fmt.bufPrint(&b, "{d}", .{uid}) catch unreachable });
}
/// The login screen is another user.
fn lay(at: *const sys.Path, bytes: []const u8) !void {
    try private_file.replaceQuick(at.slice(), bytes);
    _ = try sys.check(linux.chmod(at.z(), 0o644));
}

/// The dots of one of their own photos, as large as their screen.
const Photo = struct {
    fd: sys.fd_t,
    head: Head,

    const Head = extern struct {
        kind: [8]u8 = "ryowall1".*,
        /// Which photo it is.
        name: u64,
        size: [2]u32,
    };
    fn sumOf(name: []const u8) u64 {
        return std.hash.Wyhash.hash(2, name);
    }

    fn write(gpa: Allocator, env: sys.Environ, to: sys.Path, name: Name, size: [2]u32) void {
        const all, const pixels = room(gpa, size) catch return;
        defer gpa.free(all);
        if (!Pictures.into(gpa, env, name.slice(), &.{}, pixels, size[0], size[1])) return sys.removeIfThere(to.z()) catch {};
        put(&to, name.slice(), size, all) catch {};
    }
    /// For the whole file, and in it for the dots.
    fn room(gpa: Allocator, size: [2]u32) !struct { []u32, []u32 } {
        const all = try gpa.alloc(u32, @sizeOf(Head) / 4 + @as(usize, size[0]) * size[1]);
        return .{ all, all[@sizeOf(Head) / 4 ..] };
    }
    fn put(to: *const sys.Path, name: []const u8, size: [2]u32, all: []u32) !void {
        for (all[@sizeOf(Head) / 4 ..]) |*x| x.* = std.mem.nativeToBig(u32, x.* << 8 | 0xff);
        const head: Head = .{ .name = sumOf(name), .size = size };
        @memcpy(std.mem.sliceAsBytes(all)[0..@sizeOf(Head)], std.mem.asBytes(&head));
        try lay(to, std.mem.sliceAsBytes(all));
    }

    /// Only if it is that person's file, this photo, and as long as it says.
    fn open(at: *const sys.Path, uid: u32, name: ?[]const u8) !Photo {
        const fd, const size = try openOf(at, uid);
        errdefer sys.close(fd);
        var p: Photo = .{ .fd = fd, .head = undefined };
        try fill(fd, std.mem.asBytes(&p.head));
        const h = &p.head;
        if (!std.mem.eql(u8, &h.kind, "ryowall1") or h.size[0] == 0 or h.size[1] == 0 or h.size[0] > 8192 or h.size[1] > 8192) return error.NotAPhoto;
        if (size != @sizeOf(Head) + @as(u64, h.size[0]) * h.size[1] * 4) return error.NotAPhoto;
        if (name) |n| if (h.name != sumOf(n)) return error.Another;
        return p;
    }
};

/// Its bytes, four to a dot, and how large it is. For the wallpaper's loader (pictures.zig), by what `wear` called it.
pub fn dots(gpa: Allocator, path: []const u8) !struct { []u8, [2]u32 } {
    const at = try sys.Path.from(path);
    // It was looked at whose it is when it was chosen. Another one's since then would still be only a picture.
    const p = try Photo.open(&at, any, null);
    defer sys.close(p.fd);
    const out = try gpa.alloc(u8, @as(usize, p.head.size[0]) * p.head.size[1] * 4);
    errdefer gpa.free(out);
    try fill(p.fd, out);
    return .{ out, p.head.size };
}
const any = std.math.maxInt(u32);

/// A file of that person's, and nothing that only leads to one. How long it is comes with it.
fn openOf(at: *const sys.Path, uid: u32) !struct { sys.fd_t, u64 } {
    const fd = try sys.open(at.z(), .{ .NOFOLLOW = true, .NONBLOCK = true, .NOCTTY = true }, 0);
    errdefer sys.close(fd);
    var st: linux.Statx = undefined;
    _ = try sys.check(linux.statx(fd, "", linux.AT.EMPTY_PATH, .{ .TYPE = true, .UID = true, .SIZE = true }, &st));
    if (!linux.S.ISREG(st.mode) or (uid != any and st.uid != uid)) return error.NotTheirs;
    return .{ fd, st.size };
}
fn fill(fd: sys.fd_t, into: []u8) !void {
    var n: usize = 0;
    while (n < into.len) {
        const got = try sys.read(fd, into[n..]);
        if (got == 0) return error.TooShort;
        n += got;
    }
}

// ── the login screen's side ──────────────────────────────────────────────────────────────────

/// What a photo laid down there is called in our own choices: this, and where it is.
pub const prefix = "shared:";

/// How it looks for that person, or as RyOS comes if they shared nothing. The words of it lie in `a`.
pub fn lookOf(a: Allocator, base: []const u8, uid: u32) Prefs {
    var p = told(&(theirs(a, base, uid) catch .{}));
    if (p.me.photo.len > 0) p.me.photo = photoOf(a, base, uid, "face", p.me.photo) catch "";
    if (!std.mem.startsWith(u8, p.wall.name, own)) {
        // Only the panel gives it this name.
        if (std.mem.startsWith(u8, p.wall.name, prefix)) p.wall.name = "afterglow";
        return p;
    }
    p.wall.name = photoOf(a, base, uid, "wall", p.wall.name) catch "afterglow";
    return p;
}
fn theirs(a: Allocator, base: []const u8, uid: u32) !Prefs {
    const at = try sys.Path.join(&.{ (try folder(base, uid)).slice(), "settings.zon" });
    const fd, const size = try openOf(&at, uid);
    defer sys.close(fd);
    if (size > most_text) return error.TooLarge;
    const text = try a.alloc(u8, @intCast(size));
    try fill(fd, text);
    return @import("../prefs.zig").parse(a, text) orelse error.Broken;
}
fn photoOf(a: Allocator, base: []const u8, uid: u32, file: []const u8, name: []const u8) ![]const u8 {
    const at = try sys.Path.join(&.{ (try folder(base, uid)).slice(), file });
    const p = try Photo.open(&at, uid, name);
    sys.close(p.fd);
    return std.mem.concat(a, u8, &.{ prefix, at.slice() });
}

const t = std.testing;

test "the login screen looks as the person chose, and takes nothing else" {
    const Dir = private_file.testing_dir;
    const dir = try Dir.make("ryo-shared");
    defer Dir.removeTree(dir.slice()) catch {};
    var word: [600]u8 = undefined;
    const block = [_:null]?[*:0]const u8{(try std.fmt.bufPrintSentinel(&word, "XDG_DATA_HOME={s}/data", .{dir.slice()}, 0)).ptr};
    const env: sys.Environ = .{ .block = &block };
    const uid = linux.getuid();
    var arena: std.heap.ArenaAllocator = .init(t.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const base = (try sys.Path.join(&.{ dir.slice(), "people" })).slice();
    var teller: Teller = .{};
    defer teller.deinit();
    const secret: Prefs = .{
        .color = .mint,
        .mode = .light,
        .me = .{ .hue = 3 },
        .keyboard = .{ .layout = "de" },
        .pins = &.{"private"},
        .notify = .{ .muted = &.{"private"} },
        .wall = .{ .name = "horizon", .used = &.{"own:private.png"} },
        .displays = &.{.{ .name = "DP-1", .scale = 150 }},
    };
    // No such folder: nothing is made.
    teller.tell(t.allocator, env, base, &secret, .{ 8, 4 });
    try t.expectError(error.NotFound, sys.stat((try sys.Path.from(base)).z(), true));
    try t.expect(entries.same(Prefs, told(&.{}), lookOf(a, base, uid)));
    try sys.makePath(base, 0o755);
    teller.tell(t.allocator, env, base, &secret, .{ 8, 4 });
    const at = try folder(base, uid);
    const file = try sys.Path.join(&.{ at.slice(), "settings.zon" });
    const text = try private_file.readAlloc(a, file.z(), 10_000, null);
    try t.expect(std.mem.find(u8, text, "private") == null and std.mem.find(u8, text, "mint") != null);
    var st: linux.Statx = undefined;
    _ = try sys.check(linux.statx(linux.AT.FDCWD, file.z(), 0, .{ .MODE = true }, &st));
    try t.expectEqual(0o644, st.mode & 0o777);
    const got = lookOf(a, base, uid);
    try t.expect(got.color == .mint and got.mode == .light and got.me.hue == 3 and got.displays[0].scale == 150);
    try t.expectEqualStrings("de", got.keyboard.layout);
    try t.expectEqualStrings("horizon", got.wall.name);
    // Somebody else's file says nothing.
    try t.expect(entries.same(Prefs, told(&.{}), told(&(theirs(a, base, uid + 1) catch .{}))));
    try t.expectError(error.NotTheirs, openOf(&file, uid + 1));
    // Nor one that only leads somewhere, more than was asked for, or a photo we didn't lay there.
    try private_file.replace(file.slice(), ".{ .pins = .{\"x\"}, .color = .pink, .wall = .{ .name = \"shared:/etc/passwd\" } }");
    const other = lookOf(a, base, uid);
    try t.expect(other.color == .pink and other.pins.len == (Prefs{}).pins.len);
    try t.expectEqualStrings("afterglow", other.wall.name);
    try sys.unlink(file.z());
    _ = try sys.check(linux.symlink("/etc/passwd", file.z()));
    try t.expect(lookOf(a, base, uid).color == .orange);
    try sys.unlink(file.z());

    // A photo of their own, for the lock screen only.
    const walls = try sys.Path.join(&.{ dir.slice(), "data/ryo/walls" });
    try sys.makePath(walls.slice(), 0o700);
    var pixels: [32]u32 = undefined;
    for (&pixels, 0..) |*x, i| x.* = std.mem.nativeToBig(u32, @as(u32, if (i % 8 < 4) 0xff0000 else 0x0000ff) << 8 | 0xff);
    const png = try zui.draw.png.encode(a, 8, 4, std.mem.sliceAsBytes(&pixels));
    for ([_][]const u8{ "sea.png", "sea.small.png" }) |n| try private_file.replace((try sys.Path.join(&.{ walls.slice(), n })).slice(), png);
    var mine = secret;
    mine.lock.wall = "own:sea.png";
    teller.tell(t.allocator, env, base, &mine, .{ 8, 4 });
    teller.deinit();
    teller.photo = null;
    const with = lookOf(a, base, uid);
    try t.expect(std.mem.startsWith(u8, with.wall.name, prefix) and std.mem.endsWith(u8, with.wall.name, "/wall"));
    var out: [32]u32 = undefined;
    try t.expect(Pictures.into(t.allocator, env, with.wall.name, &.{}, &out, 8, 4));
    try t.expect(out[0] == 0xffff0000 and out[7] == 0xff0000ff);
    // A picture of themselves: its dots, without the file it came from. With a letter instead, nothing of it.
    const mine_too = (pictures.faces(env)).?;
    try sys.makePath(mine_too.slice(), 0o700);
    try private_file.replace((try sys.Path.join(&.{ mine_too.slice(), "7.png" })).slice(), png);
    var known = mine;
    known.me = .{ .photo = "7.png" };
    const face_at = try sys.Path.join(&.{ at.slice(), "face" });
    var teller_: Teller = .{};
    defer teller_.deinit();
    teller_.tell(t.allocator, env, base, &known, .{ 8, 4 });
    const shown = lookOf(a, base, uid).me.photo;
    try t.expect(std.mem.startsWith(u8, shown, prefix) and std.mem.endsWith(u8, shown, "/face"));
    var small: [16]u32 = undefined;
    try pictures.faceInto(t.allocator, env, shown, &small, 4);
    try t.expect(small[0] == 0xffff0000 and small[3] == 0xff0000ff);
    known.me.letter = true;
    teller_.tell(t.allocator, env, base, &known, .{ 8, 4 });
    try t.expectEqualStrings("", lookOf(a, base, uid).me.photo);
    try t.expectError(error.NotFound, sys.stat(face_at.z(), true));
    // One that nobody laid there isn't looked for anywhere else.
    try private_file.replace(file.slice(), ".{ .me = .{ .photo = \"shared:/etc/passwd\" } }");
    try t.expectEqualStrings("", lookOf(a, base, uid).me.photo);
    // The same again writes nothing, also after a restart.
    const wall = try sys.Path.join(&.{ at.slice(), "wall" });
    const before = sys.versionAt(wall.z());
    teller = .{};
    teller.tell(t.allocator, env, base, &mine, .{ 8, 4 });
    try t.expect(teller.photo == null and before.same(sys.versionAt(wall.z())));
    // Another photo under the old dots, or one cut short: ours is behind it.
    try t.expectError(error.Another, photoOf(a, base, uid, "wall", "own:other.png"));
    const whole = try private_file.readAlloc(a, wall.z(), 1000, null);
    try private_file.replace(wall.slice(), whole[0 .. whole.len - 1]);
    try t.expectEqualStrings("afterglow", lookOf(a, base, uid).wall.name);
    try t.expect(!Pictures.into(t.allocator, env, with.wall.name, &.{}, &out, 8, 4));
    // One of ours again: their photo isn't kept there.
    teller.tell(t.allocator, env, base, &secret, .{ 8, 4 });
    try t.expectError(error.NotFound, sys.stat(wall.z(), true));
}
