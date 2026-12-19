/* SPDX-License-Identifier: MIT OR Apache-2.0 */

/* The header from C: that it compiles clean at -Wpedantic, and a few results
 * a C caller would check first. The Zig tests in src/ go through every
 * function. */
#include "fluxion_test.h"
#include "fluxion_text.h"
#include <stdio.h>
#include <string.h>

#define S(lit) (const uint8_t *)(lit), (sizeof(lit) - 1)

int main(void) {
    FX_CHECK(fx_text_abi_version() == FX_TEXT_ABI_VERSION);

    uint32_t cp;
    unsigned n;
    FX_CHECK(fx_text_utf8_decode(S("\xC3\xA9"), &cp, &n) == FX_TEXT_OK && cp == 0xE9 && n == 2);
    FX_CHECK(fx_text_utf8_decode(S("\xC0\x80"), &cp, &n) == FX_TEXT_OVERLONG_ENCODING);
    FX_CHECK(fx_text_utf8_decode(S("\xED\xA0\x80"), &cp, &n) == FX_TEXT_SURROGATE_HALF);
    FX_CHECK(!fx_text_utf8_validate(S("ok\xFF")));

    size_t at = 0;
    FX_CHECK(fx_text_find_pos(S("hello world"), 0, S("world"), &at) && at == 6);
    FX_CHECK(fx_text_count(S("abcabc abc"), S("abc")) == 3);
    fx_text_span t = fx_text_trim(S("  hi \n"), S(" \n"));
    FX_CHECK(t.start == 2 && t.len == 2);

    /* What Zig's std.hash.Wyhash gives, seed 0. */
    FX_CHECK(fx_text_wyhash(0, S("")) == 0x409638ee2bde459u);
    FX_CHECK(fx_text_wyhash(0, S("The quick brown fox jumps over the lazy dog")) == 0x6303b3bade45a571u);

    uint64_t v;
    size_t used;
    fx_text_int_options io = { 0, true, true };
    FX_CHECK(fx_text_scan_int(S("-0x7f_ff rest"), 16, true, io, &v, &used) == FX_TEXT_OK && (int64_t)v == -0x7fff && used == 8);
    FX_CHECK(fx_text_scan_int(S("300"), 8, false, io, &v, &used) == FX_TEXT_OVERFLOW);
    fx_text_float_options fo = { true, true, true };
    FX_CHECK(fx_text_scan_float_text(S("-1.5e3x"), fo, &used) == FX_TEXT_OK && used == 6);

    fx_text_span ext = fx_text_path_extension(S("models/hero.glb"));
    FX_CHECK(ext.start == 11 && ext.len == 4);
    uint8_t buf[64];
    size_t w;
    FX_CHECK(fx_text_path_normalize(buf, sizeof buf, S("a/./b/../c//d"), &w) == FX_TEXT_OK && w == 5 && memcmp(buf, "a/c/d", 5) == 0);

    fx_text_glob_options g = { true, false, '/' };
    FX_CHECK(fx_text_glob_match(S("assets/**/*.png"), S("assets/ui/icons/a.png"), g));
    FX_CHECK(!fx_text_glob_match(S("assets/*.png"), S("assets/ui/a.png"), g));

    int32_t score;
    FX_CHECK(fx_text_fuzzy_score(S("opf"), S("OpenFile"), false, &score));
    size_t d;
    FX_CHECK(fx_text_edit_distance(S("kitten"), S("sitting"), 5, &d) == FX_TEXT_OK && d == 3);

    size_t index = 0;
    fx_text_span line;
    FX_CHECK(fx_text_wrap_next(S("the quick brown"), &index, 9, fx_text_measure_each, NULL, true, &line) && line.len == 9);

    return fx_test_result("fluxion_text.h");
}
