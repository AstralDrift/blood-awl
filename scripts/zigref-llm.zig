// Reference output for the "differential: ..." tests of src/llm_text_tests.blood (`text`) and
// src/llm_tests.blood (`stream`), from the Zig code itself. Not part of any build. To run it, put it
// beside the Zig sources, with the private functions it calls made public:
//     mkdir /tmp/ref && cp src/*.zig scripts/zigref-llm.zig /tmp/ref && cd /tmp/ref &&
//     sed -i -E 's/^fn (hintMs|quotaGone|parseModels|tooLarge)\(/pub fn \1(/; s/^var kept_fd/pub var kept_fd/' llm.zig &&
//     zig run --cache-dir cache zigref-llm.zig -- text > out
// The Blood test redoes the same steps with the same generator and pins the length of `out` and
// its FNV-1a (64 bit): python3 -c "d=open('out','rb').read();h=0xcbf29ce484222325
// for c in d: h=((h^c)*0x100000001b3)&(2**64-1)
// print(len(d),h)"
// Change both sides together.
const std = @import("std");
const linux = std.os.linux;
const http = @import("http.zig");
const llm = @import("llm.zig");
const redact = @import("redact.zig");
const sys = @import("sys.zig");
const ui = @import("ui.zig");
const Buf = @import("buf.zig").Buf;

var x: u64 = 0;
fn rnd() u64 {
    x = x *% 6364136223846793005 +% 1442695040888963407;
    return x >> 33;
}
fn rb() u8 {
    return @intCast(rnd() & 0xff);
}
fn one(frags: []const []const u8) []const u8 {
    return frags[rnd() % frags.len];
}
fn glue(b: *Buf, n: u64, frags: []const []const u8) void {
    for (0..n) |_| b.add(one(frags));
}
fn opt(w: *std.Io.Writer, v: ?u64) !void {
    if (v) |n| try w.print("{d}\n", .{n}) else try w.writeAll("-\n");
}

const call_frags = [_][]const u8{
    "<tool_call>",   "<tool_call>",    "</tool_call>",  "</tool_call>",                 "<function=bash>", "<function=",   "</function>",
    "</function>",   "<parameter=a>",  "</parameter>",  "<arg_key>k</arg_key>",         "<arg_value>",     "</arg_value>", "[TOOL_CALLS]",
    "[ARGS]",        "<|python_tag|>", "</think>",      "```",                          "\n",              "\n",           " ",
    "\t",            "bash",           "re.ad-1",       "a b",                          "{",               "}",            "[",
    "]",             ",",              ":",             "\"name\":\"bash\"",            "\"name\"",        "\"x\"",        "\"arguments\":{}",
    "\"arguments\"", "\"parameters\":{\"type\":\"object\"}", "\"parameters\":{\"properties\":1}", "\"parameters\":{\"a\":\"}\\\"\"}", "\"description\":1", "\"function\":{\"name\":\"f\",\"arguments\":1}", "1",
    "{\"name\":\"bash\",\"arguments\":{}}", "{\"name\": \"read\", \"parameters\": {\"p\": \"]\"}}", "\\", "\"", ">", "true",
};
const hint_frags = [_][]const u8{ "try again in ", "Try Again IN ", "retry in ", "1", "30", ".", ".5", "2.25", "ms", "s", "m", "h", " ", "x", "99999999999999999999", "\"insufficient_quota\"", "UsageLimitError", "\"" };
const cmd_frags = [_][]const u8{ "{", "}", "\"command\"", "\"a\"", ":", ":", ",", "\"", "\"", "abc", "\\n", "\\u0061", "\\", " ", "[1,2]", "{\"command\":\"x\"}", "12", "\"command\":\"abcdefgh" };
const loop_frags = [_][]const u8{ "The same line again. ", "a", "xy", "0123456789abcdef", "\n", "Wait, no. " ** 25, "é", "| 1 | 2 |\n" };
const id_frags = [_][]const u8{ "\"id\":\"a\"", "\"id\":\"models/g-1\"", "\"id\":\"b\\u00e9\"", "\"id\":1", "\"id\":\"a\",\"context_length\":8192", "\"id\":\"b\",\"max_model_len\":\"4096\",\"context_length\":7", "\"id\":\"c\",\"context_length\":null", "\"id\":\"d\",\"context_length\":1.5", "\"object\":\"model\"" };
const arch_frags = [_][]const u8{ "", "", ",\"architecture\":\"llama\"", ",\"architecture\":null", ",\"architecture\":{}", ",\"architecture\":{\"x\":[1],\"input_modalities\":[\"text\",\"image\"]}", ",\"architecture\":{\"input_modalities\":[\"text\"]}", ",\"architecture\":{\"input_modalities\":\"image\"}", ",\"architecture\":{\"input_modalities\":[\"image\",{\"a\":1}]}", ",\"architecture\":{\"input_modalities\":[\"image\"],\"input_modalities\":[]}" };
const named_frags = [_][]const u8{ "{\"name\":\"a\"}", "{\"name\":\"a\",\"capabilities\":[\"vision\"]}", "{\"model\":\"b\\u00e9\",\"capabilities\":[\"completion\"]}", "{\"model\":\"models/g-1\",\"capabilities\":[\"multimodal\"]}", "{\"name\":null}", "{\"capabilities\":{\"a\":[]},\"other\":1}", "{\"capabilities\":[\"vision\"]}", "7" };

fn textOut(w: *std.Io.Writer) !void {
    x = 71;
    var b = Buf.init(1 << 20);
    for (0..60000) |_| {
        b.reset();
        const n = rnd() % 14;
        glue(&b, n, &call_frags);
        if (llm.textToolCall(b.items())) |c| try w.print("{s} {s}\n", .{ c.format, c.name }) else try w.writeAll("-\n");
    }
    for (0..8000) |_| {
        b.reset();
        const n = rnd() % 9;
        glue(&b, n, &hint_frags);
        try opt(w, llm.hintMs(b.items()));
        try w.print("{d}\n", .{@intFromBool(llm.quotaGone(b.items()))});
    }
    for (0..8000) |_| {
        b.reset();
        if (rnd() % 4 > 0) b.add("{");
        const n = rnd() % 10;
        glue(&b, n, &cmd_frags);
        try w.print("{d}\n", .{@intFromBool(llm.tooLarge(b.items(), 1 + rnd() % 8))});
    }
    for (0..3000) |_| {
        b.reset();
        const n = rnd() % 40;
        glue(&b, n, &loop_frags);
        const at = b.len;
        const m = 1 + rnd() % 12;
        glue(&b, m, &loop_frags);
        var unit: [4096]u8 = undefined;
        const k = @min(b.len - at, unit.len);
        @memcpy(unit[0..k], b.items()[at..][0..k]);
        const to = rnd() % 20000;
        while (b.len < to) b.add(unit[0..k]);
        if (rnd() % 4 == 0) glue(&b, 1, &loop_frags);
        if (llm.looping(b.items())) |l| try w.print("{d} {d}\n", .{ l.block, l.start }) else try w.writeAll("-\n");
    }
    var ids = Buf.init(1 << 20);
    for (0..6000) |_| {
        b.reset();
        b.add("{");
        if (rnd() % 2 == 0) {
            b.add("\"models\":");
            if (rnd() % 8 == 0) b.add("null") else {
                b.add("[");
                for (0..rnd() % 3) |i| {
                    if (i > 0) b.add(",");
                    b.add(one(&named_frags));
                }
                b.add("]");
            }
            b.add(",");
        }
        b.add("\"data\":[");
        for (0..rnd() % 4) |i| {
            if (i > 0) b.add(",");
            b.add("{");
            b.add(if (rnd() % 3 > 0) id_frags[rnd() % 3] else one(&id_frags));
            b.add(one(&arch_frags));
            b.add("}");
        }
        b.add(one(&.{ "]}", "]}", "]}", "]}", "]} ", "]", "]}x", "],\"data\":[]}", "],\"z\":{\"y\":[1,2]}}" }));
        ids.reset();
        var out: [2]llm.ModelInfo = undefined;
        if (llm.parseModels(b.items(), &ids, &out)) |l| {
            for (l) |m| try w.print("{s} {d} {d};", .{ m.id, m.ctx, if (m.vision) |v| @as(u32, @intFromBool(v)) else 2 });
            try w.writeAll("\n");
        } else |e| try w.print("{s}\n", .{@errorName(e)});
    }
}

// ---- whole replies over a socket ----

const para = "Hmm, the caller passes bytes, not characters. So the cut lands mid-character when there is an \\u00e9 or \\u2713 in it. " ++
    "Let me read the function again, line by line: first it trims, then it looks for the colon, and only then does it copy. " ++
    "No, wait: the copy comes first, which explains the empty name in the third case. What would a test for that look like? ";
/// The request's key, and one of a shape redact.zig knows (in pieces: tests/lint.sh).
const the_key = "local+key/42";
const shaped = "gh" ++ "p_" ++ "aB3dE5fG7hJ9kL1mN3pQ5rS7tU9vW1xY3z5A";

const field_frags = [_][]const u8{
    "\"role\":\"assistant\"", "\"content\":\"hi \"", "\"content\":\"h\\u00e9 \\\"q\\\"\\n\"", "\"content\":\"\"", "\"content\":null", "\"content\":\"" ++ para ** 2 ++ "\"", "\"content\":\"" ++ para ** 2 ++ "\"",
    "\"reasoning_content\":\"hm \"", "\"reasoning_content\":\"\"", "\"reasoning_content\":null", "\"reasoning\":\"why \"", "\"reasoning\":\"" ++ para ** 2 ++ "\"", "\"reasoning_content\":\"" ++ para ** 2 ++ "\"",
    "\"tool_calls\":[]", "\"tool_calls\":null", "\"content\":5", "\"x\":{\"content\":[1,{}]}",
};
const index_frags = [_][]const u8{ "", "", "", "\"index\":0,", "\"index\":0,", "\"index\":1,", "\"index\":1,", "\"index\":2,", "\"index\":null,", "\"index\":\"1\",", "\"index\":3.0,", "\"index\":16,", "\"index\":-1," };
const callid_frags = [_][]const u8{ "", "", "", "\"id\":\"\",", "\"id\":null,", "\"id\":\"c1\",", "\"id\":\"c2\",", "\"id\":\"c\\u00e93\",\"type\":\"function\"," };
const extra_frags = [_][]const u8{ "", "", "", "\"extra_content\":null,", "\"extra_content\":{\"google\":null},", "\"extra_content\":{\"google\":{\"thought_signature\":\"c2ln\"}},", "\"extra_content\":{\"google\":{\"thought_signature\":null},\"y\":1}," };
const fn_frags = [_][]const u8{
    "\"function\":null", "\"function\":{}", "\"function\":{\"name\":\"bash\",\"arguments\":\"{\\\"command\\\":\\\"\"}", "\"function\":{\"name\":\"read\"}", "\"function\":{\"name\":null,\"arguments\":\"ls\"}", "\"function\":{\"arguments\":\"x\\\"}\"}", "\"function\":{\"name\":\"\",\"arguments\":null}", "\"function\":{\"name\":\"_a\",\"arguments\":\"{}\",\"z\":0}",
};
const fin_frags = [_][]const u8{ "", "", "", ",\"finish_reason\":null", ",\"finish_reason\":\"stop\"", ",\"finish_reason\":\"length\"", ",\"index\":0" };
const usage_frags = [_][]const u8{ "\"prompt_tokens\":7", "\"prompt_tokens\":\"12\"", "\"completion_tokens\":99999999999", "\"completion_tokens\":3.0", "\"completion_tokens_details\":null", "\"completion_tokens_details\":{\"reasoning_tokens\":5}", "\"completion_tokens_details\":{\"reasoning_tokens\":null}", "\"prompt_tokens_details\":{\"cached_tokens\":6,\"b\":[]}", "\"prompt_cache_hit_tokens\":8", "\"prompt_cache_hit_tokens\":null", "\"total\":1", "\"prompt_tokens\":null" };
const err_frags = [_][]const u8{
    "null", "{}", "\"text\"", "{\"message\":null}", "{\"message\":\"Rate limit. Please try again in 1.5s.\",\"code\":\"rate\"}", "{\"message\":\"no credit\",\"type\":\"insufficient_quota\"}", "{\"message\":\"bad key " ++ the_key ++ "\"}", "{\"message\":\"key " ++ shaped ++ " refused\"}", "{\"code\":\"" ++ the_key ++ "\"}", "{\"message\":\"" ++ "long " ** 120 ++ "\"}",
};
const odd_frags = [_][]const u8{ "{}", "[]", "null", "", "{\"choices\":null}", "{\"choices\":[{}]}", "{\"choices\":[{\"delta\":null}]}", " {} ", "{\"choices\":[]} x", "{\"choices\":[}", "{\"id\":\"" ++ the_key ++ "\",", "not json", "{\"choices\":[],\"choices\":[]}", "[DONE] ", "[DONE" };

const loop_events = [_][]const u8{
    "data: {\"choices\":[{\"delta\":{\"content\":\"" ++ para ** 2 ++ "\"}}]}\n\n",
    "data: {\"choices\":[{\"delta\":{\"reasoning\":\"" ++ para ** 2 ++ "\"}}]}\n\n",
    "data: {\"choices\":[{\"delta\":{\"content\":\"" ++ "\\u00e9" ** 900 ++ "\"}}]}\r\n",
    "data: {\"choices\":[{\"delta\":{\"reasoning_content\":\"" ++ "ab. " ** 300 ++ "\"}},{\"delta\":{\"content\":\"" ++ "0123456789" ** 100 ++ "\"}}]}\n\n",
};

fn payload(b: *Buf) void {
    const k = rnd() % 40;
    if (k <= 17) {
        b.add("{\"choices\":[{\"delta\":{");
        const n = if (rnd() % 4 == 0) rnd() % 4 else 1;
        for (0..n) |i| {
            if (i > 0) b.add(",");
            b.add(if (rnd() % 40 == 0) one(&field_frags) else field_frags[rnd() % 15]);
        }
        b.add("}");
        b.add(one(&fin_frags));
        b.add("}]}");
    } else if (k <= 33) {
        b.add("{\"choices\":[{\"delta\":{\"tool_calls\":[");
        for (0..1 + rnd() % 2) |i| {
            if (i > 0) b.add(",");
            b.add("{");
            b.add(if (rnd() % 40 == 0) one(&index_frags) else index_frags[rnd() % 11]);
            b.add(one(&callid_frags));
            b.add(one(&extra_frags));
            b.add(one(&fn_frags));
            b.add("}");
        }
        b.add("]}}]}");
    } else if (k <= 38) {
        b.add(if (rnd() % 2 == 0) "{\"choices\":[],\"usage\":{" else "{\"usage\":{");
        for (0..rnd() % 4) |i| {
            if (i > 0) b.add(",");
            b.add(usage_frags[rnd() % 11]);
        }
        b.add("}}");
    } else if (rnd() % 2 == 0) {
        b.add("{\"error\":");
        b.add(one(&err_frags));
        b.add("}");
    } else b.add(one(&odd_frags));
}
/// `s` in chunks of random sizes, without the last chunk.
fn chunks(b: *Buf, s: []const u8) void {
    var at: usize = 0;
    while (at < s.len) {
        const k = @min(1 + rnd() % 3000, s.len - at);
        b.print("{x}\r\n", .{k});
        b.add(s[at..][0..k]);
        b.add("\r\n");
        at += k;
    }
}
const n_wires = 2500;
const Wire = struct { b: []const u8, keep: bool };
var wires: [n_wires]Wire = undefined;

fn wire(b: *Buf, body: *Buf) bool {
    b.reset();
    body.reset();
    var whole = true;
    const bad = rnd() % 6 == 0;
    if (bad) {
        const n = 1 + rnd() % 3;
        for (0..n) |_| if (rnd() % 4 == 0) glue(body, 200, &err_frags) else body.add(one(&err_frags));
        if (rnd() % 5 == 0) body.add("Jinja Exception: x");
        b.add("HTTP/1.1 ");
        b.add(one(&.{ "401 Unauthorized", "429 Too Many Requests", "500 Internal Server Error", "503 X", "204 No Content" }));
        b.add("\r\n");
        b.add(one(&.{ "", "", "Retry-After: 2\r\n", "retry-after-ms: 70\r\n", "Retry-After: soon\r\n" }));
    } else {
        const loop = rnd() % 80; // a reply that repeats itself: its text or reasoning (0-7), a call's arguments (8)
        const n = if (loop < 8) 18 else if (loop == 8) 100 else rnd() % 14;
        const same = one(&loop_events);
        const tool = one(&.{ "bash", "write" });
        for (0..n) |i| {
            if (loop <= 8) {
                if (loop < 8) body.add(same) else {
                    body.print("data: {{\"choices\":[{{\"delta\":{{\"tool_calls\":[{{\"index\":0,\"function\":{{\"name\":\"{s}\",\"arguments\":\"", .{if (i == 0) tool else ""});
                    body.add(if (i == 0) "{\\\"command\\\":\\\"" else para ** 18);
                    body.add("\"}}]}}]}\n\n");
                }
                continue;
            }
            const line = body.len;
            body.add(one(&.{ "data: ", "data: ", "data: ", "data: ", "data: ", "data: ", "data: ", "data: ", "data:", "data:   ", ": note", "event: x\ndata: ", " data: " }));
            payload(body);
            if (rnd() % 80 == 0) body.items()[line + rnd() % (body.len - line)] = rb();
            body.add(one(&.{ "\n\n", "\n\n", "\r\n\r\n", "\n" }));
        }
        if (rnd() % 5 > 0) body.add("data: [DONE]\n\n");
        b.add("HTTP/1.1 200 OK\r\nContent-Type: text/event-stream\r\n");
    }
    const how = rnd() % 5;
    if (how == 0) {
        b.add("\r\n"); // the body ends when the server closes
        b.add(body.items());
        whole = false;
    } else if (how == 1) {
        b.print("Content-Length: {d}\r\n\r\n", .{body.len});
        b.add(body.items());
    } else {
        b.add("Transfer-Encoding: chunked\r\n\r\n");
        chunks(b, body.items());
        b.add("0\r\n\r\n");
    }
    if (rnd() % 12 == 0) {
        b.truncate(rnd() % (b.len + 1));
        whole = false;
    }
    return whole;
}

/// Answers a request whose body names wire i, then closes, or waits for the next one when the wire is whole.
fn serve(ls: i32) !void {
    while (true) {
        const fd = try sys.check(linux.accept4(ls, null, null, linux.SOCK.CLOEXEC));
        while (true) {
            var rq: [4096]u8 = undefined;
            var n: usize = 0;
            while (n == 0 or rq[n - 1] != ';') {
                const k = sys.read(@intCast(fd), rq[n..]) catch 0;
                if (k == 0) break;
                n += k;
            }
            if (n == 0 or rq[n - 1] != ';') break;
            const at = std.mem.lastIndexOfScalar(u8, rq[0..n], '\n').? + 1;
            const wi = wires[try std.fmt.parseInt(usize, rq[at .. n - 1], 10)];
            sys.writeAll(@intCast(fd), wi.b) catch break;
            if (!wi.keep) break;
        }
        sys.close(@intCast(fd));
    }
}

fn streamOut(w: *std.Io.Writer) !void {
    x = 72;
    ui.quiet = true;
    var b = Buf.init(16 << 20);
    var body = Buf.init(16 << 20);
    for (&wires) |*wi| {
        const keep = wire(&b, &body);
        wi.* = .{ .b = try std.heap.page_allocator.dupe(u8, b.items()), .keep = keep };
    }
    sys.setupSignals(); // SIGPIPE off, in the server too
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
    var ub: [64]u8 = undefined;
    const cfg = llm.Cfg{ .url = try http.parseUrl(try std.fmt.bufPrint(&ub, "http://127.0.0.1:{d}", .{std.mem.bigToNative(u16, addr.port)})), .key = the_key };
    http.idle_ms = 5000;
    var t = llm.Turn{};
    for (0..n_wires) |i| {
        llm.think_max = if (rnd() % 4 == 0) 30 else 0;
        llm.repeat_on = rnd() % 5 > 0;
        redact.on = rnd() % 5 > 0;
        var nb: [24]u8 = undefined;
        t.reset();
        const r = llm.stream(cfg, &.{ "", try std.fmt.bufPrint(&nb, "{d}", .{i}), ";" }, &t);
        // whether the connection is kept: known where the reply was read to its end
        const kept: u32 = if (r) |_| (if (wires[i].keep and !t.overflow and !t.think_cut and t.repeat == .none) @intFromBool(llm.kept_fd >= 0) else 2) else |_| 2;
        try w.print("{d} ", .{i});
        try w.writeAll(if (r) |_| "ok" else |e| @errorName(e));
        try w.print(" {d} {d} {d}{d}{d}{d} {d}\n", .{ llm.last_status, if (llm.retry_ms) |m| m + 1 else 0, @intFromBool(llm.spent), @intFromBool(llm.template_err), @intFromBool(llm.err_event), @intFromBool(llm.lasting), kept });
        if (r) |_| {} else |_| try w.print("{s}\n{s}\n", .{ llm.detail[0..llm.detail_len], llm.said() });
        try w.print("{d} {d} {d} {d} {d} {d}{d}{d} {s} {d} {d} {d} {d}\n", .{ t.n, t.prompt_tokens, t.completion_tokens, t.cached_tokens, t.reasoning_bytes, @intFromBool(t.length_cut), @intFromBool(t.overflow), @intFromBool(t.think_cut), @tagName(t.repeat), t.repeat_block, t.repeat_cut, t.reasoning_tokens, @intFromBool(t.first_ns > 0 and t.last_ns >= t.first_ns) });
        try w.print("{s}\n{s}\n", .{ t.content.items(), t.reasoning.items() });
        for (t.calls[0..t.n]) |*c| try w.print("{s}|{s}|{d} {s}|{s}\n", .{ c.id.get(), c.name.get(), c.args.len, c.args.items()[0..@min(c.args.len, 3000)], c.sig.items() });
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
    if (std.mem.eql(u8, what, "text")) try textOut(&w);
    if (std.mem.eql(u8, what, "stream")) try streamOut(&w);
    try sys.writeAll(1, w.buffered());
}
