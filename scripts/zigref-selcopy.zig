// Reference output for src/selcopy_tests.blood ("zig 0.16: ..."), from the Zig code itself. Not part
// of any build. Run it as scripts/zigref-agents.zig says, with this file as the root and with
//     sed -i -E 's/^(fn|var) /pub \1 /' selcopy.zig
//     ./root /tmp/ref/d            (an empty d)
// A shell script stands in for wl-paste; the folder is written @D. Change both sides together.
const std = @import("std");
const linux = std.os.linux;
const sys = @import("sys.zig");
const agents = @import("agents.zig");
const selcopy = @import("selcopy.zig");
const Buf = @import("buf.zig").Buf;

var w = Buf.init(1 << 20);
var dir: []const u8 = "";
var fb: [1 << 20]u8 = undefined;
var fifo: i32 = -1;

const stand_in = "#!/bin/sh\necho \"$*\" >> \"$HOME/log\"\nif [ \"$2\" = --watch ]; then exec cat \"$HOME/fifo\"; fi\ncat \"$HOME/sel\"\nexit $(cat \"$HOME/rc\")\n";

fn file(name: []const u8, s: []const u8) void {
    var pb: [600]u8 = undefined;
    const p = std.fmt.bufPrint(&pb, "{s}/{s}", .{ dir, name }) catch unreachable;
    const f = sys.open(p, .{ .ACCMODE = .WRONLY, .CREAT = true, .TRUNC = true, .CLOEXEC = true }, 0o700) catch unreachable;
    sys.writeAll(f, s) catch unreachable;
    sys.close(f);
}
fn show(what: []const u8, g: selcopy.Got) void {
    w.print("{s}: {s}", .{ what, @tagName(g) });
    switch (g) {
        .copy => |t| if (t.len > 40) w.print(" {d}", .{t.len}) else w.print(" [{s}]", .{t}),
        else => {},
    }
    w.print(" busy {d} fd {d} event {d} focus {s} lines {d}\n", .{ @intFromBool(selcopy.busy()), @intFromBool(selcopy.pollFd() >= 0), @intFromBool(sys.event_fd == selcopy.fd), @tagName(agents.focus), selcopy.lines });
}
fn wait() void {
    var p = [1]linux.pollfd{.{ .fd = selcopy.pollFd(), .events = linux.POLL.IN, .revents = 0 }};
    _ = linux.poll(&p, 1, 3000);
}
fn change(s: []const u8) void {
    sys.writeAll(fifo, s) catch unreachable;
    wait();
}
/// Read the selection to its end, as the TUI does.
fn take(what: []const u8) void {
    var g: selcopy.Got = .none;
    while (selcopy.busy() and g == .none) {
        wait();
        g = selcopy.ready(false);
    }
    show(what, g);
    selcopy.done();
}

pub fn main(init: std.process.Init) !void {
    var it = init.minimal.args.iterate();
    _ = it.next();
    dir = it.next().?;
    var hb: [600]u8 = undefined;
    var tb: [600]u8 = undefined;
    const e = [_][*:0]const u8{ try std.fmt.bufPrintZ(&hb, "HOME={s}", .{dir}), try std.fmt.bufPrintZ(&tb, "AWL_TOOL_DIR={s}", .{dir}), "PATH=/usr/bin:/bin", "WAYLAND_DISPLAY=w" };
    file("wl-paste", stand_in);
    for ([_][*:0]const u8{ "TMUX=", "STY=1", "ZELLIJ=0", "AWL_COPY_SELECT=off", "AWL_COPY_SELECT=on" }) |x| {
        const more = e ++ [_][*:0]const u8{x};
        sys.envp = &more;
        w.print("{s} {d} ", .{ x, @intFromBool(selcopy.enabled()) });
        if (x[4] != 'C' or !selcopy.enabled()) selcopy.start(); // nothing starts
        w.print("{d}\n", .{@intFromBool(selcopy.fd >= 0)});
    }
    sys.envp = &e;
    file("rc", "0");
    file("sel", "one é\ntwo");
    var pb: [600]u8 = undefined;
    const p = try std.fmt.bufPrintZ(&pb, "{s}/fifo", .{dir});
    _ = linux.mknod(p, linux.S.IFIFO | 0o600, 0);
    fifo = try sys.open(p, .{ .ACCMODE = .RDWR, .CLOEXEC = true }, 0);
    selcopy.start();
    sys.event_fd = selcopy.pollFd();
    show("start", .none);
    change("12\n");
    show("there at start", selcopy.ready(false));
    change("5\n");
    show("focus unknown", selcopy.ready(false));
    agents.setFocused(true);
    change("5\n");
    show("keys wait", selcopy.ready(true));
    show("read", selcopy.ready(false));
    take("taken");
    show("after", .none);
    change("3\n262145\n");
    show("large", selcopy.ready(false));
    const big = [_]u8{'x'} ** 262145;
    for ([_][]const u8{ big[0..262144], &big, "" }) |s| {
        file("sel", s);
        change("9\n");
        _ = selcopy.ready(false);
        take("size");
        show("after", .none);
    }
    file("sel", "no");
    file("rc", "3");
    change("9\n");
    _ = selcopy.ready(false);
    take("failed");
    file("rc", "0");
    change("9\n");
    show("again", selcopy.ready(false));
    wait(); // it has run
    agents.setFocused(false);
    show("focus out", .none);
    agents.setFocused(true);
    change("9\n");
    show("again", selcopy.ready(false));
    wait(); // it has run
    selcopy.expire();
    show("in time", .none);
    selcopy.cap_until = 1;
    selcopy.expire();
    show("too late", .none);
    change("9\n");
    _ = linux.kill(linux.getpid(), .CONT);
    show("continued", selcopy.ready(false));
    agents.setFocused(true);
    show("focus in", .none);
    sys.close(fifo);
    wait();
    show("gone", selcopy.ready(false));
    selcopy.stop();
    w.add("ran:\n");
    const log = try std.fmt.bufPrint(&pb, "{s}/log", .{dir});
    var i: usize = 0;
    const s = try sys.readFile(log, &fb);
    while (i < s.len) {
        if (std.mem.startsWith(u8, s[i..], dir)) {
            w.add("@D");
            i += dir.len;
        } else {
            w.byte(s[i]);
            i += 1;
        }
    }
    try sys.writeAll(1, w.items());
}
