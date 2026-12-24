// The expected length and FNV-1a (awl.zigref.fnv1a) of the test "zig 0.16: the kept head and tail ..." of
// src/tools_spawn_tests.blood, from the Zig code itself: 200 made-up outputs go through the real spawn, and what it
// keeps of each is written down. Not part of any build. To run it, put it beside a copy of the Zig sources whose
// private names are made `pub`:
//     mkdir DIR && cp src/*.zig scripts/zigref-tools-spawn.zig DIR && cd DIR
//     sed -i -E 's/^(    )?(fn|const|var) /\1pub \2 /; s/^    pub (const|var) /    \1 /' tools.zig
//     printf 'pub const version = "0.0.0";\npub const commit = "x";\npub const no_skills = false;\npub const no_todo = false;\n' > opts.zig
//     zig build-exe -OReleaseSafe --cache-dir c --dep build_options -Mroot=zigref-tools-spawn.zig -Mbuild_options=opts.zig -femit-bin=ref
//     ./ref FILE > out        (FILE: a scratch file; stdout: the whole text; stderr: its length and FNV-1a)
// Change both sides together.
const std = @import("std");
const linux = std.os.linux;
const sys = @import("sys.zig");
const redact = @import("redact.zig");
const tools = @import("tools.zig");
const Buf = @import("buf.zig").Buf;

var x: u64 = 77;
fn rnd() u64 {
    x = x *% 6364136223846793005 +% 1442695040888963407;
    return x >> 33;
}
const l64 = "MIIEowIBAAKCAQEAq7Bz/9f+aB3dE5fG7hJ9kL1mN3pQ5rS7tU9vW1xY3z5AbC7d";
const words = [_][]const u8{ " ", "word", "x = 1;", "\t", "é", "10→", "\x1b[32m", "\x1b[m\x1b[K", "-", "55% of it", "/a/b.c:12:", "sk-", "eyJ", "👍", "aws_secret_access_key=", "\xa9" };

/// One piece of an output in style `st`; `n` counts the pieces.
fn piece(w: *Buf, st: u64, n: u64) void {
    const r = rnd();
    if (r % 97 == 0) return w.add(tools.test_keys[rnd() % tools.test_keys.len]);
    if (r % 389 == 1) { // a private key of many lines
        w.add("-----BEGIN RSA " ++ "PRIVATE KEY-----\n");
        for (0..rnd() % 400) |_| w.add(l64 ++ "\n");
        return w.add("-----END RSA " ++ "PRIVATE KEY-----\n");
    }
    switch (st) {
        0 => w.print("line {d} {s}\n", .{ n, words[rnd() % words.len] }),
        1 => w.print("p {d}{s}", .{ n, ([_][]const u8{ "\r", "\r", "\r", "\r\n", "\n", "\r\r" })[rnd() % 6] }),
        2 => w.add(words[rnd() % words.len]), // one long line
        else => {
            w.add(words[rnd() % words.len]);
            if (r % 11 == 0) w.add("\n");
            if (r % 23 == 0) w.add("\r");
            if (r % 311 == 5) for (0..rnd() % 14000) |_| w.byte('.');
        },
    }
}

pub fn main(init: std.process.Init.Minimal) void {
    var it = init.args.iterate();
    _ = it.next();
    const file = it.next().?;
    var w = Buf.init(1 << 20);
    var o = Buf.init(1 << 20);
    var all = Buf.init(16 << 20);
    var cb: [600]u8 = undefined;
    for (0..200) |i| {
        const st = rnd() % 4;
        const size = switch (rnd() % 6) {
            0 => rnd() % 300,
            1 => 8160 + rnd() % 64,
            2 => 20448 + rnd() % 64,
            3 => 20480 + rnd() % 4096,
            4 => 65500 + rnd() % 72,
            else => rnd() % 100000,
        };
        const find = i % 5 == 4;
        const code = if (rnd() % 8 == 0) @as(u64, 3) else 0;
        redact.on = i % 7 != 0;
        w.reset();
        var n: u64 = 0;
        while (w.len < size) : (n += 1) piece(&w, st, n);
        if (w.len > size and rnd() % 2 == 0) w.len = size; // often cut anywhere
        const zf = sys.open(file, .{ .ACCMODE = .WRONLY, .CREAT = true, .TRUNC = true }, 0o600) catch unreachable;
        sys.writeAll(zf, w.items()) catch unreachable;
        sys.close(zf);
        const cmd = std.fmt.bufPrintZ(&cb, "cat {s}; exit {d}", .{ file, code }) catch unreachable;
        const av = [_:null]?[*:0]const u8{ "/bin/bash", "-c", cmd };
        o.reset();
        o.add("base:");
        const ok = tools.spawn(&av, 20_000, &o, if (find) .find else .bash, false, null) catch unreachable;
        all.print("== {d} {d} {d} {d} {}\n", .{ i, st, w.len, code, ok });
        // the log's name as LOG, and the log removed
        const s = o.items();
        const at = std.mem.indexOf(u8, s, " is in /tmp/awl-");
        if (at) |k| {
            const from = k + " is in ".len;
            const log = s[from .. std.mem.indexOfPos(u8, s, from, ".log").? + 4];
            var p: usize = 0;
            while (std.mem.indexOfPos(u8, s, p, log)) |q| : (p = q + log.len) {
                all.add(s[p..q]);
                all.add("LOG");
            }
            all.add(s[p..]);
            var zb: [128]u8 = undefined;
            _ = linux.unlinkat(linux.AT.FDCWD, sys.z(&zb, log), 0);
        } else all.add(s);
        all.add("\n");
    }
    sys.writeAll(1, all.items()) catch {};
    var h: u64 = 0xcbf29ce484222325;
    for (all.items()) |c| h = (h ^ c) *% 0x100000001b3;
    std.debug.print("{d} {d}\n", .{ all.len, h });
}
