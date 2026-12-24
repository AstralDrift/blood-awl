// Reference output for the "differential: ..." tests of src/agent_usage_tests.blood, from the Zig code
// itself. Not part of any build. To run it, put it beside a copy of the Zig sources, with agent.zig's
// private names made `pub`:
//     mkdir /tmp/ref && cp src/*.zig scripts/zigref-agent-usage.zig /tmp/ref && cd /tmp/ref
//     sed -i -E 's/^(    )?(noinline )?(fn|const|var) /\1pub \2\3 /; s/^    pub (const|var) /    \1 /' agent.zig
//     printf 'pub const version = "0.0.0";\npub const commit = "x";\npub const no_skills = false;\npub const no_todo = false;\n' > bo.zig
//     zig build-exe -OReleaseSmall --cache-dir c --dep build_options -Mroot=zigref-agent-usage.zig -Mbuild_options=bo.zig -femit-bin=ref
//     ./ref tokens > out; ./ref panel > out
// The Blood test redoes the same steps with the same generator and pins the length of `out` and its FNV-1a.
const std = @import("std");
const sys = @import("sys.zig");
const agent = @import("agent.zig");
const Buf = @import("buf.zig").Buf;

var x: u64 = 0;
fn rnd() u64 {
    x = x *% 6364136223846793005 +% 1442695040888963407;
    return x >> 33;
}
/// A count of any size up to 63 bits, small ones as often as big ones.
fn num() u64 {
    const v = rnd() << 31 | rnd();
    return v >> @intCast(rnd() % 63);
}
const labels = [_][]const u8{ "", "fix the parser\nand its tests", "  \t padded \r\n x", "ünïcode label that is far too long to fit", "日本語のとても長いラベルですからここで切れますよねえ", "a\tb", "exactly twenty-six columns", "exactly twenty-seven column", "€€€€€€€€€€€€€€€€x", "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaé", "\xff\xfe short" };

pub fn main(init: std.process.Init.Minimal) void {
    var it = init.args.iterate();
    _ = it.next();
    const what = it.next() orelse "tokens";
    var o = Buf.init(1 << 26);
    if (std.mem.eql(u8, what, "tokens")) {
        x = 7;
        for (0..60000) |i| {
            const n = if (i % 4 == 0) rnd() % 200_000_000 else num();
            var b: [32]u8 = undefined;
            o.add(agent.fmtTokens(n, b[0 .. 3 + rnd() % 6]));
            o.byte(' ');
            const u = agent.Usage{ .input = num(), .output = num(), .estimated = num(), .requests = rnd() % 4 };
            o.add(agent.usageShort(u, b[0 .. 12 + rnd() % 21]));
            o.byte('\n');
        }
    } else {
        x = 11;
        for (0..400) |k| {
            agent.token_use = .{};
            agent.n_reqs = 0;
            agent.n_turns = 0;
            const big = k % 5 == 0;
            for (0..rnd() % (if (k % 9 == 0) @as(u64, 300) else 20)) |_| {
                if (agent.n_turns == 0 or rnd() % 3 == 0) agent.startTurnUse(labels[rnd() % labels.len]);
                const in = if (big) num() else rnd() % 90_000;
                const r = agent.Usage{ .input = in, .output = if (big) num() else rnd() % 4_000, .cached = @min(in, if (rnd() % 3 == 0) 0 else rnd() % 90_000), .requests = 1, .estimated = if (rnd() % 8 == 0) in else 0 };
                agent.token_use.add(r);
                agent.hist_req[agent.n_reqs % agent.max_reqs] = .{ .input = @truncate(r.input), .cached = @truncate(r.cached) };
                agent.n_reqs += 1;
                agent.hist_turn[(agent.n_turns - 1) % agent.max_turns].use.add(r);
                if (rnd() % 5 == 0) agent.countSub(rnd() % 50_000, rnd() % 900, rnd() % 60_000, rnd() % 7);
            }
            agent.usagePanel(&o, rnd() % 140);
            o.print("\n= {d} {d}\n", .{ agent.tokens_in, agent.tokens_out });
        }
    }
    sys.writeAll(1, o.items()) catch {};
}
