// Reference output for src/ui_md_diff_tests.blood ("differential: ..."), from the Zig code itself: replies
// and reasoning made of markdown, hostile bytes and broken UTF-8, fed in pieces cut at any byte, with
// notes, tool rows, questions, retries, resizes and view changes between them, at widths from 0 to 130.
// Not part of any build. To run it, put it beside the Zig sources with their private names open, and
// build it as awl ships:
//     mkdir /tmp/ref && cp src/*.zig scripts/zigref-ui-md.zig /tmp/ref && cd /tmp/ref
//     sed -i -E 's/^(fn|var|const) /pub \1 /;s/^    fn /    pub fn /' ui.zig look.zig screen.zig tools.zig
//     echo 'pub const version = "0"; pub const commit = "0"; pub const no_skills = false; pub const no_todo = false;' > bo.zig
//     zig build-exe -OReleaseSmall --cache-dir cache --dep build_options -Mroot=zigref-ui-md.zig -Mbuild_options=bo.zig -femit-bin=ref
//     ./ref                      for each family its name, the length and FNV-1a (64 bit) the Blood tests pin
//     ./ref md|live [seed n]     the output itself (default: the seeds and steps the tests use)
// `md`: the output is captured. `live`: it goes to a pty as frames, with the live region's state after each
// step; every time the code reads is set before the step, so only a stall of 33 ms can change the output.
// The Blood tests redo the same steps with the same generator (awl.zigref.Lcg). Change both sides together.
// The steps keep '*' and '`' out of tables with broken UTF-8: there ui.zig's cellWidth wraps below zero and
// flushTable shrinks a column 2^64 times.
const std = @import("std");
const linux = std.os.linux;
const Buf = @import("buf.zig").Buf;
const screen = @import("screen.zig");
const look = @import("look.zig");
const sys = @import("sys.zig");
const tools = @import("tools.zig");
const ui = @import("ui.zig");

var x: u64 = 0;
fn rnd() u64 {
    x = x *% 6364136223846793005 +% 1442695040888963407;
    return x >> 33;
}
const good = [_][]const u8{
    "a", "word", "the", "quick brown", " ", " ", "  ", "    ",
    ".", ", ", "! ", "? ", ": ", "\n", "\n", "\n\n",
    "\n", "\n# ", "\n## Head", "\n###### six ", "\n####### seven", "\n#x", "\n- ", "\n* ",
    "\n+ item", "\n  - ", "\n    * deep ", "\n1. ", "\n12) ", "\n- [ ] ", "\n- [x] ", "\n- [X] did",
    "\n- [y] ", "\n- [link](u) ", "\n---", "\n***\n", "\n___\n", "\n--", "\n- - -", "\n            ",
    "\n           -", "\n> ", "\n>q", "\n>> ", "\n```\n", "\n```zig\n", "\n``` {.py}\n", "\n````\n",
    "```", "\n  ```sh x\n", "`", "`code`", "*", "**", "**bold**", "***",
    "_", "[", "]", "](", ")", "[docs](https://x.y/z)", "[](x)", "[a](b c)",
    "[t](", "[1] a[i]", "\n| a | b |", "\n|---|:-:|---:|", "\n|-|-:|", "| cell ", " | ", "|",
    "\n| one two three four | `x` | **y** |", "\n| 1 | 2 | 3 | 4 | 5 | 6 | 7 | 8 | 9 | 10 | 11 | 12 | 13 | 14 | 15 | 16 | 17 |", "\n| a | b | c | d | e | f | g | h |", "\n|", "\nconst x = 1; // no", "\n  if (a) { return \"s\"; } ", "\n'''doc", "/* open",
    "*/", "\t", "\n\t", "\x0d\n", "\x0d", "\x1b[31m", "\x1b[0m", "\x1b]0;t\x07",
    "\x1b", "\x00", "\x7f", "\xc2\x9b", "\xc2\x80", "\xc2\xa9", "\xe6\xbc\xa2", "\xe5\xad\x97\xe5\xad\x97\xe5\xad\x97",
    "\xe3\x80\x81", "\xe3\x80\x82", "\xef\xbc\x81", "\xe2\x9c\x85", "\xf0\x9f\x9a\x80", "\xf0\x9f\x91\xa9\xe2\x80\x8d\xf0\x9f\x92\xbb", "\xe2\x9a\xa0\xef\xb8\x8f", "e\xcc\x81",
    "\xc3\xa9", "\xe2\x80\xa2 ", "\xe2\x94\x82 ", "\xe2\x97\x8f", "https://example.com/a/b/c/d/e/f?q=1&r=2", "xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx", "yyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyy", "alpha beta gamma delta epsilon zeta ",
    "This is a sentence that ends. ", "Is it long enough to be one? ", "\xe6\xbc\xa2\xe6\xbc\xa2\xe6\xbc\xa2\xe6\xbc\xa2\xe6\xbc\xa2\xe6\xbc\xa2\xe6\xbc\xa2\xe6\xbc\xa2\xe6\xbc\xa2\xe6\xbc\xa2\xe6\xbc\xa2\xe6\xbc\xa2\xe6\xbc\xa2\xe6\xbc\xa2\xe6\xbc\xa2\xe6\xbc\xa2\xe6\xbc\xa2\xe6\xbc\xa2\xe6\xbc\xa2\xe6\xbc\xa2\xe6\xbc\xa2\xe6\xbc\xa2\xe6\xbc\xa2\xe6\xbc\xa2\xe6\xbc\xa2\xe6\xbc\xa2\xe6\xbc\xa2\xe6\xbc\xa2\xe6\xbc\xa2\xe6\xbc\xa2",
};
const bad = [_][]const u8{
    "\xff", "\x80", "\xc3", "\xe6\xbc", "\xf0\x9f", "\xc0\x80", "\xed\xa0\x80", "\xf4\x90\x80\x80",
    "\xe6 ", "\xc2", "\xc2\xc2", "\xf0", "\xbc\xa2", "\xc2\n", "\xf0\x9f\n", "\x9b",
};
var g: Buf = Buf.init(1 << 16);
/// `n` pieces. sort 0: whole characters; 1: broken ones, no '*' or '`'; 2: broken ones, no '|'.
fn gen(sort: u64, n: u64) []const u8 {
    g.truncate(0);
    for (0..n) |_| {
        const s = if (sort > 0 and rnd() % 6 == 0) bad[rnd() % bad.len] else good[rnd() % good.len];
        for (s) |c| if (!(sort == 1 and (c == '*' or c == '`')) and !(sort == 2 and c == '|')) g.byte(c);
    }
    return g.items();
}

var out: Buf = Buf.init(1 << 28);
var cap_: Buf = Buf.init(1 << 24);
var pty: i32 = -1;
var far: i32 = -1;
var rows: u16 = 24;
var cols: u16 = 80;
fn size() void {
    var ws: std.posix.winsize = .{ .row = rows, .col = cols, .xpixel = 0, .ypixel = 0 };
    _ = linux.ioctl(pty, linux.T.IOCSWINSZ, @intFromPtr(&ws));
}
fn openPty() void {
    pty = @intCast(sys.check(linux.openat(linux.AT.FDCWD, "/dev/ptmx", .{ .ACCMODE = .RDWR, .NOCTTY = true }, 0)) catch @panic("ptmx"));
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
fn flushOut() void {
    sys.writeAll(1, out.items()) catch @panic("write");
    out.truncate(0);
}
const the_end = "\nTHE END\n";
fn family(live: bool, seed: u64, n: u64) void {
    openPty();
    if (linux.fork() == 0) {
        _ = linux.dup2(far, 1);
        _ = linux.dup2(far, 2);
        steps(live, seed, n);
        out.add(the_end);
        flushOut();
        linux.exit_group(0);
    }
    _ = linux.close(far);
    var b: [4096]u8 = undefined;
    while (!std.mem.endsWith(u8, out.items(), the_end)) out.add(b[0 .. sys.check(linux.read(pty, &b, b.len)) catch break]);
}

var hooked: u64 = 0;
fn count() void {
    hooked += 1;
}
fn promptRows(b: *Buf, w: usize) usize {
    _ = w;
    b.add("\x1b[2m> \x1b[0mtyped\nmore");
    return 7;
}
fn bit(v: bool) u8 {
    return @intFromBool(v);
}
const hour = 3600 * std.time.ns_per_s;
/// Every time that is read is a set one: "now", some seconds ago, or far away.
fn times() void {
    const now = sys.nowNs();
    ui.last_frame = if (rnd() % 2 == 0) 0 else now + hour;
    ui.window_at = if (rnd() % 4 == 0) now else 0;
    const c = rnd() % 4;
    ui.cursor_at = if (c == 0) null else if (c == 1) 1 else now + hour;
    look.cursor_row = if (rnd() % 3 == 0) rnd() % 30 else null;
    const ago: u64 = if (rnd() % 3 == 0) 5 * std.time.ns_per_s else 0;
    ui.think_start = now - ago;
    ui.thought_t0 = now - ago;
    ui.tool_t0 = now - ago;
    ui.live_t0 = now - ago;
    tools.running.made = 0;
    if (tools.running.last != 0) tools.running.last = now - @as(u64, if (rnd() % 3 == 0) 12 * std.time.ns_per_s else 0);
    if (ui.turn_t0 != 0) ui.turn_t0 = now - @as(u64, if (rnd() % 3 == 0) 63 * std.time.ns_per_s else 0);
    ui.gist.at = if (rnd() % 2 == 0) 0 else now + hour;
    if (ui.retry) |*r| {
        r.t0 = now - ago;
        r.until = if (rnd() % 2 == 0) 0 else now + 5500 * std.time.ns_per_ms;
    }
    if (ui.question) |*q| q.t0 = now - ago;
}
const names = [_][]const u8{ "bash", "read", "edit", "agent", "a_tool_with_a_name_of_more_than_forty_eight_bytes_in_all" };
const plans = [_][]const u8{
    "Checklist (current):\n[x] one\n[>] two is being done now, and says so at some length, more than a narrow window has\n[ ] three\n[-] four\n[ ] \xe6\xbc\xa2\xe5\xad\x97\n(2/5 done)",
    "Checklist (current):\n[x] all\n[-] done",
    "Checklist (current):\n[ ] 1\n[ ] 2\n[ ] 3\n[ ] 4\n[ ] 5\n[ ] 6\n[ ] 7\n[ ] 8\n[ ] 9\n[ ] 10\n[ ] 11\n[ ] 12",
    "Checklist (current):",
};
const views = [_]ui.View{ .compact, .normal, .detailed, .behind };
const thinks = [_]ui.ThinkView{ .off, .peek, .full };
const forms = [_]@TypeOf(@as(ui.Question, undefined).form){ .roomy, .tight, .least, .none };
var doc: [1 << 16]u8 = undefined;
var doc_n: usize = 0;
var at: usize = 0;
var kind: u64 = 0;

fn piece(step: u64) []const u8 {
    if (at >= doc_n) {
        const k = rnd() % 4 % 3;
        if (k != kind) ui.endMessage(); // a character broken in one text does not reach the next one's table
        kind = k;
        const s = gen(kind, 4 + rnd() % 60);
        @memcpy(doc[0..s.len], s);
        doc_n = s.len;
        at = 0;
    }
    const e = @min(at + 1 + rnd() % step, doc_n);
    defer at = e;
    return doc[at..e];
}

fn steps(live: bool, seed: u64, n: u64) void {
    x = seed;
    ui.color = true;
    ui.busy = live;
    if (!live) ui.capture = &cap_;
    size();
    var no: [4]u8 = undefined;
    for (0..n) |i| {
        times();
        const op = rnd() % 32;
        if (op < 13) {
            const st = 1 + rnd() % 40;
            for (0..1 + rnd() % 24) |_| ui.content(piece(st));
        } else if (op < 16) {
            const st = 1 + rnd() % 40;
            for (0..1 + rnd() % 8) |_| ui.reasoning(piece(st));
        } else if (op == 16) ui.endMessage() else if (op == 17 or op == 18) { // note, warn, err but for their format
            const m = rnd() % 3;
            const s = gen(kind, rnd() % 20);
            ui.begin();
            ui.sep(if (m == 0) .row else .open);
            ui.putLines(s, if (m == 0) .quiet else if (m == 1) .you else .bad, if (m == 0) null else if (m == 1) "!" else "\xe2\x9c\x97");
            ui.put(ui.reset());
            ui.put("\n");
            ui.flush();
        } else if (op == 19) {
            const k = rnd() % 8;
            if (k == 0) ui.cycleView() else if (k < 4) ui.setView(views[k]) else if (k == 4) ui.setView(.compact) else ui.setThink(thinks[k - 5]);
        } else if (op == 20) {
            if (rnd() % 3 == 0) {
                ui.closeMessage(); // the turn before is over
                ui.newTurn();
            } else ui.showThoughts();
        } else if (op == 21) ui.forming(names[rnd() % names.len], rnd() % 5000) else if (op == 22) {
            rows = @intCast(rnd() % 40);
            cols = @intCast(rnd() % 130);
            size();
        } else if (op == 23) {
            const k = rnd() % 13;
            if (k == 12) ui.stdout_tty = if (rnd() % 2 == 0) null else false;
            if (k == 0) ui.color = !ui.color else if (k == 1) ui.think_rows = rnd() % 6 else if (k == 2) ui.think_rows = null;
            if (k == 3) ui.rewraps = rnd() % 2 == 0;
            if (k == 4) look.truecolor = !look.truecolor;
            if (k == 5) look.bg = if (rnd() % 2 == 0) null else .{ 20, 22, 30 };
            if (k == 6) look.mono = !look.mono;
            if (k == 7) ui.think_chosen = !ui.think_chosen;
            if (k == 8) ui.thought_hinted = false;
            if (k == 9) ui.remark = !ui.remark;
            if (k == 10) ui.prompt_rows = if (rnd() % 3 == 0) null else &promptRows;
            if (k == 11) {
                ui.scene = &count;
                ui.step_aside = if (rnd() % 2 == 0) null else &count;
            }
        } else if (op == 24) {
            const k = rnd() % 5;
            if (k == 0) ui.setPlan(plans[rnd() % plans.len]) else if (k == 1) out.print("{d}", .{bit(ui.togglePlan())}) else if (k == 2) out.print("{d}", .{bit(ui.showPlan())}) else if (k == 3) ui.checklist() else if (rnd() % 4 == 0) ui.clearPlan();
        } else if (op == 25) {
            if (rnd() % 2 == 0) ui.retrying(gen(0, rnd() % 12), rnd() % 9, 9, 5500) else {
                const k = rnd() % 3;
                ui.retryOver(if (k == 0) null else k == 1);
            }
        } else if (op == 26) { // a tool's row
            ui.closeMessage();
            ui.settleSaid(.remark);
            ui.tool_on = rnd() % 3 > 0;
            const name = names[rnd() % names.len];
            ui.tool_name_n = @min(name.len, ui.tool_name.len);
            @memcpy(ui.tool_name[0..ui.tool_name_n], name[0..ui.tool_name_n]);
            ui.tool_text.truncate(0);
            ui.tool_text.add(gen(kind, rnd() % 9));
            if (rnd() % 4 == 0) tools.running.start();
            tools.running.on = rnd() % 4 > 0;
            if (rnd() % 3 > 0) for (0..rnd() % 4) |_| {
                tools.running.feed(gen(kind, rnd() % 60), sys.nowNs());
                tools.running.feed("\n", sys.nowNs());
            };
            ui.paint();
        } else if (op == 27) {
            if (rnd() % 3 > 0) ui.question = null else ui.question = .{ .text = "rm x", .form = forms[rnd() % 4], .hint = if (rnd() % 2 == 0) "" else "a hint", .t0 = sys.nowNs(), .once = &.{.{ .key = "y", .short = "yes", .long = "yes, once" }} };
        } else if (op == 28) {
            if (live) if (rnd() % 3 == 0) ui.endTurn() else ui.startTurn();
        } else if (op == 29) {
            const k = rnd() % 5;
            if (k == 0) ui.tick() else if (k == 1) ui.frame() else if (k == 2) ui.takeDown() else if (k == 3) ui.askCursor() else ui.liveStart();
        } else if (op == 30) {
            const k = rnd() % 10;
            if (k == 9) {
                var lb: [70]u8 = undefined;
                const room = rnd() % (lb.len + 1);
                const subs = rnd() % 3;
                out.print("[{s}]", .{ui.runLabel(lb[0..room], "start ", subs, rnd() % 200)});
            }
            if (k == 0) ui.queued = rnd() % 3;
            if (k == 1) ui.held = if (rnd() % 2 == 0) "" else "/compact with a text of more than forty bytes in all";
            if (k == 2) ui.subs = rnd() % 3;
            if (k == 3) ui.bgs = rnd() % 3;
            if (k == 4) ui.step_no = rnd() % 30;
            if (k == 5 and live) ui.hold(!ui.holding);
            if (k == 6 and i % 3 == 0) {
                ui.closeMessage(); // main sets it once, before any output
                ui.settleSaid(.answer);
                ui.oneshot = !ui.oneshot;
            }
            if (k == 7) ui.json_out = !ui.json_out;
            if (k == 8) {
                ui.closeMessage(); // entering and leaving full screen: between lines, or in the middle of one
                if (rnd() % 2 == 0) screen.reset();
                screen.on = !screen.on;
            }
        } else if (rnd() % 2 == 0) {
            if (rnd() % 2 == 0) ui.quiet = rnd() % 4 == 0;
            if (rnd() % 3 == 0) screen.on = !screen.on;
        } else {
            const t = gen(kind, rnd() % 40);
            out.print("{d}", .{ui.keepOutput(t, rnd() % 2 == 0, rnd() % 2 == 0)});
        }
        if (rnd() % 2 == 0) ui.flush();
        if (i % 1000 == 999) out.print("{d}", .{ui.keepOutput(&(.{'z'} ** 1500000), false, false)});
        _ = std.fmt.bufPrint(&no, "{d:0>2}", .{op}) catch unreachable;
        out.print("\n<{d} {s}> ", .{ i, no[0..2] });
        if (!live) {
            out.add(cap_.items());
            out.byte('\n');
            cap_.truncate(0);
        }
        out.print("{d}{d}{d}{d}{d}{d}{d}{d}{d}{d}{d}{d}{d}{d}{d} ", .{ bit(ui.bol), bit(ui.fence), bit(ui.thinking), bit(ui.lead), bit(ui.star), bit(ui.bold), bit(ui.code), bit(ui.heading), bit(ui.fence_bare), bit(ui.tline), bit(ui.answer), bit(ui.cline), bit(ui.held_c2), bit(ui.think_c2), bit(ui.started) });
        out.print("{d} {d} {d} {d} {d} {d} ", .{ ui.pend_n, ui.link_n, ui.link_mid, ui.info_n, ui.tbl.len, ui.out_col });
        out.print("t {d} {d} {d} {d} g {d} {d} {d} [{s}] ", .{ ui.thoughts.len, ui.thought_n, ui.thought_at, ui.thought_shown, ui.gist.said_n, ui.gist.part.n, ui.gist.next.n, ui.gist.newest() });
        out.print("k {d} {d} {d} p {d} a {s} v {s} {s} hint [{s}] ", .{ ui.kept_n, ui.kept_no, ui.kept.len, ui.plan_n, @tagName(ui.above), @tagName(ui.view), @tagName(ui.think_view), ui.sel_hint });
        out.print("s {d}{d} {d} {d} scr {d} {d} ", .{ bit(ui.said_on), bit(ui.said_end), ui.said.len, ui.said_mark, screen.lineCount(), screen.text.len });
        out.print("live {d} {d} {d} {d} {d} over {d} {d} floor {d} {d} pend {d} zone {d} {d} {d} hide {d} hook {d} set {d} {d}\n", .{ bit(ui.live), ui.live_cur, ui.live_col, ui.live_size[0], ui.live_size[1], ui.live_over.len, ui.scrolled_off, ui.floor, bit(ui.room_above), ui.pending.len, ui.zone.len, ui.zone_was.len, ui.zone_size[0], bit(ui.cursor_hidden), hooked, bit(sys.settle_at != 0), look.cursor_asks });
        flushOut();
    }
    out.print("reply {d} thoughts {d} kept {d}", .{ fnv(ui.reply.items()), fnv(ui.thoughts.items()), fnv(ui.kept.items()) });
    for (ui.kept_at[0..ui.kept_n]) |k| out.print(" {d}-{d}-{d}", .{ k.no, k.end, bit(k.styled) });
}

fn fnv(s: []const u8) u64 {
    var h: u64 = 0xcbf29ce484222325;
    for (s) |c| h = (h ^ c) *% 0x100000001b3;
    return h;
}

pub fn main(init: std.process.Init) !void {
    const args = try init.minimal.args.toSlice(init.arena.allocator());
    const dst: i32 = @intCast(linux.dup(1));
    for ([_][]const u8{ "md", "live" }, [_]u64{ 21, 22 }, [_]u64{ 3000, 3000 }) |name, seed0, n0| {
        if (args.len > 1 and !std.mem.eql(u8, args[1], name)) continue;
        out.reset();
        const seed = if (args.len > 2) try std.fmt.parseInt(u64, args[2], 10) else seed0;
        const n = if (args.len > 3) try std.fmt.parseInt(u64, args[3], 10) else n0;
        family(name[0] == 'l', seed, n);
        if (args.len > 1) {
            try sys.writeAll(dst, out.items());
            continue;
        }
        var b: [128]u8 = undefined;
        try sys.writeAll(dst, try std.fmt.bufPrint(&b, "{s} {d} {d}\n", .{ name, out.len, fnv(out.items()) }));
    }
}
