// Reference output for src/dash_diff_tests.blood, from the Zig code itself: the whole ← view on a pty.
// Not part of any build. It calls private functions, so it runs on a copy with the names made public,
// built as awl ships:
//     mkdir /tmp/ref && cp src/*.zig scripts/zigref-dash.zig /tmp/ref && cd /tmp/ref
//     sed -i -E 's/^(fn|var) /pub \1 /; s/^const (Job|Sub|Kid|Row|spinner)\b/pub const \1/; s/^    fn /    pub fn /' dash.zig tools.zig agents.zig ui.zig
//     zig build-exe --cache-dir c -OReleaseSmall zigref-dash.zig
//     ./zigref-dash [FIRST WORLDS]            the length and FNV-1a the Blood test pins (0 40)
//     ./zigref-dash FIRST WORLDS x > out      the output itself, to compare
// Each world is a folder of made-up sessions (status files of agents that run, wait, failed or whose
// owner died, long and wide titles, damaged files), shell jobs with their logs, a window size and
// colours; keys, pasted and typed text, changed files, new sizes and the kid rows follow. A child
// draws on a pty and writes what it sees of the state there too; the parent reads it all and puts one
// spinner frame for all of them. Times are made so that a second more or less does not show. The Blood
// test redoes the same steps with the same generator (awl.zigref.Lcg). Change both sides together.
const std = @import("std");
const linux = std.os.linux;
const Buf = @import("buf.zig").Buf;
const jstr = @import("buf.zig").str;
const sys = @import("sys.zig");
const ui = @import("ui.zig");
const look = @import("look.zig");
const tools = @import("tools.zig");
const agents = @import("agents.zig");
const agent = @import("agent.zig");
const session = @import("session.zig");
const screen = @import("screen.zig");
const redact = @import("redact.zig");
const dash = @import("dash.zig");

var x: u64 = 0;
fn rnd() u64 {
    x = x *% 6364136223846793005 +% 1442695040888963407;
    return x >> 33;
}
const key1 = "gh" ++ "p_" ++ "Q7d9KfL2mN4pR6sT8vW0xY2zA4bC6eG8hJ0k";
const frags = [_][]const u8{
    "make ",     "wheel ",     "漢字",        "é",      "\t",        "\x1b[31m",   "\n",          " ",         "215 lines", "exit 1",    "\r",
    "rg ",       "ls ",        "\x1b]0;t\x07", "&& ",    "; ",        "| ",         "echo 'a; b' ", "\"q\" ",    "\\\"",      "$(x) ",     "> f ",
    "2>&1 ",     "Error: x",   "failed\n",    "\n\n",   "/w/proj/src/a.zig ", "/w/proj ", "\u{200b}", "\xff",  "\xe6\xbc",  "\u{9b}",    "\x07",
    "\u{202e}",  "\x7f",       "🚀",          "e\u{301}", "```\n",    "**b** ",     "## h\n",      "- item\n",  "`c` ",      "a_very_long_word_that_does_not_fit_in_a_narrow_window ", key1,
    "x = 1\n",   "#206 ",      "    return a\n", "\x00",  "\x1b\\",  "\xc2",       "\u{a0}",      "                                             ", "\n \n \n\n", "/", "the scheduler ", "  ×3",
};
var tb: [4]Buf = .{ Buf.init(1 << 20), Buf.init(1 << 20), Buf.init(1 << 20), Buf.init(1 << 20) };
fn text(k: usize, n: u64) []const u8 {
    const o = &tb[k];
    o.truncate(0);
    for (0..rnd() % (n + 1)) |_| o.add(frags[rnd() % frags.len]);
    return o.items();
}
fn pick(comptime n: usize, l: [n][]const u8) []const u8 {
    return l[rnd() % n];
}

var root: []const u8 = "";
var dir: []const u8 = "";
var base: i64 = 0;
var child: i32 = 0; // sleeps: the owner of every status file, and the shell jobs that run
var zombie: i32 = 0;
var info = Buf.init(1 << 20);
var file = Buf.init(1 << 24);
var fds: [64]i32 = [_]i32{-1} ** 64;
var n_files: usize = 0;
var c0: []const u8 = "";

var pb: [4][600]u8 = undefined;
fn nm(i: u64) []const u8 {
    return std.fmt.bufPrint(&pb[0], "20260101-{d:0>6}-7.jsonl", .{i * 3}) catch unreachable;
}
fn at(name: []const u8) []const u8 {
    return std.fmt.bufPrint(&pb[1], "{s}/{s}", .{ dir, name }) catch unreachable;
}
fn side(i: u64, ext: []const u8) []const u8 {
    return agents.sidecar(at(nm(i)), ext, &pb[2]);
}
fn put(path: []const u8, s: []const u8) void {
    const f = sys.open(path, .{ .ACCMODE = .WRONLY, .CREAT = true, .TRUNC = true, .CLOEXEC = true }, 0o600) catch @panic("put");
    sys.writeAll(f, s) catch @panic("put");
    sys.close(f);
}
fn age(path: []const u8, more: i64) void {
    const k = rnd();
    const off: i64 = switch (rnd() % 6) {
        0 => -100000, // later than now
        1, 2 => @intCast(k % 58 * 60 + 85),
        3, 4 => @intCast(k % 22 * 3600 + 3700),
        else => @intCast(k % 90 * 86400 + 90000),
    };
    var zb: [600]u8 = undefined;
    const ts = [2]linux.timespec{ .{ .sec = base - off - more, .nsec = 0 }, .{ .sec = base - off - more, .nsec = 0 } };
    _ = linux.utimensat(linux.AT.FDCWD, sys.z(&zb, path), &ts, 0);
}
/// `s` as a JSON string; now and then as it is, between quotes.
fn js(o: *Buf, s: []const u8) void {
    if (rnd() % 8 == 0) {
        o.byte('"');
        o.add(s);
        o.byte('"');
    } else jstr(o, s);
}
fn folder(k: u64) []const u8 {
    return switch (k % 6) {
        0 => "/w/proj",
        1 => std.fmt.bufPrint(&pb[3], "{s}/proj", .{root}) catch unreachable,
        2 => "/w/proj/sub/漢字/very/long/path/name/that/goes/on/and/on/for/a/while/and/then/some",
        3 => "/",
        4 => root,
        else => "",
    };
}

fn call(o: *Buf) void {
    o.add("{\"id\":\"c1\",\"type\":\"function\",\"function\":{\"name\":\"");
    o.add(pick(5, .{ "bash", "read", "edit", "srv__a_tool_with_a_name_of_more_than_forty_bytes", "grep" }));
    o.add("\",\"arguments\":");
    var a = Buf.init(1 << 18);
    defer a.free();
    a.add("{\"");
    a.add(pick(8, .{ "command", "path", "pattern", "file_path", "cmd", "filename", "content", "script" }));
    a.add("\":");
    js(&a, text(1, 8));
    if (rnd() % 3 == 0) a.add(",\"path\":\"/w/proj/x/y.zig\"");
    a.add("}");
    jstr(o, a.items());
    o.add("}}");
}
fn line(o: *Buf, bare: bool) void {
    switch (rnd() % 10) {
        0, 1 => {
            o.add("{\"role\":\"user\",\"content\":");
            js(o, text(0, 14));
            o.add("}\n");
        },
        2, 3 => {
            o.add("{\"role\":\"assistant\",\"content\":");
            js(o, text(0, 40));
            o.add("}\n");
        },
        4, 5, 6 => {
            const from = o.len;
            o.add("{\"role\":\"assistant\",\"content\":");
            js(o, text(0, 3));
            if (!bare) {
                o.add(",\"tool_calls\":[");
                for (0..1 + rnd() % 3) |i| {
                    if (i > 0) o.byte(',');
                    call(o);
                }
                o.byte(']');
            }
            o.add("}\n");
            const n = o.len - from;
            for (0..rnd() % 3) |_| {
                const dst = o.extend(n);
                @memcpy(dst, o.items()[o.len - 2 * n ..][0..n]);
            }
        },
        7 => {
            o.add("{\"role\":\"user\",\"content\":[{\"type\":\"text\",\"text\":");
            js(o, text(0, 10));
            o.add("},{\"type\":\"image_url\"}]}\n");
        },
        8 => o.add(text(0, 6)),
        else => o.add("{\"awl\":\"start\",\"t\":\"2026-12-12T16:14:35.815Z\",\"how\":\"new\"}\n{\"role\":\"tool\",\"content\":\"done\"}\n"),
    }
}
fn made(i: u64, k: u64) void {
    const o = &file;
    o.truncate(0);
    const cwd = if (rnd() % 4 != 0) c0 else folder(rnd());
    const damaged = rnd() % 14 == 0;
    if (damaged) o.add(text(0, 6)) else {
        o.add("{\"awl\":\"0.6.0\",\"model\":");
        jstr(o, pick(4, .{ "qwen3.6-35b", "", "vendor/a-model-with-a-very-long-name-that-goes-on-漢字", "m\x1b[31m" }));
        if (cwd.len > 0) {
            o.add(",\"cwd\":");
            jstr(o, cwd);
        }
        if (rnd() % 3 == 0) {
            o.add(",\"parent\":\"/x/y/");
            o.add(nm(rnd() % (n_files + 1)));
            o.byte('"');
        }
        o.byte('}');
    }
    o.byte('\n');
    const bare = damaged or cwd.len == 0; // Zig loops on an empty folder name
    if (rnd() % 3 == 0) o.add("{\"awl\":\"start\",\"t\":\"2026-12-12T16:14:35.815Z\",\"how\":\"new\"}\n");
    if (rnd() % 6 != 0) {
        o.add("{\"role\":\"user\",\"content\":");
        js(o, text(0, 7));
        o.add("}\n");
    }
    if (k % 16 == 5 and i == 0) for (0..9000) |n| o.print("{{\"role\":\"assistant\",\"content\":\"line {d} of a long session\"}}\n", .{n});
    for (0..rnd() % 7) |_| line(o, bare);
    switch (rnd() % 5) {
        0, 1, 2 => {
            o.print("{{\"awl\":\"end\",\"ms\":{d},\"outcome\":\"{s}\"", .{ rnd() % (([_]u64{ 60000, 4000000, 90000000, 9223372036854775807 })[rnd() % 4]), pick(6, .{ "done", "cancelled", "deadline", "error", "max_steps", "" }) });
            if (rnd() % 2 == 0) {
                o.add(",\"error\":");
                js(o, text(0, 9));
            }
            o.add("}\n");
        },
        3 => o.add("{\"role\":\"assistant\",\"content\":\"cut he"),
        else => {},
    }
    put(at(nm(i)), o.items());
    age(at(nm(i)), 0);
    if (rnd() % 5 == 0) put(side(i, ".title"), text(0, 9));
    if (rnd() % 3 != 0) live(i);
}
/// Unlocked as well: an agent being started holds the same open file for a moment.
fn gone(f: *i32) void {
    _ = linux.flock(f.*, 8);
    sys.close(f.*);
    f.* = -1;
}
fn live(i: u64) void {
    const o = &file;
    o.truncate(0);
    const pid = switch (rnd() % 6) {
        0 => 0,
        1 => -5,
        else => child,
    };
    const kind = rnd() % 5; // 0: another terminal, 1: a subagent (its pid may be shown, so it is not ours)
    const shown = if (kind == 0) 4242 else if (kind == 1) @min(pid, 0) else pid;
    if (shown > 0) o.print("{{\"pid\":{d:0>7}", .{@as(u32, @intCast(shown))}) else o.print("{{\"pid\":{d}", .{shown}); // as long on every run
    o.print(",\"kind\":\"{s}\",\"state\":\"{s}\"", .{ if (kind == 0) "tui" else if (kind == 1) "sub" else "bg", pick(10, .{ "running", "waiting", "running", "waiting", "idle", "done", "failed", "stopped", "timed_out", "" }) });
    const when: i64 = if (rnd() % 2 == 0) base + 5000 else base - @as(i64, @intCast(rnd() % 40 * 3600 + rnd() % 60 * 60 + 3620));
    if (rnd() % 12 == 0) o.add(",\"step\":99999999999,\"at\":-9223372036854775808,\"secs\":4294967295,\"changed\":-1") else if (rnd() % 12 == 0) o.add(",\"step\":-4,\"at\":9223372036854775807,\"secs\":9223372036854775807,\"changed\":4294967296") else // damaged
    o.print(",\"step\":{d},\"since\":{d},\"at\":{d},\"secs\":{d},\"changed\":{d}", .{ rnd() % 120, when, when, rnd() % 3000 * 60, rnd() % 4 });
    o.add(",\"doing\":");
    js(o, text(0, 5));
    o.add(",\"ask\":");
    if (rnd() % 4 == 0) {
        var b = Buf.init(1 << 20);
        defer b.free();
        for (0..rnd() % 60) |n| b.print("line {d} of the command\n", .{n});
        jstr(o, b.items());
    } else js(o, text(0, 9));
    o.add("}\n");
    const all = o.items();
    const n = if (rnd() % 10 == 0) all.len - rnd() % 40 else all.len; // being written: past the pid all the same
    const p = side(i, ".live");
    put(p, all[0..n]);
    if (rnd() % 5 != 0 and fds[i] < 0) {
        fds[i] = sys.open(p, .{ .ACCMODE = .RDWR, .CLOEXEC = true }, 0) catch @panic("live");
        _ = linux.flock(fds[i], 2);
    } else if (fds[i] >= 0) { // its owner is gone
        gone(&fds[i]);
    }
}
var logs: [4][8]u8 = undefined;
fn job(slot: usize, runs: bool) void {
    var j = tools.Job{};
    j.id = 1 + slot * 2 + rnd() % 2;
    j.pid = child;
    j.t0 = if (runs) 1 << 62 else 5;
    if (!runs) j.end = 5 + rnd() % 9000 * std.time.ns_per_s;
    j.code = @intCast(([_]u64{ 0, 1, 137 })[rnd() % 3]);
    j.stopped = rnd() % 5 == 0;
    j.grp = if (rnd() % 5 == 0) 77 else 0;
    const s = if (rnd() % 6 == 0) " " ** 300 else text(0, 12);
    const l = agents.cutUtf8(s, 300);
    @memcpy(j.line[0..l.len], l);
    j.line_n = l.len;
    const name = std.fmt.bufPrint(&logs[slot], "j{d}.log", .{slot}) catch unreachable;
    @memcpy(j.log[0..name.len], name);
    j.log_n = name.len;
    var zb: [600]u8 = undefined;
    _ = linux.unlink(sys.z(&zb, name));
    switch (rnd() % 6) {
        0 => {},
        1 => _ = linux.symlinkat("/etc/passwd", linux.AT.FDCWD, sys.z(&zb, name)),
        2 => {
            file.truncate(0);
            for (0..6000) |n| file.print("line {d} of an output\n", .{n});
            put(name, file.items());
            age(name, 3600); // a job's silence shows its seconds under an hour
        },
        else => {
            file.truncate(0);
            for (0..1 + rnd() % 4) |_| file.add(text(0, 30));
            put(name, file.items());
            age(name, 3600); // a job's silence shows its seconds under an hour
        },
    }
    if (runs) tools.jobs[slot] = j else tools.past[slot] = j;
}
fn window() void {
    var ws = std.posix.winsize{
        .row = ([_]u16{ 24, 8, 9, 12, 16, 24, 30, 40, 60, 7, 50, 20 })[rnd() % 12],
        .col = ([_]u16{ 80, 20, 24, 30, 37, 45, 50, 58, 64, 72, 80, 96, 109, 110, 111, 130, 160, 200, 19, 100 })[rnd() % 20],
        .xpixel = 0,
        .ypixel = 0,
    };
    if (linux.errno(linux.ioctl(1, linux.T.IOCSWINSZ, @intFromPtr(&ws))) != .SUCCESS) @panic("winsize");
}

fn told() void {
    dash.out(info.items());
    info.truncate(0);
}
fn show() void {
    dash.last_frame.reset();
    dash.draw();
    if (rnd() % 4 == 0 and std.mem.indexOf(u8, dash.last_frame.items(), "\xe2\xa0") == null) dash.draw(); // nothing new, no spinner: nothing written
    info.print("\n#{d} {d} {d} {d} {d}{d}{d} {d} {d} {d} [{s}] [{s}] {d} {d}", .{ dash.sel, dash.top, dash.n_lines, @intFromEnum(dash.mode), @intFromBool(dash.zoom), @intFromBool(dash.q_over), @intFromBool(dash.pasting), dash.scroll, dash.q_top, dash.sel_job, dash.sel_name_b[0..dash.sel_name_n], dash.flash_b[0..dash.flash_n], dash.waitMs(), dash.q_drawn });
    info.print(" [{s}] [{s}] {d} {d}\n", .{ dash.pending_b[0..dash.pending_n], dash.filter_b[0..dash.filter_n], dash.pv.len, dash.tail.len });
    told();
}
fn feed(k: dash.Key) void {
    const a = dash.feed(k) orelse return;
    switch (a) {
        .close => info.add("\nCLOSE"),
        .open => |p| if (std.mem.startsWith(u8, std.fs.path.basename(p), "20260101-")) info.print("\nOPEN {s}", .{std.fs.path.basename(p)}) else {
            file.truncate(0);
            const f = sys.open(p, .{ .CLOEXEC = true }, 0) catch @panic("fork");
            while (true) {
                const dst = file.extend(65536);
                const n = sys.read(f, dst) catch 0;
                file.truncate(file.len - (dst.len - n));
                if (n == 0) break;
            }
            sys.close(f);
            var sb: [600]u8 = undefined;
            var fb: [600]u8 = undefined;
            const t = agents.sidecar(p, ".title", &sb);
            info.print("\nFORK {d} {s}", .{ file.len, sys.readFile(t, &fb) catch "" });
            agents.remove(p);
        },
    }
}
fn bytes(s: []const u8) void {
    for (s) |c| feed(switch (c) {
        0, 1...8, 11...12, 14...26 => .{ .ctrl = c },
        '\r', '\n' => .enter,
        '\t' => .tab,
        0x1b => .esc,
        0x7f => .back,
        else => .{ .char = c },
    });
}
const keys = [_]dash.Key{
    .down, .down, .up, .down, .pgup, .pgdn, .home, .end, .left, .right, .enter, .esc, .back, .del, .tab, .none, .eof, .paste_end,
    .{ .char = ' ' }, .{ .char = 'k' }, .{ .char = 'j' }, .{ .char = '/' }, .{ .char = 'n' }, .{ .char = 'm' }, .{ .char = 'r' }, .{ .char = 'f' },
    .{ .char = 'x' }, .{ .char = 'y' }, .{ .char = 'd' }, .{ .char = 'a' }, .{ .char = 'q' }, .{ .char = 'z' }, .{ .char = ' ' }, .{ .char = 'y' },
    .{ .ctrl = 3 }, .{ .ctrl = 21 }, .{ .ctrl = 9 }, .{ .char = 'Y' }, .{ .char = 0xe6 }, .down, .down, .down,
};
fn key() void {
    const k = keys[rnd() % keys.len];
    dash.q_opened = if (rnd() % 3 == 0) sys.nowNs() + 60 * std.time.ns_per_s else 0; // just now, however slow this is
    if (dash.mode == .confirm_stop) dash.stop_id = 999; // stopping one takes half a second
    feed(k);
}
fn kids() void {
    tools.subs_n = 0;
    for (0..rnd() % 3) |i| {
        const p = at(nm(rnd() % (n_files + 1)));
        const s = &tools.subs[i];
        s.* = .{ .args = "", .pid = if (rnd() % 3 == 0) zombie else child, .fd = -1, .from = 0, .t0 = 9 - i };
        @memcpy(s.file_b[0..p.len], p);
        s.file_n = p.len;
        tools.subs_n = i + 1;
    }
    agents.run_t0 = base - 4000 * @as(i64, @intCast(rnd() % 8));
    dash.pollKids(rnd() % 3 != 0);
    const C = struct {
        fn lt(_: void, a: dash.Kid, b: dash.Kid) bool {
            return std.mem.lessThan(u8, a.path(), b.path());
        }
    };
    std.sort.insertion(dash.Kid, dash.kids[0..dash.kids_n], {}, C.lt);
    info.print("\nKIDS {d} {d} {d}\n", .{ dash.kids_n, ui.subs, ui.bgs });
    for (0..3) |_| {
        const w = ([_]usize{ 23, 24, 30, 40, 55, 60, 80, 120, 160 })[rnd() % 9];
        const max = rnd() % 7;
        info.print("{d}\n", .{dash.kidRows(&info, w, max, "\x1b[K\n")});
    }
    told();
    if (rnd() % 2 == 0) dash.clearKids();
    tools.subs_n = 0;
}
/// Only what the folder says is read again, not what the clock says.
fn onTime() void {
    dash.last_scan = sys.nowNs();
    dash.last_live = dash.last_scan;
}
fn change() void {
    if (n_files > 0) {
        const i = rnd() % n_files;
        switch (rnd() % 6) {
            0, 1, 2 => live(i),
            3 => put(side(i, ".title"), text(0, 9)),
            4 => {
                file.truncate(0);
                line(&file, true);
                const f = sys.open(at(nm(i)), .{ .ACCMODE = .WRONLY, .CREAT = true, .APPEND = true, .CLOEXEC = true }, 0o600) catch @panic("change");
                sys.writeAll(f, file.items()) catch {};
                sys.close(f);
                age(at(nm(i)), 0);
            },
            else => {
                var zb: [600]u8 = undefined;
                _ = linux.unlink(sys.z(&zb, at(nm(i))));
            },
        }
    }
    onTime();
    dash.refresh();
}

fn wipe(say: bool) void {
    for (&fds) |*f| if (f.* >= 0) {
        gone(f);
    };
    var zb: [600]u8 = undefined;
    for (0..n_files + 1) |i| for ([_][]const u8{ ".answer", ".inbox", ".title", ".live", ".jsonl" }) |ext| {
        const p = side(i, ext);
        var fb: [9000]u8 = undefined;
        if (sys.readFile(p, &fb)) |s| {
            if (say) info.print("{d}{s} {d} {d}\n", .{ i, ext, s.len, if (ext[1] == 'l' or ext[1] == 'j') 0 else std.hash.Wyhash.hash(0, s) });
        } else |_| {}
        _ = linux.unlink(sys.z(&zb, p));
    };
}
fn world(k: u64) void {
    const d = rnd() % 6;
    ui.color = d != 0;
    ui.no_color = d == 4;
    look.mono = d == 4;
    if (d == 2) look.pretend(.{ 26, 27, 38 }, .{ 169, 177, 214 }) else if (d == 3) look.pretend(.{ 250, 250, 245 }, .{ 40, 40, 50 }) else look.pretend(null, .{ 200, 200, 200 });
    window();
    base = sys.wallSec();
    n_files = ([_]usize{ 0, 1, 2, 3, 5, 8, 12, 45 })[rnd() % 8];
    var cb: [600]u8 = undefined;
    const c = folder(rnd() % 5);
    @memcpy(cb[0..c.len], c);
    c0 = cb[0..c.len];
    session.start_cwd = c0;
    info.print("\nWORLD {d}: {d} files\n", .{ k, n_files });
    for (0..n_files) |i| made(i, k);
    var sb: [600]u8 = undefined;
    const this = at(nm(rnd() % (n_files + 1)));
    @memcpy(sb[0..this.len], this);
    session.path = sb[0..this.len];
    for (&tools.jobs) |*j| j.* = .{};
    for (&tools.past) |*j| j.* = .{};
    for (0..rnd() % 3) |i| job(i, false);
    for (0..rnd() % 3) |i| job(2 + i, true);
    agent.cfg.model = if (rnd() % 2 == 0) "m" else "m" ** 300; // too long: no agent starts
    dash.busy = rnd() % 5 == 0;
    dash.pending_n = 0;
    dash.filter_n = 0;
    screen.on = rnd() % 4 == 0;
    redact.on = rnd() % 3 != 0;
    told();
    dash.open();
    show();
    for (0..12) |_| {
        switch (rnd() % 20) {
            0 => {
                feed(.{ .char = ([_]u8{ '/', 'n', 'm', 'r' })[rnd() % 4] });
                bytes(text(2, 4));
                show();
                feed(([_]dash.Key{ .enter, .enter, .esc, .{ .ctrl = 3 } })[rnd() % 4]);
            },
            1 => {
                feed(.paste_start);
                bytes(text(2, 5));
                show();
                feed(.paste_end);
            },
            2, 3, 4 => change(),
            5 => window(),
            6 => kids(),
            7 => {
                feed(.{ .char = '/' });
                bytes(pick(7, .{ "MAKE", "proj", "e", "zzz", "sched", "漢", "" }));
                show();
                feed(([_]dash.Key{ .enter, .esc, .left })[rnd() % 3]);
            },
            8 => {
                dash.last_frame.reset(); // the spinner may have moved on or not
                onTime();
                dash.tick();
            },
            9, 10 => {
                dash.filter_n = 0;
                for (0..rnd() % 6) |_| feed(.down);
                show();
                switch (rnd() % 5) {
                    0 => {
                        feed(.del);
                        show();
                        feed(.{ .char = ([_]u8{ 'y', 'Y', 'n' })[rnd() % 3] });
                    },
                    1 => {
                        feed(.{ .char = 'm' });
                        bytes("go on");
                        feed(.enter);
                    },
                    2 => feed(.enter),
                    3 => feed(.{ .char = 'f' }),
                    else => {
                        dash.q_opened = 0;
                        feed(.{ .char = ([_]u8{ 'y', 'a', 'd' })[rnd() % 3] });
                    },
                }
            },
            else => key(),
        }
        show();
    }
    dash.close();
    info.byte('\n');
    wipe(true);
    told();
}

var pty: i32 = -1;
var far: i32 = -1;
fn openPty() void {
    pty = @intCast(sys.check(linux.openat(linux.AT.FDCWD, "/dev/ptmx", .{ .ACCMODE = .RDWR, .NOCTTY = true, .CLOEXEC = true }, 0)) catch @panic("ptmx"));
    var zero: i32 = 0;
    _ = linux.ioctl(pty, linux.T.IOCSPTLCK, @intFromPtr(&zero));
    var n: i32 = 0;
    _ = linux.ioctl(pty, linux.T.IOCGPTN, @intFromPtr(&n));
    var nb: [32]u8 = undefined;
    const name = std.fmt.bufPrintZ(&nb, "/dev/pts/{d}", .{n}) catch unreachable;
    far = @intCast(sys.check(linux.openat(linux.AT.FDCWD, name, .{ .ACCMODE = .RDWR, .NOCTTY = true }, 0)) catch @panic("pts"));
    var t: linux.termios = undefined;
    _ = linux.tcgetattr(far, &t);
    t.oflag.OPOST = false;
    _ = linux.tcsetattr(far, .NOW, &t);
}
const the_end = "\nTHE END\n";
var big: [200020:0]u8 = [_:0]u8{'x'} ** 200020; // an environment that no program can be started with

fn steps(first: u64, n: u64) void {
    var eb: [2][300]u8 = undefined;
    big[1] = '=';
    const env = [_][*:0]const u8{ std.fmt.bufPrintZ(&eb[0], "XDG_STATE_HOME={s}", .{root}) catch unreachable, std.fmt.bufPrintZ(&eb[1], "HOME={s}", .{root}) catch unreachable, &big };
    sys.envp = &env;
    agent.cfg = .{ .url = @import("http.zig").parseUrl("http://127.0.0.1:1/v1") catch unreachable };
    ui.loadTheme();
    for (first..first + n) |k| {
        x = 1000 + k;
        world(k);
    }
}
fn mkdir(p: []const u8) void {
    var zb: [600]u8 = undefined;
    _ = linux.mkdir(sys.z(&zb, p), 0o700);
}

pub fn main(init: std.process.Init) !void {
    const args = try init.minimal.args.toSlice(init.arena.allocator());
    const first = if (args.len > 1) try std.fmt.parseInt(u64, args[1], 10) else 0;
    const n = if (args.len > 2) try std.fmt.parseInt(u64, args[2], 10) else 40;
    var rb: [64]u8 = undefined;
    root = try std.fmt.bufPrint(&rb, "/tmp/awl-test-dash-{d:0>7}/home", .{@as(u32, @intCast(linux.getpid()))});
    for (rb[19..26]) |*c| c.* = "+,!%@^~{}?"[c.* - '0']; // nothing that a filter looks for
    const top = root[0 .. root.len - 5];
    var db: [100]u8 = undefined;
    dir = try std.fmt.bufPrint(&db, "{s}/awl/sessions", .{root});
    mkdir(top);
    mkdir(root);
    mkdir(try std.fmt.bufPrint(&pb[0], "{s}/awl", .{root}));
    mkdir(dir);
    const pause = linux.timespec{ .sec = 600, .nsec = 0 };
    openPty();
    const pid: i32 = @intCast(linux.fork());
    if (pid == 0) {
        child = @intCast(linux.fork());
        if (child == 0) {
            var set = linux.sigemptyset();
            linux.sigaddset(&set, .INT);
            _ = linux.sigprocmask(0, &set, null);
            _ = linux.nanosleep(&pause, null);
            linux.exit_group(0);
        }
        zombie = @intCast(linux.fork());
        if (zombie == 0) linux.exit_group(0);
        _ = linux.dup2(far, 1);
        var zb: [600]u8 = undefined;
        _ = linux.chdir(sys.z(&zb, root));
        steps(first, n);
        for (0..5) |i| _ = linux.unlink(sys.z(&zb, std.fmt.bufPrint(&pb[0], "j{d}.log", .{i}) catch ""));
        _ = linux.kill(child, .KILL);
        var st: u32 = 0;
        for ([_]i32{ child, zombie }) |c| _ = linux.wait4(c, &st, 0, null);
        dash.out(the_end);
        linux.exit_group(0);
    }
    _ = linux.close(far);
    var got = Buf.init(1 << 30);
    var b: [65536]u8 = undefined;
    while (!std.mem.endsWith(u8, got.items(), the_end)) got.add(b[0 .. sys.check(linux.read(pty, &b, b.len)) catch break]);
    var st: u32 = 0;
    _ = linux.wait4(pid, &st, 0, null);
    var zb: [600]u8 = undefined;
    _ = linux.rmdir(sys.z(&zb, dir));
    _ = linux.rmdir(sys.z(&zb, try std.fmt.bufPrint(&pb[0], "{s}/awl", .{root})));
    _ = linux.rmdir(sys.z(&zb, root));
    _ = linux.rmdir(sys.z(&zb, top));
    var o = Buf.init(1 << 30);
    var i: usize = 0;
    const s = got.items();
    while (i < s.len) {
        const spin = for (dash.spinner) |f| {
            if (std.mem.startsWith(u8, s[i..], f)) break true;
        } else false;
        if (spin) {
            o.add(dash.spinner[0]);
            i += 3;
        } else {
            o.byte(s[i]);
            i += 1;
        }
    }
    if (args.len > 3) return sys.writeAll(1, o.items());
    var h: u64 = 0xcbf29ce484222325;
    for (o.items()) |c| h = (h ^ c) *% 0x100000001b3;
    var ob: [128]u8 = undefined;
    try sys.writeAll(1, try std.fmt.bufPrint(&ob, "{d} {d}\n", .{ o.len, h }));
}
