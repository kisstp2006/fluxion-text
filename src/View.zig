// SPDX-License-Identifier: MIT OR Apache-2.0

//! An immutable, non-owning window onto UTF-8 text.
//!
//! `View` is a `[]const u8` with a vocabulary attached. It never allocates and
//! never copies: every slicing, trimming and splitting operation hands back
//! another `View` into the *same* backing bytes. That makes it cheap to pass
//! around, and it makes lifetime your responsibility - a `View` is only valid
//! for as long as the memory it points at.
//!
//! Byte offsets, not codepoint offsets, are used throughout. Use `codepoints`
//! or `truncateBytes` when you need to respect UTF-8 boundaries.

const std = @import("std");
const native = @import("native.zig");
const fxc = native.c;
const mem = std.mem;
const ascii = std.ascii;
const testing = std.testing;

const utf8 = @import("utf8.zig");

const View = @This();

bytes: []const u8,

/// The default ASCII whitespace set used by `trim` and friends.
pub const whitespace = " \t\r\n\x0B\x0C";

/// A view over nothing.
pub const empty: View = .{ .bytes = "" };

/// The two halves produced by `splitOnce` / `splitLastOnce`.
pub const Pair = struct {
    before: View,
    after: View,
};

pub fn init(bytes: []const u8) View {
    return .{ .bytes = bytes };
}

// -------------------------------------------------------------------------
// Basics
// -------------------------------------------------------------------------

/// Length in bytes. For a count of characters, use `codepointLen`.
pub fn len(self: View) usize {
    return self.bytes.len;
}

pub fn isEmpty(self: View) bool {
    return self.bytes.len == 0;
}

pub fn at(self: View, index: usize) ?u8 {
    if (index >= self.bytes.len) return null;
    return self.bytes[index];
}

pub fn first(self: View) ?u8 {
    return if (self.bytes.len == 0) null else self.bytes[0];
}

pub fn last(self: View) ?u8 {
    return if (self.bytes.len == 0) null else self.bytes[self.bytes.len - 1];
}

/// Byte range `[start, end)`. Asserts the range is within bounds.
pub fn slice(self: View, start: usize, end: usize) View {
    std.debug.assert(start <= end and end <= self.bytes.len);
    return .{ .bytes = self.bytes[start..end] };
}

pub fn sliceFrom(self: View, start: usize) View {
    return self.slice(start, self.bytes.len);
}

pub fn sliceTo(self: View, end: usize) View {
    return self.slice(0, end);
}

// -------------------------------------------------------------------------
// Comparison
// -------------------------------------------------------------------------

pub fn eql(self: View, other: View) bool {
    return fxc.fx_text_eql(self.bytes.ptr, self.bytes.len, other.bytes.ptr, other.bytes.len);
}

/// Byte-for-byte equality against a raw slice, so callers can skip `init`.
pub fn eqlBytes(self: View, other: []const u8) bool {
    return fxc.fx_text_eql(self.bytes.ptr, self.bytes.len, other.ptr, other.len);
}

/// ASCII-only case folding. Does not handle non-ASCII case pairs.
pub fn eqlIgnoreCase(self: View, other: View) bool {
    return fxc.fx_text_eql_ignore_case(self.bytes.ptr, self.bytes.len, other.bytes.ptr, other.bytes.len);
}

pub fn order(self: View, other: View) std.math.Order {
    return native.order(fxc.fx_text_order(self.bytes.ptr, self.bytes.len, other.bytes.ptr, other.bytes.len));
}

pub fn lessThan(self: View, other: View) bool {
    return fxc.fx_text_order(self.bytes.ptr, self.bytes.len, other.bytes.ptr, other.bytes.len) < 0;
}

/// A stable 64-bit hash of the contents.
pub fn hash(self: View) u64 {
    return fxc.fx_text_wyhash(0, self.bytes.ptr, self.bytes.len);
}

// -------------------------------------------------------------------------
// Searching
// -------------------------------------------------------------------------

pub fn startsWith(self: View, prefix: []const u8) bool {
    return fxc.fx_text_starts_with(self.bytes.ptr, self.bytes.len, prefix.ptr, prefix.len);
}

pub fn endsWith(self: View, suffix: []const u8) bool {
    return fxc.fx_text_ends_with(self.bytes.ptr, self.bytes.len, suffix.ptr, suffix.len);
}

pub fn startsWithIgnoreCase(self: View, prefix: []const u8) bool {
    return fxc.fx_text_starts_with_ignore_case(self.bytes.ptr, self.bytes.len, prefix.ptr, prefix.len);
}

pub fn endsWithIgnoreCase(self: View, suffix: []const u8) bool {
    return fxc.fx_text_ends_with_ignore_case(self.bytes.ptr, self.bytes.len, suffix.ptr, suffix.len);
}

pub fn contains(self: View, needle: []const u8) bool {
    return self.indexOf(needle) != null;
}

pub fn containsScalar(self: View, byte: u8) bool {
    return self.indexOfScalar(byte) != null;
}

pub fn indexOf(self: View, needle: []const u8) ?usize {
    return self.indexOfPos(0, needle);
}

pub fn indexOfPos(self: View, start: usize, needle: []const u8) ?usize {
    var pos: usize = undefined;
    return native.found(fxc.fx_text_find_pos(self.bytes.ptr, self.bytes.len, start, needle.ptr, needle.len, &pos), pos);
}

pub fn lastIndexOf(self: View, needle: []const u8) ?usize {
    var pos: usize = undefined;
    return native.found(fxc.fx_text_find_last(self.bytes.ptr, self.bytes.len, needle.ptr, needle.len, &pos), pos);
}

pub fn indexOfScalar(self: View, byte: u8) ?usize {
    var pos: usize = undefined;
    return native.found(fxc.fx_text_find_scalar_pos(self.bytes.ptr, self.bytes.len, 0, byte, &pos), pos);
}

pub fn lastIndexOfScalar(self: View, byte: u8) ?usize {
    var pos: usize = undefined;
    return native.found(fxc.fx_text_find_scalar_last(self.bytes.ptr, self.bytes.len, byte, &pos), pos);
}

/// Offset of the first byte that appears in `set`.
pub fn indexOfAny(self: View, set: []const u8) ?usize {
    var pos: usize = undefined;
    return native.found(fxc.fx_text_find_any_pos(self.bytes.ptr, self.bytes.len, 0, set.ptr, set.len, &pos), pos);
}

/// Offset of the first byte that does *not* appear in `set`.
pub fn indexOfNone(self: View, set: []const u8) ?usize {
    var pos: usize = undefined;
    return native.found(fxc.fx_text_find_none(self.bytes.ptr, self.bytes.len, set.ptr, set.len, &pos), pos);
}

/// Number of non-overlapping occurrences of `needle`.
pub fn count(self: View, needle: []const u8) usize {
    return fxc.fx_text_count(self.bytes.ptr, self.bytes.len, needle.ptr, needle.len);
}

// -------------------------------------------------------------------------
// Trimming
// -------------------------------------------------------------------------

pub fn trim(self: View) View {
    return .{ .bytes = native.sub(self.bytes, fxc.fx_text_trim_whitespace(self.bytes.ptr, self.bytes.len, true, true)) };
}

pub fn trimStart(self: View) View {
    return .{ .bytes = native.sub(self.bytes, fxc.fx_text_trim_whitespace(self.bytes.ptr, self.bytes.len, true, false)) };
}

pub fn trimEnd(self: View) View {
    return .{ .bytes = native.sub(self.bytes, fxc.fx_text_trim_whitespace(self.bytes.ptr, self.bytes.len, false, true)) };
}

pub fn trimChars(self: View, set: []const u8) View {
    return .{ .bytes = native.sub(self.bytes, fxc.fx_text_trim(self.bytes.ptr, self.bytes.len, set.ptr, set.len)) };
}

pub fn trimStartChars(self: View, set: []const u8) View {
    return .{ .bytes = native.sub(self.bytes, fxc.fx_text_trim_start(self.bytes.ptr, self.bytes.len, set.ptr, set.len)) };
}

pub fn trimEndChars(self: View, set: []const u8) View {
    return .{ .bytes = native.sub(self.bytes, fxc.fx_text_trim_end(self.bytes.ptr, self.bytes.len, set.ptr, set.len)) };
}

/// Drop one trailing line terminator, if present. Handles both "\n" and "\r\n".
pub fn chomp(self: View) View {
    return .{ .bytes = self.bytes[0..fxc.fx_text_chomp(self.bytes.ptr, self.bytes.len)] };
}

/// The remainder after `prefix`, or null if it is not there.
pub fn stripPrefix(self: View, prefix: []const u8) ?View {
    if (!self.startsWith(prefix)) return null;
    return .{ .bytes = self.bytes[prefix.len..] };
}

/// The remainder before `suffix`, or null if it is not there.
pub fn stripSuffix(self: View, suffix: []const u8) ?View {
    if (!self.endsWith(suffix)) return null;
    return .{ .bytes = self.bytes[0 .. self.bytes.len - suffix.len] };
}

// -------------------------------------------------------------------------
// Splitting
// -------------------------------------------------------------------------

fn delimiterKind(comptime delimiter_type: mem.DelimiterType) c_uint {
    return switch (delimiter_type) {
        .sequence => fxc.FX_TEXT_DELIM_SEQUENCE,
        .any => fxc.FX_TEXT_DELIM_ANY,
        .scalar => fxc.FX_TEXT_DELIM_SCALAR,
    };
}

/// The pieces between delimiters, empty ones included, as `std.mem`'s split
/// gives them; the C core does the finding. A scalar delimiter is kept in
/// the iterator itself, so the iterator can be copied.
pub fn SplitIterator(comptime delimiter_type: mem.DelimiterType) type {
    return struct {
        bytes: []const u8,
        delimiter: []const u8 = "",
        scalar: [1]u8 = .{0},
        index: usize = 0,
        ended: bool = false,

        const Self = @This();
        const kind = delimiterKind(delimiter_type);

        fn delim(self: *const Self) []const u8 {
            return if (delimiter_type == .scalar) &self.scalar else self.delimiter;
        }

        pub fn next(self: *Self) ?View {
            var piece: fxc.fx_text_span = undefined;
            const d = self.delim();
            if (!fxc.fx_text_split_next(kind, self.bytes.ptr, self.bytes.len, d.ptr, d.len, &self.index, &self.ended, &piece)) return null;
            return .{ .bytes = native.sub(self.bytes, piece) };
        }

        pub fn peek(self: *Self) ?View {
            var piece: fxc.fx_text_span = undefined;
            const d = self.delim();
            if (!fxc.fx_text_split_peek(kind, self.bytes.ptr, self.bytes.len, d.ptr, d.len, self.index, self.ended, &piece)) return null;
            return .{ .bytes = native.sub(self.bytes, piece) };
        }

        pub fn rest(self: Self) View {
            return .{ .bytes = if (self.ended) self.bytes[self.bytes.len..] else self.bytes[self.index..] };
        }

        pub fn reset(self: *Self) void {
            self.index = 0;
            self.ended = false;
        }
    };
}

/// The pieces between runs of delimiters, none of them empty.
pub fn TokenIterator(comptime delimiter_type: mem.DelimiterType) type {
    return struct {
        bytes: []const u8,
        delimiter: []const u8 = "",
        scalar: [1]u8 = .{0},
        index: usize = 0,
        /// Set by `words`: the delimiters are `whitespace`, found without the set.
        whitespace: bool = false,

        const Self = @This();
        const kind = delimiterKind(delimiter_type);

        fn kindNow(self: *const Self) c_uint {
            return if (self.whitespace) fxc.FX_TEXT_DELIM_WHITESPACE else kind;
        }

        fn delim(self: *const Self) []const u8 {
            return if (delimiter_type == .scalar) &self.scalar else self.delimiter;
        }

        pub fn next(self: *Self) ?View {
            var piece: fxc.fx_text_span = undefined;
            const d = self.delim();
            if (!fxc.fx_text_token_next(self.kindNow(), self.bytes.ptr, self.bytes.len, d.ptr, d.len, &self.index, &piece)) return null;
            return .{ .bytes = native.sub(self.bytes, piece) };
        }

        pub fn peek(self: *Self) ?View {
            var piece: fxc.fx_text_span = undefined;
            const d = self.delim();
            if (!fxc.fx_text_token_peek(self.kindNow(), self.bytes.ptr, self.bytes.len, d.ptr, d.len, &self.index, &piece)) return null;
            return .{ .bytes = native.sub(self.bytes, piece) };
        }

        pub fn rest(self: Self) View {
            const d = self.delim();
            return .{ .bytes = self.bytes[fxc.fx_text_token_skip(self.kindNow(), self.bytes.ptr, self.bytes.len, d.ptr, d.len, self.index)..] };
        }

        pub fn reset(self: *Self) void {
            self.index = 0;
        }
    };
}

/// Split on every occurrence of the full sequence `delimiter`.
/// Empty pieces are preserved: `"a,,b".split(",")` yields "a", "", "b".
pub fn split(self: View, delimiter: []const u8) SplitIterator(.sequence) {
    return .{ .bytes = self.bytes, .delimiter = delimiter };
}

pub fn splitScalar(self: View, delimiter: u8) SplitIterator(.scalar) {
    return .{ .bytes = self.bytes, .scalar = .{delimiter} };
}

/// Split on any single byte drawn from `delimiters`.
pub fn splitAny(self: View, delimiters: []const u8) SplitIterator(.any) {
    return .{ .bytes = self.bytes, .delimiter = delimiters };
}

/// Like `splitAny`, but empty pieces are skipped.
pub fn tokenizeAny(self: View, delimiters: []const u8) TokenIterator(.any) {
    return .{ .bytes = self.bytes, .delimiter = delimiters };
}

pub fn tokenizeScalar(self: View, delimiter: u8) TokenIterator(.scalar) {
    return .{ .bytes = self.bytes, .scalar = .{delimiter} };
}

/// Split into whitespace-separated words, skipping runs of whitespace.
pub fn words(self: View) TokenIterator(.any) {
    return .{ .bytes = self.bytes, .delimiter = whitespace, .whitespace = true };
}

/// Split at the first `delimiter`. Null when the delimiter is absent, which
/// lets you distinguish "no separator" from "empty right-hand side".
pub fn splitOnce(self: View, delimiter: []const u8) ?Pair {
    const i = self.indexOf(delimiter) orelse return null;
    return .{
        .before = .{ .bytes = self.bytes[0..i] },
        .after = .{ .bytes = self.bytes[i + delimiter.len ..] },
    };
}

/// Split at the last `delimiter`.
pub fn splitLastOnce(self: View, delimiter: []const u8) ?Pair {
    const i = self.lastIndexOf(delimiter) orelse return null;
    return .{
        .before = .{ .bytes = self.bytes[0..i] },
        .after = .{ .bytes = self.bytes[i + delimiter.len ..] },
    };
}

/// Iterate lines, accepting "\n" and "\r\n" and not yielding a phantom empty
/// line for input that ends with a terminator.
pub const LineIterator = struct {
    bytes: []const u8,
    index: usize = 0,

    pub fn next(self: *LineIterator) ?View {
        var line: fxc.fx_text_span = undefined;
        if (!fxc.fx_text_line_next(self.bytes.ptr, self.bytes.len, &self.index, &line)) return null;
        return .{ .bytes = native.sub(self.bytes, line) };
    }

    pub fn reset(self: *LineIterator) void {
        self.index = 0;
    }
};

pub fn lines(self: View) LineIterator {
    return .{ .bytes = self.bytes };
}

// -------------------------------------------------------------------------
// UTF-8
// -------------------------------------------------------------------------

pub fn codepoints(self: View) utf8.Iterator {
    return .init(self.bytes);
}

pub fn codepointLen(self: View) utf8.DecodeError!usize {
    return utf8.countCodepoints(self.bytes);
}

pub fn isValidUtf8(self: View) bool {
    return utf8.validate(self.bytes);
}

/// Shorten to at most `max_bytes`, backing off to the nearest codepoint
/// boundary so the result is never a half-encoded character.
pub fn truncateBytes(self: View, max_bytes: usize) View {
    if (self.bytes.len <= max_bytes) return self;
    return .{ .bytes = self.bytes[0..utf8.floorBoundary(self.bytes, max_bytes)] };
}

/// Codepoint range `[start, end)`. Null when the range runs past the end.
pub fn sliceCodepoints(self: View, start: usize, end: usize) utf8.DecodeError!?View {
    std.debug.assert(start <= end);
    const from = try utf8.byteIndexOfCodepoint(self.bytes, start) orelse return null;
    const to = try utf8.byteIndexOfCodepoint(self.bytes, end) orelse return null;
    return .{ .bytes = self.bytes[from..to] };
}

// -------------------------------------------------------------------------
// Escaping the view
// -------------------------------------------------------------------------

/// Copy the contents into freshly allocated memory owned by the caller.
pub fn toOwned(self: View, allocator: std.mem.Allocator) ![]u8 {
    return allocator.dupe(u8, self.bytes);
}

/// Like `toOwned`, but NUL-terminated for C interop.
pub fn toOwnedZ(self: View, allocator: std.mem.Allocator) ![:0]u8 {
    return allocator.dupeSentinel(u8, self.bytes, 0);
}

/// Print with `{f}`.
pub fn format(self: View, w: *std.Io.Writer) std.Io.Writer.Error!void {
    try w.writeAll(self.bytes);
}

// -------------------------------------------------------------------------
// Tests
// -------------------------------------------------------------------------

test "basics" {
    const v: View = .init("hello");
    try testing.expectEqual(@as(usize, 5), v.len());
    try testing.expect(!v.isEmpty());
    try testing.expect(View.empty.isEmpty());
    try testing.expectEqual(@as(?u8, 'h'), v.first());
    try testing.expectEqual(@as(?u8, 'o'), v.last());
    try testing.expectEqual(@as(?u8, 'e'), v.at(1));
    try testing.expectEqual(@as(?u8, null), v.at(5));
    try testing.expectEqualStrings("ell", v.slice(1, 4).bytes);
    try testing.expectEqualStrings("llo", v.sliceFrom(2).bytes);
    try testing.expectEqualStrings("he", v.sliceTo(2).bytes);
}

test "comparison" {
    const a: View = .init("Apple");
    try testing.expect(a.eqlBytes("Apple"));
    try testing.expect(!a.eqlBytes("apple"));
    try testing.expect(a.eqlIgnoreCase(.init("aPPLe")));
    try testing.expectEqual(std.math.Order.lt, a.order(.init("Banana")));
    try testing.expect(a.lessThan(.init("Banana")));
    try testing.expectEqual(a.hash(), View.init("Apple").hash());
}

test "searching" {
    const v: View = .init("the quick brown fox");
    try testing.expect(v.startsWith("the"));
    try testing.expect(v.endsWith("fox"));
    try testing.expect(v.startsWithIgnoreCase("THE"));
    try testing.expect(v.endsWithIgnoreCase("FOX"));
    try testing.expect(v.contains("quick"));
    try testing.expect(!v.contains("slow"));
    try testing.expect(v.containsScalar('q'));

    try testing.expectEqual(@as(?usize, 4), v.indexOf("quick"));
    try testing.expectEqual(@as(?usize, null), v.indexOf("slow"));
    try testing.expectEqual(@as(?usize, 17), v.lastIndexOf("o"));
    try testing.expectEqual(@as(?usize, 12), v.indexOfPos(5, "o"));
    try testing.expectEqual(@as(?usize, 3), v.indexOfScalar(' '));
    try testing.expectEqual(@as(?usize, 15), v.lastIndexOfScalar(' '));
    try testing.expectEqual(@as(?usize, 2), v.indexOfAny("xe"));
    try testing.expectEqual(@as(?usize, 3), v.indexOfNone("the"));
    try testing.expectEqual(@as(usize, 3), v.count(" "));
}

test "trimming" {
    try testing.expectEqualStrings("hi", View.init("  hi \n").trim().bytes);
    try testing.expectEqualStrings("hi \n", View.init("  hi \n").trimStart().bytes);
    try testing.expectEqualStrings("  hi", View.init("  hi \n").trimEnd().bytes);
    try testing.expectEqualStrings("hi", View.init("xxhixx").trimChars("x").bytes);
    try testing.expectEqualStrings("hixx", View.init("xxhixx").trimStartChars("x").bytes);
    try testing.expectEqualStrings("xxhi", View.init("xxhixx").trimEndChars("x").bytes);

    try testing.expectEqualStrings("a", View.init("a\r\n").chomp().bytes);
    try testing.expectEqualStrings("a", View.init("a\n").chomp().bytes);
    try testing.expectEqualStrings("a", View.init("a").chomp().bytes);
}

test "strip prefix and suffix" {
    const v: View = .init("prefix-body-suffix");
    try testing.expectEqualStrings("body-suffix", v.stripPrefix("prefix-").?.bytes);
    try testing.expectEqualStrings("prefix-body", v.stripSuffix("-suffix").?.bytes);
    try testing.expectEqual(@as(?View, null), v.stripPrefix("nope"));
    try testing.expectEqual(@as(?View, null), v.stripSuffix("nope"));
}

test "split preserves empty pieces" {
    var it = View.init("a,,b").splitScalar(',');
    try testing.expectEqualStrings("a", it.next().?.bytes);
    try testing.expectEqualStrings("", it.next().?.bytes);
    try testing.expectEqualStrings("b", it.next().?.bytes);
    try testing.expectEqual(@as(?View, null), it.next());
}

test "split on a sequence" {
    var it = View.init("a::b::c").split("::");
    try testing.expectEqualStrings("a", it.next().?.bytes);
    try testing.expectEqualStrings("b", it.peek().?.bytes);
    try testing.expectEqualStrings("b", it.next().?.bytes);
    try testing.expectEqualStrings("c", it.rest().bytes);
}

test "tokenize skips empty pieces" {
    var it = View.init("  a  b  ").words();
    try testing.expectEqualStrings("a", it.next().?.bytes);
    try testing.expectEqualStrings("b", it.next().?.bytes);
    try testing.expectEqual(@as(?View, null), it.next());
}

test "splitOnce distinguishes missing from empty" {
    const p = View.init("key=value=extra").splitOnce("=").?;
    try testing.expectEqualStrings("key", p.before.bytes);
    try testing.expectEqualStrings("value=extra", p.after.bytes);

    const q = View.init("key=value=extra").splitLastOnce("=").?;
    try testing.expectEqualStrings("key=value", q.before.bytes);
    try testing.expectEqualStrings("extra", q.after.bytes);

    const r = View.init("key=").splitOnce("=").?;
    try testing.expectEqualStrings("", r.after.bytes);
    try testing.expectEqual(@as(?Pair, null), View.init("key").splitOnce("="));
}

test "lines handles CRLF and no trailing newline" {
    var it = View.init("one\r\ntwo\nthree").lines();
    try testing.expectEqualStrings("one", it.next().?.bytes);
    try testing.expectEqualStrings("two", it.next().?.bytes);
    try testing.expectEqualStrings("three", it.next().?.bytes);
    try testing.expectEqual(@as(?View, null), it.next());

    var trailing = View.init("one\n").lines();
    try testing.expectEqualStrings("one", trailing.next().?.bytes);
    try testing.expectEqual(@as(?View, null), trailing.next());

    var blank = View.init("a\n\nb").lines();
    try testing.expectEqualStrings("a", blank.next().?.bytes);
    try testing.expectEqualStrings("", blank.next().?.bytes);
    try testing.expectEqualStrings("b", blank.next().?.bytes);
}

test "utf8 aware operations" {
    const v: View = .init("a\u{00E9}\u{6F22}");
    try testing.expectEqual(@as(usize, 6), v.len());
    try testing.expectEqual(@as(usize, 3), try v.codepointLen());
    try testing.expect(v.isValidUtf8());

    // A naive v.sliceTo(2) would cut the 2-byte 'e-acute' in half.
    try testing.expectEqualStrings("a", v.truncateBytes(2).bytes);
    try testing.expectEqualStrings("a\u{00E9}", v.truncateBytes(3).bytes);
    try testing.expectEqualStrings("a\u{00E9}\u{6F22}", v.truncateBytes(99).bytes);

    try testing.expectEqualStrings("\u{00E9}", (try v.sliceCodepoints(1, 2)).?.bytes);
    try testing.expectEqual(@as(?View, null), try v.sliceCodepoints(1, 9));

    var it = v.codepoints();
    try testing.expectEqual(@as(u21, 'a'), (try it.next()).?.codepoint);
}

test "toOwned and format" {
    const v: View = .init("copy me");
    const owned = try v.toOwned(testing.allocator);
    defer testing.allocator.free(owned);
    try testing.expectEqualStrings("copy me", owned);

    const ownedZ = try v.toOwnedZ(testing.allocator);
    defer testing.allocator.free(ownedZ);
    try testing.expectEqual(@as(u8, 0), ownedZ[ownedZ.len]);

    try testing.expectFmt("[copy me]", "[{f}]", .{v});
}
