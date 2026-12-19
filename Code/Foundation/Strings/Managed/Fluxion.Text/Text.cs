// SPDX-License-Identifier: MIT OR Apache-2.0
using System.Runtime.InteropServices;
using System.Text;

namespace Fluxion.Text;

// The C# face of fluxion_text.h. Text is UTF-8 bytes, a ReadOnlySpan<byte>;
// a piece of it comes back as a slice of the same span. Every operation is
// the C library's, so C, Zig and C# agree on every answer.

/// <summary>A piece of an input: where it starts and how long it is.</summary>
[StructLayout(LayoutKind.Sequential)]
public readonly struct Span
{
    public readonly nuint Start, Len;
    public ReadOnlySpan<byte> Of(ReadOnlySpan<byte> input) => input.Slice((int)Start, (int)Len);
}

[StructLayout(LayoutKind.Sequential)]
public struct Ranked
{
    public nuint Index;
    public int Score;
}

[StructLayout(LayoutKind.Sequential)]
public struct IntOptions
{
    public uint Base;
    public byte AllowSign, AllowUnderscores;
    public static IntOptions Default => new() { Base = 0, AllowSign = 1, AllowUnderscores = 1 };
}

[StructLayout(LayoutKind.Sequential)]
public struct FloatOptions
{
    public byte AllowSign, AllowUnderscores, AllowSpecial;
    public static FloatOptions Default => new() { AllowSign = 1, AllowUnderscores = 1, AllowSpecial = 1 };
}

[StructLayout(LayoutKind.Sequential)]
public struct GlobOptions
{
    public byte CaseSensitive, CrossSeparator, Separator;
}

/// <summary>What a C function says went wrong.</summary>
public enum Status : uint
{
    Ok = 0, InvalidStartByte, Truncated, InvalidContinuation, OverlongEncoding, SurrogateHalf,
    CodepointTooLarge, BufferTooSmall, NoDigits, TrailingBytes, Overflow, InvalidCharacter,
    NoSpace, EscapesRoot, UnexpectedEnd, InputTooLong, NotFound,
}

public sealed class TextException(Status status) : Exception($"fluxion-text: {status}")
{
    public Status Status { get; } = status;
}

public static unsafe class Utf8
{
    /// <summary>One codepoint off the front, and how many bytes it took.</summary>
    public static Status Decode(ReadOnlySpan<byte> s, out uint codepoint, out int length)
    {
        uint cp, n;
        fixed (byte* p = s)
        {
            var status = (Status)Native.fx_text_utf8_decode(p, (nuint)s.Length, &cp, &n);
            codepoint = cp;
            length = (int)n;
            return status;
        }
    }

    public static bool Validate(ReadOnlySpan<byte> s)
    {
        fixed (byte* p = s) return Native.fx_text_utf8_validate(p, (nuint)s.Length) != 0;
    }

    public static int CountCodepoints(ReadOnlySpan<byte> s)
    {
        nuint n;
        fixed (byte* p = s)
        {
            var status = (Status)Native.fx_text_utf8_count(p, (nuint)s.Length, &n);
            if (status != Status.Ok) throw new TextException(status);
        }
        return (int)n;
    }

    /// <summary>The last codepoint boundary at or before index.</summary>
    public static int FloorBoundary(ReadOnlySpan<byte> s, int index)
    {
        fixed (byte* p = s) return (int)Native.fx_text_utf8_floor_boundary(p, (nuint)s.Length, (nuint)index);
    }

    public static int Encode(uint codepoint, Span<byte> into)
    {
        uint n;
        fixed (byte* p = into)
        {
            var status = (Status)Native.fx_text_utf8_encode(codepoint, p, (nuint)into.Length, &n);
            if (status != Status.Ok) throw new TextException(status);
        }
        return (int)n;
    }
}

public static unsafe class Bytes
{
    public static int IndexOf(ReadOnlySpan<byte> s, ReadOnlySpan<byte> needle, int start = 0)
    {
        nuint at;
        fixed (byte* p = s)
        fixed (byte* n = needle)
            return Native.fx_text_find_pos(p, (nuint)s.Length, (nuint)start, n, (nuint)needle.Length, &at) != 0 ? (int)at : -1;
    }

    public static int LastIndexOf(ReadOnlySpan<byte> s, ReadOnlySpan<byte> needle)
    {
        nuint at;
        fixed (byte* p = s)
        fixed (byte* n = needle)
            return Native.fx_text_find_last(p, (nuint)s.Length, n, (nuint)needle.Length, &at) != 0 ? (int)at : -1;
    }

    /// <summary>Occurrences that do not overlap.</summary>
    public static int Count(ReadOnlySpan<byte> s, ReadOnlySpan<byte> needle)
    {
        fixed (byte* p = s)
        fixed (byte* n = needle)
            return (int)Native.fx_text_count(p, (nuint)s.Length, n, (nuint)needle.Length);
    }

    public static ReadOnlySpan<byte> Trim(ReadOnlySpan<byte> s) => Trim(s, " \t\r\n\v\f"u8);

    public static ReadOnlySpan<byte> Trim(ReadOnlySpan<byte> s, ReadOnlySpan<byte> set)
    {
        Span r;
        fixed (byte* p = s)
        fixed (byte* t = set)
            r = Native.fx_text_trim(p, (nuint)s.Length, t, (nuint)set.Length);
        return r.Of(s);
    }

    public static bool EqualsIgnoreCase(ReadOnlySpan<byte> a, ReadOnlySpan<byte> b)
    {
        fixed (byte* pa = a)
        fixed (byte* pb = b)
            return Native.fx_text_eql_ignore_case(pa, (nuint)a.Length, pb, (nuint)b.Length) != 0;
    }

    /// <summary>Zig's std.hash.Wyhash.hash, bit for bit.</summary>
    public static ulong Hash(ReadOnlySpan<byte> s, ulong seed = 0)
    {
        fixed (byte* p = s) return Native.fx_text_wyhash(seed, p, (nuint)s.Length);
    }

    /// <summary>The lines, without their "\n" or "\r\n".</summary>
    public static List<Range> Lines(ReadOnlySpan<byte> s)
    {
        var lines = new List<Range>();
        nuint index = 0;
        Span line;
        fixed (byte* p = s)
            while (Native.fx_text_line_next(p, (nuint)s.Length, &index, &line) != 0)
                lines.Add(new Range((int)line.Start, (int)(line.Start + line.Len)));
        return lines;
    }
}

public static unsafe class Number
{
    /// <summary>An integer of <paramref name="bits"/> bits off the front: its value and how many bytes it took.</summary>
    public static Status ScanInt(ReadOnlySpan<byte> s, int bits, bool signed, IntOptions options, out long value, out int consumed)
    {
        ulong raw;
        nuint used;
        fixed (byte* p = s)
        {
            var status = (Status)Native.fx_text_scan_int(p, (nuint)s.Length, (uint)bits, signed ? (byte)1 : (byte)0, options, &raw, &used);
            value = (long)raw;
            consumed = (int)used;
            return status;
        }
    }

    /// <summary>A float off the front, the C core finding where its text ends and .NET reading the digits.</summary>
    public static Status ScanDouble(ReadOnlySpan<byte> s, FloatOptions options, out double value, out int consumed)
    {
        nuint used;
        Status status;
        fixed (byte* p = s) status = (Status)Native.fx_text_scan_float_text(p, (nuint)s.Length, options, &used);
        consumed = (int)used;
        value = 0;
        if (status != Status.Ok) return status;
        var digits = Encoding.ASCII.GetString(s[..consumed]).Replace("_", "");
        return double.TryParse(digits, System.Globalization.NumberStyles.Float, System.Globalization.CultureInfo.InvariantCulture, out value)
            ? Status.Ok : Status.InvalidCharacter;
    }
}

public static unsafe class Paths
{
    public static ReadOnlySpan<byte> Basename(ReadOnlySpan<byte> path)
    {
        Span r;
        fixed (byte* p = path) r = Native.fx_text_path_basename(p, (nuint)path.Length);
        return r.Of(path);
    }

    public static ReadOnlySpan<byte> Extension(ReadOnlySpan<byte> path)
    {
        Span r;
        fixed (byte* p = path) r = Native.fx_text_path_extension(p, (nuint)path.Length);
        return r.Of(path);
    }

    public static ReadOnlySpan<byte> Stem(ReadOnlySpan<byte> path)
    {
        Span r;
        fixed (byte* p = path) r = Native.fx_text_path_stem(p, (nuint)path.Length);
        return r.Of(path);
    }

    public static bool HasExtension(ReadOnlySpan<byte> path, ReadOnlySpan<byte> extension)
    {
        fixed (byte* p = path)
        fixed (byte* e = extension)
            return Native.fx_text_path_has_extension(p, (nuint)path.Length, e, (nuint)extension.Length) != 0;
    }

    /// <summary>"." and ".." resolved, separators single '/'s.</summary>
    public static byte[] Normalize(ReadOnlySpan<byte> path)
    {
        var buffer = new byte[Math.Max(path.Length + 1, 2)];
        nuint written;
        fixed (byte* o = buffer)
        fixed (byte* p = path)
        {
            var status = (Status)Native.fx_text_path_normalize(o, (nuint)buffer.Length, p, (nuint)path.Length, &written);
            if (status != Status.Ok) throw new TextException(status);
        }
        return buffer[..(int)written];
    }

    public static byte[] Join(params byte[][] parts)
    {
        var buffer = new byte[parts.Sum(p => p.Length + 1)];
        nuint written = 0;
        fixed (byte* o = buffer)
            foreach (var part in parts)
                fixed (byte* p = part)
                {
                    var status = (Status)Native.fx_text_path_join_part(o, (nuint)buffer.Length, &written, p, (nuint)part.Length);
                    if (status != Status.Ok) throw new TextException(status);
                }
        return buffer[..(int)written];
    }
}

public static unsafe class Glob
{
    /// <summary>* and ? cross '/'.</summary>
    public static bool Match(ReadOnlySpan<byte> pattern, ReadOnlySpan<byte> text) =>
        MatchWith(pattern, text, new GlobOptions { CaseSensitive = 1, CrossSeparator = 1, Separator = (byte)'/' });

    /// <summary>* stays in a component; ** is any number of them.</summary>
    public static bool MatchPath(ReadOnlySpan<byte> pattern, ReadOnlySpan<byte> text) =>
        MatchWith(pattern, text, new GlobOptions { CaseSensitive = 1, CrossSeparator = 0, Separator = (byte)'/' });

    public static bool MatchWith(ReadOnlySpan<byte> pattern, ReadOnlySpan<byte> text, GlobOptions options)
    {
        fixed (byte* p = pattern)
        fixed (byte* t = text)
            return Native.fx_text_glob_match(p, (nuint)pattern.Length, t, (nuint)text.Length, options) != 0;
    }
}

public static unsafe class Fuzzy
{
    /// <summary>How well needle's bytes appear in order in haystack; null when they do not all appear.</summary>
    public static int? Score(ReadOnlySpan<byte> needle, ReadOnlySpan<byte> haystack, bool caseSensitive = false)
    {
        int score;
        fixed (byte* n = needle)
        fixed (byte* h = haystack)
            return Native.fx_text_fuzzy_score(n, (nuint)needle.Length, h, (nuint)haystack.Length, caseSensitive ? (byte)1 : (byte)0, &score) != 0
                ? score : null;
    }

    /// <summary>The best <paramref name="limit"/> candidates, best first.</summary>
    public static Ranked[] Rank(ReadOnlySpan<byte> needle, IReadOnlyList<byte[]> candidates, int limit, bool caseSensitive = false)
    {
        var ranked = new Ranked[limit];
        nuint count = 0;
        fixed (Ranked* r = ranked)
            for (var i = 0; i < candidates.Count; i++)
            {
                if (Score(needle, candidates[i], caseSensitive) is not int s) continue;
                Native.fx_text_rank_insert(r, &count, (nuint)limit, (nuint)i, s);
            }
        return ranked[..(int)count];
    }

    /// <summary>Levenshtein distance, or null past <paramref name="max"/>.</summary>
    public static int? EditDistance(ReadOnlySpan<byte> a, ReadOnlySpan<byte> b, int max)
    {
        nuint d;
        fixed (byte* pa = a)
        fixed (byte* pb = b)
        {
            var status = (Status)Native.fx_text_edit_distance(pa, (nuint)a.Length, pb, (nuint)b.Length, (nuint)max, &d);
            if (status == Status.NotFound) return null;
            if (status != Status.Ok) throw new TextException(status);
        }
        return (int)d;
    }
}

public static unsafe class Wrap
{
    /// <summary>Text wrapped to width, every codepoint one wide or as a terminal measures it.</summary>
    public static List<Range> Lines(ReadOnlySpan<byte> text, int width, bool monospace = false, bool breakLongWords = true)
    {
        var lib = NativeLibrary.Load(Native.Library, typeof(Native).Assembly, null);
        var measure = (delegate* unmanaged[Cdecl]<void*, uint, ushort>)NativeLibrary.GetExport(lib, monospace ? "fx_text_measure_monospace" : "fx_text_measure_each");
        var lines = new List<Range>();
        nuint index = 0;
        Span line;
        fixed (byte* p = text)
            while (Native.fx_text_wrap_next(p, (nuint)text.Length, &index, (nuint)width, measure, null, breakLongWords ? (byte)1 : (byte)0, &line) != 0)
                lines.Add(new Range((int)line.Start, (int)(line.Start + line.Len)));
        return lines;
    }
}

public static class FluxionText
{
    public const uint AbiVersion = 1;

    /// <summary>Throws when the loaded library is not the one this binding was made for.</summary>
    public static void CheckLibrary()
    {
        if (Native.fx_text_abi_version() != AbiVersion)
            throw new BadImageFormatException("The fluxion_text library does not match Fluxion.Text.");
    }
}
