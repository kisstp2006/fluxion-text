// SPDX-License-Identifier: CC0-1.0

const std = @import("std");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});

    // The importable module. Consumers do:
    //   const text = @import("fluxion_text");
    const mod = b.addModule("fluxion_text", .{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{.{ .name = "fluxion_text_c", .module = cApi(b, target, optimize) }},
    });

    // The library as a C library: every function of the header exported
    // once, for C and for the .NET binding. `zig build native`.
    // The header needs no C library; a DLL needs its start-up code all the same.
    // Optimised even in a debug build: it is the header's functions as calls
    // for C and .NET, and nothing in it is stepped through from Zig.
    const native_mod = b.createModule(.{ .target = target, .optimize = if (optimize == .debug) .fast else optimize, .link_libc = true });
    native_mod.addIncludePath(b.path("include"));
    native_mod.addCSourceFile(.{ .file = b.path("native/fluxion_text.c"), .flags = &c_flags });
    const native = b.addLibrary(.{ .name = "fluxion_text", .linkage = .dynamic, .root_module = native_mod });
    const install_native = b.addInstallArtifact(native, .{});
    b.step("native", "Build the C library (fluxion_text, shared)").dependOn(&install_native.step);

    // The header from C, warnings as errors: tests/c_test.c.
    const c_test_mod = b.createModule(.{ .target = target, .optimize = optimize, .link_libc = true });
    c_test_mod.addIncludePath(b.path("include"));
    c_test_mod.addCSourceFile(.{ .file = b.path("tests/c_test.c"), .flags = &c_flags });
    const c_test = b.addExecutable(.{ .name = "fluxion-text-c-test", .root_module = c_test_mod });

    // The C# binding against that library (.NET 10): managed/.
    const dotnet = b.option([]const u8, "dotnet", "Path to the .NET SDK executable") orelse "dotnet";
    const managed = b.addSystemCommand(&.{ dotnet, "run", "--project" });
    managed.addFileArg2(b.path("managed/Fluxion.Text.Tests/Fluxion.Text.Tests.csproj"), .{});
    managed.addArgs(&.{ "--configuration", "Release" });
    managed.step.dependOn(&install_native.step);
    b.step("test-managed", "Build the C library and run the C# binding's tests (.NET 10)").dependOn(&managed.step);

    // zig build test
    const tests = b.addTest(.{
        .name = "fluxion-text-tests",
        .root_module = mod,
    });
    const run_tests = b.addRunArtifact(tests);
    const test_step = b.step("test", "Run the library test suite");
    test_step.dependOn(&run_tests.step);
    test_step.dependOn(&b.addRunArtifact(c_test).step);

    // The library as a browser build without a C library has it -
    // wasm32-freestanding - built and linked, never run.
    const wasm = b.resolveTargetQuery(.{ .cpu_arch = .wasm32, .os_tag = .freestanding });
    const wasm_check = b.addExecutable(.{ .name = "fluxion-text-wasm-check", .root_module = b.createModule(.{
        .root_source_file = b.path("tests/wasm_check.zig"),
        .target = wasm,
        .optimize = .small,
        .imports = &.{.{ .name = "fluxion_text", .module = b.createModule(.{
            .root_source_file = b.path("src/root.zig"),
            .target = wasm,
            .optimize = .small,
            .imports = &.{.{ .name = "fluxion_text_c", .module = cApi(b, wasm, .small) }},
        }) }},
    }) });
    wasm_check.entry = .disabled;
    wasm_check.rdynamic = true;
    test_step.dependOn(&wasm_check.step);

    // zig build example
    const example_mod = b.createModule(.{
        .root_source_file = b.path("examples/demo.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{.{ .name = "fluxion_text", .module = mod }},
    });
    const example = b.addExecutable(.{
        .name = "fluxion-text-demo",
        .root_module = example_mod,
    });
    b.installArtifact(example);

    const run_example = b.addRunArtifact(example);
    run_example.step.dependOn(b.getInstallStep());
    const example_step = b.step("example", "Build and run the demo program");
    example_step.dependOn(&run_example.step);

    // zig build bench [-- --out text.json]: UTF-8, fuzzy ranking, globs,
    // wrapping and the rest timed on text made from a fixed seed. Always
    // optimised, the library included: a debug build's timings say nothing.
    const bench_optimize: std.lang.Optimize = if (optimize == .debug) .fast else optimize;
    const bench = b.addExecutable(.{ .name = "fluxion-text-bench", .root_module = b.createModule(.{
        .root_source_file = b.path("bench/bench.zig"),
        .target = target,
        .optimize = bench_optimize,
        .imports = &.{.{ .name = "fluxion_text", .module = b.createModule(.{
            .root_source_file = b.path("src/root.zig"),
            .target = target,
            .optimize = bench_optimize,
            .imports = &.{.{ .name = "fluxion_text_c", .module = cApi(b, target, bench_optimize) }},
        }) }},
    }) });
    const run_bench = b.addRunArtifact(bench);
    run_bench.addPassthruArgs();
    b.step("bench", "Time UTF-8, fuzzy matching, globs, wrapping and parsing").dependOn(&run_bench.step);

    // zig build docs -> zig-out/docs
    const docs_lib = b.addLibrary(.{
        .name = "fluxion-text",
        .root_module = mod,
    });
    const install_docs = b.addInstallDirectory(.{
        .source_dir = docs_lib.getEmittedDocs(),
        .install_dir = .prefix,
        .install_subdir = "docs",
    });
    const docs_step = b.step("docs", "Generate API documentation into zig-out/docs");
    docs_step.dependOn(&install_docs.step);
}

const c_flags = [_][]const u8{ "-std=c11", "-Wall", "-Wextra", "-Wpedantic", "-Werror" };

/// The header as Zig sees it. It needs no C library, so none is asked for.
fn cApi(b: *std.Build, target: std.Build.ResolvedTarget, optimize: std.lang.Optimize) *std.Build.Module {
    const translate = b.addTranslateC(.{
        .root_source_file = b.path("include/fluxion_text.h"),
        .target = target,
        .optimize = optimize,
        // addTranslateC asks for one unless told otherwise, and a
        // freestanding target has none to give.
        .link_libc = false,
    });
    translate.addIncludePath(b.path("include"));
    // Inline, but for the two whose address is handed to the C (wrap's
    // measures) and the long-run scanners kept out of their callers: see
    // tools/inline_c.zig.
    const tool = b.addExecutable(.{ .name = "inline_c", .root_module = b.createModule(.{
        .root_source_file = b.path("tools/inline_c.zig"),
        .target = b.graph.host,
        .optimize = .ReleaseSafe,
    }) });
    const run = b.addRunArtifact(tool);
    run.addFileArg(translate.getOutput());
    const inlined = run.addOutputFileArg("fluxion_text_c.zig");
    run.addArgs(&.{ "fxt_measure_each", "fxt_measure_monospace", "fxt_scan_whitespace_long", "fxt_scan_to_whitespace_long", "fxt_scan_ident_long" });
    return b.createModule(.{ .root_source_file = inlined, .target = target, .optimize = optimize });
}
