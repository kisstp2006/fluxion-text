// SPDX-License-Identifier: MIT OR Apache-2.0

//! Glob matching, for asset filters and command tables.
//!
//! Supports `*`, `?`, character classes like `[a-z]` and `[!abc]`, and `\` to
//! escape any of them. With `cross_separator` off, `*` stops at a path
//! separator and `**` is the one that crosses it, which is the behaviour people
//! expect from `textures/*.png` versus `**/*.png`.
//!
//! Matching is iterative rather than recursive, so a hostile pattern cannot
//! blow the stack. `?` and `*` work in units of codepoints, so they behave
//! sensibly on non-ASCII names; character classes are byte-oriented and are
//! meant for ASCII ranges.

const std = @import("std");
const native = @import("native.zig");
const fxc = native.c;
const testing = std.testing;

const utf8 = @import("utf8.zig");

pub const Options = struct {
    case_sensitive: bool = true,
    /// When false, `*` will not match across `separator` and `**` is required
    /// to descend into subdirectories.
    cross_separator: bool = true,
    separator: u8 = '/',
};

/// Match `text` against `pattern` using the default options.
pub fn match(pattern: []const u8, text: []const u8) bool {
    return matchOptions(pattern, text, .{});
}

/// Match a path, where `*` stays within one component and `**` spans them.
pub fn matchPath(pattern: []const u8, text: []const u8) bool {
    return matchOptions(pattern, text, .{ .cross_separator = false });
}

pub fn matchOptions(pattern: []const u8, text: []const u8, options: Options) bool {
    return fxc.fx_text_glob_match(pattern.ptr, pattern.len, text.ptr, text.len, .{
        .case_sensitive = options.case_sensitive,
        .cross_separator = options.cross_separator,
        .separator = options.separator,
    });
}

// -------------------------------------------------------------------------
// Tests
// -------------------------------------------------------------------------

test "literals" {
    try testing.expect(match("cursor.png", "cursor.png"));
    try testing.expect(!match("cursor.png", "cursor.jpg"));
    try testing.expect(!match("cursor", "cursor.png"));
    try testing.expect(match("", ""));
    try testing.expect(!match("", "x"));
}

test "star" {
    try testing.expect(match("*.png", "cursor.png"));
    try testing.expect(match("*", "anything"));
    try testing.expect(match("*", ""));
    try testing.expect(match("cursor.*", "cursor.png"));
    try testing.expect(match("*cursor*", "ui_cursor_2x"));
    try testing.expect(!match("*.png", "cursor.jpg"));

    // A star may match nothing at all.
    try testing.expect(match("a*b", "ab"));
    try testing.expect(match("a*", "a"));
}

test "several stars backtrack correctly" {
    try testing.expect(match("*a*b*c*", "xxaxxbxxcxx"));
    try testing.expect(!match("*a*b*c*", "xxaxxcxxbxx"));
    try testing.expect(match("**", "anything"));
    try testing.expect(match("a**b", "aXXXb"));
}

test "question mark matches one codepoint" {
    try testing.expect(match("?", "a"));
    try testing.expect(match("?", "\u{00E9}")); // one character, two bytes
    try testing.expect(match("???", "abc"));
    try testing.expect(!match("?", ""));
    try testing.expect(!match("?", "ab"));
    try testing.expect(match("caf?", "caf\u{00E9}"));
}

test "character classes" {
    try testing.expect(match("[abc]", "b"));
    try testing.expect(!match("[abc]", "d"));
    try testing.expect(match("[a-z]", "q"));
    try testing.expect(!match("[a-z]", "Q"));
    try testing.expect(match("[0-9a-f]", "e"));
    try testing.expect(match("tile_[0-9][0-9].png", "tile_07.png"));
    try testing.expect(!match("tile_[0-9][0-9].png", "tile_7x.png"));
}

test "negated classes" {
    try testing.expect(match("[!abc]", "d"));
    try testing.expect(!match("[!abc]", "a"));
    try testing.expect(match("[^0-9]", "x"));
    try testing.expect(!match("[^0-9]", "5"));
}

test "class edge cases" {
    // A ']' straight after '[' is a literal.
    try testing.expect(match("[]]", "]"));
    // A '-' at the end of a class is a literal.
    try testing.expect(match("[a-]", "-"));
    try testing.expect(match("[a-]", "a"));
    // An unterminated '[' is a literal bracket.
    try testing.expect(match("[abc", "[abc"));
}

test "escaping" {
    try testing.expect(match("\\*", "*"));
    try testing.expect(!match("\\*", "star"));
    try testing.expect(match("\\?", "?"));
    try testing.expect(match("\\[a\\]", "[a]"));
    try testing.expect(match("[\\]]", "]"));
}

test "case insensitivity" {
    try testing.expect(matchOptions("*.PNG", "cursor.png", .{ .case_sensitive = false }));
    try testing.expect(matchOptions("[A-Z]*", "cursor", .{ .case_sensitive = false }));
    try testing.expect(!matchOptions("*.PNG", "cursor.png", .{}));
}

test "path mode keeps star inside one component" {
    try testing.expect(matchPath("textures/*.png", "textures/cursor.png"));
    try testing.expect(!matchPath("textures/*.png", "textures/ui/cursor.png"));
    try testing.expect(!matchPath("*.png", "ui/cursor.png"));

    // '?' will not eat a separator either.
    try testing.expect(!matchPath("a?b", "a/b"));
}

test "double star descends" {
    try testing.expect(matchPath("**/*.wav", "sounds/sfx/hit.wav"));
    try testing.expect(matchPath("**/*.wav", "sounds/hit.wav"));
    try testing.expect(matchPath("sounds/**", "sounds/sfx/hit.wav"));
    try testing.expect(matchPath("**", "a/b/c"));
    try testing.expect(!matchPath("**/*.wav", "sounds/sfx/hit.ogg"));
}

test "a nested star must be able to give ground to an outer one" {
    // The regression this covers: matching "ui" against "*.png" fails, and the
    // only way forward is for the preceding "**" to swallow another component.
    // Single-star backtracking cannot do that, which is why path mode splits
    // into components first.
    try testing.expect(matchPath("textures/**/*.png", "textures/ui/icons/close.png"));
    try testing.expect(matchPath("**/*.png", "a/b/c/d/e.png"));
    try testing.expect(!matchPath("textures/**/*.png", "textures/ui/icons/close.jpg"));
}

test "several double stars" {
    try testing.expect(matchPath("a/**/b/**/c", "a/x/y/b/z/c"));
    try testing.expect(matchPath("**/**/*.png", "a/b/c.png"));
    try testing.expect(!matchPath("a/**/b/**/c", "a/x/y/b/z/d"));
}

test "double star matches zero components" {
    try testing.expect(matchPath("a/**/c", "a/c"));
    try testing.expect(matchPath("**/a", "a"));
    try testing.expect(!matchPath("a/**/c", "a/b/d"));
}

test "path mode handles empty and separator-only input" {
    try testing.expect(matchPath("", ""));
    try testing.expect(!matchPath("", "a"));
    try testing.expect(!matchPath("a", ""));
    // Repeated and trailing separators are absorbed.
    try testing.expect(matchPath("a/b", "a//b/"));
    try testing.expect(matchPath("**", ""));
}

test "default mode lets star cross separators" {
    try testing.expect(match("textures/*.png", "textures/ui/cursor.png"));
    try testing.expect(match("*.png", "a/b/c.png"));
}

test "a pathological pattern still terminates" {
    // The classic exponential-backtracking case for a recursive matcher.
    const pattern = "*a*a*a*a*a*a*a*a*b";
    const text = &@as([64:0]u8, @splat('a'));
    try testing.expect(!match(pattern, text));
}

test "realistic asset filters" {
    try testing.expect(matchPath("textures/**/*.png", "textures/ui/icons/close.png"));
    try testing.expect(matchPath("*.[oa]", "libfoo.a"));
    try testing.expect(matchOptions(
        "Enemy_*",
        "enemy_goblin",
        .{ .case_sensitive = false },
    ));
    try testing.expect(!matchPath("textures/**/*.png", "sounds/ui/click.wav"));
}
