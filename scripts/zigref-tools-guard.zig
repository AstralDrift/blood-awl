// Reference output for src/tools_diff_tests.blood ("zig 0.16: ..."), from the Zig code itself.
// Not part of any build. To run it, put it beside a copy of the Zig sources whose private functions
// and variables are made `pub` (nothing else changes):
//     mkdir /tmp/ref && cp src/*.zig scripts/zigref-tools-guard.zig /tmp/ref && cd /tmp/ref
//     sed -i -E 's/^(    fn next|fn |var |const )/pub \1/' tools.zig session.zig sandbox.zig mcp.zig
//     printf 'pub const version = "0.0.0";\npub const commit = "x";\npub const no_skills = false;\npub const no_todo = false;\n' > opts.zig
//     zig build-exe -O ReleaseSmall --cache-dir c --dep build_options -Mroot=zigref-tools-guard.zig -Mbuild_options=opts.zig
//     ./root pure > pure.txt; D=$(mktemp -d /var/tmp/awl-XXXXXX); ./root decide $D > decide.txt; rm -r $D
//     the same for calls, files, notes, live and others; ./root fetch > fetch.txt; ./root schema > schema.txt
// The tests pin the length and the FNV-1a (64 bit) of each output. In `decide` and `calls` the folder
// is written @D, and the time and the wait of an approval record are left out; `fetch` (its test holds
// the text) has a server of its own, whose port is written @P, and the file it saves is written @F. Change both sides together.
const std = @import("std");
const linux = std.os.linux;
const sys = @import("sys.zig");
const session = @import("session.zig");
const sandbox = @import("sandbox.zig");
const tools = @import("tools.zig");
const summary = @import("summary.zig");
const undo = @import("undo.zig");
const ui = @import("ui.zig");
const Buf = @import("buf.zig").Buf;

var w = Buf.init(1 << 28);
var x: u64 = 11;
fn rnd() u64 {
    x = x *% 6364136223846793005 +% 1442695040888963407;
    return x >> 33;
}
fn pick(from: []const []const u8) []const u8 {
    return from[rnd() % from.len];
}

const first = [_][]const u8{ "git", "rg", "zig", "cargo", "npm", "bun", "go", "just", "find", "sh", "env", "sudo", "sort", "/usr/bin/git", "X=1", "git log", "git diff", "git -c", "rg", "zig  build", "\tls", " make", "docker", "git show" };
const safe = [_][]const u8{ "x", "-n", "src", "build", "test", "run", "log", "diff", "--all", "'a b'", "\"q\"", "-j8", "a\\ b", "$HOME", "é", "*.py", "--", "-", "--pr", "--o", "--host", "status", "fmt", "check", "\t", "--output", "x1", "a_b", "--stat" };
const danger = [_][]const u8{ ";", "&", "&&", "|", "`", "<", ">", "\n", "\r", "$(", "${", "$[", "--pre", "--pre=sh", "--p're'", "--\"pre\"", "-\\-pre", "---pre", "--hostname-bin=sh", "--hostname-b'in'", "--ou", "--output=f", "--o\\ut", "'--ou'", "---ou", "-c", "-C", "\x01", "\x7f", "\x00" };
var cmd_b: [1024]u8 = undefined;
fn command() []const u8 {
    var n: usize = 0;
    const add = struct {
        fn f(at: *usize, s: []const u8) void {
            @memcpy(cmd_b[at.*..][0..s.len], s);
            at.* += s.len;
        }
    }.f;
    if (tools.n_prefixes > 0 and rnd() % 2 == 0) { // one a remembered approval may cover
        const i = rnd() % tools.n_prefixes;
        add(&n, tools.prefixes[i][0..tools.prefix_len[i]]);
    } else if (rnd() % 5 < 3) {
        var it = std.mem.splitScalar(u8, tools.offered, ',');
        var k = rnd() % 88;
        while (k > 0) : (k -= 1) _ = it.next();
        add(&n, it.next().?);
    } else add(&n, pick(&first));
    const words = rnd() % 6;
    for (0..words) |_| {
        if (rnd() % 8 > 0) add(&n, " ");
        add(&n, if (rnd() % 9 > 0) pick(&safe) else pick(&danger));
    }
    return cmd_b[0..n];
}
fn t(b: bool) u8 {
    return if (b) '1' else '0';
}

const json = [_][]const u8{ "{", "}", "[", "]", ",", ":", " ", "\n", "\"", "\\\"", "\\\\", "\"path\":", "\"file_path\":", "\"filePath\" :", "\"file\":", "\"cmd\":", "\"command\":", "\"old_str\":", "\"oldText\":", "\"old_string\":", "\"new_text\":", "\"edits\":[", "{\"old_str\":\"a\",", "\"limit\":", "\"max_lines\":", "\"x\"", "\"cmd\"", "1", "null", "true", "é" };
const members = [_][]const u8{ "\"path\":\"a\"", "\"file_path\":\"b\"", "\"content\":1", "\"command\":\"ls\"", "\"timeout\":\"x\"", "\"old_string\":\"o\"", "\"new_string\":null", "\"edits\":[{\"old\":\"x\",\"zz\":{\"q\":1}}]", "\"extra\" : {\"path\":2}", "\"we\\\"ird\":[1,\"a:\"]", "\"items\":[]", "\"prompt\":{}", "\"question\":3", "\"files\":[\"a\"]", "\"url\":4", "\"é\":5", "\"session\":0" };
const names = [_][]const u8{ "read", "write", "edit", "bash", "todo", "fetch", "agent", "agy", "advisor", "quota", "a__b", "a name of more than thirty-nine bytes in all", "" };
const html = [_][]const u8{ "<p>", "</p>", "<div class=\"a>b\">", "<br/>", "<BR>", "<pre>", "</PRE>", "</pre>", "<td>", "<th x>", "<b>", "</b>", "<script>", "</SCRIPT>", "</script", "<style a>", "</style>", "<!--", "-->", "<", ">", "&amp;", "&lt;", "&gt;", "&quot;", "&apos;", "&nbsp;", "&#65;", "&#x20ac;", "&#xD800;", "&#x110000;", "&#x1fffff;", "&#x200000;", "&#+65;", "&#1_0;", "&#-0;", "&#;", "&#x;", "&", ";", "&bogus;", "&verylongentity;", "word", " ", "  ", "\n", "\t", "\x0b", "é", "\xff", "<h1>", "</h1>", "<li", "</", "<title>" };
const urls = [_][]const u8{ "http://", "https://", "HTTP://", "a.b", "A.b", ":80", "/", "?", "#", "x", "//", "://", "" };
const modes = [_][]const u8{ "ask", "ASK", "Edits", "auto", "full", "plan", "supervised", "auto-accept-edits", "Auto accept-edits", "auto accept edits", "Full access", "full-access", "full_access", "Plan ", "yolo", "", "Auto-accept edits", "full-accesss", "plaN" };

fn text(from: []const []const u8, out: []u8, max: u64) []const u8 {
    var n: usize = 0;
    for (0..rnd() % (max + 1)) |_| {
        const s = pick(from);
        @memcpy(out[n..][0..s.len], s);
        n += s.len;
    }
    return out[0..n];
}

fn pure() void {
    var b: [4096]u8 = undefined;
    for (0..20000) |_| {
        const c = command();
        w.print("{s}|{s}|{s}|{c}{c}{c}{c}\n", .{ c, tools.commandPrefix(c), tools.sessionPrefix(c), t(tools.hasOption(c, "--pre")), t(tools.hasOption(c, "--hostname-bin")), t(tools.hasOption(c, "--ou")), t(tools.simpleGit(c)) });
    }
    for (modes) |m| w.print("{s}={s}\n", .{ m, if (tools.parseMode(m)) |k| @tagName(k) else "-" });
    var fba = std.heap.FixedBufferAllocator.init(std.heap.page_allocator.alloc(u8, 1 << 22) catch unreachable);
    for (0..6000) |_| {
        const s = text(&json, &b, 14);
        fba.reset();
        w.print("{s}|", .{tools.aliased(s, fba.allocator())});
        var k = tools.Keys{ .s = s };
        while (k.next()) |key| w.print("{s},", .{key});
        w.print("{d} {d}\n", .{ k.i, k.depth });
    }
    for (0..6000) |i| {
        const name = pick(&names);
        var n: usize = 0;
        var args: []const u8 = undefined;
        if (i % 4 == 0) args = text(&json, &b, 8) else {
            const open = if (i % 9 == 0) "[{" else "{";
            @memcpy(b[0..open.len], open);
            n = open.len;
            for (0..rnd() % 6) |j| {
                if (j > 0) {
                    b[n] = ',';
                    n += 1;
                }
                const m = pick(&members);
                @memcpy(b[n..][0..m.len], m);
                n += m.len;
            }
            const close = if (i % 9 == 0) "}]" else "}";
            @memcpy(b[n..][0..close.len], close);
            args = b[0 .. n + close.len];
        }
        var r = tools.Result{ .ok = true, .summary_n = 1 };
        r = tools.badArgs(&w, name, args, &r);
        w.print("|{c}\n", .{t(r.ok)});
    }
    var o = Buf.init(1 << 20);
    for (0..6000) |_| {
        o.reset();
        tools.htmlText(text(&html, &b, 14), &o);
        w.print("{s}|", .{o.items()});
    }
    for (0..6000) |_| {
        const u = text(&urls, b[0..2048], 7);
        const v = text(&urls, b[2048..], 7);
        w.print("{s} {c}\n", .{ tools.origin(u), t(tools.redirectOk(u, v, rnd() % 9 == 0)) });
    }
}

var asked = Buf.init(1 << 16); // what the last question showed (ask_text is a slice of the call's arguments)
fn note(k: tools.Answer) tools.Answer {
    asked.reset();
    asked.add(tools.ask_text);
    return k;
}
fn yes() tools.Answer {
    return note(.yes);
}
fn no() tools.Answer {
    return note(.no);
}
fn always() tools.Answer {
    return note(.always);
}
fn cancel() tools.Answer {
    return note(.cancel);
}
fn prefix() tools.Answer {
    tools.allowPrefix(tools.sessionPrefix(tools.ask_command));
    return note(.yes);
}

const held = "\n[a process it started in the background still";
/// `s` with the folder written @D, a record's time and wait left out; and the notice about a process
/// that holds the output: a one-command sandbox may take a moment to end, and then awl says it (or not).
fn put(s: []const u8, d: []const u8) void {
    var i: usize = 0;
    while (i < s.len) {
        if (std.mem.startsWith(u8, s[i..], d)) {
            w.add("@D");
            i += d.len;
        } else if (std.mem.startsWith(u8, s[i..], "\"t\":\"")) {
            i += 5 + 24;
        } else if (std.mem.startsWith(u8, s[i..], held)) {
            i = std.mem.indexOfPos(u8, s, i, "another command]").? + 16;
            if (i + 1 == s.len and s[i] == '\n') i += 1; // (tools.notes)
        } else if (std.mem.startsWith(u8, s[i..], "\"ms\":")) {
            i += 5;
            while (i < s.len and std.ascii.isDigit(s[i])) i += 1;
        } else {
            w.byte(s[i]);
            i += 1;
        }
    }
}

const files = [_][]const u8{ "a.txt", "sub/b.txt", "AGENTS.md", "sub/AGENTS.md", "sub/AGENTS.mdx", "xAGENTS.md", "GEMINI.md", "sub/new/GEMINI.md", ".git/config", ".git/hooks/pre-commit", ".git", ".git/index", ".gitignore", ".git/../a.txt", "sub/../.git/config", "./AGENTS.md", "sub/../AGENTS.md", "HEAD", "mise.toml", ".mise/x", ".mise.local.toml", ".agents/skills/a", ".agentsx/a", "glink/config", "notes", "dangling", "up/x", "../out", "/nonexistent-awl/x", "SYSTEM.md", "APPEND_SYSTEM.md", ".config/mise/config.toml", ".config/mise.toml", ".config/other", "agents.md", "nodir/AGENTS.md/x" };

fn world(d: []const u8) void {
    var zb: [4096]u8 = undefined;
    var pb: [4096]u8 = undefined;
    for ([_][]const u8{ "p", "p/.git", "p/.git/hooks", "p/sub", "p/.config" }) |s| _ = linux.mkdirat(linux.AT.FDCWD, sys.z(&zb, std.fmt.bufPrint(&pb, "{s}/{s}", .{ d, s }) catch unreachable), 0o755);
    for ([_][2][:0]const u8{ .{ ".git", "p/glink" }, .{ "AGENTS.md", "p/notes" }, .{ "nowhere", "p/dangling" }, .{ "..", "p/up" } }) |l| _ = linux.symlinkat(l[0], linux.AT.FDCWD, sys.z(&zb, std.fmt.bufPrint(&pb, "{s}/{s}", .{ d, l[1] }) catch unreachable));
    for ([_][]const u8{ "p/AGENTS.md", "p/.git/config", "p/a.txt" }) |s| {
        const fd = sys.open(std.fmt.bufPrint(&pb, "{s}/{s}", .{ d, s }) catch unreachable, .{ .ACCMODE = .WRONLY, .CREAT = true }, 0o644) catch unreachable;
        sys.writeAll(fd, "one\ntwo\n") catch {};
        sys.close(fd);
    }
    const p = std.fmt.bufPrintZ(&pb, "{s}/p", .{d}) catch unreachable;
    _ = linux.chdir(p);
    sandbox.root = std.heap.page_allocator.dupe(u8, p) catch unreachable;
    sandbox.enforce = true;
    session.fd = sys.open(std.fmt.bufPrint(&pb, "{s}/s.jsonl", .{d}) catch unreachable, .{ .ACCMODE = .WRONLY, .CREAT = true, .APPEND = true }, 0o600) catch unreachable;
    ui.quiet = true;
}

/// Everything a call may leave behind that the next one, the screen or the session record reads.
fn left(d: []const u8) void {
    const v = tools.verdict;
    w.print("|{s} {s} {c}|{s} {c}{c}{c}{c}|", .{ if (v.status) |s| @tagName(s) else "-", @tagName(v.by), t(v.network), @tagName(tools.mode), t(tools.guard_ok), t(tools.asking_once), t(tools.net_once), t(tools.ro_once) });
    put(tools.ask_reason, d);
    w.print("|{s}|{s}|", .{ tools.ask_why, tools.ask_tool });
    put(asked.items(), d);
    w.print("|{s}|{d}", .{ tools.ask_command, tools.n_prefixes });
    for (0..tools.n_prefixes) |i| w.print(",{s}", .{tools.prefixes[i][0..tools.prefix_len[i]]});
    w.add("|");
    put(session.rec.items(), d);
    w.add("\n");
}

fn setting() void {
    const m = rnd() % 5;
    if (rnd() % 3 == 0) tools.mode = @enumFromInt(m);
    tools.ask = switch (rnd() % 8) {
        0, 1 => null,
        2 => &yes,
        3 => &no,
        4 => &always,
        5 => &cancel,
        else => &prefix,
    };
    if (rnd() % 25 == 0) tools.endPrefixes();
    session.rec.reset();
    tools.ask_reason = "";
    tools.ask_tool = "";
    asked.reset();
    _ = tools.argAlloc();
}

fn decide(d: []const u8) void {
    var o = Buf.init(1 << 20);
    world(d);
    for (0..6000) |_| {
        setting();
        tools.verdict = .{};
        tools.guard_ok = rnd() % 6 == 0;
        sandbox.enforce = rnd() % 10 > 0;
        const name = pick(&names);
        o.reset();
        switch (rnd() % 5) {
            0, 1 => {
                const c = command();
                tools.ask_command = if (rnd() % 7 > 0) c else "";
                w.print("cmd {s} -> ", .{c});
                w.print("{s}", .{if (tools.gate(name, false, c, &o)) |k| (if (k) "1" else "0") else |_| "cancel"});
                put(o.items(), d);
                left(d);
                tools.ask_command = "";
            },
            2 => {
                const c = command();
                w.print("net {s}", .{if (tools.networkApproved(name, c, &o)) |k| (if (k) "1" else "0") else |_| "cancel"});
                put(o.items(), d);
                left(d);
            },
            3 => {
                const c = command();
                w.print("mcp {s}", .{if (tools.mcpApproved(name, c, &o)) |k| (if (k) "1" else "0") else |_| "cancel"});
                put(o.items(), d);
                left(d);
            },
            else => {
                const f = pick(&files);
                w.print("file {s} {c}{c} ", .{ f, t(tools.isGuarded(f)), t(tools.outside(f, &o)) });
                const refused = tools.guarded(name, f, &o);
                w.print("{s}", .{if (refused) |k| (if (k) "refused" else "asked") else |_| "cancel"});
                if (refused) |k| if (!k) w.print("{s}", .{if (tools.gate(name, true, f, &o)) |g| (if (g) "1" else "0") else |_| "cancel"}) else {} else |_| {}
                put(o.items(), d);
                left(d);
            },
        }
        if (tools.n_prefixes > 9) tools.endPrefixes();
    }
}

fn blocked() void {
    const lines = [_][]const u8{ "Device or resource busy", "Read-only file system", "\n", " ", ".git", ".git/config", ".git/hooks/x", "HEAD", "AGENTS.md", ".agents", "mise.toml", "rm: ", "x.lock", "p/x", "a" };
    var b: [4096]u8 = undefined;
    for (0..6000) |_| w.print("{c}", .{t(tools.blockedGuarded(text(&lines, &b, 9)))});
    w.add("\n");
}

var esc: [4096]u8 = undefined;
fn str(s: []const u8) []const u8 {
    var o = Buf.init(4096);
    defer o.free();
    @import("buf.zig").str(&o, s);
    @memcpy(esc[0..o.len], o.items());
    return esc[0..o.len];
}

fn calls(d: []const u8) void {
    var o = Buf.init(1 << 20);
    var b: [4096]u8 = undefined;
    world(d);
    blocked();
    sandbox.missing = true; // a command stops there, once every question is answered
    for (0..6000) |_| {
        setting();
        sandbox.on = rnd() % 3 > 0;
        sandbox.net = rnd() % 4 == 0;
        sandbox.no_net = rnd() % 12 == 0;
        tools.net_by_user = rnd() % 2 == 0;
        tools.subagent = rnd() % 8 == 0;
        o.reset();
        const kind = rnd() % 8;
        var name: []const u8 = "bash";
        var args: []const u8 = undefined;
        if (kind < 4) {
            const c = str(command());
            const flags = pick(&.{ "", ",\"network\":true", ",\"background\":true", ",\"network\":true,\"background\":true", ",\"timeout\":\"7\"", ",\"timeout\":-1" });
            args = std.fmt.bufPrint(&b, "{{\"{s}\":{s}{s}}}", .{ pick(&.{ "command", "command", "cmd", "x" }), c, flags }) catch unreachable;
        } else if (kind < 6) {
            name = "fetch";
            args = std.fmt.bufPrint(&b, "{{\"url\":{s}}}", .{pick(&.{ "\"a.b/c\"", "\"x://y#z\"", "3", "\"http:///\"", "\"\"" })}) catch unreachable;
        } else {
            name = pick(&.{ "grep", "find", "a__b", "nope", "agy", "advisor", "quota", "Read", "" });
            args = "{\"a\":1}";
        }
        w.print("{s} {s} -> ", .{ name, args });
        if (tools.runTool(name, args, &o)) |r| {
            w.print("{c}{s}|", .{ t(r.ok), r.summary[0..r.summary_n] });
        } else |_| w.add("cancel|");
        put(o.items(), d);
        left(d);
        if (tools.n_prefixes > 9) tools.endPrefixes();
    }
}

const strs = [_][]const u8{ "\"\"", "\"one\"", "\"two\"", "\"one\\ntwo\"", "\"one\\ntwo\\n\"", "\"three\\none\\n\"", "\"o\"", "\"\\n\"", "\"three\"", "\"done\"", "\"\"", "\"one\"", "\"two\"", "\"one\\ntwo\"", "\"one\\ntwo\\n\"", "\"three\\none\\n\"", "\"o\"", "\"\\n\"", "\"three\"", "\"done\"", "\"\"", "\"one\"", "\"two\"", "\"one\\ntwo\"", "\"one\\ntwo\\n\"", "\"three\\none\\n\"", "\"o\"", "\"\\n\"", "\"three\"", "\"done\"", "\"\"", "\"one\"", "\"two\"", "\"one\\ntwo\"", "\"one\\ntwo\\n\"", "\"three\\none\\n\"", "\"o\"", "\"\\n\"", "\"three\"", "\"done\"", "\"\"", "\"one\"", "\"two\"", "\"one\\ntwo\"", "\"one\\ntwo\\n\"", "\"three\\none\\n\"", "\"o\"", "\"\\n\"", "\"three\"", "\"done\"", "\"t\\\"wo\"", "null", "3", "[\"a\"]", "\"\\ud800\"" };
const ints = [_][]const u8{ "1", "2", "\"2\"", "1.0", "1.5", "-1", "null", "\"x\"", "0", "99999999999999999999", "3" };
fn member(o: *Buf, k: []const u8, v: []const u8) void {
    if (o.len > 0 and o.items()[o.len - 1] != '{') o.byte(',');
    o.print("\"{s}\":{s}", .{ k, v });
}
fn change(o: *Buf) void {
    if (rnd() % 12 > 0) member(o, pick(&.{ "old_string", "old_string", "old", "old_str" }), pick(&strs));
    if (rnd() % 12 > 0) member(o, pick(&.{ "new_string", "new_string", "new", "newText" }), pick(&strs));
    if (rnd() % 20 == 0) member(o, "zz", "{\"old\":[1]}");
}
/// read, write, edit and todo: what a call's arguments make of the files, the questions in between.
fn filesOut(d: []const u8) void {
    var o = Buf.init(1 << 20);
    var j = Buf.init(1 << 16);
    var fb: [4096]u8 = undefined;
    world(d);
    for (0..3000) |i| {
        setting();
        ui.oneshot = rnd() % 4 == 0;
        o.reset();
        j.reset();
        j.byte('{');
        const name = pick(&.{ "read", "write", "edit", "edit", "todo" });
        var f: []const u8 = pick(&files);
        if (rnd() % 3 > 0) f = "a.txt";
        if (name[0] != 't' and rnd() % 20 > 0) member(&j, pick(&.{ "path", "path", "file_path" }), str(f));
        switch (name[0]) {
            'r' => {
                if (rnd() % 2 == 0) member(&j, pick(&.{ "offset", "start_line" }), pick(&ints));
                if (rnd() % 2 == 0) member(&j, pick(&.{ "limit", "max_lines" }), pick(&ints));
            },
            'w' => if (rnd() % 10 > 0) member(&j, pick(&.{ "content", "contents" }), pick(&strs)),
            'e' => {
                if (rnd() % 3 > 0) change(&j);
                if (rnd() % 4 == 0) member(&j, pick(&.{ "replace_all", "replaceAll" }), pick(&.{ "true", "false", "true", "null", "1" }));
                if (rnd() % 3 == 0) {
                    member(&j, "edits", "[");
                    const n = if (rnd() % 60 == 0) 63 + rnd() % 3 else rnd() % 4;
                    for (0..n) |k| {
                        if (k > 0) j.byte(',');
                        j.byte('{');
                        change(&j);
                        j.byte('}');
                    }
                    j.byte(']');
                }
            },
            else => if (rnd() % 10 > 0) {
                member(&j, "items", "[");
                for (0..rnd() % 4) |k| {
                    if (k > 0) j.byte(',');
                    j.byte('{');
                    if (rnd() % 12 > 0) member(&j, "text", pick(&strs));
                    if (rnd() % 3 > 0) member(&j, "status", pick(&.{ "\"done\"", "\"skip\"", "\"doing\"", "\"pending\"", "\"later\"", "null" }));
                    j.byte('}');
                }
                j.byte(']');
            },
        }
        if (rnd() % 30 == 0) member(&j, "path", "\"a.txt\"");
        if (rnd() % 40 > 0) j.byte('}');
        w.print("{d} {s} {s} -> ", .{ i, name, j.items() });
        if (tools.runTool(name, j.items(), &o)) |r| {
            w.print("{c}{s} {d}|", .{ t(r.ok), r.summary[0..r.summary_n], r.open_items orelse 99 });
        } else |_| w.add("cancel|");
        put(o.items(), d);
        left(d);
        if (name[0] == 'w' or name[0] == 'e') w.print("={s}=\n", .{sys.readFile(f, &fb) catch "-"});
        if (i % 200 == 0) { // a fresh start for the text most calls work on
            const fd = sys.open("a.txt", .{ .ACCMODE = .WRONLY, .CREAT = true, .TRUNC = true }, 0o644) catch unreachable;
            sys.writeAll(fd, "one\ntwo\nthree\none\n") catch {};
            sys.close(fd);
        }
    }
    var b = Buf.init(1 << 16);
    tools.files_read.list(&b);
    tools.files_changed.list(&b);
    w.add(b.items());
}

/// What the server says to a GET of `path` (@P: its port); "" when it closes the connection at once.
fn reply(path: []const u8) []const u8 {
    const eql = std.mem.eql;
    if (eql(u8, path, "/ok")) return "HTTP/1.1 200 OK\r\nContent-Type: text/plain\r\nContent-Length: 6\r\n\r\nhello\n";
    if (eql(u8, path, "/page?a=http://x")) return "HTTP/1.1 200 OK\r\nContent-Type: text/html\r\nTransfer-Encoding: chunked\r\n\r\n9\r\n<h1>T</h1\r\nb\r\n>a &amp; b<p\r\n2\r\n>c\r\n0\r\n\r\n";
    if (eql(u8, path, "/d/abs")) return "HTTP/1.1 302 F\r\nLocation: HTTP://127.0.0.1:@P/ok\r\nContent-Length: 0\r\n\r\n";
    if (eql(u8, path, "/d/rel")) return "HTTP/1.1 301 M\r\nLocation: ok?next=https://x/\r\nContent-Length: 0\r\n\r\n";
    if (eql(u8, path, "/d/ok?next=https://x/")) return "HTTP/1.1 404 N\r\nContent-Length: 4\r\n\r\ngone";
    if (eql(u8, path, "/d/top")) return "HTTP/1.1 307 T\r\nLocation: /ok\r\nContent-Length: 0\r\n\r\n";
    if (eql(u8, path, "/d/two")) return "HTTP/1.1 303 S\r\nLocation: //127.0.0.1:@P/d/top\r\nContent-Length: 0\r\n\r\n";
    if (eql(u8, path, "/d/host")) return "HTTP/1.1 302 F\r\nLocation: //127.0.0.2:@P/ok\r\nContent-Length: 0\r\n\r\n";
    if (eql(u8, path, "/d/scheme")) return "HTTP/1.1 302 F\r\nLocation: ftp://x/\r\nContent-Length: 0\r\n\r\n";
    if (eql(u8, path, "/")) return "HTTP/1.1 302 F\r\nLocation: d/top\r\nContent-Length: 0\r\n\r\n";
    if (eql(u8, path, "/d/loop")) return "HTTP/1.1 302 F\r\nLocation: loop\r\nContent-Length: 0\r\n\r\n";
    if (eql(u8, path, "/d/none")) return "HTTP/1.1 304 N\r\nContent-Length: 0\r\n\r\n";
    if (eql(u8, path, "/d/short")) return "HTTP/1.1 200 OK\r\nContent-Length: 60\r\n\r\nhalf";
    if (eql(u8, path, "/d/garbage")) return "no http at all, only this line\r\n\r\n";
    if (eql(u8, path, "/d/long")) return "HTTP/1.1 302 F\r\nLocation: " ++ "a" ** 2040 ++ "\r\nContent-Length: 0\r\n\r\n";
    if (eql(u8, path, "/d/longer")) return "HTTP/1.1 302 F\r\nLocation: " ++ "a" ** 2049 ++ "\r\nContent-Length: 2\r\n\r\nno";
    return "";
}
const pages = [_][]const u8{ "/ok", "/ok#part", "/page?a=http://x", "/d/abs", "/d/rel#x", "/d/top", "/d/two", "/d/host", "/d/scheme", "", "/d/loop", "/d/none", "/d/short", "/d/garbage", "/d/long", "/d/longer", "/d/closed" };

/// `s` with every `from` replaced.
fn swap(o: *Buf, s: []const u8, from: []const u8, to: []const u8) void {
    var i: usize = 0;
    while (i < s.len) if (from.len > 0 and std.mem.startsWith(u8, s[i..], from)) {
        o.add(to);
        i += from.len;
    } else {
        o.byte(s[i]);
        i += 1;
    };
}

fn serve(ls: i32, port: []const u8) void {
    var b: [8192]u8 = undefined;
    var o = Buf.init(1 << 16);
    while (true) {
        const rc = linux.accept4(ls, null, null, linux.SOCK.CLOEXEC);
        if (linux.errno(rc) != .SUCCESS) return;
        const fd: i32 = @intCast(rc);
        defer sys.close(fd);
        var n: usize = 0;
        while (std.mem.indexOf(u8, b[0..n], "\r\n\r\n") == null) {
            const k = sys.read(fd, b[n..]) catch 0;
            if (k == 0) break;
            n += k;
        }
        const e = std.mem.indexOf(u8, b[0..n], " HTTP/1.1\r\n") orelse continue;
        o.reset();
        swap(&o, reply(b[4..e]), "@P", port);
        sys.writeAll(fd, o.items()) catch {};
    }
}

fn fetchOut() !void {
    ui.quiet = true;
    sys.envp = &.{};
    sys.setupSignals();
    const ls: i32 = @intCast(try sys.check(linux.socket(linux.AF.INET, linux.SOCK.STREAM | linux.SOCK.CLOEXEC, 0)));
    var addr = linux.sockaddr.in{ .port = 0, .addr = 0 }; // every address: 127.0.0.2 is another site
    _ = try sys.check(linux.bind(ls, @ptrCast(&addr), @sizeOf(linux.sockaddr.in)));
    var alen: linux.socklen_t = @sizeOf(linux.sockaddr.in);
    _ = try sys.check(linux.getsockname(ls, @ptrCast(&addr), &alen));
    _ = try sys.check(linux.listen(ls, 16));
    var nb: [8]u8 = undefined;
    const port = try std.fmt.bufPrint(&nb, "{d}", .{std.mem.bigToNative(u16, addr.port)});
    const pid = try sys.check(linux.fork());
    if (pid == 0) {
        serve(ls, port);
        linux.exit_group(0);
    }
    var o = Buf.init(1 << 20);
    var m = Buf.init(1 << 20);
    for ([_]bool{ false, true }) |any| for (pages) |p| {
        var ub: [256]u8 = undefined;
        var fb: [64]u8 = undefined;
        o.reset();
        m.reset();
        const ok = try tools.fetch(try std.fmt.bufPrint(&ub, "http://127.0.0.1:{s}{s}", .{ port, p }), &o, any);
        swap(&m, o.items(), port, "@P");
        w.print("{s} {c} {d} ", .{ p, t(ok), @import("http.zig").idle_ms });
        const f = try std.fmt.bufPrintZ(&fb, "/tmp/awl-{d}-{d}.txt", .{ linux.getpid(), tools.log_seq });
        swap(&w, m.items(), f, "@F");
        w.add("\n");
        _ = linux.unlinkat(linux.AT.FDCWD, f, 0);
    };
    for ([_][]const u8{ "x", "ftp://h/", "http://", "http://a b/", "http://127.0.0.1:1/x#y", "https://127.0.0.1:1", "http://h:99999/" }) |u| {
        o.reset();
        const ok = try tools.fetch(u, &o, false);
        w.print("{s} {c} {s}\n", .{ u, t(ok), o.items() });
    }
    _ = linux.kill(@intCast(pid), linux.SIG.KILL);
    var st: u32 = 0;
    _ = linux.wait4(@intCast(pid), &st, 0, null);
}

var seen_b = Buf.init(1 << 20); // what the screen got
/// `out`, what the model was told besides, the screen, how it ended.
fn shown(name: []const u8, o: *Buf, d: []const u8) void {
    w.print("== {s}\n", .{name});
    put(o.items(), d);
    w.add("\n-- notes\n");
    put(tools.notes.items(), d);
    w.add("-- screen\n");
    put(seen_b.items(), d);
    const v = tools.verdict;
    w.print("-- {s} {s} {c}\n", .{ if (v.status) |k| @tagName(k) else "-", @tagName(v.by), t(v.network) });
    o.reset();
    tools.notes.truncate(0);
    seen_b.reset();
    tools.verdict = .{};
}

/// The messages about the sandbox, from a state made for each.
fn notesOut(d: []const u8) void {
    var o = Buf.init(1 << 20);
    var pb: [8192]u8 = undefined;
    var zb: [4096]u8 = undefined;
    world(d);
    ui.quiet = false;
    ui.capture = &seen_b;
    var s: sandbox.Shared = undefined;
    s.n = 0;
    s.blind_n = 0;
    sandbox.shared = &s;
    tools.guardedHint(&o, "git reset --hard");
    shown("hint", &o, d);
    tools.guardedHint(&o, "git -C x reset");
    shown("hint, not simple", &o, d);
    for ([_]u8{ 3, 4, 5, 6 }) |code| {
        sandbox.watch_fired = code;
        for (0..2) |k| {
            sandbox.watch_noted = k == 1;
            tools.hideStopped(&o);
            shown("stopped", &o, d);
            sandbox.watch_noted = k == 1;
            tools.hideStopped(null);
            shown("stopped, no output", &o, d);
        }
    }
    sandbox.watch_fired = 4;
    sandbox.watch_noted = false;
    sandbox.quiet = false;
    sandbox.nameLost(std.fmt.bufPrint(&pb, "{s}/p/mise.toml", .{d}) catch unreachable);
    sandbox.sayBlind("fs.inotify.max_user_watches");
    w.print("{c}\n", .{t(tools.sweepGuarded(&o, false))});
    shown("lost, blind", &o, d);
    for ([_]bool{ false, true }) |git| for ([_]bool{ false, true }) |with| {
        for (sandbox.guarded, 0..) |g, i| {
            sandbox.absent[i] = std.mem.eql(u8, g, "/AGENTS.md") or std.mem.eql(u8, g, "/mise.toml");
            sandbox.away[i] = std.mem.eql(u8, g, "/.mise.toml");
            sandbox.links[i] = if (std.mem.eql(u8, g, "/GEMINI.md")) "elsewhere" else "";
        }
        for ([_][]const u8{ "AGENTS.md", ".mise.toml" }) |f| sys.close(sys.open(f, .{ .ACCMODE = .WRONLY, .CREAT = true }, 0o644) catch unreachable);
        sandbox.quiet = false;
        const k = tools.sweepGuarded(if (with) &o else null, git);
        w.print("{c}\n", .{t(k)});
        shown("swept", &o, d);
    };
    // a guarded path whose name beside it would be too long: it cannot be moved
    const top = std.fmt.bufPrint(&pb, "{s}/p", .{d}) catch unreachable;
    var n = top.len;
    while (n < 4080) {
        const k = @min(200, 4080 - n);
        if (k < 2) break;
        pb[n] = '/';
        @memset(pb[n + 1 .. n + k], 'l');
        n += k;
        _ = linux.mkdirat(linux.AT.FDCWD, sys.z(&zb, pb[0..n]), 0o755);
    }
    sandbox.root = std.heap.page_allocator.dupe(u8, pb[0..n]) catch unreachable;
    @memcpy(pb[n..][0..10], "/AGENTS.md");
    sys.close(sys.open(pb[0 .. n + 10], .{ .ACCMODE = .WRONLY, .CREAT = true }, 0o644) catch unreachable);
    sandbox.quiet = false;
    for (&sandbox.links) |*l| l.* = "";
    w.print("{c}\n", .{t(tools.sweepGuarded(&o, false))});
    shown("stuck", &o, d);
    sandbox.root = std.heap.page_allocator.dupe(u8, top) catch unreachable;
    for (0..2) |k| {
        sandbox.missing = k == 0;
        for ([_]@TypeOf(sandbox.backend){ .bwrap, .docker }) |b| {
            sandbox.backend = b;
            if (k == 0) w.print("{c}\n", .{t(tools.sandboxReady(&o))});
            if (k == 0) shown("missing", &o, d);
        }
    }
    sandbox.backend = .bwrap;
    sandbox.lock_why = "a line in the way.\nWhat to do about it";
    for (0..3) |k| {
        if (k == 2) sandbox.lock_why = "another";
        w.print("{c}\n", .{t(tools.sandboxReady(&o))});
        shown("not locked", &o, d);
    }
    sandbox.lock_why = "";
    w.print("{c}\n", .{t(tools.sandboxReady(&o))});
    shown("off", &o, d);
    sandbox.on = true;
    const mem = std.heap.page_allocator.create(@typeInfo(@TypeOf(sandbox.hide_mem)).pointer.child) catch unreachable;
    sandbox.hide_mem = mem;
    sandbox.hide = &mem.paths;
    sandbox.hide_ids = &mem.ids;
    sandbox.hide_links = &mem.links;
    mem.ids[0] = .{ 0, 0 };
    mem.links[0] = 0;
    sandbox.hide[0] = "/nonexistent-awl";
    sandbox.hide_n = 1;
    w.print("{c}\n", .{t(tools.sandboxReady(&o))});
    shown("hidden path gone", &o, d);
    w.print("{c}\n", .{t(tools.outside("/nonexistent-awl/x", &o))});
    shown("outside, hidden", &o, d);
    sandbox.hide_n = 0;
}

/// Calls through `run` in a real sandbox.
fn live(d: []const u8) void {
    var o = Buf.init(1 << 20);
    var pb: [4096]u8 = undefined;
    var eb: [3][300]u8 = undefined;
    world(d);
    sys.envp = &.{ std.fmt.bufPrintZ(&eb[0], "HOME={s}/home", .{d}) catch unreachable, "PATH=/usr/bin:/bin", "LC_ALL=C", "AWL_SANDBOX_HIDE=hid" };
    for ([_][]const u8{ "home", "p/hid" }) |f| {
        var zb: [300]u8 = undefined;
        _ = linux.mkdirat(linux.AT.FDCWD, sys.z(&zb, std.fmt.bufPrint(&pb, "{s}/{s}", .{ d, f }) catch unreachable), 0o755);
    }
    sandbox.setup(std.fmt.bufPrint(&pb, "{s}/p", .{d}) catch unreachable);
    ui.quiet = false;
    ui.capture = &seen_b;
    const Step = struct { []const u8, []const u8, tools.Mode, ?*const fn () tools.Answer };
    for ([_]Step{
        .{ "bash", "{\"command\":\"echo hi; basename \\\"$PWD\\\"; cat AGENTS.md\"}", .auto, null },
        .{ "bash", "{\"command\":\"echo x >> AGENTS.md\"}", .auto, null },
        .{ "bash", "{\"command\":\"git --version >/dev/null; echo x >> AGENTS.md\"}", .auto, null },
        .{ "bash", "{\"command\":\"echo m > mise.toml; ls\"}", .auto, null },
        .{ "bash", "{\"command\":\"echo m > mise.toml; echo 'git x'\"}", .auto, null },
        .{ "write", "{\"path\":\"mise.toml\",\"content\":\"mine\"}", .auto, &yes },
        .{ "bash", "{\"command\":\"cat mise.toml; echo m > mise.toml\"}", .auto, null },
        .{ "bash", "{\"command\":\"echo a > made || echo refused\"}", .plan, &yes },
        .{ "bash", "{\"command\":\"echo a > made || echo refused\"}", .plan, null },
        .{ "bash", "{\"command\":\"true\",\"background\":true}", .plan, &yes },
        .{ "bash", "{\"command\":\"echo net\",\"network\":true}", .auto, &yes },
        .{ "bash", "{\"command\":\"echo net\",\"network\":true}", .full, null },
        .{ "bash", "{\"command\":\"echo net\",\"network\":true}", .auto, null },
        .{ "bash", "{\"command\":\"echo hid; cat hid/f; false\"}", .ask, &prefix },
        .{ "bash", "{\"command\":\"echo one\"}", .ask, &prefix },
        .{ "bash", "{\"command\":\"echo again\"}", .ask, &no },
        .{ "bash", "{\"command\":\"echo again; true\"}", .ask, &no },
        .{ "bash", "{\"command\":\"echo cut\\u0000 here\"}", .ask, &no },
        .{ "bash", "{\"command\":\"echo two; echo b > made; rm a.txt\"}", .edits, &always },
        .{ "read", "{\"path\":\"made\"}", .auto, null },
        .{ "bash", "{\"command\":\"echo c > made\"}", .auto, null },
        .{ "write", "{\"path\":\"made\",\"content\":\"d\\n\"}", .auto, null },
        .{ "bash", "{\"command\":\"cat made\"}", .auto, null },
        .{ "read", "{\"path\":\"made\"}", .auto, null },
        .{ "bash", "{\"command\":\"sleep 1; echo e >> made\"}", .auto, &cancel },
        .{ "bash", "{\"command\":\"printf cancelled\"}", .ask, &cancel },
    }, 0..) |s, i| {
        tools.mode = s[2];
        tools.ask = s[3];
        undo.changes_on = i >= 18;
        ui.oneshot = i % 2 == 1;
        w.print("{s} {s} {s}\n", .{ s[0], s[1], @tagName(s[2]) });
        const done = tools.run(s[0], s[1], &o);
        if (done) |r| w.print("{c} {s} own {d} said {d}\n", .{ t(r.ok), r.summary[0..r.summary_n], tools.own_at, tools.said_to.? }) else |_| w.add("cancel\n");
        shown("call", &o, d);
        if (i == 22) { // the user's editor
            const fd = sys.open("made", .{ .ACCMODE = .WRONLY, .TRUNC = true }, 0o644) catch unreachable;
            sys.writeAll(fd, "longer\n") catch {};
            sys.close(fd);
        }
    }
    tools.jobs[31].pid = linux.getpid();
    for ([_]@TypeOf(sandbox.ended){ .restarted, .replaced, .terminal, .no }) |e| {
        sandbox.ended = e;
        w.print("{c}\n", .{t(tools.sandboxReady(&o))});
        shown(@tagName(e), &o, d);
    }
    tools.jobs[31].pid = 0;
    tools.killJobs();
    sandbox.stop();
    sandbox.backend = .docker;
    @import("docker.zig").cli = "/bin/false";
    for (0..2) |_| {
        w.print("{c}\n", .{t(tools.sandboxReady(&o))});
        shown("does not start", &o, d);
    }
    w.print("{s}|{s}\n", .{ tools.ask_command, tools.ask_why });
}

fn schemas() void {
    var o = Buf.init(1 << 20);
    for (0..32) |k| {
        @import("plan.zig").on = k & 1 != 0;
        tools.subagent = k & 2 != 0;
        @import("agy.zig").path = if (k & 4 != 0) "/usr/bin/agy" else "";
        @import("quota.zig").gcp = if (k & 8 != 0) .{ .project = "p" } else null;
        sandbox.no_net = k & 24 == 24;
        tools.advisor.model = if (k & 16 != 0) "m" else null;
        tools.advisor.max = k % 7;
        o.reset();
        tools.schema(&o);
        w.print("{s}\n", .{o.items()});
    }
    tools.subagent = false;
    tools.advisor = .{};
    const long = "m" ** 257;
    for ([_]bool{ false, true }) |cmd| {
        for ([_][]const u8{ "", "on", "m-2", "off", "", "on", long[0..256], long, "off", "m-3", "" }, 0..) |arg, i| {
            if (i == 2 and !cmd) tools.advisor.model = "first";
            if (i == 2 and cmd) tools.advisor = .{ .cmd = "ask it", .max = 2, .used = 5 };
            if (i == 7) tools.advisor.server.url = "http://h/v1";
            if (i > 2) tools.advisor.used += 1;
            o.reset();
            tools.advisorCommand(arg, &o);
            w.print("{s}\n", .{o.items()});
        }
        tools.advisor = .{};
    }
}

/// agent, advisor, agy, quota and an MCP tool: what is refused, asked and said, and stand-ins that answer.
fn others(d: []const u8) void {
    var o = Buf.init(1 << 20);
    var ab: [300]u8 = undefined;
    world(d);
    ui.quiet = false;
    ui.capture = &seen_b;
    sys.envp = &.{ "PATH=/usr/bin:/bin", "AWL_AGY_MODEL=m-1", "AWL_AGY_MODELS=m-2" };
    const script = std.fmt.bufPrintZ(&ab, "{s}/agy", .{d}) catch unreachable;
    const fd = sys.open(script, .{ .ACCMODE = .WRONLY, .CREAT = true }, 0o755) catch unreachable;
    sys.writeAll(fd, "#!/bin/sh\necho err >&2\nprintf '{\"conversation_id\":\"c-9\",\"status\":\"SUCCESS\",\"response\":\"%s\",\"num_turns\":2}\\n' \"$*\"\n") catch {};
    sys.close(fd);
    @import("agy.zig").path = script;
    @import("quota.zig").gcp = .{ .project = "p" };
    const mcp = @import("mcp.zig");
    mcp.tools[0] = .{ .server = 0, .name = "s__t", .orig = "t", .desc = "", .schema = "" };
    mcp.n_tools = 1;
    tools.advisor.model = "m";
    const Step = struct { []const u8, []const u8, tools.Mode, ?*const fn () tools.Answer };
    for ([_]Step{
        .{ "agent", "{\"stop\":3}", .auto, null },
        .{ "agent", "{\"prompt\":\"\"}", .auto, null },
        .{ "agent", "{\"prompt\":\"look\",\"session\":\"/nope\"}", .auto, null },
        .{ "agent", "{\"prompt\":3}", .auto, null },
        .{ "agent", "{\"prompt\":\"look\"}", .ask, &no },
        .{ "agent", "{\"prompt\":\"look\",\"background\":true}", .ask, &cancel },
        .{ "agent", "{\"prompt\":\"look\"}", .plan, &yes },
        .{ "agent", "{\"prompt\":\"look\"}", .edits, null },
        .{ "advisor", "{\"question\":\" \\n\"}", .auto, null },
        .{ "advisor", "{\"question\":\"why\",\"session\":\"/nope\"}", .auto, null },
        .{ "advisor", "{\"question\":\"why\",\"files\":3}", .auto, null },
        .{ "advisor", "{\"question\":\"why\",\"files\":[\"a.txt\",\"none\"]}", .auto, null },
        .{ "advisor", "{\"question\":\"why\",\"session\":\"/nope\"}", .auto, null },
        .{ "advisor", "{\"question\":\"why\"}", .ask, null },
        .{ "advisor", "{\"question\":\"why\"}", .ask, null },
        .{ "agy", "{\"prompt\":\" \"}", .auto, null },
        .{ "agy", "{\"prompt\":\"do\",\"conversation\":\"a b\"}", .auto, null },
        .{ "agy", "{\"prompt\":\"do\",\"model\":\"-x\"}", .auto, null },
        .{ "agy", "{\"prompt\":\"do\",\"model\":\"m-3\"}", .auto, null },
        .{ "agy", "{\"prompt\":\"do\",\"model\":\" m-2 \",\"conversation\":\"c-1\"}", .ask, &no },
        .{ "agy", "{\"prompt\":\"do\",\"model\":\" m-2 \",\"conversation\":\"c-1\"}", .ask, &yes },
        .{ "agy", "{\"prompt\":\"-do\",\"conversation\":\"\",\"model\":\"\"}", .plan, &yes },
        .{ "agy", "{\"model\":\"m-2\"}", .auto, null },
        .{ "quota", "{\"window\":\"1h\"}", .auto, null },
        .{ "quota", "{\"window\":1}", .auto, null },
        .{ "s__t", "{\"path\":\"x\",\"file\":1}", .auto, null },
        .{ "s__t", "{\"a\":1}", .plan, &no },
        .{ "s__t", "{\"a\":1}", .edits, &cancel },
        .{ "s__u", "{\"a\":1}", .full, null },
    }, 0..) |s, i| {
        tools.mode = s[2];
        tools.ask = s[3];
        tools.advisor.off = i == 14;
        if (i == 11) tools.advisor.cmd = "cat; echo advice; echo; echo";
        if (i == 12) tools.advisor.cmd = "echo half; echo why it failed >&2; echo >&2; exit 3";
        if (i == 13) tools.advisor.max = 2;
        w.print("{s} {s} {s}\n", .{ s[0], s[1], @tagName(s[2]) });
        const done = tools.run(s[0], s[1], &o);
        if (done) |r| w.print("{c} {s} own {d}\n", .{ t(r.ok), r.summary[0..r.summary_n], tools.own_at }) else |_| w.add("cancel\n");
        shown("call", &o, d);
    }
    var big = Buf.init(1 << 20);
    big.add("{\"prompt\":\"");
    for (0..100 << 10) |_| big.add("xy");
    big.add("\"}");
    tools.mode = .auto;
    _ = tools.run("agy", big.items(), &o) catch unreachable;
    seen_b.reset();
    shown("too long", &o, d);
}

pub fn main(init: std.process.Init.Minimal) void {
    const v = init.args.vector;
    const what = std.mem.span(v[1]);
    if (std.mem.eql(u8, what, "pure")) pure();
    if (std.mem.eql(u8, what, "decide")) decide(std.mem.span(v[2]));
    if (std.mem.eql(u8, what, "calls")) calls(std.mem.span(v[2]));
    if (std.mem.eql(u8, what, "files")) filesOut(std.mem.span(v[2]));
    if (std.mem.eql(u8, what, "notes")) notesOut(std.mem.span(v[2]));
    if (std.mem.eql(u8, what, "live")) live(std.mem.span(v[2]));
    if (std.mem.eql(u8, what, "others")) others(std.mem.span(v[2]));
    if (std.mem.eql(u8, what, "schema")) schemas();
    if (std.mem.eql(u8, what, "fetch")) fetchOut() catch unreachable;
    sys.writeAll(1, w.items()) catch {};
}
