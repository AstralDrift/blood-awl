// Reference output for src/session_diff_tests.blood ("zig 0.16: ..."), from the Zig code itself.
// Not part of any build. To run it, put it beside a copy of the Zig sources whose private functions
// are made `pub` (nothing else changes):
//     mkdir /tmp/ref /tmp/ref/d && cp src/*.zig scripts/zigref-session.zig /tmp/ref && cd /tmp/ref
//     sed -i -E 's/^(    )?(fn|const Parser)\b/\1pub \2/' session.zig
//     printf 'pub const version = "0.0.0";\npub const commit = "x";\npub const no_skills = false;\npub const no_todo = false;\n' > opts.zig
//     zig build-exe --cache-dir c --dep build_options -Mroot=zigref-session.zig -Mbuild_options=opts.zig
//     ./root pure > pure.txt; ./root files /tmp/ref/d > files.txt; ./root list /tmp/ref/d > list.txt
// `pure`: the test pins the length and the FNV-1a (64 bit). `files`, `list`: the test holds the text
// itself: the folder is written @D, a session's name @1, @2 .., awl's version @V, a NUL @0.
// Change both sides together.
const std = @import("std");
const linux = std.os.linux;
const sys = @import("sys.zig");
const session = @import("session.zig");
const redact = @import("redact.zig");
const Buf = @import("buf.zig").Buf;

var w = Buf.init(1 << 28);
var x: u64 = 11;
fn rnd() u64 {
    x = x *% 6364136223846793005 +% 1442695040888963407;
    return x >> 33;
}
const toks = [_][]const u8{ "a", "bc", " ", "\n", "\r", "é", "✓", "😀", "\\n", "\\\"", "\\u0041", "\\", "\"", "{\"n\":", "todo", "7", "\xc3", "\x80", "[x]\\n\\n", "/", "," };
fn text(out: []u8, max: u64) []const u8 {
    var n: usize = 0;
    for (0..rnd() % (max + 1)) |_| {
        const t = toks[rnd() % toks.len];
        @memcpy(out[n..][0..t.len], t);
        n += t.len;
    }
    return out[0..n];
}
const digits = "0123456789012345678901234567890123456789-_+x ";
const lines_ = [_][]const u8{
    "{\"role\":\"user\",\"content\":\"hi there\"}",
    "{\"role\":\"user\",\"content\":[{\"type\":\"text\",\"text\":\"see\"},{\"type\":\"image_url\",\"image_url\":{\"url\":\"data:x\"}},{\"type\":\"zz\"},{\"text\":null},{\"text\":\"\"}]}",
    "{\"role\":\"assistant\",\"content\":null,\"reasoning_content\":\"hm\",\"tool_calls\":[{\"id\":\"c1\",\"type\":\"function\",\"function\":{\"name\":\"bash\",\"arguments\":\"{\\\"command\\\":\\\"ls\\\"}\"}}]}",
    "{\"role\":\"assistant\",\"content\":\"\",\"tool_calls\":[{\"id\":\"c1\",\"function\":{\"name\":\"read\",\"arguments\":\"{}\"}},{\"id\":\"c2\",\"function\":{\"name\":\"todo\"}},{\"id\":\"c1\"}]}",
    "{\"role\":\"tool\",\"tool_call_id\":\"c1\",\"content\":\"out\\nput\"}",
    "{\"role\":\"tool\",\"tool_call_id\":\"c2\",\"content\":\"done\"}",
    "{\"role\":\"assistant\",\"content\":\"ok\",\"tool_calls\":[]}",
    "{\"awl\":\"prompt\",\"t\":\"x\"}",
    "{\"role\":\"assistant\",\"tool_call_id\":\"c2\",\"tool_calls\":[{\"id\":\"c2\"}],\"extra\":[1,{\"a\":2.5}]}",
    "{\"role\":\"assistant\",\"tool_calls\":[{},{},{},{},{},{},{},{},{},{},{},{},{},{},{},{},{}]}",
};
const bits = [_][]const u8{ "\"", "{", "}", "[", "]", ",", ":", "null", "\\", "c1", "c2", "\\ud83d\\ude00", "é", "\xff", " ", "\"id\":\"c1\",", "\"content\":null,", "\"role\":\"tool\",", "1" };
const locks_ = [_][]const u8{ "1: FLOCK  ADVISORY  WRITE 12 00:20:77 0 EOF\n2: POSIX  ADVISORY  READ 12 00:20:77 0 0\n", "2: -> FLOCK  ADVISORY  WRITE 7 00:20:77 0 EOF\n3: FLOCK  ADVISORY  READ 7 103:02:77 0 EOF" };
const lbits = [_][]const u8{ " ", "\n", ":", "7", "FLOCK", "-", "+", "_" };

fn mutate(s: []u8, from: []const u8, alpha: []const []const u8, times: u64) []const u8 {
    var n = from.len;
    @memcpy(s[0..n], from);
    for (0..times) |_| {
        const op = rnd() % 3;
        const pos = rnd() % (n + 1);
        const a = alpha[rnd() % alpha.len];
        if (op == 0) { // drop one or two bytes
            const k = @min(1 + rnd() % 2, n - pos);
            std.mem.copyForwards(u8, s[pos .. n - k], s[pos + k .. n]);
            n -= k;
        } else { // put `a` in
            std.mem.copyBackwards(u8, s[pos + a.len .. n + a.len], s[pos..n]);
            @memcpy(s[pos..][0..a.len], a);
            n += a.len;
        }
    }
    return s[0..n];
}

fn pure() void {
    var t1: [1024]u8 = undefined;
    var t2: [1024]u8 = undefined;
    var o: [1024]u8 = undefined;
    for (0..3000) |i| {
        var b: [24]u8 = undefined;
        const v: i64 = @as(i64, @intCast(rnd() * (rnd() % 130000))) - if (i % 5 == 0) @as(i64, 1 << 47) else 0;
        w.print("{s}\n", .{session.stamp(v, &b)});
    }
    for (0..10000) |_| {
        const name = text(&t1, 4);
        const args = text(&t2, 12);
        const cap = if (rnd() % 4 == 0) 320 else 1 + rnd() % 24;
        w.print("{s}|", .{session.callLine(.{ .name = name, .args = args }, o[0..cap])});
    }
    for (0..10000) |_| {
        var d = Buf.init(4096);
        defer d.free();
        session.defuse(&d, text(&t1, 14));
        w.print("{s}|", .{d.items()});
    }
    for (0..10000) |_| {
        const s = text(&t1, 14);
        w.print("{s}|", .{session.unescape(s, o[0 .. 1 + rnd() % 30])});
    }
    for (0..10000) |_| {
        const n = 13 + rnd() % 6;
        for (t1[0..n]) |*c| c.* = digits[rnd() % digits.len];
        if (rnd() % 2 == 0) @memcpy(t1[0..5], "20260");
        w.print("{s}|", .{session.ago(t1[0..n], 1767225600 + @as(i64, @intCast(rnd() % 40000000)), &o)});
    }
    for (0..5000) |_| {
        const l = mutate(&t1, locks_[rnd() % 2], &lbits, rnd() % 3);
        const dev: []const u8 = if (rnd() % 2 == 0) "" else "00:20";
        const r = session.flockOn(l, if (rnd() % 2 == 0) 0 else 7, dev, 77);
        if (r) |k| w.print("{d} {s}|", .{ k.pid, k.dev }) else w.add("-|");
    }
    var p = session.Parser.init();
    defer p.deinit();
    for (0..40000) |_| {
        const l = mutate(&t1, lines_[rnd() % lines_.len], &bits, if (rnd() % 2 == 0) 0 else 1 + rnd() % 2);
        if (p.msg(l)) |m| {
            w.print("{s}|{s}", .{ m.role, m.text });
            for (m.calls) |c| w.print("|{s}|{s}", .{ c.name, c.args });
            if (m.of) |c| w.print("|of {s}{s}", .{ c.name, c.args });
            w.print("|{d}{d}{d}|{s}\n", .{ @intFromBool(p.orphan), @intFromBool(p.wide), @intFromBool(session.isTodo(m)), p.due.items() });
        } else w.add("null\n");
    }
}

// ---- files ----

var dir: []const u8 = "";
var names: [16][64]u8 = undefined;
var names_n: [16]usize = undefined;
var n_names: usize = 0;
var starts: usize = 0;
fn started(_: []const u8) void {
    starts += 1;
}
fn base(p: []const u8) []const u8 {
    return std.fs.path.basename(p);
}
fn named(p: []const u8) void {
    const b = base(p);
    @memcpy(names[n_names][0..b.len], b);
    names_n[n_names] = b.len;
    n_names += 1;
}
/// `s` with what changes from run to run replaced.
fn put(s: []const u8) void {
    var i: usize = 0;
    outer: while (i < s.len) {
        const r = s[i..];
        if (std.mem.startsWith(u8, r, dir)) {
            w.add("@D");
            i += dir.len;
            continue;
        }
        for (0..n_names) |k| if (std.mem.startsWith(u8, r, names[k][0..names_n[k]])) {
            w.print("@{d}", .{k + 1});
            i += names_n[k];
            continue :outer;
        };
        const v = "{\"awl\":\"" ++ @import("build_options").version ++ "\"";
        if (std.mem.startsWith(u8, r, v)) {
            w.add("{\"awl\":\"@V\"");
            i += v.len;
            continue;
        }
        if (s[i] == 0) w.add("@0") else w.byte(s[i]);
        i += 1;
    }
}
var fb: [1 << 20]u8 = undefined;
fn dump(title: []const u8, p: []const u8) void {
    w.print("== {s}\n", .{title});
    put(sys.readFile(p, &fb) catch "?");
    w.add("==\n");
}
fn rec(r: session.Rec) void {
    w.print("rec {d} {d} {d} {d}{d}\n", .{ r.n, r.at, r.len, @intFromBool(r.todo), @intFromBool(r.awl) });
}
fn onMsg(m: []const u8, r: session.Rec) void {
    w.add("msg ");
    put(m);
    w.byte('\n');
    rec(r);
}
fn write(p: []const u8, s: []const u8) void {
    const f = sys.open(p, .{ .ACCMODE = .WRONLY, .CREAT = true, .TRUNC = true, .CLOEXEC = true }, 0o600) catch unreachable;
    sys.writeAll(f, s) catch unreachable;
    sys.close(f);
}
const key = "sk-ant-" ++ "api03-abcdefghijklmnopqrstuvwxyz0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ-_abcdefgh";
const old_file = "{\"awl\":\"0.1\",\"model\":\"m\",\"cwd\":\"/w\"}\n" ++
    "{\"role\":\"user\",\"content\":\"one\"}\n" ++
    "{\"role\":\"assistant\",\"content\":\"\",\"tool_calls\":[{\"id\":\"a\",\"type\":\"function\",\"function\":{\"name\":\"bash\",\"arguments\":\"{}\"}},{\"id\":\"b\",\"type\":\"function\",\"function\":{\"name\":\"todo\",\"arguments\":\"{}\"}}]}\n" ++
    "{\"role\":\"tool\",\"tool_call_id\":\"b\",\"content\":\"listed\"}\n" ++
    "\n" ++
    "{\"awl\":\"prompt\",\"t\":\"2026-10-22T15:26:14.007Z\",\"by\":\"awl\"}\n" ++
    "{\"role\":\"user\",\"content\":\"go on " ++ key ++ "\"}\n" ++
    "{\"role\":\"tool\",\"tool_call_id\":\"a\",\"content\":\"late\"}\n" ++
    "{\"role\":\"assistant\",\"content\":\"x\",\"tool_calls\":[{\"id\":\"z\",\"type\":\"function\",\"function\":{\"name\":\"read\",\"arguments\":\"{}\"}}]}\n" ++
    "{\"role\":\"user\",\"content\":\"tor";

fn files() void {
    session.on_start = &started;
    session.view_on = true;
    redact.on = true;
    session.setMeta("mo\"del é", "/w/x\\y");
    session.create(session.start_meta);
    named(session.path);
    w.print("lines {d} starts {d}\n", .{ session.lines, starts });
    rec(session.record("{\"role\":\"user\",\"content\":\"hé\\n{\\\"n\\\":1}\"}", .{ .role = "user", .text = "hé\n{\"n\":1}" }));
    if (session.event("request", 1792682774007)) |b| {
        b.print(",\"in\":{d},\"out\":{d},\"cached\":{d},\"error\":\"{s}\"", .{ 12, 345, 6, key });
        session.eventEnd();
    }
    const calls = [_]session.Call{ .{ .name = "bash", .args = "{\"command\":\"ls\n-l\"}" }, .{ .name = "todo", .args = "{}" } };
    rec(session.record("{\"role\":\"assistant\",\"content\":\"\"}", .{ .role = "assistant", .text = "", .calls = &calls }));
    rec(session.record("{\"role\":\"tool\",\"tool_call_id\":\"c1\",\"content\":\"a\\n\"}", .{ .role = "tool", .text = "a\n", .of = calls[0] }));
    if (session.event("tool", 0)) |b| {
        for (0..70000) |_| b.byte('x');
        session.eventEnd(); // left out
    }
    rec(session.record("{\"role\":\"tool\",\"tool_call_id\":\"c2\",\"content\":\"b\"}", .{ .role = "tool", .text = "b", .of = calls[1] }));
    if (session.event("prompt", 1792682775000)) |b| {
        b.add(",\"by\":\"user\"");
        session.eventEnd();
    }
    rec(session.recordJson("{\"role\":\"user\",\"content\":[{\"type\":\"text\",\"text\":\"see\"},{\"type\":\"image_url\",\"image_url\":{\"url\":\"data:x\"}}]}"));
    rec(session.recordJson("not json"));
    dump("session", session.path);
    dump("view", session.view_path);
    var cb: [512]u8 = undefined;
    const child = session.newChild(&cb, session.path).?;
    named(child);
    dump("child", child);
    var pb: [600]u8 = undefined;
    const q = std.fmt.bufPrint(&pb, "{s}/usage.jsonl", .{dir}) catch unreachable;
    write(q, "{\"awl\":\"request\",\"in\":12,\"out\":345,\"cached\":6}\n{\"role\":\"user\"}\n{\"awl\":\"request\",\"in\":100,\"out\":x,\"cached\":99999999999999999999}\n{\"awl\":\"request\",\"in\":7");
    const u = session.usageSince(q, 0);
    const uf = session.usageSince(q, 1);
    w.print("size {d} {d}\n", .{ session.size(q), session.size("/nonexistent/x") });
    w.print("usage {d} {d} {d} {d}; {d} {d} {d} {d}\n", .{ u.requests, u.in, u.out, u.cached, uf.requests, uf.in, uf.out, uf.cached });
    // rewind to the message on line 8: its `prompt` record goes too
    w.print("copy {d}", .{@intFromBool(session.restartCopy(8))});
    named(session.path);
    w.print(" lines {d} starts {d} child {d}\n", .{ session.lines, starts, @intFromBool(session.isChild(child, session.path)) });
    dump("session", session.path);
    dump("view", session.view_path);
    w.print("copy {d}", .{@intFromBool(session.restartCopy(3))});
    named(session.path);
    w.print(" lines {d} child {d}\n", .{ session.lines, @intFromBool(session.isChild(child, session.path)) });
    dump("session", session.path);
    session.close();
    // a file from before: calls with no result, a late result, a key, a torn end
    const p = std.fmt.bufPrint(&pb, "{s}/old.jsonl", .{dir}) catch unreachable;
    write(p, old_file);
    const count = session.load(p, onMsg) catch unreachable;
    w.print("loaded {d} filled {d} dropped {d} cut {d} lines {d} starts {d} locked {d}\n", .{ count, session.filled, session.dropped, @intFromBool(session.cut), session.lines, starts, @intFromBool(session.locked(p)) });
    if (session.load(p, onMsg)) |_| w.add("?\n") else |e| w.print("{s}\n", .{@errorName(e)});
    dump("view", session.view_path);
    rec(session.record("{\"role\":\"user\",\"content\":\"next\"}", .{ .role = "user", .text = "next" }));
    dump("old", p);
    session.restart();
    named(session.path);
    dump("new", session.path);
    session.close();
    session.dropView();
    // the history: whole entries, the newest 256 KB
    session.appendHistory("first é\nline");
    session.appendHistory("");
    session.appendHistory("last");
    var h = Buf.init(1 << 20);
    h.add("kept:");
    session.loadHistory(&h);
    put(h.items());
    w.byte('\n');
    var big: [200000]u8 = undefined;
    @memset(&big, 'a');
    session.appendHistory(&big);
    big[0] = 'b';
    session.appendHistory(&big);
    session.appendHistory("end");
    h.reset();
    session.loadHistory(&h);
    w.print("history {d} {c}{c} ", .{ h.len, h.items()[0], h.items()[1] });
    put(h.items()[h.len - 6 ..]);
    w.byte('\n');
}

fn list() void {
    var db: [400]u8 = undefined;
    const d = session.dir(&db).?;
    session.mkdirs(d);
    const meta = "{\"awl\":\"0.1\",\"model\":\"m\",\"cwd\":\"/w\"}\n";
    const all = [_][2][]const u8{
        .{ "20260101-000000-1.jsonl", meta ++ "{\"role\":\"user\",\"content\":\"plain \\\"one\\\"\\nmore\"}\n" },
        .{ "20260102-000000-1.jsonl", meta ++ "{\"role\":\"user\",\"content\":\"[a note]\\n\\nafter it\"}\n" },
        .{ "20260103-000000-1.jsonl", meta ++ "{\"role\":\"user\",\"content\":[{\"type\":\"text\",\"text\":\"" ++ "é" ** 60 ++ "\"}]}\n" },
        .{ "20260104-000000-1.jsonl", meta }, // no prompt
        .{ "20260105-000000-1.jsonl", "{\"awl\":\"0.1\",\"cwd\":\"/other\"}\n{\"role\":\"user\",\"content\":\"x\"}\n" },
        .{ "20260106-000000-1.jsonl", "{\"awl\":\"0.1\",\"parent\":\"p\",\"cwd\":\"/w\"}\n{\"role\":\"user\",\"content\":\"x\"}\n" },
        .{ "20260107-000000-1.jsonl", meta ++ "{\"awl\":\"prompt\"}\n{\"role\":\"user\",\"content\":\"use " ++ key ++ " now\"}\n" },
        .{ "20260108-000000-1.txt", meta ++ "{\"role\":\"user\",\"content\":\"x\"}\n" },
    };
    var pb: [600]u8 = undefined;
    for (all) |f| write(std.fmt.bufPrint(&pb, "{s}/{s}", .{ d, f[0] }) catch unreachable, f[1]);
    redact.on = true;
    for ([_]usize{ 1, 2, 3, 9 }) |cap| {
        var es: [9]session.Entry = undefined;
        w.print("cap {d}\n", .{cap});
        for (session.list("/w", es[0..cap])) |*e| {
            put(session.pathOf(e, &pb).?);
            w.print(" {s}\n", .{e.prompt()});
        }
    }
    put(session.latest(&pb).?);
    w.byte('\n');
}

pub fn main(init: std.process.Init) !void {
    var it = init.minimal.args.iterate();
    _ = it.next();
    const what = it.next().?;
    if (it.next()) |d| {
        dir = d;
        var eb: [600]u8 = undefined;
        const e = [_][*:0]const u8{try std.fmt.bufPrintZ(&eb, "XDG_STATE_HOME={s}/{s}", .{ d, what })};
        sys.envp = &e;
        if (std.mem.eql(u8, what, "files")) files() else list();
    } else pure();
    try sys.writeAll(1, w.items());
}
