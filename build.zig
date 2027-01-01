//! What other repos take from here: the Glow look (ryo-style/look). The desktop itself is built in ryo-cage and ryo-style/glow.
//! `zig build test` runs its tests.

const std = @import("std");

/// The Glow look for an app, on the app's own zui: `exe.root_module.addImport("look", @import("ryokenstein").look(ryo, zui))`.
pub fn look(ryo: *std.Build.Dependency, zui: *std.Build.Dependency) *std.Build.Module {
    return module(ryo.builder, zui, null);
}

fn module(b: *std.Build, zui: *std.Build.Dependency, target: ?std.Build.ResolvedTarget) *std.Build.Module {
    return b.createModule(.{
        .root_source_file = b.path("ryo-style/look/src/look.zig"),
        .target = target,
        .imports = &.{.{ .name = "zui", .module = zui.module("zui") }},
    });
}

pub fn build(b: *std.Build) void {
    // An app that takes the look brings its own zui: this one is only for the tests here.
    if (b.pkg_hash.len > 0) return;
    const target = b.standardTargetOptions(.{});
    const zui = b.lazyDependency("zui", .{ .target = target }) orelse return;
    const tests = b.addTest(.{ .root_module = module(b, zui, target) });
    b.step("test", "Test the Glow look").dependOn(&b.addRunArtifact(tests).step);
}
