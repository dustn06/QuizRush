// =============================================================================
// build.zig — GameCardApp Zig Core Library build script
//
// Steps:
//   zig build            → shared library  (gamecard_core.dll / .so)
//   zig build test       → run unit tests  (db + assets + lib)
//   zig build header     → copy pre-written header to zig-out/include/
//   zig build install    → install to zig-out/lib/ + zig-out/include/
// =============================================================================
const std = @import("std");

pub fn build(b: *std.Build) void {
    // ── Target & optimize ────────────────────────────────────────────────────
    const target   = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});

    // ── Shared library ───────────────────────────────────────────────────────
    const lib = b.addSharedLibrary(.{
        .name    = "gamecard_core",
        .root_source_file = b.path("src/lib.zig"),
        .target  = target,
        .version = .{ .major = 1, .minor = 0, .patch = 0 },
        .optimize = optimize,
    });

    // Link system libraries
    lib.linkSystemLibrary("sqlite3");
    lib.linkLibC();

    // STB headers: add the include path so @cInclude("stb_image.h") resolves.
    // If stb headers live in a vendor/ subdirectory, adjust this path.
    lib.addIncludePath(b.path("vendor"));
    lib.addIncludePath(b.path("include"));

    // Export all C symbols (needed on Windows for .dll)
    lib.rdynamic = true;

    b.installArtifact(lib);

    // ── Also install the C header ─────────────────────────────────────────────
    const install_header = b.addInstallFile(
        b.path("include/gamecard_core.h"),
        "include/gamecard_core.h",
    );
    b.getInstallStep().dependOn(&install_header.step);

    // ── Unit tests ───────────────────────────────────────────────────────────
    const test_step = b.step("test", "Run unit tests for db, assets, and lib");

    const modules_to_test = [_][]const u8{
        "src/db.zig",
        "src/assets.zig",
        "src/lib.zig",
    };

    for (modules_to_test) |src_path| {
        const unit_tests = b.addTest(.{
            .root_source_file = b.path(src_path),
            .target  = target,
            .optimize = optimize,
        });
        unit_tests.linkSystemLibrary("sqlite3");
        unit_tests.linkLibC();
        unit_tests.addIncludePath(b.path("vendor"));
        unit_tests.addIncludePath(b.path("include"));

        const run_tests = b.addRunArtifact(unit_tests);
        // Always run tests even if the binary is up-to-date
        run_tests.has_side_effects = true;
        test_step.dependOn(&run_tests.step);
    }

    // ── Header copy step ─────────────────────────────────────────────────────
    // Copies the hand-written header to zig-out/include/ for downstream use.
    // For a future "auto-generate from Zig" approach, replace this with
    // a zig translate-c step or zig build --emit-h invocation.
    const header_step = b.step("header", "Copy C header to zig-out/include/");

    const copy_header = b.addInstallFile(
        b.path("include/gamecard_core.h"),
        "include/gamecard_core.h",
    );
    header_step.dependOn(&copy_header.step);

    // ── Static library variant (optional) ────────────────────────────────────
    const static_step = b.step("static", "Build static library variant");

    const static_lib = b.addStaticLibrary(.{
        .name    = "gamecard_core_static",
        .root_source_file = b.path("src/lib.zig"),
        .target  = target,
        .optimize = optimize,
    });
    static_lib.linkSystemLibrary("sqlite3");
    static_lib.linkLibC();
    static_lib.addIncludePath(b.path("vendor"));
    static_lib.addIncludePath(b.path("include"));

    const install_static = b.addInstallArtifact(static_lib, .{});
    static_step.dependOn(&install_static.step);
}
