// Reference output for src/tui_diff_tests.blood, from the Zig code itself: the status line, the prompt
// rows of a running turn, the title, full-screen keys and frames, type-ahead keys and the slash
// commands that need no server. Not part of any build. It calls private functions of tui.zig, so it
// runs on a copy with every top-level name made public:
//     mkdir /tmp/ref && cp src/*.zig scripts/zigref-tui.zig /tmp/ref && cd /tmp/ref
//     sed -i -E 's/^(fn|var|const) /pub \1 /; s/^    fn /    pub fn /' tui.zig
//     printf 'pub const version: []const u8 = "0.6.0";\npub const commit: []const u8 = "x";\npub const no_skills = false;\npub const no_todo = false;\n' > bo.zig
//     zig build-exe -OReleaseSmall --cache-dir c --dep build_options -Mroot=zigref-tui.zig -Mbuild_options=bo.zig
//     mkdir home && ./zigref-tui home > out        (home: an absolute path; it does not appear in the output)
// `steps` runs in a child whose fds 0 and 1 are a pty of its own; all it writes there is the output.
// The Blood test redoes the same steps and pins the length of `out` and its FNV-1a. Change both
// sides together.
const std = @import("std");
const linux = std.os.linux;
const Buf = @import("buf.zig").Buf;
const sys = @import("sys.zig");
const ui = @import("ui.zig");
const look = @import("look.zig");
const tools = @import("tools.zig");
const screen = @import("screen.zig");
const sandbox = @import("sandbox.zig");
const agent = @import("agent.zig");
const agents = @import("agents.zig");
const session = @import("session.zig");
const tui = @import("tui.zig");
const image = @import("image.zig");

var x: u64 = 43;
fn rnd() u64 {
    x = x *% 6364136223846793005 +% 1442695040888963407;
    return x >> 33;
}
const frags = [_][]const u8{
    "make ", "wheel ", "漢字", "é", "\n", " ", "215 lines", "/home/u/p/src/a.zig ", "🚀", "e\u{301}", "a_very_long_word_that_does_not_fit_in_a_narrow_window ", "x = 1\n", "\t", "\xff", "ab", "c",
};
fn text(to: *Buf, n: u64) void {
    for (0..rnd() % (n + 1)) |_| to.add(frags[rnd() % frags.len]);
}
fn pick(comptime n: usize, l: [n][]const u8) []const u8 {
    return l[rnd() % n];
}
fn bit(v: bool) u8 {
    return @intFromBool(v);
}

var o = Buf.init(1 << 28);
fn flush() void {
    sys.writeAll(1, o.items()) catch @panic("write");
    o.truncate(0);
}
const status = [_][]const u8{
    "model,mode,branch,net,agents,ctx", "ctx", "", "off", "think,view,mode", " dir , session,tokens,ctx", "agents,model", "ctx,model", "x,,mode", "view", "tokens", "model,mode,ctx",
};
const models = [_][]const u8{ "qwen3-coder-30b", "a-model-with-a-name-longer-than-thirty-two-columns", "漢字漢字漢字漢字漢字漢字漢字漢字漢字", "m" };
const cwds = [_][]const u8{ "/home/u/p", "/", ".", "/home/u/é漢字", "/x/a\x1b[31mb\x07", "/x/\u{202e}ab\u{9b}\u{2066}c\xffd\xe6\xbc", "/x/a_long_name_a_long_name_a_long_name_a_long_name_a_long_name_a_long_name_a_long_name_a_long_name_a_long_name_a_long_name_a_long_name_", "/home/u" };
var draft = Buf.init(1 << 20);
var pathb = Buf.init(4096);
var ed: tui.Editor = .{};
var home: []const u8 = "";

fn setup() void {
    const d = rnd() % 5;
    ui.color = d != 0;
    ui.no_color = d == 4;
    look.mono = d == 4;
    if (d == 2) look.pretend(.{ 26, 27, 38 }, .{ 169, 177, 214 }) else if (d == 3) look.pretend(.{ 250, 250, 245 }, .{ 40, 40, 50 }) else look.pretend(null, .{ 200, 200, 200 });
    const cols = ([_]u16{ 80, 100, 140, 60, 59, 40, 30, 20, 13, 200 })[rnd() % 10];
    const rows = ([_]u16{ 24, 50, 100, 30, 12, 9, 8, 4 })[rnd() % 8];
    var ws = std.posix.winsize{ .row = rows, .col = cols, .xpixel = 0, .ypixel = 0 };
    if (linux.errno(linux.ioctl(1, linux.T.IOCSWINSZ, @intFromPtr(&ws))) != .SUCCESS) @panic("winsize");
    tui.status_items = status[rnd() % status.len];
    agent.cfg.model = models[rnd() % models.len];
    tools.mode = @enumFromInt(rnd() % 5);
    sandbox.on = rnd() % 2 == 0;
    sandbox.net = rnd() % 2 == 0;
    sandbox.missing = rnd() % 4 == 0;
    sandbox.no_net = rnd() % 6 == 0;
    agent.ctx_tokens = ([_]u64{ 0, 7, 12345, 61000, 85000, 99999 })[rnd() % 6];
    agent.ctx_limit = ([_]u64{ 0, 100000, 131072 })[rnd() % 3];
    agent.token_use = .{ .input = rnd() % 3000000, .output = rnd() % 100000, .cached = rnd() % 1000 };
    tui.agent_sum = .{ .running = rnd() % 3, .waiting = (rnd() % 6) / 3 };
    tui.branch = ([_][]const u8{ "", "main", "feature/a-long-branch-name", "é" })[rnd() % 4];
    ui.busy = rnd() % 4 == 0;
    ui.view = @enumFromInt(rnd() % 4);
    ui.think_view = @enumFromInt(rnd() % 3);
    session.start_cwd = cwds[rnd() % cwds.len];
    session.path = "/home/u/.local/state/awl/sessions/20261212-055535-64096.jsonl";
    tui.esc_armed = if (rnd() % 10 == 0) 5 else 0;
    ui.sel_until = if (rnd() % 5 == 0) std.math.maxInt(u64) else 0;
    ui.sel_hint = "copied 3 lines";
}

fn title() void {
    tui.title_on = true;
    tui.setTitle(pick(3, .{ "", "?", "⋯" }));
    tui.title_on = false;
}
fn rowsOf() void {
    draft.truncate(0);
    text(&draft, 60);
    ui.draft = draft.items();
    const w = rnd() % 120;
    const at = tui.busyRows(&o, w);
    o.print("|{d}|", .{at});
    ui.draft = "";
}
const mouse = [_][]const u8{ "5~", "6~", "F", "4~", "<64;1;1M", "<65;3;3M", "<0;3;2M", "<32;9;4M", "<0;12;5m", "<1;2;2M", "<;;M", "<300;x;1M", "A", "<2;1;1m", "3~" };
fn full() void {
    const busy = ui.busy;
    screen.on = true;
    ui.redraw = &tui.fullDraw;
    draft.truncate(0);
    text(&draft, 200);
    screen.feed(draft.items());
    draft.truncate(0);
    text(&draft, 40);
    ed.text = tui.text_mem;
    @memcpy(ed.text[0..draft.len], draft.items());
    ed.len = draft.len;
    ed.cur = rnd() % (draft.len + 1);
    while (ed.cur < ed.len and (ed.text[ed.cur] & 0xC0) == 0x80) ed.cur += 1;
    ed.foot = rnd() % 5 != 0;
    tui.editor = if (rnd() % 4 == 0) null else &ed;
    ui.busy = false;
    flush();
    tui.fullDraw();
    for (0..rnd() % 8) |_| {
        const hit = tui.scrollKey(mouse[rnd() % mouse.len]);
        o.print("|{d} {d}|", .{ bit(hit), screen.scroll });
        flush();
    }
    if (rnd() % 3 == 0) {
        tui.leaveFull();
        o.print("|{d} {d}|", .{ bit(screen.on), screen.lineCount() });
    }
    screen.on = false;
    ui.redraw = null;
    tui.editor = null;
    ui.busy = busy;
}
const typed = [_][]const u8{ "a", "é", "漢", " ", "\n", "\r\n", "\r", "\t", "\x7f", "\x08", "\x15", "\x14", "\x0f", "\x1b[A", "\x1bOH", "\x1b[3~", "\x1b[200~", "\x1b[201~", "\x1b\r", "\x1bx", "/mode", "!ls", "\x1b[I", "\x1b[O", "\x1b[D", "\x1b[Z", "\x01", "\x1b[<0;1;1M" };
fn typing() void {
    ui.busy = false;
    var in = Buf.init(4096);
    defer in.free();
    for (0..1 + rnd() % 14) |_| in.add(typed[rnd() % typed.len]);
    for (in.items(), 1..) |c, i| {
        tui.ta_rest = if (i == in.len) " " else in.items()[i..];
        tui.key(c);
    }
    dump();
    if (rnd() % 3 == 0) {
        tui.ta_paste = false;
        tui.esc = .none;
        tui.queueDraft();
        dump();
    }
    if (rnd() % 4 == 0) {
        tui.ta_paste = false;
        tui.paste = .{};
        tui.esc = .none;
        tui.replay_n = 0;
        tui.draft_n = 0;
        tui.want_dash = false;
        tui.cmd_n = 0;
        ui.held = "";
        if (rnd() % 2 == 0) {
            tui.q_n = 0;
            tui.q_count = 0;
        }
    }
}
fn dump() void {
    o.print("[{s}|{s}|{s}|{s}|{s}|{d} {d} {d} {d} {d} {d} {d} {d}]", .{ tui.draft_mem[0..tui.draft_n], tui.q_mem[0..tui.q_n], tui.cmd_mem[0..tui.cmd_n], ui.held, tui.replay[0..tui.replay_n], tui.q_count, @intFromEnum(tui.esc), tui.seq_n, bit(tui.ta_paste), bit(tui.want_dash), tui.paste.m, bit(tui.paste.cr), @intFromEnum(agents.focus) });
}
const commands = [_][]const u8{
    "/mode", "/mode plan", "/mode full", "/mode ask", "/mode nope", "/mode  auto ", "/network", "/network x", "/network on", "/network off", "/online", "/offline", "/model", "/copy", "/copy code", "/view", "/view compact", "/view behind", "/view x", "/think", "/think full", "/think off", "/think x", "/context", "/rewind", "/agents", "/bg", "/bg /skill:nope do it", "/agy x", "/quota nope", "/expand", "/expand 3", "/compactx", "/modest", "/moder", "/quit", "/exit", "/", "/frob", "/resume", "/resume 7", "/resume x", "/undo", "/usage", "/copy x", "/agy\tx y", "/think last", "/help",
};
const replies = [_][]const u8{ "", "\n\n", "one\ntwo\n", "text\n```zig\nconst a = 1;\n```\nmore\n```\nlast\nblock\n```\n" };
fn commandsOf() void {
    ui.busy = false;
    ui.reply.truncate(0);
    ui.reply.add(replies[rnd() % replies.len]);
    if (rnd() % 3 == 0) _ = ui.keepOutput("kept\noutput", false, false);
    // the network does not change here: that would restart a sandbox
    const c = commands[rnd() % commands.len];
    if (std.mem.startsWith(u8, c, "/net") or std.mem.startsWith(u8, c, "/o")) sandbox.net = std.mem.eql(u8, c, "/network on") or std.mem.eql(u8, c, "/online");
    session.start_cwd = home;
    o.print("\n{s}: ", .{c});
    flush();
    const r = tui.command(c);
    o.print("|{s} {s} {s}|", .{ if (r) |q| (if (q) "quit" else "go") else "none", agent.mode_note, agent.pending_note.items() });
    agent.pending_note.reset();
    agent.mode_note = "";
}
fn pure() void {
    ui.busy = false;
    draft.truncate(0);
    const n = rnd() % 3;
    if (n == 0) draft.add("[note]\n\n");
    text(&draft, 6);
    if (n == 1) draft.add("\n\n<file path=\"x\">\nabc</file>");
    o.print("({s})", .{tui.promptText(draft.items())});
    o.print("({s})", .{tui.cutCols(draft.items(), rnd() % 20)});
    tui.shownLine(&o, draft.items());
    var hb: [512]u8 = undefined;
    o.print("({s})", .{tui.homeDir(&hb)});
    flush();
    tui.userMode(@enumFromInt(rnd() % 5));
    tui.cycleMode();
    tui.copy(draft.items());
}
/// git_branch's cases, and @path words.
fn files() void {
    const heads = [_][]const u8{ "ref: refs/heads/main\n", "ref: refs/heads/a/b\r\n", "0123456789abcdef0123\n", "ref: refs/tags/x\n", "", "ref: refs/heads/" ++ "x" ** 200 };
    session.start_cwd = home;
    var bb: [128]u8 = undefined;
    o.print("[{s}]", .{tui.gitBranch(&bb)});
    var pb: [4096]u8 = undefined;
    const git = std.fmt.bufPrint(&pb, "{s}/.git", .{home}) catch unreachable;
    mkdir(git);
    for (heads) |h| {
        put(".git/HEAD", h);
        o.print("[{s}]", .{tui.gitBranch(&bb)});
    }
    _ = linux.unlinkat(linux.AT.FDCWD, sys.z(&zb, std.fmt.bufPrint(&pb, "{s}/.git/HEAD", .{home}) catch unreachable), 0);
    _ = linux.unlinkat(linux.AT.FDCWD, sys.z(&zb, std.fmt.bufPrint(&pb, "{s}/.git", .{home}) catch unreachable), linux.AT.REMOVEDIR);
    mkdir(std.fmt.bufPrint(&pb, "{s}/real", .{home}) catch unreachable);
    put("real/HEAD", "ref: refs/heads/tree\n");
    for ([_][]const u8{ "gitdir: real\n", "gitdir: /nowhere\n", "x\n" }) |g| {
        put(".git", g);
        o.print("[{s}]", .{tui.gitBranch(&bb)});
    }
    _ = linux.chdir(sys.z(&zb, home));
    put("a.txt", "one\ntwo");
    put("b.txt", "x\n");
    put("bin", "a\x00b");
    put("big", "y" ** (32 << 10));
    put("not.png", "text");
    put("yes.PNG", "\x89PNG\r\n\x1a\n and the rest");
    var msg = Buf.init(1 << 20);
    for ([_][]const u8{ "see @a.txt, and (@b.txt) @b.txt! @bin @big @none @ @@ @real", "@not.png @yes.PNG @yes.PNG) @none.gif", "@a.txt @a.txt @a.txt @a.txt @a.txt @a.txt @a.txt @a.txt @a.txt @a.txt @a.txt @a.txt @a.txt @a.txt @a.txt @a.txt @a.txt @a.txt", "@yes.PNG @yes.PNG @yes.PNG @yes.PNG @yes.PNG @yes.PNG @yes.PNG @yes.PNG @yes.PNG" }) |t| {
        msg.truncate(0);
        flush();
        tui.attach(t, &msg);
        o.print("\n<<{s}>> {d}\n", .{ msg.items(), tools.files_read.n });
    }
    image.reset();
}
var zb: [4096]u8 = undefined;
fn mkdir(p: []const u8) void {
    _ = linux.mkdirat(linux.AT.FDCWD, sys.z(&zb, p), 0o755);
}
fn put(name: []const u8, data: []const u8) void {
    var pb: [4096]u8 = undefined;
    const f = sys.open(std.fmt.bufPrint(&pb, "{s}/{s}", .{ home, name }) catch unreachable, .{ .ACCMODE = .WRONLY, .CREAT = true, .TRUNC = true }, 0o644) catch @panic("open");
    sys.writeAll(f, data) catch @panic("write");
    sys.close(f);
}
fn welcomes() void {
    for (0..60) |i| {
        setup();
        ui.busy = false;
        session.start_cwd = home;
        agent.n_msgs = if (rnd() % 3 == 0) 4 else 1;
        agent.project_agents_md = rnd() % 3 == 0;
        sandbox.enforce = true;
        const sk = @import("skills.zig");
        sk.untrusted = rnd() % 2;
        sk.untrusted_prompts = rnd() % 2;
        sk.untrusted_agents = rnd() % 2;
        if (i == 0) sys.envp = &off_env else sys.envp = &on_env;
        o.print("\n== welcome {d}\n", .{i});
        flush();
        tui.welcome();
        o.print("|{d}|", .{if (tui.play != null) tui.play.?.under.n else 99});
        tui.play = null;
        ui.row_log = null;
    }
    sys.envp = &on_env;
}
var env1: [600]u8 = undefined;
var env2: [600]u8 = undefined;
var on_env = [_][*:0]const u8{ "", "", "PATH=/usr/bin:/bin" };
var off_env = [_][*:0]const u8{ "", "", "PATH=/usr/bin:/bin", "AWL_WELCOME=off" };

fn steps() void {
    tui.bigBuffersLazy();
    setup();
    for (0..1500) |i| {
        setup();
        o.print("\n== {d}\n", .{i});
        const k = rnd() % 12;
        if (k <= 2) {
            tui.footer(&o, rnd() % 210);
        } else if (k == 3) {
            flush();
            title();
        } else if (k == 4) {
            rowsOf();
        } else if (k <= 6) {
            full();
        } else if (k <= 8) {
            typing();
        } else if (k <= 10) {
            commandsOf();
        } else pure();
    }
    setup();
    files();
    welcomes();
    o.add("\nTHE END\n");
    flush();
}

pub fn main(init: std.process.Init) !void {
    const args = try init.minimal.args.toSlice(init.arena.allocator());
    home = args[1];
    on_env[0] = (std.fmt.bufPrintZ(&env1, "HOME={s}", .{home}) catch unreachable).ptr;
    on_env[1] = (std.fmt.bufPrintZ(&env2, "XDG_STATE_HOME={s}/st", .{home}) catch unreachable).ptr;
    off_env[0] = on_env[0];
    off_env[1] = on_env[1];
    sys.envp = &on_env;
    const pty: i32 = @intCast(linux.openat(linux.AT.FDCWD, "/dev/ptmx", .{ .ACCMODE = .RDWR, .NOCTTY = true, .CLOEXEC = true }, 0));
    var v: c_int = 0;
    _ = linux.ioctl(pty, linux.T.IOCSPTLCK, @intFromPtr(&v));
    _ = linux.ioctl(pty, linux.T.IOCGPTN, @intFromPtr(&v));
    var nb: [64]u8 = undefined;
    const far: i32 = @intCast(linux.openat(linux.AT.FDCWD, (std.fmt.bufPrintZ(&nb, "/dev/pts/{d}", .{v}) catch unreachable).ptr, .{ .ACCMODE = .RDWR, .NOCTTY = true }, 0));
    var t: linux.termios = undefined;
    _ = linux.ioctl(far, linux.T.CGETS, @intFromPtr(&t));
    t.oflag.OPOST = false;
    t.lflag.ECHO = false;
    t.lflag.ICANON = false;
    _ = linux.ioctl(far, linux.T.CSETS, @intFromPtr(&t));
    const pid = linux.fork();
    if (pid == 0) {
        _ = linux.dup2(far, 0);
        _ = linux.dup2(far, 1);
        steps();
        linux.exit_group(0);
    }
    sys.close(far);
    var b: [4096]u8 = undefined;
    while (true) {
        const n = sys.read(pty, &b) catch 0;
        if (n == 0) break;
        try sys.writeAll(1, b[0..n]);
    }
}
