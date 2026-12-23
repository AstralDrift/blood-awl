// Reference output for src/sandbox_setup_tests.blood and src/sandbox_run_tests.blood ("zig 0.16: ..."),
// from the Zig code itself. Not part of any build. To run it, put it beside a copy of the Zig
// sources whose private declarations in sandbox.zig and docker.zig are made `pub` (nothing else changes):
//     mkdir /tmp/ref && cp src/*.zig scripts/zigref-sandbox.zig /tmp/ref && cd /tmp/ref
//     sed -i -E 's/^(noinline fn|fn|var|const)\b/pub \1/' sandbox.zig docker.zig
//     printf 'pub const version = "0.0.0";\npub const commit = "x";\npub const no_skills = false;\npub const no_todo = false;\n' > opts.zig
//     zig build-exe --cache-dir c --dep build_options -Mroot=zigref-sandbox.zig -Mbuild_options=opts.zig
//     mkdir /tmp/ref/d && ./root setup /tmp/ref/d | sed 's,/tmp/ref/d,@D,g'     (also: sweep, ops, describe, table, live, docker)
// The tests hold the texts themselves. Change both sides together.
const std = @import("std");
const linux = std.os.linux;
const sys = @import("sys.zig");
const sb = @import("sandbox.zig");
const Buf = @import("buf.zig").Buf;

var w = Buf.init(1 << 24);
var d: []const u8 = "";
var arena: [1 << 20]u8 = undefined;
var arena_n: usize = 0;

fn keep(comptime fmt: []const u8, args: anytype) [:0]const u8 {
    const r = std.fmt.bufPrintZ(arena[arena_n..], fmt, args) catch unreachable;
    arena_n += r.len + 1;
    return r;
}
/// `script` by /bin/sh, in a folder of its own, D/<name>.
fn sh(script: [:0]const u8) void {
    const pid = linux.fork();
    if (pid == 0) {
        const argv = [_:null]?[*:0]const u8{ "/bin/sh", "-ec", script, "sh", keep("{s}", .{d}) };
        const env = [_:null]?[*:0]const u8{"PATH=/usr/bin:/bin"};
        _ = linux.execve("/bin/sh", &argv, &env);
        linux.exit_group(127);
    }
    var st: u32 = 0;
    _ = linux.wait4(@intCast(pid), &st, 0, null);
    if (st != 0) @panic("sh");
}
fn flags() void {
    w.print("absent", .{});
    for (sb.guarded, 0..) |g, i| if (sb.absent[i]) w.print(" {s}", .{g});
    w.print("\nhad", .{});
    for (sb.guarded, 0..) |g, i| if (sb.had[i]) w.print(" {s}", .{g});
    w.print("\naway", .{});
    for (sb.guarded, 0..) |g, i| if (sb.away[i]) w.print(" {s}", .{g});
    w.print("\nlinks", .{});
    for (sb.guarded, 0..) |g, i| if (sb.links[i].len > 0) w.print(" {s}={s}", .{ g, sb.links[i] });
    w.print("\nquiet {} stale {}\n", .{ sb.quiet, sb.stale });
}
var envs: [16][*:0]const u8 = undefined;
fn setup(name: []const u8, project: []const u8, env: []const [*:0]const u8) void {
    const e = &envs;
    e[0] = keep("HOME={s}/home", .{d});
    for (env, 1..) |x, i| e[i] = x;
    sys.envp = e[0 .. env.len + 1];
    sb.quiet = true;
    sb.stale = false;
    sb.setup(keep("{s}/{s}", .{ d, project }));
    w.print("== {s}\nhome {s} root {s}\n", .{ name, sb.home, sb.root });
    w.print("on {} missing {} enforce {} chosen {} net {} no_net {} config {} {}\n", .{ sb.on, sb.missing, sb.enforce, sb.chosen, sb.net, sb.no_net, sb.in_config[0], sb.in_config[1] });
    w.print("sessions {s} sockets {s}\ngitdir {s}\nops {d} {}\n", .{ sb.sessions, sb.keep_sockets, sb.gitdir, sb.ops_n, sb.ops_full });
    flags();
}
const layouts =
    \\cd "$1"; mkdir -p home plain/.git/objects plain/.git/refs plain/.git/hooks none/objects none/refs both/.git both/objects both/refs
    \\echo x > plain/.git/HEAD; echo x > plain/.git/config; echo hi > plain/AGENTS.md; ln -s ../x plain/.agents; ln -s AGENTS.md plain/GEMINI.md
    \\echo x > none/HEAD; echo x > none/AGENTS.md; echo x > both/HEAD
    \\mkdir -p main/.git/objects main/.git/refs main/.git/worktrees/w1 main/.git/worktrees/w2 main/.git/worktrees/w3 w1 w2 w3
    \\echo x > main/.git/HEAD; echo x > main/.git/config
    \\for w in w1 w2 w3; do echo "gitdir: $1/main/.git/worktrees/$w" > $w/.git; echo ../.. > main/.git/worktrees/$w/commondir; echo "$1/$w/.git" > main/.git/worktrees/$w/gitdir; done
    \\echo "$1/other/.git" > main/.git/worktrees/w2/gitdir
    \\printf 'gitdir: ../main/.git/worktrees/w3\r\n' > w3/.git; printf '../../../../w3/.git' > main/.git/worktrees/w3/gitdir
    \\mkdir -p super/.git/modules/s super/s; echo 'gitdir: ../.git/modules/s' > super/s/.git; printf '[core]\n\tbare = false\n\tworktree = ../../../s\n' > super/.git/modules/s/config
    \\mkdir -p bare/objects bare/refs bare/worktrees/in bare/in; echo x > bare/HEAD; echo x > bare/config
    \\echo "gitdir: $1/bare/worktrees/in" > bare/in/.git; echo ../.. > bare/worktrees/in/commondir; echo "$1/bare/in/.git" > bare/worktrees/in/gitdir
    \\mkdir -p linked; ln -s ../plain/.git linked/.git; mkdir -p cfg/awl; echo x > cfg/awl/SYSTEM.md
    \\mkdir -p broken; echo nothing > broken/.git
;
fn setups() void {
    sh(layouts);
    setup("plain", "plain", &.{});
    setup("no repository", "none", &.{});
    setup("HEAD, objects and refs", "both", &.{});
    setup("worktree", "w1", &.{});
    setup("worktree the repository does not name", "w2", &.{});
    setup("worktree, relative", "w3", &.{});
    setup("submodule", "super/s", &.{});
    setup("inside a bare repository", "bare/in", &.{});
    setup("a linked .git", "linked", &.{});
    setup("a .git that says nothing", "broken", &.{});
    setup("awl's config folder", "cfg/awl", &.{keep("XDG_CONFIG_HOME={s}/cfg", .{d})});
    setup("the network on", "plain", &.{ "AWL_SANDBOX_NET=on", "AWL_SANDBOX=", "AWL_SANDBOX_SOCKETS=/a:/b" });
    setup("no network", "plain", &.{ "AWL_SANDBOX_NET=on", "AWL_NETWORK=off", "AWL_SANDBOX=on" });
    setup("off", "plain", &.{"AWL_SANDBOX=off"});
}
fn sweep(name: []const u8, busy: bool) void {
    var moved: [sb.guarded.len][]const u8 = undefined;
    var stuck: [sb.guarded.len][]const u8 = undefined;
    var back: [sb.guarded.len][]const u8 = undefined;
    var ns: usize = 0;
    var nb: usize = 0;
    const n = sb.sweepGuarded(&moved, &stuck, &ns, &back, &nb, busy);
    w.print("== {s}\nmoved", .{name});
    for (moved[0..n]) |m| w.print(" {s}", .{m});
    w.print("\nstuck", .{});
    for (stuck[0..ns]) |m| w.print(" {s}", .{m});
    w.print("\nback", .{});
    for (back[0..nb]) |m| w.print(" {s}", .{m});
    w.print("\nchanged", .{});
    for (sb.guarded, 0..) |g, i| if (sb.changed[i]) w.print(" {s}", .{g});
    w.print("\n", .{});
    flags();
}
fn sweeps() void {
    sh(layouts);
    setup("plain", "plain", &.{});
    sh("cd \"$1/plain\"; echo x > mise.toml");
    sweep("the user's, while quiet", false);
    sb.stale = false;
    sb.acting();
    sh("cd \"$1/plain\"; echo x > .mise.toml; mkdir .mise; ln -s nowhere .git/commondir; echo x > HEAD");
    sweep("a command's", false);
    sb.acting();
    sh("cd \"$1/plain\"; echo x > .mise.toml; ln -sfn elsewhere .agents; rm GEMINI.md");
    sweep("a second one, a changed link, a removed one; busy", true);
    sh("cd \"$1/plain\"; echo x > GEMINI.md; mkdir objects refs");
    sweep("it is back, and HEAD counts now", false);
    sweep("nothing since", false);
    sb.acting();
    sb.allowGuarded(keep("{s}/plain/mise.local.toml", .{d}));
    sb.allowGuarded(keep("{s}/plain/.mise/config", .{d}));
    w.print("== allowed\n", .{});
    flags();
    sh("cd \"$1/plain\"; ls -A | sed 's/refused-.*/refused-R/' > ../ls; ls -A .git >> ../ls");
    var b: [4096]u8 = undefined;
    w.add(sys.readFile(keep("{s}/ls", .{d}), &b) catch "?");
}
var said: [16][]const u8 = undefined;
var said_n: usize = 0;
fn report(p: []const u8, ok: bool) void {
    said[said_n] = keep("{s} {}\n", .{ p, ok });
    said_n += 1;
}
fn less(_: void, x: []const u8, y: []const u8) bool {
    return std.mem.lessThan(u8, x, y);
}
/// sweepOps, its reports sorted: the order of `worktrees` is the file system's.
fn sweepOps() void {
    said_n = 0;
    sb.sweepOps(&report);
    std.mem.sort([]const u8, said[0..said_n], {}, less);
    for (said[0..said_n]) |x| w.add(x);
}
fn ops() void {
    sh(
        \\cd "$1"; mkdir -p home p/.git/objects p/.git/refs p/.git/rebase-merge p/.git/sequencer p/.git/worktrees/a/rebase-merge p/.git/worktrees/b/sequencer p/.git/worktrees/.c/sequencer p/.git/worktrees/e
        \\printf 'pick 1 a\n  exec make\n# exec no\n\nx ls\nupdate-ref r\nb\n\tpicky 2\n' > p/.git/rebase-merge/git-rebase-todo
        \\echo ort > p/.git/rebase-merge/strategy; echo > p/.git/rebase-merge/strategy_opts
        \\printf '[options]\n\tstrategy = "ours"\n\tstrategy=./x\n\tStrategy-Option = theirs\n\tedit = true\n strategy\n' > p/.git/sequencer/opts
        \\echo pick > p/.git/worktrees/a/rebase-merge/git-rebase-todo; echo 'options.strategy-option=x' > p/.git/worktrees/.c/sequencer/opts
    );
    setup("record", "p", &.{});
    w.print("== nothing new\n", .{});
    sweepOps();
    sh(
        \\cd "$1"; echo 'exec rm' >> p/.git/rebase-merge/git-rebase-todo; printf '\tstrategy = subtree\n' >> p/.git/sequencer/opts
        \\echo ./evil > p/.git/worktrees/a/rebase-merge/strategy; ln -s /dev/null p/.git/worktrees/b/sequencer/opts; echo x > p/.git/worktrees/e/sequencer
    );
    w.print("== new ones\n", .{});
    sweepOps();
    w.print("== again\n", .{});
    sweepOps();
    sh("cd \"$1/p/.git\"; mkdir rebase-merge; echo ./s > rebase-merge/strategy; head -c 262144 /dev/zero > worktrees/a/sequencer");
    sb.ops_full = true;
    w.print("== full: a folder that was there keeps what it holds\n", .{});
    sweepOps();
    sb.ops_full = false;
    sweepOps();
}
fn say(cap: usize) void {
    var b: [2000]u8 = undefined;
    w.print("{s}\n", .{sb.describe(b[0..cap])});
}
fn describes() void {
    sb.enforce = true;
    say(2000);
    sb.missing = true;
    say(2000);
    sb.backend = .docker;
    say(2000);
    sb.backend = .bwrap;
    sb.missing = false;
    sb.on = true;
    sb.root = "/p";
    sb.home = "/h";
    say(2000);
    sb.closed = true;
    sb.no_net = true;
    say(2000);
    sb.root = "/h";
    sb.net = true;
    say(2000);
    sb.root = "/";
    say(20);
    var one = [_][]const u8{ "/a", "/b" };
    sb.hide = &one;
    sb.hide_n = 1;
    say(2000);
    sb.hide_n = 2;
    say(2000);
    const docker = @import("docker.zig");
    sb.backend = .docker;
    docker.config.image = "img:1";
    docker.config.tmp_mb = 0;
    sb.hide_n = 0;
    say(2000);
    docker.config.tmp_mb = 5;
    docker.image_arch = "arm64";
    say(2000);
    docker.config.image = "i" ** 400;
    say(2000);
}
fn table() void {
    sb.root = "/p";
    sb.home = "/h";
    sb.gitdir = "/g/.git";
    sb.closed = true;
    sb.sessions = "/h/s";
    const t =
        "21 1 8:1 / / rw - ext4 a rw\n" ++
        "22 21 8:1 /p /p rw - ext4 a rw\n" ++
        "23 21 8:1 /p/AGENTS.md /p/AGENTS.md ro - ext4 a rw\n" ++
        "24 21 0:5 /null /p/.env ro - devtmpfs d rw\n" ++
        "25 21 0:6 / /p/tmpfs ro - tmpfs t rw\n" ++
        "26 21 8:1 /g/.git/config /g/.git/config ro - ext4 a rw\n" ++
        "27 21 8:1 /usr /usr ro - ext4 a rw\n" ++
        "28 21 8:1 /q /tmp/a\\040b\\134c ro - ext4 a rw\n" ++
        "29 21 8:1 /q\n30 21 8:1 /r /p/\\777\\1 ro\n";
    var it = std.mem.splitScalar(u8, t, '\n');
    while (it.next()) |l| {
        var ab: [4200]u8 = undefined;
        if (sb.mountOf(l, &ab)) |m| w.print("{s} [{s}] [{s}]\n", .{ m.id, m.raw, m.at }) else w.print("-\n", .{});
    }
    var b = Buf.init(1 << 20);
    b.add(t);
    w.print("sum {x}\n", .{sb.tableSum(&b)});
    b.add("40 21 8:1 /p/AGENTS.md /p/AGENTS.md ro - ext4 a rw\n");
    w.print("sum {x}\n", .{sb.tableSum(&b)});
    sb.guards.add("/p/AGENTS.md\x00\x00/g/.git/config\x00");
    for ([_][]const u8{ "/p", "/p/AGENTS.md", "/p/AGENTS.md/x", "/g", "/q", "/h/s", "/h/s/x", "/h", "/", "/h/.ssh" }) |p| w.print("{s} {}\n", .{ p, sb.guarding(p) });
    for ([_][]const u8{ "", "\\", "\\04", "\\040", "a\\0401\\", "\\400\\377", "\\1_2\\+12\\-12\\089", "\\\\040" }) |p| {
        var ub: [64]u8 = undefined;
        @memcpy(ub[0..p.len], p);
        w.print("{x}\n", .{sb.unescape(ub[0..p.len])});
    }
    var a: sb.Args = .{};
    a.addAll(&.{ "--ro-bind", "/nonexistent-awl", "/x", "--bind", "/nonexistent-awl", "/" });
    w.print("bound {x}\n", .{sb.boundSum(&a)});
    var none: sb.Args = .{};
    w.print("bound {x}\n", .{sb.boundSum(&none)});
}
/// A command in the session's sandbox: what it prints and its wait status.
fn in(cmd: [:0]const u8) void {
    const out = keep("{s}/home/said", .{d});
    const pid = linux.fork();
    if (pid == 0) {
        const fd = sys.open(out, .{ .ACCMODE = .WRONLY, .CREAT = true, .TRUNC = true }, 0o600) catch linux.exit_group(9);
        _ = linux.dup2(fd, 1);
        _ = linux.dup2(sys.open("/dev/null", .{ .ACCMODE = .WRONLY }, 0) catch 1, 2); // the tools' words differ
        const argv = [_:null]?[*:0]const u8{ "/bin/sh", "-c", cmd };
        const env = [_:null]?[*:0]const u8{"PATH=/usr/bin:/bin"};
        sb.execIn(&argv, &env, keep("{s}", .{sb.root}), -1, false);
    }
    var st: u32 = 0;
    _ = linux.wait4(@intCast(pid), &st, 0, null);
    var b: [4096]u8 = undefined;
    w.print("$ {s}\n{s}={x}\n", .{ cmd, sys.readFile(out, &b) catch "?", st });
}
fn start() void {
    sb.ended = .no;
    const gen = sb.gen;
    const why = sb.ready();
    w.print("ready {s} ended {s} gen+{d} term {}\n", .{ why orelse "yes", @tagName(sb.ended), sb.gen - gen, sb.term_blind });
}
fn ended() void {
    var note = false;
    for (0..300) |_| {
        sb.watchReap(1);
        if (sb.watch_pid == 0) break;
        const ts: linux.timespec = .{ .sec = 0, .nsec = 10 * std.time.ns_per_ms };
        _ = linux.nanosleep(&ts, null);
    }
    const code = sb.watchStopped(&note);
    w.print("watcher {d} note {} unsaid {}", .{ code, note, sb.watchUnsaid() });
    if (code == 4) w.print(" lost {s}", .{sb.lostAt()});
    w.print("\n", .{});
}
fn live() void {
    sh(live_made);
    setup("live", "p", &.{ "AWL_SANDBOX_HIDE=hid/f", keep("TMUX_TMPDIR={s}/tm", .{d}) });
    start();
    sb.acting();
    for (live_cmds) |c| in(c);
    start(); // the same one
    w.print("== git writes its config by renaming\n", .{});
    sh("cd \"$1/p\"; cp .git/config c2; mv c2 .git/config");
    ended();
    start();
    in("echo y >> .git/config");
    w.print("== the hidden file is saved by renaming\n", .{});
    sh("cd \"$1/p\"; echo new > hid/f2; mv hid/f2 hid/f");
    ended();
    start();
    in("cat hid/f");
    w.print("== a guarded file goes, and is back while a command runs\n", .{});
    sh("rm \"$1/p/AGENTS.md\"");
    ended();
    start();
    sb.foreground(true);
    in("echo mine > AGENTS.md");
    const ts: linux.timespec = .{ .sec = 0, .nsec = 100 * std.time.ns_per_ms };
    _ = linux.nanosleep(&ts, null);
    sb.watchReap(1);
    w.print("watching {}\n", .{sb.watch_pid != 0});
    sb.foreground(false);
    sweep("back", false);
    w.print("holder {d} pidfd {d} table {d}\n", .{ sb.holder, sb.pidfd, sb.table });
    start();
    in("echo more >> AGENTS.md");
    w.print("== the user makes a guarded file between two commands\n", .{});
    sh("echo x > \"$1/p/mise.toml\"");
    sb.begin();
    in("echo more >> mise.toml");
    flags();
    w.print("== a terminal starts\n", .{});
    sh("mkdir -p -m 700 \"$1/tm/tmux-$(id -u)\"");
    const fd = linux.socket(linux.AF.UNIX, linux.SOCK.STREAM, 0);
    var at: linux.sockaddr.un = .{ .path = @splat(0) };
    const p = keep("{s}/tm/tmux-{d}/default", .{ d, linux.getuid() });
    @memcpy(at.path[0..p.len], p);
    if (linux.errno(linux.bind(@intCast(fd), @ptrCast(&at), @sizeOf(linux.sockaddr.un))) != .SUCCESS) @panic("bind");
    ended();
    start();
    sb.acting();
    in("test -S \"$PWD/../tm/tmux-$(id -u)/default\" || echo hidden");
    sb.stop();
    start();
    sb.stop();
}
const live_made =
    \\cd "$1"; mkdir -p home p/.git/objects p/.git/refs p/.git/hooks p/hid p/.agents real
    \\echo x > p/.git/HEAD; echo x > p/.git/config; echo hi > p/AGENTS.md; echo secret > p/hid/f; echo r > real/G; ln -s ../real/G p/GEMINI.md
;
const live_cmds = [_][:0]const u8{
    "echo ok > made; cat made AGENTS.md",
    "echo no >> AGENTS.md",
    "mv .git/hooks .git/h2",
    "rm GEMINI.md || echo stays; readlink GEMINI.md",
    "cat hid/f; test -s hid/f || echo empty",
    "mv hid h2",
    "unshare -Ur true && echo nested",
    "cat /proc/sys/user/max_user_namespaces",
    "grep -E 'NoNewPrivs|Seccomp:|CapBnd' /proc/self/status",
};
/// docker_start with a stand-in for the docker CLI (@D/docker), which does what @D/mode says.
fn dockers() void {
    const docker = @import("docker.zig");
    sh(docker_made);
    setup("docker", "p", &.{"AWL_SANDBOX=on"});
    sb.backend = .docker;
    docker.cli = keep("{s}/docker", .{d});
    docker.self_copy = docker.cli;
    docker.prepared = true;
    docker.endpoint = "unix:///nonexistent-awl";
    docker.image_id = "sha256:1";
    docker.config.image = "i";
    for ([_][:0]const u8{ "ok", "says", "silent" }) |m| {
        sh(keep("echo {s} > \"$1/mode\"", .{m}));
        start();
        w.print("name {} holder {} in {} out {} pidfd {} table {d} watch {d}\n", .{ std.mem.startsWith(u8, sb.cname.b[0..sb.cname.n], "awl-"), sb.holder > 0, sb.holder_in >= 0, sb.holder_out >= 0, sb.pidfd >= 0, sb.table, sb.watch_pid });
        start();
        sb.stop();
        w.print("name {s} holder {d} in {d} out {d} pidfd {d}\n", .{ sb.cname.b[0..sb.cname.n], sb.holder, sb.holder_in, sb.holder_out, sb.pidfd });
    }
    var b: [4096]u8 = undefined;
    w.add(sys.readFile(keep("{s}/log", .{d}), &b) catch "?");
}
const docker_made =
    \\cd "$1"; mkdir -p home p/.git/objects p/.git/refs; echo x > p/.git/HEAD; echo x > p/.git/config
    \\cat > docker <<'END'
    \\#!/bin/sh
    \\cd "${0%/*}"; echo "$1 $2" >> log
    \\test "$1" = rm && exit 0
    \\test "$1" = run || exit 1
    \\case $(cat mode) in ok) echo ready; exec cat ;; says) echo " no such image"; exit 125 ;; esac
    \\exit 1
    \\END
    \\chmod +x docker
;
pub fn main(init: std.process.Init.Minimal) !void {
    var it = init.args.iterate();
    _ = it.next();
    const what = it.next().?;
    d = it.next() orelse "";
    if (std.mem.eql(u8, what, "setup")) setups();
    if (std.mem.eql(u8, what, "sweep")) sweeps();
    if (std.mem.eql(u8, what, "ops")) ops();
    if (std.mem.eql(u8, what, "describe")) describes();
    if (std.mem.eql(u8, what, "table")) table();
    if (std.mem.eql(u8, what, "live")) live();
    if (std.mem.eql(u8, what, "docker")) dockers();
    try sys.writeAll(1, w.items());
}
