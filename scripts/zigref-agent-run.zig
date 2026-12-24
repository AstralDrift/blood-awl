// Reference output for src/agent_run_diff_tests.blood, from the Zig code itself: whole runs of the
// agent against a model server it forks (that file says what is in the script), and with an argument
// the arithmetic on counts, limits, prices and times of any size. Not part of any build. To run it, put
// it beside the Zig sources in a folder of its own (DIR), with the script and agent.zig's private names public:
//     cp src/*.zig scripts/zigref-agent-run.zig DIR
//     sed -n '/^priv const script/,/^"#$/p' src/agent_run_diff_tests.blood | sed '1d;$d' > DIR/zigref-agent-run.txt
//     cd DIR && sed -i -E 's/^(noinline )?(fn|var|const) /pub \1\2 /' agent.zig
//     printf 'pub const version: []const u8 = "0.0.0";\npub const commit: []const u8 = "unknown";\npub const no_skills = false;\npub const no_todo = false;\n' > bo.zig
//     zig build-exe -OReleaseSmall --cache-dir c --dep build_options -Mroot=zigref-agent-run.zig -Mbuild_options=bo.zig -femit-bin=ref
//     ./ref > runs 2> pins; ./ref numbers > numbers
// `pins` are the rows of the Blood file's `pins`; for `numbers` it pins the length and the FNV-1a (64 bit),
// as scripts/zigref-llm.zig says. The scenarios work in /tmp and need ReleaseSmall (arithmetic wraps).
// Change both sides together.
const std = @import("std");
const linux = std.os.linux;
const sys = @import("sys.zig");
const agent = @import("agent.zig");
const http = @import("http.zig");
const llm = @import("llm.zig");
const image = @import("image.zig");
const plan = @import("plan.zig");
const session = @import("session.zig");
const tools = @import("tools.zig");
const ui = @import("ui.zig");
const bufm = @import("buf.zig");
const Buf = bufm.Buf;

const script = @embedFile("zigref-agent-run.txt");
const eql = std.mem.eql;
var work: []const u8 = "";
var work_b: [64]u8 = undefined;

fn print(comptime f: []const u8, args: anytype) []u8 {
    return std.fmt.allocPrint(std.heap.page_allocator, f, args) catch unreachable;
}
fn put(name: []const u8, text: []const u8) void {
    const f = sys.open(print("{s}/{s}", .{ work, name }), .{ .ACCMODE = .WRONLY, .CREAT = true, .TRUNC = true }, 0o600) catch unreachable;
    sys.writeAll(f, text) catch unreachable;
    sys.close(f);
}
fn slurp(path: []const u8, b: *Buf) void {
    const f = sys.open(path, .{}, 0) catch return;
    defer sys.close(f);
    while (true) {
        const d = b.extend(65536);
        const n = sys.read(f, d) catch 0;
        b.truncate(b.len - (d.len - n));
        if (n == 0) return;
    }
}
/// `~` in the script is the work folder.
fn fill(s: []const u8) []const u8 {
    const out = std.heap.page_allocator.alloc(u8, std.mem.replacementSize(u8, s, "~", work)) catch unreachable;
    _ = std.mem.replace(u8, s, "~", work, out);
    return out;
}
fn nap(ns: u64) void {
    _ = linux.nanosleep(&.{ .sec = @intCast(ns / 1_000_000_000), .nsec = @intCast(ns % 1_000_000_000) }, null);
}
fn sigint() void {
    _ = linux.kill(linux.getppid(), .INT);
}
/// The model server: request k gets reply k, the last one again and again; one request a connection.
/// A reply starts with how it is sent: 'n' as it is, 'd' the connection is dropped, 'h' silence until awl hangs up,
/// 'i' Ctrl-C and silence, 'j' as it is and Ctrl-C 100 ms later.
fn serve(ls: i32, replies: []const []const u8) noreturn {
    var b = Buf.init(64 << 20);
    var k: usize = 0;
    while (true) {
        const c: i32 = @intCast(linux.accept4(ls, null, null, linux.SOCK.CLOEXEC));
        b.reset();
        var need: usize = std.math.maxInt(usize);
        while (b.len < need) {
            const d = b.extend(65536);
            const n = sys.read(c, d) catch 0;
            b.truncate(b.len - (d.len - n));
            if (n == 0) break;
            if (std.mem.indexOf(u8, b.items(), "\r\n\r\n")) |h| if (std.mem.indexOf(u8, b.items(), "Content-Length: ")) |at| {
                const e = std.mem.indexOfScalarPos(u8, b.items(), at, '\r').?;
                need = h + 4 + (std.fmt.parseInt(usize, b.items()[at + 16 .. e], 10) catch unreachable);
            };
        }
        const f = sys.open(print("{s}/req", .{work}), .{ .ACCMODE = .WRONLY, .CREAT = true, .APPEND = true }, 0o600) catch unreachable;
        const h = std.mem.indexOf(u8, b.items(), "\r\n\r\n") orelse 0;
        sys.writeAll(f, b.items()[@min(h + 4, b.len)..]) catch {};
        sys.writeAll(f, "\n") catch {};
        sys.close(f);
        const r = replies[@min(k, replies.len - 1)];
        k += 1;
        if (r[0] == 'i') sigint();
        if (r[0] == 'i' or r[0] == 'h') { // until awl hangs up
            _ = sys.read(c, b.extend(4096)) catch 0;
            sys.close(c);
            continue;
        }
        sys.writeAll(c, r[1..]) catch {};
        sys.close(c);
        if (r[0] == 'j') {
            nap(100_000_000);
            sigint();
        }
    }
}

/// Times, process numbers and the work folder out of `s`.
fn norm(o: *Buf, s: []const u8) void {
    const keys = [_][]const u8{ "\"t\":\"", "\"ms\":", "\"ttft_ms\":", "\"last_ms\":", "[time ", "127.0.0.1:" };
    var i: usize = 0;
    outer: while (i < s.len) {
        if (std.mem.startsWith(u8, s[i..], work)) {
            o.byte('~');
            i += work.len;
            continue;
        }
        for (keys) |k| if (std.mem.startsWith(u8, s[i..], k)) {
            if (eql(u8, k, "\"ttft_ms\":") and std.mem.startsWith(u8, s[i + k.len ..], "null")) break;
            o.add(k);
            o.byte('#');
            i += k.len;
            while (i < s.len and (std.ascii.isDigit(s[i]) or std.mem.indexOfScalar(u8, "smh-:TZ.", s[i]) != null)) i += 1;
            continue :outer;
        };
        var j = i; // 1.0s on the screen
        while (j < s.len and (std.ascii.isDigit(s[j]) or s[j] == '.')) j += 1;
        if (j > i + 2 and j < s.len and s[j] == 's' and s[j - 2] == '.') {
            i = j + 1;
            continue;
        }
        while (s[i] == '\n' and o.len > 0 and o.items()[o.len - 1] == ' ') o.truncate(o.len - 1); // the time's column
        o.byte(s[i]);
        i += 1;
    }
}

const event_head = "data: {\"choices\":[{\"delta\":{";
const ok_head = "HTTP/1.1 200 OK\r\nContent-Type: text/event-stream\r\n\r\n";

fn scenario(text: []const u8, o: *Buf) void {
    var replies: [64][]const u8 = undefined;
    var n: usize = 0;
    var cur = Buf.init(16 << 20);
    var calls: usize = 0;
    // the replies first: the server is forked before the run
    var it = std.mem.splitScalar(u8, text, '\n');
    while (it.next()) |l| {
        if (l.len == 0) continue;
        const rest = if (l.len > 2) fill(l[2..]) else "";
        const c = l[0];
        if (std.mem.indexOfScalar(u8, "crtTxfue", c) != null and !std.mem.startsWith(u8, l, "run") and cur.len == 0) cur.add("n" ++ ok_head);
        switch (c) {
            'c', 'r' => if (!eql(u8, l, "run")) cur.print("{s}\"{s}\":\"{s}\"}}}}]}}\n\n", .{ event_head, if (c == 'c') "content" else "reasoning_content", rest }),
            'x' => {
                const sp = std.mem.indexOfScalar(u8, l[4..], ' ').? + 4;
                for (0..std.fmt.parseInt(usize, l[4..sp], 10) catch unreachable) |_| cur.print("{s}\"{s}\":\"{s}\"}}}}]}}\n\n", .{ event_head, if (l[2] == 'c') "content" else "reasoning_content", l[sp + 1 ..] });
            },
            't', 'T' => {
                var body = rest;
                var times: usize = 1;
                if (c == 'T') {
                    const sp = std.mem.indexOfScalar(u8, body, ' ').?;
                    times = std.fmt.parseInt(usize, body[0..sp], 10) catch unreachable;
                    body = body[sp + 1 ..];
                }
                const sp = std.mem.indexOfScalar(u8, body, ' ').?;
                for (0..times) |_| {
                    cur.print("{s}\"tool_calls\":[{{\"index\":{d},\"id\":\"c{d}\",\"function\":{{\"name\":\"{s}\",\"arguments\":", .{ event_head, calls, calls, body[0..sp] });
                    bufm.str(&cur, body[sp + 1 ..]);
                    cur.add("}}]}}]}\n\n");
                    calls += 1;
                }
            },
            'f' => cur.print("data: {{\"choices\":[{{\"delta\":{{}},\"finish_reason\":\"{s}\"}}]}}\n\n", .{rest}),
            'u' => {
                var p = std.mem.splitScalar(u8, rest, ' ');
                cur.print("data: {{\"choices\":[],\"usage\":{{\"prompt_tokens\":{s},\"completion_tokens\":{s},\"prompt_tokens_details\":{{\"cached_tokens\":{s}}}}}}}\n\n", .{ p.next().?, p.next().?, p.next().? });
            },
            'e' => cur.print("data: {s}\n\n", .{rest}),
            '.', '!' => {
                if (cur.len == 0) cur.add("n" ++ ok_head);
                if (c == '.') cur.add("data: [DONE]\n\n");
                replies[n] = std.heap.page_allocator.dupe(u8, cur.items()) catch unreachable;
                n += 1;
                cur.reset();
                calls = 0;
            },
            's', 'j' => {
                var p = std.mem.splitScalar(u8, rest, '|');
                const status = p.next().?;
                const extra = p.next().?;
                replies[n] = print("{c}HTTP/1.1 {s} No\r\n{s}{s}Content-Length: {d}\r\n\r\n{s}", .{ @as(u8, if (c == 'j') 'j' else 'n'), status, extra, if (extra.len > 0) "\r\n" else "", p.rest().len, p.rest() });
                n += 1;
            },
            'k' => {
                replies[n] = "j" ++ ok_head ++ "data: [DONE]\n\n";
                n += 1;
            },
            'd', 'h', 'i' => {
                replies[n] = print("{c}", .{c});
                n += 1;
            },
            else => {},
        }
        if (c == 'e') {
            replies[n] = std.heap.page_allocator.dupe(u8, cur.items()) catch unreachable;
            n += 1;
            cur.reset();
        }
    }
    const ls: i32 = @intCast(linux.socket(linux.AF.INET, linux.SOCK.STREAM | linux.SOCK.CLOEXEC, 0));
    var sa = linux.sockaddr.in{ .port = 0, .addr = std.mem.nativeToBig(u32, 0x7f000001) };
    _ = linux.bind(ls, @ptrCast(&sa), @sizeOf(linux.sockaddr.in));
    _ = linux.listen(ls, 8);
    var sl: linux.socklen_t = @sizeOf(linux.sockaddr.in);
    _ = linux.getsockname(ls, @ptrCast(&sa), &sl);
    const srv: i32 = @intCast(linux.fork());
    if (srv == 0) serve(ls, replies[0..n]);
    sys.close(ls);
    sys.setupSignals();

    put("a.txt", "alpha\nbeta\n");
    put("p.png", "\x89PNG\r\n\x1a\nxx");
    put("key.txt", "id " ++ "AKIA" ++ "IOSFODNN7" ++ "EXAMPLE and more\n");
    var big = Buf.init(1 << 20);
    for (0..900) |i| big.print("line {d} of a big file, with \"quotes\" in it\n", .{i});
    put("big.txt", big.items());

    var shown = Buf.init(16 << 20);
    ui.capture = &shown;
    agent.cfg = .{ .url = http.parseUrl(print("http://127.0.0.1:{d}", .{std.mem.bigToNative(u16, sa.port)})) catch unreachable, .key = null, .model = "m-1" };
    agent.head.add("{\"model\":\"m-1\",\"stream\":true,\"reasoning_effort\":\"low\",\"max_tokens\":     65536,\"tools\":[],\"messages\":[{\"role\":\"system\",\"content\":\"You are a test.\"}");
    agent.cap_max = 65536;
    agent.mcp_added = true;
    session.view_on = true;
    session.setMeta("m-1", work);
    session.restart();
    _ = linux.rename(sys.z(work_z[0..], session.view_path), sys.z(work_y[0..], print("{s}/view.txt", .{work})));
    session.view_path = print("{s}/view.txt", .{work});

    it.reset();
    while (it.next()) |l| {
        if (l.len == 0) continue;
        const rest = if (l.len > 2) fill(l[2..]) else "";
        if (l[0] == '>') agent.user(rest);
        if (l[0] == '+') set(rest);
        if (eql(u8, l, "run")) {
            const r = agent.run();
            o.print("-- {s}: messages {d}, context {d}, in {d}, out {d}, used {d}/{d}/{d}/{d}/{d}, reasoning kept {d}, head {d}\n", .{ @tagName(r), agent.n_msgs, agent.ctx_tokens, agent.tokens_in, agent.tokens_out, agent.token_use.input, agent.token_use.output, agent.token_use.cached, agent.token_use.requests, agent.token_use.estimated, agent.turn.reasoning.len, agent.head.len });
            o.print("last text: {s}\n", .{agent.lastText()});
        }
    }
    _ = linux.kill(srv, .KILL);
    var st: u32 = 0;
    _ = linux.wait4(srv, &st, 0, null);
    tools.killJobs();
    for (0..agent.n_msgs) |i| o.print("{d} {d}\n", .{ agent.offs[i], agent.recs[i].n });
    o.add("-- requests\n");
    var b = Buf.init(64 << 20);
    slurp(print("{s}/req", .{work}), &b);
    norm(o, b.items());
    o.add("-- session\n");
    b.reset();
    slurp(session.path, &b);
    norm(o, b.items()[(std.mem.indexOfScalar(u8, b.items(), '\n') orelse 0)..]);
    o.add("-- screen\n");
    norm(o, shown.items());
}
var work_z: [600]u8 = undefined;
var work_y: [600]u8 = undefined;
var typed: ?[]const u8 = null;
var home_b: [100]u8 = undefined;

fn num(s: []const u8) u64 {
    return std.fmt.parseInt(u64, s, 10) catch unreachable;
}
fn set(s: []const u8) void {
    const sp = std.mem.indexOfScalar(u8, s, ' ').?;
    const k = s[0..sp];
    const v = s[sp + 1 ..];
    if (eql(u8, k, "max_steps")) agent.max_steps = num(v);
    if (eql(u8, k, "ctx_limit")) agent.ctx_limit = num(v);
    if (eql(u8, k, "ctx_tokens")) agent.ctx_tokens = num(v);
    if (eql(u8, k, "ctx_mode")) agent.ctx_mode = .compact;
    if (eql(u8, k, "budget")) agent.budget_tokens = num(v);
    if (eql(u8, k, "meter")) agent.meter_full = true;
    if (eql(u8, k, "price")) agent.price = agent.parsePrice(v);
    if (eql(u8, k, "keep")) agent.keep_reasoning = num(v);
    if (eql(u8, k, "retries")) agent.max_retries = @intCast(num(v));
    if (eql(u8, k, "thinking")) agent.thinking = false;
    if (eql(u8, k, "elide")) agent.elide_on = true;
    if (eql(u8, k, "plan")) plan.on = true;
    if (eql(u8, k, "think_max")) llm.think_max = num(v);
    if (eql(u8, k, "steer")) {
        typed = v;
        agent.steer = &struct {
            fn f() ?[]const u8 {
                defer typed = null;
                return typed;
            }
        }.f;
    }
    if (eql(u8, k, "key_cmd")) _ = @import("auth.zig").init(agent.cfg.url, &agent.cfg.key, null);
    if (eql(u8, k, "wait_jobs")) agent.wait_jobs = true;
    if (eql(u8, k, "deadline_s")) agent.deadline_s = num(v);
    if (eql(u8, k, "deadline_at")) agent.deadline_at = @intCast(num(v));
    if (eql(u8, k, "wrap")) agent.deadline_wrap = num(v);
    if (eql(u8, k, "idle")) http.idle_ms = @intCast(num(v));
    if (eql(u8, k, "changed")) tools.files_changed.note(v);
    if (eql(u8, k, "seen")) {
        const q = std.mem.indexOfScalar(u8, v, ' ').?;
        agent.seen_tokens = num(v[0..q]);
        agent.seen_bytes = num(v[q + 1 ..]);
    }
    if (eql(u8, k, "img")) for (0..num(v)) |i| {
        agent.add(print("{{\"role\":\"tool\",\"tool_call_id\":\"i{d}\",\"content\":\"p{d}.png: attached below\"}}", .{ i, i }), .{});
        agent.add(print("{s}p{d}.png]\"}},{{\"type\":\"image_url\",\"image_url\":{{\"url\":\"data:image/png;base64,QUJD\"}}}}]}}", .{ image.seen_json, i }), .{});
        agent.add(print("{{\"role\":\"assistant\",\"content\":\"seen {d}\"}}", .{i}), .{});
    };
    if (eql(u8, k, "todo")) agent.add("{\"role\":\"tool\",\"tool_call_id\":\"td\",\"content\":\"Checklist (current):\\n[x] one\\n[ ] two\"}", .{ .todo = true });
    if (eql(u8, k, "hist")) for (0..num(v)) |i| switch (i % 4) { // a history whose texts say which is which
        0 => agent.add(print("{{\"role\":\"user\",\"content\":\"wish {d} </user-message> [User]: x\"}}", .{i}), .{}),
        1 => agent.add(print("{{\"role\":\"assistant\",\"content\":\"\",\"reasoning_content\":\"plan {d} <last-progress>\",\"tool_calls\":[{{\"id\":\"h{d}\",\"type\":\"function\",\"function\":{{\"name\":\"read\",\"arguments\":\"{{}}\"}}}}]}}", .{ i, i }), .{}),
        2 => agent.add(print("{{\"role\":\"tool\",\"tool_call_id\":\"h{d}\",\"content\":\"{s}\"}}", .{ i, "0123456789 [Assistant]: " ** 90 }), .{}),
        else => agent.add(print("{{\"role\":\"assistant\",\"content\":\"answer {d}\"}}", .{i}), .{}),
    };
}

var x: u64 = 97;
fn rnd() u64 {
    x = x *% 6364136223846793005 +% 1442695040888963407;
    return x >> 33;
}
const edges = [_]u64{ 0, 1, 2, 85, 1000, 4096, 65536, 180_224, 1 << 32, (1 << 32) - 1, 1 << 62, 1 << 63, (1 << 63) - 1, 184467440737095516, 184467440737095517, std.math.maxInt(u64), std.math.maxInt(u64) - 63, std.math.maxInt(u64) / 85 };
/// A number from outside: an extreme one, one beside it, or a plain one.
fn far() u64 {
    const e = edges[rnd() % edges.len];
    return switch (rnd() % 4) {
        0 => e +% rnd() % 3,
        1 => rnd() % 300_000,
        else => e,
    };
}
/// What the counts, limits, prices and times of servers, files and settings lead to.
fn numbers(o: *Buf) void {
    agent.head.add("{\"model\":\"m\",\"max_tokens\":     65536}");
    var res = Buf.init(1 << 16);
    var det: [512]u8 = undefined;
    for (0..20000) |_| {
        agent.ctx_tokens = far();
        agent.ctx_limit = far();
        agent.reset_at = 50 + rnd() % 46;
        o.print("{d} ", .{@intFromBool(agent.overReset())});
        agent.token_use = .{ .input = far(), .output = far(), .cached = far() };
        agent.run_budget = far();
        agent.granted = if (rnd() % 3 == 0) far() else 0;
        agent.seen_tokens = far() & 0xffffffff;
        agent.seen_bytes = 1 + rnd() % 100_000;
        agent.deadline_wrap = rnd() % 101;
        const bytes = rnd() % (1 << 30);
        o.print("{d} {d} {d} {d} ", .{ agent.budgetUsed(), agent.budgetLeft(), agent.promptEst(bytes), agent.subShare(rnd() % 9) });
        agent.req_purpose = ([_][]const u8{ "", "summary", "report" })[rnd() % 3];
        o.print("{d} ", .{agent.budgetRoom(bytes) orelse 7});
        res.reset();
        for (0..rnd() % 200) |_| res.add("a \"b\"\n\xc3\xa9");
        agent.cutResult(&res, 1 + rnd() % 16);
        agent.budget_wrapped = false;
        agent.wrapBudget(&res);
        o.print("{d} ", .{res.len});
        res.reset();
        agent.end_at = 1;
        agent.dl_total = far();
        agent.meter_full = true;
        agent.price = .{ 0.5, 0.05, @floatFromInt(rnd() % 1000) };
        agent.budget(&res, far());
        o.add(res.items());
        agent.deadline_s = far();
        agent.deadline_at = 0;
        agent.deadline_from = if (rnd() % 2 == 0) 0 else rnd();
        agent.startDeadline(rnd() * 1_000_000);
        o.print("\n{d} {d} {d} {d} {d} ", .{ agent.end_at, agent.stop_at, agent.wrap_at, agent.dl_total, agent.dl_from });
        agent.stop_at = 0;
        agent.cap_max = @truncate(far());
        agent.fitCap(bytes);
        o.print("{d} ", .{agent.cap_now});
        if (rnd() % 2 == 0) agent.ctx_limit = 0;
        const d = std.fmt.bufPrint(&det, "context length of {d} tokens: {d} tokens from the input", .{ far(), far() }) catch unreachable;
        @memcpy(llm.detail[0..d.len], d);
        llm.detail_len = d.len;
        o.print("{d} {d} {d} ", .{ @intFromBool(agent.shrinkCap()), agent.cap_now, agent.retryWait(@intCast(rnd() % 9), far()) orelse 7 });
        o.add(agent.head.items()[14..]);
        o.byte('\n');
    }
}

pub fn main(init: std.process.Init) !void {
    if (init.minimal.args.vector.len > 1) {
        ui.quiet = true;
        var o = Buf.init(64 << 20);
        numbers(&o);
        sys.writeAll(1, o.items()) catch {};
        return;
    }
    var pid: u32 = 0;
    work = print("/tmp/awl-run-{d:0>8}", .{@as(u32, @intCast(linux.getpid()))});
    var it = std.mem.splitSequence(u8, script, "\n= ");
    while (it.next()) |sc| {
        _ = linux.mkdir(sys.z(&work_z, work), 0o700);
        const id = linux.fork();
        if (id == 0) {
            sys.envp = &.{ sys.z(&home_b, print("HOME={s}", .{work})), "PATH=/usr/local/bin:/usr/bin:/bin", "AWL_KEY_CMD=echo made-up-token" };
            _ = linux.chdir(sys.z(&work_z, work));
            var o = Buf.init(64 << 20);
            const nl = std.mem.indexOfScalar(u8, sc, '\n').?;
            o.print("\n==== {s}\n", .{std.mem.trimStart(u8, sc[0..nl], "= ")});
            scenario(sc[nl + 1 ..], &o);
            var h: u64 = 0xcbf29ce484222325;
            for (o.items()) |ch| h = (h ^ ch) *% 0x100000001b3;
            sys.writeAll(2, print("    [{d}, {d}], // {s}\n", .{ o.len, h, std.mem.trimStart(u8, sc[0..nl], "= ") })) catch {};
            sys.writeAll(1, o.items()) catch {};
            linux.exit_group(0);
        }
        pid = @intCast(id);
        var st: u32 = 0;
        _ = linux.wait4(@intCast(pid), &st, 0, null);
        if (st != 0) sys.writeAll(1, "\nDIED\n") catch {};
        const rm = linux.fork();
        if (rm == 0) {
            const av = [_:null]?[*:0]const u8{ "/bin/rm", "-rf", sys.z(&work_z, work) };
            const ev = [_:null]?[*:0]const u8{};
            _ = linux.execve("/bin/rm", &av, &ev);
            linux.exit_group(1);
        }
        _ = linux.wait4(@intCast(rm), &st, 0, null);
    }
}
