// The expected text of the test "zig 0.16: options: ..." of src/sandbox_argv_tests.blood, from the Zig
// code itself. Not part of any build. To run it, put it beside the Zig sources in a folder of its own
// that is NOT under /tmp (DIR), with the private functions made visible:
//     cp src/*.zig scripts/zigref-options.zig DIR && cd DIR && sed -i -E 's/^(noinline )?(fn|var|const) /pub \1\2 /' sandbox.zig session.zig && zig run --cache-dir DIR/cache zigref-options.zig
// It makes a home and a project in DIR/tree (left there), and prints for each setting the mounts
// of bubblewrap's command line that name something in the tree, "@" for its path: the rest of the
// line depends on the machine (its sockets). Change both sides together.
const std = @import("std");
const linux = std.os.linux;
const sandbox = @import("sandbox.zig");
const session = @import("session.zig");
const sys = @import("sys.zig");
const Buf = @import("buf.zig").Buf;

const dirs = [_][]const u8{ "", "/h", "/h/.cache", "/h/.cache/zig", "/h/.ssh", "/h/show", "/h/show/in", "/h/.tool", "/h/.tool/bin", "/rw", "/st", "/shadow", "/win", "/h/p", "/h/p/.git", "/h/p/.git/hooks", "/h/p/.git/lfs", "/h/p/.git/worktrees", "/h/p/.git/worktrees/w1", "/h/p/.config", "/h/p/sub", "/h/p/sub/dir" };
const files = [_][2][]const u8{ .{ "/h/.ssh/id", "" }, .{ "/view", "" }, .{ "/h/p/.git/config", "[extensions]\n\tworktreeConfig = true\n" }, .{ "/h/p/.git/worktrees/w1/gitdir", "/nonexistent/w/.git\n" }, .{ "/h/p/.git/worktrees/w1/commondir", "../..\n" }, .{ "/h/p/AGENTS.md", "" }, .{ "/h/p/.config/mise.toml", "" }, .{ "/h/p/sub/secret", "" }, .{ "/h/p/.env", "" } };

var a: sandbox.Args = .{};
var out: Buf = undefined;
var root_b: [3000]u8 = undefined;
var d: []const u8 = "";

fn at(sub: []const u8) [:0]const u8 {
    return std.fmt.allocPrintSentinel(std.heap.page_allocator, "{s}{s}", .{ d, sub }, 0) catch unreachable;
}
fn put(s: []const u8) void {
    out.byte(' ');
    if (std.mem.startsWith(u8, s, d)) {
        out.byte('@');
        out.add(s[d.len..]);
    } else out.add(s);
}
fn show(name: []const u8) void {
    out.print("{s}\n", .{name});
    var i: usize = 1;
    while (i < a.n) {
        const how = std.mem.span(a.v[i].?);
        const n: usize = if (std.mem.endsWith(u8, how, "bind") or std.mem.endsWith(u8, how, "-data")) 2 else if (std.mem.startsWith(u8, how, "--unshare") or std.mem.eql(u8, how, "--new-session") or std.mem.eql(u8, how, "--die-with-parent")) 0 else 1;
        if (n > 0 and std.mem.startsWith(u8, std.mem.span(a.v[i + n].?), d)) {
            out.add(how);
            if (std.mem.endsWith(u8, how, "-data")) put("N") else if (n == 2) put(std.mem.span(a.v[i + 1].?));
            put(std.mem.span(a.v[i + n].?));
            out.byte('\n');
        }
        i += n + 1;
    }
}

pub fn main() !void {
    var cb: [2000]u8 = undefined;
    _ = linux.getcwd(&cb, cb.len);
    d = try std.fmt.bufPrint(&root_b, "{s}/tree", .{std.mem.sliceTo(&cb, 0)});
    out = Buf.init(1 << 20);
    for (dirs) |x| _ = linux.mkdir(at(x), 0o700);
    for (files) |f| {
        const fd = try sys.open(at(f[0]), .{ .ACCMODE = .WRONLY, .CREAT = true }, 0o600);
        try sys.writeAll(fd, f[1]);
        sys.close(fd);
    }
    sandbox.enforce = true;
    sandbox.testHome(at("/h"), at("/h/p"), &.{ std.fmt.allocPrintSentinel(std.heap.page_allocator, "PATH=/bin:{s}/h/.tool/bin", .{d}, 0) catch unreachable });
    sandbox.gitdir = at("/h/p/.git");
    sandbox.options(&a, false);
    show("plain");

    a = .{};
    sandbox.ro_root = true;
    sandbox.extra_rw = at("/shadow");
    sandbox.options(&a, true);
    show("read-only");

    a = .{};
    sandbox.ro_root = false;
    sandbox.extra_rw = "";
    sandbox.testHome(at("/h"), at("/h/p"), &.{ std.fmt.allocPrintSentinel(std.heap.page_allocator, "AWL_SANDBOX_WRITE={s}/rw", .{d}, 0) catch unreachable, std.fmt.allocPrintSentinel(std.heap.page_allocator, "AWL_SANDBOX_HOME={s}/h/show:{s}/h/.ssh", .{ d, d }, 0) catch unreachable });
    sandbox.sessions = at("/st");
    session.view_path = at("/view");
    sys.envp = &.{"AWL_SANDBOX_HIDE=.env:sub/dir:sub/secret"};
    var wb: [500]u8 = undefined;
    if (sandbox.findHidden(&wb)) |why| out.print("{s}\n", .{why});
    sys.envp = &.{};
    sandbox.wsl[0] = at("/win");
    sandbox.wsl_n = 1;
    sandbox.locks[0] = at("/rw");
    sandbox.locks[1] = at("/h/p/sub");
    sandbox.n_locks = 2;
    sandbox.options(&a, false);
    show("hidden, shown, locked");
    try sys.writeAll(1, out.items());
}
