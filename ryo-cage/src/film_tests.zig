//! Films of the screen and of windows: what comes out must be what is there, whoever draws, and only the filmer
//! that was let in gets it.

const std = @import("std");
const zui = @import("zui");
const wl = zui.wl;
const p = wl.protocol;
const more = @import("more");
const sys = zui.os.sys;
const testing = std.testing;
const t = @import("tests.zig");
const Desk = t.Desk;
const App = t.App;
const Paper = t.Paper;
const input = @import("input_tests.zig");
const Person = input.Person;
const go = input.go;
const wt = @import("window_tests.zig");
const Panel = @import("shell_tests.zig").Panel;
const Guard = @import("lock_tests.zig").Guard;
const cards = @import("card_tests.zig");
const Shop = cards.Shop;
const Photos = cards.Photos;
const Card = @import("card.zig").Card;
const Client = @import("client.zig").Client;
const globals = @import("client.zig").globals;
const Rect = @import("region.zig").Rect;
const Region = @import("region.zig").Region;
const fences = @import("sync.zig");
const build_options = @import("build_options");

const D = more.ryo_desk_v1;
const Manager = more.ext_image_copy_capture_manager_v1;
const Session = more.ext_image_copy_capture_session_v1;
const Picture = more.ext_image_copy_capture_frame_v1;
const Alone = more.ext_image_copy_capture_cursor_session_v1;
const Screens = more.ext_output_image_capture_source_manager_v1;
const Windows = more.ext_foreign_toplevel_image_capture_source_manager_v1;
const Listed = more.ext_foreign_toplevel_list_v1;
const Handle = more.ext_foreign_toplevel_handle_v1;
const Dmabuf = more.zwp_linux_dmabuf_v1;

const red = 0xffff0000;
const green = 0xff00ff00;
const blue = 0xff0000ff;

/// The program that passes a film on, as far as the window program knows it.
const Filmer = struct {
    d: *Desk,
    conn: wl.Conn,
    client: *Client,
    registry: u32,
    /// The globals it was offered, as bits.
    offered: u128 = 0,
    shm: u32 = 0,
    window: u32 = 0,
    title: [32]u8 = @splat(0),
    closed: bool = false,
    session: u32 = 0,
    frame: u32 = 0,
    size: [2]u32 = .{ 0, 0 },
    /// How often it was told what buffers it needs.
    told: usize = 0,
    kinds: usize = 0,
    stopped: bool = false,
    ready: usize = 0,
    failed: ?u32 = null,
    at: u64 = 0,
    /// What was new in the last picture.
    damage: Region = .{},
    /// The pointer by itself, and what was said of it.
    alone: u32 = 0,
    spot: ?[2]i32 = null,
    tip: ?[2]i32 = null,
    heard: usize = 0,

    /// The panel lets it in. 0: to the screen.
    fn init(d: *Desk, q: *Panel, window: u32) !Filmer {
        const pair = try sys.socketPair();
        try D.film(&q.app.conn, q.id, @fromBackingInt(pair[1]), window);
        try q.app.sync(d);
        var f: Filmer = .{ .d = d, .conn = try .fromFd(pair[0], .client), .client = d.server.clients.items[d.server.clients.items.len - 1], .registry = undefined };
        errdefer f.conn.deinit();
        try testing.expect(f.client.sees != null);
        f.registry = try p.wl_display.get_registry(&f.conn, 1);
        try f.sync();
        f.shm = try f.bind(p.wl_shm, 1);
        return f;
    }

    fn deinit(f: *Filmer) void {
        f.damage.deinit(testing.allocator);
        f.conn.deinit();
        f.d.turn();
    }

    fn bind(f: *Filmer, comptime I: type, version: u32) !u32 {
        const name = for (globals, 1..) |g, name| {
            if (g[0] == &I.interface) break name;
        } else unreachable;
        const id = try f.conn.create(&I.interface, version);
        try f.conn.send(f.registry, 0, .{ @as(u32, @intCast(name)), @as([]const u8, I.name), version, id });
        return id;
    }

    fn offers(f: *const Filmer, comptime I: type) bool {
        for (globals, 1..) |g, name| if (g[0] == &I.interface) return f.offered >> @intCast(name) & 1 != 0;
        unreachable;
    }

    /// Begins the film.
    fn start(f: *Filmer, pointer: bool) !void {
        const source = try f.sourceOf();
        f.session = try Manager.create_session(&f.conn, try f.bind(Manager, 1), source, @intFromBool(pointer));
        try f.sync();
    }

    /// Begins the one of the pointer alone.
    fn startAlone(f: *Filmer) !void {
        const source = try f.sourceOf();
        const mouse = try p.wl_seat.get_pointer(&f.conn, try f.bind(p.wl_seat, 9));
        f.alone = try Manager.create_pointer_cursor_session(&f.conn, try f.bind(Manager, 1), source, mouse);
        f.session = try Alone.get_capture_session(&f.conn, f.alone);
        try f.sync();
    }

    fn sourceOf(f: *Filmer) !u32 {
        return if (f.client.sees.? == .screen)
            try Screens.create_source(&f.conn, try f.bind(Screens, 1), try f.bind(p.wl_output, 1))
        else from: {
            _ = try f.bind(Listed, 1);
            try f.sync();
            break :from try Windows.create_source(&f.conn, try f.bind(Windows, 1), f.window);
        };
    }

    /// Asks for a picture in this buffer. `old`: where it is behind.
    fn ask(f: *Filmer, buffer: u32, old: Rect) !void {
        try f.giveUp();
        f.frame = try Session.create_frame(&f.conn, f.session);
        try Picture.attach_buffer(&f.conn, f.frame, buffer);
        if (!old.empty()) try Picture.damage_buffer(&f.conn, f.frame, old.x0, old.y0, old.width(), old.height());
        try Picture.capture(&f.conn, f.frame);
        f.damage.clear();
        f.failed = null;
    }

    /// Turns until it has its picture.
    fn get(f: *Filmer, paper: *const Paper, old: Rect) !void {
        return f.getIn(paper.buffer, old);
    }
    fn getIn(f: *Filmer, buffer: u32, old: Rect) !void {
        const had = f.ready;
        try f.ask(buffer, old);
        for (0..200) |_| {
            try f.sync();
            if (f.failed) |_| return error.Failed;
            if (f.ready > had) return;
            // Mesa's pretend card and a real one both take their time.
            for (f.d.server.films.all.items) |it| if (it.frame) |x| if (x.fence) |fd| fences.wait(fd, std.time.ns_per_s);
        }
        return error.NoPicture;
    }

    /// Asks, and nothing may come.
    fn wait(f: *Filmer, paper: *const Paper) !void {
        const had = f.ready;
        try f.ask(paper.buffer, .{});
        for (0..4) |_| try f.sync();
        try testing.expect(f.ready == had and f.failed == null);
        try f.giveUp();
    }

    fn giveUp(f: *Filmer) !void {
        if (f.frame != 0) try Picture.destroy(&f.conn, f.frame);
        f.frame = 0;
        try f.conn.flush();
    }

    fn sync(f: *Filmer) !void {
        f.conn.flush() catch {};
        f.d.turn();
        try f.listen();
    }

    fn listen(f: *Filmer) !void {
        while (f.conn.next() catch return) |m| {
            if (try m.as(p.wl_registry)) |e| if (e == .global) {
                f.offered |= @as(u128, 1) << @intCast(e.global.name);
            };
            if (try m.as(Listed)) |e| if (e == .toplevel) {
                f.window = e.toplevel.toplevel;
            };
            if (try m.as(Handle)) |e| switch (e) {
                .title => |x| @memcpy(f.title[0..x.title.len], x.title),
                .closed => f.closed = true,
                else => {},
            };
            if (try m.as(Alone)) |e| {
                f.heard += 1;
                switch (e) {
                    .enter => f.spot = .{ -1000, -1000 },
                    .leave => f.spot = null,
                    .position => |x| {
                        try testing.expect(f.spot != null);
                        f.spot = .{ x.x, x.y };
                    },
                    .hotspot => |x| f.tip = .{ x.x, x.y },
                }
            }
            if (try m.as(Session)) |e| switch (e) {
                .buffer_size => |x| f.size = .{ x.width, x.height },
                .dmabuf_format => |x| f.kinds = x.modifiers.bytes.len / 8,
                .done => f.told += 1,
                .stopped => f.stopped = true,
                else => {},
            };
            if (try m.as(Picture)) |e| switch (e) {
                .damage => |x| try f.damage.add(testing.allocator, .of(x.x, x.y, x.width, x.height)),
                .presentation_time => |x| f.at = @as(u64, x.tv_sec_lo) * std.time.ns_per_s + x.tv_nsec,
                .ready => f.ready += 1,
                .failed => |x| f.failed = x.reason,
                else => {},
            };
        }
    }

    /// Memory of the film's size. The caller frees it.
    fn paperOf(f: *Filmer) !Paper {
        // `Paper` wants an app; all it needs of it is here.
        var a: App = undefined;
        a.conn = f.conn;
        a.shm = f.shm;
        defer f.conn = a.conn;
        return .init(&a, @intCast(f.size[0]), @intCast(f.size[1]), t.xrgb, 0x123456);
    }
};

/// The film shows what the screen shows, but for `but`.
fn expectScreen(d: *Desk, paper: *Paper, but: Rect) !void {
    const w = d.server.screen.width;
    const card = d.server.screen.card;
    const pixels = if (card) |it| try it.read(testing.allocator) else d.server.screen.painter.pixels;
    defer if (card != null) testing.allocator.free(pixels);
    for (pixels, paper.pixels(), 0..) |want, is, i| {
        if (but.has(@intCast(i % w), @intCast(i / w))) continue;
        if (want | 0xff000000 != is | 0xff000000) {
            std.debug.print("pixel {d}, {d}: {x} on the screen, {x} in the film\n", .{ i % w, i / w, want, is });
            return error.TestUnexpectedResult;
        }
    }
}
fn pixel(paper: *Paper, x: usize, y: usize) u32 {
    return paper.pixels()[y * @as(usize, @intCast(paper.w)) + x] | 0xff000000;
}
fn repaint(k: *Person, d: *Desk, r: Rect, color: u32) !void {
    k.paper.fill(r, color);
    try p.wl_surface.attach(&k.app.conn, k.win.surface, k.paper.buffer, 0, 0);
    try p.wl_surface.damage_buffer(&k.app.conn, k.win.surface, r.x0, r.y0, r.width(), r.height());
    try p.wl_surface.commit(&k.app.conn, k.win.surface);
    try k.app.sync(d);
}

test "only a program that was let in is offered films, and nothing beside them" {
    var d: Desk = try .init(testing.allocator, 100, 80, 120);
    defer d.deinit();
    var a: Person = undefined;
    try a.init(&d, 10, 10, 40, 30, red);
    defer a.deinit();
    var q: Panel = undefined;
    try q.initAs(&d, 6);
    defer q.deinit();
    var screen: Filmer = try .init(&d, &q, 0);
    defer screen.deinit();
    try testing.expectEqual(5, @popCount(screen.offered));
    try testing.expect(screen.offers(p.wl_shm) and screen.offers(p.wl_output) and screen.offers(Manager) and screen.offers(Screens));
    var window: Filmer = try .init(&d, &q, wt.windowOf(&a).number);
    defer window.deinit();
    try testing.expectEqual(5, @popCount(window.offered));
    try testing.expect(window.offers(p.wl_shm) and window.offers(Listed) and window.offers(Manager) and window.offers(Windows));
    // Asked for all the same, it isn't there.
    _ = try window.bind(Screens, 1);
    try window.sync();
    try testing.expect(std.mem.find(u8, t.reason_buf[0..t.reason_len], "no global") != null);
    for ([_]bool{ false, true }) |panel| {
        var b: App = try .init(&d);
        defer b.deinit();
        b.client.who = if (panel) .panel else .app;
        _ = try b.bind(Manager, 1);
        try b.sync(&d);
        try testing.expect(std.mem.find(u8, t.reason_buf[0..t.reason_len], "no global") != null);
    }
    // A socket that nobody holds any more.
    const pair = try sys.socketPair();
    sys.close(pair[0]);
    const before = d.server.clients.items.len;
    try D.film(&q.app.conn, q.id, @fromBackingInt(pair[1]), 0);
    try q.app.sync(&d);
    d.turn();
    try testing.expectEqual(before, d.server.clients.items.len);
}

fn wholeScreen(card: ?*Card) !void {
    var d: Desk = try .initWith(testing.allocator, 200, 120, 120, card);
    defer d.deinit();
    var a: Person = undefined;
    try a.init(&d, 20, 10, 80, 60, red);
    defer a.deinit();
    var q: Panel = undefined;
    try q.initAs(&d, 6);
    defer q.deinit();
    go(&d, 190, 110);
    var f: Filmer = try .init(&d, &q, 0);
    defer f.deinit();
    try f.start(false);
    try testing.expectEqual([2]u32{ 200, 120 }, f.size);
    try testing.expectEqual(1, f.told);
    var one = try f.paperOf();
    defer one.deinit();
    // The first is there at once, though nothing moves, and all of it is new.
    try f.get(&one, .of(0, 0, 200, 120));
    try testing.expectEqualSlices(Rect, &.{.of(0, 0, 200, 120)}, f.damage.rects());
    try testing.expect(f.at > 0);
    try expectScreen(&d, &one, .{});
    try testing.expectEqual(@as(u32, red), pixel(&one, 30, 20));
    // Then only when something is, and only that is drawn.
    one.fill(.of(0, 0, 200, 120), 0x777777);
    try f.wait(&one);
    try f.ask(one.buffer, .{});
    try f.sync();
    try repaint(&a, &d, .of(5, 5, 10, 8), green);
    for (0..20) |_| if (f.ready < 2) {
        try f.sync();
        for (d.server.films.all.items) |it| if (it.frame) |x| if (x.fence) |fd| fences.wait(fd, std.time.ns_per_s);
    };
    try testing.expectEqual(2, f.ready);
    try testing.expectEqualSlices(Rect, &.{.of(25, 15, 10, 8)}, f.damage.rects());
    try testing.expectEqual(@as(u32, green), pixel(&one, 30, 20));
    try testing.expectEqual(@as(u32, 0xff777777), pixel(&one, 30, 50));
    // What happened while nobody asked is in the next one. The mouse isn't, nor does it wake the film.
    try repaint(&a, &d, .of(60, 40, 5, 5), blue);
    try repaint(&a, &d, .of(0, 0, 3, 3), blue);
    go(&d, 50, 50);
    d.turn();
    try f.get(&one, .of(0, 0, 200, 120));
    try testing.expectEqual(2, f.damage.rects().len);
    try expectScreen(&d, &one, .{});
    go(&d, 60, 60);
    try f.wait(&one);
    // The card is slow. A picture that is given up before it is drawn wasn't seen: the next one has what was new in it.
    if (card == null) return;
    const slow = try sys.eventFd();
    defer sys.close(slow);
    try f.ask(one.buffer, .{});
    try f.conn.flush();
    _ = f.client.work();
    a.paper.fill(.of(30, 30, 4, 4), blue);
    try p.wl_surface.attach(&a.app.conn, a.win.surface, a.paper.buffer, 0, 0);
    try p.wl_surface.damage_buffer(&a.app.conn, a.win.surface, 30, 30, 4, 4);
    try p.wl_surface.commit(&a.app.conn, a.win.surface);
    try a.app.conn.flush();
    _ = a.app.client.work();
    _ = d.server.settle(true);
    d.server.films.work(&d.server);
    const x = d.server.films.all.items[0].frame.?;
    try testing.expect(x.state == .drawn);
    if (x.fence) |fd| sys.close(fd);
    x.fence = fences.dup(slow);
    var fds: std.ArrayList(std.os.linux.pollfd) = .empty;
    defer fds.deinit(testing.allocator);
    try testing.expect(!try d.server.waitsFor(testing.allocator, &fds));
    try testing.expectEqual(1, fds.items.len);
    for (0..3) |_| try f.sync();
    try testing.expectEqual(3, f.ready);
    try f.get(&one, .of(0, 0, 200, 120));
    try testing.expectEqualSlices(Rect, &.{.of(50, 40, 4, 4)}, f.damage.rects());
    try expectScreen(&d, &one, .{});
}

test "a film of the screen: the first picture, then only what is new, and nothing is lost" {
    try wholeScreen(null);
}
test "a film of the screen, with the card" {
    try wholeScreen(try Shop.card());
}

fn oneWindow(card: ?*Card) !void {
    var d: Desk = try .initWith(testing.allocator, 300, 200, 120, card);
    defer d.deinit();
    const v = &d.server;
    var a: Person = undefined;
    try a.init(&d, 20, 10, 80, 60, red);
    defer a.deinit();
    // It would have a shadow and round corners.
    v.scene.style.corner.radius = 10;
    v.scene.style.shadow.strength = 0.4;
    v.changed();
    try p.xdg_toplevel.set_title(&a.app.conn, a.win.toplevel, "a page");
    try a.app.sync(&d);
    const w = wt.windowOf(&a);
    var q: Panel = undefined;
    try q.initAs(&d, 6);
    defer q.deinit();
    var f: Filmer = try .init(&d, &q, w.number);
    defer f.deinit();
    try f.start(false);
    try testing.expectEqualStrings("a page", std.mem.sliceTo(&f.title, 0));
    try testing.expectEqual([2]u32{ 80, 60 }, f.size);
    var one = try f.paperOf();
    defer one.deinit();
    try f.get(&one, .of(0, 0, 80, 60));
    for (one.pixels()) |x| try testing.expectEqual(@as(u32, red), x | 0xff000000);
    // Another one over it, and another place, change nothing in the film.
    var b: Person = undefined;
    try b.init(&d, 30, 20, 60, 60, blue);
    defer b.deinit();
    w.x = 100;
    w.y = 50;
    v.changed();
    d.rest();
    try f.wait(&one);
    try repaint(&a, &d, .of(0, 0, 40, 20), green);
    try f.get(&one, .of(0, 0, 80, 60));
    try testing.expectEqualSlices(Rect, &.{.of(0, 0, 40, 20)}, f.damage.rects());
    try testing.expect(pixel(&one, 39, 19) == green and pixel(&one, 40, 19) == red);
    // Its menu is in it, as far as it lies over the window.
    var list: Paper = try .init(&a.app, 30, 30, t.xrgb, 0xffff00);
    defer list.deinit();
    const menu = try a.menu(a.win.xdg, 60, 10, 30, 30);
    try a.showMenu(&d, menu, &list);
    try f.get(&one, .of(0, 0, 80, 60));
    try testing.expectEqual(@as(u32, 0xffffff00), pixel(&one, 65, 25));
    try p.xdg_popup.destroy(&a.app.conn, menu.popup);
    try p.xdg_surface.destroy(&a.app.conn, menu.xdg);
    try p.wl_surface.destroy(&a.app.conn, menu.surface);
    try a.app.sync(&d);
    try f.get(&one, .of(0, 0, 80, 60));
    try testing.expectEqual(@as(u32, red), pixel(&one, 65, 25));

    // Put away, on another workspace, behind a locked screen: it goes on, but not while it is locked.
    v.minimize(w);
    try a.app.sync(&d);
    try testing.expectEqual(0, a.app.states & wt.bit(wt.S.suspended));
    a.app.frames = 0;
    _ = try p.wl_surface.frame(&a.app.conn, a.win.surface);
    try repaint(&a, &d, .of(0, 0, 80, 60), blue);
    try a.app.sync(&d);
    try testing.expectEqual(1, a.app.frames);
    try f.get(&one, .of(0, 0, 80, 60));
    try testing.expectEqual(@as(u32, blue), pixel(&one, 70, 50));
    // Seen once, it isn't new again.
    try f.wait(&one);
    v.raise(w);
    v.sendTo(w, 3);
    try repaint(&a, &d, .of(0, 0, 80, 60), red);
    try f.get(&one, .of(0, 0, 80, 60));
    try testing.expectEqual(@as(u32, red), pixel(&one, 70, 50));

    // The film ends: the app hears that nobody looks any more.
    try Session.destroy(&f.conn, f.session);
    try f.sync();
    try a.app.sync(&d);
    try testing.expect(a.app.states & wt.bit(wt.S.suspended) != 0);
    try testing.expectEqual(0, v.films.all.items.len);
}

test "a film of a window shows it alone, wherever it is" {
    try oneWindow(null);
}
test "a film of a window, with the card" {
    try oneWindow(try Shop.card());
}

fn withPointer(card: ?*Card) !void {
    var d: Desk = try .initWith(testing.allocator, 300, 200, 120, card);
    defer d.deinit();
    var a: Person = undefined;
    try a.init(&d, 50, 50, 100, 80, red);
    defer a.deinit();
    var q: Panel = undefined;
    try q.initAs(&d, 6);
    defer q.deinit();
    go(&d, 250, 150);
    var whole: Filmer = try .init(&d, &q, 0);
    defer whole.deinit();
    try whole.start(true);
    var alone: Filmer = try .init(&d, &q, wt.windowOf(&a).number);
    defer alone.deinit();
    try alone.start(true);
    var one = try whole.paperOf();
    defer one.deinit();
    var two = try alone.paperOf();
    defer two.deinit();
    try whole.get(&one, .of(0, 0, 300, 200));
    try alone.get(&two, .of(0, 0, 100, 80));
    // The mouse is over the screen, but not over the window.
    const spot: Rect = .of(240, 140, 60, 60);
    try expectScreen(&d, &one, spot);
    var dots: usize = 0;
    for (0..60 * 60) |i| dots += @intFromBool(pixel(&one, 240 + i % 60, 140 + i / 60) != t.background);
    try testing.expect(dots > 20);
    for (two.pixels()) |x| try testing.expectEqual(@as(u32, red), x | 0xff000000);
    // Over it, it is in both, and leaves nothing where it was. Only the parts that are new are drawn.
    go(&d, 80, 90);
    d.turn();
    try whole.get(&one, .{});
    try alone.get(&two, .{});
    try expectScreen(&d, &one, .of(70, 80, 40, 40));
    dots = 0;
    for (two.pixels(), 0..) |x, i| if (x | 0xff000000 != red) {
        dots += 1;
        try testing.expect(Rect.of(20, 30, 40, 40).has(@intCast(i % 100), @intCast(i / 100)));
    };
    try testing.expect(dots > 20);
    // What is drawn under it doesn't draw it twice.
    const before = try testing.allocator.dupe(u32, two.pixels());
    defer testing.allocator.free(before);
    try repaint(&a, &d, .of(0, 0, 100, 41), red);
    try alone.get(&two, .{});
    for (before, two.pixels()) |x, y| try testing.expectEqual(x | 0xff000000, y | 0xff000000);
    go(&d, 250, 20);
    d.turn();
    try alone.get(&two, .{});
    for (two.pixels()) |x| try testing.expectEqual(@as(u32, red), x | 0xff000000);
}

test "the mouse pointer is in a film that wants it, and leaves no trace" {
    try withPointer(null);
}
test "the mouse pointer in a film, with the card" {
    try withPointer(try Shop.card());
}

fn pointerAlone(card: ?*Card) !void {
    var d: Desk = try .initWith(testing.allocator, 300, 200, 120, card);
    defer d.deinit();
    const v = &d.server;
    var a: Person = undefined;
    try a.init(&d, 50, 50, 100, 80, red);
    defer a.deinit();
    var q: Panel = undefined;
    try q.initAs(&d, 6);
    defer q.deinit();
    go(&d, 250, 150);
    var whole: Filmer = try .init(&d, &q, 0);
    defer whole.deinit();
    try whole.startAlone();
    var window: Filmer = try .init(&d, &q, wt.windowOf(&a).number);
    defer window.deinit();
    try window.startAlone();
    try testing.expectEqual([2]i32{ 250, 150 }, whole.spot.?);
    try testing.expectEqual(null, window.spot);
    // What it looks like, just as the monitor has it.
    const image = (try v.cursorImage()).?;
    try testing.expectEqual([2]u32{ image.width, image.height }, whole.size);
    try testing.expectEqual(0, whole.kinds);
    var paper = try whole.paperOf();
    defer paper.deinit();
    try whole.get(&paper, .{});
    try testing.expectEqualSlices(u32, image.pixels, paper.pixels());
    try testing.expectEqual(image.tip, whole.tip.?);
    // It moves: that is told, once for each picture of the screen, and it looks as before.
    try whole.ask(paper.buffer, .{});
    try whole.sync();
    whole.heard = 0;
    go(&d, 120, 100);
    try whole.sync();
    try window.sync();
    try testing.expectEqual([2]i32{ 120, 100 }, whole.spot.?);
    try testing.expectEqual([2]i32{ 70, 50 }, window.spot.?);
    try testing.expectEqual(1, whole.heard);
    try testing.expectEqual(1, whole.ready);
    try whole.sync();
    try testing.expectEqual(1, whole.heard);
    // Another look: only then there is another picture.
    v.focus.setCursor(v, .{ .kind = .text });
    d.turn();
    for (0..3) |_| try whole.sync();
    try testing.expectEqual(2, whole.ready);
    const other = (try v.cursorImage()).?;
    try testing.expectEqualSlices(u32, other.pixels, paper.pixels());
    try testing.expectEqual(other.tip, whole.tip.?);
    // It is hidden, and comes back. Off the window it is only over the screen.
    v.focus.setCursor(v, .hidden);
    d.turn();
    try whole.sync();
    try testing.expectEqual(null, whole.spot);
    v.focus.setCursor(v, .{ .kind = .text });
    go(&d, 10, 12);
    d.turn();
    try whole.sync();
    try window.sync();
    try testing.expectEqual([2]i32{ 10, 12 }, whole.spot.?);
    try testing.expectEqual(null, window.spot);
    // A second film of it is a mistake. One whose pointer goes stops.
    try Alone.destroy(&window.conn, window.alone);
    try window.sync();
    try testing.expect(window.stopped);
    _ = try Alone.get_capture_session(&whole.conn, whole.alone);
    try whole.sync();
    try testing.expect(std.mem.find(u8, t.reason_buf[0..t.reason_len], "its film already") != null);
}

test "the mouse pointer by itself: where it is, and what it looks like" {
    try pointerAlone(null);
}
test "the mouse pointer by itself, with the card" {
    try pointerAlone(try Shop.card());
}

test "a film follows the size of its window, and ends with it" {
    var d: Desk = try .init(testing.allocator, 300, 200, 120);
    defer d.deinit();
    const v = &d.server;
    var a: Person = undefined;
    try a.init(&d, 20, 10, 80, 60, red);
    defer a.deinit();
    const w = wt.windowOf(&a);
    var q: Panel = undefined;
    try q.initAs(&d, 6);
    defer q.deinit();
    var f: Filmer = try .init(&d, &q, w.number);
    defer f.deinit();
    try f.start(false);
    var one = try f.paperOf();
    defer one.deinit();
    try f.get(&one, .of(0, 0, 80, 60));
    // Pulled at, the film stays as large as it was until the hand lets go.
    go(&d, 100, 70);
    wt.down(&d, 0x110);
    try testing.expect(v.focus.pulls(w));
    try wt.follow(&a, &d);
    go(&d, 120, 90);
    try wt.follow(&a, &d);
    try testing.expectEqual(100, w.place().width());
    try testing.expectEqual(1, f.told);
    try f.get(&one, .of(0, 0, 80, 60));
    wt.up(&d, 0x110);
    try wt.follow(&a, &d);
    try f.sync();
    try testing.expectEqual(2, f.told);
    try testing.expectEqual([2]u32{ 100, 80 }, f.size);
    // The old buffer doesn't fit any more.
    try testing.expectError(error.Failed, f.get(&one, .{}));
    try testing.expectEqual(Picture.FailureReason.buffer_constraints, f.failed.?);
    var two = try f.paperOf();
    defer two.deinit();
    try f.get(&two, .of(0, 0, 100, 80));
    for (two.pixels()) |x| try testing.expectEqual(@as(u32, red), x | 0xff000000);
    // Another scale is another size.
    try d.reshape(.{ .width = 600, .height = 400, .scale = 240, .mhz = 60_000 });
    try f.sync();
    try testing.expectEqual([2]u32{ 200, 160 }, f.size);
    // It closes while a picture is asked for.
    try f.ask(two.buffer, .{});
    try p.xdg_toplevel.destroy(&a.app.conn, a.win.toplevel);
    try a.app.sync(&d);
    try f.sync();
    try testing.expect(f.stopped and f.closed);
    try testing.expect(f.failed != null);
    try testing.expectError(error.Failed, f.get(&two, .{}));
    try testing.expectEqual(Picture.FailureReason.stopped, f.failed.?);
}

test "a film shows the lock, and one of a window waits behind it" {
    var d: Desk = try .init(testing.allocator, 200, 120, 120);
    defer d.deinit();
    var a: Person = undefined;
    try a.init(&d, 20, 10, 80, 60, red);
    defer a.deinit();
    var q: Panel = undefined;
    try q.initAs(&d, 6);
    defer q.deinit();
    var whole: Filmer = try .init(&d, &q, 0);
    defer whole.deinit();
    try whole.start(false);
    var alone: Filmer = try .init(&d, &q, wt.windowOf(&a).number);
    defer alone.deinit();
    try alone.start(false);
    var one = try whole.paperOf();
    defer one.deinit();
    var two = try alone.paperOf();
    defer two.deinit();
    try whole.get(&one, .of(0, 0, 200, 120));
    try alone.get(&two, .of(0, 0, 80, 60));
    var g: Guard = undefined;
    try g.init(&d, false);
    defer g.deinit();
    try g.lock(&d, blue);
    try repaint(&a, &d, .of(0, 0, 10, 10), green);
    try whole.get(&one, .of(0, 0, 200, 120));
    for (one.pixels()) |x| try testing.expectEqual(@as(u32, blue), x | 0xff000000);
    try alone.wait(&two);
    try testing.expectEqual(@as(u32, red), pixel(&two, 5, 5));
    try g.open(&d);
    d.rest();
    try alone.get(&two, .of(0, 0, 80, 60));
    try testing.expectEqual(@as(u32, green), pixel(&two, 5, 5));
}

test "broken rules of films" {
    var d: Desk = try .init(testing.allocator, 100, 80, 120);
    defer d.deinit();
    var q: Panel = undefined;
    try q.initAs(&d, 6);
    defer q.deinit();
    const Case = enum { options, twice, damage, no_buffer, again, late };
    for (std.enums.values(Case)) |case| {
        var f: Filmer = try .init(&d, &q, 0);
        defer f.deinit();
        const c = &f.conn;
        if (case == .options) {
            const source = try Screens.create_source(c, try f.bind(Screens, 1), try f.bind(p.wl_output, 1));
            _ = try Manager.create_session(c, try f.bind(Manager, 1), source, 2);
        } else {
            try f.start(true);
            var paper = try f.paperOf();
            defer paper.deinit();
            const frame = try Session.create_frame(c, f.session);
            switch (case) {
                .options => unreachable,
                .twice => _ = try Session.create_frame(c, f.session),
                .damage => try Picture.damage_buffer(c, frame, 0, 0, 0, 5),
                .no_buffer => try Picture.capture(c, frame),
                .again, .late => {
                    try Picture.attach_buffer(c, frame, paper.buffer);
                    try Picture.capture(c, frame);
                    if (case == .again) try Picture.capture(c, frame) else try Picture.attach_buffer(c, frame, paper.buffer);
                },
            }
        }
        const before = d.server.clients.items.len;
        try f.sync();
        try testing.expectEqual(before - 1, d.server.clients.items.len);
        const want = switch (case) {
            .options => "options 2",
            .twice => "the last picture",
            .damage => "by 5",
            .no_buffer => "no buffer",
            .again, .late => "asked for already",
        };
        try testing.expect(std.mem.find(u8, t.reason_buf[0..t.reason_len], want) != null);
    }
}

test "a film goes straight into the filmer's own picture in the card" {
    const card = try Shop.card();
    const photos: Photos = try .init(200, 120);
    defer photos.deinit();
    photos.fill(0, .of(0, 0, 200, 120), 0x777777);
    var d: Desk = try .initWith(testing.allocator, 200, 120, 120, card);
    defer d.deinit();
    var a: Person = undefined;
    try a.init(&d, 20, 10, 80, 60, red);
    defer a.deinit();
    var q: Panel = undefined;
    try q.initAs(&d, 6);
    defer q.deinit();
    var f: Filmer = try .init(&d, &q, 0);
    defer f.deinit();
    try f.start(false);
    try testing.expect(f.kinds > 0);
    // The card's first canvas is the filmer's buffer here; it reads it itself.
    const dmabuf = try f.bind(Dmabuf, 3);
    const buffer = try photos.buffer(&f.conn, dmabuf, 0);
    const all: Rect = .of(0, 0, 200, 120);
    try f.getIn(buffer, all);
    try testing.expectEqualSlices(Rect, &.{all}, f.damage.rects());
    try testing.expectEqual(@as(u32, red), try photos.at(0, 30, 20));
    try testing.expectEqual(@as(u32, t.background), try photos.at(0, 5, 5));
    try repaint(&a, &d, .of(5, 5, 10, 8), green);
    try f.getIn(buffer, .{});
    try testing.expectEqualSlices(Rect, &.{.of(25, 15, 10, 8)}, f.damage.rects());
    try testing.expectEqual(@as(u32, green), try photos.at(0, 30, 20));
    try testing.expectEqual(@as(u32, red), try photos.at(0, 40, 20));
    // Then into memory, and back: neither misses what went into the other.
    var paper = try f.paperOf();
    defer paper.deinit();
    try repaint(&a, &d, .of(0, 0, 4, 4), blue);
    try f.get(&paper, all);
    try expectScreen(&d, &paper, .{});
    try repaint(&a, &d, .of(20, 20, 4, 4), blue);
    try f.getIn(buffer, .of(20, 10, 4, 4));
    try testing.expectEqual(@as(u32, blue), try photos.at(0, 21, 11));
    try testing.expectEqual(@as(u32, blue), try photos.at(0, 41, 31));
    try repaint(&a, &d, .of(30, 30, 4, 4), green);
    try f.get(&paper, .of(40, 30, 4, 4));
    try expectScreen(&d, &paper, .{});
}

/// Windows, the mouse and the filmers do anything in any order. What the films show in the end is what is there.
fn anything(card: ?*Card, rounds: usize) !void {
    var random = std.Random.DefaultPrng.init(build_options.seed);
    const rnd = random.random();
    var d: Desk = try .initWith(testing.allocator, 160, 120, 120, card);
    defer d.deinit();
    const v = &d.server;
    v.scene.style.corner.radius = 6;
    v.scene.style.shadow.strength = 0.4;
    var q: Panel = undefined;
    try q.initAs(&d, 6);
    defer q.deinit();
    for (0..rounds) |round| {
        errdefer std.debug.print("round {d}\n", .{round});
        q.len = 0;
        var people: [2]Person = undefined;
        for (&people, 0..) |*k, i| try k.init(&d, 10 + 40 * @as(i32, @intCast(i)), 10, 60, 50, rnd.int(u32));
        defer for (&people) |*k| k.deinit();
        const n = wt.windowOf(&people[0]).number;
        var films: [2]Filmer = undefined;
        var papers: [2][2]Paper = undefined;
        // Where each buffer is behind, as a filmer that passes films on counts it.
        var behind: [2][2]Rect = undefined;
        for (&films, &papers, &behind, [_]u32{ 0, n }) |*f, *two, *old, what| {
            f.* = try .init(&d, &q, what);
            try f.start(false);
            for (two, old) |*paper, *r| {
                paper.* = try f.paperOf();
                r.* = .of(0, 0, paper.w, paper.h);
            }
        }
        defer for (&films, &papers) |*f, *two| {
            for (two) |*paper| paper.deinit();
            f.deinit();
        };
        for (0..40) |_| switch (rnd.uintLessThan(u32, 10)) {
            0...3 => {
                const k = &people[rnd.uintLessThan(usize, 2)];
                try repaint(k, &d, .of(rnd.uintLessThan(u31, 50), rnd.uintLessThan(u31, 40), rnd.intRangeAtMost(i32, 1, 20), rnd.intRangeAtMost(i32, 1, 20)), rnd.int(u32));
            },
            4 => {
                const w = wt.windowOf(&people[rnd.uintLessThan(usize, 2)]);
                w.x = rnd.intRangeAtMost(i32, -20, 120);
                w.y = rnd.intRangeAtMost(i32, -20, 90);
                v.changed();
            },
            5 => {
                const w = wt.windowOf(&people[rnd.uintLessThan(usize, 2)]);
                switch (rnd.uintLessThan(u32, 4)) {
                    0 => v.minimize(w),
                    1 => v.sendTo(w, rnd.uintLessThan(u8, 2)),
                    else => v.raise(w),
                }
            },
            6 => go(&d, rnd.float(f64) * 160, rnd.float(f64) * 120),
            7 => if (card) |it| if (rnd.uintLessThan(u32, 8) == 0) {
                it.crash = true;
                v.changed();
            },
            else => {
                const i = rnd.uintLessThan(usize, 2);
                try film(&films[i], &papers[i], &behind[i], rnd);
            },
        };
        // In the end each has all that is there, in both of its buffers.
        for (&films, &papers, &behind, 0..) |*f, *two, *old, i| for (two, 0..) |*paper, j| {
            for (0..4) |_| try film(f, two, old, rnd);
            if (!old[j].empty()) {
                // Nothing is new, so nothing comes: something must be.
                const w = wt.windowOf(&people[0]);
                w.x = 10;
                w.y = 10;
                v.raise(w);
                d.rest();
                try repaint(&people[0], &d, .of(0, 0, 1, 1), rnd.int(u32));
                try f.get(paper, old[j]);
                const drew = f.damage.bounds();
                old[j] = .{};
                old[1 - j] = old[1 - j].around(drew);
            }
            if (i == 0) try expectScreen(&d, paper, .{}) else for (paper.pixels(), people[0].paper.pixels()) |is, want| try testing.expectEqual(want | 0xff000000, is | 0xff000000);
        };
    }
}

/// Asks for a picture in one of two buffers, or takes the one that was asked for.
fn film(f: *Filmer, papers: *[2]Paper, behind: *[2]Rect, rnd: std.Random) !void {
    const i = rnd.uintLessThan(usize, 2);
    const had = f.ready;
    try f.ask(papers[i].buffer, behind[i]);
    for (0..3) |_| {
        try f.sync();
        try testing.expect(f.failed == null);
        for (f.d.server.films.all.items) |it| if (it.frame) |x| if (x.fence) |fd| fences.wait(fd, std.time.ns_per_s);
    }
    // Given up: what was drawn into it doesn't count.
    if (f.ready == had) {
        try f.giveUp();
        try f.sync();
        behind[i] = .of(0, 0, papers[i].w, papers[i].h);
        return;
    }
    behind[i] = .{};
    behind[1 - i] = behind[1 - i].around(f.damage.bounds());
}

test "whatever happens, a film shows what is there" {
    try anything(null, @max(3, build_options.fuzz_rounds / 20));
}
test "whatever happens, a film shows what is there, with the card" {
    try anything(try Shop.card(), @max(3, build_options.fuzz_rounds / 50));
}
