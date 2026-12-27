//! The icons of the apps, as the panel gave them (`ryo_desk_v1.icon`): for the windows to choose from with Alt+Tab.
//! The panel finds and draws them anyway, for its dock. Here none is looked for, and no file of an app is opened.

const std = @import("std");
const zui = @import("zui");
const objects = @import("objects.zig");
const Allocator = std.mem.Allocator;
const Plate = objects.Plate;

pub const Icons = struct {
    gpa: Allocator,
    all: std.ArrayList(Icon) = .empty,
    /// How many pixels the pictures have that are on the screen.
    total: usize = 0,

    /// More apps than this are never open at once. The one that came first makes room.
    pub const most = 64;
    /// Pixels along a side.
    pub const largest = 256;

    const Icon = struct {
        app: []u8,
        side: u32,
        /// As it came: premultiplied, row after row.
        pixels: []u32,
        /// At the size it was last shown.
        plate: ?Plate = null,
    };

    pub fn deinit(s: *Icons) void {
        for (s.all.items) |*i| s.free(i);
        s.all.deinit(s.gpa);
    }

    fn free(s: *Icons, i: *Icon) void {
        if (i.plate) |*plate| plate.deinit(s.gpa);
        s.gpa.free(i.pixels);
        s.gpa.free(i.app);
    }

    /// Takes over what the file holds, in place of the icon the app had. The file is only read here, so it is no matter
    /// what becomes of it later.
    pub fn put(s: *Icons, app: []const u8, side: u32, fd: zui.os.sys.fd_t) error{ OutOfMemory, Failed }!void {
        if (side == 0 or side > largest) return error.Failed;
        const pixels = try s.gpa.alloc(u32, side * side);
        errdefer s.gpa.free(pixels);
        try objects.readAll(fd, std.mem.sliceAsBytes(pixels), 0);
        const name = try s.gpa.dupe(u8, app);
        errdefer s.gpa.free(name);
        try s.all.ensureTotalCapacity(s.gpa, most);
        const old: ?usize = for (s.all.items, 0..) |*i, n| {
            if (std.mem.eql(u8, i.app, app)) break n;
        } else if (s.all.items.len == most) 0 else null;
        if (old) |n| {
            s.free(&s.all.items[n]);
            _ = s.all.orderedRemove(n);
        }
        s.all.appendAssumeCapacity(.{ .app = name, .side = side, .pixels = pixels });
    }

    /// The app's icon, so many pixels wide and high. Null: the panel gave none.
    pub fn at(s: *Icons, app: []const u8, px: u32) Allocator.Error!?*Plate {
        const i = for (s.all.items) |*i| {
            if (std.mem.eql(u8, i.app, app)) break i;
        } else return null;
        if (i.plate) |*plate| {
            if (plate.picture.width == px) return plate;
            plate.deinit(s.gpa);
            i.plate = null;
        }
        var plate: Plate = try .init(s.gpa, &s.total, px, px, false);
        errdefer plate.deinit(s.gpa);
        try zui.draw.resize.resize(s.gpa, plate.picture.pixels, px, px, .{ .pixels = i.pixels, .width = i.side, .height = i.side }, zui.draw.resize.crisp);
        i.plate = plate;
        return &i.plate.?;
    }

    /// The picture was drawn, so nothing in it is new any more.
    pub fn drawn(s: *Icons) void {
        for (s.all.items) |*i| if (i.plate) |*plate| plate.fresh.clear();
    }

    /// Nobody chooses: only the icons as they came are kept.
    pub fn rest(s: *Icons) void {
        for (s.all.items) |*i| if (i.plate) |*plate| {
            plate.deinit(s.gpa);
            i.plate = null;
        };
    }
};
