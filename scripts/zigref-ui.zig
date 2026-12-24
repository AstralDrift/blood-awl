// Reference output for src/ui_diff_tests.blood, from the Zig code itself: units 1, 5 and 6 of awl.ui
// (theme, output, tool calls, questions, notes). Not part of any build. It calls private functions of
// ui.zig, so it runs on a copy with every top-level name made public:
//     mkdir /tmp/ref && cp src/*.zig scripts/zigref-ui.zig /tmp/ref && cd /tmp/ref
//     sed -i -E 's/^(fn|var) /pub \1 /; s/^    fn /    pub fn /; s/^const Held /pub const Held /' ui.zig
//     mkdir home && zig build-exe --cache-dir c -OReleaseSmall zigref-ui.zig && ./zigref-ui home 2> out
// The program makes fd 1 a pty of its own, whose window it resizes; the report goes to stderr. The
// Blood test redoes the same steps and pins the length of `out` and its FNV-1a (see zigref-diff.zig).
// Change both sides together.
const std = @import("std");
const linux = std.os.linux;
const Buf = @import("buf.zig").Buf;
const sys = @import("sys.zig");
const ui = @import("ui.zig");
const look = @import("look.zig");
const tools = @import("tools.zig");
const screen = @import("screen.zig");
const redact = @import("redact.zig");

var x: u64 = 43;
fn rnd() u64 {
    x = x *% 6364136223846793005 +% 1442695040888963407;
    return x >> 33;
}
const key1 = "gh" ++ "p_" ++ "Q7d9KfL2mN4pR6sT8vW0xY2zA4bC6eG8hJ0k";
const frags = [_][]const u8{
    "make ",     "wheel ",     "漢字",        "é",      "\t",        "\x1b[31m",   "\n",          " ",         "215 lines", "exit 1",    "\r",
    "rg ",       "ls ",        "\x1b]0;t\x07", "&& ",    "; ",        "| ",         "echo 'a; b' ", "\"q\" ",    "\\\"",      "$(x) ",     "> f ",
    "2>&1 ",     "Error: x",   "failed\n",    "\n\n",   "/home/u/p/src/a.zig ", "/home/u/p ", "\u{200b}", "\xff",  "\xe6\xbc",  "\u{9b}",    "\x07",
    "\u{202e}",  "\x7f",       "🚀",          "e\u{301}", "```\n",    "**b** ",     "# h\n",       "- item\n",  "`c` ",      "a_very_long_word_that_does_not_fit_in_a_narrow_window ", key1,
    "x = 1\n",   "def f(a):\n", "    return a\n", "// c\n", "\x1b\\",  "\xc2",      "\u{a0}",      "                                             ", "\n \n \n\n", "/", "!", "&",
};
fn text(o: *Buf, n: u64) void {
    o.truncate(0);
    for (0..rnd() % (n + 1)) |_| o.add(frags[rnd() % frags.len]);
}
fn pick(comptime n: usize, l: [n][]const u8) []const u8 {
    return l[rnd() % n];
}
fn b01(v: bool) u8 {
    return @intFromBool(v);
}

var out = Buf.init(1 << 28);
var cap = Buf.init(1 << 22);
var where: u64 = 0;
fn setup() void {
    const d = rnd() % 5;
    ui.color = d != 0;
    ui.no_color = d == 4;
    look.mono = d == 4;
    if (d == 2) look.pretend(.{ 26, 27, 38 }, .{ 169, 177, 214 }) else if (d == 3) look.pretend(.{ 250, 250, 245 }, .{ 40, 40, 50 }) else look.pretend(null, .{ 200, 200, 200 });
    const cols = ([_]u16{ 80, 100, 140, 60, 59, 40, 30, 20, 13, 12, 11, 8, 7 })[rnd() % 13];
    const rows = ([_]u16{ 24, 50, 100, 30, 12, 8, 4, 1 })[rnd() % 8];
    var ws = std.posix.winsize{ .row = rows, .col = cols, .xpixel = 0, .ypixel = 0 };
    if (linux.errno(linux.ioctl(1, linux.T.IOCSWINSZ, @intFromPtr(&ws))) != .SUCCESS) @panic("winsize");
    ui.view = ([_]ui.View{ .normal, .compact, .detailed, .behind })[rnd() % 4];
    ui.above = ([_]ui.Entry{ .blank, .row, .open })[rnd() % 3];
    redact.on = rnd() % 2 == 0;
    ui.cwd = if (rnd() % 2 == 0) "/home/u/p" else "";
    where = rnd() % 3;
    ui.capture = if (where == 0) &cap else null;
    ui.holding = where == 1;
    screen.on = where == 2;
}
fn take() void {
    ui.flush();
    if (where == 0) {
        out.add(cap.items());
        cap.truncate(0);
    } else if (where == 1) ui.held_out.out(&out) else if (where == 2) {
        out.add(screen.all());
        screen.reset();
    }
    out.print("\n[{d} {d}]\n", .{ @intFromEnum(ui.above), ui.out_col });
}

const none: [2][]const u8 = .{ "", "" };
var t1 = Buf.init(1 << 20);
var t2 = Buf.init(1 << 20);
var t3 = Buf.init(1 << 20);
var t4 = Buf.init(1 << 20);

fn question() void {
    tools.ask_tool = pick(5, .{ "bash", "write", "edit", "srv__do", "" });
    tools.mode = .ask;
    if (rnd() % 2 == 0) {
        const most: u64 = if (rnd() % 3 == 0) 200 else 30;
        text(&t1, most);
        text(&t2, most);
        ui.diff(pick(3, .{ "a.py", "src/b.zig", "漢.txt" }), if (rnd() % 3 == 0) null else t1.items(), t2.items(), true);
    }
    if (rnd() % 3 == 0) {
        t3.truncate(0);
        t3.add("src/a file.py");
    } else text(&t3, 14);
    text(&t4, 4);
    const all = [_]ui.Key{ .{ .key = "y", .short = "yes", .long = "yes, this once" }, .{ .key = "n", .short = "no", .long = "no, and say what to do instead" }, .{ .key = "a", .short = "always", .long = "yes, and do not ask again for commands that start with make" }, .{ .key = "p", .short = "project", .long = "yes, for this project: 漢字" } };
    const once = 1 + rnd() % 3;
    var q = ui.Question{ .text = t3.items(), .why = t4.items(), .once = all[0..once], .wider = all[once .. once + rnd() % (5 - once)] };
    if (rnd() % 8 == 0) q.whole = true;
    var b = Buf.init(1 << 22);
    defer b.free();
    for (0..1 + rnd() % 3) |i| {
        ui.ask(q);
        ui.askKeys();
        if (i == 1) ui.askHint("hint");
        const a = ui.question.?;
        out.print("\n?{d} {d}{d}{d}{d} {d} {s} ", .{ @intFromEnum(a.form), b01(a.whole), b01(a.left_out), b01(a.tall), b01(a.printed), a.above, a.hint });
        for ("nysa") |k| out.print("{d}", .{b01(ui.offers(k))});
        b.truncate(0);
        ui.askBlock(&b, &a, ui.width());
        out.print(" {d}\n", .{b.len});
        out.add(b.items());
        take();
        if (rnd() % 2 == 0) ui.askWhole();
    }
    ui.answered();
    take();
}

fn say() void {
    ui.oneshot = rnd() % 4 == 0;
    defer ui.oneshot = false;
    text(&t1, 10);
    const s = t1.items();
    const n = rnd();
    switch (rnd() % 8) {
        0 => ui.note("{s}", .{s}),
        1 => ui.noteAs(false, "banner {s} {d}", .{ s, n }),
        2 => ui.warn("{s}: {d}", .{ s, n }),
        3 => ui.err("cannot {s}: {d}", .{ s, n }),
        4 => ui.raw(s),
        5 => ui.gap(),
        6 => ui.interrupted(),
        else => {
            ui.err("{s}", .{"short"});
            ui.warn("a", .{});
            ui.note("b", .{});
        },
    }
    take();
}

const statuses = [_]@TypeOf(tools.verdict.status){ null, null, null, .ok, .failed, .timeout, .background, .interrupted, .refused, .declined, .invalid, .unknown, .skipped, .cut };
fn call() void {
    tools.verdict = .{};
    tools.mode = .ask;
    ui.oneshot = rnd() % 12 == 0;
    defer ui.oneshot = false;
    const name = pick(12, .{ "bash", "bash", "bash", "read", "write", "edit", "agent", "todo", "srv__do", "__x", "", "a_name_that_is_much_longer_than_forty_eight_bytes_really" });
    t1.truncate(0);
    switch (rnd() % 8) {
        0 => t1.add("make"),
        1 => t1.add("rg foo src"),
        2 => t1.add("a.py (12 lines)"),
        3 => t1.add("&sleep 9"),
        4 => t1.add("make\nls\n"),
        else => text(&t1, 8),
    }
    ui.backgrounded = rnd() % 4 == 0;
    if (rnd() % 6 == 0) ui.userTool(t1.items()) else ui.tool(name, t1.items());
    take();
    if ((std.mem.eql(u8, name, "write") or std.mem.eql(u8, name, "edit")) and rnd() % 4 > 0) {
        const most: u64 = if (rnd() % 3 == 0) 200 else 40;
        text(&t2, most);
        text(&t3, most);
        if (rnd() % 3 == 0) {
            t3.truncate(0);
            t3.add(t2.items());
            t3.add("one more\n");
        }
        ui.diff("a.py", if (rnd() % 3 == 0) null else t2.items(), t3.items(), false);
    }
    tools.verdict.status = statuses[rnd() % statuses.len];
    tools.notes.truncate(0);
    t4.truncate(0);
    tools.own_at = 0;
    if (rnd() % 8 == 0) {
        tools.addEnd(.{ .id = 7, .code = @intCast(rnd() % 3), .ms = rnd() % 100000 }, t1.items());
        t4.add("[background job 7 (x) exited with code 2; output in /tmp/x]\n");
        tools.own_at = t4.len;
    }
    if (rnd() % 10 == 0) t4.add("Checklist (current):\n[x] one\n[>] two 漢\n[ ] three\n[-] four\n(1/4 done)");
    if (rnd() % 10 == 0) t4.add(pick(2, .{ "started background job 3 (pid 14); output", "started background agent 12; it" }));
    text(&t2, if (rnd() % 4 == 0) 60 else 9);
    t4.add(t2.items());
    if (rnd() % 8 == 0) t4.add("(no output)");
    if (rnd() % 3 == 0) {
        tools.said_to = t4.len;
        if (rnd() % 3 == 0) tools.said_to = rnd() % 200;
    } else tools.said_to = null;
    if (rnd() % 2 == 0) t4.add(pick(8, .{
        "\n[exit 2]",                                                                                        "[exit 1]",
        "\n[timed out after 30 s; killed]",                                                                  "\n[still running after 3 s: background job 7 (pid 9)]",
        "\n[subagent: 1 requests, 1234 tokens in, 10 out; session /tmp/x.jsonl]", "\n[subagent: 12 requests, 1234567 tokens in, 98765 out]",
        "\n[subagent: x requests, 1 tokens in, 1 out]",                                                      "\n[awl changed a.py]",
    }));
    for (0..rnd() % 3) |_| tools.notes.print("{s}\n", .{pick(7, .{ "[lines 2-3 of 4; use offset=4 to continue]", "[still running after 3 s: background job 7 (pid 9)]", "[a process it started goes on (background job 12)]", "[sandbox stopped a write to /x]", "[awl changed a.py]", "plain", "[still running after 3 s, no number" })});
    if (rnd() % 12 == 0) {
        t4.truncate(0);
        t4.add("\n[exit 1]");
        tools.said_to = null;
    }
    ui.tool_t0 = 0;
    const ok = rnd() % 2 == 0;
    ui.toolOutput(t4.items(), ok, ([_]u64{ 0, 49, 580, 61000, 4000000 })[rnd() % 5]);
    take();
    out.print("{d} {d} {d} {d} {d} {d}", .{ ui.calls, ui.turn_plus, ui.turn_minus, ui.kept_n, ui.kept_no, ui.kept.len });
    if (ui.kept_n > 0) out.print(" {d}{d}\n", .{ b01(ui.kept_at[ui.kept_n - 1].answer), b01(ui.kept_at[ui.kept_n - 1].styled) });
    if (rnd() % 4 == 0) {
        ui.expand(if (rnd() % 2 == 0) 0 else ui.kept_no -| rnd() % 5);
        take();
    }
}

fn ended() void {
    ui.oneshot = rnd() % 8 == 0;
    defer ui.oneshot = false;
    t1.truncate(0);
    for (0..1 + rnd() % 4) |_| {
        const id = 1 + rnd() % 5;
        const agent = rnd() % 2 == 0;
        text(&t2, 5);
        if (rnd() % 5 > 0) tools.addEnd(.{ .id = @intCast(id), .agent = agent, .how = switch (rnd() % 5) { 0 => .exited, 1 => .stopped, 2 => .ended, 3 => .done, else => .failed }, .code = @intCast(rnd() % 3), .ms = rnd() % 5000 }, t2.items());
        t1.print("[background {s} {d} (x) is over]\n", .{ if (agent) "agent" else "job", id });
        text(&t2, 6);
        if (rnd() % 2 == 0) t1.add(t2.items());
        t1.byte('\n');
    }
    ui.background(t1.items());
    take();
}

fn facts() void {
    if (rnd() % 8 > 0) ui.view = .behind;
    text(&t1, 3);
    const big = ([_]u64{ 10, 2000, 3000000 })[rnd() % 3];
    const in = rnd() % big;
    const cached = if (rnd() % 2 == 0) 0 else rnd() % big;
    const n = rnd() % big;
    const limit = if (rnd() % 4 == 0) 0 else 1 + rnd() % 400000;
    const ms = rnd() % 100000;
    const first = rnd() % 50000;
    const last = rnd() % 90000;
    ui.requestFacts(.{ .purpose = pick(4, .{ "", "turn", "compact", "much too long" }), .in = in, .cached = cached, .out = n, .estimated = rnd() % 2 == 0, .limit = limit, .ms = ms, .first_ms = if (rnd() % 3 == 0) null else first, .last_ms = last, .failed = if (rnd() % 4 == 0) t1.items() else null });
    take();
}

fn over() void {
    ui.oneshot = rnd() % 12 == 0;
    defer ui.oneshot = false;
    if (rnd() % 2 == 0) {
        ui.calls = rnd() % 3;
        ui.turn_plus = rnd() % 200;
        ui.turn_minus = rnd() % 3;
    }
    const secs = @as(f64, @floatFromInt(rnd() % ([_]u64{ 1200, 100000, 1000000 })[rnd() % 3])) / 100.0;
    ui.status(([_]ui.End{ .done, .stopped, .failed, .steps, .deadline, .budget })[rnd() % 6], secs, rnd() % 3, pick(2, .{ "", "3 requests · 12k tokens" }));
    take();
}

fn texts() void {
    text(&t1, 12);
    const s = t1.items();
    var b: [400]u8 = undefined;
    out.print("S[{s}]", .{ui.shorten(s, b[0 .. rnd() % 400])});
    out.print("C[{s}]", .{ui.cut(s, rnd() % 200)});
    if (ui.lastCodeBlock(s)) |c| out.print("B[{s}]", .{c});
    out.print("P{d}", .{b01(ui.plainAscii(s))});
    t2.truncate(0);
    const w = rnd() % 100;
    out.print("R{d}[", .{ui.askRows(&t2, s, w)});
    out.add(t2.items());
    out.print("]W{s}]", .{ui.outRow(s, w)});
    ui.out_esc = .none;
    ui.trackCol(s);
    out.print("T{d} {d}\n", .{ ui.out_col, @intFromEnum(ui.out_esc) });
    if (rnd() % 20 == 0) {
        ui.capture = &cap;
        for (0..rnd() % 4000) |_| t1.add(frags[rnd() % frags.len]);
        ui.clipboard(t1.items());
        out.add(cap.items());
        cap.truncate(0);
        ui.capture = if (where == 0) &cap else null;
    }
}

fn echo() void {
    text(&t1, 14);
    t2.truncate(0);
    if (rnd() % 4 == 0) t2.add(pick(2, .{ "/", "!" }));
    t2.add(t1.items());
    ui.userEcho(t2.items());
    take();
}

fn theme() void {
    t1.truncate(0);
    for (0..rnd() % 9) |_| {
        t1.add(pick(8, .{ "accent", "foreground", "red", "green", "yellow", "blue", " cyan ", "magenta" }));
        t1.add(pick(3, .{ " = \"", "=", " =\t\"#" }));
        t1.add(pick(8, .{ "#7aa2f7", "00ff0a", "##123456", "12345", "gg0000", "1_2_3_", "+abcde", "FFffFF" }));
        t1.add(pick(3, .{ "\"\n", "\n", " \n" }));
    }
    const fd = sys.open("home/.local/state/omarchy/current/theme/colors.toml", .{ .ACCMODE = .WRONLY, .CREAT = true, .TRUNC = true }, 0o600) catch @panic("open");
    sys.writeAll(fd, t1.items()) catch @panic("write");
    sys.close(fd);
    ui.loadTheme();
    out.print("T {s}a{s}f{s}r{s}g{s}y{s}m{s}", .{ ui.accent(), ui.fg(), ui.red(), ui.green(), ui.yellow(), ui.muted(), ui.plain() });
    for (std.enums.values(look.Role)) |r| out.print("{s}{s}", .{ ui.sty(r), ui.styBold(r) });
    out.byte('\n');
}

fn holds() void {
    for (0..40) |_| {
        var h = ui.Held{};
        for (0..rnd() % 12) |_| {
            text(&t1, 20);
            const n = rnd() % 200000;
            t2.truncate(0);
            while (t2.len < n) {
                t2.add(t1.items());
                t2.add("0123456789");
            }
            if (rnd() % 3 > 0) t2.byte('\n');
            h.add(t2.items());
        }
        h.out(&out);
    }
}

/// Files too large to be diffed whole: the part around the change.
fn large() void {
    var a = Buf.init(8 << 20);
    var b = Buf.init(8 << 20);
    for (0..12) |i| {
        setup();
        tools.mode = .ask;
        out.print("\n== large {d}\n", .{i});
        a.truncate(0);
        b.truncate(0);
        const n = 15000 + rnd() % 60000;
        const at = rnd() % n;
        for (0..n) |k| {
            a.print("line {d} of a large file\n", .{k});
            if (k == at) b.print("line {d} is new\n", .{k}) else b.print("line {d} of a large file\n", .{k});
        }
        if (i % 3 == 0) b.add("the end");
        if (i == 5) {
            b.truncate(0);
            b.add(a.items());
        }
        ui.change_rows.truncate(0);
        ui.diff("a.txt", a.items(), b.items(), i % 2 == 0);
        if (ui.change) |c| out.print("{d} {d} {d} {d} {d}", .{ c.first, c.old.len, c.new_text.len, c.masked.len, c.masked_new.len });
        if (i % 2 == 1) ui.toolOutput("wrote it", true, 0);
        out.add(ui.change_rows.items());
        ui.dropChange();
        take();
    }
}

/// Numbers no server should send.
fn extreme() void {
    const m = std.math.maxInt(u64);
    const big = [_]u64{ m, m / 2, m / 100 + 1, 1 << 63, m - 1, 1 << 60 };
    for (0..200) |_| {
        setup();
        ui.view = .behind;
        const in = big[rnd() % 6];
        const cached = big[rnd() % 6];
        const n = big[rnd() % 6];
        const limit = 1 + rnd();
        const ms = big[rnd() % 6];
        const first = big[rnd() % 6];
        const last = big[rnd() % 6];
        ui.requestFacts(.{ .purpose = "turn", .in = in, .cached = cached, .out = n, .estimated = false, .limit = limit, .ms = ms / 1000, .first_ms = first, .last_ms = last, .failed = null });
        take();
    }
}

/// Straight to the terminal's fds, each a file here.
fn direct() void {
    const flags: linux.O = .{ .ACCMODE = .RDWR, .CREAT = true, .TRUNC = true };
    const f1 = sys.open("home/fd1", flags, 0o600) catch @panic("fd1");
    const f2 = sys.open("home/fd2", flags, 0o600) catch @panic("fd2");
    const keep = [2]sys.fd_t{ @intCast(linux.dup(1)), @intCast(linux.dup(2)) };
    for (0..600) |i| {
        _ = linux.dup2(keep[0], 1);
        setup();
        out.print("\n== direct {d}\n", .{i});
        where = 3;
        ui.capture = null;
        ui.holding = false;
        screen.on = false;
        ui.floor = rnd() % 5;
        _ = linux.dup2(f1, 1);
        _ = linux.dup2(f2, 2);
        switch (rnd() % 5) {
            0 => say(),
            1 => call(),
            2 => echo(),
            3 => ended(),
            else => {
                text(&t1, 9);
                ui.write(t1.items());
                ui.clipboard(t1.items());
            },
        }
        out.print("{d}", .{ui.floor});
    }
    _ = linux.dup2(keep[0], 1);
    _ = linux.dup2(keep[1], 2);
    for ([_][]const u8{ "home/fd1", "home/fd2" }) |p| {
        const n = sys.readFile(p, file[0..]) catch @panic("read");
        out.print("\n== {d}\n", .{n.len});
        out.add(n);
    }
}
var file: [4 << 20]u8 = undefined;

pub fn main(init: std.process.Init) !void {
    var it = init.minimal.args.iterate();
    _ = it.next();
    var hb: [512]u8 = undefined;
    const home: []const u8 = it.next().?;
    if (!std.mem.eql(u8, home, "home")) return error.Home;
    var zb: [512]u8 = undefined;
    for ([_][]const u8{ "/.local", "/state", "/omarchy", "/current", "/theme" }, 0..) |_, i| {
        const parts = "home/.local/state/omarchy/current/theme";
        var end: usize = 0;
        for (0..i + 2) |_| end = std.mem.indexOfScalarPos(u8, parts, end + 1, '/') orelse parts.len;
        _ = linux.mkdirat(linux.AT.FDCWD, sys.z(&zb, parts[0..end]), 0o700);
    }
    const env = try std.fmt.bufPrintZ(&hb, "HOME={s}", .{home});
    sys.envp = &.{env};
    const pty = try sys.open("/dev/ptmx", .{ .ACCMODE = .RDWR, .NOCTTY = true }, 0);
    _ = linux.dup2(pty, 1);
    for (0..2000) |i| {
        setup();
        out.print("\n== {d}\n", .{i});
        switch (rnd() % 16) {
            0, 1, 2 => question(),
            3, 4 => say(),
            5, 6, 7, 8, 9 => call(),
            10 => ended(),
            11 => facts(),
            12 => over(),
            13 => texts(),
            14 => echo(),
            else => theme(),
        }
    }
    setup();
    holds();
    large();
    extreme();
    direct();
    try sys.writeAll(2, out.items());
}
