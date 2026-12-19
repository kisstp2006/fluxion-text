// SPDX-License-Identifier: MIT OR Apache-2.0

//! Fuzzy matching, for developer consoles and asset browsers.
//!
//! Two different jobs live here:
//!
//!   * `score` ranks candidates against what the user has typed so far, the
//!     way a command palette does. `spwn` should find `spawn_enemy`.
//!   * `editDistance` and `closest` answer "did you mean?" after a command has
//!     already failed.
//!
//! Neither allocates.

const std = @import("std");
const native = @import("native.zig");
const fxc = native.c;
const testing = std.testing;

pub const Options = struct {
    case_sensitive: bool = false,
};

/// Longest input `editDistance` will consider. Command and asset names are
/// far below this; anything longer is rejected rather than silently truncated.
pub const max_distance_len: usize = 255;

// -------------------------------------------------------------------------
// Subsequence scoring
// -------------------------------------------------------------------------

// Tuned so that, given several candidates containing the typed letters, the
// ones a human would pick first come out on top.

/// Score how well `needle` matches `haystack`, or null when `needle` is not a
/// subsequence of it. Higher is better; scores are only comparable between
/// candidates scored against the same needle.
///
/// An empty needle scores 0, so "nothing typed yet" ranks everything equally.
pub fn score(needle: []const u8, haystack: []const u8, options: Options) ?i32 {
    var total: i32 = undefined;
    if (!fxc.fx_text_fuzzy_score(needle.ptr, needle.len, haystack.ptr, haystack.len, options.case_sensitive, &total)) return null;
    return total;
}

/// Whether `needle` appears in `haystack` as a subsequence.
pub fn matches(needle: []const u8, haystack: []const u8, options: Options) bool {
    return score(needle, haystack, options) != null;
}

/// The C core's `fx_text_ranked`, field for field.
pub const Ranked = extern struct {
    index: usize,
    score: i32,
};

/// Score every candidate, keeping the ones that match, best first.
///
/// Results are written into `out` and the filled prefix is returned, so this
/// never allocates. Candidates beyond `out.len` are still considered: the
/// weakest result is dropped to make room.
pub fn rank(
    needle: []const u8,
    candidates: []const []const u8,
    out: []Ranked,
    options: Options,
) []Ranked {
    if (out.len == 0) return out[0..0];
    var n: usize = 0;
    for (candidates, 0..) |candidate, i| {
        const s = score(needle, candidate, options) orelse continue;
        fxc.fx_text_rank_insert(@ptrCast(out.ptr), &n, out.len, i, s);
    }
    return out[0..n];
}

// -------------------------------------------------------------------------
// Edit distance
// -------------------------------------------------------------------------

pub const DistanceError = error{InputTooLong};

/// Levenshtein distance between `a` and `b`, or null when it exceeds `max`.
///
/// Bailing out at `max` is not just an optimisation: a "did you mean?" prompt
/// only cares about near misses, and stopping early keeps the cost down.
pub fn editDistance(a: []const u8, b: []const u8, max: usize) DistanceError!?usize {
    var distance: usize = undefined;
    return switch (fxc.fx_text_edit_distance(a.ptr, a.len, b.ptr, b.len, max, &distance)) {
        fxc.FX_TEXT_OK => distance,
        fxc.FX_TEXT_NOT_FOUND => null,
        else => error.InputTooLong,
    };
}

pub const Match = struct {
    index: usize,
    distance: usize,
};

/// The candidate nearest to `needle` within `max_edits`, for suggesting a
/// correction. Ties go to the earlier candidate.
pub fn closest(
    needle: []const u8,
    candidates: []const []const u8,
    max_edits: usize,
) DistanceError!?Match {
    var have = false;
    var best_index: usize = 0;
    var best_distance: usize = 0;
    for (candidates, 0..) |candidate, i| {
        if (fxc.fx_text_closest_step(needle.ptr, needle.len, candidate.ptr, candidate.len, i, max_edits, &have, &best_index, &best_distance) != fxc.FX_TEXT_OK)
            return error.InputTooLong;
    }
    return if (have) .{ .index = best_index, .distance = best_distance } else null;
}

// -------------------------------------------------------------------------
// Tests
// -------------------------------------------------------------------------

test "score finds subsequences" {
    try testing.expect(matches("spwn", "spawn_enemy", .{}));
    try testing.expect(matches("se", "spawn_enemy", .{}));
    try testing.expect(!matches("xyz", "spawn_enemy", .{}));
    // Order matters: the letters must appear in sequence.
    try testing.expect(!matches("nwps", "spawn_enemy", .{}));
}

test "an empty needle matches everything" {
    try testing.expectEqual(@as(?i32, 0), score("", "anything", .{}));
    try testing.expectEqual(@as(?i32, 0), score("", "", .{}));
}

test "a needle longer than the haystack cannot match" {
    try testing.expectEqual(@as(?i32, null), score("spawn_enemy", "spwn", .{}));
}

test "case sensitivity" {
    try testing.expect(matches("SPWN", "spawn_enemy", .{}));
    try testing.expect(!matches("SPWN", "spawn_enemy", .{ .case_sensitive = true }));
}

test "consecutive matches beat scattered ones" {
    const tight = score("spa", "spawn", .{}).?;
    const loose = score("spa", "set_player_alpha", .{}).?;
    try testing.expect(tight > loose);
}

test "word starts are rewarded" {
    // 'se' as two word initials should beat 'se' buried inside one word.
    const initials = score("se", "spawn_enemy", .{}).?;
    const buried = score("se", "unset", .{}).?;
    try testing.expect(initials > buried);
}

test "camelCase counts as a word start" {
    const camel = score("se", "spawnEnemy", .{}).?;
    const flat = score("se", "spawnenemy", .{}).?;
    try testing.expect(camel > flat);
}

test "a prefix match beats a later one" {
    const prefix = score("spa", "spawn", .{}).?;
    const later = score("spa", "respawn", .{}).?;
    try testing.expect(prefix > later);
}

test "shorter candidates win ties" {
    const short = score("ab", "ab", .{}).?;
    const long = score("ab", "ab_with_a_long_tail", .{}).?;
    try testing.expect(short > long);
}

test "rank orders candidates best first" {
    const commands = [_][]const u8{
        "quit",
        "spawn_enemy",
        "set_gravity",
        "screenshot",
        "reload_shaders",
    };
    var buf: [8]Ranked = undefined;
    const results = rank("se", &commands, &buf, .{});

    try testing.expect(results.len >= 2);
    // Sorted descending.
    for (1..results.len) |i| try testing.expect(results[i - 1].score >= results[i].score);
    // "set_gravity" and "spawn_enemy" both hit word starts; "screenshot" does
    // not, so it must not come first.
    try testing.expect(results[0].index == 1 or results[0].index == 2);
    // "quit" has no 's', so it is filtered out entirely.
    for (results) |r| try testing.expect(r.index != 0);
}

test "rank respects a small output buffer" {
    const commands = [_][]const u8{ "aaa", "aab", "aac", "aad" };
    var buf: [2]Ranked = undefined;
    const results = rank("aa", &commands, &buf, .{});
    try testing.expectEqual(@as(usize, 2), results.len);
    try testing.expect(results[0].score >= results[1].score);

    var none: [0]Ranked = undefined;
    try testing.expectEqual(@as(usize, 0), rank("aa", &commands, &none, .{}).len);
}

test "editDistance" {
    try testing.expectEqual(@as(?usize, 0), try editDistance("spawn", "spawn", 4));
    try testing.expectEqual(@as(?usize, 1), try editDistance("spawn", "spwn", 4));
    try testing.expectEqual(@as(?usize, 1), try editDistance("spwn", "spawn", 4));
    try testing.expectEqual(@as(?usize, 3), try editDistance("kitten", "sitting", 4));
    try testing.expectEqual(@as(?usize, 5), try editDistance("", "spawn", 8));
    try testing.expectEqual(@as(?usize, 0), try editDistance("", "", 0));
}

test "editDistance bails out past the limit" {
    try testing.expectEqual(@as(?usize, null), try editDistance("kitten", "sitting", 2));
    try testing.expectEqual(@as(?usize, null), try editDistance("abc", "xyz", 2));
    // A length difference alone can exceed the budget.
    try testing.expectEqual(@as(?usize, null), try editDistance("a", "abcdefgh", 3));
}

test "editDistance is symmetric" {
    const a = try editDistance("reload_shaders", "reload_shader", 4);
    const b = try editDistance("reload_shader", "reload_shaders", 4);
    try testing.expectEqual(a, b);
}

test "editDistance rejects overlong input" {
    const long = &@as([max_distance_len + 1:0]u8, @splat('a'));
    try testing.expectError(error.InputTooLong, editDistance(long, "a", 4));
    try testing.expectError(error.InputTooLong, editDistance("a", long, 4));
}

test "closest suggests a correction" {
    const commands = [_][]const u8{ "quit", "spawn_enemy", "set_gravity", "screenshot" };

    const hit = (try closest("spawn_enemey", &commands, 3)).?;
    try testing.expectEqual(@as(usize, 1), hit.index);
    try testing.expectEqual(@as(usize, 1), hit.distance);

    // Nothing is close enough to be worth suggesting.
    try testing.expectEqual(@as(?Match, null), try closest("zzzzzzzz", &commands, 2));
    try testing.expectEqual(@as(?Match, null), try closest("anything", &.{}, 4));
}

test "closest picks the nearest of several" {
    const candidates = [_][]const u8{ "spawn", "spawns", "spwn" };
    const hit = (try closest("spawn", &candidates, 3)).?;
    try testing.expectEqual(@as(usize, 0), hit.index);
    try testing.expectEqual(@as(usize, 0), hit.distance);
}

test "a console flow: rank while typing, suggest on failure" {
    const commands = [_][]const u8{ "spawn_enemy", "set_gravity", "screenshot", "quit" };

    // The user has typed "spw" - offer completions.
    var buf: [4]Ranked = undefined;
    const suggestions = rank("spw", &commands, &buf, .{});
    try testing.expectEqual(@as(usize, 1), suggestions.len);
    try testing.expectEqualStrings("spawn_enemy", commands[suggestions[0].index]);

    // They committed a typo instead - offer the nearest real command.
    try testing.expect(!matches("screenshto", "screenshot", .{}));
    const did_you_mean = (try closest("screenshto", &commands, 2)).?;
    try testing.expectEqualStrings("screenshot", commands[did_you_mean.index]);
}
