//! The folder that is open in the app menu: it grows out of its small plate, everything else steps back, and its name
//! stands large above it. The name is written where it stands.

const std = @import("std");
const zui = @import("zui");
const kit = @import("kit.zig");
const look = @import("look.zig");
const folders = @import("folders.zig");
const launcher = @import("launcher.zig");
const field = @import("field.zig");
const app_mod = @import("app.zig");
const App = app_mod.App;
const Ui = zui.Ui;
const Rect = zui.draw.Rect;
const Track = zui.motion.Track;
const put = kit.put;

/// Its name, and the air under it.
const head = 34;
const under_head = 16;
const around = 16;
/// Three rows; more of them move.
const highest = 3 * 100 - 10 + 2 * around;
/// How much is still seen of what lies behind: the most of it, and the names there.
const behind = 0.14;
const names_behind = 0.05;

/// The small plate in a grid, and the pictures on it.
pub const plate = 40;
const picture = 12;
const between = 6;

pub const Fold = struct {
    /// Empty: none is open.
    id: app_mod.Name = .{},
    going: bool = false,
    naming: bool = false,
    field: zui.Field = .{},
    /// The one the keys are on.
    pick: ?usize = null,
    grow: Track = .{},
    /// How far it has grown in this picture.
    g: f32 = 0,
    away: Track = .{},
    scroll: kit.Scroll = .{},
    /// Its small plate in the menu, and it itself on the screen.
    from: Rect = .{ .x = 0, .y = 0, .w = 0, .h = 0 },
    area: Rect = .{ .x = 0, .y = 0, .w = 0, .h = 0 },

    pub fn deinit(f: *Fold, gpa: std.mem.Allocator) void {
        f.field.deinit(gpa);
    }
    /// One is open, and stays so.
    pub fn open(f: *const Fold) bool {
        return f.id.len > 0 and !f.going;
    }

    pub fn show(f: *Fold, app: *App, id: []const u8, naming: bool) void {
        const folder = folders.find(app.folderList(), id) orelse return;
        if (f.naming) f.named(app);
        f.id = .of(id);
        f.going = false;
        f.pick = null;
        f.scroll = .{};
        f.grow.jump(0) catch {};
        f.away.jump(0) catch {};
        f.naming = naming;
        if (naming) f.field.set(app.gpa, folder.name, folder.name.len);
        app.stir();
    }
    /// It closes. A name that was being written counts.
    pub fn shut(f: *Fold, app: *App) void {
        if (!f.open()) return;
        f.named(app);
        f.going = true;
        app.stir();
    }
    /// The menu itself is gone, or shows something else.
    pub fn gone(f: *Fold, app: *App) void {
        f.named(app);
        f.id = .{};
        f.going = false;
    }

    /// The name stays as it is written now. Without one it is called what its apps are.
    pub fn named(f: *Fold, app: *App) void {
        if (!f.naming) return;
        f.naming = false;
        app.stir();
        const folder = folders.find(app.folderList(), f.id.slice()) orelse return;
        const words = std.mem.trim(u8, f.field.text(), " \t");
        var kinds: [32]folders.Kind = undefined;
        var n: usize = 0;
        for (folder.apps) |i| if (n < kinds.len) if (app.apps.find(i)) |a| {
            kinds[n] = a.kind;
            n += 1;
        };
        const name = if (words.len > 0) words else folders.nameFor(kinds[0..n]);
        if (std.mem.eql(u8, name, folder.name)) return;
        var arena: std.heap.ArenaAllocator = .init(app.gpa);
        defer arena.deinit();
        var c: folders.Change = .{ .a = arena.allocator(), .favourites = app.favourites(), .folders = app.folderList() };
        c.rename(folder.id, name) catch return;
        app.sorted(&c);
    }
    /// Something was written: no more letters than have room.
    pub fn typed(f: *Fold, app: *App) void {
        const words = f.field.text();
        var it: std.unicode.Utf8Iterator = .{ .bytes = words, .i = 0 };
        var n: usize = 0;
        while (n < folders.longest) : (n += 1) _ = it.nextCodepointSlice() orelse return;
        if (it.i >= words.len) return;
        const caret = @min(f.field.caret, it.i);
        const short: app_mod.Name = .of(words[0..it.i]);
        f.field.set(app.gpa, short.slice(), 0);
        f.field.place(caret, false);
    }

    /// The keys that move. True: it was for the folder.
    pub fn key(f: *Fold, app: *App, k: launcher.Launcher.Key) bool {
        if (f.naming) {
            if (k != .enter) return false;
            f.named(app);
            return true;
        }
        var ids: [most][]const u8 = undefined;
        const n = inside(app, f.id.slice(), &ids).len;
        if (n == 0) return true;
        const cols = colsOf(app, n);
        const at = f.pick orelse {
            if (k != .enter) f.pick = 0;
            return true;
        };
        if (k == .enter) {
            const id: app_mod.Name = .of(ids[@min(at, n - 1)]);
            app.goTo(id.slice());
            return true;
        }
        f.pick = switch (k) {
            .left => at -| 1,
            .right => @min(n - 1, at + 1),
            .up => if (at >= cols) at - cols else at,
            .down => if (at + cols < n) at + cols else if (at / cols < (n - 1) / cols) n - 1 else at,
            .page_up => 0,
            .page_down => n - 1,
            .enter => unreachable,
        };
        const step = launcher.stepOf(app);
        const y = around + @as(f32, @floatFromInt(f.pick.? / cols)) * step;
        const s = &f.scroll;
        s.to = std.math.clamp(if (y < s.to + around) y - around else if (y + step > s.to + s.area.h) y + step - s.area.h else s.to, 0, s.most);
        app.stir();
        return true;
    }

    /// Where the picture of its app `k` is on the way from the small plate to `x`, `y`, and how large.
    pub fn onWay(f: *const Fold, app: *const App, k: usize, x: f32, y: f32, size: f32) struct { x: f32, y: f32, size: f32, words: f32 } {
        const g = f.g;
        if (g >= 1) return .{ .x = x, .y = y, .size = size, .words = 1 };
        var ids: [3][]const u8 = undefined;
        const s = spotOn(f.from, k, inside(app, f.id.slice(), &ids).len, app.choices().launcher == .grid);
        return .{
            .x = std.math.lerp(s.x, x, g),
            .y = std.math.lerp(s.y, y, g),
            .size = std.math.lerp(if (k < 4) s.size else 0, size, g),
            .words = std.math.clamp((g - 0.4) / 0.6, 0, 1),
        };
    }
};

/// More apps than this in one folder aren't shown.
pub const most = 64;

/// The apps of a folder that are installed.
pub fn inside(app: *const App, id: []const u8, out: [][]const u8) [][]const u8 {
    const folder = folders.find(app.folderList(), id) orelse return out[0..0];
    var n: usize = 0;
    for (folder.apps) |i| if (n < out.len and app.apps.find(i) != null) {
        out[n] = i;
        n += 1;
    };
    return out[0..n];
}
fn colsOf(app: *const App, n: usize) usize {
    if (app.choices().launcher == .list) return 1;
    return if (n <= 2) 2 else if (n > 9) 4 else 3;
}

/// Where the picture `k` of `n` lies on a small plate: two beside each other, in its middle, and more in two rows.
fn spotOn(r: Rect, k: usize, n: usize, grid: bool) struct { x: f32, y: f32, size: f32 } {
    const size: f32 = if (grid) picture else 8;
    const step: f32 = size + if (grid) @as(f32, between) else 3;
    const c: f32 = if (k >= 4) 0 else 1;
    const f = r.w / @as(f32, if (grid) plate else 24);
    return .{
        .x = r.x + r.w / 2 + c * f * (if (k % 2 == 0) -step / 2 else step / 2),
        .y = r.y + r.h / 2 + c * f * (if (n < 3) 0 else if (k % 4 < 2) -step / 2 else step / 2),
        .size = size * f,
    };
}

/// A closed folder: the first four of its apps on a plate in `r`.
pub fn small(ui: *Ui, app: *App, id: []const u8, r: Rect, ring: f32, fade: f32) void {
    const p = &app.pal;
    const grid = app.choices().launcher == .grid;
    const radius = r.w * 9 / plate;
    kit.box(ui, r, .{ .radius = radius, .exponent = look.exponent, .fill = p.on.fade(fade), .border = if (p.light) .{ .width = 1, .color = p.hair.fade(fade) } else .{} });
    if (ring > 0) kit.box(ui, r, .{ .radius = radius, .exponent = look.exponent, .border = .{ .width = 1.5, .color = p.cool.fade(ring * fade) } });
    var ids: [4][]const u8 = undefined;
    const has = inside(app, id, &ids);
    for (has, 0..) |i, k| {
        const a = app.apps.find(i) orelse continue;
        const s = spotOn(r, k, has.len, grid);
        kit.iconAs(ui, app, a.icon, a.name, s.x, s.y, if (grid) picture else 8, s.size, fade);
    }
}

/// Over the menu in `card`. What was drawn there since `from` steps back; between `names` it is hardly seen.
pub fn view(ui: *Ui, app: *App, card: Rect, from: usize, names: [2]usize) void {
    const l = &app.launcher;
    const f = &l.fold;
    f.area = .{ .x = 0, .y = 0, .w = 0, .h = 0 };
    if (f.id.len == 0) return;
    const away = app.slideIn(ui, &f.away, if (f.going) 1 else 0, 1);
    var ids: [most][]const u8 = undefined;
    const has = inside(app, f.id.slice(), &ids);
    const folder = folders.find(app.folderList(), f.id.slice());
    // Taken apart meanwhile, or closed.
    if (folder == null or has.len == 0 or f.going and away >= 1) {
        f.naming = false;
        f.id = .{};
        f.going = false;
        return ui.refresh();
    }
    const g = app.slideIn(ui, &f.grow, 1, 2.1);
    f.g = g;
    const p = &app.pal;
    const here = @min(1, g * 1.6) * (1 - away);
    kit.dim(ui, from, names[0], std.math.lerp(1, behind, here));
    kit.dim(ui, names[0], names[1], std.math.lerp(1, names_behind, here));
    kit.dim(ui, names[1], ui.list.commands.items.len, std.math.lerp(1, behind, here));
    const start = ui.list.commands.items.len;
    defer kit.dim(ui, start, ui.list.commands.items.len, 1 - away);
    // Nothing behind it can be reached.
    l.shown.clearRetainingCapacity();
    if (kit.press(ui, "beside folder", card).hit) {
        // With a new name the lists are new too, and what was read above is gone.
        f.shut(app);
        return ui.refresh();
    }

    const cols = colsOf(app, has.len);
    const how = launcher.layOf(app, cols);
    const w: f32 = if (cols == 1) 324 else @as(f32, @floatFromInt(cols)) * 116 + 24;
    const pad: f32 = if (cols == 1) 8 else around;
    const whole = how.rows(has.len) - how.gap + 2 * pad;
    const h = @min(highest, whole);
    const all = head + under_head + h;
    const box: Rect = .{
        .x = kit.onPixel(ui, card.x + (card.w - w) / 2),
        .y = kit.onPixel(ui, card.y + @max(40, (card.h - 44 - all) / 2 - 6) + head + under_head),
        .w = w,
        .h = h,
    };
    // With its name: beside both is outside.
    f.area = (Rect{ .x = box.x, .y = box.y - under_head - head, .w = box.w, .h = all }).offset(app.pop[0], app.pop[1]);
    const now: Rect = .{
        .x = std.math.lerp(f.from.x, box.x, g),
        .y = std.math.lerp(f.from.y, box.y, g),
        .w = std.math.lerp(f.from.w, box.w, g),
        .h = std.math.lerp(f.from.h, box.h, g),
    };
    kit.element(ui, "folder");
    const round = std.math.lerp(f.from.w * 9 / plate, look.window, g);
    ui.list.box(now, .{ .radius = round, .exponent = look.exponent, .fill = p.pop, .border = .{ .width = 1, .color = p.edge } }, .{ .dy = look.near.down, .blur = look.near.blur, .color = p.shade.fade(g) }) catch |e| ui.fail(e);
    title(ui, app, folder.?.name, now, g);
    // A press on its ground isn't one beside it.
    _ = kit.press(ui, "folder ground", box);
    kit.clip(ui, now);
    defer kit.unclip(ui);
    const moved = f.scroll.begin(ui, app, box, whole);
    for (has, 0..) |id, k| if (launcher.one(ui, app, .folder, id, k, how, .{ .x = box.x + pad, .y = box.y + pad - moved, .w = box.w - 2 * pad, .h = 0 }, box, 1)) {
        f.scroll.end(ui, app);
        return ui.refresh();
    };
    f.scroll.end(ui, app);
}

/// The name, large, in the middle above the folder.
fn title(ui: *Ui, app: *App, name: []const u8, box: Rect, g: f32) void {
    const f = &app.launcher.fold;
    const p = &app.pal;
    const soft = std.math.clamp((g - 0.3) / 0.7, 0, 1);
    const face: zui.text.Style = .{ .face = kit.Face.bold.id(), .size = 24, .spacing = -0.018 * 24.0 };
    const text = if (f.naming) f.field.text() else name;
    const shown = if (text.len == 0) "Folder" else text;
    const w = kit.wide(ui, face, shown);
    const mid = box.y - under_head - head / 2;
    const middle = box.x + box.w / 2;
    const x = kit.onPixel(ui, middle - w / 2);
    const r: Rect = .{ .x = x - 8, .y = mid - head / 2, .w = w + 16, .h = head };
    kit.element(ui, "folder name");
    const h = ui.handle("folder name", r);
    while (ui.dragged(h)) |d| if (d.phase == .grab or d.phase == .move) {
        if (!f.naming) {
            f.naming = true;
            f.field.set(app.gpa, name, name.len);
            app.stir();
        } else field.place(ui, face, &f.field, d.x - x, d.phase == .move);
        ui.refresh();
    };
    if (!f.naming) {
        _ = put(ui, face, shown, x, mid, .left, null, p.ink.withAlpha(soft));
        return;
    }
    const s = f.field.range();
    if (s[0] != s[1]) {
        const a = kit.wide(ui, face, text[0..s[0]]);
        kit.box(ui, .{ .x = x + a, .y = mid - 16, .w = kit.wide(ui, face, text[0..s[1]]) - a, .h = 32 }, .{ .radius = 3, .fill = p.cool.withAlpha(0.42 * soft) });
    }
    _ = put(ui, face, shown, x, mid, .left, null, if (text.len == 0) p.sub.withAlpha(soft) else p.ink.withAlpha(soft));
    if (s[0] == s[1]) kit.box(ui, .{ .x = kit.onPixel(ui, x + kit.wide(ui, face, text[0..f.field.caret])), .y = mid - 14, .w = 2 * kit.thin(ui), .h = 28 }, .{ .fill = p.hot.withAlpha(soft) });
    // While it is written: a line under it, and the way to empty it.
    kit.box(ui, .{ .x = r.x, .y = kit.onPixel(ui, mid + head / 2 + 3), .w = r.w, .h = 1.5 }, .{ .fill = p.hot.withAlpha(soft) });
    if (text.len > 0) {
        const c: f32 = r.right() + 14 + 4;
        const q: Rect = .{ .x = c - 12, .y = mid - 12, .w = 24, .h = 24 };
        const b = kit.press(ui, "empty name", q);
        kit.circle(ui, c, mid, 12, p.on);
        if (b.over) kit.circle(ui, c, mid, 12, p.over);
        kit.sign(ui, app, .close, c, mid, p.ink.withAlpha(soft));
        if (b.hit) {
            f.field.set(app.gpa, "", 0);
            ui.refresh();
        }
    }
}

test "two apps lie in the middle of the small plate, and more in two rows" {
    const t = std.testing;
    const r: Rect = .{ .x = 100, .y = 50, .w = plate, .h = plate };
    const mid = r.y + r.h / 2;
    for (0..2) |k| try t.expectEqual(mid, spotOn(r, k, 2, true).y);
    try t.expectEqual(r.x + r.w / 2, (spotOn(r, 0, 2, true).x + spotOn(r, 1, 2, true).x) / 2);
    try t.expect(spotOn(r, 1, 3, true).y < mid and spotOn(r, 2, 3, true).y > mid);
}
