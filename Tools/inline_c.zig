// SPDX-License-Identifier: MIT OR Apache-2.0

//! Makes the translation of Code/Foundation/Strings/fluxion_text.h inline: every
//! `pub fn fx_text_...(...) callconv(.c)` becomes `pub inline fn fx_text_...(...)`,
//! so each call is the loop itself wherever it is made, as std.mem's are. A
//! translated function is an ordinary one, and LLVM leaves the bigger ones
//! as calls that hand back a span through memory: a trim at every line cost
//! seven times std.mem's. The ones whose address is taken stay as they were.
//!
//!     inline_c <translation.zig> <out.zig> <name that keeps its address>...

const std = @import("std");

pub fn main(init: std.process.Init) !void {
    const args = try init.minimal.args.toSlice(init.arena.allocator());
    const io = init.io;
    const gpa = init.gpa;
    const source = try std.Io.Dir.cwd().readFileAlloc(io, args[1], gpa, .limited(64 << 20));
    defer gpa.free(source);
    const keep = args[3..];

    var out: std.ArrayList(u8) = .empty;
    defer out.deinit(gpa);
    var lines = std.mem.splitScalar(u8, source, '\n');
    var first = true;
    while (lines.next()) |line| {
        if (!first) try out.append(gpa, '\n');
        first = false;
        const prefix = "pub fn fx_text_";
        const cc = " callconv(.c)";
        if (std.mem.startsWith(u8, line, prefix)) {
            const name_end = std.mem.findScalar(u8, line, '(') orelse line.len;
            const name = line["pub fn ".len..name_end];
            var kept = false;
            for (keep) |k| kept = kept or std.mem.eql(u8, k, name);
            if (!kept) if (std.mem.find(u8, line, cc)) |at| {
                try out.appendSlice(gpa, "pub inline fn ");
                try out.appendSlice(gpa, line["pub fn ".len..at]);
                try out.appendSlice(gpa, line[at + cc.len ..]);
                continue;
            };
        }
        try out.appendSlice(gpa, line);
    }
    try std.Io.Dir.cwd().writeFile(io, .{ .sub_path = args[2], .data = out.items });
}
