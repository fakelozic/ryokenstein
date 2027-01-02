//! `zig build -Doptimize=safe` builds ryo-panel, ryo-settings, ryo-lock and ryo-board into zig-out/bin, `zig build test` runs every
//! test (`test-settings`, `test-lock` and `test-board` only those of one), `zig build shots -- DIR`, `settings-shots -- DIR` and
//! `lock-shots -- DIR` draw every scene of theirs into DIR, without a screen. A test that says something looks different:
//! src/looks.zig.

const std = @import("std");
const zui_build = @import("zui");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});
    const release = optimize != .debug;
    const zui = b.dependency("zui", .{ .target = target, .optimize = optimize });
    // The one description of our line, kept by the window program.
    const line = b.path("../../ryo-cage/protocols/ryo-desk-v1.xml");
    // Settings hears every key while a shortcut is chosen, and the window for choosing a file is hung on it; the panel hears
    // of all that is copied.
    const desk = zui_build.protocols(b, zui, &.{ line, b.path("../../ryo-cage/protocols/keyboard-shortcuts-inhibit-unstable-v1.xml"), b.path("../../ryo-cage/protocols/alpha-modifier-v1.xml"), b.path("../../ryo-cage/protocols/xdg-foreign-unstable-v2.xml") });

    const Make = struct {
        fn module(o: *std.Build, root: []const u8, t: std.Build.ResolvedTarget, m: std.lang.Optimize, strip: bool, lib: *std.Build.Module, extra: *std.Build.Module) *std.Build.Module {
            const mod = o.createModule(.{
                .root_source_file = o.path(root),
                .target = t,
                .optimize = m,
                .strip = strip,
                .link_libc = true,
                .stack_protector = if (m != .debug) true else null,
            });
            mod.addImport("zui", lib);
            mod.addImport("desk", extra);
            const parts = o.dependency("parts", .{ .target = t, .optimize = m });
            for ([_][]const u8{ "line", "sound", "chime", "music", "lamp", "tray", "notify", "clipboard", "bus", "apps", "pictures", "turn", "recent", "walls", "accent", "choices", "load", "net", "near", "keys", "markup", "pointer", "site", "cast_words", "uses" }) |name| mod.addImport(name, parts.module(name));
            return mod;
        }
    };
    const strip = b.option(bool, "strip", "Leave out symbols (default: in release builds)") orelse release;
    const module = Make.module(b, "src/main.zig", target, optimize, strip, zui.module("zui"), desk);
    const exe = b.addExecutable(.{ .name = "ryo-panel", .root_module = module });
    exe.pie = true;
    b.installArtifact(exe);

    const shots = b.addExecutable(.{ .name = "shots", .root_module = Make.module(b, "src/scenes.zig", target, optimize, false, zui.module("zui"), desk) });
    const run = b.addRunArtifact(shots);
    run.addPassthruArgs();
    b.step("shots", "Draw every scene into a folder of PNGs").dependOn(&run.step);

    const settings = Make.module(b, "src/settings.zig", target, optimize, strip, zui.module("zui"), desk);
    const settings_exe = b.addExecutable(.{ .name = "ryo-settings", .root_module = settings });
    settings_exe.pie = true;
    b.installArtifact(settings_exe);
    b.step("settings", "Build only ryo-settings").dependOn(&b.addInstallArtifact(settings_exe, .{}).step);
    const settings_shots = b.addExecutable(.{ .name = "settings-shots", .root_module = Make.module(b, "src/settings_shots.zig", target, optimize, false, zui.module("zui"), desk) });
    const settings_run = b.addRunArtifact(settings_shots);
    settings_run.addPassthruArgs();
    b.step("settings-shots", "Draw every page of Settings into a folder of PNGs").dependOn(&settings_run.step);

    const lock = Make.module(b, "src/lock.zig", target, optimize, strip, zui.module("zui"), desk);
    const lock_exe = b.addExecutable(.{ .name = "ryo-lock", .root_module = lock });
    lock_exe.pie = true;
    b.installArtifact(lock_exe);
    b.step("lock", "Build only ryo-lock").dependOn(&b.addInstallArtifact(lock_exe, .{}).step);
    const lock_shots = b.addExecutable(.{ .name = "lock-shots", .root_module = Make.module(b, "src/lock_shots.zig", target, optimize, false, zui.module("zui"), desk) });
    const lock_run = b.addRunArtifact(lock_shots);
    lock_run.addPassthruArgs();
    b.step("lock-shots", "Draw the lock screen into a folder of PNGs").dependOn(&lock_run.step);

    const board = Make.module(b, "src/board.zig", target, optimize, strip, zui.module("zui"), desk);
    const board_exe = b.addExecutable(.{ .name = "ryo-board", .root_module = board });
    board_exe.pie = true;
    b.installArtifact(board_exe);
    b.step("board", "Build only ryo-board").dependOn(&b.addInstallArtifact(board_exe, .{}).step);

    const filters = b.option([]const []const u8, "test-filter", "Run only the tests whose names contain this") orelse &.{};
    // They take the longest: a run of their own, beside the others.
    const skip = b.option(bool, "skip-scenes", "Leave out the tests that play every scene") orelse false;
    // How everything looks (src/looks.zig), and what may be different from now on.
    const meant = b.option([]const u8, "meant", "Parts that were meant to look different: names from the tests' list, @scene, or all") orelse "";
    // The panel's pictures are drawn by the panel's tests. The other three programs are built from the same files, and would
    // each draw all of them again.
    const own, const others = .{ b.addOptions(), b.addOptions() };
    for ([_]*std.Build.Step.Options{ own, others }) |o| {
        o.addOption(bool, "skip_scenes", skip);
        o.addOption(bool, "panel", o == own);
        o.addOption([]const u8, "looks", b.root.joinString(b.allocator, "looks") catch @panic("OOM"));
    }
    module.addOptions("options", own);
    for ([_]*std.Build.Module{ shots.root_module, settings, settings_shots.root_module, lock, board, lock_shots.root_module }) |m| m.addOptions("options", others);
    const step = b.step("test", "Run every test, and build the program");
    step.dependOn(&looked(b, b.addRunArtifact(b.addTest(.{ .root_module = module, .filters = filters })), "looks/panel.txt", meant).step);
    step.dependOn(&exe.step);

    const settings_step = b.step("test-settings", "Run the tests of Settings, and build it");
    settings_step.dependOn(&looked(b, b.addRunArtifact(b.addTest(.{ .name = "settings-test", .root_module = settings, .filters = filters })), "looks/settings.txt", meant).step);
    settings_step.dependOn(&settings_exe.step);
    step.dependOn(settings_step);

    const lock_step = b.step("test-lock", "Run the tests of the lock screen, and build it");
    lock_step.dependOn(&looked(b, b.addRunArtifact(b.addTest(.{ .name = "lock-test", .root_module = lock, .filters = filters })), "looks/lock.txt", meant).step);
    lock_step.dependOn(&lock_exe.step);
    step.dependOn(lock_step);

    const board_step = b.step("test-board", "Run the tests of the desktop's pictures, and build it");
    board_step.dependOn(&b.addRunArtifact(b.addTest(.{ .name = "board-test", .root_module = board, .filters = filters })).step);
    board_step.dependOn(&board_exe.step);
    step.dependOn(board_step);
}

/// A run of tests that compares how things look with what `file` says.
fn looked(b: *std.Build, run: *std.Build.Step.Run, file: []const u8, meant: []const u8) *std.Build.Step.Run {
    run.addFileInput(b.path(file));
    if (meant.len > 0) {
        run.setEnvironmentVariable("RYO_MEANT", meant);
        run.has_side_effects = true;
    }
    return run;
}
