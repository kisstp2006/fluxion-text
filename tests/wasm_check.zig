// SPDX-License-Identifier: MIT OR Apache-2.0

//! Links the library for wasm32-freestanding, where there is no C library:
//! the C core must need none.

const text = @import("fluxion_text");

export fn check(ptr: [*]const u8, len: usize) usize {
    const bytes = ptr[0..len];
    var p = text.parse(bytes);
    const n = p.takeInt(i64, .{}) catch 0;
    return @intCast(@as(i64, @intCast(text.view(bytes).trim().count("a"))) + n +
        @as(i64, @intFromBool(text.pattern.matchPath("**/*.png", bytes))) +
        @as(i64, @intCast(text.path.basename(bytes).len())) + @as(i64, @intCast(text.view(bytes).hash() & 1)));
}
