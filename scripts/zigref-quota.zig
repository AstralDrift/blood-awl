// Reference output for the "differential: ..." tests of src/quota_tests.blood, from the Zig code
// itself. Not part of any build. To run it, put it beside the Zig sources, with the private
// functions it calls made public:
//     mkdir /tmp/ref && cp src/*.zig scripts/zigref-quota.zig /tmp/ref && cd /tmp/ref &&
//     sed -i -E 's/^fn (parse|failure|usageSql|json|tsTarget)\(/pub fn \1(/; s/^var loaded/pub var loaded/; s/for \(1\.\.r\.n_models\)/for (1..@max(1, r.n_models))/' quota.zig &&
//     zig run -O ReleaseSmall --cache-dir cache zigref-quota.zig -- text > out
// (and the same with `json` and `panel`; the last substitution: a reply without rows makes quota.zig
// count from 1 to 0, which ends a ReleaseSmall build with a segmentation fault). ReleaseSmall, as the release is built: the replies hold
// numbers whose sums do not fit 64 bits, and wrap there. The Blood test redoes the same steps with
// the same generator and pins the length of `out` and its FNV-1a (64 bit):
//     python3 -c "d=open('out','rb').read();h=0xcbf29ce484222325
// for c in d: h=((h^c)*0x100000001b3)&(2**64-1)
// print(len(d),h)"
// Change both sides together.
const std = @import("std");
const linux = std.os.linux;
const auth = @import("auth.zig");
const quota = @import("quota.zig");
const sys = @import("sys.zig");
const Buf = @import("buf.zig").Buf;

var x: u64 = 0;
fn rnd() u64 {
    x = x *% 6364136223846793005 +% 1442695040888963407;
    return x >> 33;
}
fn one(frags: []const []const u8) []const u8 {
    return frags[rnd() % frags.len];
}

const key_frags = [_][]const u8{
    "\"project\":\"p-1\"",          "\"project\":\"p-1\"",      "\"project\":\"\"",       "\"project\":\"p/x\"",     "\"project\":7",           "\"region\":\"eu-w1\"", "\"region\":\"\"",
    "\"region\":\"a.b\"",           "\"location\":\"us\"",      "\"location\":\"eu\"",    "\"location\":\"global\"", "\"location\":\"asia-e1\"", "\"location\":\"" ++ "l" ** 170 ++ "\"",
    "\"usage_table\":\"ds.t_*\"",   "\"usage_table\":\"ds.t\"", "\"usage_table\":\"d.s.t\"", "\"usage_table\":\"d*.t\"", "\"usage_table\":\"\"", "\"usage_table\":\"t` OR 1\"",
    "\"user\":\"a\\\"b@c\"",        "\"user\":null",            "\"token_cmd\":\"\"",     "\"token_cmd\":\"echo \\u00e9\"", "\"endpoint\":\"http://h:1//\"", "\"endpoint\":\"https://x/" ++ "e" ** 480 ++ "\"", "\"other\":[1,{}]",
};
const text_frags = [_][]const u8{ "{\"gcp\":[]}", "[]", "{}", "{\"gcp\":null}", "", "{\"gcp\":{\"project\":\"p\"}", "\"gcp\"", "{\"a\":1,\"gcp\":{\"project\":\"p\"}}" };
const body_frags = [_][]const u8{
    "", "{}", "<html>", "{\"error\":\"x\"}", "{\"error\":{\"message\":\" no access \\n\"}}", "{\"error\":{\"message\":\"set a quota project first\"}}", "{\"error\":{\"message\":\"\"}}", "{\"error\":{\"message\":5}}",
    "{\"error\":{\"code\":403,\"message\":\"" ++ "m\\u00e9 " ** 150 ++ "\"}}", "{\"error\":{\"message\":\"p\",\"details\":[\"VPC_SERVICE_CONTROLS\"]}}", "vpcServiceControlsUniqueIdentifier",
};

fn textOut(w: *std.Io.Writer) !void {
    x = 81;
    var b = Buf.init(1 << 16);
    var out = Buf.init(1 << 20);
    var nb: [16 << 10]u8 = undefined;
    for (0..12000) |i| {
        b.reset();
        if (rnd() % 12 == 0) b.add(one(&text_frags)) else {
            b.add("{\"gcp\":{");
            for (0..1 + rnd() % 5) |k| {
                if (k > 0) b.add(",");
                b.add(if (k == 0) key_frags[rnd() % 2] else one(&key_frags));
            }
            b.add("}}");
        }
        quota.gcp = null;
        if (quota.parse(b.items())) |_| {} else |e| {
            try w.print("{s}\n", .{@errorName(e)});
            continue;
        }
        const c = quota.gcp orelse {
            try w.writeAll("-\n");
            continue;
        };
        try w.print("{s} {s} {s} {s} {s} {s} {s}\n", .{ c.project, c.region, c.location, c.usage_table, c.user, c.token_cmd, c.endpoint });
        quota.loaded = true;
        auth.default_cmd = null;
        sys.envp = if (rnd() % 2 == 0) &.{} else &.{"AWL_KEY=k"};
        try w.print("{s} {s}\n", .{ quota.vertexUrl() orelse "-", auth.default_cmd orelse "-" });
        if (c.usage_table.len > 0) {
            out.reset();
            quota.usageSql(c, &out, @intCast(rnd() % 800), rnd() % 2 == 0);
            try w.print("{s}\n", .{out.items()});
        }
        // the query string without its two times
        const t = quota.tsTarget(c, one(&.{ "a=\"b\" AND c~d_e.f-g", "\xc3\xa9 /:%" }), 3600, @as(i64, @intCast(60 + i % 7)), rnd() % 2 == 0, &nb).?;
        const s0 = std.mem.indexOf(u8, t, "startTime=").? + 10;
        const s1 = std.mem.indexOf(u8, t, "endTime=").? + 8;
        try w.print("{s}{s}{s}\n", .{ t[0..s0], t[s0 + 24 .. s1], t[s1 + 24 ..] });
    }
    for (0..3000) |_| {
        out.reset();
        const st = [_]u16{ 0, 200, 401, 403, 403, 404, 503 };
        const s = st[rnd() % st.len];
        quota.failure(one(&.{ "BigQuery", "" }), s, one(&body_frags), &out);
        try w.print("{s}\n", .{out.items()});
    }
}

// ---- whole reports, over a socket ----

const num_frags = [_][]const u8{ "0", "7", "999", "1000", "41000", "99999", "2000000", "123456789", "9223372036854775807", "9223372036854775808", "18446744073709551615", "18446744073709551616", "-1", "+5", "1_000", "x", "" };
const day_frags = [_][]const u8{ "2026-12-16", "2026-12-15", "", "2026-12-14" };
const model_frags = [_][]const u8{ "gemini-3-pro", "gemini-3-flash", "g\\u00e9", "", "all models", "m" ** 130 };
const metric_frags = [_][]const u8{ "generate_content_input_tokens_per_minute", "generate_content_output_token_x", "generate_content_tokens", "generate_content_requests", "generate_content_requests", "generate_content_other", "training_jobs" };
const unit_frags = [_][]const u8{ "1/min/{project}", "1/min/{project}", "1/min/{project}", "1/min", "1/d", "" };
const limit_frags = [_][]const u8{ "600", "2000000", "1", "9223372036854775807", "-1", "0", "9223372036854775808", "5", "x" };
const err_frags = [_][]const u8{ "{\"error\":{\"message\":\"Permission denied\"}}", "{\"error\":{\"message\":\"Request is prohibited\",\"d\":\"VPC_SERVICE_CONTROLS\"}}", "nope", "" };

fn row(b: *Buf) void {
    b.add("{\"f\":[");
    const n: u64 = if (rnd() % 12 == 0) 4 + rnd() % 4 else 6;
    for (0..n) |i| {
        if (i > 0) b.add(",");
        if (rnd() % 60 == 0) {
            b.add("{\"v\":null}");
            continue;
        }
        b.add("{\"v\":\"");
        b.add(if (i == 0) one(&day_frags) else if (i == 1) one(&model_frags) else if (rnd() % 6 == 0) one(&num_frags) else num_frags[rnd() % 8]);
        b.add("\"}");
    }
    b.add("]}");
}
fn metrics(b: *Buf) void {
    b.add("{\"metrics\":[");
    for (0..rnd() % 5) |i| {
        if (i > 0) b.add(",");
        b.add("{\"metric\":\"");
        b.add(one(&metric_frags));
        b.add("\",\"consumerQuotaLimits\":[");
        for (0..1 + rnd() % 2) |k| {
            if (k > 0) b.add(",");
            b.add("{\"unit\":\"");
            b.add(one(&unit_frags));
            b.add("\",\"quotaBuckets\":[");
            for (0..rnd() % 4) |j| {
                if (j > 0) b.add(",");
                b.add("{\"effectiveLimit\":\"");
                b.add(one(&limit_frags));
                b.add("\"");
                if (rnd() % 5 > 0) {
                    b.add(",\"dimensions\":{\"region\":\"");
                    b.add(if (rnd() % 5 == 0) "eu" else "us-east4");
                    b.add("\"");
                    if (rnd() % 5 > 0) {
                        b.add(",\"base_model\":\"");
                        b.add(one(&model_frags));
                        b.add("\"");
                    }
                    b.add("}");
                }
                b.add("}");
            }
            b.add("]}");
        }
        b.add("]}");
    }
    b.add("]");
    if (rnd() % 3 == 0) b.add(one(&.{ ",\"nextPageToken\":\"page2\"", ",\"nextPageToken\":\"\"", ",\"nextPageToken\":\"" ++ "t" ** 513 ++ "\"" }));
    b.add("}");
}
fn series(b: *Buf) void {
    b.add("{\"timeSeries\":[");
    for (0..rnd() % 4) |i| {
        if (i > 0) b.add(",");
        b.add("{\"resource\":{\"labels\":{\"model_user_id\":\"");
        b.add(one(&model_frags));
        b.add("\"}}");
        if (rnd() % 8 > 0) {
            b.add(",\"points\":[");
            for (0..rnd() % 4) |k| {
                if (k > 0) b.add(",");
                b.add("{\"value\":{\"int64Value\":\"");
                b.add(if (rnd() % 6 == 0) one(&num_frags) else num_frags[rnd() % 8]);
                b.add("\"}}");
            }
            b.add("]");
        }
        b.add("}");
    }
    b.add("]}");
}
const n_cases = 250;
const n_slots = 11;
var wires: [n_cases * n_slots][]const u8 = undefined;

fn wire(b: *Buf, body: *Buf, slot: usize) void {
    b.reset();
    body.reset();
    if (rnd() % 14 == 0) {
        b.add("HTTP/1.1 ");
        b.add(one(&.{ "401 X", "403 X", "404 X", "500 X", "200 OK", "200 OK" }));
        body.add(one(&err_frags));
    } else {
        b.add("HTTP/1.1 200 OK");
        if (slot == 0) {
            b.add("");
            body.add(if (rnd() % 12 == 0) "{\"jobComplete\":false" else "{\"jobComplete\":true");
            body.add(",\"rows\":[");
            for (0..rnd() % 9) |i| {
                if (i > 0) body.add(",");
                row(body);
            }
            body.add("]}");
        } else if (slot <= 2) metrics(body) else if (slot == 9) body.add(one(&.{ "{\"state\":\"ENABLED\"}", "{\"state\":\"DISABLED\"}" })) else series(body);
    }
    b.print("\r\nContent-Length: {d}\r\n\r\n", .{body.len});
    b.add(body.items());
    if (rnd() % 40 == 0) b.truncate(rnd() % b.len);
}
fn has(s: []const u8, n: []const u8) bool {
    return std.mem.indexOf(u8, s, n) != null;
}
fn slotOf(s: []const u8) usize {
    if (has(s, "/queries")) return 0;
    if (has(s, "consumerQuotaMetrics")) return if (has(s, "pageToken=")) 2 else 1;
    if (!has(s, "timeSeries")) return 9;
    if (has(s, "type%3D%22input")) return 3;
    if (has(s, "type%3D%22output")) return 4;
    if (has(s, "token_count")) return 5;
    if (has(s, "model_invocation_count")) return 6;
    if (has(s, "Period=86400s")) return 7;
    if (has(s, "Period=604800s")) return 8;
    return 10;
}
/// Answers each connection's one request; the case is the number in the project's name.
fn serve(ls: i32) !void {
    while (true) {
        const fd: i32 = @intCast(try sys.check(linux.accept4(ls, null, null, linux.SOCK.CLOEXEC)));
        defer sys.close(fd);
        var rq: [32 << 10]u8 = undefined;
        var n: usize = 0;
        while (true) {
            const k = sys.read(fd, rq[n..]) catch 0;
            n += k;
            if (k == 0) break;
            const h = std.mem.indexOf(u8, rq[0..n], "\r\n\r\n") orelse continue;
            if (rq[0] == 'G' or (n > h + 4 and std.mem.endsWith(u8, rq[0..n], "}}]}"))) break;
        }
        const p = (std.mem.indexOf(u8, rq[0..n], "/projects/p-") orelse continue) + 12;
        const e = std.mem.indexOfScalarPos(u8, rq[0..n], p, '/').?;
        const c = try std.fmt.parseInt(usize, rq[p..e], 10);
        const line = rq[0..std.mem.indexOfScalar(u8, rq[0..n], '\n').?];
        sys.writeAll(fd, wires[c * n_slots + slotOf(line)]) catch {};
    }
}

fn reportOut(w: *std.Io.Writer, full: bool) !void {
    x = 82;
    var b = Buf.init(1 << 20);
    var body = Buf.init(1 << 20);
    for (&wires, 0..) |*wi, i| {
        wire(&b, &body, i % n_slots);
        wi.* = try std.heap.page_allocator.dupe(u8, b.items());
    }
    sys.envp = &.{ "PATH=/usr/bin:/bin", "AWL_AGY=off" };
    sys.setupSignals();
    const ls: i32 = @intCast(try sys.check(linux.socket(linux.AF.INET, linux.SOCK.STREAM | linux.SOCK.CLOEXEC, 0)));
    var addr = linux.sockaddr.in{ .port = 0, .addr = @bitCast([4]u8{ 127, 0, 0, 1 }) };
    _ = try sys.check(linux.bind(ls, @ptrCast(&addr), @sizeOf(linux.sockaddr.in)));
    var alen: linux.socklen_t = @sizeOf(linux.sockaddr.in);
    _ = try sys.check(linux.getsockname(ls, @ptrCast(&addr), &alen));
    _ = try sys.check(linux.listen(ls, 16));
    const pid = try sys.check(linux.fork());
    if (pid == 0) {
        serve(ls) catch {};
        linux.exit_group(0);
    }
    var eb: [64]u8 = undefined;
    const ep = try std.fmt.bufPrint(&eb, "http://127.0.0.1:{d}", .{std.mem.bigToNative(u16, addr.port)});
    var out = Buf.init(1 << 20);
    quota.loaded = true;
    quota.path = "/etc/accounts";
    for (0..n_cases) |i| {
        var pb: [16]u8 = undefined;
        const c = quota.Gcp{ .project = try std.fmt.bufPrint(&pb, "p-{d}", .{i}), .usage_table = if (rnd() % 10 == 0) "" else "ds.t", .token_cmd = "echo tok", .endpoint = ep };
        const win: quota.Window = switch (rnd() % 3) {
            0 => .@"24h",
            1 => .@"7d",
            else => .@"30d",
        };
        out.reset();
        out.print("{d}\n", .{i});
        quota.gcp = c;
        if (!full) {
            var r = quota.Report{};
            defer r.deinit();
            try quota.read(c, win, "u@x", rnd() % 8 == 0, &r);
            quota.json(c, &r, &out);
            const good = try quota.doctor(&out);
            out.print("{d}\n", .{@intFromBool(good)});
        } else {
            const good = try quota.panel(win, &out);
            out.print("{d}\n", .{@intFromBool(good)});
            try quota.brief(&out);
        }
        try w.writeAll(out.items());
    }
    _ = linux.kill(@intCast(pid), linux.SIG.KILL);
    var st: u32 = 0;
    _ = linux.wait4(@intCast(pid), &st, 0, null);
}

pub fn main(init: std.process.Init.Minimal) !void {
    var it = init.args.iterate();
    _ = it.next();
    const what = it.next() orelse "text";
    const obuf = try std.heap.page_allocator.alloc(u8, 64 << 20);
    var w = std.Io.Writer.fixed(obuf);
    if (std.mem.eql(u8, what, "text")) try textOut(&w) else try reportOut(&w, std.mem.eql(u8, what, "panel"));
    try sys.writeAll(1, w.buffered());
}
