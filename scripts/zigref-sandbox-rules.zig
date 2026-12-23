// Reference output for src/sandbox_diff_tests.blood ("zig 0.16: ..."), from the Zig code itself.
// Not part of any build. To run it, put it beside a copy of the Zig sources whose private names
// are made `pub` (nothing else changes), as root:
//     mkdir /tmp/ref && cp src/*.zig scripts/zigref-sandbox-rules.* /tmp/ref && cd /tmp/ref
//     sed -i -E 's/^(noinline |inline )?fn /pub \1fn /; s/^var /pub var /; s/^const /pub const /' sandbox.zig
//     printf 'pub const version = "0.0.0";\npub const commit = "x";\npub const no_skills = false;\npub const no_todo = false;\n' > opts.zig
//     zig build-exe --cache-dir c --dep build_options -Mroot=zigref-sandbox-rules.zig -Mbuild_options=opts.zig
//     ./root /var/tmp/awl-sbx-12345678 < zigref-sandbox-rules.txt > out.txt
// zigref-sandbox-rules.txt is the script that the test holds too: a line is a command and its argument, @D the folder
// (25 bytes long: some texts are cut at a length). The answers have @D for it as well. The test pins their
// length and FNV-1a (64 bit). Change both sides together.
const std = @import("std");
const linux = std.os.linux;
const sys = @import("sys.zig");
const sb = @import("sandbox.zig");
const session = @import("session.zig");
const Buf = @import("buf.zig").Buf;

var w = Buf.init(1 << 24);
var mem: [1 << 22]u8 = undefined;
var used: usize = 0;
var d: []const u8 = "";
var env: [64][*:0]const u8 = undefined;
var env_n: usize = 0;
var home: []const u8 = "";
var root: []const u8 = "";
var args: sb.Args = .{};

/// `s` with @D for the folder (or the folder for @D), kept for the whole run and NUL-terminated.
fn swap(s: []const u8, from: []const u8, to: []const u8) [:0]const u8 {
    const start = used;
    var i: usize = 0;
    while (i < s.len) {
        if (std.mem.startsWith(u8, s[i..], from)) {
            @memcpy(mem[used..][0..to.len], to);
            used += to.len;
            i += from.len;
        } else {
            mem[used] = s[i];
            used += 1;
            i += 1;
        }
    }
    mem[used] = 0;
    used += 1;
    return mem[start .. used - 1 :0];
}
fn say(s: []const u8) void {
    w.add(swap(s, d, "@D"));
}
fn line(k: []const u8, s: []const u8) void {
    w.print("{s}: ", .{k});
    say(s);
    w.add("\n");
}
fn yes(k: []const u8, v: bool) void {
    w.print(" {s}={s}", .{ k, if (v) "1" else "0" });
}
fn sh(cmd: [:0]const u8) void {
    const argv = [_:null]?[*:0]const u8{ "/bin/sh", "-c", cmd };
    const e = [_:null]?[*:0]const u8{ "PATH=/usr/bin:/bin", "GIT_CONFIG_NOSYSTEM=1", "HOME=/nonexistent" };
    const pid = linux.fork();
    if (pid == 0) {
        _ = linux.execve("/bin/sh", &argv, &e);
        linux.exit_group(127);
    }
    var st: u32 = 0;
    _ = linux.wait4(@intCast(pid), &st, 0, null);
}
fn dumpMounts() void {
    w.print("closed={s} used={d}\n", .{ if (sb.closed) "1" else "0", sb.mounts_used });
    for (sb.mounts[0..sb.n_mounts]) |m| {
        say(m.at);
        w.add(" <- ");
        say(m.real);
        w.add(if (m.rw) " rw" else " ro");
        w.add(if (m.named) " named\n" else "\n");
    }
    for (sb.secrets_at) |s| if (s.len > 0) line("secret", s);
}
fn opt(k: []const u8, s: ?[]const u8) void {
    if (s) |x| line(k, x) else w.print("{s}\n", .{k});
}
fn hides() void {
    for (sb.hide[0..sb.hide_n], sb.hide_links[0..sb.hide_n]) |h, l| {
        w.add(if (l != 0) "link " else "path ");
        say(h);
        w.add("\n");
    }
}

pub fn main(init: std.process.Init.Minimal) void {
    d = std.mem.span(init.args.vector[1]);
    var in: [65536]u8 = undefined;
    var n: usize = 0;
    while (true) {
        const k = sys.read(0, in[n..]) catch 0;
        if (k == 0) break;
        n += k;
    }
    sb.enforce = true;
    var lines = std.mem.splitScalar(u8, in[0..n], '\n');
    while (lines.next()) |l| {
        if (l.len == 0 or l[0] == '#') continue;
        const cut = std.mem.indexOfScalar(u8, l, ' ') orelse l.len;
        const c = l[0..cut];
        const x = swap(if (cut < l.len) l[cut + 1 ..] else "", "@D", d);
        const eq = std.mem.eql;
        w.print("> {s}\n", .{l});
        if (eq(u8, c, "new")) {
            sh(swap("rm -rf @D; mkdir -m 700 @D", "@D", d));
            env_n = 0;
            sys.envp = &.{};
            _ = linux.chdir("/");
            home = "";
            root = "";
            sb.sessions = "";
            session.view_path = "";
            sb.gitdir = "";
            sb.in_config = .{ false, false };
            sb.secrets_at[sb.secrets.len] = "";
            sb.secrets_at[sb.secrets.len + 1] = "";
            sb.hide_n = 0;
        } else if (eq(u8, c, "clear")) {
            env_n = 0;
            sys.envp = &.{};
        } else if (eq(u8, c, "sh")) {
            sh(x);
        } else if (eq(u8, c, "home")) {
            home = x;
        } else if (eq(u8, c, "root")) {
            root = x;
            sb.root = x;
        } else if (eq(u8, c, "sessions")) {
            sb.sessions = x;
        } else if (eq(u8, c, "view")) {
            session.view_path = x;
        } else if (eq(u8, c, "gitdir")) {
            sb.gitdir = x;
        } else if (eq(u8, c, "config")) {
            sb.in_config[x[0] - '0'] = true;
        } else if (eq(u8, c, "env")) { // (one of the same name goes)
            const name = x[0 .. std.mem.indexOfScalar(u8, x, '=').? + 1];
            var k: usize = 0;
            while (k < env_n and !std.mem.startsWith(u8, std.mem.span(env[k]), name)) k += 1;
            env[k] = x;
            if (k == env_n) env_n += 1;
            sys.envp = env[0..env_n];
        } else if (eq(u8, c, "cd")) {
            _ = linux.chdir(x);
        } else if (eq(u8, c, "long") or eq(u8, c, "deep")) { // AWL_ACCOUNTS: a path of 4201 bytes, or @D/p and 12 names of 200 bytes, then /f
            const start = used;
            const v = if (c[0] == 'l') "AWL_ACCOUNTS=/" else "AWL_ACCOUNTS=@D/p";
            const head = swap(v, "@D", d);
            used = start + head.len;
            for (0..if (c[0] == 'l') 2100 else 12) |_| for (0..if (c[0] == 'l') 1 else 200, 0..) |_, j| {
                if (c[0] == 'd' and j == 0) {
                    mem[used] = '/';
                    used += 1;
                }
                mem[used] = 'n';
                used += 1;
                if (c[0] == 'l') {
                    mem[used] = '/';
                    used += 1;
                }
            };
            if (c[0] == 'd') {
                @memcpy(mem[used..][0..2], "/f");
                used += 2;
            }
            mem[used] = 0;
            used += 1;
            env[0] = mem[start .. used - 1 :0];
            env_n = 1;
            sys.envp = env[0..1];
        } else if (eq(u8, c, "mounts")) {
            sb.testHome(home, root, env[0..env_n]);
            sys.envp = env[0..env_n];
            dumpMounts();
        } else if (eq(u8, c, "mountsnow")) {
            dumpMounts();
        } else if (eq(u8, c, "show")) {
            sb.showSkill(x);
        } else if (eq(u8, c, "secrets")) {
            sb.hideSecret(1, x);
            line("whole", sb.wholeDir());
        } else if (eq(u8, c, "lock")) {
            opt("why", sb.lockSettings());
            w.print("route={d} left={d}", .{ sb.lock_route, sb.lock_of.len });
            yes("loose0", sb.loose[0]);
            yes("loose1", sb.loose[1]);
            yes("trust_open", sb.trustOpen());
            yes("why", sb.unlockable() != null);
            w.print(" used={d}\n", .{sb.locks_used});
            for (sb.locks[0..sb.n_locks]) |p| line("lock", p);
        } else if (eq(u8, c, "line")) {
            yes("names_lock", sb.namesLock(x));
            w.add("\n");
        } else if (eq(u8, c, "hide")) {
            var wb: [4400]u8 = undefined;
            opt("hide", sb.findHidden(&wb));
            hides();
            line("links", sb.hideLinks());
        } else if (eq(u8, c, "problem")) {
            opt("problem", sb.hideProblem());
        } else if (eq(u8, c, "mask")) { // the options of bubblewrap that hide the hidden paths and pin the folders above
            args = .{};
            sb.pinHidden(&args, "--bind");
            sb.maskHidden(&args);
            for (args.v[0..args.n]) |v| {
                say(std.mem.span(v.?));
                w.add("\n");
            }
        } else if (eq(u8, c, "git")) {
            line("git", sb.gitKnows());
        } else if (eq(u8, c, "cat")) {
            var fb: [4096]u8 = undefined;
            line("cat", sys.readFile(x, &fb) catch "?");
        } else if (eq(u8, c, "q")) {
            var rb: [4096]u8 = undefined;
            const r = sb.resolve(x, &rb);
            say(r);
            w.add(":");
            yes("writable", sb.writable(x));
            yes("exposed", sb.exposed(x));
            yes("guarded", sb.guardedPath(x));
            yes("hidden", sb.hidden(x));
            yes("user_hidden", sb.userHidden(x));
            yes("locked_here", sb.lockedHere(x));
            yes("plain", sb.plainFile(x));
            yes("own", sb.ownPath(r));
            yes("common", sb.common(x));
            yes("whole_ok", sb.wholeOk(r));
            var yb: [300]u8 = undefined;
            w.add("\n");
            line("why", sb.whyHidden(x, &yb));
        } else unreachable;
    }
    _ = linux.chdir("/");
    sh(swap("rm -rf @D", "@D", d));
    sys.writeAll(1, w.items()) catch {};
}
