/* SPDX-License-Identifier: MIT OR Apache-2.0 */

/*
 * Fluxion Text - a UTF-8 string toolkit, in C.
 *
 *   utf8      encode, decode, validate and boundary math
 *   bytes     comparing, searching, trimming, splitting, lines
 *   hash      Wyhash, the same bits as Zig's std.hash.Wyhash
 *   parser    cursor steps for hand-written parsers and lexers
 *   number    integer and bool scanning that reports what it consumed, and
 *             where a float's text ends
 *   path      virtual asset paths: basename, stem, extension, join, normalize
 *   pattern   glob matching, plain and path-aware
 *   fuzzy     command-palette scoring and edit distance
 *   wrap      word wrapping measured by the caller's own font metrics
 *
 * Text is bytes and a length. Nothing here allocates, and nothing calls the
 * C library: every function is defined in this header, static inline, so a
 * call costs what the loop in it costs. fluxion_text.c compiles every
 * function once more as an exported symbol, for a caller that cannot inline
 * a header (a DLL for .NET).
 *
 * A piece of the input comes back as an fx_text_span: where it starts in the
 * input and how long it is, never a pointer of its own.
 */

#ifndef FLUXION_TEXT_H
#define FLUXION_TEXT_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

#define FX_TEXT_ABI_VERSION 1u

/* Every function is static inline, but in the library's own translation
 * unit (Implementation/fluxion_text.c, compiled with FX_TEXT_BUILD), which
 * defines each once more as a symbol: exported when the library is a
 * shared one (FX_TEXT_SHARED as well). */
#include "fluxion_basics.h"

#if !defined(FX_TEXT_BUILD)
# define FX_TEXT_API static inline
#elif defined(FX_TEXT_SHARED)
# define FX_TEXT_API FX_EXPORT
#else
# define FX_TEXT_API
#endif

typedef enum fx_text_status {
    FX_TEXT_OK = 0,
    FX_TEXT_INVALID_START_BYTE = 1,
    FX_TEXT_TRUNCATED = 2,
    FX_TEXT_INVALID_CONTINUATION = 3,
    FX_TEXT_OVERLONG_ENCODING = 4,
    FX_TEXT_SURROGATE_HALF = 5,
    FX_TEXT_CODEPOINT_TOO_LARGE = 6,
    FX_TEXT_BUFFER_TOO_SMALL = 7,
    FX_TEXT_NO_DIGITS = 8,
    FX_TEXT_TRAILING_BYTES = 9,
    FX_TEXT_OVERFLOW = 10,
    FX_TEXT_INVALID_CHARACTER = 11,
    FX_TEXT_NO_SPACE = 12,
    FX_TEXT_ESCAPES_ROOT = 13,
    FX_TEXT_UNEXPECTED_END = 14,
    FX_TEXT_INPUT_TOO_LONG = 15,
    FX_TEXT_NOT_FOUND = 16
} fx_text_status;

/* A piece of an input: input[start .. start + len]. */
typedef struct fx_text_span { size_t start, len; } fx_text_span;

#define FX_TEXT_REPLACEMENT 0xFFFDu
#define FX_TEXT_MAX_CODEPOINT 0x10FFFFu
#define FX_TEXT_MAX_DISTANCE_LEN 255u

FX_TEXT_API uint32_t fx_text_abi_version(void) { return FX_TEXT_ABI_VERSION; }

FX_TEXT_API fx_text_span fx_text_span_make(size_t start, size_t len) { fx_text_span s = { start, len }; return s; }

/* ------------------------------------------------------------------------
 * ASCII
 * --------------------------------------------------------------------- */

/* Each byte's classes, one load to know any of them, as std.ascii does:
 * 1 whitespace, 2 digit, 4 lower, 8 upper, 16 underscore. */
#define FX_TEXT_CLASS_SPACE 1u
#define FX_TEXT_CLASS_DIGIT 2u
#define FX_TEXT_CLASS_LOWER 4u
#define FX_TEXT_CLASS_UPPER 8u
#define FX_TEXT_CLASS_UNDERSCORE 16u
#define FX_TEXT_CLASS_ALPHA (FX_TEXT_CLASS_LOWER | FX_TEXT_CLASS_UPPER)
#define FX_TEXT_CLASS_ALNUM (FX_TEXT_CLASS_ALPHA | FX_TEXT_CLASS_DIGIT)
#define FX_TEXT_CLASS_IDENT (FX_TEXT_CLASS_ALNUM | FX_TEXT_CLASS_UNDERSCORE)
static const uint8_t fx_text_ascii_class[256] = {
    0, 0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 1, 0, 0,
    0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
    1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
    2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 0, 0, 0, 0, 0, 0,
    0, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8,
    8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 0, 0, 0, 0, 16,
    0, 4, 4, 4, 4, 4, 4, 4, 4, 4, 4, 4, 4, 4, 4, 4,
    4, 4, 4, 4, 4, 4, 4, 4, 4, 4, 4, 0, 0, 0, 0, 0,
    0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
    0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
    0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
    0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
    0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
    0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
    0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
    0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
};
FX_TEXT_API bool fx_text_has_class(uint8_t c, unsigned classes) { return (fx_text_ascii_class[c] & classes) != 0; }
FX_TEXT_API bool fx_text_is_lower(uint8_t c) { return fx_text_has_class(c, FX_TEXT_CLASS_LOWER); }
FX_TEXT_API bool fx_text_is_upper(uint8_t c) { return fx_text_has_class(c, FX_TEXT_CLASS_UPPER); }
FX_TEXT_API bool fx_text_is_digit(uint8_t c) { return fx_text_has_class(c, FX_TEXT_CLASS_DIGIT); }
FX_TEXT_API bool fx_text_is_alpha(uint8_t c) { return fx_text_has_class(c, FX_TEXT_CLASS_ALPHA); }
FX_TEXT_API bool fx_text_is_alnum(uint8_t c) { return fx_text_has_class(c, FX_TEXT_CLASS_ALNUM); }
FX_TEXT_API uint8_t fx_text_to_lower(uint8_t c) { return fx_text_is_upper(c) ? (uint8_t)(c | 0x20) : c; }
FX_TEXT_API uint8_t fx_text_to_upper(uint8_t c) { return fx_text_is_lower(c) ? (uint8_t)(c & 0x5F) : c; }
/* Space, tab, CR, LF, vertical tab, form feed. */
FX_TEXT_API bool fx_text_is_whitespace(uint8_t c) { return fx_text_has_class(c, FX_TEXT_CLASS_SPACE); }

/* ------------------------------------------------------------------------
 * Comparing
 * --------------------------------------------------------------------- */

FX_TEXT_API bool fx_text_eql(const uint8_t *a, size_t a_len, const uint8_t *b, size_t b_len) {
    if (a_len != b_len) return false;
    for (size_t i = 0; i < a_len; i++) if (a[i] != b[i]) return false;
    return true;
}
FX_TEXT_API bool fx_text_eql_ignore_case(const uint8_t *a, size_t a_len, const uint8_t *b, size_t b_len) {
    if (a_len != b_len) return false;
    for (size_t i = 0; i < a_len; i++) if (fx_text_to_lower(a[i]) != fx_text_to_lower(b[i])) return false;
    return true;
}
/* Byte by byte, then by length: -1, 0 or 1. */
FX_TEXT_API int fx_text_order(const uint8_t *a, size_t a_len, const uint8_t *b, size_t b_len) {
    size_t n = a_len < b_len ? a_len : b_len;
    for (size_t i = 0; i < n; i++) {
        if (a[i] != b[i]) return a[i] < b[i] ? -1 : 1;
    }
    return a_len == b_len ? 0 : (a_len < b_len ? -1 : 1);
}
FX_TEXT_API bool fx_text_starts_with(const uint8_t *s, size_t len, const uint8_t *prefix, size_t prefix_len) {
    return prefix_len <= len && fx_text_eql(s, prefix_len, prefix, prefix_len);
}
FX_TEXT_API bool fx_text_ends_with(const uint8_t *s, size_t len, const uint8_t *suffix, size_t suffix_len) {
    return suffix_len <= len && fx_text_eql(s + (len - suffix_len), suffix_len, suffix, suffix_len);
}
FX_TEXT_API bool fx_text_starts_with_ignore_case(const uint8_t *s, size_t len, const uint8_t *prefix, size_t prefix_len) {
    return prefix_len <= len && fx_text_eql_ignore_case(s, prefix_len, prefix, prefix_len);
}
FX_TEXT_API bool fx_text_ends_with_ignore_case(const uint8_t *s, size_t len, const uint8_t *suffix, size_t suffix_len) {
    return suffix_len <= len && fx_text_eql_ignore_case(s + (len - suffix_len), suffix_len, suffix, suffix_len);
}

/* ------------------------------------------------------------------------
 * Searching: each finds the first (or last) place, as std.mem does
 * --------------------------------------------------------------------- */

/* Eight bytes as one little-endian word: the compiler makes it one load. */
FX_TEXT_API uint64_t fx_text_load64(const uint8_t *p) {
    return (uint64_t)p[0] | (uint64_t)p[1] << 8 | (uint64_t)p[2] << 16 | (uint64_t)p[3] << 24 |
        (uint64_t)p[4] << 32 | (uint64_t)p[5] << 40 | (uint64_t)p[6] << 48 | (uint64_t)p[7] << 56;
}
FX_TEXT_API uint64_t fx_text_load32(const uint8_t *p) {
    return (uint64_t)p[0] | (uint64_t)p[1] << 8 | (uint64_t)p[2] << 16 | (uint64_t)p[3] << 24;
}
#define FX_TEXT_ONES 0x0101010101010101u
#define FX_TEXT_HIGHS 0x8080808080808080u
/* The lowest set bit of a nonzero word. */
FX_TEXT_API unsigned fx_text_ctz64(uint64_t x) {
#if defined(__GNUC__) || defined(__clang__) || defined(__Aro__)
    uint32_t lo = (uint32_t)x;
    return lo ? (unsigned)__builtin_ctz(lo) : 32u + (unsigned)__builtin_ctz((uint32_t)(x >> 32));
#else
    unsigned k = 0;
    while (!((x >> k) & 1)) k++;
    return k;
#endif
}
/* Whether any of the word's eight bytes is c: the zero-byte test on w ^ c...c,
 * which is exact about whether there is one (not about where). */
FX_TEXT_API bool fx_text_word_has_byte(uint64_t w, uint8_t c) {
    uint64_t x = w ^ (FX_TEXT_ONES * c);
    return ((x - FX_TEXT_ONES) & ~x & FX_TEXT_HIGHS) != 0;
}

/* Sixteen bytes at once where the compiler has vector types (GCC, Clang,
 * and Zig's translation of this header, which makes them @Vector): one
 * compare for all sixteen, as the SIMD of std.mem does it. Elsewhere the
 * word trick above, eight at a time. */
#if defined(__GNUC__) || defined(__clang__) || defined(__Aro__)
#  define FX_TEXT_VECTORS 1
typedef uint8_t fx_text_v16 __attribute__((vector_size(16)));
typedef uint64_t fx_text_v2x64 __attribute__((vector_size(16)));
FX_TEXT_API fx_text_v16 fx_text_load16(const uint8_t *p) {
    fx_text_v16 v = { p[0], p[1], p[2], p[3], p[4], p[5], p[6], p[7], p[8], p[9], p[10], p[11], p[12], p[13], p[14], p[15] };
    return v;
}
/* Whether any of the sixteen bytes at p is c. */
FX_TEXT_API bool fx_text_block_has_byte(const uint8_t *p, uint8_t c) {
    fx_text_v16 k = { c, c, c, c, c, c, c, c, c, c, c, c, c, c, c, c };
    fx_text_v16 m = (fx_text_v16)(fx_text_load16(p) == k);
    fx_text_v2x64 w = (fx_text_v2x64)m;
    return (w[0] | w[1]) != 0;
}
/* Whether any of the sixteen bytes at p has its high bit set. */
FX_TEXT_API bool fx_text_block_has_high(const uint8_t *p) {
    fx_text_v16 k = { 0x80, 0x80, 0x80, 0x80, 0x80, 0x80, 0x80, 0x80, 0x80, 0x80, 0x80, 0x80, 0x80, 0x80, 0x80, 0x80 };
    fx_text_v16 m = fx_text_load16(p) & k;
    fx_text_v2x64 w = (fx_text_v2x64)m;
    return (w[0] | w[1]) != 0;
}
#define FX_TEXT_SPLAT16(x) { x, x, x, x, x, x, x, x, x, x, x, x, x, x, x, x }
/* The first lane of a mask that is not zero, 16 when none is. A lane is
 * "set" if it is nonzero at all: C's compares make 0xFF of it, Zig's
 * translation of them 1, and this holds for both. */
FX_TEXT_API unsigned fx_text_mask_first(fx_text_v16 m) {
    fx_text_v2x64 w = (fx_text_v2x64)m;
    if (w[0]) return fx_text_ctz64(w[0]) >> 3;
    if (w[1]) return 8 + (fx_text_ctz64(w[1]) >> 3);
    return 16;
}
/* Whitespace lanes: space, or tab to carriage return. Ranges are two
 * compares, not a subtraction: Zig's translation of a vector subtraction
 * does not wrap. */
FX_TEXT_API fx_text_v16 fx_text_mask_whitespace(fx_text_v16 v) {
    fx_text_v16 space = FX_TEXT_SPLAT16(' '), tab = FX_TEXT_SPLAT16(9), cr = FX_TEXT_SPLAT16(13);
    fx_text_v16 a = (fx_text_v16)(v == space);
    fx_text_v16 lo = (fx_text_v16)(v >= tab);
    fx_text_v16 hi = (fx_text_v16)(v <= cr);
    return a | (lo & hi);
}
/* Identifier lanes: a letter, a digit or an underscore. */
FX_TEXT_API fx_text_v16 fx_text_mask_ident(fx_text_v16 v) {
    fx_text_v16 case_bit = FX_TEXT_SPLAT16(0x20), a = FX_TEXT_SPLAT16('a'), z = FX_TEXT_SPLAT16('z');
    fx_text_v16 d0 = FX_TEXT_SPLAT16('0'), d9 = FX_TEXT_SPLAT16('9'), under = FX_TEXT_SPLAT16('_');
    fx_text_v16 lower = v | case_bit;
    fx_text_v16 al = (fx_text_v16)(lower >= a);
    fx_text_v16 ah = (fx_text_v16)(lower <= z);
    fx_text_v16 dl = (fx_text_v16)(v >= d0);
    fx_text_v16 dh = (fx_text_v16)(v <= d9);
    fx_text_v16 us = (fx_text_v16)(v == under);
    return (al & ah) | (dl & dh) | us;
}
FX_TEXT_API fx_text_v16 fx_text_mask_not(fx_text_v16 m) {
    fx_text_v16 none = FX_TEXT_SPLAT16(0);
    fx_text_v16 r = (fx_text_v16)(m == none);
    return r;
}
#endif

#if !defined(FX_TEXT_VECTORS)
FX_TEXT_API bool fx_text_block_has_byte(const uint8_t *p, uint8_t c) {
    return fx_text_word_has_byte(fx_text_load64(p), c) || fx_text_word_has_byte(fx_text_load64(p + 8), c);
}
FX_TEXT_API bool fx_text_block_has_high(const uint8_t *p) { return ((fx_text_load64(p) | fx_text_load64(p + 8)) & FX_TEXT_HIGHS) != 0; }
#endif

/* The first index from i whose byte is not whitespace: past the first eight one
 * block at a time, in a function of its own so the loop is not copied into
 * every caller of the short case. */
FX_TEXT_API size_t fx_text_scan_whitespace_long(const uint8_t *s, size_t len, size_t i) {
#if defined(FX_TEXT_VECTORS)
    for (; i + 16 <= len; i += 16) {
        unsigned k = fx_text_mask_first(fx_text_mask_not(fx_text_mask_whitespace(fx_text_load16(s + i))));
        if (k < 16) return i + k;
    }
#endif
    while (i < len && fx_text_is_whitespace(s[i])) i++;
    return i;
}
/* How many of the eight bytes at p, from the first, are spaces: the
 * lowest nonzero byte of the word XOR spaces, with no branch per byte. */
FX_TEXT_API unsigned fx_text_leading_spaces8(const uint8_t *p) {
    uint64_t x = fx_text_load64(p) ^ (FX_TEXT_ONES * ' ');
    return x ? fx_text_ctz64(x) >> 3 : 8u;
}
FX_TEXT_API size_t fx_text_scan_whitespace(const uint8_t *s, size_t len, size_t i) {
    /* Most often there is none at all. */
    if (i >= len || !fx_text_is_whitespace(s[i])) return i;
    /* Indentation and the gaps between words are spaces: those in a step. */
    if (i + 8 <= len) {
        unsigned k = fx_text_leading_spaces8(s + i);
        if (k < 8 && !fx_text_is_whitespace(s[i + k])) return i + k;
        i += k;
    }
    /* Most runs are short: a few bytes one by one before a block is worth it. */
    size_t quick = len - i < 8 ? len : i + 8;
    while (i < quick && fx_text_is_whitespace(s[i])) i++;
    if (i < quick || i == len) return i;
    return fx_text_scan_whitespace_long(s, len, i);
}
/* The first index from i whose byte is whitespace: past the first eight one
 * block at a time, in a function of its own so the loop is not copied into
 * every caller of the short case. */
FX_TEXT_API size_t fx_text_scan_to_whitespace_long(const uint8_t *s, size_t len, size_t i) {
#if defined(FX_TEXT_VECTORS)
    for (; i + 16 <= len; i += 16) {
        unsigned k = fx_text_mask_first(fx_text_mask_whitespace(fx_text_load16(s + i)));
        if (k < 16) return i + k;
    }
#endif
    while (i < len && !fx_text_is_whitespace(s[i])) i++;
    return i;
}
/* Where in the eight bytes at p the first space or byte below 14 is (the
 * whitespace candidates: tab to carriage return, and the controls below,
 * which the caller checks), 8 when there is none. The lowest bit of either
 * mask is exact, so the lowest of both is. */
FX_TEXT_API unsigned fx_text_first_space_or_control8(const uint8_t *p) {
    uint64_t w = fx_text_load64(p), x = w ^ (FX_TEXT_ONES * ' ');
    uint64_t t = (((x - FX_TEXT_ONES) & ~x) | ((w - FX_TEXT_ONES * 14) & ~w)) & FX_TEXT_HIGHS;
    return t ? fx_text_ctz64(t) >> 3 : 8u;
}
FX_TEXT_API size_t fx_text_scan_to_whitespace(const uint8_t *s, size_t len, size_t i) {
    /* A word up to eight bytes long in one step. */
    if (i + 8 <= len) {
        unsigned k = fx_text_first_space_or_control8(s + i);
        if (k < 8 && fx_text_is_whitespace(s[i + k])) return i + k;
        if (k == 8) i += 8;
    }
    /* Most runs are short: a few bytes one by one before a block is worth it. */
    size_t quick = len - i < 8 ? len : i + 8;
    while (i < quick && !fx_text_is_whitespace(s[i])) i++;
    if (i < quick || i == len) return i;
    return fx_text_scan_to_whitespace_long(s, len, i);
}
/* The first index from i whose byte is not a letter, a digit or '_': past the first eight one
 * block at a time, in a function of its own so the loop is not copied into
 * every caller of the short case. */
FX_TEXT_API size_t fx_text_scan_ident_long(const uint8_t *s, size_t len, size_t i) {
#if defined(FX_TEXT_VECTORS)
    for (; i + 16 <= len; i += 16) {
        unsigned k = fx_text_mask_first(fx_text_mask_not(fx_text_mask_ident(fx_text_load16(s + i))));
        if (k < 16) return i + k;
    }
#endif
    while (i < len && fx_text_has_class(s[i], FX_TEXT_CLASS_IDENT)) i++;
    return i;
}
FX_TEXT_API size_t fx_text_scan_ident(const uint8_t *s, size_t len, size_t i) {
    /* Most runs are short: a few bytes one by one before a block is worth it. */
    size_t quick = len - i < 8 ? len : i + 8;
    while (i < quick && fx_text_has_class(s[i], FX_TEXT_CLASS_IDENT)) i++;
    if (i < quick || i == len) return i;
    return fx_text_scan_ident_long(s, len, i);
}

/* A set of bytes as 256 bits: one test per byte, however big the set. */
typedef struct fx_text_byte_set { uint64_t bits[4]; } fx_text_byte_set;
FX_TEXT_API fx_text_byte_set fx_text_byte_set_make(const uint8_t *set, size_t set_len) {
    fx_text_byte_set b = { { 0, 0, 0, 0 } };
    for (size_t i = 0; i < set_len; i++) b.bits[set[i] >> 6] |= (uint64_t)1 << (set[i] & 63);
    return b;
}
FX_TEXT_API bool fx_text_byte_set_has(const fx_text_byte_set *b, uint8_t c) { return (b->bits[c >> 6] >> (c & 63)) & 1; }

FX_TEXT_API bool fx_text_contains_byte(const uint8_t *set, size_t set_len, uint8_t c) {
    for (size_t i = 0; i < set_len; i++) if (set[i] == c) return true;
    return false;
}
/* Where in the word the first byte equal to c is, given there is one: the
 * lowest bit of the zero-byte mask is exact, whatever the bits above it. */
FX_TEXT_API size_t fx_text_word_first_byte(uint64_t w, uint8_t c) {
    uint64_t x = w ^ (FX_TEXT_ONES * c);
    uint64_t t = (x - FX_TEXT_ONES) & ~x & FX_TEXT_HIGHS;
#if defined(__GNUC__) || defined(__clang__) || defined(__Aro__)
    uint32_t lo = (uint32_t)t;
    return lo ? (size_t)(__builtin_ctz(lo) >> 3) : (size_t)(4 + (__builtin_ctz((uint32_t)(t >> 32)) >> 3));
#else
    size_t k = 0;
    while (!((t >> (8 * k + 7)) & 1)) k++;
    return k;
#endif
}
/* Sixteen bytes at a time, its place in the block from the block's mask; a
 * word at a time where there are no vectors. */
FX_TEXT_API bool fx_text_find_scalar_pos(const uint8_t *h, size_t h_len, size_t start, uint8_t c, size_t *at) {
    size_t i = start;
#if defined(FX_TEXT_VECTORS)
    fx_text_v16 k = FX_TEXT_SPLAT16(c);
    for (; i + 16 <= h_len; i += 16) {
        fx_text_v16 m = (fx_text_v16)(fx_text_load16(h + i) == k);
        unsigned first = fx_text_mask_first(m);
        if (first < 16) {
            *at = i + first;
            return true;
        }
    }
#endif
    for (; i + 8 <= h_len; i += 8) {
        uint64_t w = fx_text_load64(h + i);
        if (fx_text_word_has_byte(w, c)) {
            *at = i + fx_text_word_first_byte(w, c);
            return true;
        }
    }
    for (; i < h_len; i++) {
        if (h[i] == c) {
            *at = i;
            return true;
        }
    }
    return false;
}
FX_TEXT_API bool fx_text_find_scalar_last(const uint8_t *h, size_t h_len, uint8_t c, size_t *at) {
    size_t i = h_len;
    while (i >= 8 && !fx_text_word_has_byte(fx_text_load64(h + i - 8), c)) i -= 8;
    for (; i > 0; i--) {
        if (h[i - 1] == c) {
            *at = i - 1;
            return true;
        }
    }
    return false;
}
/* An empty needle is found at start. */
FX_TEXT_API bool fx_text_find_pos(const uint8_t *h, size_t h_len, size_t start, const uint8_t *n, size_t n_len, size_t *at) {
    if (n_len > h_len) return false;
    if (n_len == 0) {
        *at = start;
        return true;
    }
    if (n_len == 1) return fx_text_find_scalar_pos(h, h_len, start, n[0], at);
    for (size_t i = start; i <= h_len - n_len; i++) {
        if (h[i] == n[0] && fx_text_eql(h + i, n_len, n, n_len)) {
            *at = i;
            return true;
        }
    }
    return false;
}
/* An empty needle is found at the end. */
FX_TEXT_API bool fx_text_find_last(const uint8_t *h, size_t h_len, const uint8_t *n, size_t n_len, size_t *at) {
    if (n_len > h_len) return false;
    if (n_len == 0) {
        *at = h_len;
        return true;
    }
    for (size_t i = h_len - n_len + 1; i > 0; i--) {
        if (fx_text_eql(h + i - 1, n_len, n, n_len)) {
            *at = i - 1;
            return true;
        }
    }
    return false;
}
FX_TEXT_API bool fx_text_find_any_pos(const uint8_t *h, size_t h_len, size_t start, const uint8_t *set, size_t set_len, size_t *at) {
    if (set_len == 1) return fx_text_find_scalar_pos(h, h_len, start, set[0], at);
    fx_text_byte_set b = fx_text_byte_set_make(set, set_len);
    for (size_t i = start; i < h_len; i++) {
        if (fx_text_byte_set_has(&b, h[i])) {
            *at = i;
            return true;
        }
    }
    return false;
}
FX_TEXT_API bool fx_text_find_none(const uint8_t *h, size_t h_len, const uint8_t *set, size_t set_len, size_t *at) {
    fx_text_byte_set b = fx_text_byte_set_make(set, set_len);
    for (size_t i = 0; i < h_len; i++) {
        if (!fx_text_byte_set_has(&b, h[i])) {
            *at = i;
            return true;
        }
    }
    return false;
}
/* Occurrences that do not overlap; zero for an empty needle. */
FX_TEXT_API size_t fx_text_count(const uint8_t *h, size_t h_len, const uint8_t *n, size_t n_len) {
    if (n_len == 0) return 0;
    size_t found = 0, i = 0, at;
    while (fx_text_find_pos(h, h_len, i, n, n_len, &at)) {
        i = at + n_len;
        found++;
    }
    return found;
}

/* ------------------------------------------------------------------------
 * Trimming: what is left, as a span of the input
 * --------------------------------------------------------------------- */

FX_TEXT_API fx_text_span fx_text_trim(const uint8_t *s, size_t len, const uint8_t *set, size_t set_len) {
    size_t begin = 0, end = len;
    while (begin < end && fx_text_contains_byte(set, set_len, s[begin])) begin++;
    while (end > begin && fx_text_contains_byte(set, set_len, s[end - 1])) end--;
    return fx_text_span_make(begin, end - begin);
}
FX_TEXT_API fx_text_span fx_text_trim_start(const uint8_t *s, size_t len, const uint8_t *set, size_t set_len) {
    size_t begin = 0;
    while (begin < len && fx_text_contains_byte(set, set_len, s[begin])) begin++;
    return fx_text_span_make(begin, len - begin);
}
FX_TEXT_API fx_text_span fx_text_trim_end(const uint8_t *s, size_t len, const uint8_t *set, size_t set_len) {
    size_t end = len;
    while (end > 0 && fx_text_contains_byte(set, set_len, s[end - 1])) end--;
    return fx_text_span_make(0, end);
}
/* fx_text_trim with the whitespace set, two compares a byte. */
FX_TEXT_API fx_text_span fx_text_trim_whitespace(const uint8_t *s, size_t len, bool start, bool end_too) {
    size_t begin = start ? fx_text_scan_whitespace(s, len, 0) : 0, end = len;
    if (end_too) while (end > begin && fx_text_is_whitespace(s[end - 1])) end--;
    return fx_text_span_make(begin, end - begin);
}
/* Without one trailing "\n", then without one trailing "\r". */
FX_TEXT_API size_t fx_text_chomp(const uint8_t *s, size_t len) {
    if (len > 0 && s[len - 1] == '\n') len--;
    if (len > 0 && s[len - 1] == '\r') len--;
    return len;
}

/* ------------------------------------------------------------------------
 * Splitting. *index is where the next piece starts; a split that has given
 * its last piece is *ended. kind: 0 a sequence, 1 any byte of a set, 2 the
 * one byte delim[0].
 * --------------------------------------------------------------------- */

/* FX_TEXT_DELIM_WHITESPACE is fx_text_is_whitespace's six bytes, whatever d is. */
typedef enum fx_text_delimiter { FX_TEXT_DELIM_SEQUENCE = 0, FX_TEXT_DELIM_ANY = 1, FX_TEXT_DELIM_SCALAR = 2, FX_TEXT_DELIM_WHITESPACE = 3 } fx_text_delimiter;

FX_TEXT_API bool fx_text_delim_find(fx_text_delimiter kind, const uint8_t *s, size_t len, size_t start, const uint8_t *d, size_t d_len, size_t *at) {
    switch (kind) {
    case FX_TEXT_DELIM_ANY: return fx_text_find_any_pos(s, len, start, d, d_len, at);
    case FX_TEXT_DELIM_SCALAR: return fx_text_find_scalar_pos(s, len, start, d[0], at);
    case FX_TEXT_DELIM_WHITESPACE:
        *at = fx_text_scan_to_whitespace(s, len, start);
        return *at < len;
    default: return fx_text_find_pos(s, len, start, d, d_len, at);
    }
}
FX_TEXT_API size_t fx_text_delim_len(fx_text_delimiter kind, size_t d_len) { return kind == FX_TEXT_DELIM_SEQUENCE ? d_len : 1; }
FX_TEXT_API bool fx_text_delim_at(fx_text_delimiter kind, const uint8_t *s, size_t len, size_t i, const uint8_t *d, size_t d_len) {
    switch (kind) {
    case FX_TEXT_DELIM_ANY: return fx_text_contains_byte(d, d_len, s[i]);
    case FX_TEXT_DELIM_SCALAR: return s[i] == d[0];
    case FX_TEXT_DELIM_WHITESPACE: return fx_text_is_whitespace(s[i]);
    default: return fx_text_starts_with(s + i, len - i, d, d_len);
    }
}
/* The next piece of a split, without moving on. */
FX_TEXT_API bool fx_text_split_peek(fx_text_delimiter kind, const uint8_t *s, size_t len, const uint8_t *d, size_t d_len,
                            size_t index, bool ended, fx_text_span *out) {
    if (ended) return false;
    size_t at;
    size_t end = fx_text_delim_find(kind, s, len, index, d, d_len, &at) ? at : len;
    *out = fx_text_span_make(index, end - index);
    return true;
}
FX_TEXT_API bool fx_text_split_next(fx_text_delimiter kind, const uint8_t *s, size_t len, const uint8_t *d, size_t d_len,
                            size_t *index, bool *ended, fx_text_span *out) {
    if (*ended) return false;
    size_t start = *index, at;
    if (fx_text_delim_find(kind, s, len, start, d, d_len, &at)) {
        *index = at + fx_text_delim_len(kind, d_len);
        *out = fx_text_span_make(start, at - start);
    } else {
        *ended = true;
        *out = fx_text_span_make(start, len - start);
    }
    return true;
}
/* Tokens: the pieces between runs of delimiters, none of them empty. A peek
 * steps over the delimiters before the token, as std.mem's does. */
FX_TEXT_API size_t fx_text_token_skip(fx_text_delimiter kind, const uint8_t *s, size_t len, const uint8_t *d, size_t d_len, size_t index) {
    if (kind == FX_TEXT_DELIM_ANY) {
        fx_text_byte_set b = fx_text_byte_set_make(d, d_len);
        while (index < len && fx_text_byte_set_has(&b, s[index])) index++;
    } else if (kind == FX_TEXT_DELIM_SCALAR) {
        while (index < len && s[index] == d[0]) index++;
    } else if (kind == FX_TEXT_DELIM_WHITESPACE) {
        index = fx_text_scan_whitespace(s, len, index);
    } else if (d_len > 0) {
        while (index < len && fx_text_starts_with(s + index, len - index, d, d_len)) index += d_len;
    }
    return index;
}
FX_TEXT_API bool fx_text_token_peek(fx_text_delimiter kind, const uint8_t *s, size_t len, const uint8_t *d, size_t d_len,
                            size_t *index, fx_text_span *out) {
    size_t start = *index, end, at;
    if (kind == FX_TEXT_DELIM_ANY) {
        fx_text_byte_set b = fx_text_byte_set_make(d, d_len);
        while (start < len && fx_text_byte_set_has(&b, s[start])) start++;
        *index = start;
        if (start == len) return false;
        end = start;
        while (end < len && !fx_text_byte_set_has(&b, s[end])) end++;
    } else if (kind == FX_TEXT_DELIM_WHITESPACE) {
        start = fx_text_scan_whitespace(s, len, start);
        *index = start;
        if (start == len) return false;
        end = fx_text_scan_to_whitespace(s, len, start);
    } else {
        start = fx_text_token_skip(kind, s, len, d, d_len, start);
        *index = start;
        if (start == len) return false;
        end = fx_text_delim_find(kind, s, len, start, d, d_len, &at) ? at : len;
    }
    *out = fx_text_span_make(start, end - start);
    return true;
}
FX_TEXT_API bool fx_text_token_next(fx_text_delimiter kind, const uint8_t *s, size_t len, const uint8_t *d, size_t d_len,
                            size_t *index, fx_text_span *out) {
    if (!fx_text_token_peek(kind, s, len, d, d_len, index, out)) return false;
    *index += out->len;
    return true;
}
/* The next line, without its "\n" or "\r\n". */
FX_TEXT_API bool fx_text_line_next(const uint8_t *s, size_t len, size_t *index, fx_text_span *out) {
    if (*index >= len) return false;
    size_t start = *index, nl;
    bool found = fx_text_find_scalar_pos(s, len, start, '\n', &nl);
    size_t end = found ? nl : len;
    *index = found ? nl + 1 : len;
    size_t n = end - start;
    if (n > 0 && s[end - 1] == '\r') n--;
    *out = fx_text_span_make(start, n);
    return true;
}

/* ------------------------------------------------------------------------
 * UTF-8
 * --------------------------------------------------------------------- */

FX_TEXT_API bool fx_text_utf8_is_continuation(uint8_t b) { return (b & 0xC0) == 0x80; }
FX_TEXT_API bool fx_text_utf8_is_start_byte(uint8_t b) { return !fx_text_utf8_is_continuation(b) && b != 0xC0 && b != 0xC1 && b < 0xF5; }
FX_TEXT_API bool fx_text_utf8_is_surrogate(uint32_t cp) { return cp >= 0xD800 && cp <= 0xDFFF; }
/* The length a sequence starting with this byte has; 0 when it starts none. */
FX_TEXT_API unsigned fx_text_utf8_sequence_length(uint8_t first) {
    if (first <= 0x7F) return 1;
    if (first >= 0xC0 && first <= 0xDF) return 2;
    if (first >= 0xE0 && first <= 0xEF) return 3;
    if (first >= 0xF0 && first <= 0xF7) return 4;
    return 0;
}
FX_TEXT_API fx_text_status fx_text_utf8_encoded_length(uint32_t cp, unsigned *len) {
    if (cp > FX_TEXT_MAX_CODEPOINT) return FX_TEXT_CODEPOINT_TOO_LARGE;
    if (fx_text_utf8_is_surrogate(cp)) return FX_TEXT_SURROGATE_HALF;
    *len = cp < 0x80 ? 1 : cp < 0x800 ? 2 : cp < 0x10000 ? 3 : 4;
    return FX_TEXT_OK;
}
FX_TEXT_API fx_text_status fx_text_utf8_encode(uint32_t cp, uint8_t *out, size_t capacity, unsigned *len) {
    unsigned n;
    fx_text_status st = fx_text_utf8_encoded_length(cp, &n);
    if (st != FX_TEXT_OK) return st;
    if (capacity < n) return FX_TEXT_BUFFER_TOO_SMALL;
    switch (n) {
    case 1: out[0] = (uint8_t)cp; break;
    case 2:
        out[0] = (uint8_t)(0xC0 | (cp >> 6));
        out[1] = (uint8_t)(0x80 | (cp & 0x3F));
        break;
    case 3:
        out[0] = (uint8_t)(0xE0 | (cp >> 12));
        out[1] = (uint8_t)(0x80 | ((cp >> 6) & 0x3F));
        out[2] = (uint8_t)(0x80 | (cp & 0x3F));
        break;
    default:
        out[0] = (uint8_t)(0xF0 | (cp >> 18));
        out[1] = (uint8_t)(0x80 | ((cp >> 12) & 0x3F));
        out[2] = (uint8_t)(0x80 | ((cp >> 6) & 0x3F));
        out[3] = (uint8_t)(0x80 | (cp & 0x3F));
        break;
    }
    *len = n;
    return FX_TEXT_OK;
}
/* One codepoint off the front, checked as std.unicode checks it, in the same
 * order: so the same error for the same bytes. */
FX_TEXT_API fx_text_status fx_text_utf8_decode(const uint8_t *s, size_t len, uint32_t *cp, unsigned *n_out) {
    if (len == 0) return FX_TEXT_TRUNCATED;
    /* ASCII, the common case, before any of the checks it cannot fail. */
    if (s[0] < 0x80) {
        *cp = s[0];
        *n_out = 1;
        return FX_TEXT_OK;
    }
    unsigned n = fx_text_utf8_sequence_length(s[0]);
    if (n == 0) return FX_TEXT_INVALID_START_BYTE;
    if (len < n) return FX_TEXT_TRUNCATED;
    uint32_t v;
    switch (n) {
    case 1: v = s[0]; break;
    case 2:
        v = s[0] & 0x1F;
        if (!fx_text_utf8_is_continuation(s[1])) return FX_TEXT_INVALID_CONTINUATION;
        v = (v << 6) | (s[1] & 0x3F);
        if (v < 0x80) return FX_TEXT_OVERLONG_ENCODING;
        break;
    case 3:
        v = s[0] & 0x0F;
        if (!fx_text_utf8_is_continuation(s[1])) return FX_TEXT_INVALID_CONTINUATION;
        v = (v << 6) | (s[1] & 0x3F);
        if (!fx_text_utf8_is_continuation(s[2])) return FX_TEXT_INVALID_CONTINUATION;
        v = (v << 6) | (s[2] & 0x3F);
        if (v < 0x800) return FX_TEXT_OVERLONG_ENCODING;
        if (fx_text_utf8_is_surrogate(v)) return FX_TEXT_SURROGATE_HALF;
        break;
    default:
        v = s[0] & 0x07;
        if (!fx_text_utf8_is_continuation(s[1])) return FX_TEXT_INVALID_CONTINUATION;
        v = (v << 6) | (s[1] & 0x3F);
        if (!fx_text_utf8_is_continuation(s[2])) return FX_TEXT_INVALID_CONTINUATION;
        v = (v << 6) | (s[2] & 0x3F);
        if (!fx_text_utf8_is_continuation(s[3])) return FX_TEXT_INVALID_CONTINUATION;
        v = (v << 6) | (s[3] & 0x3F);
        if (v < 0x10000) return FX_TEXT_OVERLONG_ENCODING;
        if (v > FX_TEXT_MAX_CODEPOINT) return FX_TEXT_CODEPOINT_TOO_LARGE;
        break;
    }
    *cp = v;
    *n_out = n;
    return FX_TEXT_OK;
}
/* A bad sequence is U+FFFD and one byte; false only for no bytes at all. */
FX_TEXT_API bool fx_text_utf8_decode_lossy(const uint8_t *s, size_t len, uint32_t *cp, unsigned *n) {
    if (len == 0) return false;
    if (s[0] < 0x80) {
        *cp = s[0];
        *n = 1;
        return true;
    }
    if (fx_text_utf8_decode(s, len, cp, n) != FX_TEXT_OK) {
        *cp = FX_TEXT_REPLACEMENT;
        *n = 1;
    }
    return true;
}
/* The first index from i whose byte is not ASCII, len when there is none:
 * a block of sixteen, then thirty-two bytes a step while all of them are,
 * then the place in the block from its mask, so a run of ASCII costs a
 * load or two and not a test per byte. */
FX_TEXT_API size_t fx_text_utf8_ascii_end(const uint8_t *s, size_t len, size_t i) {
#if defined(FX_TEXT_VECTORS)
    fx_text_v16 high = FX_TEXT_SPLAT16(0x80);
    /* Most runs between other scripts are a word or two: one block first. */
    if (i + 16 <= len) {
        unsigned k = fx_text_mask_first(fx_text_load16(s + i) & high);
        if (k < 16) return i + k;
        i += 16;
    }
    for (; i + 32 <= len; i += 32)
        if (fx_text_block_has_high(s + i) || fx_text_block_has_high(s + i + 16)) break;
    for (; i + 16 <= len; i += 16) {
        unsigned k = fx_text_mask_first(fx_text_load16(s + i) & high);
        if (k < 16) return i + k;
    }
#endif
    for (; i + 8 <= len; i += 8) {
        uint64_t h = fx_text_load64(s + i) & FX_TEXT_HIGHS;
        if (h) return i + (fx_text_ctz64(h) >> 3);
    }
    while (i < len && s[i] < 0x80) i++;
    return i;
}
/* The length of the well-formed sequence of two to four bytes s starts
 * with, 0 when it starts none: Unicode's table 3-7, which is exactly what
 * fx_text_utf8_decode accepts (no overlong form, no surrogate, nothing past
 * U+10FFFF), as ranges on the second byte instead of a decode. */
FX_TEXT_API unsigned fx_text_utf8_valid_multibyte(const uint8_t *s, size_t len) {
    uint8_t b0 = s[0];
    if (b0 < 0xC2) return 0;
    if (b0 < 0xE0) return len >= 2 && fx_text_utf8_is_continuation(s[1]) ? 2u : 0u;
    if (b0 < 0xF0) {
        if (len < 3) return 0;
        uint8_t lo = b0 == 0xE0 ? 0xA0 : 0x80, hi = b0 == 0xED ? 0x9F : 0xBF;
        return s[1] >= lo && s[1] <= hi && fx_text_utf8_is_continuation(s[2]) ? 3u : 0u;
    }
    if (b0 < 0xF5) {
        if (len < 4) return 0;
        uint8_t lo = b0 == 0xF0 ? 0x90 : 0x80, hi = b0 == 0xF4 ? 0x8F : 0xBF;
        return s[1] >= lo && s[1] <= hi && fx_text_utf8_is_continuation(s[2]) && fx_text_utf8_is_continuation(s[3]) ? 4u : 0u;
    }
    return 0;
}
FX_TEXT_API bool fx_text_utf8_validate(const uint8_t *s, size_t len) {
    size_t i = 0;
    while (i < len) {
        if (s[i] < 0x80) {
            i = fx_text_utf8_ascii_end(s, len, i + 1);
            continue;
        }
        unsigned n = fx_text_utf8_valid_multibyte(s + i, len - i);
        if (n == 0) return false;
        i += n;
    }
    return true;
}
/* Runs of ASCII a block at a time; anything else checked as validate
 * checks it, and decoded only to name what is wrong with it. */
FX_TEXT_API fx_text_status fx_text_utf8_count(const uint8_t *s, size_t len, size_t *count) {
    size_t i = 0, k = 0;
    uint32_t cp;
    unsigned n;
    while (i < len) {
        if (s[i] < 0x80) {
            size_t end = fx_text_utf8_ascii_end(s, len, i + 1);
            k += end - i;
            i = end;
            continue;
        }
        n = fx_text_utf8_valid_multibyte(s + i, len - i);
        if (n == 0) return fx_text_utf8_decode(s + i, len - i, &cp, &n);
        i += n;
        k++;
    }
    *count = k;
    return FX_TEXT_OK;
}
FX_TEXT_API bool fx_text_utf8_is_boundary(const uint8_t *s, size_t len, size_t index) {
    if (index == 0 || index == len) return true;
    if (index > len) return false;
    return !fx_text_utf8_is_continuation(s[index]);
}
FX_TEXT_API size_t fx_text_utf8_floor_boundary(const uint8_t *s, size_t len, size_t index) {
    size_t i = index < len ? index : len;
    while (i > 0 && i < len && fx_text_utf8_is_continuation(s[i])) i--;
    return i;
}
FX_TEXT_API size_t fx_text_utf8_ceil_boundary(const uint8_t *s, size_t len, size_t index) {
    size_t i = index < len ? index : len;
    while (i < len && fx_text_utf8_is_continuation(s[i])) i++;
    return i;
}
/* Where codepoint number `which` starts; FX_TEXT_NOT_FOUND past the end. */
FX_TEXT_API fx_text_status fx_text_utf8_byte_index_of_codepoint(const uint8_t *s, size_t len, size_t which, size_t *index) {
    size_t i = 0, k = 0;
    uint32_t cp;
    unsigned n;
    for (;;) {
        if (k == which) {
            *index = i;
            return FX_TEXT_OK;
        }
        if (i >= len) return FX_TEXT_NOT_FOUND;
        if (s[i] < 0x80) {
            size_t run = fx_text_utf8_ascii_end(s, len, i + 1) - i;
            if (run > which - k) run = which - k;
            i += run;
            k += run;
            continue;
        }
        fx_text_status st = fx_text_utf8_decode(s + i, len - i, &cp, &n);
        if (st != FX_TEXT_OK) return st;
        i += n;
        k++;
    }
}

/* ------------------------------------------------------------------------
 * Wyhash: Zig's std.hash.Wyhash.hash, bit for bit
 * --------------------------------------------------------------------- */

FX_TEXT_API uint64_t fx_text_read_le(const uint8_t *p, unsigned bytes) {
    uint64_t v = 0;
    for (unsigned i = 0; i < bytes; i++) v |= (uint64_t)p[i] << (8 * i);
    return v;
}
/* The 128-bit product, low half in *a and high in *b. */
FX_TEXT_API void fx_text_wy_mum(uint64_t *a, uint64_t *b) {
#if defined(__SIZEOF_INT128__)
    unsigned __int128 p = (unsigned __int128)*a * *b;
    *a = (uint64_t)p;
    *b = (uint64_t)(p >> 64);
#else
    uint64_t x = *a, y = *b;
    uint64_t xl = x & 0xFFFFFFFFu, xh = x >> 32, yl = y & 0xFFFFFFFFu, yh = y >> 32;
    uint64_t ll = xl * yl, lh = xl * yh, hl = xh * yl, hh = xh * yh;
    uint64_t mid = (ll >> 32) + (lh & 0xFFFFFFFFu) + (hl & 0xFFFFFFFFu);
    *a = (ll & 0xFFFFFFFFu) | (mid << 32);
    *b = hh + (lh >> 32) + (hl >> 32) + (mid >> 32);
#endif
}
FX_TEXT_API uint64_t fx_text_wy_mix(uint64_t a, uint64_t b) {
    fx_text_wy_mum(&a, &b);
    return a ^ b;
}
FX_TEXT_API uint64_t fx_text_wyhash(uint64_t seed, const uint8_t *s, size_t len) {
    static const uint64_t secret[4] = { 0xa0761d6478bd642fu, 0xe7037ed1a0b428dbu, 0x8ebc6af09c88c6e3u, 0x589965cc75374cc3u };
    uint64_t state0 = seed ^ fx_text_wy_mix(seed ^ secret[0], secret[1]);
    uint64_t state1 = state0, state2 = state0, a, b;
    if (len <= 16) {
        if (len >= 4) {
            size_t end = len - 4, quarter = (len >> 3) << 2;
            a = (fx_text_load32(s) << 32) | fx_text_load32(s + quarter);
            b = (fx_text_load32(s + end) << 32) | fx_text_load32(s + end - quarter);
        } else if (len > 0) {
            a = ((uint64_t)s[0] << 16) | ((uint64_t)s[len >> 1] << 8) | s[len - 1];
            b = 0;
        } else {
            a = 0;
            b = 0;
        }
    } else {
        size_t i = 0;
        if (len >= 48) {
            while (i + 48 < len) {
                state0 = fx_text_wy_mix(fx_text_load64(s + i) ^ secret[1], fx_text_load64(s + i + 8) ^ state0);
                state1 = fx_text_wy_mix(fx_text_load64(s + i + 16) ^ secret[2], fx_text_load64(s + i + 24) ^ state1);
                state2 = fx_text_wy_mix(fx_text_load64(s + i + 32) ^ secret[3], fx_text_load64(s + i + 40) ^ state2);
                i += 48;
            }
            state0 ^= state1 ^ state2;
        }
        const uint8_t *in = s + i;
        size_t in_len = len - i, j = 0;
        while (j + 16 < in_len) {
            state0 = fx_text_wy_mix(fx_text_load64(in + j) ^ secret[1], fx_text_load64(in + j + 8) ^ state0);
            j += 16;
        }
        a = fx_text_load64(s + len - 16);
        b = fx_text_load64(s + len - 8);
    }
    a ^= secret[1];
    b ^= state0;
    fx_text_wy_mum(&a, &b);
    return fx_text_wy_mix(a ^ secret[0] ^ (uint64_t)len, b ^ secret[1]);
}

/* ------------------------------------------------------------------------
 * Parser steps: input and *index, as a cursor has them
 * --------------------------------------------------------------------- */

FX_TEXT_API size_t fx_text_skip_whitespace(const uint8_t *s, size_t len, size_t index) { return fx_text_scan_whitespace(s, len, index); }
FX_TEXT_API size_t fx_text_take_while_any(const uint8_t *s, size_t len, size_t index, const uint8_t *set, size_t set_len) {
    while (index < len && fx_text_contains_byte(set, set_len, s[index])) index++;
    return index;
}
FX_TEXT_API size_t fx_text_take_until_any(const uint8_t *s, size_t len, size_t index, const uint8_t *set, size_t set_len) {
    while (index < len && !fx_text_contains_byte(set, set_len, s[index])) index++;
    return index;
}
/* A letter or an underscore, then letters, digits and underscores. */
FX_TEXT_API bool fx_text_take_identifier(const uint8_t *s, size_t len, size_t *index) {
    size_t i = *index;
    if (i >= len || !fx_text_has_class(s[i], FX_TEXT_CLASS_ALPHA | FX_TEXT_CLASS_UNDERSCORE)) return false;
    *index = fx_text_scan_ident(s, len, i + 1);
    return true;
}
/* Between two `quote`s, a backslash escaping the byte after it: FX_TEXT_OK with
 * the body, FX_TEXT_NOT_FOUND when not at a quote, FX_TEXT_UNEXPECTED_END when it
 * never closes (*index is then left alone). */
FX_TEXT_API fx_text_status fx_text_take_quoted(const uint8_t *s, size_t len, size_t *index, uint8_t quote, fx_text_span *body) {
    size_t i = *index;
    if (i >= len || s[i] != quote) return FX_TEXT_NOT_FOUND;
    i++;
    size_t start = i;
    while (i < len) {
        uint8_t c = s[i];
        if (c == '\\') {
            i += i + 1 < len ? 2 : 1;
            continue;
        }
        if (c == quote) {
            *body = fx_text_span_make(start, i - start);
            *index = i + 1;
            return FX_TEXT_OK;
        }
        i++;
    }
    return FX_TEXT_UNEXPECTED_END;
}
/* Line and column of a byte offset, both from one; columns in codepoints. */
FX_TEXT_API void fx_text_location(const uint8_t *s, size_t len, size_t offset, size_t *line, size_t *column) {
    size_t upto = offset < len ? offset : len, l = 1, line_start = 0, col = 1, i = 0;
    for (size_t k = 0; k < upto; k++) {
        if (s[k] == '\n') {
            l++;
            line_start = k + 1;
        }
    }
    i = line_start;
    uint32_t cp;
    unsigned n;
    while (fx_text_utf8_decode_lossy(s + i, upto - i, &cp, &n)) {
        i += n;
        col++;
    }
    *line = l;
    *column = col;
}
/* The line `index` is on, without its line ending. */
FX_TEXT_API fx_text_span fx_text_current_line(const uint8_t *s, size_t len, size_t index) {
    size_t i = index < len ? index : len, start = 0, end = len, at;
    if (fx_text_find_scalar_last(s, i, '\n', &at)) start = at + 1;
    if (fx_text_find_scalar_pos(s, len, i, '\n', &at)) end = at;
    return fx_text_span_make(start, fx_text_chomp(s + start, end - start));
}

/* ------------------------------------------------------------------------
 * Numbers
 * --------------------------------------------------------------------- */

/* 0-9, then a/A as 10 up to z/Z as 35; -1 for anything else. */
FX_TEXT_API int fx_text_digit_value(uint8_t c) {
    if (c >= '0' && c <= '9') return c - '0';
    if (c >= 'a' && c <= 'z') return c - 'a' + 10;
    if (c >= 'A' && c <= 'Z') return c - 'A' + 10;
    return -1;
}

/* base: 0 for "decimal unless a 0b, 0o or 0x prefix says otherwise", or 2,
 * 8, 10 or 16 (a matching prefix is still skipped). */
typedef struct fx_text_int_options {
    uint32_t base;
    bool allow_sign, allow_underscores;
} fx_text_int_options;

/* The widest integer the scanner works in: 128 bits where the compiler has
 * them (every target the engine builds for), 64 elsewhere. */
#if defined(__SIZEOF_INT128__)
typedef unsigned __int128 fx_text_uwide;
typedef __int128 fx_text_swide;
#  define FX_TEXT_WIDE_BITS 128u
#else
typedef uint64_t fx_text_uwide;
typedef int64_t fx_text_swide;
#  define FX_TEXT_WIDE_BITS 64u
#endif

/* acc * r + d (or, negative, acc * r - d), false when it leaves the type's
 * range. With the compiler's overflow builtins there is no division, which
 * for 128 bits would be a call per digit. Written once, for 64 bits and for
 * the wide type. */
#if defined(__GNUC__) || defined(__clang__)
#define FX_TEXT_INT_STEPS(NAME_U, NAME_S, UT, ST)                                                                    \
    FX_TEXT_API bool NAME_U(UT acc, UT r, UT d, UT max, UT *out) {                                                   \
        UT t;                                                                                                    \
        if (__builtin_mul_overflow(acc, r, &t) || __builtin_add_overflow(t, d, &t) || t > max) return false;     \
        *out = t;                                                                                                \
        return true;                                                                                             \
    }                                                                                                            \
    FX_TEXT_API bool NAME_S(ST acc, ST r, ST d, bool negative, ST min, ST max, ST *out) {                            \
        ST t;                                                                                                    \
        if (__builtin_mul_overflow(acc, r, &t)) return false;                                                    \
        if (negative ? __builtin_sub_overflow(t, d, &t) : __builtin_add_overflow(t, d, &t)) return false;        \
        if (t < min || t > max) return false;                                                                    \
        *out = t;                                                                                                \
        return true;                                                                                             \
    }
#else
#define FX_TEXT_INT_STEPS(NAME_U, NAME_S, UT, ST)                                                                    \
    FX_TEXT_API bool NAME_U(UT acc, UT r, UT d, UT max, UT *out) {                                                   \
        if (acc > (max - d) / r) return false;                                                                   \
        *out = acc * r + d;                                                                                      \
        return true;                                                                                             \
    }                                                                                                            \
    FX_TEXT_API bool NAME_S(ST acc, ST r, ST d, bool negative, ST min, ST max, ST *out) {                            \
        if (negative ? acc < (min + d) / r : acc > (max - d) / r) return false;                                  \
        *out = negative ? acc * r - d : acc * r + d;                                                             \
        return true;                                                                                             \
    }
#endif
FX_TEXT_INT_STEPS(fx_text_int_step_u64, fx_text_int_step_s64, uint64_t, int64_t)
FX_TEXT_INT_STEPS(fx_text_int_step_unsigned, fx_text_int_step_signed, fx_text_uwide, fx_text_swide)

/* An integer of `bits` bits, signed or not, off the front: its value as the
 * two's-complement bits of UT in *value, and how many bytes it took.
 * Overflow is reported for any digit that does not fit the type, and for a
 * radix that does not, as Zig's does. One body, for 64 bits and for wide. */
#define FX_TEXT_SCAN_INT_BODY(UT, ST, WBITS, STEP_U, STEP_S)                                                         \
    {                                                                                                            \
        size_t i = 0;                                                                                            \
        bool negative = false;                                                                                   \
        if (i < len && (s[i] == '+' || s[i] == '-')) {                                                           \
            if (!o.allow_sign) return FX_TEXT_INVALID_CHARACTER;                                                     \
            negative = s[i] == '-';                                                                              \
            i++;                                                                                                 \
        }                                                                                                        \
        if (negative && !is_signed) return FX_TEXT_INVALID_CHARACTER;                                                \
        uint32_t base = o.base ? o.base : 10;                                                                    \
        bool have_fallback = false;                                                                              \
        size_t fallback = 0;                                                                                     \
        if (i + 1 < len && s[i] == '0') {                                                                        \
            uint8_t m = fx_text_to_lower(s[i + 1]);                                                                  \
            uint32_t detected = m == 'b' ? 2 : m == 'o' ? 8 : m == 'x' ? 16 : 0;                                 \
            if (detected && (o.base == 0 || o.base == detected)) {                                               \
                base = detected;                                                                                 \
                have_fallback = true;                                                                            \
                fallback = i + 1;                                                                                \
                i += 2;                                                                                          \
            }                                                                                                    \
        }                                                                                                        \
        ST smin = 0, smax = 0;                                                                                   \
        UT umax = 0;                                                                                             \
        if (is_signed) {                                                                                         \
            smax = bits >= (WBITS) ? (ST)(~(UT)0 >> 1) : (ST)((((UT)1) << (bits - 1)) - 1);                      \
            smin = -smax - 1;                                                                                    \
        } else {                                                                                                 \
            umax = bits >= (WBITS) ? ~(UT)0 : ((((UT)1) << bits) - 1);                                           \
        }                                                                                                        \
        UT uacc = 0;                                                                                             \
        ST sacc = 0;                                                                                             \
        size_t digits = 0;                                                                                       \
        bool last_was_digit = false;                                                                             \
        for (; i < len; i++) {                                                                                   \
            uint8_t c = s[i];                                                                                    \
            if (c == '_') {                                                                                      \
                if (!o.allow_underscores || !last_was_digit) break;                                              \
                last_was_digit = false;                                                                          \
                continue;                                                                                        \
            }                                                                                                    \
            int dv = fx_text_digit_value(c);                                                                         \
            if (dv < 0 || (uint32_t)dv >= base) break;                                                           \
            if (is_signed) {                                                                                     \
                ST d = (ST)dv, r = (ST)base;                                                                     \
                if (d > smax || r > smax) return FX_TEXT_OVERFLOW;                                                   \
                if (!STEP_S(sacc, r, d, negative, smin, smax, &sacc)) return FX_TEXT_OVERFLOW;                       \
            } else {                                                                                             \
                UT d = (UT)dv, r = (UT)base;                                                                     \
                if (d > umax || r > umax) return FX_TEXT_OVERFLOW;                                                   \
                if (!STEP_U(uacc, r, d, umax, &uacc)) return FX_TEXT_OVERFLOW;                                       \
            }                                                                                                    \
            digits++;                                                                                            \
            last_was_digit = true;                                                                               \
        }                                                                                                        \
        if (digits == 0) {                                                                                       \
            if (have_fallback) {                                                                                 \
                *value = 0;                                                                                      \
                *consumed = fallback;                                                                            \
                return FX_TEXT_OK;                                                                                   \
            }                                                                                                    \
            return FX_TEXT_NO_DIGITS;                                                                                \
        }                                                                                                        \
        if (!last_was_digit) i--;                                                                                \
        *value = is_signed ? (UT)sacc : uacc;                                                                    \
        *consumed = i;                                                                                           \
        return FX_TEXT_OK;                                                                                           \
    }

/* Up to 64 bits, in 64-bit arithmetic. */
FX_TEXT_API fx_text_status fx_text_scan_int(const uint8_t *s, size_t len, uint32_t bits, bool is_signed, fx_text_int_options o,
                                uint64_t *value, size_t *consumed)
    FX_TEXT_SCAN_INT_BODY(uint64_t, int64_t, 64u, fx_text_int_step_u64, fx_text_int_step_s64)

/* Up to FX_TEXT_WIDE_BITS bits, in the wide type. */
FX_TEXT_API fx_text_status fx_text_scan_int_wide(const uint8_t *s, size_t len, uint32_t bits, bool is_signed, fx_text_int_options o,
                                     fx_text_uwide *value, size_t *consumed)
    FX_TEXT_SCAN_INT_BODY(fx_text_uwide, fx_text_swide, FX_TEXT_WIDE_BITS, fx_text_int_step_unsigned, fx_text_int_step_signed)

typedef struct fx_text_float_options {
    bool allow_sign, allow_underscores, allow_special;
} fx_text_float_options;

/* A run of digits from start, underscores between them if allowed. */
FX_TEXT_API size_t fx_text_digit_run(const uint8_t *s, size_t len, size_t start, bool allow_underscores, size_t *digits) {
    size_t i = start, n = 0;
    bool last_was_digit = false;
    for (; i < len; i++) {
        if (fx_text_is_digit(s[i])) {
            n++;
            last_was_digit = true;
        } else if (s[i] == '_' && allow_underscores && last_was_digit) {
            last_was_digit = false;
        } else {
            break;
        }
    }
    if (!last_was_digit && n > 0) i--;
    *digits = n;
    return i;
}
/* Where a float's text at the front ends, sign, special word, exponent and
 * all: s[0 .. *consumed] is what a float parser is to read. */
FX_TEXT_API fx_text_status fx_text_scan_float_text(const uint8_t *s, size_t len, fx_text_float_options o, size_t *consumed) {
    size_t i = 0;
    if (i < len && (s[i] == '+' || s[i] == '-')) {
        if (!o.allow_sign) return FX_TEXT_INVALID_CHARACTER;
        i++;
    }
    if (o.allow_special) {
        size_t n = 0;
        if (fx_text_starts_with_ignore_case(s + i, len - i, (const uint8_t *)"infinity", 8)) n = 8;
        else if (fx_text_starts_with_ignore_case(s + i, len - i, (const uint8_t *)"inf", 3)) n = 3;
        else if (fx_text_starts_with_ignore_case(s + i, len - i, (const uint8_t *)"nan", 3)) n = 3;
        if (n) {
            *consumed = i + n;
            return FX_TEXT_OK;
        }
    }
    size_t digits, frac_digits, exp_digits;
    i = fx_text_digit_run(s, len, i, o.allow_underscores, &digits);
    if (i < len && s[i] == '.') {
        size_t end = fx_text_digit_run(s, len, i + 1, o.allow_underscores, &frac_digits);
        if (frac_digits > 0 || digits > 0) {
            i = end;
            digits += frac_digits;
        }
    }
    if (digits == 0) return FX_TEXT_NO_DIGITS;
    if (i < len && (s[i] == 'e' || s[i] == 'E')) {
        size_t j = i + 1;
        if (j < len && (s[j] == '+' || s[j] == '-')) j++;
        size_t end = fx_text_digit_run(s, len, j, o.allow_underscores, &exp_digits);
        if (exp_digits > 0) i = end;
    }
    *consumed = i;
    return FX_TEXT_OK;
}
/* "true" or "false" at the front, either case: 1 or 0, and its length. */
FX_TEXT_API bool fx_text_scan_bool(const uint8_t *s, size_t len, bool *value, size_t *consumed) {
    if (fx_text_starts_with_ignore_case(s, len, (const uint8_t *)"true", 4)) {
        *value = true;
        *consumed = 4;
        return true;
    }
    if (fx_text_starts_with_ignore_case(s, len, (const uint8_t *)"false", 5)) {
        *value = false;
        *consumed = 5;
        return true;
    }
    return false;
}

/* ------------------------------------------------------------------------
 * Paths: '/' or '\\' between components, '/' written
 * --------------------------------------------------------------------- */

FX_TEXT_API bool fx_text_path_is_separator(uint8_t c) { return c == '/' || c == '\\'; }
FX_TEXT_API bool fx_text_path_is_absolute(const uint8_t *p, size_t len) { return len > 0 && fx_text_path_is_separator(p[0]); }
FX_TEXT_API bool fx_text_path_last_separator(const uint8_t *p, size_t len, size_t *at) {
    for (size_t i = len; i > 0; i--) {
        if (fx_text_path_is_separator(p[i - 1])) {
            *at = i - 1;
            return true;
        }
    }
    return false;
}
FX_TEXT_API fx_text_span fx_text_path_basename(const uint8_t *p, size_t len) {
    size_t end = len, cut;
    while (end > 0 && fx_text_path_is_separator(p[end - 1])) end--;
    size_t start = fx_text_path_last_separator(p, end, &cut) ? cut + 1 : 0;
    return fx_text_span_make(start, end - start);
}
/* False for a path of one component; the root stays "/". */
FX_TEXT_API bool fx_text_path_dirname(const uint8_t *p, size_t len, fx_text_span *out) {
    size_t end = len, cut;
    while (end > 0 && fx_text_path_is_separator(p[end - 1])) end--;
    if (!fx_text_path_last_separator(p, end, &cut)) return false;
    *out = fx_text_span_make(0, cut == 0 ? 1 : cut);
    return true;
}
/* With its dot; empty for none, and for a name that only starts with one. */
FX_TEXT_API fx_text_span fx_text_path_extension(const uint8_t *p, size_t len) {
    fx_text_span base = fx_text_path_basename(p, len);
    if (base.len == 0) return fx_text_span_make(base.start, 0);
    size_t dot;
    if (!fx_text_find_scalar_last(p + base.start, base.len, '.', &dot) || dot == 0) return fx_text_span_make(base.start + base.len, 0);
    return fx_text_span_make(base.start + dot, base.len - dot);
}
FX_TEXT_API fx_text_span fx_text_path_stem(const uint8_t *p, size_t len) {
    fx_text_span base = fx_text_path_basename(p, len);
    fx_text_span ext = fx_text_path_extension(p, len);
    return fx_text_span_make(base.start, base.len - ext.len);
}
FX_TEXT_API bool fx_text_path_has_extension(const uint8_t *p, size_t len, const uint8_t *ext, size_t ext_len) {
    fx_text_span actual = fx_text_path_extension(p, len);
    if (actual.len == 0) return ext_len == 0;
    if (ext_len > 0 && ext[0] == '.') return fx_text_eql_ignore_case(p + actual.start, actual.len, ext, ext_len);
    return fx_text_eql_ignore_case(p + actual.start + 1, actual.len - 1, ext, ext_len);
}
FX_TEXT_API bool fx_text_path_component_next(const uint8_t *p, size_t len, size_t *index, fx_text_span *out) {
    size_t i = *index;
    while (i < len && fx_text_path_is_separator(p[i])) i++;
    if (i >= len) {
        *index = i;
        return false;
    }
    size_t start = i;
    while (i < len && !fx_text_path_is_separator(p[i])) i++;
    *index = i;
    *out = fx_text_span_make(start, i - start);
    return true;
}
/* One more part of a join into out, which *written bytes of are used: the
 * part without separators at either end, after a '/'; an empty one adds
 * nothing. */
FX_TEXT_API fx_text_status fx_text_path_join_part(uint8_t *out, size_t capacity, size_t *written, const uint8_t *part, size_t part_len) {
    static const uint8_t seps[2] = { '/', '\\' };
    fx_text_span t = fx_text_trim(part, part_len, seps, 2);
    if (t.len == 0) return FX_TEXT_OK;
    size_t w = *written;
    if (w != 0) {
        if (w + 1 > capacity) return FX_TEXT_NO_SPACE;
        out[w++] = '/';
    }
    if (w + t.len > capacity) return FX_TEXT_NO_SPACE;
    for (size_t i = 0; i < t.len; i++) out[w + i] = part[t.start + i];
    *written = w + t.len;
    return FX_TEXT_OK;
}
FX_TEXT_API bool fx_text_path_last_component_start(const uint8_t *buf, size_t written, size_t root_len, size_t *start) {
    if (written <= root_len) return false;
    for (size_t i = written; i > root_len; i--) {
        if (buf[i - 1] == '/') {
            *start = i;
            return true;
        }
    }
    *start = root_len;
    return true;
}
/* "." and ".." resolved, separators made single '/'s; ".." past the root of
 * an absolute path is FX_TEXT_ESCAPES_ROOT, and an empty result is ".". */
FX_TEXT_API fx_text_status fx_text_path_normalize(uint8_t *out, size_t capacity, const uint8_t *p, size_t len, size_t *written) {
    bool absolute = fx_text_path_is_absolute(p, len);
    size_t root_len = absolute ? 1 : 0, w = 0, index = 0, start;
    fx_text_span c;
    if (absolute) {
        if (capacity < 1) return FX_TEXT_NO_SPACE;
        out[0] = '/';
        w = 1;
    }
    while (fx_text_path_component_next(p, len, &index, &c)) {
        const uint8_t *cp = p + c.start;
        if (c.len == 1 && cp[0] == '.') continue;
        if (c.len == 2 && cp[0] == '.' && cp[1] == '.') {
            if (fx_text_path_last_component_start(out, w, root_len, &start)) {
                if (!(w - start == 2 && out[start] == '.' && out[start + 1] == '.')) {
                    w = start <= root_len ? root_len : start - 1;
                    continue;
                }
            } else if (absolute) {
                return FX_TEXT_ESCAPES_ROOT;
            }
        }
        if (w > root_len) {
            if (w + 1 > capacity) return FX_TEXT_NO_SPACE;
            out[w++] = '/';
        }
        if (w + c.len > capacity) return FX_TEXT_NO_SPACE;
        for (size_t i = 0; i < c.len; i++) out[w + i] = cp[i];
        w += c.len;
    }
    if (w == 0) {
        if (capacity < 1) return FX_TEXT_NO_SPACE;
        out[0] = '.';
        w = 1;
    }
    *written = w;
    return FX_TEXT_OK;
}

/* ------------------------------------------------------------------------
 * Glob patterns: *, ?, [abc], [a-z], [!x], \x; with cross_separator false,
 * * stays inside a component and ** is any number of them
 * --------------------------------------------------------------------- */

typedef struct fx_text_glob_options {
    bool case_sensitive, cross_separator;
    uint8_t separator;
} fx_text_glob_options;

FX_TEXT_API bool fx_text_glob_eql(uint8_t a, uint8_t b, fx_text_glob_options o) {
    return o.case_sensitive ? a == b : fx_text_to_lower(a) == fx_text_to_lower(b);
}
FX_TEXT_API size_t fx_text_glob_codepoint_len(const uint8_t *t, size_t t_len, size_t index) {
    uint32_t cp;
    unsigned n;
    if (!fx_text_utf8_decode_lossy(t + index, t_len - index, &cp, &n)) return 1;
    return n;
}
FX_TEXT_API bool fx_text_glob_in_range(uint8_t c, uint8_t low, uint8_t high, fx_text_glob_options o) {
    if (o.case_sensitive) return c >= low && c <= high;
    uint8_t lc = fx_text_to_lower(c), uc = fx_text_to_upper(c);
    return (lc >= fx_text_to_lower(low) && lc <= fx_text_to_lower(high)) || (uc >= fx_text_to_upper(low) && uc <= fx_text_to_upper(high));
}
/* A [class] at pattern[open] against one byte; *p_len the pattern it took. */
FX_TEXT_API bool fx_text_glob_class(const uint8_t *pat, size_t p_len, size_t open, uint8_t c, fx_text_glob_options o, size_t *taken) {
    size_t i = open + 1;
    bool negated = false, found = false, first = true;
    if (i < p_len && (pat[i] == '!' || pat[i] == '^')) {
        negated = true;
        i++;
    }
    while (i < p_len) {
        if (pat[i] == ']' && !first) {
            if (found == negated) return false;
            *taken = i + 1 - open;
            return true;
        }
        uint8_t low = pat[i];
        if (low == '\\' && i + 1 < p_len) low = pat[++i];
        i++;
        if (i + 1 < p_len && pat[i] == '-' && pat[i + 1] != ']') {
            uint8_t high = pat[++i];
            if (high == '\\' && i + 1 < p_len) high = pat[++i];
            i++;
            if (fx_text_glob_in_range(c, low, high, o)) found = true;
        } else if (fx_text_glob_eql(low, c, o)) {
            found = true;
        }
        first = false;
    }
    /* Never closed: the '[' is a byte like any other. */
    if (!fx_text_glob_eql('[', c, o)) return false;
    *taken = 1;
    return true;
}
FX_TEXT_API bool fx_text_glob_one(const uint8_t *pat, size_t p_len, size_t p, const uint8_t *t, size_t t_len, size_t ti,
                          fx_text_glob_options o, size_t *p_step, size_t *t_step) {
    switch (pat[p]) {
    case '?':
        *p_step = 1;
        *t_step = fx_text_glob_codepoint_len(t, t_len, ti);
        return true;
    case '[':
        if (!fx_text_glob_class(pat, p_len, p, t[ti], o, p_step)) return false;
        *t_step = 1;
        return true;
    case '\\':
        if (p + 1 >= p_len || !fx_text_glob_eql(pat[p + 1], t[ti], o)) return false;
        *p_step = 2;
        *t_step = 1;
        return true;
    default:
        if (!fx_text_glob_eql(pat[p], t[ti], o)) return false;
        *p_step = 1;
        *t_step = 1;
        return true;
    }
}
/* The bytes that mean something in a pattern; outside a class, every other
 * byte matches only itself. ']' is one only to end a class, but counting it
 * keeps a closed class out of a literal run read from the back. */
FX_TEXT_API bool fx_text_glob_is_meta(uint8_t c) { return c == '*' || c == '?' || c == '[' || c == ']' || c == '\\'; }
/* A quick no, before the matching proper. The bytes before a pattern's first
 * meta byte can only match the text's first bytes, one each, and those after
 * its last can only match the text's last: so the text must start with the
 * one and end with the other, and hold both. True says nothing. */
FX_TEXT_API bool fx_text_glob_ends_fit(const uint8_t *pat, size_t p_len, const uint8_t *t, size_t t_len, fx_text_glob_options o) {
    size_t head = 0;
    while (head < p_len && !fx_text_glob_is_meta(pat[head])) head++;
    if (head > t_len) return false;
    for (size_t k = 0; k < head; k++)
        if (!fx_text_glob_eql(pat[k], t[k], o)) return false;
    /* No meta byte at all: the text is the pattern or it is not. */
    if (head == p_len) return t_len == p_len;
    size_t tail = 0;
    while (tail < p_len - head && !fx_text_glob_is_meta(pat[p_len - 1 - tail])) tail++;
    if (head + tail > t_len) return false;
    for (size_t k = 1; k <= tail; k++)
        if (!fx_text_glob_eql(pat[p_len - k], t[t_len - k], o)) return false;
    return true;
}
/* Where a star's next try can start: the first place from `from` that the
 * byte after the star matches, t_len when there is none. Not for a
 * continuation byte: a step of one codepoint steps over those and never over
 * any other, so every place skipped is one the star would have tried and
 * failed at. */
FX_TEXT_API size_t fx_text_glob_star_next(uint8_t c, const uint8_t *t, size_t t_len, size_t from, fx_text_glob_options o) {
    if (o.case_sensitive || !fx_text_is_alpha(c)) {
        /* A path component is short: a block search only pays past one block. */
        if (t_len - from < 16) {
            while (from < t_len && t[from] != c) from++;
            return from;
        }
        size_t at;
        return fx_text_find_scalar_pos(t, t_len, from, c, &at) ? at : t_len;
    }
    uint8_t lower = fx_text_to_lower(c);
    while (from < t_len && fx_text_to_lower(t[from]) != lower) from++;
    return from;
}
FX_TEXT_API bool fx_text_glob_segment(const uint8_t *pat, size_t p_len, const uint8_t *t, size_t t_len, fx_text_glob_options o) {
    if (!fx_text_glob_ends_fit(pat, p_len, t, t_len, o)) return false;
    size_t p = 0, ti = 0, star_t = 0, ps, ts;
    bool have_star = false, star_skips = false;
    size_t star_p = 0;
    while (ti < t_len) {
        if (p < p_len && pat[p] == '*') {
            while (p < p_len && pat[p] == '*') p++;
            /* A star that ends the pattern takes whatever is left. */
            if (p == p_len) return true;
            have_star = true;
            star_p = p;
            star_t = ti;
            /* A literal byte after it: straight to where that is. */
            star_skips = !fx_text_utf8_is_continuation(pat[p]) && pat[p] != '?' && pat[p] != '[' && pat[p] != '\\';
            if (star_skips) {
                star_t = fx_text_glob_star_next(pat[p], t, t_len, star_t, o);
                if (star_t >= t_len) return false;
                ti = star_t;
            }
            continue;
        }
        if (p < p_len && fx_text_glob_one(pat, p_len, p, t, t_len, ti, o, &ps, &ts)) {
            p += ps;
            ti += ts;
            continue;
        }
        if (!have_star || star_t >= t_len) return false;
        star_t += fx_text_glob_codepoint_len(t, t_len, star_t);
        if (star_skips) {
            star_t = fx_text_glob_star_next(pat[star_p], t, t_len, star_t, o);
            if (star_t >= t_len) return false;
        }
        p = star_p;
        ti = star_t;
    }
    while (p < p_len && pat[p] == '*') p++;
    return p == p_len;
}
FX_TEXT_API bool fx_text_glob_next_component(const uint8_t *s, size_t len, size_t *offset, uint8_t sep, fx_text_span *out) {
    size_t i = *offset;
    while (i < len && s[i] == sep) i++;
    if (i >= len) {
        *offset = i;
        return false;
    }
    size_t start = i;
    while (i < len && s[i] != sep) i++;
    *offset = i;
    *out = fx_text_span_make(start, i - start);
    return true;
}
/* fx_text_glob_ends_fit for paths, at the end only. A last component that is
 * not "**" can only match the text's last, so its literal tail must end the
 * text, trailing separators aside: a filter on an extension turns most paths
 * away here. (The head is not worth it: the first component's match finds
 * a wrong one as soon.) */
FX_TEXT_API bool fx_text_glob_path_tail_fits(const uint8_t *pat, size_t p_len, const uint8_t *t, size_t t_len, fx_text_glob_options o) {
    uint8_t sep = o.separator;
    size_t p_end = p_len, t_end = t_len;
    while (p_end > 0 && pat[p_end - 1] == sep) p_end--;
    size_t k = p_end;
    while (k > 0 && pat[k - 1] != sep && !fx_text_glob_is_meta(pat[k - 1])) k--;
    if (k == p_end) return true;
    while (t_end > 0 && t[t_end - 1] == sep) t_end--;
    size_t tail = p_end - k;
    if (tail > t_end) return false;
    for (size_t j = 1; j <= tail; j++)
        if (!fx_text_glob_eql(pat[p_end - j], t[t_end - j], o)) return false;
    return true;
}
FX_TEXT_API bool fx_text_glob_components(const uint8_t *pat, size_t p_len, const uint8_t *t, size_t t_len, fx_text_glob_options o) {
    if (!fx_text_glob_path_tail_fits(pat, p_len, t, t_len, o)) return false;
    size_t p_off = 0, t_off = 0, star_p = 0, star_t = 0;
    bool have_star = false;
    fx_text_span tc, pc;
    for (;;) {
        size_t t_next = t_off;
        if (!fx_text_glob_next_component(t, t_len, &t_next, o.separator, &tc)) break;
        size_t p_next = p_off;
        if (fx_text_glob_next_component(pat, p_len, &p_next, o.separator, &pc)) {
            if (pc.len == 2 && pat[pc.start] == '*' && pat[pc.start + 1] == '*') {
                p_off = p_next;
                have_star = true;
                star_p = p_next;
                star_t = t_off;
                continue;
            }
            if (fx_text_glob_segment(pat + pc.start, pc.len, t + tc.start, tc.len, o)) {
                p_off = p_next;
                t_off = t_next;
                continue;
            }
        }
        if (!have_star) return false;
        size_t skip = star_t;
        if (!fx_text_glob_next_component(t, t_len, &skip, o.separator, &tc)) return false;
        star_t = skip;
        t_off = skip;
        p_off = star_p;
    }
    while (fx_text_glob_next_component(pat, p_len, &p_off, o.separator, &pc)) {
        if (!(pc.len == 2 && pat[pc.start] == '*' && pat[pc.start + 1] == '*')) return false;
    }
    return true;
}
FX_TEXT_API bool fx_text_glob_match(const uint8_t *pat, size_t p_len, const uint8_t *t, size_t t_len, fx_text_glob_options o) {
    return o.cross_separator ? fx_text_glob_segment(pat, p_len, t, t_len, o) : fx_text_glob_components(pat, p_len, t, t_len, o);
}

/* ------------------------------------------------------------------------
 * Fuzzy matching
 * --------------------------------------------------------------------- */

FX_TEXT_API bool fx_text_fuzzy_eql(uint8_t a, uint8_t b, bool case_sensitive) {
    return case_sensitive ? a == b : fx_text_to_lower(a) == fx_text_to_lower(b);
}
FX_TEXT_API bool fx_text_fuzzy_word_start(const uint8_t *h, size_t i) {
    if (i == 0) return true;
    uint8_t prev = h[i - 1], cur = h[i];
    if (prev == '_' || prev == '-' || prev == '.' || prev == '/' || prev == ' ') return true;
    return fx_text_is_lower(prev) && fx_text_is_upper(cur);
}
/* How well needle's bytes appear in order in haystack; false when they do
 * not all appear. Higher is better: consecutive runs, word starts and an
 * early start score, gaps and unmatched tail cost. */
FX_TEXT_API bool fx_text_fuzzy_score(const uint8_t *needle, size_t n_len, const uint8_t *h, size_t h_len, bool case_sensitive, int32_t *out) {
    if (n_len == 0) {
        *out = 0;
        return true;
    }
    if (n_len > h_len) return false;
    int32_t total = 0;
    size_t hi = 0, prev = 0;
    bool have_prev = false;
    for (size_t k = 0; k < n_len; k++) {
        while (hi < h_len && !fx_text_fuzzy_eql(needle[k], h[hi], case_sensitive)) hi++;
        if (hi >= h_len) return false;
        total += 16;
        if (hi == 0) total += 20;
        if (fx_text_fuzzy_word_start(h, hi)) total += 30;
        if (have_prev) {
            if (hi == prev + 1) {
                total += 15;
            } else {
                size_t gap = hi - prev - 1;
                total += -4 * (int32_t)(gap < 32 ? gap : 32);
            }
        }
        prev = hi;
        have_prev = true;
        hi++;
    }
    size_t tail = h_len - n_len;
    total += -1 * (int32_t)(tail < 64 ? tail : 64);
    *out = total;
    return true;
}
typedef struct fx_text_ranked { size_t index; int32_t score; } fx_text_ranked;
/* A candidate into out, kept best first, *count of capacity used: in when
 * there is room or it beats the worst, which it then replaces. */
FX_TEXT_API void fx_text_rank_insert(fx_text_ranked *out, size_t *count, size_t capacity, size_t index, int32_t score) {
    size_t n = *count;
    if (capacity == 0) return;
    if (n < capacity) {
        out[n].index = index;
        out[n].score = score;
        n++;
    } else if (score > out[n - 1].score) {
        out[n - 1].index = index;
        out[n - 1].score = score;
    } else {
        return;
    }
    for (size_t j = n - 1; j > 0 && out[j].score > out[j - 1].score; j--) {
        fx_text_ranked t = out[j];
        out[j] = out[j - 1];
        out[j - 1] = t;
    }
    *count = n;
}
/* Levenshtein distance, given up past max: FX_TEXT_OK with it, FX_TEXT_NOT_FOUND
 * past max, FX_TEXT_INPUT_TOO_LONG past FX_TEXT_MAX_DISTANCE_LEN bytes. */
FX_TEXT_API fx_text_status fx_text_edit_distance(const uint8_t *a, size_t a_len, const uint8_t *b, size_t b_len, size_t max, size_t *out) {
    const uint8_t *sh = a_len <= b_len ? a : b, *lo = a_len <= b_len ? b : a;
    size_t s_len = a_len <= b_len ? a_len : b_len, l_len = a_len <= b_len ? b_len : a_len;
    if (l_len > FX_TEXT_MAX_DISTANCE_LEN) return FX_TEXT_INPUT_TOO_LONG;
    if (l_len - s_len > max) return FX_TEXT_NOT_FOUND;
    if (s_len == 0) {
        if (l_len > max) return FX_TEXT_NOT_FOUND;
        *out = l_len;
        return FX_TEXT_OK;
    }
    size_t row[FX_TEXT_MAX_DISTANCE_LEN + 1];
    for (size_t i = 0; i <= s_len; i++) row[i] = i;
    for (size_t i = 1; i <= l_len; i++) {
        size_t diag = row[0];
        row[0] = i;
        size_t best = row[0];
        for (size_t j = 1; j <= s_len; j++) {
            size_t cost = lo[i - 1] == sh[j - 1] ? 0 : 1;
            size_t sub = diag + cost, ins = row[j] + 1, del = row[j - 1] + 1;
            diag = row[j];
            size_t m = ins < del ? ins : del;
            row[j] = sub < m ? sub : m;
            if (row[j] < best) best = row[j];
        }
        if (best > max) return FX_TEXT_NOT_FOUND;
    }
    if (row[s_len] > max) return FX_TEXT_NOT_FOUND;
    *out = row[s_len];
    return FX_TEXT_OK;
}
/* One candidate of a closest-match search: the limit tightens to one under
 * the best so far, so only a strictly better candidate replaces it. */
FX_TEXT_API fx_text_status fx_text_closest_step(const uint8_t *needle, size_t n_len, const uint8_t *cand, size_t c_len, size_t index,
                                    size_t max_edits, bool *have, size_t *best_index, size_t *best_distance) {
    size_t limit = max_edits;
    if (*have) {
        size_t tighter = *best_distance > 0 ? *best_distance - 1 : 0;
        if (tighter < limit) limit = tighter;
    }
    size_t d;
    fx_text_status st = fx_text_edit_distance(needle, n_len, cand, c_len, limit, &d);
    if (st == FX_TEXT_NOT_FOUND) return FX_TEXT_OK;
    if (st != FX_TEXT_OK) return st;
    if (!*have || d < *best_distance) {
        *have = true;
        *best_index = index;
        *best_distance = d;
    }
    return FX_TEXT_OK;
}

/* ------------------------------------------------------------------------
 * Word wrapping
 * --------------------------------------------------------------------- */

/* The width of one codepoint, as the caller's font has it. */
typedef uint16_t (*fx_text_measure_fn)(void *context, uint32_t codepoint);

/* Every codepoint one wide. */
FX_TEXT_API uint16_t fx_text_measure_each(void *context, uint32_t codepoint) {
    (void)context;
    (void)codepoint;
    return 1;
}
/* A terminal's: combining marks and zero-width spaces none, East Asian wide
 * and emoji two, everything else one. */
FX_TEXT_API uint16_t fx_text_monospace_width(uint32_t cp) {
    if (cp == 0) return 0;
    if ((cp >= 0x0300 && cp <= 0x036F) || (cp >= 0x200B && cp <= 0x200F) || (cp >= 0xFE00 && cp <= 0xFE0F) ||
        (cp >= 0x20D0 && cp <= 0x20FF)) return 0;
    if ((cp >= 0x1100 && cp <= 0x115F) || (cp >= 0x2E80 && cp <= 0x303E) || (cp >= 0x3041 && cp <= 0x33FF) ||
        (cp >= 0x3400 && cp <= 0x4DBF) || (cp >= 0x4E00 && cp <= 0x9FFF) || (cp >= 0xA000 && cp <= 0xA4CF) ||
        (cp >= 0xAC00 && cp <= 0xD7A3) || (cp >= 0xF900 && cp <= 0xFAFF) || (cp >= 0xFE30 && cp <= 0xFE6F) ||
        (cp >= 0xFF00 && cp <= 0xFF60) || (cp >= 0xFFE0 && cp <= 0xFFE6) || (cp >= 0x1F300 && cp <= 0x1F9FF) ||
        (cp >= 0x20000 && cp <= 0x3FFFD)) return 2;
    return 1;
}
FX_TEXT_API uint16_t fx_text_measure_monospace(void *context, uint32_t cp) {
    (void)context;
    return fx_text_monospace_width(cp);
}
/* The two measures above by what they are, so a line of text is measured
 * inline rather than through the pointer: 1 each, 2 monospace, 0 the
 * caller's own. The widths are the functions' own either way. */
FX_TEXT_API unsigned fx_text_measure_kind(fx_text_measure_fn measure) {
    return measure == fx_text_measure_each ? 1u : measure == fx_text_measure_monospace ? 2u : 0u;
}
FX_TEXT_API uint16_t fx_text_measure_by(unsigned kind, fx_text_measure_fn measure, void *context, uint32_t cp) {
    return kind == 1 ? (uint16_t)1 : kind == 2 ? fx_text_monospace_width(cp) : measure(context, cp);
}
FX_TEXT_API size_t fx_text_measure_text(const uint8_t *s, size_t len, fx_text_measure_fn measure, void *context) {
    size_t total = 0, i = 0;
    uint32_t cp;
    unsigned n;
    switch (fx_text_measure_kind(measure)) {
    case 1:
        /* One a codepoint: the codepoints counted, as fx_text_utf8_count counts
         * them but with a bad byte one of them too. */
        while (fx_text_utf8_decode_lossy(s + i, len - i, &cp, &n)) {
            total += 1;
            i += n;
        }
        return total;
    case 2:
        while (fx_text_utf8_decode_lossy(s + i, len - i, &cp, &n)) {
            total += fx_text_monospace_width(cp);
            i += n;
        }
        return total;
    default:
        while (fx_text_utf8_decode_lossy(s + i, len - i, &cp, &n)) {
            total += measure(context, cp);
            i += n;
        }
        return total;
    }
}
FX_TEXT_API size_t fx_text_wrap_trim_trailing(const uint8_t *s, size_t start, size_t end) {
    while (end > start && (s[end - 1] == ' ' || s[end - 1] == '\t')) end--;
    return end;
}
FX_TEXT_API size_t fx_text_wrap_skip_spaces(const uint8_t *s, size_t len, size_t from) {
    while (from < len && (s[from] == ' ' || s[from] == '\t')) from++;
    return from;
}
/* A line that ends at i, where the character at i does not fit: at the last
 * word end if there is one past start, else mid-word or after the word, as
 * break_long_words says. */
FX_TEXT_API bool fx_text_wrap_break(const uint8_t *s, size_t len, size_t *index, size_t start, size_t i, bool have_word_end,
                            size_t word_end, bool break_long_words, fx_text_span *out) {
    if (have_word_end && word_end > start) {
        *index = fx_text_wrap_skip_spaces(s, len, word_end);
        *out = fx_text_span_make(start, word_end - start);
        return true;
    }
    if (break_long_words) {
        *index = i;
        *out = fx_text_span_make(start, fx_text_wrap_trim_trailing(s, start, i) - start);
        return true;
    }
    size_t end = i;
    while (end < len && s[end] != ' ' && s[end] != '\t' && s[end] != '\n') end++;
    *index = fx_text_wrap_skip_spaces(s, len, end);
    *out = fx_text_span_make(start, end - start);
    return true;
}
/* The first index from i, below end, whose byte is a newline, a zero or not
 * ASCII: where a line stops being one byte, one codepoint and one column per
 * byte under the built-in measures. */
FX_TEXT_API size_t fx_text_wrap_plain_end(const uint8_t *s, size_t end, size_t i) {
#if defined(FX_TEXT_VECTORS)
    fx_text_v16 newline = FX_TEXT_SPLAT16('\n'), zero = FX_TEXT_SPLAT16(0), high = FX_TEXT_SPLAT16(0x80);
    for (; i + 16 <= end; i += 16) {
        fx_text_v16 v = fx_text_load16(s + i);
        fx_text_v16 m = (fx_text_v16)(v == newline) | (fx_text_v16)(v == zero) | (v & high);
        unsigned k = fx_text_mask_first(m);
        if (k < 16) return i + k;
    }
#endif
    while (i < end && s[i] != '\n' && s[i] != 0 && s[i] < 0x80) i++;
    return i;
}
/* The next line of text wrapped to width: at the last space that fits, or
 * mid-word when a word is wider than the line and break_long_words is set.
 * A "\n" always ends a line. */
FX_TEXT_API bool fx_text_wrap_next(const uint8_t *s, size_t len, size_t *index, size_t width, fx_text_measure_fn measure, void *context,
                           bool break_long_words, fx_text_span *out) {
    if (*index >= len) return false;
    size_t start = *index, used = 0, i = start, word_end = 0;
    bool have_word_end = false, previous_was_space = false;
    uint32_t cp;
    unsigned n;
    unsigned kind = fx_text_measure_kind(measure);
    if (kind != 0) {
        /* The built-in measures on plain ASCII, where every byte is one
         * column: the line can only break at the first byte that is not a
         * space from start + width on (start + 1 for a width of zero), so
         * that is found by blocks rather than measured a byte at a time.
         * Anything else on the way falls through to the loop below. */
        size_t span = width > 0 ? width : 1;
        size_t limit = span < len - start ? start + span : len;
        size_t q = fx_text_wrap_plain_end(s, limit, start);
        if (q < limit && s[q] == '\n') {
            *index = q + 1;
            *out = fx_text_span_make(start, fx_text_wrap_trim_trailing(s, start, q) - start);
            return true;
        }
        if (q == limit) {
            i = fx_text_wrap_skip_spaces(s, len, limit);
            if (i == len) {
                *index = len;
                *out = fx_text_span_make(start, fx_text_wrap_trim_trailing(s, start, len) - start);
                return true;
            }
            if (s[i] == '\n') {
                *index = i + 1;
                *out = fx_text_span_make(start, fx_text_wrap_trim_trailing(s, start, i) - start);
                return true;
            }
            /* The character at i is a column too, so it does not fit: under
             * each whatever it is, under monospace when it is ASCII and not
             * a zero. Otherwise the loop below decides. */
            if (s[i] != 0 && (kind == 1 || s[i] < 0x80)) {
                /* The last run of spaces before i starts the last word end. */
                size_t j = i;
                while (j > start && s[j - 1] != ' ' && s[j - 1] != '\t') j--;
                bool found = j > start;
                while (j > start && (s[j - 1] == ' ' || s[j - 1] == '\t')) j--;
                return fx_text_wrap_break(s, len, index, start, i, found, j, break_long_words, out);
            }
        }
        i = start;
    }
    while (i < len) {
        fx_text_utf8_decode_lossy(s + i, len - i, &cp, &n);
        if (cp == '\n') {
            *index = i + n;
            *out = fx_text_span_make(start, fx_text_wrap_trim_trailing(s, start, i) - start);
            return true;
        }
        bool is_space = cp == ' ' || cp == '\t';
        size_t w = fx_text_measure_by(kind, measure, context, cp);
        if (!is_space && used + w > width && i > start)
            return fx_text_wrap_break(s, len, index, start, i, have_word_end, word_end, break_long_words, out);
        if (is_space && !previous_was_space) {
            word_end = i;
            have_word_end = true;
        }
        previous_was_space = is_space;
        used += w;
        i += n;
    }
    *index = len;
    *out = fx_text_span_make(start, fx_text_wrap_trim_trailing(s, start, len) - start);
    return true;
}

/* ------------------------------------------------------------------------
 * Replacing
 * --------------------------------------------------------------------- */

/* The length s has with every needle replaced. */
FX_TEXT_API size_t fx_text_replacement_size(const uint8_t *s, size_t len, const uint8_t *needle, size_t n_len, size_t r_len) {
    size_t k = fx_text_count(s, len, needle, n_len);
    return len - k * n_len + k * r_len;
}
/* s with every needle replaced, into out (fx_text_replacement_size bytes). */
FX_TEXT_API size_t fx_text_replace(const uint8_t *s, size_t len, const uint8_t *needle, size_t n_len, const uint8_t *r, size_t r_len, uint8_t *out) {
    size_t i = 0, w = 0, at, k = 0;
    if (n_len == 0) {
        for (size_t j = 0; j < len; j++) out[j] = s[j];
        return 0;
    }
    while (fx_text_find_pos(s, len, i, needle, n_len, &at)) {
        for (size_t j = i; j < at; j++) out[w++] = s[j];
        for (size_t j = 0; j < r_len; j++) out[w++] = r[j];
        i = at + n_len;
        k++;
    }
    for (size_t j = i; j < len; j++) out[w++] = s[j];
    return k;
}

#ifdef __cplusplus
}
#endif

#endif /* FLUXION_TEXT_H */
