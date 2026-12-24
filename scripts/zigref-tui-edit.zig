// Reference output for src/tui_editor_diff_tests.blood, from the Zig code itself: the line editor and
// the pickers of tui.zig, fed with generated keys. Not part of any build. It runs on a copy of the
// sources with tui.zig's private names public and one line put into Editor.read's loop:
//     mkdir DIR && cp src/*.zig scripts/zigref-tui-edit.zig DIR && cd DIR
//     sed -i -E 's/^var (rewraps|msgs|n_starts|last_draw)\b/pub &/' ui.zig agent.zig
//     sed -i -E 's/^(noinline )?(fn|var|const) /pub \1\2 /; s/^    fn /    pub fn /; s/^            const c = self\.byte\(\) orelse \{$/            @import("root").key(self);\n&/' tui.zig
//     printf 'pub const version: []const u8 = "0.0.0";\npub const commit: []const u8 = "unknown";\npub const no_skills = false;\npub const no_todo = false;\n' > bo.zig
//     zig build-exe -OReleaseSmall --cache-dir c --dep build_options -Mroot=zigref-tui-edit.zig -Mbuild_options=bo.zig -femit-bin=ref
//     ./ref WORK OUT [SECTION [SEED]]      WORK: a new folder of its own (absolute; its last name is `work`)
// Everything the program writes to its terminal (fd 1, a pty whose window it resizes; a child copies it
// to OUT) and, between two keys, the editor's state are one stream. Keys go in through a SEQPACKET
// socket pair as fd 0: one packet is one read, so where a sequence is cut does not depend on time.
// The Blood test redoes the same steps and pins each section's length and FNV-1a (64 bit). Change
// both sides together.
const std = @import("std");
const linux = std.os.linux;
const Buf = @import("buf.zig").Buf;
const sys = @import("sys.zig");
const ui = @import("ui.zig");
const look = @import("look.zig");
const tui = @import("tui.zig");
const screen = @import("screen.zig");
const session = @import("session.zig");
const agent = @import("agent.zig");
const agents = @import("agents.zig");
const tools = @import("tools.zig");
const dash = @import("dash.zig");

var x: u64 = 77;
fn rnd() u64 {
    x = x *% 6364136223846793005 +% 1442695040888963407;
    return x >> 33;
}
fn fnv(s: []const u8) u64 {
    var h: u64 = 0xcbf29ce484222325;
    for (s) |c| h = (h ^ c) *% 0x100000001b3;
    return h;
}

const typed = [_][]const u8{
    "a", "word ", "hello", "漢字", "é", "e\u{301}", "🚀", "👩\u{200d}💻", "\u{200b}", "  ", "\xff", "\x80", "\xc2x", "\xe6\xbcx", "\xf0abc", "\xc3\x00",
    "a_very_long_word_that_does_not_fit_in_a_narrow_window ", "\n", "⚠\u{fe0f} ", "/", "@", "x.y", "\tz", "\rz", "\r\nz", "\n\n", "The quick brown fox jumps over the lazy dog. ",
    "漢字漢字漢字漢字 ", "\u{202e}", "\xe2\x80x", " \x7f", "ab cd ef ", "\xed\xa0\x80", "\xf4\x90\x80\x80", "b", "c d",
};
const keys = [_][]const u8{
    "\x01", "\x05", "\x15", "\x0b", "\x17", "\x12", "\x12\x12", "\x14", "\x0f", "\x0c", "\x7f", "\x08", "\x7f\x7f\x7f", "\x04", "\x00", "\x02", "\x0e",
    "\x1b[C", "\x1b[H", "\x1b[F", "\x1b[1~", "\x1b[4~", "\x1b[3~", "\x1b[A", "\x1b[B", "\x1bOA", "\x1bOB", "\x1b[A\x1b[A", "\x1b\r", "\x1bx", "\x1b[I", "\x1b[O", "\x1b[Z",
    "\x1b[5~", "\x1b[6~", "\x1b[<64;10;3M", "\x1b[<65;1;1M", "\x1b[<0;5;2M", "\x1b[<32;9;3M", "\x1b[<0;9;3m", "\x1b[<1;2;2M", "\x1b[201~", "\x1b[12345678901234567890~", "\x1b[1;5C", "\x1b\x1b[C", "\x1b[C\x1b[C",
};
const pasted = [_][]const u8{
    "\x03", "\x04", "\x1b", "\x1b[", "\x1b[2", "\x1b[20", "\x1b[201", "\x1b[C", "\r\n", "\r", "\n", "\t", "\x7f", "\x00", "\x15", "text ", "漢", "\x1b\x1b[20x", "[201~", "\x1b[200~",
};

var in_fd: i32 = -1; // the writing end of fd 0
fn send(s: []const u8) void {
    if (s.len > 0) sys.writeAll(in_fd, s) catch @panic("send");
}
/// One group of keys, cut into packets at any byte (but no packet is a Ctrl-C alone, which ends a paste).
fn feed(s: []const u8) void {
    var from: usize = 0;
    const least: usize = if (std.mem.indexOfScalar(u8, s, 3) != null) 2 else 1;
    const how = rnd() % 4; // 0: many small pieces, 1: a few, else whole
    while (from < s.len) {
        const left = s.len - from;
        const n = if (how == 0) least + rnd() % 3 else if (how == 1) least + rnd() % 20 else left;
        const k = @min(n, left);
        send(s[from .. from + k]);
        from += k;
    }
}

var line = Buf.init(1 << 24);
fn show() void {
    sys.show(1, line.items());
    line.truncate(0);
}
fn text(s: []const u8) void {
    if (s.len < 400) line.print("{d}[{s}]", .{ s.len, s }) else line.print("{d}:{d}", .{ s.len, fnv(s) });
}
fn opt(v: ?usize) usize {
    return if (v) |n| n + 1 else 0;
}
fn bit(v: bool) u8 {
    return @intFromBool(v);
}
fn state(ed: *tui.Editor) void {
    line.print("\n#{d} {d} {d} {d} {d}{d}{d} {d} {d} {d}{d} {d} {d} {d} {d}", .{ ed.len, ed.cur, ed.row, opt(ed.hpos), bit(ed.pasting), bit(ed.last_cr), bit(ed.ctrl_c), opt(ed.search_n), if (ed.search_n != null) ed.search_pos else 0, bit(ed.foot), bit(ed.up), ed.pad, ed.drawn_w, ed.at_col, ed.in_n - ed.in_i });
    var above: usize = 0;
    if (ed.up) for (ed.above[0..@min(ed.row, 256)]) |c| {
        above = above *% 31 +% c;
    };
    line.print(" {d} {d} {d} {d} {d} {d} {d} ", .{ above, bit(tui.esc_armed != 0), ed.dropped, ed.hist.len, ui.floor, @intFromEnum(ui.above), @intFromEnum(tools.mode) });
    text(ed.text[0..ed.len]);
    line.add("#\n");
    show();
}

const cols = [_]u16{ 80, 100, 140, 60, 40, 30, 20, 13, 12, 8, 7, 5, 4, 3, 2, 1 };
const rows = [_]u16{ 24, 50, 30, 12, 9, 8, 6, 4, 2, 1 };
fn window() void {
    const c = cols[rnd() % cols.len];
    const r = rows[rnd() % rows.len];
    size(r, c);
}
fn size(r: u16, c: u16) void {
    var ws = std.posix.winsize{ .row = r, .col = c, .xpixel = 0, .ypixel = 0 };
    if (linux.errno(linux.ioctl(1, linux.T.IOCSWINSZ, @intFromPtr(&ws))) != .SUCCESS) @panic("winsize");
}
fn setup() void {
    const d = rnd() % 5;
    ui.color = d != 0;
    ui.no_color = d == 4;
    look.mono = d == 4;
    if (d == 2) look.pretend(.{ 26, 27, 38 }, .{ 169, 177, 214 }) else if (d == 3) look.pretend(.{ 250, 250, 245 }, .{ 40, 40, 50 }) else look.pretend(null, .{ 200, 200, 200 });
    window();
    ui.rewraps = rnd() % 2 == 0;
    tui.status_items = ([_][]const u8{ "model,mode,branch,net,agents,ctx", "off", "", "mode", "dir,view,think" })[rnd() % 5];
    const full = rnd() % 4 == 0;
    if (full != screen.on) if (full) tui.enterFull() else tui.leaveFull();
    hush();
}

var to_go: usize = 0; // groups of keys
var g = Buf.init(1 << 20);
fn frags(comptime n: usize, l: [n][]const u8, most: usize) void {
    const k = 1 + rnd() % most;
    for (0..k) |_| g.add(l[rnd() % n]);
}
const words = [_][]const u8{ "@uni", "@d/o", "@d/s", "@none", "@nodir/x", "@pre", "/he", "/copy c", "x@uni", "@.hid", "@d/.s", "@wide漢", "say @uni", "/", "/co", "/zzz", "/m" };
/// The full screen redraws at most every 30 ms: without this, what is drawn would depend on time.
fn hush() void {
    ui.last_draw = sys.nowNs() + 3600 * std.time.ns_per_s;
    sys.settle_at = 0;
}
/// Called by Editor.read before each key it takes.
pub fn key(ed: *tui.Editor) void {
    hush();
    state(ed);
    if (ed.in_i != ed.in_n) return;
    var p = [1]linux.pollfd{.{ .fd = 0, .events = linux.POLL.IN, .revents = 0 }};
    if (linux.poll(&p, 1, 0) > 0) return;
    if (to_go == 0) {
        _ = linux.shutdown(in_fd, linux.SHUT.WR);
        return;
    }
    to_go -= 1;
    if (rnd() % 12 == 0) {
        window();
        if (rnd() % 2 == 0) tui.resized();
    }
    g.truncate(0);
    const k = rnd() % 64;
    if (k < 24) {
        frags(typed.len, typed, 6);
    } else if (k < 40) {
        frags(keys.len, keys, 3);
        if (rnd() % 2 == 0) frags(typed.len, typed, 2);
    } else if (k < 46 and ed.len > 0) {
        for (0..1 + rnd() % 8) |_| g.add("\x1b[D");
        if (rnd() % 2 == 0) frags(typed.len, typed, 2);
    } else if (k < 54) { // a bracketed paste
        g.add("\x1b[200~");
        const ends = rnd() % 8 > 0;
        for (0..rnd() % 12) |_| if (!ends or rnd() % 2 == 0) g.add(typed[rnd() % typed.len]) else g.add(pasted[rnd() % pasted.len]);
        if (ends) g.add("\x1b[201~") else {
            feed(g.items());
            g.truncate(0);
            send("\x03"); // its end never came
        }
    } else if (k < 57) {
        g.add("\r");
    } else if (k < 59) {
        g.add("\x03");
    } else if (k == 59) {
        g.add("\x1b");
    } else if (k < 63) { // a completion: with the picker it may open
        if (rnd() % 2 == 0) {
            ed.len = 0;
            ed.cur = 0;
        }
        ed.insert(words[rnd() % words.len]);
        pickKeys(false);
        feed(g.items());
        g.truncate(0);
        ed.complete();
        ed.render();
        return key(ed); // (the keys the picker did not take are the editor's)
    } else if (rnd() % 3 == 0) {
        g.add("\x07"); // $EDITOR
    } else g.add("\t");
    if (g.len == 1 and g.items()[0] == '\t') { // Tab as a key: a name with one ending only
        ed.insert(" @uni");
    }
    feed(g.items());
}
const pick_keys = [_][]const u8{ "\x1b[A", "\x1b[B", "\x1b[B\x1b[B\x1b[B", "\x1b[5~", "\x1b[6~", "\x1b[Z", "\t", "\x0e", "\x10", "\x7f", "\x15", "e", "s", "a", ".", "/", "漢", "\x1b[200~r\x1b[201~", "\x1b[C", "\x00", "\x08", "o", "t" };
/// `tab`: Tab too (in the editor it would complete, and what it lists follows the folder's order).
fn pickKeys(tab: bool) void {
    for (0..rnd() % 8) |_| {
        const k = pick_keys[rnd() % pick_keys.len];
        if (tab or k[0] != 9) g.add(k);
    }
    const e = rnd() % 8;
    if (e < 6) g.add("\r") else if (e == 6) g.add("\x03") else g.add("\x1bq");
}

fn editing(ed: *tui.Editor, cases: usize) void {
    newInput();
    to_go = cases;
    while (to_go > 0) {
        setup();
        if (rnd() % 6 == 0) {
            ed.preset = 0;
            ed.len = 0;
            ed.cur = 0;
            for (0..rnd() % 6) |_| ed.insert(typed[rnd() % typed.len]);
            ed.preset = ed.len;
        }
        const r = ed.read();
        if (r) |t| {
            line.add("\n=");
            text(t);
        } else line.add("\n=quit");
        show();
    }
    line.print("\nhistory {d} ", .{ed.hist.len});
    text(ed.hist.items());
    show();
}
fn newInput() void {
    var sv: [2]i32 = undefined;
    if (linux.errno(linux.socketpair(linux.AF.UNIX, linux.SOCK.SEQPACKET | linux.SOCK.CLOEXEC, 0, &sv)) != .SUCCESS) @panic("socketpair");
    if (in_fd >= 0) sys.close(in_fd);
    _ = linux.dup2(sv[0], 0);
    sys.close(sv[0]);
    in_fd = sv[1];
}

const parts = [_][]const u8{ "src/", "tui", ".zig", "a", "calc", ".py", "test_", "漢字", "/", "README", "e", "_", "My", "é", "\xff", "long_name_that_goes_on_and_on_and_on_", "x" };
fn pickers(ed: *tui.Editor, cases: usize) void {
    newInput();
    var mem = Buf.init(1 << 22);
    var ends: [5000]usize = undefined;
    var items: [5000][]const u8 = undefined;
    var match: [5000][]const u8 = undefined;
    for (0..cases) |ci| {
        setup();
        mem.truncate(0);
        const n = if (ci % 50 == 49) 4000 + rnd() % 200 else rnd() % 40;
        for (0..n) |i| {
            for (0..1 + rnd() % 5) |_| mem.add(parts[rnd() % parts.len]);
            ends[i] = mem.len;
        }
        var from: usize = 0;
        for (0..n) |i| {
            items[i] = mem.items()[from..ends[i]];
            match[i] = items[i][0..rnd() % (items[i].len + 1)];
            from = ends[i];
        }
        const paths = rnd() % 2 == 0;
        const start = if (rnd() % 2 == 0) 0 else rnd() % 45;
        const with = rnd() % 4 == 0;
        const q = ([_][]const u8{ "", "", "tui", "A", "src/t", "漢", "zzz", "e" })[rnd() % 8];
        const title = ([_][]const u8{ "attach a file", "commands", "a title that is too long for a narrow window: 漢字" })[rnd() % 3];
        g.truncate(0);
        pickKeys(true);
        feed(g.items());
        line.print("\npick {d}\n", .{n});
        show();
        const r = tui.pick(title, items[0..n], q, .{ .start = start, .paths = paths, .match = if (with and n > 0) match[0..@min(n, 4096)] else null });
        line.print("\n={d} {d}", .{ opt(r), bit(tui.modal) });
        show();
        drain(ed);
    }
}
/// What nobody read.
fn drain(ed: *tui.Editor) void {
    var n: usize = ed.in_n - ed.in_i;
    ed.in_i = ed.in_n;
    ed.pasting = false;
    tui.paste = .{};
    var b: [4096]u8 = undefined;
    while (true) {
        var p = [1]linux.pollfd{.{ .fd = 0, .events = linux.POLL.IN, .revents = 0 }};
        if (linux.poll(&p, 1, 0) == 0) break;
        n += sys.read(0, &b) catch 0;
    }
    line.print(" left {d}\n", .{n});
    show();
}

fn dashKeys(ed: *tui.Editor, cases: usize) void {
    newInput();
    size(24, 80);
    for (0..cases) |_| {
        g.truncate(0);
        frags(typed.len, typed, 3);
        frags(keys.len, keys, 4);
        if (rnd() % 3 == 0) {
            g.add("\x1b[200~");
            for (0..rnd() % 6) |_| if (rnd() % 2 == 0) g.add(typed[rnd() % typed.len]) else g.add(pasted[rnd() % pasted.len]);
            g.add("\x1b[201~");
        }
        g.add(([_][]const u8{ "\x1b\x1b", "\r", "\t", "\x1b[D", "q", "\x03" })[rnd() % 6]);
        feed(g.items());
        while (true) {
            const k = tui.dashKey(0);
            switch (k) {
                .char => |c| line.print("char {d}\n", .{c}),
                .ctrl => |c| line.print("ctrl {d}\n", .{c}),
                else => line.print("{s}\n", .{@tagName(k)}),
            }
            if (k != .none or ed.in_i < ed.in_n) continue;
            var p = [1]linux.pollfd{.{ .fd = 0, .events = linux.POLL.IN, .revents = 0 }};
            if (linux.poll(&p, 1, 0) == 0) break;
        }
        line.print("{d}\n", .{@intFromEnum(agents.focus)});
        show();
    }
    _ = linux.shutdown(in_fd, linux.SHUT.WR);
    line.print("{s}\n", .{@tagName(tui.dashKey(0))});
    show();
}

/// Functions that only compute: ranking, the nearest command, /help.
fn pure(cases: usize) void {
    var s = Buf.init(1 << 16);
    var q = Buf.init(1 << 16);
    for (0..cases) |_| {
        s.truncate(0);
        q.truncate(0);
        for (0..rnd() % 6) |_| s.add(parts[rnd() % parts.len]);
        for (0..rnd() % 3) |_| q.add(parts[rnd() % parts.len]);
        if (rnd() % 3 == 0) q.truncate(@min(q.len, 2));
        line.print("{d}", .{tui.score(s.items(), q.items())});
    }
    for (0..cases) |_| {
        s.truncate(0);
        s.add(tui.commands[rnd() % tui.commands.len].name);
        for (0..rnd() % 4) |_| {
            const c: u8 = @intCast('a' + rnd() % 26);
            const at = rnd() % s.len;
            switch (rnd() % 3) {
                0 => s.items()[at] = c,
                1 => s.byte(c),
                else => s.truncate(@max(s.len - 1, 1)),
            }
        }
        line.print("\n{s} {s}", .{ s.items(), tui.nearCommand(s.items()) orelse "-" });
    }
    show();
    const lists = [_][]const u8{ "", "/review\treview the uncommitted changes (reads only)\n/init\twrite an AGENTS.md for this project\n", "/漢字\twide\nno tab\n/a-name-that-is-much-longer-than-thirty-columns\tlong\n\tempty\n/x\t" };
    for (0..190) |w| {
        ui.color = w % 3 > 0;
        look.mono = w % 3 == 2;
        q.truncate(0);
        tui.helpText(&q, w, lists[w % 3], "~/.local/state/awl/sessions/20261212-055535-64096.jsonl");
        line.print("\n== {d}\n", .{w});
        line.add(q.items());
    }
    look.mono = false;
    show();
}

/// Text near input_cap: what does not fit is counted, and said at the paste's end.
fn large(ed: *tui.Editor) void {
    newInput();
    ui.color = true;
    if (screen.on) tui.leaveFull();
    size(10, 77);
    @memset(ed.text[0..tui.input_cap], 'w');
    var i: usize = 0;
    while (i < tui.input_cap) : (i += 11) ed.text[i] = ' ';
    i = 0;
    while (i < tui.input_cap) : (i += 7001) ed.text[i] = '\n';
    ed.preset = tui.input_cap - 20;
    to_go = 0;
    send("\x1b[200~0123456789012345\x1b[201~");
    send("漢字x");
    send("\x7f\x01\x1b[200~more than there is room for, 漢字\x1b[201~");
    send("\x1b[H\x0b\x0b");
    _ = ed.read();
}

/// The model picker against a server of two answers; the session picker.
fn servers(ed: *tui.Editor) void {
    newInput();
    ui.color = true;
    size(24, 80);
    const answers = [_][]const u8{
        "{\"data\":[{\"id\":\"one\",\"context_length\":32768},{\"id\":\"two\"},{\"id\":\"vendor/three-漢\",\"max_model_len\":200000}]}",
        "{\"data\":[{\"id\":\"one\"}]}",
        "{\"data\":[]}",
        "not json",
    };
    for (answers) |ans| {
        const l: i32 = @intCast(linux.socket(linux.AF.INET, linux.SOCK.STREAM | linux.SOCK.CLOEXEC, 0));
        var at = linux.sockaddr.in{ .port = 0, .addr = std.mem.nativeToBig(u32, 0x7f000001) };
        var n: linux.socklen_t = @sizeOf(linux.sockaddr.in);
        _ = linux.bind(l, @ptrCast(&at), n);
        _ = linux.listen(l, 8);
        _ = linux.getsockname(l, @ptrCast(&at), &n);
        const pid = linux.fork();
        if (pid == 0) {
            while (true) {
                const c: i32 = @intCast(linux.accept4(l, null, null, 0));
                var b: [4096]u8 = undefined;
                _ = sys.read(c, &b) catch 0;
                var o: [4096]u8 = undefined;
                sys.writeAll(c, std.fmt.bufPrint(&o, "HTTP/1.1 200 OK\r\nContent-Length: {d}\r\nConnection: close\r\n\r\n{s}", .{ ans.len, ans }) catch "") catch {};
                sys.close(c);
            }
        }
        sys.close(l);
        agent.cfg.url.port = std.mem.bigToNative(u16, at.port);
        agent.cfg.url.host = "server";
        agent.cfg.url.name = "server";
        agent.cfg.url.base = "/v1";
        for ([_][]const u8{ "\r", "\x1b[B\r", "th\r", "\x03", "two\r" }) |ks| {
            agent.ctx_limit = 5;
            send(ks);
            tui.modelPicker();
            line.print("\n={s} {d}", .{ agent.cfg.model, agent.ctx_limit });
            show();
            drain(ed);
        }
        for ([_][]const u8{ "one", "two", "vendor/three-漢", "other" }) |m| {
            agent.ctx_limit = 7;
            tui.switchModel(m, 0, null);
            line.print("\n={s} {d}\n", .{ agent.cfg.model, agent.ctx_limit });
            show();
        }
        const old = sys.envp;
        var env: [16][*:0]const u8 = undefined;
        @memcpy(env[0..old.len], old);
        env[old.len] = "AWL_MODELS= one,two ,, three,";
        sys.envp = env[0 .. old.len + 1];
        for (0..5) |_| tui.cycleModel();
        sys.envp = old;
        send("\x03");
        tui.cycleModel();
        drain(ed);
        _ = linux.kill(@intCast(pid), .KILL);
        var st: u32 = 0;
        _ = linux.wait4(@intCast(pid), &st, 0, null);
    }
    agent.cfg.url.port = 1;
    tui.modelPicker();
    agent.setModel("m1");
    var l: [3]session.Entry = undefined;
    for (&l, [_][]const u8{ "20991212-055535-1.jsonl", "short.jsonl", "20990101-000000-22.jsonl" }, [_][]const u8{ "fix the bug", "", "漢字 and a prompt that is long enough to be cut in a window of eighty columns" }) |*e, n, f| {
        @memcpy(e.name[0..n.len], n);
        e.name_n = n.len;
        @memcpy(e.first[0..f.len], f);
        e.first_n = f.len;
    }
    session.path = "/some/where/short.jsonl";
    for ([_][]const u8{ "\r", "漢\r", "\x1b[B\x1b[B\x1b[B\r", "\x07" }) |ks| {
        send(ks);
        const r = tui.resumePicker(&l);
        line.print("\n={d}", .{opt(r)});
        show();
        drain(ed);
    }
    session.path = "";
}

/// Rewind: the prompts listed, one picked, the conversation cut there.
fn rewinds(ed: *tui.Editor) void {
    newInput();
    ui.color = true;
    session.setMeta("m1", session.start_cwd);
    const prompts = [_][]const u8{ "first prompt", "  second\nwith two lines", "[a note awl put before it]\n\nthird 漢字 prompt that is long enough to be cut somewhere in a narrow window of eighty columns", "last" };
    for (0..12) |i| {
        size(24, if (i % 2 == 0) 80 else 30);
        session.restart();
        agent.msgs.reset();
        agent.n_msgs = 0;
        agent.n_starts = 0;
        for (prompts) |p| agent.user(p);
        const old = session.path;
        var ob: [600]u8 = undefined;
        @memcpy(ob[0..old.len], old);
        if (i % 3 == 2) _ = agents.putSidecar(old, ".title", "A title (before rewind)");
        g.truncate(0);
        for (0..i % 4) |_| g.add("\x1b[B");
        g.add(if (i == 7) "\x03" else "\r");
        send(g.items());
        ed.len = 0;
        ed.cur = 0;
        tui.esc_armed = sys.nowNs();
        ed.loneEsc();
        line.print("\n={d} {d} {d} {d} ", .{ agent.n_msgs, agent.n_starts, bit(std.mem.eql(u8, session.path, ob[0..old.len])), tui.esc_armed });
        text(ed.text[0..ed.len]);
        var pb: [700]u8 = undefined;
        var tb: [300]u8 = undefined;
        const t = sys.readFile(std.fmt.bufPrint(&pb, "{s}.title", .{ob[0 .. old.len - 6]}) catch "", &tb) catch "none";
        line.print(" title {s} note {s}", .{ t, agent.pending_note.items() });
        agent.pending_note.reset();
        show();
        drain(ed);
    }
    agent.msgs.reset();
    agent.n_msgs = 0;
    tui.esc_armed = 0;
    ed.rewind();
}

/// $EDITOR that fails, that writes more than fits, in full screen; piped stdin; the key log; a rewind that puts a file back.
fn others(ed: *tui.Editor) void {
    newInput();
    ui.color = true;
    size(24, 80);
    ed.insert("one\ntwo ");
    ed.render();
    put("fail");
    ed.externalEditor();
    state(ed);
    ed.render();
    _ = linux.unlinkat(linux.AT.FDCWD, "fail", 0);
    ed.externalEditor();
    state(ed);
    tui.enterFull();
    hush();
    ed.externalEditor();
    state(ed);
    hush();
    tui.leaveFull();
    const old = sys.envp;
    var env: [16][*:0]const u8 = undefined;
    @memcpy(env[0..old.len], old);
    env[old.len] = "VISUAL=sh ../big.sh";
    sys.envp = env[0 .. old.len + 1];
    ed.externalEditor();
    state(ed);
    env[old.len] = "VISUAL=rm";
    ed.len = 3;
    ed.cur = 1;
    ed.externalEditor();
    state(ed);
    sys.envp = old;
    ed.len = 0;
    ed.cur = 0;

    send("  /mode \r\n\n/nosuch thing\n   \n");
    send("/mo");
    send("de full\n/mode ask\n/quit\n/mode");
    line.print("\nplain {d}\n", .{tui.plain()});
    show();
    drain(ed);
    send("/mode\n/mode plan");
    _ = linux.shutdown(in_fd, linux.SHUT.WR);
    line.print("\nplain {d}\n", .{tui.plain()});
    show();
    tools.mode = .ask;

    newInput();
    tui.keylog_path = "nodir/keys";
    tui.keylog("x");
    line.print("\nlog {d}\n", .{bit(tui.keylog_path == null)});
    tui.keylog_path = "keys";
    var all: [256]u8 = undefined;
    for (&all, 0..) |*c, i| c.* = @intCast(i);
    tui.keylog(&all);
    tui.keylog("");
    tui.keylog("abc");
    tui.keylog_path = null;
    var kb: [4096]u8 = undefined;
    const kn = (sys.readFile("keys", &kb) catch @panic("keys")).len;
    var it = std.mem.splitScalar(u8, kb[0..kn], '\n');
    while (it.next()) |l| { // without the time
        line.add(l[std.mem.indexOfScalar(u8, l, ' ') orelse 0 ..]);
        line.byte('\n');
    }
    show();

    tools.mode = .full;
    session.setMeta("m1", session.start_cwd);
    for ([_][]const u8{ "\r", "\x1b[B\r", "\x03" }) |second| {
        session.restart();
        agent.msgs.reset();
        agent.n_msgs = 0;
        agent.n_starts = 0;
        put("kept.txt");
        agent.user("first");
        agent.user("second");
        var o = Buf.init(65536);
        const wrote = tools.run("write", "{\"path\":\"kept.txt\",\"content\":\"new text\\n\"}", &o) catch @panic("write");
        line.print("\nwrote {d} {s}\n", .{ bit(wrote.ok), o.items() });
        show();
        send("\r");
        const pid = linux.fork();
        if (pid == 0) { // once the first Enter was taken as a key
            const ts = linux.timespec{ .sec = 0, .nsec = 300 * std.time.ns_per_ms };
            _ = linux.nanosleep(&ts, null);
            send(second);
            linux.exit(0);
        }
        ed.rewind();
        var st: u32 = 0;
        _ = linux.wait4(@intCast(pid), &st, 0, null);
        const n = (sys.readFile("kept.txt", &kb) catch @panic("kept")).len;
        line.print("\n={d} file {d} note {s}", .{ agent.n_msgs, n, agent.pending_note.items() });
        agent.pending_note.reset();
        show();
        state(ed);
        drain(ed);
    }
}

/// ← at an empty prompt: the agents & sessions view, with nothing to list, closed again; the same view left open by a turn.
fn view(ed: *tui.Editor) void {
    ui.color = true;
    for (0..6) |i| {
        newInput();
        size(24, if (i % 2 == 0) 80 else 50);
        if (i >= 4) tui.enterFull();
        send("\x1b[D");
        send("\x1b[B");
        send("\x03");
        send("typed after");
        to_go = 0;
        if (i % 3 == 2) {
            tui.modal = true;
            tui.dash_busy = true;
            ui.hold(true);
            dash.open();
            ed.resumeDash();
        }
        _ = ed.read();
        line.print("\n= {d}{d} {d}\n", .{ bit(tui.modal), bit(tui.dash_busy), bit(tui.watching()) });
        show();
        if (i >= 4) tui.leaveFull();
    }
}

/// Background agents' status files, and what the prompt says when one changes.
fn polls(dir: []const u8) void {
    ui.color = true;
    size(24, 80);
    var pb: [600]u8 = undefined;
    const states = [_][]const u8{ "running", "waiting", "done", "failed", "stopped", "timed_out", "idle" };
    for (0..60) |i| {
        const s = states[rnd() % states.len];
        const kind = if (rnd() % 6 == 0) "tui" else "bg";
        const end = rnd() % 4;
        line.print("{{\"role\":\"user\",\"content\":\"task {d} with a title that is quite a bit longer than fifty columns\"}}\n", .{i});
        if (end == 1) line.add("{\"awl\":\"end\",\"outcome\":\"failed\",\"ms\":5,\"error\":\"the server went away\"}\n");
        if (end == 2) line.add("{\"awl\":\"end\",\"outcome\":\"deadline\",\"ms\":5}\n");
        put(std.fmt.bufPrint(&pb, "{s}/agent.jsonl", .{dir}) catch unreachable);
        line.print("{{\"pid\":4321,\"kind\":\"{s}\",\"state\":\"{s}\",\"step\":1,\"since\":1,\"at\":1}}\n", .{ kind, s });
        put(std.fmt.bufPrint(&pb, "{s}/agent.live", .{dir}) catch unreachable);
        const quiet = rnd() % 8 == 0;
        const r = tui.pollAgentsAs(quiet);
        line.print("\n={s} {s} {d} {d} {d} {d}\n", .{ s, kind, bit(r), tui.agent_sum.running, tui.agent_sum.waiting, bit(tui.watching()) });
        show();
    }
    _ = linux.unlinkat(linux.AT.FDCWD, sys.z(&pb, std.fmt.bufPrint(&pb, "{s}/agent.live", .{dir}) catch unreachable), 0);
    _ = tui.pollAgentsAs(true);
}
fn put(p: []const u8) void {
    const f = sys.open(p, .{ .ACCMODE = .WRONLY, .CREAT = true, .TRUNC = true, .CLOEXEC = true }, 0o600) catch @panic("put");
    sys.writeAll(f, line.items()) catch @panic("put");
    sys.close(f);
    line.truncate(0);
}

pub fn main(init: std.process.Init) !void {
    var it = init.minimal.args.iterate();
    _ = it.next();
    const work: []const u8 = it.next().?;
    const to: []const u8 = it.next().?;
    const only: ?[]const u8 = it.next();
    const seed = if (it.next()) |n| try std.fmt.parseInt(u64, n, 10) else 0; // other keys than the pinned ones
    var zb: [600]u8 = undefined;
    var pb: [600]u8 = undefined;
    for ([_][]const u8{ "", "/proj", "/proj/.git", "/proj/d", "/proj/d/sub", "/state", "/state/awl", "/state/awl/sessions", "/conf", "/conf/awl", "/conf/awl/prompts" }) |d| {
        _ = linux.mkdirat(linux.AT.FDCWD, sys.z(&zb, try std.fmt.bufPrint(&pb, "{s}{s}", .{ work, d })), 0o700);
    }
    for ([_][]const u8{ "proj/unique.txt", "proj/prefix_one", "proj/prefix_two", "proj/.hidden", "proj/d/only", "proj/wide漢字.md" }) |f| put(try std.fmt.bufPrint(&pb, "{s}/{s}", .{ work, f }));
    line.add("ref: refs/heads/main\n");
    put(try std.fmt.bufPrint(&pb, "{s}/proj/.git/HEAD", .{work}));
    line.add("# mine\ndo $ARGUMENTS\n");
    put(try std.fmt.bufPrint(&pb, "{s}/conf/awl/prompts/mine.md", .{work}));
    line.add("printf 'was %s\\n漢 edited \\n\\n' \"$(wc -c < \"$1\")\" > \"$1.new\"; cat \"$1.new\" > \"$1\"; rm \"$1.new\"; [ -e fail ] && exit 3; exit 0\n");
    put(try std.fmt.bufPrint(&pb, "{s}/ed.sh", .{work}));
    line.add("head -c 4194400 /dev/zero | tr '\\0' '\\351' > \"$1\"\n");
    put(try std.fmt.bufPrint(&pb, "{s}/big.sh", .{work}));
    _ = linux.chdir(sys.z(&zb, try std.fmt.bufPrint(&pb, "{s}/proj", .{work})));
    var e: [5][:0]u8 = undefined;
    e[0] = try std.fmt.allocPrintSentinel(init.gpa, "HOME={s}", .{work}, 0);
    e[1] = try std.fmt.allocPrintSentinel(init.gpa, "XDG_STATE_HOME={s}/state", .{work}, 0);
    e[2] = try std.fmt.allocPrintSentinel(init.gpa, "XDG_CONFIG_HOME={s}/conf", .{work}, 0);
    e[3] = try std.fmt.allocPrintSentinel(init.gpa, "EDITOR=sh {s}/ed.sh", .{work}, 0);
    const env = [_][*:0]const u8{ e[0], e[1], e[2], e[3], "PATH=/usr/bin:/bin" };
    sys.envp = &env;

    // the terminal: a pty, and a child that copies what is written to it
    const pty = try sys.open("/dev/ptmx", .{ .ACCMODE = .RDWR, .NOCTTY = true, .CLOEXEC = true }, 0);
    var n: c_int = 0;
    _ = linux.ioctl(pty, linux.T.IOCSPTLCK, @intFromPtr(&n));
    _ = linux.ioctl(pty, linux.T.IOCGPTN, @intFromPtr(&n));
    const tty = try sys.open(try std.fmt.bufPrint(&pb, "/dev/pts/{d}", .{n}), .{ .ACCMODE = .RDWR, .NOCTTY = true, .CLOEXEC = true }, 0);
    var t: linux.termios = undefined;
    _ = linux.ioctl(tty, linux.T.CGETS, @intFromPtr(&t));
    t.iflag = .{};
    t.oflag = .{};
    t.lflag = .{};
    _ = linux.ioctl(tty, linux.T.CSETS, @intFromPtr(&t));
    const pid = linux.fork();
    if (pid == 0) {
        sys.close(tty);
        const f = try sys.open(to, .{ .ACCMODE = .WRONLY, .CREAT = true, .TRUNC = true }, 0o600);
        var b: [65536]u8 = undefined;
        while (true) {
            const k = sys.read(pty, &b) catch break;
            if (k == 0) break;
            try sys.writeAll(f, b[0..k]);
        }
        linux.exit(0);
    }
    _ = linux.dup2(tty, 1);
    sys.close(tty);
    sys.close(pty);

    tui.bigBuffersLazy();
    tui.orig = t;
    tui.have_orig = true;
    tui.title_on = true;
    agent.cfg.model = "m1";
    agent.cfg.url.host = "nowhere";
    agent.cfg.url.name = "nowhere";
    agent.cfg.url.base = "/v1";
    agent.cfg.url.port = 1;
    session.start_cwd = try std.fmt.allocPrint(init.gpa, "{s}/proj", .{work});
    var ed = tui.Editor{ .text = tui.text_mem };
    tui.editor = &ed;
    for ([_][]const u8{ "pure", "edit", "pick", "dash", "large", "servers", "rewind", "poll", "others", "view" }, 0..) |name, i| {
        if (only) |o| if (!std.mem.eql(u8, o, name)) continue;
        x = 77 + i + 1000 * seed;
        line.print("\n==== {s}\n", .{name});
        show();
        switch (i) {
            0 => pure(4000),
            1 => editing(&ed, 3000),
            2 => pickers(&ed, 400),
            3 => dashKeys(&ed, 300),
            4 => large(&ed),
            5 => servers(&ed),
            6 => rewinds(&ed),
            8 => others(&ed),
            9 => view(&ed),
            else => polls(try std.fmt.bufPrint(&pb, "{s}/state/awl/sessions", .{work})),
        }
        if (screen.on) tui.leaveFull();
    }
    sys.close(1);
    var st: u32 = 0;
    _ = linux.wait4(@intCast(pid), &st, 0, null);
}
