//! The line to `ryo-notify`, the part that keeps the messages of apps. It says which there are, and what became of them
//! in the panel (notify.zig) goes back to it: seen, pressed, answered, closed. The panel knows no bus for that.

const std = @import("std");
const zui = @import("zui");
const part = @import("notify");
const markup = @import("markup");
const notify = @import("notify.zig");
const app_mod = @import("app.zig");
const Tickets = @import("notify_ticket.zig").Tickets;
const named = @import("pictures").named;
const App = app_mod.App;
const Name = app_mod.Name;
const Note = notify.Note;
const Image = zui.draw.canvas.Image;
const Allocator = std.mem.Allocator;
const ms = std.time.ns_per_ms;

pub const Client = part.Client;

const most_presses = 8;
/// So long a ticket may take. Then the app is told without one.
const patience = 300 * ms;
/// An app that was told of a click brings its window itself. If it hasn't by then, we do.
const its_turn = 600 * ms;

/// Something that was pressed, until there is a ticket for it: with that the app may bring its window to the front.
const Press = struct {
    id: u32,
    button: ?u8,
    go: bool,
    app: Name,
    ticket: u32,
    until: u64,
    /// It was closed since. Its app hears that after what was pressed.
    closing: ?part.Why = null,
};

pub const Mail = struct {
    gpa: Allocator,
    /// Null in scenes: what is said goes nowhere.
    line: ?*Client = null,
    tickets: ?*Tickets = null,
    /// What the part is just telling, until it is done: a picture for the next message, and the numbers of all there are.
    picture: ?Image = null,
    there: std.ArrayList(u32) = .empty,
    /// Closed here while nobody heard it.
    closed: std.ArrayList(@FieldType(part.Asked, "close")) = .empty,
    presses: [most_presses]?Press = @splat(null),
    raise: ?struct { app: Name, at: u64, was: u32 } = null,
    /// What the part knows of us. Null: nothing yet.
    px: ?u16 = null,
    quiet: ?bool = null,

    pub fn deinit(s: *Mail) void {
        s.letPicture();
        s.there.deinit(s.gpa);
        s.closed.deinit(s.gpa);
    }
    fn letPicture(s: *Mail) void {
        if (s.picture) |q| s.gpa.free(q.pixels);
        s.picture = null;
    }
    fn works(s: *const Mail) bool {
        return if (s.line) |l| l.wire != null else false;
    }
    fn ask(s: *Mail, asked: part.Asked) void {
        if (s.line) |l| _ = l.ask(asked);
    }

    // ── what the part says ───────────────────────────────────────────────────────────────────

    pub fn take(s: *Mail, app: *App) void {
        const l = s.line orelse return;
        while (l.next(app.time)) |event| switch (event) {
            .began => s.began(app),
            .ended => {
                s.letPicture();
                s.there.clearRetainingCapacity();
                app.notes.hushes = 0;
                app.stir();
            },
            .said => |said| s.hear(app, &said) catch {},
        };
    }
    /// When `take` has something to do though nothing was said.
    pub fn deadline(s: *const Mail) ?u64 {
        return (s.line orelse return null).deadline();
    }

    /// It is another part, or the same one that has forgotten us: it hears all we know. First what is gone, so that it
    /// doesn't tell us of that again.
    fn began(s: *Mail, app: *App) void {
        for (s.closed.items) |c| s.ask(.{ .close = c });
        s.closed.clearRetainingCapacity();
        s.px = null;
        s.quiet = null;
        for (app.notes.all.items) |n| if (n.ours()) {
            n.told = .{};
        };
    }

    fn hear(s: *Mail, app: *App, said: *const part.Said) !void {
        const notes = &app.notes;
        switch (said.*) {
            .picture => |q| {
                s.letPicture();
                const pixels = named.pointsOf(s.gpa, q.px, q.points) orelse return;
                s.picture = .{ .pixels = pixels, .width = q.px, .height = q.px, .id = named.newId() };
            },
            .note => |*q| try s.came(app, q),
            .there => |q| try s.there.append(s.gpa, q.id),
            .hush => |q| if (notes.hushes != q.apps) {
                notes.hushes = q.apps;
                app.stir();
            },
            .done => {
                notes.keep(app, s.there.items);
                s.there.clearRetainingCapacity();
                notes.comeBack(app);
            },
            .nobody => |q| {
                s.raise = null;
                app.goTo(q.app);
            },
        }
    }

    fn came(s: *Mail, app: *App, q: *const part.Note) !void {
        const notes = &app.notes;
        defer s.letPicture();
        if (q.mine != 0) {
            // One of ours has its place among the others. It may be gone here by now.
            const n = notes.find(q.mine) orelse return s.close(q.id, .dismissed);
            n.part = q.id;
            return;
        }
        const known = for (notes.all.items) |n| {
            if (n.part == q.id) break true;
        } else false;
        const n = try Note.make(s.gpa);
        errdefer n.destroy(s.gpa);
        try s.read(n, q);
        app.pictures.renew(n.picture_file);
        if (known or q.fresh) notes.take(app, n) else try notes.found(n);
        app.stir();
    }
    /// What was said is only there until the next thing is.
    fn read(s: *Mail, n: *Note, q: *const part.Note) !void {
        const a = n.arena.allocator();
        n.id = q.id;
        n.part = q.id;
        n.told = .{ .up = if (q.fresh) null else q.up, .unread = q.unread };
        n.back = !q.fresh and q.up and (q.urgency == .critical or q.expire == 0);
        n.app = try a.dupe(u8, q.app);
        n.name = try a.dupe(u8, q.name);
        n.icon = try a.dupe(u8, q.icon);
        n.foreign = q.foreign;
        n.title = try markup.bold(a, try a.dupe(u8, q.title));
        n.body = try part.wordsOf(a, try a.dupe(u8, q.body), q.marks, try a.dupe(u8, q.links));
        n.picture_file = try a.dupe(u8, q.picture_file);
        if (q.picture) if (s.picture) |p| {
            n.picture = p;
            n.picture.?.pixels = try a.dupe(u32, p.pixels);
        };
        n.tells = q.click;
        var actions: std.ArrayList(notify.Action) = .empty;
        var each = std.mem.splitScalar(u8, q.buttons, '\n');
        if (q.buttons.len > 0) while (each.next()) |label| {
            if (actions.items.len == part.most_actions) break;
            try actions.append(a, .{ .label = try a.dupe(u8, label) });
        };
        n.actions = actions.items;
        if (q.reply) |hint| n.reply = .{ .hint = try a.dupe(u8, hint), .send = try a.dupe(u8, q.send) };
        n.urgency = q.urgency;
        n.transient = q.transient;
        n.resident = q.resident;
        n.progress = q.progress;
        n.silent = q.silent;
        n.sound = try a.dupe(u8, q.sound);
        n.sound_file = try a.dupe(u8, q.sound_file);
        n.expire = q.expire;
        n.at = q.at;
        n.on_lock = q.on_lock;
        n.listed = q.listed;
        n.unread = q.unread;
        // Said by a newer shell, or an older one: a sign we don't know is still a word of the system's.
        if (q.sign.len > 0) n.sign = std.meta.stringToEnum(@import("signs.zig").Name, q.sign) orelse .info;
        n.answers = q.answers;
    }

    // ── what it is told ──────────────────────────────────────────────────────────────────────

    fn close(s: *Mail, id: u32, why: part.Why) void {
        if (s.works()) return s.ask(.{ .close = .{ .id = id, .why = why } });
        if (s.line != null) s.closed.append(s.gpa, .{ .id = id, .why = why }) catch {};
    }

    /// Says what happened since the last time, and does what is due. When to come again.
    pub fn due(s: *Mail, app: *App) ?u64 {
        const notes = &app.notes;
        for (notes.out.items) |*o| s.tell(app, o);
        notes.out.clearRetainingCapacity();
        if (s.works()) s.agree(app);
        var next: ?u64 = null;
        for (&s.presses) |*q| if (q.*) |*p| {
            const token: ?[]const u8 = if (s.tickets) |t| t.get(p.ticket) else null;
            if (token == null and p.ticket != 0 and app.time < p.until) {
                next = @min(next orelse p.until, p.until);
                continue;
            }
            if (s.works()) {
                s.ask(.{ .press = .{ .id = p.id, .button = p.button, .go = p.go, .token = token } });
                if (p.go) s.raise = .{ .app = p.app, .at = app.time + its_turn, .was = front(app) };
            } else if (p.go) app.goTo(p.app.slice());
            if (p.closing) |why| s.close(p.id, why);
            if (s.tickets) |t| t.drop(p.ticket);
            q.* = null;
        };
        if (s.raise) |*r| if (app.time >= r.at) {
            // Only if nothing else came to the front since.
            const there = if (app.desk.active()) |w| std.mem.eql(u8, app.ownerOf(w), r.app.slice()) else false;
            if (!there and front(app) == r.was) if (app.windowOf(r.app.slice())) |w| app.desk.raise(w.number);
            s.raise = null;
        } else {
            next = @min(next orelse r.at, r.at);
        };
        return next;
    }
    fn front(app: *const App) u32 {
        return if (app.desk.active()) |w| w.number else 0;
    }

    fn tell(s: *Mail, app: *App, o: *const notify.Out) void {
        switch (o.what) {
            .closed => |why| {
                for (&s.presses) |*q| if (q.*) |*p| if (p.id == o.id) {
                    p.closing = why;
                    return;
                };
                s.close(o.id, why);
            },
            .reply => |words| s.ask(.{ .reply = .{ .id = o.id, .words = words } }),
            .pressed => |p| for (&s.presses) |*q| {
                // Nobody can press faster than that.
                if (q.* != null) continue;
                q.* = .{ .id = o.id, .button = p.button, .go = p.go, .app = p.app, .ticket = if (s.tickets) |t| t.ask(p.app.slice()) else 0, .until = app.time + patience };
                break;
            },
        }
    }

    /// Whatever the part knows otherwise, it is told.
    fn agree(s: *Mail, app: *App) void {
        const notes = &app.notes;
        const px: u16 = @intCast(@min(part.most_px, app.pixels(notify.picture_size)));
        if (s.px != px) {
            s.px = px;
            s.ask(.{ .hear = .{ .px = px } });
        }
        const quiet = notes.quietHere(app);
        if (s.quiet != quiet) {
            s.quiet = quiet;
            s.ask(.{ .quiet = .{ .on = quiet } });
        }
        if (notes.loud) s.ask(.loud);
        notes.loud = false;
        for (notes.all.items) |n| {
            if (n.part == 0) {
                if (n.told.up != null) continue;
                n.told.up = false;
                if (n.transient) {
                    // Only for the moment: it needs no place among the others, but can be muted like any app.
                    s.ask(.{ .sent = .{ .app = n.app } });
                } else s.ask(.{ .post = .{ .mine = n.id, .app = n.app, .sign = if (n.sign) |g| @tagName(g) else "", .title = n.title.text, .body = n.body.text, .urgency = n.urgency, .answers = n.answers } });
                continue;
            }
            const up = notes.deckOf(n.id) != null;
            if (n.told.up != up) {
                n.told.up = up;
                s.ask(.{ .shown = .{ .id = n.part, .up = up } });
            }
            if (n.told.unread and !n.unread) {
                n.told.unread = false;
                s.ask(.{ .seen = .{ .id = n.part } });
            }
        }
    }
};
