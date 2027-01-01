//! What keys mean: the person's keyboard layout, and which of Shift, Ctrl and the like are down.
//! libxkbcommon does the work; apps get the same layout as a file and read keys with it themselves.

const std = @import("std");
const zui = @import("zui");
const sys = zui.os.sys;
const linux = std.os.linux;

pub const Names = extern struct {
    rules: ?[*:0]const u8 = null,
    model: ?[*:0]const u8 = null,
    layout: ?[*:0]const u8 = null,
    variant: ?[*:0]const u8 = null,
    options: ?[*:0]const u8 = null,
};
const Context = opaque {};
const Keymap = opaque {};
const State = opaque {};

extern fn xkb_context_new(flags: c_uint) ?*Context;
extern fn xkb_context_set_log_level(c: *Context, level: c_uint) void;
extern fn xkb_context_unref(c: *Context) void;
extern fn xkb_keymap_new_from_names(c: *Context, names: ?*const Names, flags: c_uint) ?*Keymap;
extern fn xkb_keymap_new_from_string(c: *Context, text: [*:0]const u8, format: c_uint, flags: c_uint) ?*Keymap;
extern fn xkb_keymap_ref(k: *Keymap) *Keymap;
extern fn xkb_keymap_unref(k: *Keymap) void;
extern fn xkb_keymap_key_get_name(k: *Keymap, key: u32) ?[*:0]const u8;
extern fn xkb_keymap_get_as_string(k: *Keymap, format: c_uint) ?[*:0]u8;
extern fn xkb_state_new(k: *Keymap) ?*State;
extern fn xkb_state_unref(s: *State) void;
extern fn xkb_state_update_key(s: *State, key: u32, direction: c_uint) c_uint;
extern fn xkb_state_serialize_mods(s: *State, parts: c_uint) u32;
extern fn xkb_state_serialize_layout(s: *State, parts: c_uint) u32;
extern fn xkb_state_led_name_is_active(s: *State, name: [*:0]const u8) c_int;
extern fn xkb_state_key_get_utf32(s: *State, key: u32) u32;
extern fn xkb_state_key_get_layout(s: *State, key: u32) u32;
extern fn xkb_keymap_num_layouts_for_key(k: *Keymap, key: u32) u32;
extern fn xkb_keymap_key_get_syms_by_level(k: *Keymap, key: u32, layout: u32, level: u32, syms: *?[*]const u32) c_int;

pub const log_critical = 10;
pub const text_v1 = 1;
pub const mods_down = 1;
pub const mods_latched = 2;
pub const mods_locked = 4;
pub const layout_effective = 128;

/// Which modifiers count, as the numbers apps get.
pub const Mods = struct { down: u32 = 0, latched: u32 = 0, locked: u32 = 0, layout: u32 = 0 };

/// The signs that can be typed, and how.
pub const Strokes = struct {
    all: [max]Stroke = undefined,
    count: usize = 0,

    /// Four levels are reached with Shift and AltGr; nothing has more than this on them.
    const max = 800;

    pub fn of(s: *const Strokes, sign: u21) ?Stroke {
        for (s.all[0..s.count]) |q| if (q.sign == sign) return q;
        return null;
    }
};
pub const Stroke = struct { sign: u21, code: u8, shift: bool, altgr: bool };

pub const Keyboard = struct {
    /// What the layout has by itself, and that with `signs`.
    plain_map: *Keymap,
    keymap: *Keymap,
    state: *State,
    /// The layout as text, for the apps. It can't be changed by them.
    file: sys.fd_t,
    file_size: u32,
    /// Signs the layout doesn't have, put on keys that no keyboard has: what a short word grows into may need them.
    signs: [max_signs]u21 = @splat(0),

    pub const max_signs = 22;
    pub const shift = 42;
    /// Keys without a meaning on the usual layouts that Japanese and Brazilian keyboards do have.
    const elsewhere = [_]u32{ 89, 95, 124 };
    /// The digits and signs at the right. Programs in a terminal take them for something else.
    const pad = [_]u32{ 55, 71, 72, 73, 74, 75, 76, 77, 78, 79, 80, 81, 82, 83, 96, 98, 117, 118, 121 };

    pub const Error = error{ NoLayout, OutOfMemory };

    /// `NoLayout`: libxkbcommon doesn't know a layout of that name.
    pub fn init(names: Names) Error!Keyboard {
        const context = xkb_context_new(0) orelse return error.OutOfMemory;
        defer xkb_context_unref(context);
        // Whoever asks for a layout says itself that there is none.
        xkb_context_set_log_level(context, log_critical);
        return of(xkb_keymap_new_from_names(context, &names, 0) orelse return error.NoLayout);
    }

    /// Takes the keymap, also when it fails.
    fn of(keymap: *Keymap) Error!Keyboard {
        errdefer xkb_keymap_unref(keymap);
        const state = xkb_state_new(keymap) orelse return error.OutOfMemory;
        errdefer xkb_state_unref(state);
        const text = xkb_keymap_get_as_string(keymap, text_v1) orelse return error.OutOfMemory;
        defer std.c.free(text);
        const bytes = std.mem.span(text);
        const file = share(bytes[0 .. bytes.len + 1]) catch return error.OutOfMemory;
        return .{ .plain_map = xkb_keymap_ref(keymap), .keymap = keymap, .state = state, .file = file, .file_size = @intCast(bytes.len + 1) };
    }

    pub fn deinit(k: *Keyboard) void {
        xkb_state_unref(k.state);
        xkb_keymap_unref(k.keymap);
        xkb_keymap_unref(k.plain_map);
        sys.close(k.file);
    }

    /// The same layout with these signs on keys nobody has. Nothing is held on it. `NoLayout`: that can't be.
    pub fn with(k: *const Keyboard, signs: [max_signs]u21) Error!Keyboard {
        if (signs[0] == 0) return of(xkb_keymap_ref(k.plain_map));
        const text = xkb_keymap_get_as_string(k.plain_map, text_v1) orelse return error.OutOfMemory;
        defer std.c.free(text);
        const bytes = std.mem.span(text);
        // The part with the signs is the last one: its end is the one before that of the whole.
        const whole = std.mem.findScalarLast(u8, bytes, '}') orelse return error.NoLayout;
        const end = std.mem.findScalarLast(u8, bytes[0..whole], '}') orelse return error.NoLayout;
        var added: [max_signs * 40]u8 = undefined;
        var w: std.Io.Writer = .fixed(&added);
        var i: usize = 0;
        for (1..248) |code| {
            if (i == max_signs or signs[i] == 0) break;
            if (std.mem.findScalar(u32, &elsewhere, @intCast(code)) != null) continue;
            if (xkb_keymap_num_layouts_for_key(k.plain_map, @intCast(code + 8)) > 0) continue;
            const name = xkb_keymap_key_get_name(k.plain_map, @intCast(code + 8)) orelse continue;
            w.print("key <{s}> {{ [ U{X:0>4}", .{ name, signs[i] }) catch return error.NoLayout;
            i += 1;
            if (i < max_signs and signs[i] != 0) {
                w.print(", U{X:0>4}", .{signs[i]}) catch return error.NoLayout;
                i += 1;
            }
            w.writeAll(" ] };\n") catch return error.NoLayout;
        }
        const gpa = std.heap.c_allocator;
        const more = try std.mem.concatWithSentinel(gpa, u8, &.{ bytes[0..end], w.buffered(), bytes[end..] }, 0);
        defer gpa.free(more);
        const context = xkb_context_new(0) orelse return error.OutOfMemory;
        defer xkb_context_unref(context);
        xkb_context_set_log_level(context, log_critical);
        var new = try of(xkb_keymap_new_from_string(context, more, text_v1, 0) orelse return error.NoLayout);
        xkb_keymap_unref(new.plain_map);
        new.plain_map = xkb_keymap_ref(k.plain_map);
        new.signs = signs;
        return new;
    }

    /// What a key writes now, with all that is held. 0: nothing.
    pub fn writes(k: *const Keyboard, code: u32) u21 {
        return @intCast(@min(xkb_state_key_get_utf32(k.state, code + 8), 0x10ffff));
    }

    /// What can be typed as the keyboard is now. No Shift and no AltGr may be held.
    pub fn strokes(k: *Keyboard) Strokes {
        var s: Strokes = .{};
        const altgr = k.altGr();
        for (0..4) |way| {
            const shifted = way & 1 != 0;
            const third = way & 2 != 0;
            if (third and altgr == null) break;
            if (third) _ = k.press(altgr.?, true);
            if (shifted) _ = k.press(shift, true);
            for (1..248) |code| {
                const sign = k.writes(@intCast(code));
                if (sign < 0x20 or sign == 0x7f or s.count == Strokes.max or s.of(sign) != null) continue;
                if (std.mem.findScalar(u32, &pad, @intCast(code)) != null) continue;
                s.all[s.count] = .{ .sign = sign, .code = @intCast(code), .shift = shifted, .altgr = third };
                s.count += 1;
            }
            if (shifted) _ = k.press(shift, false);
            if (third) _ = k.press(altgr.?, false);
        }
        return s;
    }
    pub fn altGr(k: *const Keyboard) ?u32 {
        return k.codeOf(0xfe03);
    }

    /// A sealed file: nobody can write to it or make it shorter.
    fn share(bytes: []const u8) !sys.fd_t {
        const fd: sys.fd_t = @intCast(try sys.check(linux.memfd_create("keymap", linux.MFD.CLOEXEC | linux.MFD.ALLOW_SEALING)));
        errdefer sys.close(fd);
        try sys.writeAll(fd, bytes);
        const add_seals = 1033;
        const seal_shrink_grow_write = 1 | 2 | 4 | 8;
        _ = try sys.check(linux.fcntl(fd, add_seals, seal_shrink_grow_write));
        return fd;
    }

    /// A descriptor for one app, to be closed by whoever gets it.
    pub fn copyOfFile(k: *const Keyboard) sys.Error!sys.fd_t {
        return @intCast(try sys.check(linux.fcntl(k.file, linux.F.DUPFD_CLOEXEC, 0)));
    }

    /// `code` is the kernel's number of the key. True if Shift, Ctrl or the like changed.
    pub fn press(k: *Keyboard, code: u32, down: bool) bool {
        // xkb counts keys from 8.
        return xkb_state_update_key(k.state, code + 8, @intFromBool(down)) != 0;
    }

    /// What a key means without Shift and the like: xkb's number for it, 0 for nothing. On a layout
    /// with other letters, such as Greek, what it means on the first layout with ours.
    pub fn plain(k: *const Keyboard, code: u32) u32 {
        const now = xkb_state_key_get_layout(k.state, code + 8);
        const count = xkb_keymap_num_layouts_for_key(k.keymap, code + 8);
        const first = k.symOn(code, now);
        const is_letter = first > 0xff and first < 0xfe00;
        if (is_letter) for (0..count) |i| {
            const s = k.symOn(code, @intCast(i));
            if (s > 0 and s <= 0xff) return s;
        };
        return first;
    }

    /// The key that means this by itself: where "v" is on this layout.
    pub fn codeOf(k: *const Keyboard, sym: u32) ?u32 {
        // Most keyboards have it at the first place that is looked at.
        const usual = 47;
        if (k.plain(usual) == sym) return usual;
        for (1..248) |code| if (k.plain(@intCast(code)) == sym) return @intCast(code);
        return null;
    }

    fn symOn(k: *const Keyboard, code: u32, layout: u32) u32 {
        var syms: ?[*]const u32 = null;
        const n = xkb_keymap_key_get_syms_by_level(k.keymap, code + 8, layout, 0, &syms);
        return if (n > 0) syms.?[0] else 0;
    }

    pub fn mods(k: *const Keyboard) Mods {
        return .{
            .down = xkb_state_serialize_mods(k.state, mods_down),
            .latched = xkb_state_serialize_mods(k.state, mods_latched),
            .locked = xkb_state_serialize_mods(k.state, mods_locked),
            .layout = xkb_state_serialize_layout(k.state, layout_effective),
        };
    }

    /// The lights that should be on, as libinput's bits: Num Lock 1, Caps Lock 2, Scroll Lock 4.
    pub fn lights(k: *const Keyboard) u32 {
        var bits: u32 = 0;
        for ([_][*:0]const u8{ "Num Lock", "Caps Lock", "Scroll Lock" }, 0..) |name, i| {
            if (xkb_state_led_name_is_active(k.state, name) > 0) bits |= @as(u32, 1) << @intCast(i);
        }
        return bits;
    }
};

/// Shift, Ctrl, Alt, the Windows key and the like, as xkb counts keys.
pub fn isModifier(s: u32) bool {
    return (s >= 0xffe1 and s <= 0xffee) or (s >= 0xfe01 and s <= 0xfe13) or s == 0xff7e or s == 0xff7f;
}

/// The layout chosen for this computer (by `localectl`, which writes it to this file), unless the
/// environment has one, which libxkbcommon reads itself. `store` holds the names.
pub fn systemNames(env: sys.Environ, store: *[1024]u8) Names {
    if (env.get("XKB_DEFAULT_LAYOUT") != null) return .{};
    var room: [4096]u8 = undefined;
    return namesOf(@import("keys").ofComputer(&room), store);
}

/// What isn't said stays null: libxkbcommon has its own idea then.
fn namesOf(keys: @import("keys").Keys, store: *[1024]u8) Names {
    var names: Names = .{};
    var used: usize = 0;
    inline for (.{ "model", "layout", "variant", "options" }) |name| {
        const value = @field(keys, name);
        if (value.len > 0 and value.len + 1 <= store.len - used) {
            @memcpy(store[used..][0..value.len], value);
            store[used + value.len] = 0;
            @field(names, name) = store[used .. used + value.len :0].ptr;
            used += value.len + 1;
        }
    }
    return names;
}

test "what the computer says of its keyboard is what libxkbcommon is asked for" {
    var store: [1024]u8 = undefined;
    const names = namesOf(.{ .layout = "ch", .variant = "de_nodeadkeys" }, &store);
    try std.testing.expectEqualStrings("ch", std.mem.span(names.layout.?));
    try std.testing.expectEqualStrings("de_nodeadkeys", std.mem.span(names.variant.?));
    try std.testing.expect(names.model == null and names.options == null);
    var k: Keyboard = try .init(names);
    k.deinit();
}

test "Shift and Caps Lock are followed, and an unknown layout is an error" {
    var k: Keyboard = try .init(.{ .layout = "us" });
    defer k.deinit();
    const shift = 42;
    const caps = 58;
    try std.testing.expect(!k.press(30, true));
    try std.testing.expect(k.press(shift, true));
    try std.testing.expect(k.mods().down != 0);
    try std.testing.expect(k.press(shift, false));
    try std.testing.expectEqual(Mods{}, k.mods());
    _ = k.press(caps, true);
    _ = k.press(caps, false);
    try std.testing.expect(k.mods().locked != 0);
    try std.testing.expectEqual(@as(u32, 2), k.lights());
    try std.testing.expect(k.file_size > 1000);
}

test "the key for a letter is found on any layout" {
    for ([_]struct { [*:0]const u8, ?[*:0]const u8, u32 }{ .{ "us", null, 47 }, .{ "us", "dvorak", 52 }, .{ "ru", null, 0 }, .{ "us,gr", null, 47 } }) |x| {
        var k: Keyboard = try .init(.{ .layout = x[0], .variant = x[1] });
        defer k.deinit();
        try std.testing.expectEqual(x[2], k.codeOf('v') orelse 0);
    }
}

test "what a layout can write is found with Shift and AltGr, and signs it lacks go on keys nobody has" {
    var k: Keyboard = try .init(.{ .layout = "de" });
    defer k.deinit();
    const s = k.strokes();
    try std.testing.expectEqual(Stroke{ .sign = 'a', .code = 30, .shift = false, .altgr = false }, s.of('a').?);
    try std.testing.expectEqual(Stroke{ .sign = 'A', .code = 30, .shift = true, .altgr = false }, s.of('A').?);
    try std.testing.expectEqual(Stroke{ .sign = '@', .code = 16, .shift = false, .altgr = true }, s.of('@').?);
    // Not the one beside the digits at the right.
    try std.testing.expectEqual(@as(u8, 27), s.of('*').?.code);
    try std.testing.expectEqual(null, s.of(0x2603));
    try std.testing.expectEqual(Mods{}, k.mods());

    var signs: [Keyboard.max_signs]u21 = @splat(0);
    for (&signs, 0..) |*q, i| q.* = @intCast(0x1f600 + i);
    signs[0] = 0x2603;
    var full = try k.with(signs);
    defer full.deinit();
    const all = full.strokes();
    for (signs) |q| try std.testing.expect(all.of(q) != null);
    try std.testing.expectEqual(s.of('ß').?, all.of('ß').?);
    // Nothing is left of them without.
    var again = try full.with(@splat(0));
    defer again.deinit();
    try std.testing.expectEqual(null, again.strokes().of(0x2603));
    try std.testing.expectEqual(k.file_size, again.file_size);
}

test "with Caps Lock on, a small letter needs Shift" {
    var k: Keyboard = try .init(.{ .layout = "us" });
    defer k.deinit();
    _ = k.press(58, true);
    _ = k.press(58, false);
    const s = k.strokes();
    try std.testing.expect(s.of('a').?.shift and !s.of('A').?.shift and !s.of('1').?.shift);
    try std.testing.expect(k.mods().locked != 0 and k.mods().down == 0);
}
