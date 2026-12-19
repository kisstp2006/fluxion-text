// SPDX-License-Identifier: MIT OR Apache-2.0

//! Word wrapping for on-screen text.
//!
//! The width budget is measured by a function you supply, because an engine
//! knows its own font. Return a glyph advance in pixels and you wrap to a text
//! box; return 1 per character and you wrap to a column count. `monospace`
//! is provided for the terminal-ish case, where East Asian characters occupy
//! two cells and combining marks occupy none.
//!
//! The iterator yields `View`s into the original text, so wrapping a string
//! costs no allocation at all.

const std = @import("std");
const native = @import("native.zig");
const fxc = native.c;
const testing = std.testing;

const View = @import("View.zig");
const utf8 = @import("utf8.zig");

/// Width of one codepoint, in whatever unit `Options.width` is expressed in.
pub const Measure = *const fn (codepoint: u21) u16;

/// Every codepoint counts as one, so `width` means "characters per line".
pub fn each(codepoint: u21) u16 {
    return fxc.fx_text_measure_each(null, codepoint);
}

/// Terminal-style widths: zero for combining marks, two for the East Asian
/// wide and fullwidth ranges, one for everything else.
///
/// This covers the ranges that matter in practice rather than the whole of
/// Unicode's East Asian Width table; if you need exactness, supply your own.
pub fn monospace(codepoint: u21) u16 {
    return fxc.fx_text_measure_monospace(null, codepoint);
}

/// A `Measure` as the C core takes one: `each` and `monospace` are its own
/// functions; any other goes through `trampoline`, the Zig function's
/// address carried as the context.
const Measurer = struct {
    function: fxc.fx_text_measure_fn,
    context: ?*anyopaque,
};

fn measurer(measure: Measure) Measurer {
    if (measure == &each) return .{ .function = &fxc.fx_text_measure_each, .context = null };
    if (measure == &monospace) return .{ .function = &fxc.fx_text_measure_monospace, .context = null };
    return .{ .function = &trampoline, .context = @ptrFromInt(@intFromPtr(measure)) };
}

fn trampoline(context: ?*anyopaque, codepoint: u32) callconv(.c) u16 {
    const measure: Measure = @ptrFromInt(@intFromPtr(context.?));
    return measure(@intCast(codepoint));
}

pub const Options = struct {
    /// Budget per line, in the same unit `measure` returns.
    width: usize,
    measure: Measure = each,
    /// Break a word that cannot fit on a line of its own. With this off, such
    /// a word overflows on a line by itself rather than being cut.
    break_long_words: bool = true,
};

/// Total width of `text`, by the same measure used for wrapping.
pub fn measureText(text: []const u8, measure: Measure) usize {
    const m = measurer(measure);
    return fxc.fx_text_measure_text(text.ptr, text.len, m.function, m.context);
}

/// Yields one line at a time, as a view into the original text.
///
/// Explicit newlines are always honoured, trailing spaces are trimmed off each
/// line, and the space a line was broken at is consumed rather than pushed onto
/// the next line.
pub const Iterator = struct {
    text: []const u8,
    index: usize,
    options: Options,

    pub fn next(self: *Iterator) ?View {
        var line: fxc.fx_text_span = undefined;
        const m = measurer(self.options.measure);
        if (!fxc.fx_text_wrap_next(self.text.ptr, self.text.len, &self.index, self.options.width, m.function, m.context, self.options.break_long_words, &line)) return null;
        return .init(native.sub(self.text, line));
    }

    pub fn reset(self: *Iterator) void {
        self.index = 0;
    }
};

pub fn iterator(text: []const u8, options: Options) Iterator {
    return .{ .text = text, .index = 0, .options = options };
}

/// Wrap into a newly allocated string with `\n` between lines.
pub fn alloc(allocator: std.mem.Allocator, text: []const u8, options: Options) ![]u8 {
    var out: std.ArrayList(u8) = .empty;
    defer out.deinit(allocator);

    var it = iterator(text, options);
    var first = true;
    while (it.next()) |line| {
        if (!first) try out.append(allocator, '\n');
        try out.appendSlice(allocator, line.bytes);
        first = false;
    }
    return out.toOwnedSlice(allocator);
}

// -------------------------------------------------------------------------
// Tests
// -------------------------------------------------------------------------

fn expectLines(expected: []const []const u8, text: []const u8, options: Options) !void {
    var it = iterator(text, options);
    for (expected) |want| {
        const line = it.next() orelse {
            std.debug.print("ran out of lines, wanted \"{s}\"\n", .{want});
            return error.TooFewLines;
        };
        try testing.expectEqualStrings(want, line.bytes);
    }
    if (it.next()) |extra| {
        std.debug.print("unexpected extra line \"{s}\"\n", .{extra.bytes});
        return error.TooManyLines;
    }
}

test "wraps at spaces" {
    try expectLines(
        &.{ "the quick", "brown fox" },
        "the quick brown fox",
        .{ .width = 10 },
    );
}

test "text that fits stays on one line" {
    try expectLines(&.{"short"}, "short", .{ .width = 40 });
}

test "empty input yields no lines" {
    try expectLines(&.{}, "", .{ .width = 10 });
}

test "explicit newlines are honoured" {
    try expectLines(
        &.{ "one", "two", "three" },
        "one\ntwo\nthree",
        .{ .width = 40 },
    );
}

test "blank lines survive" {
    try expectLines(
        &.{ "a", "", "b" },
        "a\n\nb",
        .{ .width = 40 },
    );
}

test "trailing spaces are trimmed from each line" {
    try expectLines(
        &.{ "aaa", "bbb" },
        "aaa   bbb",
        .{ .width = 4 },
    );
}

test "runs of spaces collapse at a break" {
    try expectLines(
        &.{ "aaa", "bbb" },
        "aaa     bbb",
        .{ .width = 5 },
    );
}

test "long words are broken when asked" {
    try expectLines(
        &.{ "abcde", "fghij", "klm" },
        "abcdefghijklm",
        .{ .width = 5, .break_long_words = true },
    );
}

test "long words overflow when breaking is off" {
    try expectLines(
        &.{ "abcdefghijklm", "next" },
        "abcdefghijklm next",
        .{ .width = 5, .break_long_words = false },
    );
}

test "a long word after a short one starts its own line" {
    try expectLines(
        &.{ "hi", "abcde", "fgh" },
        "hi abcdefgh",
        .{ .width = 5 },
    );
}

test "breaking a long word respects codepoint boundaries" {
    // Six 2-byte characters; a byte-based break would split one in half.
    const text = "\u{00E9}\u{00E9}\u{00E9}\u{00E9}\u{00E9}\u{00E9}";
    var it = iterator(text, .{ .width = 2, .break_long_words = true });
    while (it.next()) |line| {
        try testing.expect(line.isValidUtf8());
        try testing.expectEqual(@as(usize, 2), try line.codepointLen());
    }
}

test "measure controls the unit" {
    // With `each`, width is a character count.
    try testing.expectEqual(@as(usize, 3), measureText("abc", each));
    // With `monospace`, CJK characters take two cells.
    try testing.expectEqual(@as(usize, 4), measureText("\u{6F22}\u{5B57}", monospace));
    // Combining marks take none.
    try testing.expectEqual(@as(usize, 1), measureText("e\u{0301}", monospace));
}

test "wraps by display width, not character count" {
    // Four CJK characters at two cells each will not fit a width of 6.
    const text = "\u{6F22}\u{5B57} \u{6F22}\u{5B57}";
    try expectLines(
        &.{ "\u{6F22}\u{5B57}", "\u{6F22}\u{5B57}" },
        text,
        .{ .width = 5, .measure = monospace },
    );
}

test "a proportional measure wraps by pixel budget" {
    // A stand-in for font metrics: 'i' is narrow, 'W' is wide.
    const S = struct {
        fn advance(codepoint: u21) u16 {
            return switch (codepoint) {
                'i', 'l', ' ' => 4,
                'W', 'M' => 20,
                else => 10,
            };
        }
    };
    // "Wi" is 24px, "ill" 12px; a 30px box fits "Wi" but not "Wi ill".
    try expectLines(
        &.{ "Wi", "ill" },
        "Wi ill",
        .{ .width = 30, .measure = S.advance },
    );
}

test "alloc joins with newlines" {
    const wrapped = try alloc(
        testing.allocator,
        "the quick brown fox jumps",
        .{ .width = 10 },
    );
    defer testing.allocator.free(wrapped);
    try testing.expectEqualStrings("the quick\nbrown fox\njumps", wrapped);
}

test "lines are views into the original text" {
    const text = "alpha beta";
    var it = iterator(text, .{ .width = 5 });
    const first = it.next().?;
    // Same backing memory, not a copy.
    try testing.expectEqual(text.ptr, first.bytes.ptr);
}

test "a paragraph round-trips through wrapping" {
    const text = "Fluxion Text is a UTF-8 string toolkit for Zig.";
    const wrapped = try alloc(testing.allocator, text, .{ .width = 12 });
    defer testing.allocator.free(wrapped);

    var it = View.init(wrapped).lines();
    while (it.next()) |line| {
        try testing.expect(measureText(line.bytes, each) <= 12);
    }
    // No words were lost or invented.
    var original_words = View.init(text).words();
    var wrapped_words = View.init(wrapped).words();
    while (original_words.next()) |want| {
        try testing.expectEqualStrings(want.bytes, wrapped_words.next().?.bytes);
    }
    try testing.expectEqual(@as(?View, null), wrapped_words.next());
}
