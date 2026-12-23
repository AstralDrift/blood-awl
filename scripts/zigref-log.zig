// Reference output for the "differential: ..." tests of src/log_tests.blood, src/log_print_tests.blood
// and src/log_cli_tests.blood, from the Zig code itself. Not part of any build. To run it, put it
// beside a copy of the Zig sources whose private functions are made `pub` (nothing else changes):
//     mkdir /tmp/ref && cp src/*.zig scripts/zigref-log.zig /tmp/ref && cd /tmp/ref
//     sed -i -E 's/^(    )?(fn|const [A-Z][a-z]+ = struct)\b/\1pub \2/' log.zig
//     printf 'pub const version = "0.0.0";\npub const commit = "x";\npub const no_skills = false;\npub const no_todo = false;\n' > opts.zig
//     zig build-exe --cache-dir c --dep build_options -Mroot=zigref-log.zig -Mbuild_options=opts.zig
//     for p in time print helpers cli approvals sort; do ./root $p > $p.txt; done
// The tests pin the length and the FNV-1a (64 bit) of each part. Change both sides together.
const std = @import("std");
const linux = std.os.linux;
const sys = @import("sys.zig");
const log = @import("log.zig");
const session = @import("session.zig");
const Buf = @import("buf.zig").Buf;

var w = Buf.init(1 << 30);
var x: u64 = 0;
fn rnd() u64 {
    x = x *% 6364136223846793005 +% 1442695040888963407;
    return x >> 33;
}
const rules = [_][]const u8{
    "CST6CDT,M3.2.0,M11.1.0", "CST6CDT", "CET-1CEST,M3.5.0,M10.5.0/3", "AEST-10AEDT,M10.1.0,M4.1.0/3", "<+0530>-5:30", "UTC0", "UTC", "<-03>3<-02>,M3.5.0/-2,M10.5.0/-1",
    "AAA3BBB,J60,J300", "AAA3BBB,59/1:30:15,299/-1", "AAA3BBB2:30,J1/0,J365/25", "IST-1GMT0,M10.5.0,M3.5.0/1", "AAA+3:4:5", "AB3", "AAA", "<AAA", "AAA3BB", "AAA3BBB,", "AAA3BBB,M3.2", "AAA3BBB,M13.1.0,M1.1.0", "AAA3BBB,M3.0.0,M1.1.0",
    "AAA3BBB,M3.6.0,M1.1.0", "AAA3BBB,M3.5.7,M1.1.0", "AAA3BBB,M3.5.6", "AAA3BBB,M12.5.6,M1.1.6", "AAA3BBB,J60/x,J300", "AAA-", "AAA3:", "AAA3BBBx", "",
};
const frag = [_][]const u8{ "2026", "19700", "-", "+1", "1_", "T", ":", ".", "12", "31", "00", "59", "Z", "007", " ", "x", "9999", "2026-12-12T10:11:12", "2026-02-30T", "20261212-", "101112", "-1" };
fn time() void {
    var b: [32]u8 = undefined;
    var c: [32]u8 = undefined;
    for (rules) |t| {
        var z = log.Zone{};
        z.rule = log.Zone.parseRule(t);
        if (z.rule) |r| w.print("{s}: {d} {d} {s}\n", .{ t, r.std, r.dst, if (r.has_dst) "dst" else "-" }) else w.print("{s}: null\n", .{t});
        for (0..400) |_| {
            const s = @as(i64, @intCast(rnd() % 4000000000)) * 2 - 1000000000;
            const v = log.civil(s);
            w.print("{d} {s}{s} {d}\n", .{ z.offset(s), z.fmt(s * 1000 + 7, true, &b), z.name(s * 1000, &c), z.dayStart(v.y, v.mo, v.d) });
        }
    }
    for (0..4000) |_| {
        var s = Buf.init(4096);
        defer s.free();
        for (0..rnd() % 9) |_| s.add(frag[rnd() % frag.len]);
        w.print("{s} {d} {d} ", .{ s.items(), log.parseStamp(s.items()) orelse -7, log.nameTime(s.items()) orelse -7 });
        const big = rnd();
        w.add(log.fmtDur(big >> @intCast(rnd() % 31), &b));
        const p = rnd();
        w.print(" {s}\n", .{log.fmtDur(p * rnd(), &b)});
    }
}

/// Session lines; "@T" stands for a time.
const lines = [_][]const u8{
    "{\"awl\":\"0.1.0\",\"model\":\"m1\",\"cwd\":\"/home/u/a-very-long-project-name\"}",
    "{\"awl\":\"0.2.0\",\"model\":\"m\\u001bx\",\"cwd\":\"/p\\nq/\"}",
    "{\"awl\":\"start\",\"t\":\"@T\",\"how\":\"new\",\"version\":\"0.1.0\",\"commit\":\"abc\",\"pid\":1,\"ui\":\"tui\",\"endpoint\":\"http://h\",\"model\":\"m1\",\"mode\":\"ask\",\"sandbox\":\"on\",\"network\":\"ask\",\"git_branch\":\"main\",\"git_commit\":\"16c\"}",
    "{\"awl\":\"start\",\"t\":\"@T\",\"how\":\"resume\",\"version\":\"0.1.0\",\"commit\":\"abc\",\"ui\":\"print\",\"endpoint\":\"http://h\",\"model\":\"m2\",\"mode\":\"auto\",\"sandbox\":\"off\",\"network\":\"on\",\"git_branch\":\"\",\"git_commit\":\"\"}",
    "{\"awl\":\"start\",\"t\":\"@T\",\"how\":\"rewind\",\"version\":\"0.1.0\",\"commit\":\"abc\",\"ui\":\"bg\",\"endpoint\":\"http://h\",\"mode\":\"auto\",\"sandbox\":\"on\",\"network\":\"ask\"}",
    "{\"awl\":\"start\",\"t\":\"@T\",\"how\":\"new\",\"ui\":\"sub\",\"model\":\"a/\xd0\xbc\xd0\xbe\xd0\xb4\xd0\xb5\xd0\xbb\xd1\x8c-\xd0\xbe\xd1\x87\xd0\xb5\xd0\xbd\xd1\x8c-\xd0\xb4\xd0\xbb\xd0\xb8\xd0\xbd\xd0\xbd\xd0\xb0\xd1\x8f-\xd1\x81\xd1\x82\xd1\x80\xd0\xbe\xd0\xba\xd0\xb0\"}",
    "{\"awl\":\"prompt\",\"t\":\"@T\",\"by\":\"user\"}",
    "{\"awl\":\"prompt\",\"t\":\"@T\",\"by\":\"user\"}",
    "{\"awl\":\"prompt\",\"t\":\"@T\",\"by\":\"steer\"}",
    "{\"awl\":\"prompt\",\"t\":\"@T\",\"by\":\"awl\"}",
    "{\"role\":\"user\",\"content\":\"fix the tests\"}",
    "{\"role\":\"user\",\"content\":\"  \\r\\n\\nfirst\\n\\n\\tsecond\\u0001 line \xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\"}",
    "{\"role\":\"user\",\"content\":\"[awl: note]\\n\\ndo\\nthis\\nnow\\nplease\\n\"}",
    "{\"role\":\"user\",\"content\":\"[a]\\n\\nl0\\nl1\\nl2\\nl3\\nl4\\nl5\\nl6\\nl7\\nl8\\nl9\\nl10\\nl11\\nl12\\nl13\\nl14\\nl15\\nl16\\nl17\\nl18\\nl19\\nl20\\nl21\\nl22\\nl23\\nl24\\nl25\\nl26\\nl27\\nl28\\nl29\\nl30\\nl31\\nl32\\nl33\\nl34\\nl35\\nl36\\nl37\\nl38\\nl39\\nl40\\nl41\\nl42\\nl43\\nl44\"}",
    "{\"role\":\"user\",\"content\":\"\"}",
    "{\"role\":\"user\",\"content\":\"xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx\xc3\xa9\xc3\xa9 tail\"}",
    "{\"awl\":\"request\",\"t\":\"@T\",\"ms\":1500,\"ttft_ms\":700,\"last_ms\":1200,\"model\":\"m1\",\"in\":1200,\"out\":20,\"cached\":1000}",
    "{\"awl\":\"request\",\"t\":\"@T\",\"ms\":615,\"ttft_ms\":602,\"last_ms\":606,\"model\":\"m1\",\"in\":99,\"out\":300}",
    "{\"awl\":\"request\",\"t\":\"@T\",\"ms\":952,\"ttft_ms\":651,\"model\":\"m\\n1\",\"in\":1234567,\"out\":500,\"cached\":0,\"reasoning_hidden\":true}",
    "{\"awl\":\"request\",\"t\":\"@T\",\"ms\":95200,\"ttft_ms\":null,\"model\":\"m1\",\"in\":123456,\"out\":1,\"estimated\":true}",
    "{\"awl\":\"request\",\"t\":\"@T\",\"ms\":20,\"model\":\"m1\",\"error\":\"Status\",\"http\":429,\"detail\":\"slow d\\nd\\nd\\nd\\nd\\nd\\nd\\nd\\nd\\nd\\nd\\nd\\nd\\nd\\nd\\nd\\nd\\nd\\nd\\nd\\nd\\nd\\nd\\nd\\nd\\nd\\nd\\nd\\nd\\nd\\nd\\nd\\nd\\nd\\nd\\nd\\nd\\nd\\nd\\nd\\nd\\nd\\nd\\nd\\nd\\nd\\nd\\nd\\nd\\nd\\nd\\nd\\nd\\nd\\nd\\nd\\nd\\nd\\nd\\nd\\nd\\nd\\nd\\nd\\nd\\nd\\nd\\nd\\nd\\nd\\nd\\nd\\nd\\nd\\nd\\nd\\nd\\nd\\nd\\nd\\nd\\nd\\nd\\nd\\nd\\nd\\nd\\nd\\nd\\nd\\nd\\nd\\nd\\nd\\nd\\nd\\nd\\nd\\nd\\nd\\nd\\nd\\nd\\nd\\nd\\nd\\nd\\nd\\nd\\nd\\nd\\nd\\nd\\nd\\nd\\nd\\nd\\nd\\nd\\nd\\n\"}",
    "{\"awl\":\"request\",\"t\":\"@T\",\"ms\":2000,\"model\":\"m1\",\"error\":\"Cancel\"}",
    "{\"awl\":\"request\",\"t\":\"@T\",\"ms\":3000,\"ttft_ms\":3000,\"model\":\"m3\",\"purpose\":\"summary\",\"in\":9,\"out\":5}",
    "{\"awl\":\"request\",\"t\":\"@T\",\"ms\":30,\"purpose\":\"summary\",\"error\":\"Timeout\"}",
    "{\"role\":\"assistant\",\"content\":\"On it.\",\"reasoning_content\":\"one\\ntwo\\nthree\\nfour\\nfive\",\"tool_calls\":[{\"id\":\"a\",\"type\":\"function\",\"function\":{\"name\":\"bash\",\"arguments\":\"{\\\"command\\\":\\\"make test\\\"}\"}},{\"id\":\"b\",\"type\":\"function\",\"function\":{\"name\":\"write\",\"arguments\":\"{\\\"path\\\":\\\"src/a.zig\\\",\\\"content\\\":\\\"x\\\"}\"}},{\"id\":\"c\",\"type\":\"function\",\"function\":{\"name\":\"bash\",\"arguments\":\"{\\\"command\\\":\\\"curl https://u@example.com:80/x\\\",\\\"network\\\":true}\"}}]}",
    "{\"role\":\"assistant\",\"content\":null,\"tool_calls\":[{\"id\":\"a\",\"type\":\"function\",\"function\":{\"name\":\"bash\",\"arguments\":\"{\\\"command\\\":\\\"git status -s\\\\necho hi\\\",\\\"background\\\": true}\"}},{\"id\":\"b\",\"type\":\"function\",\"function\":{\"name\":\"edit\",\"arguments\":\"{\\\"file_path\\\":\\\"a.txt\\\"}\"}},{\"id\":\"c\",\"type\":\"function\",\"function\":{\"name\":\"fetch\",\"arguments\":\"{\\\"url\\\":\\\"https://h.org?q\\\"}\"}},{\"id\":\"d\",\"type\":\"function\",\"function\":{\"name\":\"mcp_x\\n\",\"arguments\":\"{\\\"q\\\":1}\"}}]}",
    "{\"role\":\"assistant\",\"content\":\"\",\"tool_calls\":[{\"id\":\"a\",\"type\":\"function\",\"function\":{\"name\":\"bash\",\"arguments\":\"{\\\"cmd\\\":\\\"\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\xc3\xa9\\\"}\"}},{\"id\":\"b\",\"type\":\"function\",\"function\":{\"name\":\"write\",\"arguments\":\"{\\\"path\\\":\\\".env\\\"}\"}},{\"id\":\"c\",\"type\":\"function\",\"function\":{\"name\":\"read\",\"arguments\":\"{}\"}},{\"id\":\"d\",\"type\":\"function\",\"function\":{\"name\":\"bash\",\"arguments\":\"not json\"}}]}",
    "{\"role\":\"assistant\",\"content\":\"\"}",
    "{\"role\":\"assistant\",\"content\":\"Done.\\n\\nzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzz\"}",
    "{\"role\":\"assistant\",\"content\":\"a\",\"reasoning_content\":\"\\n\\none line\"}",
    "{\"awl\":\"tool\",\"t\":\"@T\",\"ms\":2900,\"tool\":\"bash\",\"status\":\"failed\",\"exit\":2,\"by\":\"user\"}",
    "{\"awl\":\"tool\",\"t\":\"@T\",\"ms\":1,\"tool\":\"bash\",\"status\":\"failed\",\"by\":\"mode\"}",
    "{\"awl\":\"tool\",\"t\":\"@T\",\"ms\":0,\"tool\":\"bash\",\"status\":\"ok\",\"by\":\"prefix\",\"net\":true}",
    "{\"awl\":\"tool\",\"t\":\"@T\",\"ms\":5000,\"tool\":\"bash\",\"status\":\"timeout\",\"job\":3,\"by\":\"awl\"}",
    "{\"awl\":\"tool\",\"t\":\"@T\",\"ms\":5000,\"tool\":\"bash\",\"status\":\"timeout\"}",
    "{\"awl\":\"tool\",\"t\":\"@T\",\"tool\":\"bash\",\"status\":\"background\",\"job\":4,\"by\":\"env\"}",
    "{\"awl\":\"tool\",\"t\":\"@T\",\"tool\":\"bash\",\"status\":\"background\"}",
    "{\"awl\":\"tool\",\"t\":\"@T\",\"ms\":1,\"tool\":\"bash\",\"status\":\"refused\",\"by\":\"no_terminal\"}",
    "{\"awl\":\"tool\",\"t\":\"@T\",\"ms\":1,\"tool\":\"write\",\"status\":\"refused\",\"by\":\"mode\"}",
    "{\"awl\":\"tool\",\"t\":\"@T\",\"ms\":1,\"tool\":\"bash\",\"status\":\"refused\",\"by\":\"sandbox\"}",
    "{\"awl\":\"tool\",\"t\":\"@T\",\"ms\":1,\"tool\":\"bash\",\"status\":\"refused\",\"by\":\"env\"}",
    "{\"awl\":\"tool\",\"t\":\"@T\",\"ms\":1,\"tool\":\"bash\",\"status\":\"refused\"}",
    "{\"awl\":\"tool\",\"t\":\"@T\",\"ms\":1,\"tool\":\"bash\",\"status\":\"refused\",\"by\":\"bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\"}",
    "{\"awl\":\"tool\",\"t\":\"@T\",\"ms\":1,\"tool\":\"bash\",\"status\":\"declined\",\"by\":\"user\"}",
    "{\"awl\":\"tool\",\"t\":\"@T\",\"ms\":1,\"tool\":\"bash\",\"status\":\"interrupted\",\"by\":\"sandbox\"}",
    "{\"awl\":\"tool\",\"t\":\"@T\",\"tool\":\"read\",\"status\":\"cut\"}",
    "{\"awl\":\"tool\",\"t\":\"@T\",\"tool\":\"read\",\"status\":\"skipped\"}",
    "{\"awl\":\"tool\",\"t\":\"@T\",\"tool\":\"read\",\"status\":\"invalid\"}",
    "{\"awl\":\"tool\",\"t\":\"@T\",\"tool\":\"rd\",\"status\":\"unknown\"}",
    "{\"awl\":\"tool\",\"t\":\"@T\",\"tool\":\"read\",\"status\":\"odd\\n\"}",
    "{\"awl\":\"tool\",\"t\":\"@T\",\"tool\":\"write\",\"status\":\"ok\",\"ms\":3}",
    "{\"awl\":\"tool\",\"t\":\"@T\",\"tool\":\"edit\",\"status\":\"ok\",\"ms\":3,\"by\":\"user\"}",
    "{\"awl\":\"tool\",\"t\":\"@T\",\"ms\":7,\"tool\":\"bash\",\"status\":\"ok\",\"then\":1}",
    "{\"role\":\"tool\",\"tool_call_id\":\"a\",\"content\":\"FAIL\\n[exit 2]\"}",
    "{\"role\":\"tool\",\"tool_call_id\":\"b\",\"content\":\"wrote 1 bytes\"}",
    "{\"role\":\"tool\",\"tool_call_id\":\"c\",\"content\":\"not run: no\"}",
    "{\"role\":\"tool\",\"tool_call_id\":\"d\",\"content\":\"o0\\no1\\no2\\no3\\no4\\no5\\no6\\no7\\no8\\no9\\no10\\no11\\no12\\no13\"}",
    "{\"role\":\"tool\",\"tool_call_id\":\"d\",\"content\":\"o0\\no1\\no2\\no3\\no4\\no5\\no6\\no7\\no8\\no9\\no10\\no11\\no12\"}",
    "{\"role\":\"tool\",\"content\":\"a\\n[exit 9]\"}",
    "{\"role\":\"tool\",\"content\":\"The user declined\"}",
    "{\"awl\":\"approval\",\"t\":\"@T\",\"ms\":2500,\"for\":\"command\",\"answer\":\"prefix\",\"by\":\"user\",\"prefix\":\"make\"}",
    "{\"awl\":\"approval\",\"t\":\"@T\",\"ms\":900,\"for\":\"file\",\"answer\":\"always\",\"by\":\"user\"}",
    "{\"awl\":\"approval\",\"t\":\"@T\",\"ms\":700,\"for\":\"network\",\"answer\":\"no\"}",
    "{\"awl\":\"approval\",\"t\":\"@T\",\"for\":\"guarded\",\"answer\":\"yes\"}",
    "{\"awl\":\"approval\",\"t\":\"@T\",\"ms\":61000,\"for\":\"mcp\",\"answer\":\"stop\"}",
    "{\"awl\":\"approval\",\"t\":\"@T\",\"ms\":3,\"for\":\"odd\",\"answer\":\"hm\"}",
    "{\"awl\":\"approval\",\"t\":\"@T\",\"ms\":11,\"for\":\"command\",\"answer\":\"yes\"}",
    "{\"awl\":\"approval\",\"t\":\"@T\",\"ms\":12,\"for\":\"command\",\"answer\":\"no\"}",
    "{\"awl\":\"approval\",\"t\":\"@T\",\"ms\":13,\"answer\":\"yes\"}",
    "{\"awl\":\"approval\",\"t\":\"@T\",\"for\":\"network\",\"answer\":\"yes\"}",
    "{\"awl\":\"mode\",\"t\":\"@T\",\"mode\":\"auto\",\"by\":\"approval\"}",
    "{\"awl\":\"mode\",\"t\":\"@T\",\"mode\":\"plan\",\"by\":\"user\"}",
    "{\"awl\":\"network\",\"t\":\"@T\",\"network\":\"on\",\"by\":\"zz\"}",
    "{\"awl\":\"network\",\"t\":\"@T\",\"network\":\"off\",\"by\":\"env\"}",
    "{\"awl\":\"model\",\"t\":\"@T\",\"from\":\"m1\",\"to\":\"m2\",\"step\":2}",
    "{\"awl\":\"context\",\"t\":\"@T\",\"action\":\"reset\",\"dropped\":12,\"tokens\":20000}",
    "{\"awl\":\"context\",\"t\":\"@T\",\"action\":\"elide\",\"outputs\":3}",
    "{\"awl\":\"context\",\"t\":\"@T\",\"action\":\"compact\",\"dropped\":4,\"tokens\":999}",
    "{\"awl\":\"end\",\"t\":\"@T\",\"outcome\":\"done\",\"ms\":8300}",
    "{\"awl\":\"end\",\"t\":\"@T\",\"outcome\":\"cancelled\",\"ms\":90061000}",
    "{\"awl\":\"end\",\"t\":\"@T\",\"outcome\":\"max_steps\",\"ms\":3600000}",
    "{\"awl\":\"end\",\"t\":\"@T\",\"outcome\":\"deadline\"}",
    "{\"awl\":\"end\",\"t\":\"@T\",\"outcome\":\"budget\",\"ms\":1}",
    "{\"awl\":\"end\",\"t\":\"@T\",\"outcome\":\"failed\",\"error\":\"Net\\nwork wwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwww\",\"ms\":59999}",
    "{\"awl\":\"odd\",\"t\":\"@T\",\"x\":1}",
    "{\"awl\":\"late\",\"model\":\"x\"}",
    "{\"role\":\"user\",\"content\":\"tor",
    "{\"role\":\"system\",\"content\":\"s\"}",
    "",
    "{}",
    "{\"awl\":\"tool\",\"t\":\"yesterday\",\"tool\":\"wr\\u001b[2Jite\\nX\",\"status\":\"ok\",\"ms\":18}",
    "{\"awl\":\"approval\",\"t\":\"@T\",\"ms\":-5,\"for\":\"command\",\"answer\":\"yes\",\"prefix\":\"git \\\"x\\\"\"}",
};
/// A session of 1 to 60 lines drawn from `lines`, the clock running on.
fn sess(t: *Buf) void {
    t.reset();
    var ms: i64 = 1797069600000 + @as(i64, @intCast(rnd() % 86400000));
    var sb: [24]u8 = undefined;
    for (0..1 + rnd() % 60) |_| {
        const l = lines[rnd() % lines.len];
        ms += @intCast(if (rnd() % 8 == 0) rnd() % 40000000 else rnd() % 4000);
        if (std.mem.indexOf(u8, l, "@T")) |k| {
            t.add(l[0..k]);
            t.add(session.stamp(ms, &sb));
            t.add(l[k + 2 ..]);
        } else t.add(l);
        t.byte('\n');
    }
}
const toks = [_][]const u8{ "a", "Bc", " ", "\n", "\r", "é", "✓", "😀", "\t", "\x1b[2m", "\x1b[31m", "\x1b[3", "\x1b[", "\xc2", "\x9b", "\x80", "\x7f", "\x00", "https://", "://", "@", "/", ".zig", ".", ":80", "?", "xyzxyzxyzxyzxyzxyzxyzxyzxyzxyz", "BUILD", "\xf0\x9f", "\"" };
fn text(t: *Buf, max: u64) void {
    t.reset();
    for (0..rnd() % (max + 1)) |_| t.add(toks[rnd() % toks.len]);
}
fn print() void {
    var t = Buf.init(1 << 20);
    var z = log.Zone{};
    for (0..300) |i| {
        z.rule = log.Zone.parseRule(rules[i % 4]);
        const opts = log.Opts{ .zone = &z, .full = i % 3 == 1, .color = i % 2 == 1 };
        sess(&t);
        var rd: log.Reader = undefined;
        rd.init(t.items());
        defer rd.deinit();
        rd.clean = i % 5 != 0;
        var st = log.Stats{};
        var day: i64 = std.math.minInt(i64);
        while (rd.next()) |e| {
            st.add(&e, rd.fba.allocator());
            log.timeline(&w, &e, &st, opts, &day, rd.fba.allocator());
            log.jsonEvent(&w, &e);
        }
        if (st.run_open) st.no_end += 1;
        log.footer(&w, &st, opts);
        log.row(&w, opts, i * 7, &st, st.start, if (i % 11 == 0) null else st.last);
        log.jsonRow(&w, "s", "/p", &st, st.start, if (i % 11 == 0) null else st.last);
    }
}
fn helpers() void {
    var t = Buf.init(1 << 20);
    const z = log.Zone{};
    for (0..3000) |i| {
        const opts = log.Opts{ .zone = &z, .full = i % 3 == 1, .color = i % 2 == 1 };
        text(&t, 14);
        const s = t.items();
        log.padTo(&w, s, rnd() % 20);
        w.byte('|');
        log.right(&w, s, rnd() % 20);
        w.byte('|');
        log.oneLine(&w, s, rnd() % 40);
        w.byte('|');
        log.addLines(&w, s);
        w.byte('|');
        log.block(&w, opts, s, rnd() % 4, if (i % 5 == 0) "label: " else "");
        log.scrub(s, i % 2 == 0, i % 7 == 0);
        w.add(s);
        const ms = rnd() % 5000;
        const ttft = rnd() % 5000;
        const last = rnd() % 5000;
        w.print("{?d}\n", .{log.tokRate(ms, ttft, last, rnd() % 9000, rnd() % 4 == 0)});
    }
}
const days = [_][]const u8{ "today", "yesterday", "2026-12-12", "2026-02-29", "2024-02-29", "2026-3-01", "2026-13-01", "+026-01-31", "20x6-01-31", "2026-04-31", "1970-01-01", "9999-12-31", "" };
fn cli() void {
    var t = Buf.init(1 << 20);
    var kb: [512]u8 = undefined;
    var z = log.Zone{};
    for (0..rules.len) |i| {
        z.rule = log.Zone.parseRule(rules[i]);
        for (days) |d| {
            const now: i64 = @intCast(rnd());
            if (log.dayRange(&z, d, now)) |r| w.print("{s} {d} {d}\n", .{ d, r[0], r[1] }) else w.print("{s} null\n", .{d});
        }
    }
    const needles = [_][]const u8{ "a", "bc", "zx", "build", "\n", "é", "nope", "xyzxyz" };
    for (0..3000) |i| {
        const opts = log.Opts{ .zone = &z, .color = i % 2 == 1 };
        text(&t, 30);
        const s = t.items();
        var shown: usize = rnd() % 7;
        var total: usize = 0;
        log.matches(&w, opts, if (i % 3 == 0) null else @intCast(rnd()), "what", s, needles[rnd() % needles.len], &shown, &total);
        w.print("{d} {d} {s} {s}\n", .{ shown, total, log.pathPattern(s, &kb), log.urlHost(s) orelse "-" });
    }
}
var mem = Buf.init(1 << 30);
var fba: std.heap.FixedBufferAllocator = undefined;
/// Many approvals: groups that tie.
fn approvals() void {
    var t = Buf.init(1 << 20);
    for (0..40) |i| {
        var rep = log.Approvals{ .a = fba.allocator() };
        for (0..1 + i / 2) |_| {
            sess(&t);
            rep.add(t.items());
        }
        log.printApprovals(&w, &rep);
    }
}
/// The sort alone, with sizes that reach every part of pdq.
fn sort() void {
    const kinds = [_][]const u8{ "command", "file", "network" };
    const keys = [_][]const u8{ "?", "a", "b" };
    for (0..400) |i| {
        var rep = log.Approvals{ .a = fba.allocator() };
        const mode = i % 5; // drawn, all equal, falling with a few ties, nearly sorted, rising then falling
        const len = rnd() % (if (i % 9 == 0) @as(u64, 900) else 120);
        for (0..len) |k| rep.groups.append(rep.a, .{
            .kind = kinds[if (mode == 0) rnd() % 3 else 0],
            .key = keys[if (mode == 0) rnd() % 3 else 0],
            .n = switch (mode) {
                0 => rnd() % 4,
                1 => 1,
                2 => k + 1 - @as(u64, if (k % 23 == 7) 1 else 0),
                3 => if (rnd() % 20 == 0) rnd() % 50 else (len - k) / 2,
                else => @min(k, len - k) / 2,
            },
            .yes = k,
        }) catch unreachable;
        std.sort.pdq(log.Group, rep.groups.items, {}, log.lessGroup);
        for (rep.groups.items) |g| w.print("{d} ", .{g.yes});
        w.byte('\n');
        std.sort.heap(log.Group, rep.groups.items, {}, log.lessGroup); // pdq's way out of bad pivots
        for (rep.groups.items) |g| w.print("{d} ", .{g.yes});
        w.byte('\n');
    }
}
pub fn main(init: std.process.Init.Minimal) !void {
    _ = mem.extend(0);
    fba = std.heap.FixedBufferAllocator.init(mem.base.?[0..mem.cap]);
    const parts = [_]struct { n: []const u8, seed: u64, f: *const fn () void }{
        .{ .n = "time", .seed = 44, .f = &time },     .{ .n = "print", .seed = 44, .f = &print },
        .{ .n = "helpers", .seed = 45, .f = &helpers }, .{ .n = "cli", .seed = 44, .f = &cli },
        .{ .n = "approvals", .seed = 46, .f = &approvals }, .{ .n = "sort", .seed = 47, .f = &sort },
    };
    for (parts) |p| if (std.mem.eql(u8, p.n, std.mem.span(init.args.vector[1]))) {
        x = p.seed;
        p.f();
    };
    try sys.writeAll(sys.stdout, w.items());
}
