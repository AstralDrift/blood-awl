// Reference output for src/tools_files_diff_tests.blood, from the Zig code itself. Not part of any
// build. To run it, put it beside a copy of the Zig sources whose private names are made `pub`:
//     mkdir DIR && cp src/*.zig scripts/zigref-tools_files.zig DIR && cd DIR
//     sed -i -E 's/^(    )?(fn|const|var) /\1pub \2 /; s/^    pub (const|var) /    \1 /' tools.zig sandbox.zig
//     printf 'pub const version = "0.0.0";\npub const commit = "x";\npub const no_skills = false;\npub const no_todo = false;\n' > opts.zig
//     zig build-exe -OReleaseSmall --cache-dir c --dep build_options -Mroot=zigref-tools_files.zig -Mbuild_options=opts.zig -femit-bin=ref
//     ./ref HOME_TREE/src/tools_files_diff_tests.blood > expected.txt
//     ./ref gen > out        (stdout: the whole text; stderr: its length and FNV-1a)
// The steps and what they mean: the header of that file.
const std = @import("std");
const linux = std.os.linux;
const sys = @import("sys.zig");
const tools = @import("tools.zig");
const sandbox = @import("sandbox.zig");
const redact = @import("redact.zig");
const ui = @import("ui.zig");
const Buf = @import("buf.zig").Buf;

var out: Buf = undefined;
var db: [96]u8 = undefined;
var d: []const u8 = "";

fn put(o: *Buf, s: []const u8, in: bool) void {
    const from = if (in) "@D" else d;
    const to = if (in) d else "@D";
    var i: usize = 0;
    while (i < s.len) {
        if (std.mem.startsWith(u8, s[i..], from)) {
            o.add(to);
            i += from.len;
        } else {
            o.byte(s[i]);
            i += 1;
        }
    }
}
fn shRun(cmd: []const u8) void {
    var c = Buf.init(1 << 16);
    defer c.free();
    c.add(cmd);
    c.byte(0);
    const p: [*:0]const u8 = @ptrCast(c.items().ptr);
    const pid = linux.fork();
    if (pid == 0) {
        const av = [_:null]?[*:0]const u8{ "/bin/sh", "-c", p };
        const ev = [_:null]?[*:0]const u8{ "PATH=/usr/bin:/bin", "LC_ALL=C" };
        _ = linux.execve("/bin/sh", &av, &ev);
        linux.exit_group(127);
    }
    var st: u32 = 0;
    _ = linux.wait4(@intCast(pid), &st, 0, null);
}
fn sh(cmd: []const u8) void {
    var c = Buf.init(1 << 16);
    defer c.free();
    c.print("cd {s} && ", .{d});
    put(&c, cmd, true);
    shRun(c.items());
}
fn show(cmd: []const u8) void {
    var cb: [2000]u8 = undefined;
    sh(std.fmt.bufPrint(&cb, "{{ {s}\n}} >@D.list 2>&1", .{cmd}) catch unreachable);
    var pb: [128]u8 = undefined;
    const p = std.fmt.bufPrint(&pb, "{s}.list", .{d}) catch unreachable;
    var rb: [1 << 16]u8 = undefined;
    put(&out, sys.readFile(p, &rb) catch unreachable, false);
    sh("rm -f @D.list");
}
fn reset() void {
    sandbox.enforce = false;
    sandbox.closed = false;
    sandbox.home = "";
    sandbox.root = "";
    sandbox.gitdir = "";
    sandbox.lock_why = "";
    sys.envp = &.{};
    sandbox.secrets_at[0] = "";
    var wb: [4400]u8 = undefined;
    _ = sandbox.findHidden(&wb);
    tools.guard_ok = false;
    tools.verdict = .{};
    sys.last_errno = .SUCCESS;
}
fn begin(name: []const u8) void {
    if (d.len > 0) sh("cd / && rm -rf @D");
    if (name.len == 0) return;
    d = std.fmt.bufPrint(&db, "/var/tmp/awl-tools-{d}-{s}", .{ linux.getpid(), name }) catch unreachable;
    var cb: [600]u8 = undefined;
    shRun(std.fmt.bufPrint(&cb, "umask 022; rm -rf {s}; mkdir -p {s}/p", .{ d, d }) catch unreachable);
    reset();
}
fn at(sub: []const u8) []const u8 {
    return std.fmt.allocPrint(std.heap.page_allocator, "{s}{s}", .{ d, sub }) catch unreachable;
}
fn field(o: *Buf, s: []const u8) []const u8 {
    const n0 = o.len;
    var i: usize = 0;
    while (i < s.len) : (i += 1) {
        if (s[i] == '\\') {
            i += 1;
            o.byte(switch (s[i]) {
                'n' => '\n',
                'r' => '\r',
                't' => '\t',
                '0' => 0,
                else => |c| c,
            });
        } else if (std.mem.startsWith(u8, s[i..], "@D")) {
            o.add(d);
            i += 1;
        } else o.byte(s[i]);
    }
    return o.items()[n0..];
}
fn visible(s: []const u8) void {
    var o = Buf.init(1 << 24);
    for (s) |c| if (c >= 0x80 or (c < 0x20 and c != '\n')) o.print("<{x:0>2}>", .{c}) else o.byte(c);
    sys.writeAll(1, o.items()) catch {};
}
const tree_cmd =
    \\find . -mindepth 1 -printf '%P|%y|%m|%l\n' | sort; find . -type f -size -2 -print | sort | while IFS= read -r f; do echo "[$f]"; cat "$f"; done
;

pub fn main(init: std.process.Init.Minimal) !void {
    out = Buf.init(1 << 26);
    ui.quiet = true;
    ui.oneshot = true;
    const file = std.mem.span(init.args.vector[1]);
    if (std.mem.eql(u8, file, "gen")) return gen();
    var src = Buf.init(1 << 22);
    const fd = try sys.open(file, .{ .CLOEXEC = true }, 0);
    const got = try sys.read(fd, src.extend(1 << 21));
    const all = src.items()[0..got];
    const s0 = std.mem.indexOf(u8, all, "scenarios: str = r##\"\n").? + "scenarios: str = r##\"\n".len;
    const text = all[s0..std.mem.indexOfPos(u8, all, s0, "\n\"##").?];
    var lines = std.mem.splitScalar(u8, text, '\n');
    while (lines.next()) |l| {
        const k = std.mem.indexOfScalar(u8, l, ' ') orelse l.len;
        const op = l[0..k];
        const arg = if (k < l.len) l[k + 1 ..] else "";
        var o = Buf.init(1 << 20);
        defer o.free();
        var fb = Buf.init(1 << 20);
        defer fb.free();
        var f: [40][]const u8 = undefined;
        var nf: usize = 0;
        var from: usize = 0;
        var i: usize = 0;
        while (i <= arg.len) : (i += 1) {
            if (i < arg.len and arg[i] == '\\') {
                i += 1;
                continue;
            }
            if (i == arg.len or arg[i] == '|') {
                f[nf] = field(&fb, arg[from..i]);
                nf += 1;
                from = i + 1;
            }
        }
        const eq = std.mem.eql;
        tools.verdict = .{};
        var r: bool = undefined;
        if (eq(u8, op, "==")) {
            begin(arg);
            out.print("== {s}\n", .{arg});
            continue;
        } else if (eq(u8, op, "sh")) {
            sh(arg);
            continue;
        } else if (eq(u8, op, "on") or eq(u8, op, "closed")) {
            sandbox.enforce = true;
            sandbox.root = at("/p");
            sandbox.gitdir = at("/p/.git");
            if (eq(u8, op, "closed")) {
                sandbox.closed = true;
                sandbox.home = at("");
                sandbox.secrets_at[0] = at("/.ssh");
            }
            continue;
        } else if (eq(u8, op, "ok") or eq(u8, op, "no")) {
            tools.guard_ok = eq(u8, op, "ok");
            continue;
        } else if (eq(u8, op, "hide")) {
            sandbox.root = at("/p");
            const e = std.fmt.allocPrintSentinel(std.heap.page_allocator, "AWL_SANDBOX_HIDE={s}", .{arg}, 0) catch unreachable;
            const list = std.heap.page_allocator.alloc([*:0]const u8, 1) catch unreachable;
            list[0] = e;
            sys.envp = list;
            var wb: [4400]u8 = undefined;
            if (sandbox.findHidden(&wb)) |why| out.print("hide: {s}\n", .{why});
            continue;
        } else if (eq(u8, op, "lock")) {
            sandbox.lock_why = std.heap.page_allocator.dupe(u8, f[0]) catch unreachable;
            continue;
        } else if (eq(u8, op, "tree")) {
            show(tree_cmd);
            continue;
        } else if (eq(u8, op, "w")) {
            r = tools.write(f[0], f[1..nf], &o);
        } else if (eq(u8, op, "r")) {
            r = try tools.read(f[0], try std.fmt.parseInt(usize, f[1], 10), if (eq(u8, f[2], "-")) null else try std.fmt.parseInt(usize, f[2], 10), &o, true);
        } else if (eq(u8, op, "e")) {
            var ps: [20]tools.Pair = undefined;
            for (0..nf / 2) |j| ps[j] = .{ .old = f[1 + 2 * j], .new = f[2 + 2 * j] };
            r = tools.editFile(f[0], ps[0 .. nf / 2], &o);
        } else if (eq(u8, op, "a")) {
            r = tools.replaceAll(f[0], f[1], f[2], &o);
        } else if (eq(u8, op, "d")) {
            r = tools.preview(f[0], &.{.{ .old = f[1], .new = f[2] }}, false, &o);
        } else if (eq(u8, op, "h")) {
            r = tools.pathHint(&o, f[0]);
        } else if (eq(u8, op, "g")) {
            r = tools.isGuarded(f[0]);
        } else if (eq(u8, op, "m")) {
            o.add("x\n");
            o.add(f[0]);
            tools.missingHints(&o, 2);
            r = true;
        } else if (eq(u8, op, "t")) {
            const S = struct { text: struct { v: []const u8 }, status: struct { v: []const u8 } };
            var it: [20]S = undefined;
            for (0..nf / 2) |j| it[j] = .{ .text = .{ .v = f[2 * j] }, .status = .{ .v = f[1 + 2 * j] } };
            r = tools.todo(it[0 .. nf / 2], &o);
        } else unreachable;
        out.print("{s} {s} {s}: ", .{ op, if (r) "true" else "false", @tagName(tools.verdict.by) });
        put(&out, o.items(), false);
        out.byte('\n');
    }
    begin("");
    visible(out.items());
}

// ---- made-up files ----

var x: u64 = 43;
fn rnd() u64 {
    x = x *% 6364136223846793005 +% 1442695040888963407;
    return x >> 33;
}
const l64 = "MIIEowIBAAKCAQEAq7Bz/9f+aB3dE5fG7hJ9kL1mN3pQ5rS7tU9vW1xY3z5AbC7d";
const vocab = [_][]const u8{
    "fn main() {",      "}",                             "    const x = foo(1);",       "    const y = bar(2);", "",     "",  "  return `${n} x @ ${fmt(p)}`;", "\ttabbed line",
    "é and más ünï ✓", "ab cd é " ** 60,             "x" ** 2100,                   "let t = a[\"due\"];",  "'a'b'", "a", tools.test_keys[0],                  "k = " ++ tools.test_keys[0] ++ " # key",
    "ab " ** 663 ++ tools.test_keys[1] ++ " tail", "    ", "-----BEGIN RSA " ++ "PRIVATE KEY-----", l64,        l64,    l64, "-----END RSA " ++ "PRIVATE KEY-----", "const z = \"it's\";",
};
fn bytes(s: []const u8) void {
    var t = Buf.init(1 << 20);
    defer t.free();
    put(&t, s, false); // (the length of the folder's path depends on the pid)
    out.print("{d} {s}\n", .{ t.len, t.items() });
}
fn result(r: bool, o: *Buf) void {
    out.add(if (r) "true " else "false ");
    bytes(o.items());
    o.reset();
}
/// A part of `b`, changed as a model might get it wrong, into `o`.
fn piece(b: []const u8, o: *Buf) []const u8 {
    const n0 = o.len;
    if (b.len == 0) {
        o.add("nothing");
        return o.items()[n0..];
    }
    const i = rnd() % b.len;
    const most: usize = if (rnd() % 3 == 0) 200 else 30;
    const j = i + 1 + rnd() % @min(b.len - i, most);
    const s = b[i..j];
    const how = rnd() % 9;
    if (how == 1) o.byte('`');
    for (s, 0..) |c, k| {
        if (how == 2 and c == '\r') continue;
        if (how == 3 and (c == '"' or c == '\'')) o.byte('\\');
        if (how == 4 and k == s.len - 1) o.byte('#') else o.byte(c);
        if (how == 5 and k == s.len / 2) o.byte(' ');
    }
    if (how == 6) o.add(vocab[rnd() % vocab.len]);
    if (how == 7) o.add("  \n");
    return o.items()[n0..];
}
fn gen() !void {
    d = std.fmt.bufPrint(&db, "/var/tmp/awl-tools-{d}-gen", .{linux.getpid()}) catch unreachable;
    var cb: [200]u8 = undefined;
    shRun(std.fmt.bufPrint(&cb, "umask 022; mkdir -p {s}", .{d}) catch unreachable);
    const f = at("/f.txt");
    var b = Buf.init(1 << 20);
    var o = Buf.init(1 << 20);
    var t = Buf.init(1 << 20);
    for (0..700) |round| {
        redact.on = round % 16 != 15;
        b.reset();
        const eol = rnd() % 4;
        for (0..rnd() % 40) |_| {
            b.add(vocab[rnd() % vocab.len]);
            if (eol == 1 or (eol == 2 and rnd() % 2 == 0)) b.byte('\r');
            b.byte('\n');
        }
        if (b.len > 0 and rnd() % 3 == 0) b.truncate(b.len - 1);
        const all = b.items();
        const n = all.len;
        out.print("== {d} {d}\n", .{ round, n });
        t.reset();
        // the hint, and its parts
        const old = piece(all, &t);
        out.print("{d} ", .{tools.matchedPrefix(all, old)});
        result(tools.missHint(all, old, &o), &o);
        bytes(tools.around(old, rnd() % (old.len + 1)));
        const from = rnd() % (n + 1);
        tools.addLine(&o, all[from..]);
        result(true, &o);
        // a changed text: up to 3 spans, in order
        var sp: [3]tools.Span = undefined;
        const ns = 1 + rnd() % 3;
        var p: usize = 0;
        for (0..ns) |j| {
            p += rnd() % (n - p + 1);
            sp[j] = .{ .at = p, .len = if (rnd() % 4 == 0) 0 else rnd() % @min(n - p + 1, 90) };
            p += sp[j].len;
        }
        tools.showChanged(all, sp[0..ns], &o);
        result(true, &o);
        // read
        const off = rnd() % 45;
        const lim: ?usize = if (rnd() % 2 == 0) null else rnd() % 30;
        result(tools.showLines(all, off, lim, &o), &o);
        // edits of a real file
        if (!tools.write(f, &.{all}, &o)) unreachable;
        var ps: [3]tools.Pair = undefined;
        const np = 1 + rnd() % 3;
        for (0..np) |j| {
            const a = piece(all, &t);
            ps[j] = .{ .old = a, .new = piece(all, &t) };
        }
        const every = rnd() % 4 == 0;
        result(if (every) tools.replaceAll(f, ps[0].old, ps[0].new, &o) else tools.editFile(f, ps[0..np], &o), &o);
        const m = try tools.mapFile(f);
        bytes(m.bytes);
        m.deinit();
        // pages
        for (all) |*c| if (c.* == 'a') {
            c.* = 0x0c;
        };
        const pages = tools.pdfPages(all, &o);
        out.print("{d} {d} ", .{ pages, @intFromBool(tools.scanned(all, pages)) });
        result(true, &o);
    }
    sh("cd / && rm -rf @D");
    try sys.writeAll(1, out.items());
    var h: u64 = 0xcbf29ce484222325;
    for (out.items()) |c| h = (h ^ c) *% 0x100000001b3;
    std.debug.print("{d} {d}\n", .{ out.len, h });
}
