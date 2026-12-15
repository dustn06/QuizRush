// =============================================================================
// build.zig — GameCardApp root orchestrator
// Thứ tự: 1) build Zig core DLL  2) build Nim executable
// =============================================================================
const std = @import("std");

pub fn build(b: *std.Build) void {
    const target   = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});

    // ── 1. Zig core shared library ────────────────────────────────────────────
    const core_lib = b.addSharedLibrary(.{
        .name             = "gamecard_core",
        .root_source_file = b.path("core-zig/src/lib.zig"),
        .target           = target,
        .optimize         = optimize,
        .version          = .{ .major = 1, .minor = 0, .patch = 0 },
    });
    core_lib.linkSystemLibrary("sqlite3");
    core_lib.linkLibC();
    core_lib.addIncludePath(b.path("core-zig/vendor"));
    core_lib.addIncludePath(b.path("tools/sqlite3"));
    core_lib.addLibraryPath(b.path("tools/sqlite3"));
    const install_core = b.addInstallArtifact(core_lib, .{});
    b.getInstallStep().dependOn(&install_core.step);

    // ── 3. Nim build step ─────────────────────────────────────────────────────
    const nim_debug = b.addSystemCommand(&.{
        "nim", "c",
        "--opt:none",
        "--debugger:native",
        "--stackTrace:on",
        "--mm:orc",
        "--threads:on",
        "--path:app-nim",
        "--nimcache:zig-out/nimcache/debug",
        "--out:zig-out/bin/gamecard_debug.exe",
        "app-nim/src/main.nim",
    });
    nim_debug.step.dependOn(&install_core.step);

    const nim_release = b.addSystemCommand(&.{
        "nim", "c",
        "--opt:speed",
        "--define:release",
        "--mm:orc",
        "--threads:on",
        "--path:app-nim",
        "--nimcache:zig-out/nimcache/release",
        "--out:zig-out/bin/gamecard.exe",
        "app-nim/src/main.nim",
    });
    nim_release.step.dependOn(&install_core.step);

    // ── Steps ─────────────────────────────────────────────────────────────────
    const debug_step = b.step("debug", "Build debug executable (Nim+gcc)");
    debug_step.dependOn(&nim_debug.step);

    const release_step = b.step("release", "Build release executable (Nim+gcc)");
    release_step.dependOn(&nim_release.step);

    // Default: build core lib only (Nim cần toolchain riêng)
    const default_step = b.step("core", "Build Zig core DLL only");
    default_step.dependOn(&install_core.step);

    // ── Zig core unit tests ───────────────────────────────────────────────────
    const core_tests = b.addTest(.{
        .root_source_file = b.path("core-zig/src/db.zig"),
        .target           = target,
        .optimize         = optimize,
    });
    core_tests.linkSystemLibrary("sqlite3");
    core_tests.linkLibC();
    core_tests.addIncludePath(b.path("tools/sqlite3"));
    core_tests.addLibraryPath(b.path("tools/sqlite3"));
    const run_tests = b.addRunArtifact(core_tests);
    const test_step = b.step("test", "Run Zig core unit tests");
    test_step.dependOn(&run_tests.step);
}
