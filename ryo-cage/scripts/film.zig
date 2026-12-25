//! Stands in for the panel, as far as films go: nobody is asked, ryo-cast is started, and once apps can find the film
//! `/out/watch.sh SERIAL` is run. For scripts/film.sh. `FILM` is `screen`, or the title of a window,
//! `POINTER` how the mouse pointer is to be in it.

const std = @import("std");
const zui = @import("zui");
const more = @import("more");
const sys = zui.os.sys;
const spawn = zui.os.spawn;
const wl = zui.wl;
const p = wl.protocol;
const Desk = more.ryo_desk_v1;

pub const std_options: std.Options = .{ .signal_stack_size = zui.os.signal_stack_size };

const State = struct {
    conn: wl.Conn,
    registry: u32 = 0,
    desk: u32 = 0,
    want: []const u8,
    window: ?u32 = null,

    pub const HandleError = wl.Error;
    pub fn handle(s: *State, m: wl.Message) wl.Error!void {
        if (try m.as(p.wl_registry)) |e| if (e == .global and std.mem.eql(u8, e.global.interface, Desk.name)) {
            s.desk = try p.wl_registry.bind(&s.conn, s.registry, Desk, 6, e.global.name);
        };
        if (try m.as(Desk)) |e| if (e == .window and std.mem.eql(u8, e.window.title, s.want)) {
            s.window = e.window.window;
        };
    }
};

pub fn main(init: std.process.Init) !void {
    const env: sys.Environ = .of(init.minimal.environ);
    var s: State = .{ .conn = try .open(env), .want = env.get("FILM") orelse "screen" };
    s.registry = try p.wl_display.get_registry(&s.conn, 1);
    try s.conn.roundtrip(&s);
    // PipeWire and the window have their time to come.
    sys.sleepNs(3 * std.time.ns_per_s);
    if (std.mem.eql(u8, s.want, "screen")) s.window = 0;
    for (0..50) |_| {
        try s.conn.roundtrip(&s);
        if (s.window != null) break;
        sys.sleepNs(100 * std.time.ns_per_ms);
    }
    const line = try sys.socketPair();
    try Desk.film(&s.conn, s.desk, @fromBackingInt(line[1]), s.window orelse return error.NoSuchWindow);
    try s.conn.roundtrip(&s);
    const talk = try sys.socketPair();
    var number: [16]u8 = undefined;
    const cast = env.get("CAST") orelse "/out/ryo-cast";
    var path: [256]u8 = undefined;
    const program = try std.fmt.bufPrintSentinel(&path, "{s}", .{cast}, 0);
    var how: [32]u8 = undefined;
    const pointer = try std.fmt.bufPrintSentinel(&how, "{s}", .{env.get("POINTER") orelse "--pointer"}, 0);
    _ = try spawn.spawn(program.ptr, &.{ "ryo-cast", pointer, "--mhz", "144000" }, .{
        .environ = env,
        .stdin = talk[1],
        .stdout = talk[1],
        .stderr = 2,
        .set = &.{.{ .name = "WAYLAND_SOCKET", .value = try std.fmt.bufPrint(&number, "{d}", .{line[0]}) }},
        .keep = &.{line[0]},
    });
    sys.close(line[0]);
    sys.close(talk[1]);
    var buf: [512]u8 = undefined;
    while (true) {
        const n = try sys.read(talk[0], &buf);
        if (n == 0) break;
        std.debug.print("{s}", .{buf[0..n]});
        const at = std.mem.find(u8, buf[0..n], "serial=") orelse continue;
        const rest = buf[at + 7 .. n];
        const serial = rest[0 .. std.mem.findScalar(u8, rest, ' ') orelse rest.len];
        var word: [32]u8 = undefined;
        _ = try spawn.spawn("/usr/bin/bash", &.{ "bash", "/out/watch.sh", try std.fmt.bufPrintSentinel(&word, "{s}", .{serial}, 0) }, .{ .environ = env, .stdout = 1, .stderr = 2, .remove = &.{"WAYLAND_SOCKET"} });
    }
    while (true) sys.sleepNs(std.time.ns_per_hour);
}
