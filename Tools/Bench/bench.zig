// SPDX-License-Identifier: MIT OR Apache-2.0

//! Text work an engine does every frame or every keystroke, timed, on text
//! made here from a fixed seed.
//!
//!   zig build bench                          timings, printed
//!   zig build bench -- --out text.json       and written as fluxion-bench-v1
//!   zig build bench -- --only fuzzy          only the cases whose name has "fuzzy"
//!   zig build bench -- --rounds 15           more rounds (default 9, --quick 5)
//!
//! UTF-8 checked, counted and walked over ASCII and over mixed scripts
//! (accented Latin, Cyrillic, CJK, emoji), small and large; a command palette
//! ranked as a key is typed, a typo corrected; asset paths globbed;
//! paragraphs wrapped; names interned and looked up; numbers read; paths
//! normalised; lines split.

const std = @import("std");
const builtin = @import("builtin");
const text = @import("fluxion_text");

const Allocator = std.mem.Allocator;
const Io = std.Io;

const lib_name = "text";

const name_count = 4096;

pub fn main(init: std.process.Init) !void {
    const arena = init.arena.allocator();
    const gpa = init.gpa;
    var bench = try Bench.fromArgs(init, lib_name);

    var prng = std.Random.DefaultPrng.init(0x5eed_7e47);
    const random = prng.random();

    // ------------------------------------------------------------- utf-8
    const ascii_64k = try makeProse(arena, random, 64 * 1024, false);
    const mixed_64k = try makeProse(arena, random, 64 * 1024, true);
    const mixed_256 = try makeProse(arena, random, 256, true);
    const utf8_inputs = [_]struct { name: []const u8, bytes: []const u8 }{
        .{ .name = "ascii-64k", .bytes = ascii_64k },
        .{ .name = "mixed-64k", .bytes = mixed_64k },
        .{ .name = "mixed-256b", .bytes = mixed_256 },
    };
    for (utf8_inputs) |input| {
        try bench.run(try std.fmt.allocPrint(arena, "utf8-validate-{s}", .{input.name}), .{ .bytes = input.bytes.len }, input.bytes, struct {
            fn operation(bytes: []const u8) void {
                std.mem.doNotOptimizeAway(text.utf8.validate(bytes));
            }
        }.operation);
        try bench.run(try std.fmt.allocPrint(arena, "utf8-count-codepoints-{s}", .{input.name}), .{ .bytes = input.bytes.len }, input.bytes, struct {
            fn operation(bytes: []const u8) !void {
                std.mem.doNotOptimizeAway(try text.utf8.countCodepoints(bytes));
            }
        }.operation);
        try bench.run(try std.fmt.allocPrint(arena, "utf8-iterate-decode-{s}", .{input.name}), .{ .bytes = input.bytes.len }, input.bytes, struct {
            fn operation(bytes: []const u8) !void {
                var iterator: text.utf8.Iterator = .init(bytes);
                var sum: u64 = 0;
                while (try iterator.next()) |decoded| sum +%= decoded.codepoint;
                std.mem.doNotOptimizeAway(sum);
            }
        }.operation);
    }

    // ------------------------------------------------------------- fuzzy
    // A command palette and an asset browser: names like the ones a project has.
    const names = try makeNames(arena, random, name_count);
    var name_bytes: u64 = 0;
    for (names) |name| name_bytes += name.len;
    const Ranking = struct { needle: []const u8, names: []const []const u8, out: []text.fuzzy.Ranked };
    // What is typed, a letter at a time: each operation ranks for every prefix.
    const typed = "spwnenm";
    try bench.run("fuzzy-rank-typing-7-keys-x4096", .{ .items = name_count * typed.len, .bytes = name_bytes * typed.len }, Ranking{ .needle = typed, .names = names, .out = try arena.alloc(text.fuzzy.Ranked, 32) }, struct {
        fn operation(input: Ranking) void {
            for (1..input.needle.len + 1) |length| {
                const ranked = text.fuzzy.rank(input.needle[0..length], input.names, input.out, .{});
                std.mem.doNotOptimizeAway(ranked.len);
            }
        }
    }.operation);
    try bench.run("fuzzy-score-x4096", .{ .items = name_count, .bytes = name_bytes }, names, struct {
        fn operation(candidates: []const []const u8) void {
            var total: i64 = 0;
            for (candidates) |candidate| total += text.fuzzy.score("texmat", candidate, .{}) orelse 0;
            std.mem.doNotOptimizeAway(total);
        }
    }.operation);
    try bench.run("fuzzy-closest-typo-max2-x4096", .{ .items = name_count, .bytes = name_bytes }, names, struct {
        fn operation(candidates: []const []const u8) !void {
            std.mem.doNotOptimizeAway(try text.fuzzy.closest("spawn_enemey", candidates, 2));
        }
    }.operation);

    // ------------------------------------------------------------- glob
    const asset_paths = try makePaths(arena, random, name_count);
    var path_bytes: u64 = 0;
    for (asset_paths) |path| path_bytes += path.len;
    const globs = [_]struct { name: []const u8, pattern: []const u8 }{
        .{ .name = "glob-path-doublestar-ext-x4096", .pattern = "assets/**/*.png" },
        .{ .name = "glob-path-component-x4096", .pattern = "assets/textures/*/albedo_*.png" },
        .{ .name = "glob-path-class-question-x4096", .pattern = "assets/**/[a-m]?????_*.gl[!x]*" },
    };
    const Globbing = struct { pattern: []const u8, paths: []const []const u8 };
    for (globs) |glob| {
        try bench.run(glob.name, .{ .items = name_count, .bytes = path_bytes }, Globbing{ .pattern = glob.pattern, .paths = asset_paths }, struct {
            fn operation(input: Globbing) void {
                var hits: usize = 0;
                for (input.paths) |path| hits += @intFromBool(text.pattern.matchPath(input.pattern, path));
                std.mem.doNotOptimizeAway(hits);
            }
        }.operation);
    }

    // ------------------------------------------------------------- wrap
    const paragraph_ascii = ascii_64k[0..4096];
    const paragraph_mixed = mixed_64k[0..text.utf8.floorBoundary(mixed_64k, 4096)];
    const Wrapping = struct { bytes: []const u8, width: usize, measure: text.wrap.Measure };
    const wraps = [_]struct { name: []const u8, input: Wrapping }{
        .{ .name = "wrap-each-w60-ascii-4k", .input = .{ .bytes = paragraph_ascii, .width = 60, .measure = text.wrap.each } },
        .{ .name = "wrap-monospace-w60-mixed-4k", .input = .{ .bytes = paragraph_mixed, .width = 60, .measure = text.wrap.monospace } },
        .{ .name = "wrap-each-w100-ascii-64k", .input = .{ .bytes = ascii_64k, .width = 100, .measure = text.wrap.each } },
    };
    for (wraps) |entry| {
        try bench.run(entry.name, .{ .bytes = entry.input.bytes.len }, entry.input, struct {
            fn operation(input: Wrapping) void {
                var iterator = text.wrap.iterator(input.bytes, .{ .width = input.width, .measure = input.measure });
                var lines: usize = 0;
                while (iterator.next()) |line| lines += line.len();
                std.mem.doNotOptimizeAway(lines);
            }
        }.operation);
    }

    // ------------------------------------------------------------- interner
    const Interning = struct { gpa: Allocator, names: []const []const u8 };
    try bench.run("interner-fill-x4096", .{ .items = name_count, .bytes = name_bytes }, Interning{ .gpa = gpa, .names = names }, struct {
        fn operation(input: Interning) !void {
            var interner: text.Interner = .init(input.gpa);
            defer interner.deinit();
            for (input.names) |name| std.mem.doNotOptimizeAway(try interner.intern(name));
        }
    }.operation);
    var interner: text.Interner = .init(gpa);
    defer interner.deinit();
    for (names) |name| _ = try interner.intern(name);
    const Lookup = struct { interner: *const text.Interner, names: []const []const u8 };
    try bench.run("interner-find-hit-x4096", .{ .items = name_count, .bytes = name_bytes }, Lookup{ .interner = &interner, .names = names }, struct {
        fn operation(input: Lookup) void {
            var found: usize = 0;
            for (input.names) |name| found += @intFromBool(input.interner.find(name) != null);
            std.mem.doNotOptimizeAway(found);
        }
    }.operation);

    // ------------------------------------------------------------- numbers
    const float_texts = try arena.alloc([]const u8, name_count);
    const int_texts = try arena.alloc([]const u8, name_count);
    for (float_texts, int_texts) |*float_text, *int_text| {
        float_text.* = try std.fmt.allocPrint(arena, "{d}", .{(random.float(f64) - 0.5) * std.math.pow(f64, 10, @floatFromInt(random.intRangeAtMost(i32, -6, 9)))});
        int_text.* = try std.fmt.allocPrint(arena, "{d}", .{random.int(i32)});
    }
    try bench.run("number-parse-float-x4096", .{ .items = name_count }, float_texts, struct {
        fn operation(inputs: []const []const u8) !void {
            var sum: f64 = 0;
            for (inputs) |input| sum += try text.number.parseFloat(f64, input, .{});
            std.mem.doNotOptimizeAway(sum);
        }
    }.operation);
    try bench.run("number-parse-int-x4096", .{ .items = name_count }, int_texts, struct {
        fn operation(inputs: []const []const u8) !void {
            var sum: i64 = 0;
            for (inputs) |input| sum +%= try text.number.parseInt(i32, input, .{});
            std.mem.doNotOptimizeAway(sum);
        }
    }.operation);

    // ------------------------------------------------------------- paths, lines
    const messy_paths = try arena.alloc([]const u8, 1024);
    for (messy_paths, asset_paths[0..1024]) |*messy, clean| messy.* = try std.fmt.allocPrint(arena, "./{s}/../{s}//./", .{ clean, clean });
    try bench.run("path-normalize-x1024", .{ .items = messy_paths.len }, messy_paths, struct {
        fn operation(inputs: []const []const u8) !void {
            var buffer: [512]u8 = undefined;
            var total: usize = 0;
            for (inputs) |input| total += (try text.path.normalizeBuf(&buffer, input)).len;
            std.mem.doNotOptimizeAway(total);
        }
    }.operation);
    try bench.run("view-lines-words-ascii-64k", .{ .bytes = ascii_64k.len }, ascii_64k, struct {
        fn operation(bytes: []const u8) void {
            var words: usize = 0;
            var lines = text.view(bytes).lines();
            while (lines.next()) |line| {
                var line_words = line.words();
                while (line_words.next()) |_| words += 1;
            }
            std.mem.doNotOptimizeAway(words);
        }
    }.operation);

    try bench.finish();
}

const ascii_words = [_][]const u8{ "the", "engine", "loads", "a", "level", "and", "every", "frame", "draws", "what", "the", "camera", "sees", "while", "sound", "plays", "under", "it", "player", "health", "shader", "texture" };
const mixed_words = [_][]const u8{ "árvíztűrő", "tükörfúrógép", "Ελληνικά", "привет", "мир", "日本語", "テキスト", "中文", "한국어", "naïve", "café", "🙂", "🎮", "Zürich", "ß" };

/// Prose of words with spaces and the odd newline; with `mixed`, a third of
/// the words from other scripts.
fn makeProse(arena: Allocator, random: std.Random, length: usize, mixed: bool) ![]u8 {
    var prose: std.ArrayList(u8) = .empty;
    while (prose.items.len < length) {
        const word = if (mixed and random.uintLessThan(u32, 3) == 0)
            mixed_words[random.uintLessThan(usize, mixed_words.len)]
        else
            ascii_words[random.uintLessThan(usize, ascii_words.len)];
        try prose.appendSlice(arena, word);
        try prose.append(arena, if (random.uintLessThan(u32, 24) == 0) '\n' else ' ');
    }
    // Cut at a character boundary so the text stays valid UTF-8.
    return prose.items[0..text.utf8.floorBoundary(prose.items, length)];
}

fn makeNames(arena: Allocator, random: std.Random, count: usize) ![]const []const u8 {
    const verbs = [_][]const u8{ "spawn", "load", "save", "toggle", "open", "close", "reset", "bake", "rebuild", "select", "delete", "show" };
    const nouns = [_][]const u8{ "enemy", "material", "texture", "scene", "lightmap", "navmesh", "player", "camera", "inspector", "console", "prefab", "shader" };
    const names = try arena.alloc([]const u8, count);
    for (names, 0..) |*name, index| {
        name.* = try std.fmt.allocPrint(arena, "{s}_{s}_{s}{d}", .{
            verbs[random.uintLessThan(usize, verbs.len)], nouns[random.uintLessThan(usize, nouns.len)], nouns[random.uintLessThan(usize, nouns.len)], index,
        });
    }
    return names;
}

fn makePaths(arena: Allocator, random: std.Random, count: usize) ![]const []const u8 {
    const folders = [_][]const u8{ "textures/rock", "textures/wood", "models/props", "models/characters", "sounds/ui", "levels" };
    const prefixes = [_][]const u8{ "albedo", "normal", "rough", "barrel", "crate", "knight", "footstep" };
    const extensions = [_][]const u8{ ".png", ".glb", ".gltf", ".ogg", ".level", ".ktx2" };
    const paths = try arena.alloc([]const u8, count);
    for (paths) |*path| {
        path.* = try std.fmt.allocPrint(arena, "assets/{s}/{s}_{x:0>4}{s}", .{
            folders[random.uintLessThan(usize, folders.len)], prefixes[random.uintLessThan(usize, prefixes.len)], random.int(u16), extensions[random.uintLessThan(usize, extensions.len)],
        });
    }
    return paths;
}

// -------------------------------------------------------------------------
// The timing harness: the same in every Fluxion library's bench.
// -------------------------------------------------------------------------

/// How much one operation does, for the throughput figures.
const Work = struct {
    /// Bytes read or written per operation; gives GB/s when non-zero.
    bytes: u64 = 0,
    /// Things done per operation (keys hashed, vectors transformed); gives
    /// ns per item and items a second when more than one.
    items: u64 = 1,
    /// Further figures of the case's own, written into `extra` as they are.
    extra: []const Extra = &.{},
};

const Extra = struct { key: []const u8, value: f64 };

const Result = struct {
    case: []const u8,
    ns_median: f64,
    ns_p95: f64,
    iters: u64,
    work: Work,
};

const Bench = struct {
    lib: []const u8,
    gpa: Allocator,
    arena: Allocator,
    io: Io,
    rounds: usize,
    only: ?[]const u8,
    out_path: ?[]const u8,
    stdout: Io.File.Writer,
    stdout_buffer: [4096]u8,
    results: std.ArrayList(Result),

    const max_rounds = 64;
    const round_target_ns: u64 = 30 * std.time.ns_per_ms;

    fn fromArgs(init: std.process.Init, lib: []const u8) !*Bench {
        const arena = init.arena.allocator();
        const args = try init.minimal.args.toSlice(arena);
        const bench = try arena.create(Bench);
        bench.* = .{
            .lib = lib,
            .gpa = init.gpa,
            .arena = arena,
            .io = init.io,
            .rounds = 9,
            .only = null,
            .out_path = null,
            .stdout = undefined,
            .stdout_buffer = undefined,
            .results = .empty,
        };
        bench.stdout = .init(.stdout(), init.io, &bench.stdout_buffer);
        var index: usize = 1;
        while (index < args.len) : (index += 1) {
            const argument = args[index];
            const value = if (index + 1 < args.len) args[index + 1] else "";
            if (std.mem.eql(u8, argument, "--out")) {
                bench.out_path = value;
                index += 1;
            } else if (std.mem.eql(u8, argument, "--only")) {
                bench.only = value;
                index += 1;
            } else if (std.mem.eql(u8, argument, "--rounds")) {
                bench.rounds = std.math.clamp(try std.fmt.parseInt(usize, value, 10), 1, max_rounds);
                index += 1;
            } else if (std.mem.eql(u8, argument, "--quick")) {
                bench.rounds = 5;
            } else {
                std.debug.print("unknown argument: {s}\n", .{argument});
                return error.BadArgument;
            }
        }
        try bench.writer().print("{s:<44}{s:>12}{s:>12}{s:>9}{s:>12}\n", .{ "case", "median", "p95", "spread", "throughput" });
        return bench;
    }

    fn writer(bench: *Bench) *Io.Writer {
        return &bench.stdout.interface;
    }

    fn nanosSince(bench: *Bench, start: Io.Timestamp) u64 {
        const elapsed = start.durationTo(Io.Timestamp.now(bench.io, .awake));
        return @intCast(@max(elapsed.nanoseconds, 0));
    }

    /// Times `operation(context)`: each round repeats it until the round
    /// takes at least 30 ms, and the result is the time of one operation.
    fn run(bench: *Bench, name: []const u8, work: Work, context: anytype, comptime operation: anytype) !void {
        if (bench.only) |filter| if (std.mem.indexOf(u8, name, filter) == null) return;

        // Warm up, then double the repetitions until a batch is long enough
        // to time, and scale that up to a round.
        var repetitions: u64 = 1;
        while (true) {
            const start = Io.Timestamp.now(bench.io, .awake);
            for (0..repetitions) |_| try call(operation, context);
            const elapsed = bench.nanosSince(start);
            if (elapsed >= round_target_ns / 16) {
                repetitions = @max(1, (repetitions * round_target_ns + elapsed - 1) / elapsed);
                break;
            }
            repetitions *= 2;
        }

        var samples: [max_rounds]f64 = undefined;
        for (samples[0..bench.rounds]) |*sample| {
            const start = Io.Timestamp.now(bench.io, .awake);
            for (0..repetitions) |_| try call(operation, context);
            sample.* = @as(f64, @floatFromInt(bench.nanosSince(start))) / @as(f64, @floatFromInt(repetitions));
        }
        const sorted = samples[0..bench.rounds];
        std.mem.sort(f64, sorted, {}, std.sort.asc(f64));
        const p95_index = @min(sorted.len - 1, (sorted.len * 95 + 99) / 100 - 1);
        // A floor of a picosecond keeps the rates finite.
        const result: Result = .{
            .case = name,
            .ns_median = @max(sorted[sorted.len / 2], 1e-3),
            .ns_p95 = @max(sorted[p95_index], 1e-3),
            .iters = repetitions * bench.rounds,
            .work = work,
        };
        try bench.results.append(bench.arena, result);
        try bench.print(result);
    }

    /// Adds figures measured after the fact (how fragmented a heap ended up)
    /// to the case just run; nothing when `--only` skipped it.
    fn annotateLast(bench: *Bench, name: []const u8, extra: []const Extra) !void {
        if (bench.results.items.len == 0) return;
        const last = &bench.results.items[bench.results.items.len - 1];
        if (!std.mem.eql(u8, last.case, name)) return;
        const joined = try bench.arena.alloc(Extra, last.work.extra.len + extra.len);
        @memcpy(joined[0..last.work.extra.len], last.work.extra);
        @memcpy(joined[last.work.extra.len..], extra);
        last.work.extra = joined;
        for (extra) |figure| try bench.writer().print("{s:<44}{s} = {d:.4}\n", .{ "", figure.key, figure.value });
        try bench.writer().flush();
    }

    fn call(comptime operation: anytype, context: anytype) !void {
        const ReturnType = @typeInfo(@TypeOf(operation)).@"fn".return_type.?;
        if (@typeInfo(ReturnType) == .error_union) {
            try operation(context);
        } else {
            operation(context);
        }
    }

    fn print(bench: *Bench, result: Result) !void {
        const out = bench.writer();
        try out.print("{s:<44}{d:>9.3} us{d:>9.3} us{d:>8.1}%", .{
            result.case, result.ns_median / 1e3, result.ns_p95 / 1e3, spreadPercent(result),
        });
        if (result.work.bytes > 0) {
            try out.print("{d:>8.2} GB/s", .{gigabytesPerSecond(result)});
        } else if (result.work.items > 1) {
            try out.print("{d:>8.2} ns/item", .{result.ns_median / @as(f64, @floatFromInt(result.work.items))});
        } else {
            try out.print("{d:>8.2} Mop/s", .{1e3 / result.ns_median});
        }
        try out.writeAll("\n");
        try out.flush();
    }

    fn spreadPercent(result: Result) f64 {
        return if (result.ns_median > 0) 100 * (result.ns_p95 - result.ns_median) / result.ns_median else 0;
    }

    fn gigabytesPerSecond(result: Result) f64 {
        return @as(f64, @floatFromInt(result.work.bytes)) / result.ns_median;
    }

    fn finish(bench: *Bench) !void {
        defer bench.writer().flush() catch {};
        const path = bench.out_path orelse return;
        var json: Io.Writer.Allocating = .init(bench.gpa);
        defer json.deinit();
        const w = &json.writer;
        try w.print("{{\"schema\": \"fluxion-bench-v1\", \"lib\": \"{s}\", \"machine\": {{\"cpu\": \"{s}\", \"arch\": \"{s}\", \"os\": \"{s}\"}}, \"optimize\": \"{s}\", \"rounds\": {d},\n \"results\": [\n", .{
            bench.lib, builtin.cpu.model.name, @tagName(builtin.cpu.arch), @tagName(builtin.os.tag), @tagName(builtin.mode), bench.rounds,
        });
        for (bench.results.items, 0..) |result, index| {
            const items: f64 = @floatFromInt(result.work.items);
            try w.print("  {{\"lib\": \"{s}\", \"case\": \"{s}\", \"better\": \"lower\", \"ns_median\": {d}, \"ns_p95\": {d}, \"bytes\": {d}, \"iters\": {d}, \"extra\": {{\"spread_pct\": {d:.2}, \"ns_per_op\": {d:.3}, \"ops_per_s\": {d:.1}", .{
                bench.lib,                                         result.case,
                @as(u64, @intFromFloat(@round(result.ns_median))), @as(u64, @intFromFloat(@round(result.ns_p95))),
                result.work.bytes,                                 result.iters,
                spreadPercent(result),                             result.ns_median,
                1e9 / result.ns_median,
            });
            if (result.work.bytes > 0) try w.print(", \"gb_per_s\": {d:.3}", .{gigabytesPerSecond(result)});
            if (result.work.items > 1) try w.print(", \"items\": {d}, \"ns_per_item\": {d:.3}, \"items_per_s\": {d:.1}", .{
                result.work.items, result.ns_median / items, 1e9 * items / result.ns_median,
            });
            for (result.work.extra) |extra| try w.print(", \"{s}\": {d:.4}", .{ extra.key, extra.value });
            try w.print("}}}}{s}\n", .{if (index + 1 < bench.results.items.len) "," else ""});
        }
        try w.writeAll(" ]}\n");
        try Io.Dir.cwd().writeFile(bench.io, .{ .sub_path = path, .data = json.written() });
        try bench.writer().print("wrote {s}\n", .{path});
    }
};
