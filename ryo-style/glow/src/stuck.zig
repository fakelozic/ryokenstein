//! An app that doesn't answer when its window should close. The window program finds out and says so (`State.stuck`);
//! here the person is asked. Nothing is ever ended by itself, and when the app wakes up, the question goes.

const std = @import("std");
const zui = @import("zui");
const app_mod = @import("app.zig");
const q_ = @import("question.zig");
const App = app_mod.App;

/// Called whenever something may have changed.
pub fn step(app: *App) void {
    if (app.ask) |a| {
        if (a.what != .stuck) return;
        if (app.desk.find(a.number)) |w| if (w.state.stuck) return;
        app.answer(false);
    }
    // At the end of the session a card names what is still open, and offers to go on anyway (end.zig).
    if (app.end.way != null or !app.waits() or app.held != null or app.away) return;
    const w = for (app.desk.windows.items) |*w| {
        if (w.state.stuck and !w.asked) break w;
    } else return;
    const a = app.gpa.create(app_mod.Ask) catch return;
    // It comes by itself, maybe while somebody types elsewhere: Enter must not end anything then.
    a.* = .{ .what = .stuck, .app = .of(app.ownerOf(w)), .number = w.number, .on = .no };
    w.asked = true;
    app.close();
    app.ask = a;
    app.stir();
}

pub fn question(app: *App, a: *const app_mod.Ask, b: *[600]u8) q_.Question {
    const known = app.apps.find(a.app.slice());
    const name = q_.short(if (known) |k| k.name else a.app.slice());
    return .{
        .art = .{ .app = .{ .icon = if (known) |k| k.icon else "", .name = name } },
        .title = if (name.len > 0) std.fmt.bufPrint(b, "{s} isn’t answering", .{name}) catch "The app isn’t answering" else "The app isn’t answering",
        .words = "It may come back by itself. If you close it now, unsaved work in it is lost.",
        .yes = "Close anyway",
        .no = "Wait",
        .even = true,
        .on = a.on,
    };
}
