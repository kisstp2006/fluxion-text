// SPDX-License-Identifier: MIT OR Apache-2.0

//! Number parsing for text that has other things in it.
//!
//! `std.fmt.parseInt` answers "is this whole slice a number?". When you are
//! walking a document you usually need the other question: "how much of what
//! comes next is a number?". Every routine here comes in two flavours:
//!
//!   * `scanX`  - reads a prefix and reports how many bytes it consumed.
//!   * `parseX` - requires the entire slice to be consumed.
//!
//! `Parser` is built on the `scan` family; `parse` is what you want for a
//! standalone string such as a config value.

const std = @import("std");
const native = @import("native.zig");
const fxc = native.c;
const testing = std.testing;

pub const ParseError = error{
    /// There was nothing that could start a number.
    NoDigits,
    /// A number was read, but bytes were left over (the `parse` family only).
    TrailingBytes,
    /// The value does not fit in the requested type.
    Overflow,
    /// A separator was in an illegal position, or a sign was not allowed here.
    InvalidCharacter,
};

fn parseStatus(status: c_uint) ParseError!void {
    return switch (status) {
        fxc.FX_TEXT_OK => {},
        fxc.FX_TEXT_NO_DIGITS => error.NoDigits,
        fxc.FX_TEXT_OVERFLOW => error.Overflow,
        fxc.FX_TEXT_TRAILING_BYTES => error.TrailingBytes,
        else => error.InvalidCharacter,
    };
}

pub const Base = enum(u8) {
    binary = 2,
    octal = 8,
    decimal = 10,
    hexadecimal = 16,

    pub fn radix(self: Base) u8 {
        return @backingInt(self);
    }

    /// The two-character literal prefix for this base, if it has one.
    pub fn prefix(self: Base) ?[]const u8 {
        return switch (self) {
            .binary => "0b",
            .octal => "0o",
            .hexadecimal => "0x",
            .decimal => null,
        };
    }
};

pub const IntOptions = struct {
    /// `null` detects the base from a `0x` / `0o` / `0b` prefix and otherwise
    /// assumes decimal. A concrete base still accepts its own prefix.
    base: ?Base = null,
    /// Whether a leading `+` or `-` may appear.
    allow_sign: bool = true,
    /// Whether `_` may appear between digits, as in `1_000_000`.
    allow_underscores: bool = true,
};

/// A value together with the number of input bytes it came from.
pub fn Scanned(comptime T: type) type {
    return struct {
        value: T,
        len: usize,
    };
}

/// Numeric value of an ASCII digit in any base up to 36, or null.
pub fn digitValue(c: u8) ?u8 {
    const v = fxc.fx_text_digit_value(c);
    return if (v < 0) null else @intCast(v);
}

// -------------------------------------------------------------------------
// Integers
// -------------------------------------------------------------------------

/// Read an integer from the front of `bytes`.
///
/// A base prefix that is not followed by a valid digit is not an error: `"0x"`
/// scans as the single digit `0`, leaving `"x"` for the caller. This keeps the
/// scanner usable on inputs like `0xZ` where `0` really is the number.
pub fn scanInt(comptime T: type, bytes: []const u8, options: IntOptions) ParseError!Scanned(T) {
    const info = @typeInfo(T).int;
    if (info.bits > fxc.FX_TEXT_WIDE_BITS) @compileError("fluxion-text: scanInt reads integers of up to 128 bits, and " ++ @typeName(T) ++ " is wider");
    const c_options: fxc.fx_text_int_options = .{
        .base = if (options.base) |b| b.radix() else 0,
        .allow_sign = options.allow_sign,
        .allow_underscores = options.allow_underscores,
    };
    const signed = info.signedness == .signed;
    var len: usize = undefined;
    // Up to 64 bits in 64-bit arithmetic; only a wider type pays for 128.
    if (info.bits <= 64) {
        var raw: u64 = undefined;
        try parseStatus(fxc.fx_text_scan_int(bytes.ptr, bytes.len, info.bits, signed, c_options, &raw, &len));
        const value: T = if (signed) @intCast(@as(i64, @bitCast(raw))) else @intCast(raw);
        return .{ .value = value, .len = len };
    }
    var raw: fxc.fx_text_uwide = undefined;
    try parseStatus(fxc.fx_text_scan_int_wide(bytes.ptr, bytes.len, info.bits, signed, c_options, &raw, &len));
    const Wide = @Int(if (signed) .signed else .unsigned, fxc.FX_TEXT_WIDE_BITS);
    const value: T = @intCast(@as(Wide, @bitCast(raw)));
    return .{ .value = value, .len = len };
}

/// Parse `bytes` in full as an integer.
pub fn parseInt(comptime T: type, bytes: []const u8, options: IntOptions) ParseError!T {
    const scanned = try scanInt(T, bytes, options);
    if (scanned.len != bytes.len) return error.TrailingBytes;
    return scanned.value;
}

// -------------------------------------------------------------------------
// Floats
// -------------------------------------------------------------------------

pub const FloatOptions = struct {
    allow_sign: bool = true,
    allow_underscores: bool = true,
    /// Whether `inf`, `infinity` and `nan` are recognised (case-insensitive).
    allow_special: bool = true,
};

/// Read a decimal floating point number from the front of `bytes`.
///
/// Accepts `[+-] digits [. digits] [eE [+-] digits]` plus, when enabled, the
/// special forms `inf`, `infinity` and `nan`. Hexadecimal float literals are
/// not scanned.
pub fn scanFloat(comptime T: type, bytes: []const u8, options: FloatOptions) ParseError!Scanned(T) {
    var len: usize = undefined;
    try parseStatus(fxc.fx_text_scan_float_text(bytes.ptr, bytes.len, .{
        .allow_sign = options.allow_sign,
        .allow_underscores = options.allow_underscores,
        .allow_special = options.allow_special,
    }, &len));
    // Digits to the nearest float is std.fmt.parseFloat's: correctly rounded,
    // which a C library's strtod is not everywhere.
    const value = std.fmt.parseFloat(T, bytes[0..len]) catch return error.InvalidCharacter;
    return .{ .value = value, .len = len };
}

/// Parse `bytes` in full as a float.
pub fn parseFloat(comptime T: type, bytes: []const u8, options: FloatOptions) ParseError!T {
    const scanned = try scanFloat(T, bytes, options);
    if (scanned.len != bytes.len) return error.TrailingBytes;
    return scanned.value;
}

// -------------------------------------------------------------------------
// Booleans
// -------------------------------------------------------------------------

/// Read `true` or `false` (case-insensitive) from the front of `bytes`.
pub fn scanBool(bytes: []const u8) ?Scanned(bool) {
    var value: bool = undefined;
    var len: usize = undefined;
    if (!fxc.fx_text_scan_bool(bytes.ptr, bytes.len, &value, &len)) return null;
    return .{ .value = value, .len = len };
}

pub fn parseBool(bytes: []const u8) ?bool {
    const scanned = scanBool(bytes) orelse return null;
    if (scanned.len != bytes.len) return null;
    return scanned.value;
}

// -------------------------------------------------------------------------
// Tests
// -------------------------------------------------------------------------

test "scanInt reports how far it got" {
    const r = try scanInt(u32, "123abc", .{});
    try testing.expectEqual(@as(u32, 123), r.value);
    try testing.expectEqual(@as(usize, 3), r.len);

    const none = scanInt(u32, "abc", .{});
    try testing.expectError(error.NoDigits, none);
}

test "parseInt requires the whole slice" {
    try testing.expectEqual(@as(u32, 123), try parseInt(u32, "123", .{}));
    try testing.expectError(error.TrailingBytes, parseInt(u32, "123abc", .{}));
}

test "signs" {
    try testing.expectEqual(@as(i32, -42), try parseInt(i32, "-42", .{}));
    try testing.expectEqual(@as(i32, 42), try parseInt(i32, "+42", .{}));
    try testing.expectError(error.InvalidCharacter, parseInt(u32, "-42", .{}));
    try testing.expectError(error.InvalidCharacter, parseInt(i32, "-42", .{ .allow_sign = false }));
}

test "signed minimum does not overflow" {
    try testing.expectEqual(@as(i8, -128), try parseInt(i8, "-128", .{}));
    try testing.expectError(error.Overflow, parseInt(i8, "128", .{}));
    try testing.expectError(error.Overflow, parseInt(i8, "-129", .{}));
    try testing.expectEqual(@as(i64, std.math.minInt(i64)), try parseInt(i64, "-9223372036854775808", .{}));
}

test "base detection" {
    try testing.expectEqual(@as(u32, 0xFF), try parseInt(u32, "0xFF", .{}));
    try testing.expectEqual(@as(u32, 0o17), try parseInt(u32, "0o17", .{}));
    try testing.expectEqual(@as(u32, 0b1011), try parseInt(u32, "0b1011", .{}));
    try testing.expectEqual(@as(i32, -0xFF), try parseInt(i32, "-0xFF", .{}));
    try testing.expectEqual(@as(u32, 10), try parseInt(u32, "10", .{}));
}

test "explicit base wins" {
    try testing.expectEqual(@as(u32, 255), try parseInt(u32, "FF", .{ .base = .hexadecimal }));
    try testing.expectEqual(@as(u32, 255), try parseInt(u32, "0xFF", .{ .base = .hexadecimal }));
    // 'x' is not a decimal digit, so only the leading 0 is a number here.
    try testing.expectError(error.TrailingBytes, parseInt(u32, "0x10", .{ .base = .decimal }));
}

test "a bare prefix scans as zero" {
    const r = try scanInt(u32, "0x", .{});
    try testing.expectEqual(@as(u32, 0), r.value);
    try testing.expectEqual(@as(usize, 1), r.len);

    const z = try scanInt(u32, "0xZZ", .{});
    try testing.expectEqual(@as(u32, 0), z.value);
    try testing.expectEqual(@as(usize, 1), z.len);
}

test "underscore separators" {
    try testing.expectEqual(@as(u32, 1000000), try parseInt(u32, "1_000_000", .{}));
    try testing.expectEqual(@as(u32, 0xDEAD_BEEF), try parseInt(u32, "0xDEAD_BEEF", .{}));

    // A trailing or doubled separator ends the number rather than joining it.
    const trailing = try scanInt(u32, "1_", .{});
    try testing.expectEqual(@as(u32, 1), trailing.value);
    try testing.expectEqual(@as(usize, 1), trailing.len);

    const doubled = try scanInt(u32, "1__0", .{});
    try testing.expectEqual(@as(u32, 1), doubled.value);
    try testing.expectEqual(@as(usize, 1), doubled.len);

    try testing.expectError(error.TrailingBytes, parseInt(u32, "1_0", .{ .allow_underscores = false }));
}

test "overflow is detected" {
    try testing.expectError(error.Overflow, parseInt(u8, "256", .{}));
    try testing.expectError(error.Overflow, parseInt(u32, "99999999999999999999", .{}));
}

test "scanFloat" {
    const a = try scanFloat(f64, "3.5rest", .{});
    try testing.expectEqual(@as(f64, 3.5), a.value);
    try testing.expectEqual(@as(usize, 3), a.len);

    try testing.expectEqual(@as(f64, -0.25), try parseFloat(f64, "-0.25", .{}));
    try testing.expectEqual(@as(f64, 1.5e3), try parseFloat(f64, "1.5e3", .{}));
    try testing.expectEqual(@as(f64, 1.5e-3), try parseFloat(f64, "1.5E-3", .{}));
    try testing.expectEqual(@as(f64, 42), try parseFloat(f64, "42", .{}));
    try testing.expectEqual(@as(f64, 0.5), try parseFloat(f64, ".5", .{}));
    try testing.expectEqual(@as(f64, 5), try parseFloat(f64, "5.", .{}));
    try testing.expectEqual(@as(f64, 1000.5), try parseFloat(f64, "1_000.5", .{}));
}

test "a dangling exponent is not consumed" {
    const r = try scanFloat(f64, "1e", .{});
    try testing.expectEqual(@as(f64, 1), r.value);
    try testing.expectEqual(@as(usize, 1), r.len);

    const s = try scanFloat(f64, "1e+", .{});
    try testing.expectEqual(@as(usize, 1), s.len);
}

test "float special values" {
    try testing.expect(std.math.isPositiveInf(try parseFloat(f64, "inf", .{})));
    try testing.expect(std.math.isNegativeInf(try parseFloat(f64, "-Infinity", .{})));
    try testing.expect(std.math.isNan(try parseFloat(f64, "NaN", .{})));
    try testing.expectError(error.NoDigits, parseFloat(f64, "inf", .{ .allow_special = false }));
}

test "float errors" {
    try testing.expectError(error.NoDigits, scanFloat(f64, "abc", .{}));
    try testing.expectError(error.NoDigits, scanFloat(f64, ".", .{}));
    try testing.expectError(error.TrailingBytes, parseFloat(f64, "3.5rest", .{}));
}

test "booleans" {
    try testing.expectEqual(@as(?bool, true), parseBool("true"));
    try testing.expectEqual(@as(?bool, false), parseBool("FALSE"));
    try testing.expectEqual(@as(?bool, null), parseBool("truthy"));
    try testing.expectEqual(@as(usize, 4), scanBool("true story").?.len);
}

test "digitValue" {
    try testing.expectEqual(@as(?u8, 0), digitValue('0'));
    try testing.expectEqual(@as(?u8, 9), digitValue('9'));
    try testing.expectEqual(@as(?u8, 10), digitValue('a'));
    try testing.expectEqual(@as(?u8, 35), digitValue('Z'));
    try testing.expectEqual(@as(?u8, null), digitValue('!'));
}
