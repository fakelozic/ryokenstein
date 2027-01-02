//! The parts of the desktop that nobody sees: one folder and one small program for each job. See README.md.
//!
//! `zig build -Doptimize=safe` builds all programs into zig-out/bin. For each part there is `zig build NAME`,
//! `zig build test-NAME` and `zig build bench-NAME`; `zig build test` runs every test.

const std = @import("std");
const zui_build = @import("zui");

const Part = struct {
    /// Its folder, its main file, and the module others import. The program is ryo-NAME.
    name: []const u8,
    program: bool = true,
    /// One that runs for a moment, for people, has nothing to measure.
    bench: bool = true,
    /// Other programs for the same job: WORD is main_WORD.zig, and becomes ryo-NAME.WORD.
    others: []const []const u8 = &.{},
    /// Libraries of the system it needs.
    needs: []const []const u8 = &.{},
    /// Other parts' modules it uses.
    uses: []const []const u8 = &.{},
    /// Files in C of its own.
    c: []const []const u8 = &.{},
    /// What it speaks with the window program beside zui's own set, from ../protocols. It is called `spoken`.
    protocols: []const []const u8 = &.{},
    /// Others only read what it says: they get its words.zig as NAME_words, and none of what it needs.
    apart: bool = false,
};

/// Whoever is used comes before.
const parts = [_]Part{
    .{ .name = "line", .program = false },
    .{ .name = "apps", .program = false },
    .{ .name = "accent", .program = false, .bench = false },
    .{ .name = "pictures", .program = false, .uses = &.{"accent"} },
    .{ .name = "choices", .program = false, .uses = &.{"accent"} },
    .{ .name = "recent", .program = false },
    .{ .name = "turn", .uses = &.{"pictures"}, .bench = false },
    .{ .name = "keys", .program = false, .bench = false },
    .{ .name = "pointer", .program = false, .bench = false },
    .{ .name = "walls", .program = false, .uses = &.{"accent"} },
    .{ .name = "markup", .program = false },
    .{ .name = "bus", .program = false },
    .{ .name = "sound", .uses = &.{"line"}, .others = &.{"alsa"} },
    .{ .name = "card", .uses = &.{"sound"}, .bench = false },
    .{ .name = "chime", .uses = &.{"line"} },
    .{ .name = "music", .uses = &.{ "line", "bus" } },
    .{ .name = "lamp", .uses = &.{ "line", "bus" } },
    .{ .name = "tray", .uses = &.{ "line", "bus", "apps", "pictures", "markup" } },
    .{ .name = "notify", .uses = &.{ "line", "bus", "apps", "pictures", "markup" } },
    .{ .name = "clipboard", .uses = &.{ "line", "bus", "pictures" }, .protocols = &.{ "ext-data-control-v1", "ryo-clipboard-v1" } },
    .{ .name = "uses", .uses = &.{ "line", "apps" } },
    .{ .name = "faults", .uses = &.{"line"}, .apart = true },
    .{ .name = "load", .program = false, .bench = false, .uses = &.{"line"} },
    .{ .name = "net", .program = false, .bench = false, .uses = &.{ "line", "load" } },
    .{ .name = "near", .program = false, .bench = false, .uses = &.{"line"} },
    .{ .name = "start", .uses = &.{"line"} },
    .{ .name = "ask", .uses = &.{ "line", "start" } },
    .{ .name = "part", .uses = &.{ "line", "start" }, .bench = false },
    .{ .name = "password", .needs = &.{"pam"}, .bench = false },
    .{ .name = "greet", .uses = &.{"password"}, .bench = false },
    .{ .name = "passwd", .uses = &.{"password"}, .bench = false },
    .{ .name = "site", .uses = &.{ "apps", "pictures" }, .bench = false },
    .{ .name = "cast", .uses = &.{"line"}, .needs = &.{ "libpipewire-0.3", "gbm" }, .bench = false, .c = &.{"pipe.c"}, .protocols = &.{ "linux-dmabuf-v1", "ext-foreign-toplevel-list-v1", "ext-image-capture-source-v1", "ext-image-copy-capture-v1" }, .apart = true },
};

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});
    const release = optimize != .debug;
    const strip = b.option(bool, "strip", "Leave out symbols (default: in release builds)") orelse release;
    const filters = b.option([]const []const u8, "test-filter", "Run only the tests whose names contain this") orelse &.{};
    const zui_dep = b.dependency("zui", .{ .target = target, .optimize = optimize });
    const zui = zui_dep.module("zui");
    const all = b.step("test", "Run every test");

    var modules: [parts.len]*std.Build.Module = undefined;
    for (parts, &modules) |part, *module| {
        const Make = struct {
            fn from(o: *std.Build, file: []const u8, with_c: bool, options: std.Build.Module.CreateOptions, z: *std.Build.Module, p: Part, spoken: ?*std.Build.Module, made: []const *std.Build.Module) *std.Build.Module {
                var with = options;
                with.root_source_file = o.path(o.fmt("{s}/{s}", .{ p.name, file }));
                const m = o.createModule(with);
                m.addImport("zui", z);
                if (spoken) |x| m.addImport("spoken", x);
                // Only what is the part itself has it: a program gets it with that.
                if (with_c) for (p.c) |name| m.addCSourceFile(.{ .file = o.path(o.fmt("{s}/{s}", .{ p.name, name })), .flags = &.{ "-std=c11", "-D_GNU_SOURCE", "-Wall" } });
                for (p.needs) |name| m.linkSystemLibrary(name, .{});
                for (p.uses) |name| for (parts[0..made.len], made) |other, its| if (std.mem.eql(u8, other.name, name)) m.addImport(name, its);
                return m;
            }
        };
        const made = modules[0 .. module - &modules[0]];
        const options: std.Build.Module.CreateOptions = .{ .target = target, .optimize = optimize, .strip = strip, .error_tracing = !release, .link_libc = true, .stack_protector = if (release) true else null };
        const main = b.fmt("{s}.zig", .{part.name});
        const spoken = if (part.protocols.len == 0) null else made: {
            const files = b.allocator.alloc(std.Build.LazyPath, part.protocols.len) catch @panic("OOM");
            for (part.protocols, files) |name, *file| file.* = b.path(b.fmt("../protocols/{s}.xml", .{name}));
            break :made zui_build.protocols(b, zui_dep, files);
        };
        // What others build in keeps its symbols if they keep theirs: Zig 0.17.1 crashes on a program with only some of them.
        var others = options;
        others.strip = null;
        module.* = Make.from(b, main, true, others, zui, part, spoken, made);
        b.modules.put(b.allocator, part.name, module.*) catch @panic("OOM");
        if (part.apart) _ = b.addModule(b.fmt("{s}_words", .{part.name}), .{ .root_source_file = b.path(b.fmt("{s}/words.zig", .{part.name})), .target = target, .optimize = optimize });

        const tests = b.addTest(.{ .name = b.fmt("test-{s}", .{part.name}), .root_module = Make.from(b, main, true, .{ .target = target, .optimize = optimize, .link_libc = true }, zui, part, spoken, made), .filters = filters });
        const run = b.addRunArtifact(tests);
        b.step(b.fmt("test-{s}", .{part.name}), b.fmt("Run the tests of {s}", .{part.name})).dependOn(&run.step);
        all.dependOn(&run.step);

        if (part.bench) {
            const bench = b.addExecutable(.{ .name = b.fmt("bench-{s}", .{part.name}), .root_module = Make.from(b, "bench.zig", false, options, zui, part, spoken, made) });
            bench.root_module.addImport(part.name, module.*);
            const measure = b.addRunArtifact(bench);
            measure.addPassthruArgs();
            b.step(b.fmt("bench-{s}", .{part.name}), b.fmt("Measure {s}", .{part.name})).dependOn(&measure.step);
        }

        if (!part.program) continue;
        const exe = b.addExecutable(.{ .name = b.fmt("ryo-{s}", .{part.name}), .root_module = Make.from(b, "main.zig", false, options, zui, part, spoken, made) });
        exe.root_module.addImport(part.name, module.*);
        exe.pie = true;
        b.installArtifact(exe);
        b.step(part.name, b.fmt("Build ryo-{s}", .{part.name})).dependOn(&b.addInstallArtifact(exe, .{}).step);
        // It compiles, too.
        run.step.dependOn(&exe.step);
        for (part.others) |word| {
            const other = b.addExecutable(.{ .name = b.fmt("ryo-{s}.{s}", .{ part.name, word }), .root_module = Make.from(b, b.fmt("main_{s}.zig", .{word}), false, options, zui, part, spoken, made) });
            other.root_module.addImport(part.name, module.*);
            other.pie = true;
            b.installArtifact(other);
            run.step.dependOn(&other.step);
        }
    }
}
