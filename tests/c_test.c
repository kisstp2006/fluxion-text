/* SPDX-License-Identifier: CC0-1.0 */

/* The header from C: that it compiles clean at -Wpedantic, and a few results
 * a C caller would check first. The Zig tests in src/ go through every
 * function. */
#include "fluxion_text.h"
#include <stdio.h>
#include <string.h>

static int failures = 0;
#define CHECK(cond) do { if (!(cond)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #cond); failures++; } } while (0)
#define S(lit) (const uint8_t *)(lit), (sizeof(lit) - 1)

int main(void) {
    CHECK(fxt_abi_version() == FXT_ABI_VERSION);

    uint32_t cp;
    unsigned n;
    CHECK(fxt_utf8_decode(S("\xC3\xA9"), &cp, &n) == FXT_OK && cp == 0xE9 && n == 2);
    CHECK(fxt_utf8_decode(S("\xC0\x80"), &cp, &n) == FXT_OVERLONG_ENCODING);
    CHECK(fxt_utf8_decode(S("\xED\xA0\x80"), &cp, &n) == FXT_SURROGATE_HALF);
    CHECK(!fxt_utf8_validate(S("ok\xFF")));

    size_t at = 0;
    CHECK(fxt_find_pos(S("hello world"), 0, S("world"), &at) && at == 6);
    CHECK(fxt_count(S("abcabc abc"), S("abc")) == 3);
    fxt_span t = fxt_trim(S("  hi \n"), S(" \n"));
    CHECK(t.start == 2 && t.len == 2);

    /* What Zig's std.hash.Wyhash gives, seed 0. */
    CHECK(fxt_wyhash(0, S("")) == 0x409638ee2bde459u);
    CHECK(fxt_wyhash(0, S("The quick brown fox jumps over the lazy dog")) == 0x6303b3bade45a571u);

    uint64_t v;
    size_t used;
    fxt_int_options io = { 0, true, true };
    CHECK(fxt_scan_int(S("-0x7f_ff rest"), 16, true, io, &v, &used) == FXT_OK && (int64_t)v == -0x7fff && used == 8);
    CHECK(fxt_scan_int(S("300"), 8, false, io, &v, &used) == FXT_OVERFLOW);
    fxt_float_options fo = { true, true, true };
    CHECK(fxt_scan_float_text(S("-1.5e3x"), fo, &used) == FXT_OK && used == 6);

    fxt_span ext = fxt_path_extension(S("models/hero.glb"));
    CHECK(ext.start == 11 && ext.len == 4);
    uint8_t buf[64];
    size_t w;
    CHECK(fxt_path_normalize(buf, sizeof buf, S("a/./b/../c//d"), &w) == FXT_OK && w == 5 && memcmp(buf, "a/c/d", 5) == 0);

    fxt_glob_options g = { true, false, '/' };
    CHECK(fxt_glob_match(S("assets/**/*.png"), S("assets/ui/icons/a.png"), g));
    CHECK(!fxt_glob_match(S("assets/*.png"), S("assets/ui/a.png"), g));

    int32_t score;
    CHECK(fxt_fuzzy_score(S("opf"), S("OpenFile"), false, &score));
    size_t d;
    CHECK(fxt_edit_distance(S("kitten"), S("sitting"), 5, &d) == FXT_OK && d == 3);

    size_t index = 0;
    fxt_span line;
    CHECK(fxt_wrap_next(S("the quick brown"), &index, 9, fxt_measure_each, NULL, true, &line) && line.len == 9);

    if (failures == 0) printf("fluxion_text.h: all checks passed\n");
    return failures != 0;
}
