// Reference output for src/diff_tests.blood ("differential: ..."), from the Zig code itself.
// Not part of any build. To run it, put it beside the Zig sources:
//     mkdir /tmp/ref && cp src/*.zig scripts/zigref-diff.zig /tmp/ref && cd /tmp/ref && zig run --cache-dir c zigref-diff.zig > out
// The Blood test redoes the same steps with the same generator and pins the length of `out` and
// its FNV-1a (64 bit): python3 -c "import sys;d=open('out','rb').read();h=0xcbf29ce484222325
// for c in d: h=((h^c)*0x100000001b3)&(2**64-1)
// print(len(d),h)"
// Change both sides together.
const std = @import("std");
const Buf = @import("buf.zig").Buf;
const diff = @import("diff.zig");
const lex = @import("lex.zig");
const look = @import("look.zig");
const redact = @import("redact.zig");

var x: u64 = 43;
fn rnd() u64 {
    x = x *% 6364136223846793005 +% 1442695040888963407;
    return x >> 33;
}
const key1 = "gh" ++ "p_" ++ "Q7d9KfL2mN4pR6sT8vW0xY2zA4bC6eG8hJ0k";
const key2 = "gh" ++ "p_" ++ "Z7d9KfL2mN4pR6sT8vW0xY2zA4bC6eG8hJ1k";
const frags = [_][]const u8{
    "foo",       "bar",   "(",     ")",      " = ",    "'str'",    "\"x y\"",      "# note", "// c",     "123",                              "漢字",     "é",    "\u{200b}", "\xff",
    "\x1b[31m",  "return ", "if ", " ",      "  ",     "-",        "_",            ",",      "/* ",      " */",                              "\"\"\"",   "\r",   "\x07",     "e\u{301}",
    "\xe6\xbc",  "\t",    "    ",  "def ",   "a.b",    key1,       key2,           "x",      "Type",     "looooooooooooooooooooooong_name", "\u{202e}", "\u{3000}", "=>",   "0x1f",
};
const paths = [_][]const u8{ "", "a.py", "a.zig", "a.c", "x.txt", "Makefile", "a.sh", "d/a.js" };
const L = std.ArrayList(u8);
var arena = std.heap.ArenaAllocator.init(std.heap.page_allocator);

fn line(o: *L, most: u64) !void {
    const al = arena.allocator();
    const n = rnd() % (most + 1);
    if (rnd() % 3 == 0) try o.appendNTimes(al, ' ', rnd() % 9);
    for (0..n) |_| {
        try o.appendSlice(al, frags[rnd() % frags.len]);
        if (rnd() % 2 == 0) try o.append(al, ' ');
    }
}
/// `l` changed a little.
fn change(o: *L, l: []const u8) !void {
    const al = arena.allocator();
    switch (rnd() % 8) {
        0 => {
            try o.appendSlice(al, l);
            try o.appendSlice(al, frags[rnd() % frags.len]);
        },
        1 => {
            try o.appendSlice(al, frags[rnd() % frags.len]);
            try o.appendSlice(al, l);
        },
        2 => for (l) |c| try o.appendSlice(al, if (c == ' ') "  " else &.{c}),
        3 => {
            try o.appendSlice(al, l);
            try o.append(al, '\r');
        },
        4 => if (std.mem.indexOf(u8, l, key1)) |i| {
            try o.appendSlice(al, l[0..i]);
            try o.appendSlice(al, key2);
            try o.appendSlice(al, l[i + key1.len ..]);
        } else try o.appendSlice(al, l[0 .. l.len / 2]),
        5 => {
            const i = rnd() % (l.len + 1);
            try o.appendSlice(al, l[0..i]);
            try o.appendSlice(al, frags[rnd() % frags.len]);
            try o.appendSlice(al, l[i..]);
        },
        6 => {
            try o.append(al, '\t');
            try o.appendSlice(al, std.mem.trimStart(u8, l, " "));
        },
        else => try line(o, 5),
    }
}
fn end(o: *L, style: u64) !void {
    try o.appendSlice(arena.allocator(), if (style == 1 or (style == 2 and rnd() % 2 == 0)) "\r\n" else "\n");
}
fn masked(s: []const u8) ![]const u8 {
    const t = try arena.allocator().dupe(u8, s);
    return t[0..redact.scan(t).len];
}
fn mode() void {
    look.mono = false;
    switch (rnd() % 6) {
        0 => look.pretend(null, .{ 200, 200, 200 }),
        1 => {
            look.pretend(null, .{ 200, 200, 200 });
            look.mono = true;
        },
        2 => look.pretend(.{ 239, 241, 245 }, .{ 76, 79, 105 }),
        else => look.pretend(.{ 26, 27, 38 }, .{ 169, 177, 214 }),
    }
}

pub fn main(init: std.process.Init) !void {
    var obuf: [1 << 16]u8 = undefined;
    var fw = std.Io.File.stdout().writer(init.io, &obuf);
    const w = &fw.interface;
    var b = Buf.init(1 << 22);
    const al = arena.allocator();
    for (0..700) |round| {
        _ = arena.reset(.retain_capacity);
        mode();
        const big = round % 35 == 34;
        const words: u64 = if (big) 2 else 1 + rnd() % 9;
        const dict = try al.alloc(L, 1 + rnd() % 40);
        for (dict) |*l| {
            l.* = .empty;
            try line(l, words);
        }
        const count = if (big) 100 + rnd() % 600 else rnd() % 30;
        const often = if (big) 1 + rnd() % 3 else 1 + rnd() % 12;
        const old_end = rnd() % 4;
        const new_end = if (rnd() % 4 == 0) rnd() % 4 else old_end;
        var old: L = .empty;
        var new: L = .empty;
        for (0..count) |_| {
            const l = dict[rnd() % dict.len].items;
            try old.appendSlice(al, l);
            try end(&old, old_end);
            if (rnd() % often == 0) {
                const how = rnd() % 6;
                if (how == 0) continue;
                if (how == 1) {
                    try line(&new, words);
                    try end(&new, new_end);
                    try new.appendSlice(al, l);
                } else try change(&new, l);
            } else try new.appendSlice(al, l);
            try end(&new, new_end);
        }
        if (rnd() % 5 == 0 and old.items.len > 0) old.items.len -= 1;
        if (rnd() % 5 == 0 and new.items.len > 0) new.items.len -= 1;
        if (rnd() % 20 == 0) old.items.len = 0;
        if (rnd() % 20 == 0) new.items.len = 0;
        var o = diff.Opts{ .path = paths[rnd() % paths.len], .context = rnd() % 4 };
        switch (rnd() % 5) {
            0 => o.rows = rnd() % 4,
            1 => o.rows = rnd() % 40,
            else => {},
        }
        o.cols = switch (rnd() % 4) {
            0 => 80,
            1 => 24,
            2 => rnd() % 12,
            else => rnd() % 220,
        };
        o.whole = rnd() % 3 == 0;
        o.fill = rnd() % 3 == 0;
        o.edge = rnd() % 3 == 0;
        o.color = rnd() % 3 != 0;
        if (rnd() % 3 == 0) o.first = 1 + rnd() % 200000;
        if (rnd() % 2 == 0) o.masked_file = switch (rnd() % 4) {
            0 => "",
            1 => old.items[old.items.len / 2 ..],
            else => try masked(old.items),
        };
        if (rnd() % 2 == 0) o.masked_new = if (rnd() % 5 == 0) "foo\n\nbar" else try masked(new.items);
        b.truncate(0);
        const f = diff.draw(&b, old.items, new.items, o);
        try w.print("#{d} {d} {d} {d} {d} {d}\n", .{ round, f.plus, f.minus, f.places, f.hidden, f.cut });
        try w.writeAll(b.items());
    }
    // a masked line past maskedLine's 64 KB, a line past the 1024 bytes and one past the 96 tokens of `words`, 200 pairs in one block
    {
        _ = arena.reset(.retain_capacity);
        look.pretend(.{ 26, 27, 38 }, .{ 169, 177, 214 });
        look.mono = false;
        var old: L = .empty;
        var new: L = .empty;
        for (0..200) |i| {
            try old.print(al, "keep {d} this\n", .{i});
            try new.print(al, "keep {d} that\n", .{i});
        }
        try old.appendNTimes(al, 'y', 1100);
        try old.appendSlice(al, " a\n");
        try old.appendSlice(al, "a," ** 60 ++ "\n");
        try new.appendNTimes(al, 'y', 1100);
        try new.appendSlice(al, " b\n");
        try new.appendSlice(al, "a," ** 60 ++ "b\n");
        try new.appendSlice(al, key1);
        try new.append(al, ' ');
        try new.appendNTimes(al, 'z', 70_000);
        try new.append(al, '\n');
        for ([_]?[]const u8{ null, "" }) |m| {
            b.truncate(0);
            const f = diff.draw(&b, old.items, new.items, .{ .path = "a.c", .cols = 1000, .whole = true, .masked_new = m });
            try w.print("{d} {d} {d} {d} {d}\n", .{ f.plus, f.minus, f.places, f.hidden, f.cut });
            try w.writeAll(b.items());
        }
    }
    // `code` alone: every width, tint, base and mark, the lexer's state kept over 8 lines
    for (0..250) |round| {
        _ = arena.reset(.retain_capacity);
        mode();
        const lang = lex.langOf(paths[rnd() % paths.len]);
        var st = lex.State{};
        for (0..8) |_| {
            var l: L = .empty;
            try line(&l, 12);
            var mark = std.StaticBitSet(1024).initEmpty();
            for (0..3) |_| {
                const from = rnd() % 60;
                mark.setRangeValue(.{ .start = from, .end = from + rnd() % 20 }, rnd() % 4 != 0);
            }
            const tint = ([_]look.Tint{ .none, .add, .del, .cap })[rnd() % 4];
            const base = ([_]look.Role{ .text, .code, .quiet })[rnd() % 3];
            const wide = rnd() % 60;
            const has = rnd() % 2 == 0;
            const cut = rnd() % 2 == 0;
            const color = rnd() % 4 != 0;
            b.truncate(0);
            b.add("> ");
            const got = diff.code(&b, l.items, wide, lang, &st, base, tint, if (has) &mark else null, cut, color);
            try w.print("{d} {d} {d} {d} {d}\n", .{ round, got[0], got[1], st.triple, @intFromBool(st.block) });
            try w.writeAll(b.items());
            try w.writeByte('\n');
        }
    }
    try w.flush();
}
