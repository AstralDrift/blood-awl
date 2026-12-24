// The expected length and FNV-1a (awl.zigref.fnv1a) of the test "zig 0.16: made-up output ..." of
// src/tools_live_tests.blood, from the Zig code itself. Not part of any build. To run it, put it
// beside a copy of the Zig sources whose private names are made `pub`:
//     mkdir DIR && cp src/*.zig scripts/zigref-tools_live.zig DIR && cd DIR
//     sed -i -E 's/^(    )?(fn|const|var) /\1pub \2 /; s/^    pub (const|var) /    \1 /' tools.zig
//     printf 'pub const version = "0.0.0";\npub const commit = "x";\npub const no_skills = false;\npub const no_todo = false;\n' > opts.zig
//     zig build-exe -OReleaseSafe --cache-dir c --dep build_options -Mroot=zigref-tools_live.zig -Mbuild_options=opts.zig -femit-bin=ref
//     ./ref > out        (stdout: the whole text; stderr: its length and FNV-1a)
// Change both sides together.
const std = @import("std");
const sys = @import("sys.zig");
const redact = @import("redact.zig");
const tools = @import("tools.zig");
const Buf = @import("buf.zig").Buf;

var x: u64 = 43;
fn rnd() u64 {
    x = x *% 6364136223846793005 +% 1442695040888963407;
    return x >> 33;
}
const h = "-----BEGIN RSA " ++ "PRIVATE KEY-----";
const e = "-----END RSA " ++ "PRIVATE KEY-----";
const l64 = "MIIEowIBAAKCAQEAq7Bz/9f+aB3dE5fG7hJ9kL1mN3pQ5rS7tU9vW1xY3z5AbC7d";
const parts = tools.test_keys ++ [_][]const u8{
    h,   h,    e,           e,          l64,  l64,    "\n",        "\n",  "\n", "\r",  "\r",  "\r\n", "\x1b[32m", "\x1b[m\x1b[K", "\x1b[20G", "\x1b[", "\x1b", "aws_secret_access_key=",
    " ", ": ", "k.pem:12:", "     7\t", "\t", "word", "55% of it", "\\n", "-",  "sk-", "eyJ", "AK",   "1234567", "é",
};
var w: Buf = undefined;
fn put(s: []const u8) void {
    w.print("{d} ", .{s.len});
    w.add(s);
    w.byte('\n');
}
pub fn main() !void {
    w = Buf.init(1 << 26);
    const fill = "ab cd\n" ** 1000;
    const p = &tools.running;
    var t: [4096]u8 = undefined;
    var b: [4096]u8 = undefined;
    for (0..500) |round| {
        redact.on = round % 16 != 15;
        var n: usize = 0;
        const np = 1 + rnd() % 14;
        for (0..np) |_| {
            const s = parts[rnd() % parts.len];
            @memcpy(t[n..][0..s.len], s);
            n += s.len;
        }
        if (rnd() % 4 == 0) n = rnd() % (n + 1);
        @memcpy(b[0..n], t[0..n]);
        const c = tools.collapse(b[0..n], rnd() % (n + 1));
        w.print("{d} {d} ", .{ round, c.n });
        if (c.fresh) |f| w.print("{d} ", .{f}) else w.add("n ");
        put(b[0..c.n]);
        const at = rnd() % (n + 1);
        w.print("{d} {d} {d}\n", .{ tools.clearOf(t[0..n], at), tools.clearOf(t[0..n], null), tools.utf8Floor(t[0..at]) });
        const lost: usize = if (rnd() % 2 == 0) 0 else if (rnd() % 2 == 0) 1024 else rnd() % 100;
        const open = rnd() % 3 > 0;
        @memcpy(b[0..n], t[0..n]);
        put(tools.liveText(b[0..n], lost, open));
        if (rnd() % 4 == 0) p.start();
        const cut = rnd() % (n + 1);
        p.feed(t[0..cut], 1);
        if (rnd() % 3 == 0) put(p.b[0..p.make()]);
        p.feed(t[cut..n], 2);
        if (rnd() % 5 == 0) p.trim(rnd() % (p.n + 1));
        if (rnd() % 6 == 0) for (0..rnd() % 8) |_| p.feed(fill, 3);
        w.print("{d} {d} {d} {d}\n", .{ p.n, p.lines, @intFromBool(p.cr), @intFromBool(p.cut) });
        put(p.b[0..p.make()]);
    }
    try sys.writeAll(1, w.items());
    var hash: u64 = 0xcbf29ce484222325;
    for (w.items()) |c| hash = (hash ^ c) *% 0x100000001b3;
    std.debug.print("{d} {d}\n", .{ w.len, hash });
}
