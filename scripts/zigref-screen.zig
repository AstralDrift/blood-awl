// Reference output for src/fit_tests.blood, src/wrap_tests.blood and src/screen_tests.blood
// ("differential: ..."), from the Zig code itself: made-up terminal text (escapes whole and cut,
// wide and joining characters, broken UTF-8) through fit.zig, wrap.zig and screen.zig.
// Not part of any build. To run it, put it beside the Zig sources, screen.zig with its private names
// open, and build it as awl ships (Debug asserts on text cut inside a character):
//     mkdir /tmp/ref && cp src/*.zig scripts/zigref-screen.zig /tmp/ref && cd /tmp/ref
//     sed -i -E 's/^(fn|var|const) /pub \1 /' screen.zig
//     zig build-exe -OReleaseSmall --cache-dir /tmp/ref/cache zigref-screen.zig
//     ./zigref-screen                      the length and FNV-1a (64 bit) the Blood tests pin
//     ./zigref-screen fit|wrap|screen      the output itself, to compare with `diff_out()`
// The Blood tests redo the same steps with the same generator (awl.zigref.Lcg, awl.fit.gen).
// Change both sides together. `screen` needs /dev/ptmx: a child draws on a pty, which also gives the
// window its size, and writes the rest of its output there too; the parent reads it all.
const std = @import("std");
const linux = std.os.linux;
const Buf = @import("buf.zig").Buf;
const fit = @import("fit.zig");
const wrap = @import("wrap.zig");
const screen = @import("screen.zig");
const sys = @import("sys.zig");
const ui = @import("ui.zig");

var x: u64 = 0;
fn rnd() u64 {
    x = x *% 6364136223846793005 +% 1442695040888963407;
    return x >> 33;
}
const frags = [_][]const u8{
    "a", "b", "word", "the", "quick", " ", " ", "  ",
    ".", ",", "1.", "12.", "999)", "-", "*", "\xe2\x80\xa2",
    "\xe2\x94\x82", "\xe2\x97\x8f", "\xe2\x9c\x93", "\xe2\x94\x82 ", "\xe2\x80\xa2 ", "\x0d", "\x0d\x0a", "\x09",
    "\x1b[31m", "\x1b[0m", "\x1b[m", "\x1b[1m", "\x1b[1;38;2;10;20;30m", "\x1b[01m", "\x1b[K", "\x1b[2J",
    "\x1b[3;4H", "\x1b[", "\x1b", "\x1b]0;ti", "\x07", "\x1b\x5c", "\x1b(B", "\x1bP",
    "\x1b#", "\x1b[=p", "\x0d\x1b[K", "\xe6\xbc\xa2", "\xe5\xad\x97", "\xe3\x80\x81", "\xe3\x80\x82", "\xef\xbc\x89",
    "\xe3\x81\x8c", "\xe2\x9c\x85", "\xe2\x9a\xa0", "\xef\xb8\x8f", "\xe2\x80\x8d", "\xf0\x9f\x9a\x80", "\xf0\x9f\x91\xa9", "\xcc\x81",
    "\xc3\xa9", "\xd0\xb6", "\xe3\x80\x80", "\xe2\x80\xae", "\xc2\xa0", "\xf3\xa0\x80\x81", "\xc2\x9b", "\xe2\x80\x89",
    "\xff", "\x80", "\xc3", "\xe6\xbc", "\xf0\x9f", "\xc0\x80", "\xed\xa0\x80", "\xf4\x90\x80\x80",
    "\xe6 ", "\x00", "\x01", "\x7f", "https://example.com/a/b/c/d/e/f", "xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx", "\x1b[48;5;1;4;4;4;4;4;4;4;4;4;4;4;4;4;4;4;4;4;4;4;4;4;4;4;4;4;4;4;4;4;4;4;4;4;4;4;4;4;4;4;4;4;4;4;4;4;4;4;4;4;4;7m",
};
var g: Buf = Buf.init(1 << 16);
/// A text of `n` pieces, a line end after one in `nl` (0: none).
fn gen(n: u64, nl: u64) []const u8 {
    g.truncate(0);
    for (0..n) |_| {
        const k = rnd() % (frags.len + 24);
        if (k < frags.len) g.add(frags[k]) else if (k < frags.len + 8) g.byte(@intCast(0x20 + rnd() % 95)) else if (k < frags.len + 11) {
            const c: u32 = @intCast(rnd() % 0x110000); // of three bytes, valid or not
            g.byte(@intCast(0xe0 | ((c >> 12) & 15)));
            g.byte(@intCast(0x80 | ((c >> 6) & 63)));
            g.byte(@intCast(0x80 | (c & 63)));
        } else if (k < frags.len + 13) {
            const c: u32 = @intCast(rnd() % 0x140000); // of four
            g.byte(@intCast(0xf0 | ((c >> 18) & 7)));
            g.byte(@intCast(0x80 | ((c >> 12) & 63)));
            g.byte(@intCast(0x80 | ((c >> 6) & 63)));
            g.byte(@intCast(0x80 | (c & 63)));
        } else if (k < frags.len + 14) g.byte(@intCast(rnd() & 0xff)) else g.byte(' ');
        if (nl > 0 and rnd() % nl == 0) g.byte('\n');
    }
    return g.items();
}

var out: Buf = Buf.init(1 << 28);

fn piece(p: fit.Piece) void {
    out.print("{d} {d} ", .{ p.len, p.cols });
    if (p.show) |s| out.print("[{s}]", .{s});
}

fn fitAll() void {
    x = 11;
    for (0..4000) |_| {
        const s = gen(rnd() % 24, 9);
        const w = rnd() % 50;
        const a = fit.add(&out, s, w);
        out.print("|{d}|", .{a});
        const b = fit.addRow(&out, s, w);
        out.print("|{d}|{s}|{d}|{d}\n", .{ b, fit.row(s, w + 7), fit.cols(s), fit.prefix(s, w) });
        for (0..s.len) |i| {
            out.print("{d} ", .{fit.escape(s, i)});
            piece(fit.piece(s, i, i, i % 2 == 0));
            var sb: [16]u8 = undefined;
            if (fit.spelled(s, i, &sb)) |p| piece(p);
        }
        const n = fit.plain(g.items());
        out.print("\n{s}\n", .{g.items()[0..n]});
    }
}

fn emit(s: []const u8) void {
    out.add(s);
}
/// An SGR that wrap.zig would copy past the end of its `style`.
fn tooLong(s: []const u8) bool {
    var i: usize = 0;
    while (std.mem.indexOfPos(u8, s, i, "\x1b[")) |a| {
        const e = std.mem.indexOfScalarPos(u8, s, a, 'm') orelse return false;
        if (e + 1 - a > 96) return true;
        i = a + 1;
    }
    return false;
}
fn wrapAll() void {
    x = 12;
    var v = wrap.Wrap{ .out = &emit };
    for (0..6000) |_| {
        const w = 3 + rnd() % 80;
        const term = w + rnd() % 4;
        const step = 1 + rnd() % 12;
        const n = rnd() % 60;
        const s = if (rnd() % 100 == 0) blk: { // a word longer than the buffer for one
            _ = gen(n, 0);
            for (0..1100) |k| if (k % 7 == 0) g.add("漢") else g.byte('x');
            break :blk g.items();
        } else gen(n, 30);
        if (tooLong(s)) continue;
        v.start(w, term, "\x1b[90m│\x1b[0m ");
        var i: usize = 0;
        while (i < s.len) {
            const e = @min(i + step, s.len);
            const k = v.feed(s[i..e]);
            i += k;
            if (i < e and s[i] == '\r') {
                out.add("<cr>");
                i += 1;
            }
            if (k == 0 or s[i - 1] == '\n' or s[i - 1] == '\r') v.start(w, term, "\x1b[90m│\x1b[0m ");
        }
        out.print("|{d} {d} {d} {d} {d} {d} {d} {d}|", .{ v.col, v.gap, v.hang, v.n, v.cols, v.char, v.style_n, @intFromEnum(v.esc) });
        out.print("{d}{d}{d}{d}{d}\n", .{ @intFromBool(v.on), @intFromBool(v.quote), @intFromBool(v.first), @intFromBool(v.long), @intFromBool(v.wide) });
        v.flush();
        out.print("|{s}\n", .{v.style[0..v.style_n]});
        for ([_]usize{ 0, 1 }) |at| if (s.len > at) out.print("{d}", .{@intFromEnum(wrap.marker(s[at..@min(s.len, at + 7)]))});
    }
}

var pty: i32 = -1;
var rows: u16 = 24;
var cols: u16 = 80;
fn size() void {
    var ws: std.posix.winsize = .{ .row = rows, .col = cols, .xpixel = 0, .ypixel = 0 };
    _ = linux.ioctl(pty, linux.T.IOCSWINSZ, @intFromPtr(&ws));
}
fn openPty() void {
    pty = @intCast(sys.check(linux.openat(linux.AT.FDCWD, "/dev/ptmx", .{ .ACCMODE = .RDWR, .NOCTTY = true }, 0)) catch @panic("ptmx"));
    var zero: i32 = 0;
    _ = linux.ioctl(pty, linux.T.IOCSPTLCK, @intFromPtr(&zero));
    var n: i32 = 0;
    _ = linux.ioctl(pty, linux.T.IOCGPTN, @intFromPtr(&n));
    var nb: [32]u8 = undefined;
    const name = std.fmt.bufPrintZ(&nb, "/dev/pts/{d}", .{n}) catch unreachable;
    const s: i32 = @intCast(sys.check(linux.openat(linux.AT.FDCWD, name, .{ .ACCMODE = .RDWR, .NOCTTY = true }, 0)) catch @panic("pts"));
    var t: linux.termios = undefined;
    _ = linux.tcgetattr(s, &t);
    t.oflag.OPOST = false;
    _ = linux.tcsetattr(s, .NOW, &t);
    far = s;
}
var far: i32 = -1;
fn flushOut() void {
    sys.writeAll(1, out.items()) catch @panic("write");
    out.truncate(0);
}
const the_end = "\nTHE END\n";
fn screenAll() void {
    openPty();
    if (linux.fork() == 0) {
        _ = linux.dup2(far, 1);
        steps();
        out.add(the_end);
        flushOut();
        linux.exit_group(0);
    }
    _ = linux.close(far);
    var b: [4096]u8 = undefined;
    while (!std.mem.endsWith(u8, out.items(), the_end)) out.add(b[0 .. sys.check(linux.read(pty, &b, b.len)) catch @panic("read")]);
}
fn rowsOut(l: []const u8, rs: []const screen.Row) void {
    for (rs) |r| out.print("{d}-{d}[{s}]", .{ r.a, r.b, r.sgr });
    _ = l;
}
const bottom = [_][]const u8{ "status", "\x1b[31m> in", "漢字", "", "live 1", "live 2" };
const leads = [_][]const u8{ "", "\x1b[90m│\x1b[0m ", "\x1b[32m•\x1b[0m ", "  12. " };
var wr: [1024]screen.Row = undefined;

fn steps() void {
    x = 13;
    size();
    ui.color = true;
    out.print("{s}\n", .{ui.sty(.quiet)});
    var stale = false; // cut since the last frame: screen.zig's at() would read past its buffers
    for (0..2500) |_| {
        const op = rnd() % 16;
        switch (op) {
            0...5 => screen.feed(gen(rnd() % 40, 8)),
            6 => {
                screen.feed("\n");
                screen.feed(screen.prose_mark);
                screen.feed(leads[rnd() % leads.len]);
                screen.feed(gen(rnd() % 90, 60));
            },
            7 => {
                screen.feed("\r\x1b[K");
                screen.feed(gen(rnd() % 6, 0));
            },
            8 => screen.scrollBy(@as(isize, @intCast(rnd() % 40)) - 15),
            9 => {
                const k = rnd() % 8;
                if (k < 3) screen.toEnd() else if (k == 3) screen.reset() else if (k == 4) {
                    screen.feed(screen.prose_mark);
                    for (0..1500) |_| screen.feed("word ");
                }
            },
            10 => if (rnd() % 3 == 0) {
                const n = screen.lineCount();
                screen.cutTo(n + 2 -| rnd() % 12);
                stale = true;
            },
            11 => {
                rows = @intCast(rnd() % 30);
                cols = @intCast(rnd() % 130);
                if (rnd() % 16 == 0) rows = 600;
                size();
            },
            12 => if (!stale) screen.press(rnd() % 90, rnd() % 32),
            13 => if (!stale) screen.drag(rnd() % 90, rnd() % 32),
            14 => {
                out.add("sel:");
                screen.selection(&out);
            },
            else => if (screen.lineCount() > 0) {
                const li = rnd() % screen.lineCount();
                const l = screen.line(li);
                const w = 1 + rnd() % 110;
                const some = 1 + rnd() % 12;
                rowsOut(l, screen.wrap(l, w, rnd() % w, wr[0..some]));
                rowsOut(l, screen.rowsOf(li, w, &wr));
                const h = screen.hangOf(l, w);
                out.print("{d} {d} {d} {d}|{s}|", .{ h.cols, @intFromBool(h.bar), screen.lineCols(l), screen.rowsFrom(.{ li, rnd() % 200 }, w), l });
            },
        }
        if (rnd() % 2 == 0) {
            const k = rnd() % (bottom.len + 1);
            flushOut();
            screen.draw(bottom[0..k], if (rnd() % 3 == 0) null else .{ rnd() % 6, rnd() % 80 });
            stale = false;
        }
        out.print("\n{d}: {d} {d} {d} {d} {d} {d} ", .{ op, screen.scroll, screen.unseen, screen.moved, screen.lineCount(), screen.text.len, screen.shown_fill });
        out.print("{d}{d}[{s}]", .{ @intFromEnum(screen.esc), @intFromBool(screen.cr), screen.color[0..screen.color_n] });
        if (screen.hold) |h| out.print(" hold {d} {d}", .{ h[0], h[1] });
        if (screen.anchor) |p| out.print(" sel {d} {d} {d} {d} {d} {d}", .{ p.l, p.a, p.b, screen.head.l, screen.head.a, screen.head.b });
        out.byte('\n');
        if (rnd() % 40 == 0) out.add(screen.all());
    }
}

pub fn main(init: std.process.Init) !void {
    const args = try init.minimal.args.toSlice(init.arena.allocator());
    const dst: i32 = @intCast(linux.dup(1));
    for ([_][]const u8{ "fit", "wrap", "screen" }) |name| {
        if (args.len > 1 and !std.mem.eql(u8, args[1], name)) continue;
        out.reset();
        if (name[0] == 'f') fitAll() else if (name[0] == 'w') wrapAll() else screenAll();
        if (args.len > 1) {
            try sys.writeAll(dst, out.items());
            continue;
        }
        var h: u64 = 0xcbf29ce484222325;
        for (out.items()) |c| h = (h ^ c) *% 0x100000001b3;
        var b: [128]u8 = undefined;
        try sys.writeAll(dst, try std.fmt.bufPrint(&b, "{s} {d} {d}\n", .{ name, out.len, h }));
    }
}
