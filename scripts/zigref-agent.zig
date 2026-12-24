// Reference output for the "differential: ..." test of src/agent_tests.blood, from the Zig code itself.
// Not part of any build. To run it, put it beside a copy of the Zig sources, with agent.zig's private
// names made `pub` (the commands are in the header of zigref-agent-usage.zig):
//     mkdir D && ./ref D 40 > out       (D: a new, empty folder, by its whole path)
// The Blood test redoes the same steps with the same generator and pins the length of `out` and its FNV-1a.
// What it walks: the start of a request (model, options, tools, system prompt) for made-up settings, prompt
// files, AGENTS.md / GEMINI.md, skills, sandbox and tool states; the `start` record; a prompt and a model switch.
// The folder's path reads @D; the date, the system's name, the pid, version and head's length are left out.
const std = @import("std");
const linux = std.os.linux;
const sys = @import("sys.zig");
const agent = @import("agent.zig");
const session = @import("session.zig");
const sandbox = @import("sandbox.zig");
const skills = @import("skills.zig");
const redact = @import("redact.zig");
const image = @import("image.zig");
const tools = @import("tools.zig");
const plan = @import("plan.zig");
const agy = @import("agy.zig");
const ui = @import("ui.zig");
const Buf = @import("buf.zig").Buf;

var x: u64 = 0;
fn rnd() u64 {
    x = x *% 6364136223846793005 +% 1442695040888963407;
    return x >> 33;
}
var out = Buf.init(1 << 28);
var raw = Buf.init(1 << 26);
var notes = Buf.init(1 << 20);
var d: []const u8 = "";
var env_mem = Buf.init(1 << 20);
var envp: [32][*:0]const u8 = undefined;
var env_n: usize = 0;

const frags = [_][]const u8{ "Use tabs. ", "\"quoted\" ", "\\n ", "\n", "\xc3\xa9", "\xff", "\x02", "# Rules\n", "\t", "$HOME ", "\xe6\x97\xa5\r\n" };
const models = [_][]const u8{ "m", "gemini-3-pro", "v/m\"q\"", "Qwen3.6-27B" };

fn text(b: *Buf, big: bool) void {
    b.reset();
    for (0..rnd() % 9) |_| b.add(frags[rnd() % frags.len]);
    if (big) {
        const n = ([_]u64{ 0, 9000, 16383, 23000, 33000 })[rnd() % 5];
        for (0..n) |_| b.byte('r');
    }
}
/// `D/<k>/<name>` with `t` in it, its folders made on the way.
fn put(k: usize, name: []const u8, t: []const u8) void {
    var pb: [600]u8 = undefined;
    const p = std.fmt.bufPrint(&pb, "{s}/{d}/{s}", .{ d, k, name }) catch unreachable;
    var zb: [600]u8 = undefined;
    var i: usize = 1;
    while (std.mem.indexOfScalarPos(u8, p, i, '/')) |s| : (i = s + 1) _ = linux.mkdirat(linux.AT.FDCWD, sys.z(&zb, p[0..s]), 0o700);
    const f = sys.open(p, .{ .ACCMODE = .WRONLY, .CREAT = true, .TRUNC = true }, 0o600) catch unreachable;
    sys.writeAll(f, t) catch unreachable;
    sys.close(f);
}
fn env(comptime f: []const u8, a: anytype) void {
    const at = env_mem.len;
    env_mem.print(f, a);
    env_mem.byte(0);
    envp[env_n] = @ptrCast(env_mem.items()[at..].ptr);
    env_n += 1;
    sys.envp = envp[0..env_n];
}
/// One of `list` as the setting `name`; the first entry stands for unset.
fn pick(name: []const u8, list: []const []const u8) void {
    const k = rnd() % (list.len + 1);
    if (k > 0) env("{s}={s}", .{ name, list[k - 1] });
}
/// `raw` into `out`: the folder's path as @D, and what follows each key in `cut` left out up to its end.
fn flush() void {
    const cut = [_][3][]const u8{ .{ "\\nDate: ", "\\n", "\"" }, .{ "\\nSystem: ", "\\n", "\"" }, .{ "\"version\":", ",\"ui\"", ",\"ui\"" }, .{ "\"system_bytes\":", ",", "," }, .{ "\"t\":\"", "\"", "\"" } };
    const s = raw.items();
    var i: usize = 0;
    outer: while (i < s.len) {
        if (std.mem.startsWith(u8, s[i..], d)) {
            out.add("@D");
            i += d.len;
            continue;
        }
        for (cut) |c| if (std.mem.startsWith(u8, s[i..], c[0])) {
            out.add(c[0]);
            i += c[0].len;
            while (i < s.len and !std.mem.startsWith(u8, s[i..], c[1]) and !std.mem.startsWith(u8, s[i..], c[2])) i += 1;
            continue :outer;
        };
        out.byte(s[i]);
        i += 1;
    }
    raw.reset();
}

pub fn main(init: std.process.Init.Minimal) void {
    var it = init.args.iterate();
    _ = it.next();
    d = it.next().?;
    const count = std.fmt.parseInt(usize, it.next().?, 10) catch unreachable;
    ui.capture = &notes;
    ui.color = false;
    var b = Buf.init(1 << 20);
    for (0..count) |k| {
        x = 500 + k;
        env_mem.reset();
        env_n = 0;
        sys.envp = envp[0..0];
        // the files
        if (rnd() % 2 == 0) {
            text(&b, true);
            put(k, "home/.config/awl/AGENTS.md", b.items());
        }
        if (rnd() % 5 == 0) put(k, "home/.config/awl/GEMINI.md", "user gemini\n");
        if (rnd() % 4 == 0) {
            text(&b, true);
            put(k, "home/.config/awl/SYSTEM.md", b.items());
        }
        if (rnd() % 4 == 0) {
            text(&b, true);
            put(k, "home/.config/awl/APPEND_SYSTEM.md", b.items());
        }
        if (rnd() % 2 == 0) put(k, "home/.agents/skills/one/SKILL.md", "---\nname: one\ndescription: does \"one\" thing\n---\nbody\n");
        if (rnd() % 4 != 0) put(k, "repo/.git/HEAD", "ref: refs/heads/ma\"in\n");
        if (rnd() % 2 == 0) put(k, "repo/.git/refs/heads/ma\"in", "0123456789abcdef0123456789abcdef01234567\n");
        put(k, "repo/sub/deep/x", "");
        for ([_][]const u8{ "repo/", "repo/sub/", "repo/sub/deep/" }) |p| for ([_][]const u8{ "AGENTS.md", "GEMINI.md" }) |n| if (rnd() % 3 == 0) {
            text(&b, rnd() % 2 == 0);
            var nb: [64]u8 = undefined;
            put(k, std.fmt.bufPrint(&nb, "{s}{s}", .{ p, n }) catch unreachable, b.items());
        };
        if (rnd() % 2 == 0) put(k, "repo/.agents/skills/one/SKILL.md", "---\nname: one\ndescription: the project's\n---\nbody\n");
        text(&b, false);
        put(k, "extra.md", b.items());
        // the settings
        env("HOME={s}/{d}/home", .{ d, k });
        env("XDG_STATE_HOME={s}/{d}/state", .{ d, k });
        if (rnd() % 6 == 0) env("XDG_CONFIG_HOME={s}/{d}/none", .{ d, k });
        var fb: [600]u8 = undefined;
        const extra = std.fmt.bufPrint(&fb, "{s}/{d}/extra.md", .{ d, k }) catch unreachable;
        if (rnd() % 3 == 0) pick("AWL_SYSTEM", &.{ "", extra, extra, "/nonexistent/s" });
        if (rnd() % 2 == 0) pick("AWL_PROFILE", &.{ "", "auto", "off", extra, extra, "/nonexistent/p" });
        pick("AWL_REDACT", &.{ "off", "on" });
        pick("AWL_CTX_MODE", &.{ "compact", "fresh", "x" });
        pick("AWL_ELIDE", &.{ "on", "off" });
        pick("AWL_VISION", &.{ "0", "off", "1" });
        pick("AWL_REASONING", &.{ "", "off", "high", "lo\"w", "\xc3\xa9" });
        pick("AWL_MAX_TOKENS", &.{ "0", "1000", "4294967295", "4294967296", "many", "" });
        pick("AWL_THINK_BUDGET", &.{ "0", "2048", "-1", "x" });
        if (rnd() % 6 == 0) pick("AWL_AGENTS", &.{ "off", "on" });
        // the states
        agent.effort = if (rnd() % 4 == 0) "xhigh" else null;
        agent.budget_tokens = if (rnd() % 3 == 0) 5000 else 0;
        agent.listed_vision = ([_]?bool{ null, true, false })[rnd() % 3];
        agent.ctx_limit = rnd() % 300000;
        sandbox.missing = rnd() % 6 == 0;
        sandbox.on = !sandbox.missing and rnd() % 2 == 0;
        sandbox.net = rnd() % 3 == 0;
        sandbox.no_net = rnd() % 3 == 0;
        tools.subagent = rnd() % 5 == 0;
        tools.advisor = .{ .model = if (rnd() % 3 == 0) "big" else null, .max = rnd() % 5 };
        tools.mode = ([_]@TypeOf(tools.mode){ .ask, .edits, .auto, .full, .plan })[rnd() % 5];
        plan.on = rnd() % 4 == 0;
        agy.path = if (rnd() % 4 == 0) "/usr/bin/agy" else "";
        skills.project_trusted = rnd() % 3 != 0;
        ui.oneshot = rnd() % 2 == 0;
        agent.cfg = .{ .url = .{ .host = "h\"ost:8080", .tls = rnd() % 2 == 0 } };
        agent.cfg.model = models[rnd() % models.len];
        agent.head.reset();
        agent.clear();
        agent.profile = "none";
        agent.prompt_base = .{ .text = agent.base_prompt };
        agent.prompt_more = .{};
        agent.project_agents_md = false;
        var cb: [600]u8 = undefined;
        const cwd = std.fmt.bufPrint(&cb, "{s}/{d}/repo{s}", .{ d, k, ([_][]const u8{ "", "/sub", "/sub/deep" })[rnd() % 3] }) catch unreachable;
        const stop = agent.loadPrompt();
        raw.print("\n== {d} {s}\n", .{ k, stop orelse "-" });
        agent.init(cwd);
        agent.promptReport(&raw);
        raw.print("\n{d} {d}{d}{d}{d}{d}{d}{d} {s} {d} {s}\n", .{ agent.cap_max, @intFromBool(redact.on), @intFromBool(session.view_on), @intFromBool(agent.elide_on), @intFromBool(agent.vision_env), @intFromBool(image.vision), @intFromBool(image.listed), @intFromBool(agent.project_agents_md), agent.profile, agent.projectAgentsFiles(agent.projectRoot(cwd), cwd), @tagName(agent.ctx_mode) });
        raw.add(agent.head.items());
        raw.byte('\n');
        session.setMeta(agent.cfg.model, cwd);
        if (session.fd >= 0) sys.close(session.fd);
        session.fd = -1;
        session.on_start = &agent.sessionStart;
        session.create("{}");
        agent.setModel(models[rnd() % models.len]);
        agent.begin("hi", "user");
        raw.add(agent.head.items());
        raw.add(agent.msgs.items());
        raw.byte('\n');
        raw.add(notes.items());
        notes.reset();
        const f = sys.open(session.path, .{}, 0) catch unreachable;
        const dst = raw.extend(1 << 16);
        const n = sys.read(f, dst) catch 0;
        raw.truncate(raw.len - (dst.len - n));
        sys.close(f);
        flush();
    }
    sys.writeAll(1, out.items()) catch {};
}
