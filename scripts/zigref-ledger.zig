// Reference output for src/ledger_tests.blood ("differential: ..."), from the Zig code itself.
// Not part of any build. Run and pinned as scripts/zigref-diff.zig says. Change both sides together.
const std = @import("std");
const Buf = @import("buf.zig").Buf;
const ledger = @import("ledger.zig");
const look = @import("look.zig");

var x: u64 = 43;
fn rnd() u64 {
    x = x *% 6364136223846793005 +% 1442695040888963407;
    return x >> 33;
}
const frags = [_][]const u8{ "make ", "wheel", "漢字", "é", "\t", "\x1b[31m", "\n", " ", "215 lines", "exit 1", "\r", "rg ", "grep", "find . ", "fd", "ls ", "-exec", " -delete", "$(", "|", "$", ";", "E  ", "Error", "FAILED", "no such", "Not Found", "\n\n", "ok", "a/long/path/to/some/file.zig", "\u{200b}", "\xff", "panic", "cannot", "\n \t\n", "x\n" };
const marks = [_][]const u8{ "·", "✓", "!", "&" };
const verbs = [_][]const u8{ "run", "", "search", "a_long_tool_name", "job 1", "漢字漢字" };
const roles = std.enums.values(look.Role);
fn text(o: *Buf, n: u64) void {
    o.truncate(0);
    for (0..rnd() % (n + 1)) |_| o.add(frags[rnd() % frags.len]);
}
fn time() u64 {
    const big = ([_]u64{ 60, 3000, 70_000, 4_000_000, 400_000_000, 1 << 31 })[rnd() % 6];
    return rnd() % big;
}
pub fn main(init: std.process.Init) !void {
    var obuf: [1 << 16]u8 = undefined;
    var fw = std.Io.File.stdout().writer(init.io, &obuf);
    const w = &fw.interface;
    var b = Buf.init(1 << 16);
    var t = Buf.init(1 << 16);
    var m = Buf.init(1 << 16);
    var p: [3]Buf = .{ Buf.init(4096), Buf.init(4096), Buf.init(4096) };
    look.pretend(.{ 26, 27, 38 }, .{ 169, 177, 214 });
    for (0..4000) |_| {
        text(&t, 9);
        text(&m, 2);
        var parts: [3]ledger.Part = undefined;
        const n = rnd() % 4;
        for (0..n) |i| {
            text(&p[i], 2);
            parts[i] = .{ .s = p[i].items(), .role = roles[rnd() % roles.len], .bold = rnd() % 2 == 0 };
        }
        var r = ledger.Row{ .mark = marks[rnd() % marks.len], .role = roles[rnd() % roles.len], .verb = verbs[rnd() % verbs.len], .text = t.items(), .text_role = roles[rnd() % roles.len] };
        r.italic = rnd() % 2 == 0;
        if (rnd() % 2 == 0) r.more = m.items();
        r.result = parts[0..n];
        if (rnd() % 4 != 0) r.ms = time();
        r.clock = rnd() % 2 == 0;
        r.keep = rnd() % 2 == 0;
        r.color = rnd() % 2 == 0;
        const wide = rnd() % 130;
        b.truncate(0);
        ledger.row(&b, r, wide);
        try w.print("{d} {d}\n", .{ wide, ledger.measure(wide) });
        try w.writeAll(b.items());
        var tb: [16]u8 = undefined;
        const ms = time();
        try w.print("\n{s}|", .{ledger.secs(&tb, ms)});
        try w.print("{s}|", .{ledger.clock(&tb, ms / 100)});
        text(&t, 14);
        const f = ledger.firstLine(t.items());
        try w.print("{s}|{d}|{d}|", .{ f[0], f[1], @intFromBool(ledger.isSearch(t.items())) });
        var out: [6]usize = undefined;
        for (ledger.matter(t.items(), &out)) |k| try w.print("{d} ", .{k});
        try w.writeByte('\n');
    }
    for ([_]u64{ 0, 49, 50, 59_949, 59_950, 3_599_499, 3_599_500, 3_600_000, 1 << 62 }) |ms| {
        var tb: [16]u8 = undefined;
        try w.print("{s}|", .{ledger.secs(&tb, ms)});
        try w.print("{s}\n", .{ledger.clock(&tb, ms / 1000)});
    }
    try w.flush();
}
