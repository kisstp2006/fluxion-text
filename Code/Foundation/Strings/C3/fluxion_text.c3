// SPDX-License-Identifier: MIT OR Apache-2.0
<*
 Fluxion Text for C3: UTF-8, searching, numbers, asset paths, globs, fuzzy
 matching and word wrapping, through its C library (Code/Foundation/Strings/fluxion_text.h).
 Link the static library (`zig build native` ->
 zig-out/lib/fluxion_text_static.lib or libfluxion_text_static.a) or the
 shared one.

 Text is a String of UTF-8 bytes; a piece of it comes back as a slice of the
 same String. Every answer is the C library's, so C, Zig, C# and C3 agree.

 ```c3
 import fluxion::foundation::text;

 String name = text::path_stem("models/hero.glb");            // "hero"
 long v = text::scan_int("-0x7f_ff", 16, true)!;
 text::Wrap lines = text::wrap(paragraph, 40);
 while (try line = lines.next()) draw(line);
 ```

 Every fallible function returns an Optional whose excuse names what the C
 library said: `text::OVERFLOW`, `text::NOT_FOUND` and the rest.
*>
module fluxion::foundation::text;

// ------------------------------------------------------------------- C ABI

const uint ABI_VERSION = 1;
const uint REPLACEMENT = 0xFFFD;
const uint MAX_CODEPOINT = 0x10FFFF;
<* The longest text `edit_distance` takes. *>
const usz MAX_DISTANCE_LEN = 255;

<* A piece of an input: input[start:len]. *>
struct Span
{
	usz start;
	usz len;
}

fn String Span.of(self, String input) => input[self.start:self.len];

struct Ranked
{
	usz index;
	int score;
}

struct IntOptions
{
	<* 0 for decimal unless a 0b, 0o or 0x prefix says otherwise; or 2, 8, 10, 16. *>
	uint base;
	bool allow_sign;
	bool allow_underscores;
}

struct FloatOptions
{
	bool allow_sign;
	bool allow_underscores;
	<* inf, infinity and nan, either case. *>
	bool allow_special;
}

struct GlobOptions
{
	bool case_sensitive;
	<* * and ? cross the separator; false: * stays in a component, ** is any number of them. *>
	bool cross_separator;
	char separator;
}

const IntOptions INT_DEFAULT = { 0, true, true };
const FloatOptions FLOAT_DEFAULT = { true, true, true };

<* The width of one codepoint, as the caller's font has it. *>
alias MeasureFn = fn ushort(void* context, uint codepoint);

<* Every codepoint one wide. *>
extern fn ushort measure_each(void* context, uint codepoint) @cname("fx_text_measure_each");
<* A terminal's widths: combining marks none, East Asian wide and emoji two. *>
extern fn ushort measure_monospace(void* context, uint codepoint) @cname("fx_text_measure_monospace");

extern fn uint fx_text_abi_version();
extern fn CInt fx_text_utf8_decode(char* s, usz len, uint* cp, CUInt* n);
extern fn bool fx_text_utf8_validate(char* s, usz len);
extern fn CInt fx_text_utf8_count(char* s, usz len, usz* count);
extern fn usz fx_text_utf8_floor_boundary(char* s, usz len, usz index);
extern fn CInt fx_text_utf8_encode(uint cp, char* output, usz capacity, CUInt* len);
extern fn bool fx_text_find_pos(char* h, usz h_len, usz start, char* n, usz n_len, usz* at);
extern fn bool fx_text_find_last(char* h, usz h_len, char* n, usz n_len, usz* at);
extern fn usz fx_text_count(char* h, usz h_len, char* n, usz n_len);
extern fn Span fx_text_trim(char* s, usz len, char* set, usz set_len);
extern fn bool fx_text_eql_ignore_case(char* a, usz a_len, char* b, usz b_len);
extern fn ulong fx_text_wyhash(ulong seed, char* s, usz len);
extern fn bool fx_text_line_next(char* s, usz len, usz* index, Span* line);
extern fn CInt fx_text_scan_int(char* s, usz len, uint bits, bool is_signed, IntOptions o, ulong* value, usz* consumed);
extern fn CInt fx_text_scan_float_text(char* s, usz len, FloatOptions o, usz* consumed);
extern fn Span fx_text_path_basename(char* p, usz len);
extern fn Span fx_text_path_extension(char* p, usz len);
extern fn Span fx_text_path_stem(char* p, usz len);
extern fn bool fx_text_path_has_extension(char* p, usz len, char* ext, usz ext_len);
extern fn CInt fx_text_path_join_part(char* output, usz capacity, usz* written, char* part, usz part_len);
extern fn CInt fx_text_path_normalize(char* output, usz capacity, char* p, usz len, usz* written);
extern fn bool fx_text_glob_match(char* pattern, usz p_len, char* t, usz t_len, GlobOptions o);
extern fn bool fx_text_fuzzy_score(char* needle, usz n_len, char* h, usz h_len, bool case_sensitive, int* score);
extern fn void fx_text_rank_insert(Ranked* output, usz* count, usz capacity, usz index, int score);
extern fn CInt fx_text_edit_distance(char* a, usz a_len, char* b, usz b_len, usz max, usz* distance);
extern fn bool fx_text_wrap_next(char* s, usz len, usz* index, usz width, MeasureFn measure, void* context, bool break_long_words, Span* line);

// ------------------------------------------------------------------ status

excuse
{
	INVALID_START_BYTE,
	TRUNCATED,
	INVALID_CONTINUATION,
	OVERLONG_ENCODING,
	SURROGATE_HALF,
	CODEPOINT_TOO_LARGE,
	BUFFER_TOO_SMALL,
	NO_DIGITS,
	TRAILING_BYTES,
	OVERFLOW,
	INVALID_CHARACTER,
	NO_SPACE,
	ESCAPES_ROOT,
	UNEXPECTED_END,
	INPUT_TOO_LONG,
	NOT_FOUND,
}

<* The excuses in fx_text_status order, from 1. *>
const fault[16] STATUS_FAULTS @local = {
	INVALID_START_BYTE, TRUNCATED, INVALID_CONTINUATION, OVERLONG_ENCODING, SURROGATE_HALF,
	CODEPOINT_TOO_LARGE, BUFFER_TOO_SMALL, NO_DIGITS, TRAILING_BYTES, OVERFLOW, INVALID_CHARACTER,
	NO_SPACE, ESCAPES_ROOT, UNEXPECTED_END, INPUT_TOO_LONG, NOT_FOUND,
};

<* The excuse for a non-zero fx_text_status. *>
fn fault status_fault(CInt status) => status >= 1 && status <= STATUS_FAULTS.len ? STATUS_FAULTS[status - 1] : INVALID_CHARACTER;

macro void? check(CInt status) @local
{
	if (status != 0) return status_fault(status)~;
}

fn uint abi_version() => fx_text_abi_version();

// ------------------------------------------------------------------- UTF-8

<* One codepoint off the front, and in `length` how many bytes it took. *>
fn uint? utf8_decode(String s, usz* length = null)
{
	uint cp;
	CUInt n;
	check(fx_text_utf8_decode(s.ptr, s.len, &cp, &n))!;
	if (length) *length = n;
	return cp;
}

fn bool utf8_validate(String s) => fx_text_utf8_validate(s.ptr, s.len);

fn usz? utf8_count(String s)
{
	usz n;
	check(fx_text_utf8_count(s.ptr, s.len, &n))!;
	return n;
}

<* The last codepoint boundary at or before index. *>
fn usz utf8_floor_boundary(String s, usz index) => fx_text_utf8_floor_boundary(s.ptr, s.len, index);

<* A codepoint into `output`: the bytes it took. *>
fn usz? utf8_encode(uint cp, char[] output)
{
	CUInt n;
	check(fx_text_utf8_encode(cp, output.ptr, output.len, &n))!;
	return n;
}

// ------------------------------------------------------------------- bytes

fn usz? index_of(String s, String needle, usz start = 0)
{
	usz at;
	return fx_text_find_pos(s.ptr, s.len, start, needle.ptr, needle.len, &at) ? at : NOT_FOUND~;
}

fn usz? last_index_of(String s, String needle)
{
	usz at;
	return fx_text_find_last(s.ptr, s.len, needle.ptr, needle.len, &at) ? at : NOT_FOUND~;
}

<* Occurrences that do not overlap. *>
fn usz count(String s, String needle) => fx_text_count(s.ptr, s.len, needle.ptr, needle.len);

fn String trim(String s, String set = " \t\r\n\v\f") => fx_text_trim(s.ptr, s.len, set.ptr, set.len).of(s);

fn bool eql_ignore_case(String a, String b) => fx_text_eql_ignore_case(a.ptr, a.len, b.ptr, b.len);

<* Zig's std.hash.Wyhash.hash, bit for bit. *>
fn ulong hash(String s, ulong seed = 0) => fx_text_wyhash(seed, s.ptr, s.len);

<* The lines of a String, without their "\n" or "\r\n": `while (try line = it.next())`. *>
struct Lines
{
	String s;
	usz index;
}

fn Lines lines(String s) => { s, 0 };

fn String? Lines.next(&self)
{
	Span line;
	return fx_text_line_next(self.s.ptr, self.s.len, &self.index, &line) ? line.of(self.s) : NO_MORE_ELEMENT~;
}

// ----------------------------------------------------------------- numbers

<* An integer of `bits` bits off the front; in `consumed` the bytes it took. *>
fn long? scan_int(String s, uint bits, bool is_signed, IntOptions options = INT_DEFAULT, usz* consumed = null)
{
	ulong raw;
	usz used;
	check(fx_text_scan_int(s.ptr, s.len, bits, is_signed, options, &raw, &used))!;
	if (consumed) *consumed = used;
	return (long)raw;
}

<* Where a float's text at the front ends: s[:n] is what a float parser is to read. *>
fn usz? scan_float_text(String s, FloatOptions options = FLOAT_DEFAULT)
{
	usz n;
	check(fx_text_scan_float_text(s.ptr, s.len, options, &n))!;
	return n;
}

<* A float off the front: the C library finding where its text ends, std::core reading the digits. *>
fn double? scan_double(String s, FloatOptions options = FLOAT_DEFAULT, usz* consumed = null)
{
	String t = s[:scan_float_text(s, options)!];
	if (consumed) *consumed = t.len;
	// Digits end in a digit or a '.': a letter last is a special word.
	switch (t[^1] | 0x20)
	{
		case 'n': return double::nan;
		case 'f':
		case 'y': return t[0] == '-' ? -double::inf : double::inf;
	}
	@pool()
	{
		return t.treplace("_", "").to_double() ?? INVALID_CHARACTER~;
	};
}

// ------------------------------------------------------------------- paths

fn String path_basename(String path) => fx_text_path_basename(path.ptr, path.len).of(path);
fn String path_extension(String path) => fx_text_path_extension(path.ptr, path.len).of(path);
fn String path_stem(String path) => fx_text_path_stem(path.ptr, path.len).of(path);
<* Either case. *>
fn bool path_has_extension(String path, String extension) => fx_text_path_has_extension(path.ptr, path.len, extension.ptr, extension.len);

<* "." and ".." resolved, separators single '/'s, into `output`. *>
fn String? path_normalize(char[] output, String path)
{
	usz written;
	check(fx_text_path_normalize(output.ptr, output.len, path.ptr, path.len, &written))!;
	return (String)output[:written];
}

<* The parts joined by single '/'s, into `output`. *>
fn String? path_join(char[] output, String... parts)
{
	usz written;
	foreach (part : parts) check(fx_text_path_join_part(output.ptr, output.len, &written, part.ptr, part.len))!;
	return (String)output[:written];
}

// -------------------------------------------------------------------- glob

<* * and ? cross '/'. *>
fn bool glob_match(String pattern, String t) => glob_match_with(pattern, t, { true, true, '/' });
<* * stays in a component; ** is any number of them. *>
fn bool glob_match_path(String pattern, String t) => glob_match_with(pattern, t, { true, false, '/' });
fn bool glob_match_with(String pattern, String t, GlobOptions options) => fx_text_glob_match(pattern.ptr, pattern.len, t.ptr, t.len, options);

// ------------------------------------------------------------------- fuzzy

<* How well needle's bytes appear in order in haystack; NOT_FOUND when they do not all appear. *>
fn int? fuzzy_score(String needle, String haystack, bool case_sensitive = false)
{
	int score;
	return fx_text_fuzzy_score(needle.ptr, needle.len, haystack.ptr, haystack.len, case_sensitive, &score) ? score : NOT_FOUND~;
}

<* The best `output.len` candidates, best first: the part of `output` used. *>
fn Ranked[] fuzzy_rank(String needle, String[] candidates, Ranked[] output, bool case_sensitive = false)
{
	usz n;
	foreach (i, candidate : candidates)
	{
		if (try score = fuzzy_score(needle, candidate, case_sensitive)) fx_text_rank_insert(output.ptr, &n, output.len, (usz)i, score);
	}
	return output[:n];
}

<* Levenshtein distance; NOT_FOUND past `max`, INPUT_TOO_LONG past MAX_DISTANCE_LEN bytes. *>
fn usz? edit_distance(String a, String b, usz max)
{
	usz d;
	check(fx_text_edit_distance(a.ptr, a.len, b.ptr, b.len, max, &d))!;
	return d;
}

// -------------------------------------------------------------------- wrap

<* Text wrapped to a width: `while (try line = it.next())`. *>
struct Wrap
{
	String s;
	usz index;
	usz width;
	MeasureFn measure;
	void* context;
	bool break_long_words;
}

<* `s` wrapped to `width` as `measure` measures it, at the last space that fits. *>
fn Wrap wrap(String s, usz width, MeasureFn measure = &measure_each, void* context = null, bool break_long_words = true)
{
	return { s, 0, width, measure, context, break_long_words };
}

fn String? Wrap.next(&self)
{
	Span line;
	return fx_text_wrap_next(self.s.ptr, self.s.len, &self.index, self.width, self.measure, self.context, self.break_long_words, &line)
		? line.of(self.s)
		: NO_MORE_ELEMENT~;
}
