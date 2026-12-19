// SPDX-License-Identifier: MIT OR Apache-2.0
// The C3 module against the results the C and C# tests check. Run with
// `zig build test-c3 -Dc3c=<path to c3c>`.
module fluxion::foundation::text::tests;
import fluxion::foundation::text;
import std::core::test;

fn void utf8() @test
{
	usz n;
	assert(text::utf8_decode("é", &n)!! == 0xE9 && n == 2);
	test::@error(text::utf8_decode(x"C0 80"), text::OVERLONG_ENCODING);
	test::@error(text::utf8_decode(x"ED A0 80"), text::SURROGATE_HALF);
	assert(!text::utf8_validate("ok\xFF"));
	assert(text::utf8_count("héllo")!! == 5);
	test::@error(text::utf8_count(x"6F FF"), text::INVALID_START_BYTE);
	assert(text::utf8_floor_boundary("é", 1) == 0);
	char[4] out;
	assert(text::utf8_encode(0x1F600, &out)!! == 4);
	test::@check(out[..] == "😀", "encoded");
	test::@error(text::utf8_encode(0x1F600, out[:3]), text::BUFFER_TOO_SMALL);
	assert(text::abi_version() == text::ABI_VERSION);
}

fn void bytes() @test
{
	assert(text::index_of("hello world", "world")!! == 6);
	test::@error(text::index_of("hello world", "world", 7), text::NOT_FOUND);
	assert(text::last_index_of("abcabc", "abc")!! == 3);
	assert(text::count("abcabc abc", "abc") == 3);
	assert(text::trim("  hi \n") == "hi");
	assert(text::trim("xxhixx", "x") == "hi");
	assert(text::eql_ignore_case("Hello", "hELLO"));
	// What Zig's std.hash.Wyhash gives, seed 0.
	assert(text::hash("") == 0x409638ee2bde459);
	assert(text::hash("The quick brown fox jumps over the lazy dog") == 0x6303b3bade45a571);

	String[3] want = { "a", "b", "c" };
	text::Lines it = text::lines("a\r\nb\nc");
	usz i;
	while (try line = it.next()) assert(line == want[i++]);
	assert(i == 3);
}

fn void numbers() @test
{
	usz used;
	assert(text::scan_int("-0x7f_ff rest", 16, true, consumed: &used)!! == -0x7fff && used == 8);
	test::@error(text::scan_int("300", 8, false), text::OVERFLOW);
	test::@error(text::scan_int("x", 8, false), text::NO_DIGITS);
	assert(text::scan_float_text("-1.5e3x")!! == 6);
	assert(text::scan_double("-1_000.5e1x", consumed: &used)!! == -10005 && used == 10);
	assert(text::scan_double("-inf")!! == -double::inf);
	test::@error(text::scan_double("e5"), text::NO_DIGITS);
}

fn void paths() @test
{
	assert(text::path_basename("models/hero.glb") == "hero.glb");
	assert(text::path_extension("models/hero.glb") == ".glb");
	assert(text::path_stem("models/hero.glb") == "hero");
	assert(text::path_has_extension("a/b.PNG", "png"));
	char[64] buffer;
	assert(text::path_normalize(&buffer, "a/./b/../c//d")!! == "a/c/d");
	test::@error(text::path_normalize(buffer[:3], "a/./b/../c//d"), text::NO_SPACE);
	test::@error(text::path_normalize(&buffer, "/../x"), text::ESCAPES_ROOT);
	assert(text::path_join(&buffer, "assets/", "/ui", "icon.png")!! == "assets/ui/icon.png");
}

fn void globs() @test
{
	assert(text::glob_match_path("assets/**/*.png", "assets/ui/icons/a.png"));
	assert(!text::glob_match_path("assets/*.png", "assets/ui/a.png"));
	assert(text::glob_match("assets/*.png", "assets/ui/a.png"));
	assert(text::glob_match("*.[ch]", "fluxion_text.h"));
	assert(text::glob_match_with("*.PNG", "a.png", { false, true, '/' }));
}

fn void fuzzy() @test
{
	assert(@ok(text::fuzzy_score("opf", "OpenFile")));
	test::@error(text::fuzzy_score("xyz", "OpenFile"), text::NOT_FOUND);
	text::Ranked[2] best;
	String[3] candidates = { "Offset", "openFile", "zzz" };
	text::Ranked[] ranked = text::fuzzy_rank("of", &candidates, &best);
	assert(ranked.len == 2 && ranked[0].score >= ranked[1].score && ranked[0].index != 2 && ranked[1].index != 2);
	assert(text::edit_distance("kitten", "sitting", 5)!! == 3);
	test::@error(text::edit_distance("kitten", "sitting", 2), text::NOT_FOUND);
	char[256] long_text;
	test::@error(text::edit_distance((String)long_text[..], "a", 300), text::INPUT_TOO_LONG);
}

fn void wrapping() @test
{
	text::Wrap it = text::wrap("the quick brown fox", 9);
	String[2] want = { "the quick", "brown fox" };
	usz i;
	while (try line = it.next()) assert(line == want[i++]);
	assert(i == 2);

	// East Asian wide is two columns a codepoint for a terminal.
	it = text::wrap("日本語", 4, &text::measure_monospace);
	assert(it.next()!! == "日本" && it.next()!! == "語");
	test::@error(it.next(), NO_MORE_ELEMENT);
}
