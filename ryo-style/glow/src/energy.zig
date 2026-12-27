//! How fast the computer runs, and whether it may rest: a slider with the three power modes, and a switch that keeps
//! the screen on for work that takes longer. Both are one click away, for whoever changes them many times a day.
//!
//! The modes are those of power-profiles-daemon, as in Settings. Without it only the switch is there. The switch holds
//! until it is turned off or the session ends, and is never written down: a computer that stays awake for weeks because
//! of one evening would be a bad surprise.

const std = @import("std");
const zui = @import("zui");
const kit = @import("kit.zig");
const look = @import("look.zig");
const App = @import("app.zig").App;
const bus = @import("settings/bus.zig");
const Ui = zui.Ui;
const Rect = zui.draw.Rect;

const style = kit.style;
const put = kit.put;

pub const Energy = struct {
    /// Null: nobody was asked, as in tests without it.
    bus: ?*bus.Bus = null,
    /// The person wants the screen to stay on.
    awake: bool = false,
    track: zui.motion.Track = .{},

    pub fn mode(e: *const Energy) ?bus.Mode {
        return if (e.bus) |b| b.mode else null;
    }
    /// So many modes there are. Not every computer has the fast one.
    fn many(e: *const Energy) usize {
        const b = e.bus orelse return 0;
        return if (b.mode == null) 0 else if (b.fast) 3 else 2;
    }
};

/// The sign on the panel. That the computer stays awake is what one forgets, so it is seen before the mode.
pub fn sign(app: *const App) kit.Sign {
    if (app.energy.awake) return .cup;
    return switch (app.energy.mode() orelse return .cup) {
        .saver => .pace_low,
        .balanced => .pace,
        .performance => .pace_high,
    };
}

const wide = 272;
const in = 14;
const head = look.Head.sound.high;
/// The slider with the words under it.
const modes_high = 58;
const keep_high = 58;

pub fn sizeOf(app: *const App) [2]f32 {
    return .{ wide, head + (if (app.energy.many() > 0) @as(f32, modes_high) else 0) + keep_high };
}

/// The same words as in Settings.
pub const names = [_][]const u8{ "Power saver", "Balanced", "Performance" };

pub fn view(ui: *Ui, app: *App, r: Rect) void {
    const e = &app.energy;
    const p = &app.pal;
    if (kit.headGear(ui, app, r, .sound, "power")) return;
    kit.head(ui, app, r, .sound, "Power");
    var y = r.y + head;

    const many = e.many();
    if (many > 0) {
        const b = e.bus.?;
        const last: f32 = @floatFromInt(many - 1);
        const x = r.x + in;
        const w = r.w - 2 * in;
        // While it is moved it follows the hand; let go, it rests on the nearest mode.
        if (kit.slides(ui, app, "mode", 0, x, y + 16, w, @floatFromInt(@backingInt(b.mode.?)), last, false).to) |to| choose(app, @intFromFloat(@round(to)));
        for (names[0..many], 0..) |name, i| {
            const on = @backingInt(b.mode.?) == i;
            const at = x + w * @as(f32, @floatFromInt(i)) / last;
            const long = kit.wide(ui, style(.text, 12), name);
            const from = std.math.clamp(at - long / 2, x, x + w - long);
            const h = kit.pressN(ui, "to", i, .{ .x = from - 6, .y = y + 30, .w = long + 12, .h = 22 });
            kit.elementN(ui, "to", i);
            _ = put(ui, style(.text, 12), name, from, y + 40, .left, null, if (on or h.over) p.ink else p.sub);
            if (h.hit) choose(app, i);
        }
        y += modes_high;
        kit.element(ui, "line");
        kit.level(ui, r.x, y, r.w, p.hair);
    }

    kit.element(ui, "awake");
    const mid = y + 20;
    kit.sign(ui, app, .cup, r.x + in + 10, mid, p.txt);
    _ = put(ui, style(.text, 13), "Keep awake", r.x + in + 30, mid, .left, null, p.ink);
    _ = put(ui, style(.text, 12), "Screen stays on, no sleep, no lock.", r.x + in + 30, mid + 19, .left, null, p.sub);
    if (kit.toggleOf(ui, app, "keep", r.right() - in - 32, mid, .small, &e.track, e.awake)) {
        e.awake = !e.awake;
        app.stir();
    }
}

fn choose(app: *App, i: usize) void {
    const b = app.energy.bus.?;
    const m: bus.Mode = @fromBackingInt(@intCast(i));
    // A hand that moves says the same many times.
    if (b.mode == m) return;
    b.setMode(m);
    app.stir();
}
