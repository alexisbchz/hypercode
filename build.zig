const std = @import("std");
const builtin = @import("builtin");

// Pin the Zig compiler version. The vendored toolchain in ./zig/ matches.
const zig_version_required = std.SemanticVersion{ .major = 0, .minor = 16, .patch = 0 };

comptime {
    const v = builtin.zig_version;
    if (v.major != zig_version_required.major or
        v.minor != zig_version_required.minor or
        v.patch != zig_version_required.patch)
    {
        @compileError(std.fmt.comptimePrint(
            "unsupported zig version: expected {d}.{d}.{d}, found {d}.{d}.{d}",
            .{
                zig_version_required.major, zig_version_required.minor, zig_version_required.patch,
                v.major,                    v.minor,                    v.patch,
            },
        ));
    }
}

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});

    const exe = b.addExecutable(.{
        .name = "hypercode",
        .root_module = b.createModule(.{
            .root_source_file = b.path("src/main.zig"),
            .target = target,
            .optimize = optimize,
        }),
    });
    b.installArtifact(exe);

    // `zig build run -- <args>` — build, install, then run with forwarded args.
    const run_cmd = b.addRunArtifact(exe);
    run_cmd.step.dependOn(b.getInstallStep());
    if (b.args) |args| run_cmd.addArgs(args);
    const run_step = b.step("run", "Build and run hypercode");
    run_step.dependOn(&run_cmd.step);

    // `zig build check` — typecheck without producing artefacts; fast iteration loop.
    const check_step = b.step("check", "Typecheck without installing");
    check_step.dependOn(&exe.step);

    // `zig build test` — run unit tests from main.zig and any module it pulls in.
    const exe_tests = b.addTest(.{ .root_module = exe.root_module });
    const run_exe_tests = b.addRunArtifact(exe_tests);
    const test_step = b.step("test", "Run all tests");
    test_step.dependOn(&run_exe_tests.step);
}
