// SPDX-License-Identifier: MIT OR Apache-2.0

//! Where the Zig face of the library meets the C one: `Code/Foundation/Strings/fluxion_text.h`
//! as Zig sees it, and the small conversions every method goes through.
//!
//! The header's functions are `static inline` and call nothing outside it,
//! so its translation is Zig source: the calls inline like Zig's own, and run
//! at compile time too. A piece of the input comes back as an `fx_text_span`, an
//! offset and a length into it, so the slice a method returns is cut from
//! the caller's own bytes.

/// `Code/Foundation/Strings/fluxion_text.h`, translated.
pub const c = @import("fluxion_text_c");

/// The piece `span` names of `bytes`.
pub inline fn sub(bytes: []const u8, span: c.fx_text_span) []const u8 {
    return bytes[span.start..][0..span.len];
}

/// An optional index from a C "found it, and here" pair.
pub inline fn found(ok: bool, at: usize) ?usize {
    return if (ok) at else null;
}

pub fn order(value: c_int) @import("std").math.Order {
    return if (value < 0) .lt else if (value > 0) .gt else .eq;
}

test "fx_text_wyhash is std.hash.Wyhash, bit for bit, at every length a step of it changes at" {
    const std = @import("std");
    var bytes: [300]u8 = undefined;
    var prng: std.Random.DefaultPrng = .init(0x5eed);
    prng.random().bytes(&bytes);
    for (0..bytes.len + 1) |len| {
        for ([_]u64{ 0, 1, 0xdeadbeefcafe }) |seed| {
            try std.testing.expectEqual(std.hash.Wyhash.hash(seed, bytes[0..len]), c.fx_text_wyhash(seed, &bytes, len));
        }
    }
}

test "the block scanners find what a byte-by-byte loop finds, at every length and start" {
    const std = @import("std");
    var prng: std.Random.DefaultPrng = .init(0xb10c);
    const r = prng.random();
    // Few distinct bytes, so every kind of run and boundary turns up.
    const alphabet = " \t\n\r_aZ09.\x80\xc3\x0b";
    var buf: [100]u8 = undefined;
    for (0..400) |_| {
        for (&buf) |*b| b.* = alphabet[r.uintLessThan(usize, alphabet.len)];
        const len = r.uintAtMost(usize, buf.len);
        const s = buf[0..len];
        for (0..len + 1) |start| {
            var i = start;
            while (i < len and c.fx_text_is_whitespace(s[i])) i += 1;
            try std.testing.expectEqual(i, c.fx_text_scan_whitespace(s.ptr, len, start));
            i = start;
            while (i < len and !c.fx_text_is_whitespace(s[i])) i += 1;
            try std.testing.expectEqual(i, c.fx_text_scan_to_whitespace(s.ptr, len, start));
            i = start;
            while (i < len and (std.ascii.isAlphanumeric(s[i]) or s[i] == '_')) i += 1;
            try std.testing.expectEqual(i, c.fx_text_scan_ident(s.ptr, len, start));
            for ([_]u8{ '\n', '_', 0x80, 'q' }) |byte| {
                var at: usize = undefined;
                const want = std.mem.findScalarPos(u8, s, start, byte);
                const got = c.fx_text_find_scalar_pos(s.ptr, len, start, byte, &at);
                try std.testing.expectEqual(want != null, got);
                if (got) try std.testing.expectEqual(want.?, at);
            }
        }
        try std.testing.expectEqual(std.unicode.utf8ValidateSlice(s), c.fx_text_utf8_validate(s.ptr, len));
    }
}
