// Reference output for src/agents_diff_tests.blood ("zig 0.16: ..."), from the Zig code itself.
// Not part of any build. To run it, put it beside a copy of the Zig sources whose private functions
// and variables are made `pub` (nothing else changes):
//     mkdir /tmp/ref /tmp/ref/d && cp src/*.zig scripts/zigref-agents.zig /tmp/ref && cd /tmp/ref
//     sed -i -E 's/^(fn|var) /pub \1 /' agents.zig
//     printf 'pub const version = "0.0.0";\npub const commit = "x";\npub const no_skills = false;\npub const no_todo = false;\n' > opts.zig
//     zig build-exe -O ReleaseSmall --cache-dir c --dep build_options -Mroot=zigref-agents.zig -Mbuild_options=opts.zig
//     ./root pure > pure.txt; ./root torn /tmp/ref/d > torn.txt; ./root files /tmp/ref/d > files.txt
//     ./root rows /tmp/ref/d > rows.txt; ./root env /tmp/ref/d > env.txt     (an empty d for each)
// `pure`, `torn`: the test pins the length and the FNV-1a (64 bit). The others: the test holds the text
// itself: the folder is written @D, the number after "pid", "since", "at", "secs" @, a DEL @7.
// Change both sides together.
const std = @import("std");
const linux = std.os.linux;
const sys = @import("sys.zig");
const session = @import("session.zig");
const agents = @import("agents.zig");
const tools = @import("tools.zig");
const redact = @import("redact.zig");
const Buf = @import("buf.zig").Buf;

var w = Buf.init(1 << 28);
var x: u64 = 11;
fn rnd() u64 {
    x = x *% 6364136223846793005 +% 1442695040888963407;
    return x >> 33;
}
const toks = [_][]const u8{ "a", "bc", " ", "\n", "\t", "\r", "é", "✓", "😀", "\\n", "\\t", "\\r", "\\\"", "\\u0041", "\\u00e9", "\\ud83d", "\\u2713", "\\u00", "\\uzzzz", "\\u+0a1", "\\u1_23", "\\u-000", "\\", "\"", "[x]\\n\\n", "/", "\xc3", "\x80", "7", "-", "\x01", "\x7f" };
const jbits = [_][]const u8{ "{", "}", ",", " ", "\"a\":", "\"a\": ", "\"b\":", "\"ab\":\n", "\"", "\"x\"", "\"é\\n\"", "12", "-3", "-", "99999999999999999999", "007", "\\\"a\\\":", "null", "[" };
const heads = [_][]const u8{ "{\"role\":\"user\",\"content\":\"", "{\"role\":\"user\",\"content\":[{\"type\":\"text\",\"text\":\"", "{\"role\":\"assistant\",\"content\":\"", "" };
fn textOf(from: []const []const u8, out: []u8, max: u64) []const u8 {
    var n: usize = 0;
    for (0..rnd() % (max + 1)) |_| {
        const t = from[rnd() % from.len];
        @memcpy(out[n..][0..t.len], t);
        n += t.len;
    }
    return out[0..n];
}

fn pure() void {
    var t1: [1024]u8 = undefined;
    var o: [1024]u8 = undefined;
    for (0..20000) |_| {
        const s = textOf(&toks, &t1, 14);
        w.print("{s}|", .{agents.unquote(s, o[0 .. rnd() % 30])});
    }
    for (0..10000) |_| {
        const s = textOf(&toks, &t1, 10);
        w.print("{s}|", .{agents.cutUtf8(s, rnd() % 20)});
    }
    for (0..10000) |_| {
        const s = textOf(&toks, &t1, 12);
        w.print("{s}|", .{agents.oneLine(s, o[0 .. 5 + rnd() % 30])});
    }
    for (0..20000) |_| {
        const s = textOf(&jbits, &t1, 12);
        w.print("{d} {d} {s}|", .{ agents.num(s, "a"), agents.num(s, "b"), agents.field(s, "a", o[0 .. 1 + rnd() % 9]) });
    }
    for (0..20000) |i| {
        var n: usize = 0;
        for (0..1 + rnd() % 3) |_| {
            const h = heads[rnd() % heads.len];
            @memcpy(t1[n..][0..h.len], h);
            n += h.len;
            n += textOf(&toks, t1[n..], 9).len;
            t1[n] = '\n';
            n += 1;
        }
        redact.on = i % 2 == 0;
        const out = o[0 .. 1 + rnd() % 40];
        const p = agents.firstPrompt(t1[0..n], out);
        w.print("{d} {s}|", .{ @intFromPtr(p.ptr) - @intFromPtr(out.ptr), p });
        w.print("{s}\n", .{agents.userText(t1[0..n], out)}); // on its own: it writes over `p`
    }
}

var dir: []const u8 = "";
/// `s` with what changes from run to run replaced.
fn put(s: []const u8) void {
    var i: usize = 0;
    outer: while (i < s.len) {
        const r = s[i..];
        if (dir.len > 0 and std.mem.startsWith(u8, r, dir)) {
            w.add("@D");
            i += dir.len;
            continue;
        }
        for ([_][]const u8{ "\"pid\":", "\"since\":", "\"at\":", "\"secs\":" }) |k| if (std.mem.startsWith(u8, r, k)) {
            w.add(k);
            w.byte('@');
            i += k.len;
            while (i < s.len and s[i] >= '0' and s[i] <= '9') i += 1;
            continue :outer;
        };
        if (s[i] == 0x7f) w.add("@7") else w.byte(s[i]);
        i += 1;
    }
}
var fb: [1 << 20]u8 = undefined;
fn dump(title: []const u8, ext: []const u8) void {
    var pb: [600]u8 = undefined;
    w.print("{s}: ", .{title});
    put(sys.readFile(agents.sidecar(session.path, ext, &pb), &fb) catch "none\n");
}
fn write(p: []const u8, s: []const u8) void {
    const f = sys.open(p, .{ .ACCMODE = .WRONLY, .CREAT = true, .TRUNC = true, .CLOEXEC = true }, 0o600) catch unreachable;
    sys.writeAll(f, s) catch unreachable;
    sys.close(f);
}
fn info(i: *const agents.Info) void {
    w.print("{d} {s} {s} {d} {d} {d} {d} {d} {d} {d} {d} {d} [{s}] [{s}] {d}\n", .{ @intFromBool(i.alive), @tagName(i.kind), @tagName(i.state), i.pid, i.step, i.since, i.at, i.secs, i.changed, i.tin, i.tout, @intFromBool(i.focused), i.doing(), i.question(), @intFromBool(i.active()) });
}
const live_line = "{\"pid\":4321,\"kind\":\"bg\",\"state\":\"waiting\",\"step\":12,\"since\":1792682774,\"at\":1792682775,\"secs\":77,\"changed\":3,\"tin\":123456,\"tout\":789,\"focused\":0,\"doing\":\"bash ls é\",\"ask\":\"network: bash curl \\\"x\\\" \\u001b\\n✓\"}\n";
const short_line = "{\"pid\":4321,\"kind\":\"bg\",\"state\":\"running\",\"step\":13,\"since\":1792682776,\"at\":1792682776,\"secs\":78,\"changed\":3,\"tin\":123456,\"tout\":789,\"focused\":0,\"doing\":\"\",\"ask\":\"\"}\n";
const odd = [_][]const u8{
    "",
    "{",
    "\n\n\n\n\n\n\n\n\n\n\n\n",
    "not a status file at all",
    "{}         ",
    "{\"pid\":-7,\"kind\":\"x\",\"state\":\"\",\"step\":-1,\"since\":-5,\"at\":x,\"secs\":-9,\"changed\":\"3\",\"tin\":-1,\"tout\":99999999999999999999,\"focused\":2,\"doing\":7,\"ask\":null}\n",
    "{\"pid\":9223372036854775807,\"kind\":\"sub\",\"state\":\"timed_out\",\"step\":4294967297,\"since\":9223372036854775807,\"at\":-9223372036854775808,\"secs\":8589934593,\"changed\":4294967295,\"tin\":9223372036854775807,\"tout\":1,\"focused\":1}\n",
    "{\"ask\":\"\\\"state\\\":\\\"done\\\"\",\"state\":\"idle\",\"kind\":\"tui\",\"doing\":\"\"}\n",
    "{\"kind\":\"bg\",\"state\":\"running\",\"doing\":\"" ++ "é" ** 100 ++ "\",\"ask\":\"" ++ "ab✓" ** 100 ++ "\"}\n",
    "{\"kind\":\"bg\",\"state\":\"waiting\",\"doing\":\"\",\"ask\":\"" ++ "0123456789abcdef" ** 400 ++ "\"}\n",
    "{\"kind\":\"bg\",\"doing\":\"" ++ "0123456789abcdef" ** 400 ++ "\",\"state\":\"waiting\"}\n",
    "{\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00",
};

/// Status files cut at every byte, half written over a longer one, and damaged.
fn torn() void {
    var pb: [600]u8 = undefined;
    const jsonl = std.fmt.bufPrint(&pb, "{s}/t.jsonl", .{dir}) catch unreachable;
    var lb: [600]u8 = undefined;
    const live = agents.sidecar(jsonl, ".live", &lb);
    var i: agents.Info = .{};
    var q = Buf.init(4096);
    w.print("{d}\n", .{@intFromBool(agents.readLive(jsonl, &i))});
    w.print("[{s}]\n", .{agents.readQuestion(jsonl, &q)});
    const look = struct {
        fn at(j: []const u8, l: []const u8, s: []const u8, in: *agents.Info, qq: *Buf) void {
            write(l, s);
            const ok = agents.readLive(j, in); // `in` keeps the last good one
            w.print("{d} ", .{@intFromBool(ok)});
            info(in);
            w.print("{s} [{s}]\n", .{ @tagName(agents.shownState(in)), agents.readQuestion(j, qq) });
        }
    }.at;
    for (0..live_line.len + 1) |n| look(jsonl, live, live_line[0..n], &i, &q);
    var mix: [1024]u8 = undefined;
    for (0..short_line.len + 1) |n| { // the new line's first n bytes over the old one, not yet cut
        @memcpy(mix[0..live_line.len], live_line);
        @memcpy(mix[0..n], short_line[0..n]);
        look(jsonl, live, mix[0..live_line.len], &i, &q);
    }
    for (odd) |s| look(jsonl, live, s, &i, &q);
    agents.remove(jsonl);
    w.print("{d}\n", .{@intFromBool(sys.exists(live))});
}

fn files() void {
    agents.enabled = true;
    session.setMeta("m", "/w");
    const out1: i32 = @intCast(linux.dup(1));
    const out2: i32 = @intCast(linux.dup(2));
    for ([_]agents.Kind{ .tui, .bg, .sub }) |k| {
        w.print("== {s}\n", .{@tagName(k)});
        agents.kind = k;
        agents.state = .idle;
        agents.focus = .unknown;
        agents.run_t0 = 0;
        agents.tokens(0, 0);
        session.create(session.start_meta);
        dump("begin", ".live");
        agents.progress(3);
        dump("progress", ".live");
        agents.activity("bash", "ls -la \"x\"\n\\ é");
        dump("activity", ".live");
        agents.activity("read", "y" ** 200);
        dump("long", ".live");
        agents.activity("edit", "é" ** 100);
        dump("cut", ".live");
        agents.activity("n" ** 170, "s");
        dump("name", ".live");
        agents.tokens(123456, 789);
        tools.files_changed.note("a");
        agents.set(.running);
        dump("running", ".live");
        agents.ask_mem.reset();
        agents.ask_mem.print("{s}: {s} {s}", .{ "network", "bash", "curl \"x\"\t\xff é" });
        agents.now_ask = agents.ask_mem.items();
        agents.set(.waiting);
        dump("waiting", ".live");
        agents.setFocus(.in);
        dump("focus", ".live");
        agents.setFocus(.out);
        for ([_]agents.State{ .running, .done, .failed, .stopped, .timed_out, .idle }) |s| {
            agents.set(s);
            dump(@tagName(s), ".live");
        }
        if (k == .bg) sys.writeAll(1, "what it prints\n") catch unreachable;
        if (k == .bg) sys.writeAll(2, "and its errors\n") catch unreachable;
        _ = linux.dup2(out1, 1);
        _ = linux.dup2(out2, 2);
        agents.end();
        dump("end", ".live");
        dump("log", ".log");
        w.print("put {d}\n", .{@intFromBool(agents.putSidecar(session.path, ".title", "a name\n"))});
        dump("title", ".title");
        dump("tmp", ".title.tmp");
        w.print("put {d}", .{@intFromBool(agents.putSidecar(session.path, ".title", ""))});
        w.print(" {d}\n", .{@intFromBool(agents.putSidecar(session.path, ".title", ""))});
        dump("title", ".title");
        w.print("sent {d}", .{@intFromBool(agents.sendInbox(session.path, "one é"))});
        w.print(" {d}\n", .{@intFromBool(agents.sendInbox(session.path, "\ntwo\n"))});
        dump("inbox", ".inbox");
        w.print("steer [{s}]\n", .{agents.bgSteer() orelse "none"});
        dump("inbox", ".inbox");
        w.print("steer [{s}]\n", .{agents.bgSteer() orelse "none"});
        agents.remove(session.path);
        session.close();
    }
    // the notifications: a stand-in for notify-send writes what it is given
    agents.enabled = false;
    var pb: [600]u8 = undefined;
    const tool = std.fmt.bufPrint(&pb, "{s}/notify-send", .{dir}) catch unreachable;
    write(tool, "#!/bin/sh\nprintf '%s\\n' \"$@\" \"AWL=${AWL_NOTIFY-none}\" > \"$HOME/tmp\"\nmv \"$HOME/tmp\" \"$HOME/note\"\n");
    var zb: [600]u8 = undefined;
    _ = linux.chmod(sys.z(&zb, tool), 0o700);
    var nb: [600]u8 = undefined;
    const note = std.fmt.bufPrint(&nb, "{s}/note", .{dir}) catch unreachable;
    session.create(session.start_meta);
    session.append("{\"role\":\"user\",\"content\":\"[n]\\n\\n port the\\nparser " ++ "é" ** 70 ++ "\"}");
    const said = struct {
        fn f(p: []const u8) void {
            for (0..400) |_| {
                if (sys.exists(p)) break;
                const ts: linux.timespec = .{ .sec = 0, .nsec = 5 * std.time.ns_per_ms };
                _ = linux.nanosleep(&ts, null);
            }
            put(sys.readFile(p, &fb) catch "nothing\n");
            var b: [600]u8 = undefined;
            _ = linux.unlink(sys.z(&b, p));
        }
    }.f;
    agents.run_t0 = 0;
    agents.bgEnded(.done);
    said(note);
    agents.bgEnded(.failed);
    said(note);
    tools.ask_reason = "the network " ++ "r" ** 90;
    tools.ask_tool = "bash";
    tools.ask_text = "curl a\nb\x7f " ++ "✓" ** 80;
    var lb: [300]u8 = undefined;
    w.add("line ");
    put(agents.askLine(&lb));
    w.byte('\n');
    var qb: [400]u8 = undefined;
    agents.bgNotify("awl agent asks", std.fmt.bufPrint(&qb, "wants to {s} · answer with ← in awl", .{agents.askLine(&lb)}) catch "");
    said(note);
    tools.ask_reason = "ask";
    tools.ask_text = "ls";
    w.print("line [{s}] [{s}]\n", .{ agents.askLine(&lb), agents.askLine(lb[0..8]) });
    agents.bgNotify("awl agent asks", "wants to ls");
    said(note);
    agents.remove(session.path);
    session.close();
}

fn row(r: *const agents.Row) void {
    w.print("{s} [{s}] {s} {s} [{s}] {d} live {d} ", .{ r.name(), r.title(), r.cwd(), r.model(), r.parent(), r.size, @intFromBool(r.has_live) });
    info(&r.live);
    w.print("  final {s} {d} [{s}]\n", .{ @tagName(r.final.state), r.final.ms, r.final.why() });
}
fn each(jsonl: []const u8, i: *const agents.Info) void {
    seen_each += i.step;
    _ = jsonl;
}
var seen_each: usize = 0;
fn polled(events: ?[]agents.Event) void {
    seen_each = 0;
    const r = agents.poll(events, &each);
    w.print("running {d} waiting {d} each {d}", .{ r.sum.running, r.sum.waiting, seen_each });
    // the folder's order is the file system's: sorted here
    var k: usize = 0;
    while (k < r.events.len) : (k += 1) {
        var m = k;
        for (k..r.events.len) |j| if (std.mem.order(u8, r.events[j].name_b[0..r.events[j].name_n], r.events[m].name_b[0..r.events[m].name_n]) == .lt) {
            m = j;
        };
        std.mem.swap(agents.Event, &r.events[k], &r.events[m]);
        w.print(" {s}={s}", .{ r.events[k].name_b[0..r.events[k].name_n], @tagName(r.events[k].state) });
    }
    w.byte('\n');
}
const meta = "{\"awl\":\"0.1\",\"model\":\"m\",\"cwd\":\"/w\"}\n";
const start = "{\"awl\":\"start\",\"t\":\"x\"}\n";
const go = "{\"role\":\"user\",\"content\":\"go\"}\n";

fn rows() void {
    var db: [400]u8 = undefined;
    const d = session.dirPath(&db).?;
    session.mkdirs(d);
    redact.on = true;
    const S = struct { name: []const u8, text: []const u8, live: []const u8 = "", title: []const u8 = "", held: bool = false };
    const all = [_]S{
        .{ .name = "20260101-000000-1", .text = meta ++ start ++ go, .live = "{\"pid\":1,\"kind\":\"bg\",\"state\":\"running\",\"step\":1,\"doing\":\"\",\"ask\":\"\"}\n" }, // killed
        .{ .name = "20260102-000000-1", .text = meta ++ start ++ go, .live = "{\"pid\":1,\"kind\":\"bg\",\"state\":\"running\",\"step\":2,\"doing\":\"bash ls\",\"ask\":\"\"}\n", .held = true },
        .{ .name = "20260103-000000-1", .text = meta ++ start ++ go, .live = "{\"pid\":1,\"kind\":\"bg\",\"state\":\"waiting\",\"step\":4,\"doing\":\"bash ls\",\"ask\":\"network: bash x\"}\n", .held = true },
        .{ .name = "20260104-000000-1", .text = meta ++ go ++ "{\"awl\":\"end\",\"outcome\":\"done\",\"ms\":1200}\n", .live = "{\"pid\":1,\"kind\":\"bg\",\"state\":\"done\",\"step\":8,\"doing\":\"\",\"ask\":\"\"}\n", .title = " \tits name é\n" },
        .{ .name = "20260105-000000-1", .text = meta }, // no prompt
        .{ .name = "20260106-000000-1", .text = meta, .live = "{\"pid\":1,\"kind\":\"tui\",\"state\":\"idle\",\"step\":16,\"focused\":0,\"doing\":\"\",\"ask\":\"\"}\n", .held = true },
        .{ .name = "20260107-000000-1", .text = "{\"awl\":\"0.1\",\"model\":\"m\",\"parent\":\"/s/20260101-000000-1.jsonl\",\"cwd\":\"/w\"}\n" ++ start ++ go, .live = "{\"pid\":1,\"kind\":\"sub\",\"state\":\"running\",\"step\":32,\"doing\":\"\",\"ask\":\"\"}\n" },
        .{ .name = "20260108-000000-1", .text = "{\"awl\":\"0.1\",\"model\":\"m\",\"parent\":\"20260101-000000-1.jsonl\",\"cwd\":\"/w\"}\n" ++ go },
        .{ .name = "20260109-000000-1", .text = "{\"awl\":\"0.1\",\"model\":\"" ++ "q" ** 90 ++ "\",\"cwd\":\"/other\"}\n" ++ "{\"role\":\"user\",\"content\":\"  spaces first" ++ "é" ** 90 ++ "\"}\n" },
        .{ .name = "20260110-000000-1", .text = "{\"awl\":\"0.1\",\"cwd\":\"/" ++ "d" ** 320 ++ "\"}\n" ++ "{\"role\":\"user\",\"content\":\"  two before\"}\n" },
        .{ .name = "20260111-000000-1", .text = meta ++ go, .title = "é" ** 90 },
        .{ .name = "2" ** 67, .text = meta ++ go }, // 73 bytes with its ending: not listed
        .{ .name = "1" ** 66, .text = meta ++ go },
    };
    var held: [all.len]i32 = undefined;
    var pb: [600]u8 = undefined;
    for (all, 0..) |s, i| {
        const p = std.fmt.bufPrint(&pb, "{s}/{s}.jsonl", .{ d, s.name }) catch unreachable;
        write(p, s.text);
        if (s.title.len > 0) _ = agents.putSidecar(p, ".title", s.title);
        held[i] = -1;
        if (s.live.len > 0) {
            var lb: [600]u8 = undefined;
            write(agents.sidecar(p, ".live", &lb), s.live);
            if (s.held) {
                held[i] = sys.open(agents.sidecar(p, ".live", &lb), .{ .ACCMODE = .RDWR, .CLOEXEC = true }, 0) catch unreachable;
                _ = linux.flock(held[i], 2);
            }
        }
    }
    var out: [16]agents.Row = undefined;
    for (agents.scan(null, &out)) |*r| row(r);
    w.add("in /w, three:\n");
    const three = agents.scan("/w", out[0..3]);
    for (three) |*r| row(r);
    three[1].refreshLive();
    row(&three[1]);
    w.print("focused {d}\n", .{@intFromBool(agents.tuiFocused())});
    var ev: [4]agents.Event = undefined;
    polled(null); // nothing remembered
    polled(&ev); // the first: only recorded
    polled(&ev);
    sys.close(held[1]); // 02 dies, 03 is answered and ends, 06 gets the focus, 12 shows up already finished
    var lb: [600]u8 = undefined;
    const p3 = std.fmt.bufPrint(&pb, "{s}/{s}.live", .{ d, all[2].name }) catch unreachable;
    write(p3, "{\"pid\":1,\"kind\":\"bg\",\"state\":\"stopped\",\"step\":4}\n");
    const p6 = std.fmt.bufPrint(&lb, "{s}/{s}.live", .{ d, all[5].name }) catch unreachable;
    write(p6, "{\"pid\":1,\"kind\":\"tui\",\"state\":\"idle\",\"focused\":1}\n");
    const p12 = std.fmt.bufPrint(&pb, "{s}/20260112-000000-1.live", .{d}) catch unreachable;
    write(p12, "{\"pid\":1,\"kind\":\"bg\",\"state\":\"timed_out\",\"step\":64}\n");
    polled(null);
    polled(&ev);
    polled(&ev);
    w.print("focused {d}\n", .{@intFromBool(agents.tuiFocused())});
    const p2 = std.fmt.bufPrint(&pb, "{s}/{s}.jsonl", .{ d, all[1].name }) catch unreachable;
    w.print("busy {d}", .{@intFromBool(agents.busyElsewhere(p2) != null)});
    const q6 = std.fmt.bufPrint(&pb, "{s}/{s}.jsonl", .{ d, all[5].name }) catch unreachable;
    w.print(" {d}\n", .{@intFromBool(agents.busyElsewhere(q6) != null)});
}

fn envs() void {
    const agent = @import("agent.zig");
    const agy = @import("agy.zig");
    const e = [_][*:0]const u8{ "AWL_MODEL=old", "AWL_MODE=plan", "AWL_FULL=1", "AWL_URL=http://small:1", "HOME=/h", "AWL_KEY=parent-key", "AWL_KEY_CMD=echo p", "AWL_AUTH=google", "AWL_CTX=32768", "AWL_REASONING=low", "AWL_NETWORK=ask", "AWL_AGY_MODEL=a-b", "AWL_DEADLINE=@5", "AWL_BUDGET_TOKENS=77", "ODD", "AWL_MODELS=x" };
    sys.envp = &e;
    var c: agents.ChildEnv = .{};
    const srvs = [_]?agents.Server{ null, .{}, .{ .url = "u" }, .{ .key = "k" }, .{ .key_cmd = "c" }, .{ .url = "u", .key = "k", .key_cmd = "c" }, .{ .url = "u" ** 4192 }, .{ .url = "u" ** 4191 }, .{ .key = "k" ** 8192 }, .{ .key_cmd = "c" ** 4188 }, .{ .key_cmd = "c" ** 4187 } };
    for (0..4) |i| {
        agent.effort = if (i & 1 != 0) "high" else null;
        agent.budget_tokens = if (i & 1 != 0) 12345 else 0;
        _ = agy.setModel(if (i & 1 != 0) "g-m" else null);
        for (srvs, 0..) |srv, k| {
            w.print("{d} {d}:", .{ i, k });
            const env = agents.childEnvAt(&c, "mo del", "auto", i & 2 != 0, srv) orelse {
                w.add(" none\n");
                continue;
            };
            var j: usize = 0;
            while (env[j]) |v| : (j += 1) {
                const s = std.mem.span(v);
                w.print(" {s}", .{s[0..@min(s.len, 40)]});
                if (s.len > 40) w.print("+{d}", .{s.len});
            }
            w.byte('\n');
        }
    }
    agent.effort = "e" ** 60;
    w.print("long: {d}", .{@intFromBool(agents.childEnv(&c, "m" ** 289, "x", false) != null)});
    w.print(" {d}", .{@intFromBool(agents.childEnv(&c, "m" ** 290, "x", false) != null)});
    w.print(" {d}", .{@intFromBool(agents.childEnv(&c, "m", "x" ** 22, false) != null)});
    w.print(" {d}", .{@intFromBool(agents.childEnv(&c, "m", "x" ** 23, false) != null)});
    var many: [1100][*:0]const u8 = undefined;
    for (&many) |*m| m.* = "A=b";
    sys.envp = &many;
    const env = agents.childEnv(&c, "m", "x", true).?;
    var j: usize = 0;
    while (env[j]) |_| j += 1;
    w.print(" many {d} last {s}\n", .{ j, std.mem.span(env[j - 1].?) });
}

pub fn main(init: std.process.Init) !void {
    var it = init.minimal.args.iterate();
    _ = it.next();
    const what = it.next().?;
    if (it.next()) |d| {
        dir = d;
        var eb: [600]u8 = undefined;
        var hb: [600]u8 = undefined;
        var tb: [600]u8 = undefined;
        const e = [_][*:0]const u8{ try std.fmt.bufPrintZ(&eb, "XDG_STATE_HOME={s}", .{d}), try std.fmt.bufPrintZ(&hb, "HOME={s}", .{d}), try std.fmt.bufPrintZ(&tb, "AWL_TOOL_DIR={s}", .{d}), "PATH=/usr/bin:/bin" };
        sys.envp = &e;
        const eq = std.mem.eql;
        if (eq(u8, what, "files")) files() else if (eq(u8, what, "torn")) torn() else if (eq(u8, what, "rows")) rows() else envs();
    } else pure();
    try sys.writeAll(1, w.items());
}
