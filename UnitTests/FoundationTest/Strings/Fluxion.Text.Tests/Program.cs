// SPDX-License-Identifier: MIT OR Apache-2.0
// The C# binding against the C library: a few results per piece.
using System.Text;
using Fluxion.Text;

var failures = 0;
void Check(bool ok, string what)
{
    if (ok) return;
    Console.WriteLine($"FAIL {what}");
    failures++;
}
string Str(ReadOnlySpan<byte> s) => Encoding.UTF8.GetString(s);

FluxionText.CheckLibrary();

Check(Utf8.Decode("é"u8, out var cp, out var n) == Status.Ok && cp == 0xE9 && n == 2, "Utf8.Decode");
Check(Utf8.Decode([0xC0, 0x80], out _, out _) == Status.OverlongEncoding, "Utf8.Decode overlong");
Check(Utf8.CountCodepoints("héllo"u8) == 5, "Utf8.CountCodepoints");
Check(!Utf8.Validate([0x6F, 0xFF]), "Utf8.Validate");

Check(Bytes.IndexOf("hello world"u8, "world"u8) == 6, "Bytes.IndexOf");
Check(Bytes.Count("abcabc abc"u8, "abc"u8) == 3, "Bytes.Count");
Check(Str(Bytes.Trim("  hi \n"u8)) == "hi", "Bytes.Trim");
Check(Bytes.Hash("The quick brown fox jumps over the lazy dog"u8) == 0x6303b3bade45a571, "Bytes.Hash is Zig's Wyhash");
Check(Bytes.Lines("a\r\nb\nc"u8).Count == 3, "Bytes.Lines");

Check(Number.ScanInt("-0x7f_ff rest"u8, 16, true, IntOptions.Default, out var v, out var used) == Status.Ok && v == -0x7fff && used == 8, "Number.ScanInt");
Check(Number.ScanInt("300"u8, 8, false, IntOptions.Default, out _, out _) == Status.Overflow, "Number.ScanInt overflow");
Check(Number.ScanDouble("-1_000.5e1x"u8, FloatOptions.Default, out var d, out var dl) == Status.Ok && d == -10005 && dl == 10, "Number.ScanDouble");

Check(Str(Paths.Basename("models/hero.glb"u8)) == "hero.glb", "Paths.Basename");
Check(Str(Paths.Stem("models/hero.glb"u8)) == "hero", "Paths.Stem");
Check(Paths.HasExtension("a/b.PNG"u8, "png"u8), "Paths.HasExtension");
Check(Str(Paths.Normalize("a/./b/../c//d"u8)) == "a/c/d", "Paths.Normalize");
Check(Str(Paths.Join("assets/"u8.ToArray(), "/ui"u8.ToArray(), "icon.png"u8.ToArray())) == "assets/ui/icon.png", "Paths.Join");

Check(Glob.MatchPath("assets/**/*.png"u8, "assets/ui/icons/a.png"u8), "Glob.MatchPath **");
Check(!Glob.MatchPath("assets/*.png"u8, "assets/ui/a.png"u8), "Glob.MatchPath *");
Check(Glob.Match("*.[ch]"u8, "fluxion_text.h"u8), "Glob.Match class");

Check(Fuzzy.Score("opf"u8, "OpenFile"u8) is not null, "Fuzzy.Score");
var ranked = Fuzzy.Rank("of"u8, ["Offset"u8.ToArray(), "openFile"u8.ToArray(), "zzz"u8.ToArray()], 2);
Check(ranked.Length == 2, "Fuzzy.Rank");
Check(Fuzzy.EditDistance("kitten"u8, "sitting"u8, 5) == 3, "Fuzzy.EditDistance");

var lines = Wrap.Lines("the quick brown fox"u8, 9);
Check(lines.Count == 2 && lines[0].End.Value == 9 && lines[1].Start.Value == 10, "Wrap.Lines");

Console.WriteLine(failures == 0 ? "Fluxion.Text: all checks passed" : $"Fluxion.Text: {failures} failed");
return failures == 0 ? 0 : 1;
