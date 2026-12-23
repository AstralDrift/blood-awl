// Reference output for src/undo_diff_tests.blood, from the Zig code itself. Not part of any build.
// To run it, put it beside a copy of the Zig sources whose private names are made `pub`:
//     mkdir /tmp/ref && cp src/*.zig scripts/zigref-undo.zig /tmp/ref && cd /tmp/ref
//     sed -i -E 's/^(    )?(fn|const|var) /\1pub \2 /; s/^    pub (const|var) /    \1 /' undo.zig
//     printf 'pub const version = "0.0.0";\npub const commit = "x";\npub const no_skills = false;\npub const no_todo = false;\n' > opts.zig
//     zig build-exe --cache-dir c --dep build_options -Mroot=zigref-undo.zig -Mbuild_options=opts.zig
//     ./root HOME_TREE/src/undo_diff_tests.blood > expected.txt
// The steps and what they mean: the header of that file. The tests' helpers are copied from undo.zig.
const std = @import("std");
const linux = std.os.linux;
const sys = @import("sys.zig");
const undo = @import("undo.zig");
const sandbox = @import("sandbox.zig");
const Buf = @import("buf.zig").Buf;

var out = Buf.init(1 << 24);
var db: [96]u8 = undefined;
var d: []const u8 = "";

/// `s` with @D for the folder's path (`in`: the other way), into `o`.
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
fn sh(cmd: []const u8) void {
    var c = Buf.init(1 << 16);
    defer c.free();
    c.print("cd {s} && ", .{d});
    put(&c, cmd, true);
    c.byte(0);
    undo.shTest(@ptrCast(c.items().ptr));
}
/// The output of `cmd` in the folder.
fn show(cmd: []const u8) void {
    var cb: [2000]u8 = undefined;
    sh(std.fmt.bufPrint(&cb, "{{ {s}\n}} >@D.list 2>&1", .{cmd}) catch unreachable);
    var pb: [128]u8 = undefined;
    const p = std.fmt.bufPrint(&pb, "{s}.list", .{d}) catch unreachable;
    var rb: [1 << 16]u8 = undefined;
    put(&out, sys.readFile(p, &rb) catch unreachable, false);
    sh("rm -f @D.list");
}
fn fakeWrite(path: []const u8, parts: []const []const u8, _: *Buf) bool {
    const fd = sys.open(path, .{ .ACCMODE = .WRONLY, .CREAT = true, .TRUNC = true, .CLOEXEC = true }, 0o644) catch return false;
    defer sys.close(fd);
    for (parts) |p| sys.writeAll(fd, p) catch return false;
    return true;
}
fn readA(p: []const u8) bool {
    return std.mem.eql(u8, p, "a.txt") or std.mem.eql(u8, p, "src/a.py");
}
fn begin(name: []const u8) void {
    d = std.fmt.bufPrint(&db, "/tmp/awl-undo-{d}-{s}", .{ linux.getpid(), name }) catch unreachable;
    var cb: [600]u8 = undefined;
    undo.shTest(std.fmt.bufPrintZ(&cb, "rm -rf {s} {s}.state {s}.out; mkdir -p {s}", .{ d, d, d, d }) catch unreachable);
    @memcpy(undo.work_b[0..d.len], d);
    undo.work_b[d.len] = 0;
    undo.work = undo.work_b[0..d.len :0];
    undo.git = sys.systemTool("git", &undo.git_b).?;
    undo.log.reset();
    undo.turn = 0;
    undo.skipped.reset();
    undo.skipped_said = 0;
    undo.unread.reset();
    undo.first_snap = true;
    undo.last_tree_ok = false;
    undo.shell = .unknown;
    undo.shell_said = false;
    undo.left_seq = 0;
    undo.race_hook = null;
    if (undo.lock_fd >= 0) sys.close(undo.lock_fd);
    undo.lock_fd = -1;
    sandbox.enforce = false;
    sandbox.root = "";
    var sb: [128]u8 = undefined;
    undo.setup(std.fmt.bufPrint(&sb, "{s}.state", .{d}) catch unreachable);
}
fn end() void {
    if (d.len == 0) return;
    sh("chmod -R u+rwx . ; rm -rf @D @D.state @D.out");
}

const tree_cmd = "find . -name .git -prune -o -mindepth 1 -printf '%P|%y|%m|%l\\n' | sort; find . -name .git -prune -o -type f -size -2 -print | sort | while IFS= read -r f; do if [ -f \"$f\" ]; then echo \"[$f]\"; cat \"$f\"; fi; done";
const state_cmd = "cd @D.state/undo/*; for f in * info/* refs/undo/*; do [ ! -e $f ] || echo $f; done | sed -E 's/^s-[0-9]+/s-P/; s/[0-9]+-[0-9]+-([0-9]+-)/T-P-\\1/'; cat s-*-exclude info/attributes; for f in s-*-left-*; do [ ! -e $f ] || tr '\\0' '|' <$f; done; echo";

pub fn main(init: std.process.Init.Minimal) u8 {
    var fb: [1 << 17]u8 = undefined;
    const text = sys.readFile(std.mem.span(init.args.vector[1]), &fb) catch return 1;
    const from = std.mem.indexOf(u8, text, "scenarios: str = r##\"").? + "scenarios: str = r##\"".len;
    const to = std.mem.indexOfPos(u8, text, from, "\"##").?;
    out.print("{x:0>16}\n", .{std.hash.Wyhash.hash(0, "/home/u/p")});
    var lines = std.mem.splitScalar(u8, text[from..to], '\n');
    while (lines.next()) |l| {
        if (l.len == 0) continue;
        const k = std.mem.indexOfScalar(u8, l, ' ') orelse l.len;
        const op = l[0..k];
        const arg = if (k < l.len) l[k + 1 ..] else "";
        const e = std.mem.eql;
        var o = Buf.init(1 << 20);
        defer o.free();
        var pb: [256]u8 = undefined;
        if (e(u8, op, "==")) {
            end();
            out.print("== {s}\n", .{arg});
            begin(arg);
        } else if (e(u8, op, "sh")) {
            sh(arg);
        } else if (e(u8, op, "turn")) {
            undo.newTurn();
        } else if (e(u8, op, "cmd")) {
            undo.shellBefore();
            sh(arg);
            undo.shellAfter();
        } else if (e(u8, op, "write")) {
            const s = std.mem.indexOfScalar(u8, arg, ' ').?;
            const p = std.fmt.bufPrint(&pb, "{s}/{s}", .{ d, arg[0..s] }) catch unreachable;
            if (!undo.snapshot(p)) out.print("not saved\n", .{});
            _ = fakeWrite(p, &.{ arg[s + 1 ..], "\n" }, &o);
        } else if (e(u8, op, "note")) {
            var before: [40]u8 = undefined;
            undo.noteSnap();
            const ok = undo.copyLast(&before);
            sh(arg);
            undo.noteSnap();
            var after: [40]u8 = undefined;
            if (ok and undo.copyLast(&after)) undo.appendChanges(&o, &before, &after, &readA);
            out.print("note {}:{s}\n", .{ ok, o.items() });
        } else if (e(u8, op, "undo") or e(u8, op, "from")) {
            const n = if (e(u8, op, "undo")) undo.undo(&fakeWrite, &o) else undo.undoFrom(std.fmt.parseInt(u32, arg, 10) catch unreachable, &fakeWrite, &o);
            out.print("{s} {d}\n", .{ l, n });
            put(&out, o.items(), false);
        } else if (e(u8, op, "nogit")) {
            undo.git = "/nonexistent/git";
        } else if (e(u8, op, "off")) {
            undo.stopShell(arg);
        } else if (e(u8, op, "guard")) {
            sandbox.enforce = true;
            sandbox.root = undo.work;
        } else if (e(u8, op, "race")) {
            undo.race_dir = d;
            undo.race_hook = &undo.swapForLink;
        } else if (e(u8, op, "tree")) {
            show(tree_cmd);
        } else if (e(u8, op, "state")) {
            show(state_cmd);
        } else return 2;
    }
    end();
    // bytes that are not ASCII text as <hh>, so that `expected` can be a literal
    var v = Buf.init(1 << 24);
    for (out.items()) |c| if (c >= 0x80 or (c < 0x20 and c != '\n')) v.print("<{x:0>2}>", .{c}) else v.byte(c);
    sys.writeAll(1, v.items()) catch return 3;
    return 0;
}
