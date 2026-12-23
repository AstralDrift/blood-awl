// Reference output for src/mcp_diff_tests.blood ("zig 0.16: ..."), from the Zig code itself. Not part
// of any build. To run it, put it beside a copy of the Zig sources whose private names in mcp.zig are
// made `pub`, and those of sandbox.zig (nothing else changes):
//     mkdir /tmp/ref && cp src/*.zig scripts/zigref-mcp.zig /tmp/ref && cd /tmp/ref
//     sed -i -E 's/^(noinline )?(fn|const|var) /pub \1\2 /' mcp.zig sandbox.zig
//     printf 'pub const version = "0.0.0";\npub const commit = "x";\npub const no_skills = false;\npub const no_todo = false;\n' > opts.zig
//     zig build-exe --cache-dir c --dep build_options -Mroot=zigref-mcp.zig -Mbuild_options=opts.zig
//     ./root pure > pure.txt; ./root config > config.txt
//     (and once more with -O ReleaseSmall, whose arithmetic wraps, for `extreme`; the others print the same)
//     mkdir DIR; ./root extreme DIR > extreme.txt; ./root live DIR > live.txt; ./root stubborn DIR > stubborn.txt; ./root huge DIR > huge.txt; ./root said DIR > said.txt
//     sh links.sh DIR2; ./root links DIR2 > links.txt     (links.sh: LINKS_SH of the tests file, as a file)
// DIR and DIR2 are new and not under /tmp (/var/tmp/x). `pure`, `config`: the test pins the length and
// the FNV-1a (64 bit); the others: the test holds the text. DIR is written @D, the run's folder @T,
// the pid @P, awl's version @V.
// Change both sides together.
const std = @import("std");
const linux = std.os.linux;
const sys = @import("sys.zig");
const mcp = @import("mcp.zig");
const sandbox = @import("sandbox.zig");
const redact = @import("redact.zig");
const Buf = @import("buf.zig").Buf;

var w = Buf.init(1 << 28);
var x: u64 = 7;
fn rnd() u64 {
    x = x *% 6364136223846793005 +% 1442695040888963407;
    return x >> 33;
}
var gb: [1 << 17]u8 = undefined;
fn glue(max: u64, frags: []const []const u8) []const u8 {
    var k: usize = 0;
    for (0..rnd() % (max + 1)) |_| {
        const f = frags[rnd() % frags.len];
        @memcpy(gb[k..][0..f.len], f);
        k += f.len;
    }
    return gb[0..k];
}

const toks = [_][]const u8{ "a", "B7", "-", "_", ".", "/", " ", "\n", "\x1b[2J", "\xc2\x9b", "\xc2", "\x7f", "é", "\"", "\\", "\x00", "zz", "=" };
const b64s = [_][]const u8{ "Zm9v", "YmFy", "A", "+/", "=", "\n", "\r", "z9", "!", "QUJD" };
const vars = [_][]const u8{ "AWL_X", "AWL", "PYTHONPATH", "PYTHON", "PYTHO", "NODE_PATH", "NODE_PATHX", "npm_config_a", "NPM_CONFIG_", "UV_", "UV", "PIP_X", "LD_X", "LDX", "PERL5DB", "PERLLIB", "ENV", "ENVY", "BASH_FUNC_x%%", "GIT_DIR", "GITX", "LUA_PATH_5", "R_LIBS_USER", "JULIA_X", "GOPATH", "GOPATHS", "HOME", "A", "B", "C", "TOKEN", "PATH" };
const vals = [_][]const u8{ "/usr/lib", ":", "/tmp/x", "@", "~/y", "plain", "/opt", "=", "", "/tmp" };
const parts = [_][]const u8{
    "{\"type\":\"text\",\"text\":\"one\"}",                                           "{\"type\":\"text\",\"text\":\"tw\\u00e9\\n\\\"\"}",      "{\"type\":\"text\"}",
    "{\"type\":\"text\",\"text\":7}",                                                 "{\"text\":\"no type\"}",                                   "{\"type\":\"image\",\"data\":\"iVBORw0KGgoAAAAN\"}",
    "{\"type\":\"image\",\"data\":\"Zm9v\"}",                                         "{\"type\":\"image\",\"data\":\"!\"}",                      "{\"type\":\"image\"}",
    "{\"type\":\"resource\",\"resource\":{\"uri\":\"u:1\"}}",                         "{\"type\":\"resource\",\"resource\":{\"text\":\"rt\"}}", "{\"type\":\"resource\"}",
    "{\"type\":\"resource_link\",\"uri\":\"https://l\"}",                             "{\"type\":\"resource_link\"}",                             "{\"type\":\"a very long kind of content, more than forty bytes of it\"}",
    "[1]",                                                                              "null",                                                       "\"s\"",
};
const tails = [_][]const u8{ "", ",\"isError\":true", ",\"isError\":false", ",\"isError\":\"true\"", ",\"structuredContent\":{\"a\":[1, 2]}", ",\"content\":[]", ",\"content\":5", ",\"x\"" };

fn pure() !void {
    sandbox.enforce = false;
    for (0..3000) |_| {
        var nb: [200]u8 = undefined;
        const o = glue(40, &toks);
        const valid = mcp.validName(o);
        w.print("E {s}\n", .{mcp.exposed(&nb, "srv-1", o[0..@min(o.len, 128)])});
        var cb: [1024]u8 = undefined;
        const t = glue(12, &toks);
        @memcpy(cb[0..t.len], t);
        mcp.clean(cb[0..t.len]);
        w.print("C {s}\n", .{cb[0..t.len]});
        const src = glue(9, &b64s);
        const cap = rnd() % 24;
        if (mcp.unbase64(cb[0..cap], src)) |r| w.print("U {s}\n", .{r}) else w.add("U -\n");
        w.print("N {d}\n", .{@intFromBool(valid)});
    }
    // the environment of a server
    for (0..3000) |_| {
        var eb: [24][300:0]u8 = undefined;
        var ep: [24][*:0]const u8 = undefined;
        const n = rnd() % 12;
        const m = rnd() % 5;
        for (0..n + m) |k| {
            const name = vars[rnd() % vars.len];
            const v = glue(4, &vals);
            const e = if (rnd() % 16 == 0) try std.fmt.bufPrintZ(&eb[k], "{s}", .{name}) else try std.fmt.bufPrintZ(&eb[k], "{s}={s}", .{ name, v });
            ep[k] = e.ptr;
        }
        sys.envp = ep[0..n];
        sandbox.enforce = rnd() % 2 == 0;
        var buf: [16]?[*:0]const u8 = undefined;
        const got = mcp.envFor(ep[n .. n + m], buf[0 .. 2 + rnd() % 14]);
        w.add("V");
        var i: usize = 0;
        while (got[i]) |e| : (i += 1) w.print(" [{s}]", .{e});
        w.add("\n");
    }
    sandbox.enforce = false;
    // tools and their request entries
    for (0..200) |_| {
        mcp.forget();
        for (0..3) |i| mcp.servers[i] = .{ .name = ([_][]const u8{ "s", "t-1", "u_" })[i] };
        mcp.n_servers = 3;
        for (0..rnd() % 30) |_| {
            const si = rnd() % 3;
            var ob: [2048]u8 = undefined;
            const o = glue(3, &toks);
            @memcpy(ob[0..o.len], o);
            const orig = ob[0..o.len];
            var db: [16384]u8 = undefined;
            const d = glue(if (rnd() % 4 == 0) 2000 else 9, &toks);
            const dn = @min(d.len, db.len);
            @memcpy(db[0..dn], d[0..dn]);
            const sch = ([_][]const u8{ "", "{}", "[1]", "{\"type\":\"object\"}", "null" })[rnd() % 5];
            mcp.addTool(mcp.arena(), &mcp.servers[si], si, orig, db[0..dn], sch);
        }
        mcp.schema(&w);
        w.print("\nT {d} {d}\n{s}", .{ mcp.count(), mcp.schema_bytes, mcp.notes.items() });
        for (mcp.servers[0..3]) |s| w.print("{d}+{d} ", .{ s.n_tools, s.left });
    }
    // results
    redact.on = true;
    const img = @import("image.zig");
    for (0..3000) |i| {
        img.vision = i % 5 != 0;
        var rb = Buf.init(1 << 16);
        defer rb.free();
        rb.add("{\"content\":[");
        for (0..rnd() % 5) |k| {
            if (k > 0) rb.byte(',');
            rb.add(parts[rnd() % parts.len]);
        }
        rb.add("]");
        rb.add(tails[rnd() % tails.len]);
        rb.add("}");
        if (rnd() % 50 == 0) rb.truncate(rnd() % rb.len);
        const ok = mcp.render(mcp.scratchAlloc(), "s__t", rb.items(), &w);
        w.print("\nR {d}\n", .{@intFromBool(ok)});
        if (i % 40 == 0) img.dropSeen();
    }
}

// ---- texts ----
var subst: [4][2][]const u8 = undefined;
var n_subst: usize = 0;
fn flush() !void {
    // the names of this run
    var pid_b: [40]u8 = undefined;
    const pid = try std.fmt.bufPrint(&pid_b, "awl {d} started", .{linux.getpid()});
    const s = w.items();
    var out = Buf.init(1 << 28);
    var i: usize = 0;
    subst[n_subst] = .{ "\"version\":\"" ++ @import("build_options").version ++ "\"", "\"version\":\"@V\"" };
    n_subst += 1;
    outer: while (i < s.len) {
        for (subst[0..n_subst]) |r| if (r[0].len > 0 and std.mem.startsWith(u8, s[i..], r[0])) {
            out.add(r[1]);
            i += r[0].len;
            continue :outer;
        };
        if (std.mem.startsWith(u8, s[i..], pid)) {
            out.add("awl @P started");
            i += pid.len;
            continue;
        }
        if (std.mem.startsWith(u8, s[i..], "/mcp-tmp-")) {
            i += 9;
            while (i < s.len and (std.ascii.isHex(s[i]) or s[i] == '-')) i += 1;
            out.add("/@T");
            continue;
        }
        out.byte(s[i]);
        i += 1;
    }
    try sys.writeAll(1, out.items());
}
fn dump(title: []const u8) void {
    w.print("== {s}\n{s}", .{ title, mcp.notes.items() });
    for (mcp.servers[0..mcp.n_servers]) |*s| {
        w.print("{s} {s} [{s}] {s} {s}\n", .{ s.name, @tagName(s.state), s.why, s.path, s.cwd });
        if (s.state != .off) continue;
        w.add("  argv");
        var i: usize = 0;
        while (s.argv[i]) |a| : (i += 1) w.print(" <{s}>", .{a});
        w.add("\n  env");
        for (s.env) |e| w.print(" <{s}>", .{e});
        w.add("\n");
    }
    mcp.info(&w);
    w.add("\n");
}

const configs = [_][]const u8{
    "",
    "{}",
    "[]",
    " {\"mcpServers\":null}",
    "{\"mcpServers\":{}}",
    "{\"mcpServers\":{\"a\":1,\"b\":{},\"c\":{\"command\":5},\"d\":{\"command\":\"sh\",\"type\":\"http\"},\"e\":{\"command\":\"sh\",\"type\":null},\"f\":{\"command\":\"sh\",\"url\":\"x\"},\"g\":{\"command\":\"sh\",\"disabled\":\"true\"},\"h\":{\"command\":\"sh\",\"disabled\":false},\"i\":{\"url\":1}}}",
    "{\"mcpServers\":{\"a\":{\"command\":\"sh\",\"env\":[]},\"b\":{\"command\":\"sh\",\"env\":{\"\":\"x\"}},\"c\":{\"command\":\"sh\",\"env\":{\"A=B\":\"x\"}},\"d\":{\"command\":\"sh\",\"env\":{\"PATH\":1}},\"e\":{\"command\":\"sh\",\"env\":{\"PATH\":\"\"}},\"f\":{\"command\":\"/bin/sh\",\"env\":{\"PATH\":\"/tmp/q:rel::/usr/bin\",\"TMP\":\"/t\",\"XDG_CACHE_HOME\":\"\"}},\"g\":{\"command\":\"sh\",\"env\":null}}}",
    "{\"mcpServers\":{\"a\":{\"command\":\"sh\",\"args\":[]},\"b\":{\"command\":\"sh\",\"args\":[1]},\"c\":{\"command\":\"sh\",\"args\":\"x\"},\"d\":{\"command\":\"sh\",\"args\":[\"a b\",\"\",\"\\u00e9\\n\",\"cut\\u0000here\"]},\"e\":{\"command\":\"sh\",\"args\":[[\"x\"]]},\"f\":{\"command\":\"sh\",\"env\":{\"A\":\"cut\\u0000LD_PRELOAD=/x\",\"B\\u0000C\":\"v\"}}}}",
    "{\"mcpServers\":{\"a\":{\"command\":\"\"},\"b\":{\"command\":\"/\"},\"c\":{\"command\":\"/bin\"},\"d\":{\"command\":\"bin/sh\"},\"e\":{\"command\":\"/nonexistent/x\"},\"f\":{\"command\":\"/tmp/x\"},\"g\":{\"command\":\"..\"},\"h\":{\"command\":\"/bin/../bin/sh\"}}}",
    "{\"mcpServers\":{\"aaaaaaaaaabbbbbbbbbbccccccccccdd\":{\"command\":\"sh\"},\"aaaaaaaaaabbbbbbbbbbccccccccccddd\":{\"command\":\"sh\"},\"\":{\"command\":\"sh\"},\"a.b\":{\"command\":\"sh\"},\"same\":{\"command\":\"sh\"},\"same\":{\"command\":\"/bin/sh\"},\"\\u0061\\u002db\":{\"command\":\"sh\",\"command\":\"no\"}}}",
    "{\"mcpServers\":{\"a\":{\"command\":\"sh\"},\"b\":{\"command\":\"sh\"},}}",
    "{\"mcpServers\":{\"a\":{\"command\":\"sh\"} \"b\":{\"command\":\"sh\"}}}",
    "{\"mcpServers\":{\"a\":{\"command\":\"sh\"}",
    "{\"x\":1,\"mcpServers\":{\"a\":{\"command\":\"sh\"}},\"mcpServers\":{\"b\":{\"command\":\"sh\"}}} trailing",
};
fn config() !void {
    const e = [_][*:0]const u8{ "PATH=/tmp/x:/bin:rel::/usr/bin/", "XDG_STATE_HOME=/st" };
    for ([_]bool{ false, true }) |on| for (configs, 0..) |c, i| {
        sys.envp = &e;
        mcp.forget();
        sandbox.enforce = on;
        mcp.parse(mcp.arena(), "/etc/awl/c.json", c);
        var tb: [32]u8 = undefined;
        dump(try std.fmt.bufPrint(&tb, "{d} {d}", .{ @intFromBool(on), i }));
    };
    // no PATH, no session folder; then more servers than there is room for
    const none = [_][*:0]const u8{"X=1"};
    sys.envp = &none;
    sandbox.enforce = false;
    mcp.forget();
    mcp.parse(mcp.arena(), "c.json", "{\"mcpServers\":{\"a\":{\"command\":\"sh\"}}}");
    dump("bare");
    mcp.forget();
    var big = Buf.init(1 << 16);
    big.add("{\"mcpServers\":{");
    for (0..18) |i| big.print("{s}\"s{d}\":{{\"command\":\"no-such\"}}", .{ if (i == 0) "" else ",", i });
    big.add("}}");
    mcp.parse(mcp.arena(), "c.json", big.items());
    mcp.project_ignored = true;
    dump("eighteen");
    mcp.off_why = "AWL_MCP=off";
    dump("off");
}

fn why(t: []const u8, r: ?[]const u8) void {
    w.print("{s}: {s}\n", .{ t, r orelse "(fine)" });
}
var kb: [1 << 16]u8 = undefined;
var kn: usize = 0;
fn at(d: []const u8, sub: []const u8) []const u8 {
    const r = std.fmt.bufPrint(kb[kn..], "{s}{s}", .{ d, sub }) catch unreachable;
    kn += r.len;
    return r;
}
fn file(t: []const u8, p: []const u8) void {
    var b: [8192]u8 = undefined;
    w.print("{s}:\n{s}", .{ t, sys.readFile(p, &b) catch "(none)\n" });
}
fn links(d: []const u8) !void {
    subst[0] = .{ d, "@D" };
    n_subst = 1;
    var eb: [2][256:0]u8 = undefined;
    const e = [_][*:0]const u8{ (try std.fmt.bufPrintZ(&eb[0], "XDG_STATE_HOME={s}/st", .{d})).ptr, (try std.fmt.bufPrintZ(&eb[1], "XDG_RUNTIME_DIR={s}/run", .{d})).ptr };
    sys.envp = &e;
    sandbox.enforce = true;
    // a link in a folder that is not root's is refused; a real path, root's own links are not
    why("real", mcp.links(at(d, "/real/f"), false, "WHAT"));
    why("mine", mcp.links(at(d, "/mine/ln/f"), false, "WHAT"));
    why("leaf", mcp.links(at(d, "/mine/ln"), false, "WHAT"));
    why("gone", mcp.links(at(d, "/none/ln"), false, "WHAT"));
    // recorded only where commands can write (/tmp)
    const tl = at("/tmp/awl-mcp-ln-", std.fs.path.basename(d));
    subst[1] = .{ tl, "@L" };
    n_subst = 2;
    _ = mcp.links(at(d, "/mine/ln"), true, "");
    file("not recorded", at(d, "/st/awl/sessions/mcp-links"));
    try sys.writeAll(try sys.open(at(d, "/st/awl/sessions/mcp-links"), .{ .ACCMODE = .WRONLY, .CREAT = true, .TRUNC = true, .CLOEXEC = true }, 0o600), "/no/such/folder/ln\t/x\nno tab\n/etc/x\t/y\n");
    _ = mcp.links(at(tl, "/ln/f"), true, "");
    file("recorded", at(d, "/st/awl/sessions/mcp-links"));
    file("and at run", at(d, "/run/awl-mcp-links"));
    _ = mcp.links(at(tl, "/ln/f"), true, "");
    file("once", at(d, "/st/awl/sessions/mcp-links"));
    why("as it was", mcp.linksChanged(&.{ "", at(tl, "/ln/f") }));
    var z1: [300]u8 = undefined;
    _ = linux.unlinkat(linux.AT.FDCWD, sys.z(&z1, at(tl, "/ln")), 0);
    why("removed", mcp.linksChanged(&.{ "/x", at(tl, "/ln/f") }));
    why("another path", mcp.linksChanged(&.{ "/x", at(tl, "/lnx") }));
    _ = linux.symlink("/usr", sys.z(&z1, at(tl, "/ln")));
    why("elsewhere", mcp.linksChanged(&.{at(tl, "/ln")}));
    why("start", null);
    mcp.forget();
    mcp.servers[0] = .{ .name = "a" };
    mcp.servers[1] = .{ .name = "b", .state = .failed, .why = "before" };
    mcp.n_servers = 2;
    var eb2: [300:0]u8 = undefined;
    const e2 = [_][*:0]const u8{ e[0], e[1], (try std.fmt.bufPrintZ(&eb2, "AWL_MCP={s}/ln/c.json", .{tl})).ptr };
    sys.envp = &e2;
    mcp.start();
    for (mcp.servers[0..2]) |*s| w.print("{s} {s} {s}\n", .{ s.name, @tagName(s.state), s.why });
    w.add(mcp.notes.items());
    // too big to read whole
    const f = try sys.open(at(d, "/run/awl-mcp-links"), .{ .ACCMODE = .WRONLY, .CLOEXEC = true }, 0);
    _ = linux.ftruncate(f, 1 << 20);
    why("a full one", mcp.linksChanged(&.{"/x"}));
    _ = linux.ftruncate(f, (1 << 20) + 1);
    why("past it", mcp.linksChanged(&.{"/x"}));
    // the session folder
    sys.envp = &e;
    const st = at(d, "/st/awl/sessions");
    why("state", mcp.stateUnsafe());
    why("its tmp again", mcp.stateUnsafe());
    file("a dead run's", at(st, "/mcp-tmp-1999999999-a/sub/f"));
    file("not a pid's", at(st, "/mcp-tmp-x-a/f"));
    file("init's", at(st, "/mcp-tmp-1-a/f"));
    _ = linux.fchmodat(linux.AT.FDCWD, sys.z(&z1, at(st, "/mcp-cache")), 0o770);
    why("cache for the group", mcp.stateUnsafe());
    _ = linux.unlinkat(linux.AT.FDCWD, sys.z(&z1, at(st, "/mcp-cache")), linux.AT.REMOVEDIR);
    _ = linux.symlink("/usr", sys.z(&z1, at(st, "/mcp-cache")));
    why("cache a link", mcp.stateUnsafe());
    const e3 = [_][*:0]const u8{"XDG_STATE_HOME=/tmp/awl-mcp-none"};
    sys.envp = &e3;
    why("state in /tmp", mcp.stateUnsafe());
    // the config file
    mcp.forget();
    mcp.readFile("/no/such");
    mcp.readFile("/tmp");
    mcp.readFile(at(d, "/real"));
    mcp.readFile(at(d, "/real/big.json"));
    mcp.readFile(at(d, "/real/ok.json"));
    dump("files");
    mcp.forget();
    why("no net", null);
    sandbox.no_net = true;
    mcp.load("/");
    mcp.info(&w);
    sandbox.no_net = false;
    mcp.off_why = "";
    for ([_][*:0]const u8{ "AWL_MCP=off", "AWL_MCP=rel.json", "AWL_MCP=" }) |v| {
        const e4 = [_][*:0]const u8{ v, "HOME=/none" };
        sys.envp = &e4;
        mcp.load(at(d, "/real"));
        w.print("\n{s}: ", .{v});
        mcp.info(&w);
        w.print(" {s}", .{mcp.notes.items()});
        mcp.off_why = "";
        mcp.notes.reset();
    }
    // AWL_MCP's file is read and the user's is not; the user's own; the prompt files beside it
    for ([_]bool{ true, false }) |named| {
        mcp.forget();
        const e5 = [_][*:0]const u8{ (try std.fmt.bufPrintZ(&eb2, "AWL_MCP={s}{s}", .{ if (named) d else "", if (named) "/real/ok.json" else "" })).ptr, (try std.fmt.bufPrintZ(&eb[0], "HOME={s}/home", .{d})).ptr, "XDG_STATE_HOME=/st" };
        sys.envp = &e5;
        mcp.load("/");
        dump(if (named) "named" else "home");
    }
    sandbox.home = at(d, "/home");
    sandbox.root = at(d, "/real");
    why("prompt", mcp.replaceable(at(d, "/home/.config/awl/system.md")));
    why("prompt in the project", mcp.replaceable(at(d, "/real/system.md")));
    why("prompt in /tmp", mcp.replaceable("/tmp/system.md"));
    why("prompt behind a link", mcp.replaceable(at(d, "/mine/ln/system.md")));
    // the configs are hidden and locked, whether or not servers start
    const e6 = [_][*:0]const u8{ (try std.fmt.bufPrintZ(&eb2, "AWL_MCP={s}/mine/ln/ok.json", .{d})).ptr, (try std.fmt.bufPrintZ(&eb[0], "HOME={s}/home", .{d})).ptr };
    sys.envp = &e6;
    mcp.hide();
    for (sandbox.secrets_at[sandbox.secrets.len..]) |s| w.print("hidden {s}\n", .{s});
    why("locks", if (sandbox.lock_why.len > 0) sandbox.lock_why else null);
    sandbox.root = at(d, "/home");
    why("prompt, the home a project", mcp.replaceable(at(d, "/home/.config/awl/system.md")));
    why("another file of the home", mcp.replaceable(at(d, "/home/x")));
}

const H1 = "read l; echo '{\"jsonrpc\":\"2.0\",\"id\":1,\"result\":{}}'; read l; read l; ";
fn hs(comptime t: []const u8) []const u8 {
    return H1 ++ "echo '{\"jsonrpc\":\"2.0\",\"id\":2,\"result\":{\"tools\":[" ++ t ++ "]}}'\n";
}
const T = "{\"name\":\"t\",\"description\":\"d\",\"inputSchema\":{}}";
const servers = [_][2][]const u8{
    .{ "dead", "echo why >&2; exit 1" },
    .{ "killed", "kill -9 $$" },
    .{ "hang", "exec sleep 100" },
    .{ "flood", "trap '' PIPE; while :; do echo '{\"x\":1}'; done 2>/dev/null" },
    .{ "refuse", "read l; printf '{\"id\":1,\"error\":{\"message\":\"no \\\\u001b[31mkey\"}}\\n'; exec sleep 100" },
    .{ "raw", "read l; echo '{\"id\":1,\"error\":[1, 2]}'; exec sleep 100" },
    .{ "nolist", H1 ++ "echo '{\"id\":2,\"error\":{\"message\":\"none\"}}'; exec sleep 100" },
    .{ "badlist", H1 ++ "echo '{\"id\":2,\"result\":{\"tools\":5}}'; exec sleep 100" },
    .{ "empty", H1 ++ "echo '{\"id\":2,\"result\":{}}'; exec sleep 100" },
    .{ "pages", "read l; echo \"$l\" >&2; echo '{\"id\":1,\"result\":{}}'; read l; echo \"$l\" >&2; read l; echo \"$l\" >&2; echo '{\"id\":2,\"result\":{\"tools\":[" ++ T ++ "],\"nextCursor\":\"c 1\"}}'; read l; echo \"$l\" >&2; echo '{\"id\":9,\"method\":\"ping\"}'; read l; echo \"$l\" >&2; echo '{\"id\":3,\"result\":{\"tools\":[{\"name\":\"u.v\"},{\"name\":5},{\"name\":\"t\"}],\"nextCursor\":\"a\\\\b\"}}'; read l; echo \"$l\" >&2; read l; echo \"$l\" >&2; exec sleep 100" },
    .{ "ok", hs(T) ++ "read l; echo '{\"id\":3,\"error\":{\"message\":\"bad arg\"}}'; read l; echo '{\"id\":4}'; read l; echo '{\"id\":5,\"result\":{\"content\":[{\"type\":\"text\",\"text\":\"T='\"$TOKEN$AWL_K\"' '\"${TMPDIR#*sessions}\"'\"}]}}'; read l; exec sleep 100" },
    .{ "callflood", hs(T) ++ "read l; trap '' PIPE; while :; do echo '{\"x\":1}'; done 2>/dev/null" },
    .{ "cut", "read l; echo '{\"id\":1,\"result\":{}}'; read l; read l; echo '{\"id\":2,\"result\":{\"tools\":[" ++ T ++ "]}}'; exec sleep 100" },
};
fn esc(out: *Buf, s: []const u8) void {
    for (s) |c| switch (c) {
        '"' => out.add("\\\""),
        '\\' => out.add("\\\\"),
        '\n' => out.add("\\n"),
        else => out.byte(c),
    };
}
fn oneCall(name: []const u8, args: []const u8) void {
    var o = Buf.init(1 << 20);
    defer o.free();
    const i = mcp.tool(name) orelse return w.print("{s}: no such tool\n", .{name});
    const r = mcp.call(i, args, &o) catch {
        w.print("{s} cancelled: {s}\n", .{ name, o.items() });
        return;
    };
    w.print("{s} {d}: {s}\n", .{ name, @intFromBool(r), o.items() });
}
var said = Buf.init(1 << 16);
fn setUp(d: []const u8) !void {
    @import("ui.zig").capture = &said; // what ready() shows is not part of the text
    var set = linux.sigemptyset();
    linux.sigaddset(&set, .PIPE);
    _ = linux.sigprocmask(linux.SIG.BLOCK, &set, null);
    subst[0] = .{ d, "@D" };
    n_subst = 1;
    live_env = .{ "PATH=/usr/bin:/bin", "AWL_K=k", (try std.fmt.bufPrintZ(&live_b[0], "XDG_STATE_HOME={s}", .{d})).ptr, (try std.fmt.bufPrintZ(&live_b[1], "XDG_RUNTIME_DIR={s}", .{d})).ptr };
    sys.envp = &live_env;
}
var live_b: [2][256:0]u8 = undefined;
var live_env: [4][*:0]const u8 = undefined;
var sig: [2]i32 = undefined;
var info: [128]u8 = @splat(0);
fn live(d: []const u8) !void {
    try setUp(d);
    var c = Buf.init(1 << 16);
    c.add("{\"mcpServers\":{");
    for (servers, 0..) |s, i| {
        c.print("{s}\"{s}\":{{\"command\":\"sh\",\"env\":{{\"TOKEN\":\"tk\"}},\"args\":[\"-c\",\"", .{ if (i == 0) "" else ",", s[0] });
        esc(&c, s[1]);
        c.add("\"]}");
    }
    c.add("}}");
    mcp.parse(mcp.arena(), "/etc/c.json", c.items());
    mcp.start();
    mcp.timeout_ms = 900;
    mcp.ready();
    w.add(mcp.notes.items());
    mcp.info(&w);
    w.add("\n");
    mcp.schema(&w);
    w.add("\n");
    oneCall("pages__t", "[1]");
    oneCall("pages__t", "{\"a\":");
    oneCall("ok__t", "{}");
    oneCall("ok__t", " \n");
    oneCall("ok__t", "{}");
    mcp.timeout_ms = 200;
    oneCall("ok__t", "{}");
    oneCall("ok__t", "{}");
    oneCall("callflood__t", "{}");
    // Ctrl-C while the message is written: it stops the server; while its answer is awaited: it does not
    _ = linux.pipe2(&sig, .{ .CLOEXEC = true, .NONBLOCK = true });
    info[0] = 2;
    try sys.writeAll(sig[1], &info);
    sys.sigfd = sig[0];
    oneCall("pages__t", "{}");
    try sys.writeAll(sig[1], &info);
    const big = "{\"a\":\"" ++ "x" ** (1 << 18) ++ "\"}";
    oneCall("cut__t", big);
    sys.sigfd = -1;
    oneCall("cut__t", "{}");
    mcp.info(&w);
    w.add("\n");
    var ts = linux.timespec{ .sec = 0, .nsec = 300_000_000 };
    _ = linux.nanosleep(&ts, null);
    mcp.stop();
    file("pages log", at(d, "/awl/sessions/mcp-pages.log"));
    file("dead log", at(d, "/awl/sessions/mcp-dead.log"));
}
/// A server that ignores SIGTERM, and Ctrl-C while servers start: none is waited for.
fn stubborn(d: []const u8) !void {
    try setUp(d);
    mcp.parse(mcp.arena(), "/etc/c.json", "{\"mcpServers\":{\"stubborn\":{\"command\":\"sh\",\"args\":[\"-c\",\"trap '' TERM; while :; do sleep 0.05; done\"]}}}");
    mcp.start();
    mcp.timeout_ms = 200;
    mcp.ready();
    w.add(mcp.notes.items());
    mcp.stop();
    _ = linux.pipe2(&sig, .{ .CLOEXEC = true, .NONBLOCK = true });
    info[0] = 2;
    mcp.forget();
    mcp.parse(mcp.arena(), "/etc/c.json", "{\"mcpServers\":{\"one\":{\"command\":\"sleep\",\"args\":[\"100\"]},\"two\":{\"command\":\"sleep\",\"args\":[\"100\"]}}}");
    mcp.start();
    try sys.writeAll(sig[1], &info);
    sys.sigfd = sig[0];
    mcp.ready();
    w.add(mcp.notes.items());
    mcp.stop();
}

/// A line that never ends.
fn huge(d: []const u8) !void {
    try setUp(d);
    mcp.parse(mcp.arena(), "/etc/c.json", "{\"mcpServers\":{\"huge\":{\"command\":\"sh\",\"args\":[\"-c\",\"head -c 70000000 /dev/zero; exec sleep 100\"]}}}");
    mcp.start();
    mcp.ready();
    w.add(mcp.notes.items());
    mcp.stop();
}

/// Numbers no integer holds: in a server's replies, the config, the folder names, the time limit.
const extreme_sh = "read l; echo '{\"id\":99999999999999999999999999,\"result\":{}}'; echo '{\"id\":1e999,\"method\":\"ping\"}'; echo '{\"id\":-99999999999999999999,\"method\":\"x\"}'; read l; echo \"$l\" >&2; read l; echo \"$l\" >&2; echo '{\"id\":1,\"result\":{\"protocolVersion\":1e99999}}'; read l; read l; echo '{\"id\":2,\"result\":{\"tools\":[{\"name\":\"n\",\"inputSchema\":{\"maximum\":1e400,\"minimum\":-99999999999999999999}}],\"nextCursor\":184467440737095516160}}'; read l; echo '{\"id\":3,\"error\":{\"code\":-99999999999999999999999,\"message\":18446744073709551616}}'; read l; echo '{\"id\":4,\"result\":{\"content\":18446744073709551616,\"isError\":1e999,\"structuredContent\":-1e-999}}'; read l; sleep 0.3; echo '{\"id\":5,\"result\":{}}'; exec sleep 100";
const late_sh = "read l; echo '{\"id\":1,\"result\":{}}'; read l; read l; sleep 0.3; echo '{\"id\":2,\"result\":{}}'; exec sleep 100";
fn one(name: []const u8, script: []const u8) void {
    var c = Buf.init(1 << 16); // kept: names and texts point into it
    c.print("{{\"mcpServers\":{{\"{s}\":{{\"command\":\"sh\",\"disabled\":1e999,\"timeout\":99999999999999999999999,\"args\":[\"-c\",\"", .{name});
    esc(&c, script);
    c.add("\"]},\"n\":{\"command\":-1e999}}}");
    mcp.forget();
    mcp.parse(mcp.arena(), "/etc/c.json", c.items());
}
fn extreme(d: []const u8) !void {
    try setUp(d);
    const names = [_][]const u8{ "2147483647-a", "2147483648-a", "99999999999999999999-a", "-2147483649-a", "0-a", "+1999999999-a", "1_999_999_999-a", "-9-a" };
    var z1: [300]u8 = undefined;
    @import("session.zig").mkdirs(at(d, "/awl/sessions"));
    for (names) |n| _ = linux.mkdirat(linux.AT.FDCWD, sys.z(&z1, at(at(d, "/awl/sessions/mcp-tmp-"), n)), 0o700);
    mcp.timeout_ms = 4294967295000; // the most AWL_MCP_TIMEOUT gives
    one("x", extreme_sh);
    mcp.start();
    for (names) |n| w.print("{s} {d}\n", .{ n, @intFromBool(sys.exists(at(at(d, "/awl/sessions/mcp-tmp-"), n))) });
    mcp.ready();
    mcp.info(&w);
    mcp.schema(&w);
    w.print("\n{s}", .{mcp.notes.items()});
    oneCall("x__n", "{\"a\":1e999,\"b\":-99999999999999999999}");
    oneCall("x__n", "{}");
    mcp.timeout_ms = std.math.maxInt(u64); // the deadline wraps into the past
    oneCall("x__n", "{\"a\":18446744073709551616}");
    mcp.stop();
    file("x log", at(d, "/awl/sessions/mcp-x.log"));
    one("late", late_sh);
    mcp.start();
    mcp.ready();
    w.add(mcp.notes.items());
    mcp.stop();
}

pub fn main(init: std.process.Init.Minimal) !void {
    const v = init.args.vector;
    const mode = std.mem.span(v[1]);
    if (std.mem.eql(u8, mode, "pure")) {
        try pure();
        return sys.writeAll(1, w.items());
    }
    if (std.mem.eql(u8, mode, "config")) try config();
    if (std.mem.eql(u8, mode, "links")) try links(std.mem.span(v[2]));
    if (std.mem.eql(u8, mode, "live")) try live(std.mem.span(v[2]));
    if (std.mem.eql(u8, mode, "stubborn")) try stubborn(std.mem.span(v[2]));
    // what ready() showed on the terminal, of `stubborn` (the PENDING test at the end of the tests file)
    if (std.mem.eql(u8, mode, "said")) {
        try stubborn(std.mem.span(v[2]));
        w.reset();
        w.add(said.items());
    }
    if (std.mem.eql(u8, mode, "extreme")) try extreme(std.mem.span(v[2]));
    if (std.mem.eql(u8, mode, "huge")) try huge(std.mem.span(v[2]));
    try flush();
}
