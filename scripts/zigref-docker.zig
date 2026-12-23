// Reference output for the "zig 0.16: ..." tests of src/docker_tests.blood, from the Zig code itself.
// Not part of any build. To run it, put it beside the Zig sources in a folder of its own (DIR), with the
// private functions of docker.zig made visible:
//     cp src/*.zig scripts/zigref-docker.zig DIR && cd DIR && sed -i -E 's/^(fn|var|const) /pub \1 /' docker.zig && zig run --cache-dir DIR/cache zigref-docker.zig
// It prints one line a family: name, length of the output, its FNV-1a (64 bit). The Blood tests redo the
// same steps with the same generator (awl.zigref.Lcg) and pin both. `zig run .. -- NAME` prints
// that family's whole output instead, to diff on a mismatch. Change both sides together.
// (The user's own ids are cut out of what is compared.)
const std = @import("std");
const docker = @import("docker.zig");
const sandbox = @import("sandbox.zig");
const sys = @import("sys.zig");
const Buf = @import("buf.zig").Buf;

var x: u64 = 0;
fn rnd() u64 {
    x = x *% 6364136223846793005 +% 1442695040888963407;
    return x >> 33;
}
fn pick(list: []const [:0]const u8) [:0]const u8 {
    return list[rnd() % list.len];
}

const flags = [_][:0]const u8{ "--bind", "--ro-bind", "--ro-bind", "--tmpfs", "--tmpfs", "--perms", "--remount-ro", "--dev", "--proc", "--seccomp", "--info-fd", "--ro-bind-data", "--unshare-net", "--new-session", "--" };
const places = [_][:0]const u8{ "/", "/tmp", "/tmp/x.sock", "/tmp/tmux-1", "/proc", "/proc/keys", "/dev", "/dev/shm", "/sys/fs", "/system", "/home/u", "/home/u/p", "/home/u/p/.git", "/home/u/p/.git/config", "/home/u/p2", "/home/u/.cache", "/run/user/1", "/a:b", "/a,b/\"c\"", "/a,b", "/a", "", "/home/u/p/.git/hooks" };
const modes = [_][:0]const u8{ "0700", "1777", "0000", "" };

var argv: [160]?[*:0]const u8 = undefined;
var argn: usize = 0;
fn arg(s: [:0]const u8) void {
    argv[argn] = s.ptr;
    argn += 1;
}
/// bubblewrap's options, mostly well formed; now and then cut off in the middle.
fn makeArgv() void {
    argn = 0;
    arg("/usr/bin/bwrap");
    const n = 2 + rnd() % 24;
    for (0..n) |_| {
        const f = pick(&flags);
        if (f.len == 2 and rnd() % 6 != 0) continue;
        arg(f);
        if (std.mem.eql(u8, f, "--bind") or std.mem.eql(u8, f, "--ro-bind")) {
            const s: [:0]const u8 = if (rnd() % 3 == 0) "/dev/null" else pick(&places);
            const d = if (rnd() % 2 == 0) s else pick(&places);
            arg(s);
            arg(d);
        } else if (std.mem.eql(u8, f, "--ro-bind-data")) {
            arg("x");
            arg(pick(&places));
        } else if (std.mem.eql(u8, f, "--perms")) {
            arg(pick(&modes));
        } else if (f.len > 2 and !std.mem.startsWith(u8, f, "--unshare") and !std.mem.startsWith(u8, f, "--new")) {
            arg(pick(&places));
        }
    }
    if (rnd() % 8 == 0) argn -= 1;
}

fn noIds(out: *Buf, s: []const u8) void {
    const at = std.mem.indexOf(u8, s, ",uid=") orelse return out.add(s);
    out.add(s[0..at]);
    out.add(",IDS");
    const g = std.mem.indexOf(u8, s, ",gid=").?;
    if (std.mem.indexOfScalarPos(u8, s, g + 1, ',')) |e| out.add(s[e..]);
}

var m: docker.Mounts = .{};
fn translate(out: *Buf) void {
    for (0..3000) |_| {
        docker.config.tmp_mb = if (rnd() % 3 == 0) 64 else 0;
        docker.no_recursive = rnd() % 2 == 0;
        makeArgv();
        docker.translate(argv[0..argn], &m, "");
        for (m.v[0..m.n]) |k| {
            var b: [120]u8 = undefined;
            const cap = if (rnd() % 8 == 0) 30 + rnd() % 50 else b.len;
            out.add(docker.mountArg(b[0..cap], k) orelse "null");
            out.byte(' ');
            noIds(out, docker.tmpfsArg(&b, k) orelse "null");
            out.byte('\n');
        }
        out.byte('\n');
    }
}

const nums = [_][:0]const u8{ "0", "1", "5", "6", "15", "16", "64", "4096", "1048576", "1048577", "4294967296", " 64\t", "+64", "-1", "1_000", "1e3", "", "lots", "0x40", "007" };
const cpus = [_][:0]const u8{ "1", "1.5", ".5", "1.", ".", "0.01", "0.00", "0.001", "1024", "1024.0", "1024.01", "1025", "1.2.3", "42949673", "123456789", " 2 ", "", "1,5", "00001.25", "0.1" };
const images = [_][:0]const u8{ "debian", " debian:12\t", "", "-x", "a b", "a\nb", "a" ** 300, "a" ** 301, "x@sha256:0123" };
fn settings(out: *Buf) void {
    var eb: [6][400]u8 = undefined;
    for (0..3000) |_| {
        var env: [6][*:0]const u8 = undefined;
        var n: usize = 0;
        for ([_][]const u8{ "AWL_SANDBOX_IMAGE", "AWL_SANDBOX_MEMORY", "AWL_SANDBOX_PIDS", "AWL_SANDBOX_FILE_SIZE", "AWL_SANDBOX_TMP", "AWL_SANDBOX_CPUS" }, 0..) |name, i| {
            if (rnd() % 2 == 0) continue;
            const v = if (i == 0) pick(&images) else if (i == 5) pick(&cpus) else if (rnd() % 2 == 0) "64" else pick(&nums);
            env[n] = (std.fmt.bufPrintZ(&eb[n], "{s}={s}", .{ name, v }) catch unreachable).ptr;
            n += 1;
        }
        sys.envp = env[0..n];
        out.add(docker.setup() orelse "ok");
        const c = docker.config;
        out.print("|{s}|{d}|{s}|{d}|{d}|{d}\n", .{ c.image, c.memory_mb, c.cpus, c.pids, c.file_mb, c.tmp_mb });
    }
    sys.envp = &.{};
    docker.config = .{};
}

const archs = [_][:0]const u8{ "amd64", "arm64", "386", "riscv64", "unknown", "" };
const machines = [_][:0]const u8{ "x86_64", "aarch64", "riscv64", "" };
fn refusal(out: *Buf) void {
    var b: [1024]u8 = undefined;
    for (0..600) |_| {
        const image = pick(images[0..7]);
        const arch = pick(&archs);
        const machine = pick(&machines);
        const emulate = rnd() % 4 == 0;
        const cap = 150 + rnd() % 874;
        out.add(docker.archRefusal(b[0..cap], image, arch, machine, emulate) orelse "null");
        out.byte('\n');
    }
}

var a: sandbox.Args = .{};
fn runargv(out: *Buf) void {
    docker.cli = "/usr/bin/docker";
    docker.self_copy = "/bin/sh";
    docker.image_id = "sha256:" ++ "0123456789abcdef" ** 4;
    for (0..800) |_| {
        docker.config = .{};
        docker.config.memory_mb = @intCast(6 + rnd() % 9000);
        docker.config.cpus = pick(&.{ "", "1.5", ".5" });
        docker.config.pids = @intCast(16 + rnd() % 2000);
        docker.config.file_mb = @intCast(1 + rnd() % 1048576);
        docker.config.tmp_mb = if (rnd() % 3 == 0) 64 else 0;
        docker.no_recursive = rnd() % 2 == 0;
        makeArgv();
        if (rnd() % 10 == 0) for ([_][:0]const u8{ "--bind", "/a\nb", "/c" }) |s| arg(s);
        docker.translate(argv[0..argn], &m, "");
        a = .{};
        const net = rnd() % 2 == 0;
        const name = pick(&.{ "awl-1-ff", "awl" });
        const dir = pick(&.{ "", "/home/u/p" });
        out.add(docker.runArgv(&a, &m, name, net, dir) orelse "null");
        for (a.v[0..a.n], 0..) |s, i| {
            out.byte('|');
            if (i > 0 and std.mem.eql(u8, std.mem.span(a.v[i - 1].?), "--user")) out.add("IDS") else noIds(out, std.mem.span(s.?));
        }
        out.add(if (a.overflow) "|over\n" else "|\n");
    }
    docker.self_copy = "";
    a = .{};
    out.add(docker.runArgv(&a, &m, "awl", false, "") orelse "null");
}

fn emit(out: *Buf, name: []const u8, want: ?[]const u8) void {
    if (want) |w| {
        if (std.mem.eql(u8, w, name)) sys.writeAll(1, out.items()) catch {};
        return;
    }
    var h: u64 = 0xcbf29ce484222325;
    for (out.items()) |c| h = (h ^ c) *% 0x100000001b3;
    var lb: [100]u8 = undefined;
    sys.writeAll(1, std.fmt.bufPrint(&lb, "{s} {d} {d}\n", .{ name, out.items().len, h }) catch unreachable) catch {};
}

pub fn main(init: std.process.Init) !void {
    var it = init.minimal.args.iterate();
    _ = it.next();
    const want = it.next();
    var out = Buf.init(1 << 26);
    inline for (.{ "translate", "settings", "refusal", "runargv" }, .{ translate, settings, refusal, runargv }) |name, f| {
        out.reset();
        x = 7;
        f(&out);
        emit(&out, name, want);
    }
}
