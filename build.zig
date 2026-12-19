// SPDX-License-Identifier: MIT OR Apache-2.0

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
    // once, for C, the .NET binding (the shared one) and C3 (the static one).
    // `zig build native`.
    const native = b.addLibrary(.{ .name = "fluxion_text", .linkage = .dynamic, .root_module = nativeModule(b, target, optimize, true) });
    const static = b.addLibrary(.{ .name = "fluxion_text_static", .linkage = .static, .root_module = nativeModule(b, target, optimize, false) });
    const install_native = b.addInstallArtifact(native, .{});
    const native_step = b.step("native", "Build the C library (fluxion_text, shared, and fluxion_text_static)");
    native_step.dependOn(&install_native.step);
    native_step.dependOn(&b.addInstallArtifact(static, .{}).step);

    // The header from C, warnings as errors: c_test.c.
    const c_test_mod = b.createModule(.{ .target = target, .optimize = optimize, .link_libc = true });
    c_test_mod.addIncludePath(b.path(module_dir));
    useFoundation(b, c_test_mod);
    c_test_mod.addCSourceFile(.{ .file = b.path(tests_dir ++ "/c_test.c"), .flags = &c_flags });
    const c_test = b.addExecutable(.{ .name = "fluxion-text-c-test", .root_module = c_test_mod });

    // The C# binding against that library (.NET 10).
    const dotnet = b.option([]const u8, "dotnet", "Path to the .NET SDK executable") orelse "dotnet";
    const managed = b.addSystemCommand(&.{ dotnet, "run", "--project" });
    managed.addFileArg2(b.path(tests_dir ++ "/Fluxion.Text.Tests/Fluxion.Text.Tests.csproj"), .{});
    managed.addArgs(&.{ "--configuration", "Release" });
    managed.step.dependOn(&install_native.step);
    b.step("test-managed", "Build the C library and run the C# binding's tests (.NET 10)").dependOn(&managed.step);

    // zig build test-c3: the C3 module's tests, linked against the static
    // library. c3c is looked for on PATH unless -Dc3c says where.
    const c3c = b.option([]const u8, "c3c", "Path to the C3 compiler (c3c)") orelse "c3c";
    const c3 = b.addSystemCommand(&.{ c3c, "compile-test", "--test-quiet" });
    c3.addFileArg2(b.path(module_dir ++ "/C3/fluxion_text.c3"), .{ .make_absolute = true });
    c3.addFileArg2(b.path(tests_dir ++ "/text_test.c3"), .{ .make_absolute = true });
    c3.addArg("-l");
    c3.addFileArg2(static.getEmittedBin(), .{ .make_absolute = true });
    c3.addArg("--obj-out");
    _ = c3.addOutputDirectoryArg2("c3-obj", .{ .make_absolute = true });
    c3.addArg("-o");
    _ = c3.addOutputFileArg2("fluxion-text-c3-tests", .{ .make_absolute = true });
    // c3c leaves a build/ directory wherever it runs; somewhere that is not
    // the source tree.
    const c3_scratch = b.addWriteFiles();
    _ = c3_scratch.add("README", "c3c working directory");
    c3.setCwd(c3_scratch.getDirectory());
    b.step("test-c3", "Build the static library and run the C3 module's tests against it").dependOn(&c3.step);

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
        .root_source_file = b.path("Data/Samples/demo.zig"),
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
        .root_source_file = b.path("Tools/Bench/bench.zig"),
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

/// The C library, its C3 module and its C# binding, where the engine keeps
/// its foundation modules; their tests beside the engine's.
const module_dir = "Code/Foundation/Strings";
const tests_dir = "UnitTests/FoundationTest/Strings";

const c_flags = [_][]const u8{ "-std=c11", "-Wall", "-Wextra", "-Wpedantic", "-Werror" };

/// The header's functions as a library, optimised even in a debug build: it
/// is the header's functions as calls for C, .NET and C3, and nothing in it
/// is stepped through from Zig. The header needs no C library; a DLL needs
/// its start-up code all the same. The static library is built without one:
/// a consumer's C library settings (the Android NDK's libc file) do not
/// reach a dependency's own library, so with none to find there is none to
/// miss.
fn nativeModule(b: *std.Build, target: std.Build.ResolvedTarget, optimize: std.lang.Optimize, shared: bool) *std.Build.Module {
    const m = b.createModule(.{ .target = target, .optimize = if (optimize == .debug) .fast else optimize, .link_libc = shared, .pic = true });
    m.addIncludePath(b.path(module_dir));
    useFoundation(b, m);
    m.addCSourceFile(.{ .file = b.path(module_dir ++ "/Implementation/fluxion_text.c"), .flags = if (shared) &(c_flags ++ [_][]const u8{ "-DFX_TEXT_BUILD", "-DFX_TEXT_SHARED" }) else &(c_flags ++ [_][]const u8{"-DFX_TEXT_BUILD"}) });
    return m;
}

/// The header as Zig sees it. It needs no C library, so none is asked for.
fn cApi(b: *std.Build, target: std.Build.ResolvedTarget, optimize: std.lang.Optimize) *std.Build.Module {
    const translate = b.addTranslateC(.{
        .root_source_file = b.path(module_dir ++ "/fluxion_text.h"),
        .target = target,
        .optimize = optimize,
        // addTranslateC asks for one unless told otherwise, and a
        // freestanding target has none to give.
        .link_libc = false,
    });
    translate.addIncludePath(b.path(module_dir));
    useFoundation(b, translate);
    // Inline, but for the two whose address is handed to the C (wrap's
    // measures) and the long-run scanners kept out of their callers: see
    // Tools/inline_c.zig.
    const tool = b.addExecutable(.{ .name = "inline_c", .root_module = b.createModule(.{
        .root_source_file = b.path("Tools/inline_c.zig"),
        .target = b.graph.host,
        .optimize = .ReleaseSafe,
    }) });
    const run = b.addRunArtifact(tool);
    run.addFileArg(translate.getOutput());
    const inlined = run.addOutputFileArg("fluxion_text_c.zig");
    run.addArgs(&.{ "fx_text_measure_each", "fx_text_measure_monospace", "fx_text_scan_whitespace_long", "fx_text_scan_to_whitespace_long", "fx_text_scan_ident_long" });
    return b.createModule(.{ .root_source_file = inlined, .target = target, .optimize = optimize });
}

/// The Fluxion Foundation's headers: fluxion_basics.h, which the C header
/// includes, and fluxion_test.h, which the C tests do.
fn useFoundation(b: *std.Build, m: anytype) void {
    const foundation = b.dependency("fluxion_foundation", .{});
    m.addIncludePath(foundation.path("Code/Foundation/Basics"));
    m.addIncludePath(foundation.path("Code/Foundation/Testing"));
}
