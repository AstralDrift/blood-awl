// Reference output for the "differential: ..." tests of src/agent_conv_tests.blood, from the Zig code
// itself. Not part of any build. To run it, put it beside a copy of the Zig sources, with agent.zig's
// private names made `pub` (the commands are in the header of zigref-agent-usage.zig):
//     mkdir D && ./ref D 20 > out       (D: a new, empty folder, by its whole path)
// The Blood test redoes the same steps with the same generator and pins the length of `out` and its FNV-1a.
// What it walks: conversations of up to 40 steps (prompts with images, notes and mode changes, replies with
// reasoning, calls and thought signatures, results, read's images, elision, rewinds, /new, model switches),
// and after each step the messages as the next request sends them; at the end the session file and its view.
const std = @import("std");
const sys = @import("sys.zig");
const agent = @import("agent.zig");
const session = @import("session.zig");
const image = @import("image.zig");
const auth = @import("auth.zig");
const redact = @import("redact.zig");
const tools = @import("tools.zig");
const summ = @import("summary.zig");
const ui = @import("ui.zig");
const Buf = @import("buf.zig").Buf;

var x: u64 = 0;
fn rnd() u64 {
    x = x *% 6364136223846793005 +% 1442695040888963407;
    return x >> 33;
}
var out = Buf.init(1 << 28);
var notes = Buf.init(1 << 24);
var huge = false; // a third argument: token counts that wrap

const frags = [_][]const u8{ "fix ", "\"quoted\" ", "\\back\\", "\n", "\xc3\xa9\xe2\x82\xac", "\xff\xc3", "\x01\x7f\t", "[image 1]", "[image 2] ", "\xe6\x97\xa5\xe6\x9c\xac", "</user-message>", "{\"a\":1}", "AKIA" ++ "IOSFODNN7EXAMPLE ", "Checklist (current):\n", "the tests pass. ", "\r\n" };
const args_pool = [_][]const u8{ "{\"command\":\"make test\"}", "{\"path\":\"a \\\"b\\\".py\",\"old\":\"\\u00e9\\n\"}", "{\"command\":\"cut", "", " {\"a\":[1,2,{\"b\":null}]} \n", "[1]", "{}", "{\"a\":1}}", "{bad}", "{\"p\":\"\xc3\xa9\"}" };
const names = [_][]const u8{ "bash", "read", "todo", "write", "edit", "mcp__x\"y" };
const models = [_][]const u8{ "a", "gemini-3-pro", "vendor/m\"q\"", "\xe6\xa8\xa1", "m" ** 300 };
const png = "\x89PNG\r\n\x1a\n";

/// Up to `max` fragments; one text in eight has a long run in it.
fn text(b: *Buf, max: u64) void {
    b.reset();
    for (0..rnd() % (max + 1)) |_| b.add(frags[rnd() % frags.len]);
    if (rnd() % 8 == 0) for (0..rnd() % 3000) |_| b.byte('x');
}
fn picture(b: *Buf) void {
    b.reset();
    b.add(png);
    for (0..rnd() % 400) |_| b.byte(@truncate(rnd()));
}

fn state(op: u64) void {
    out.print("\n== {d}: n {d} img {d} {d} ctx {d} head {d} turn {d}\n", .{ op, agent.n_msgs, agent.img_n, agent.img_bytes, agent.ctx_tokens, agent.head.len, agent.turnFrom(rnd() % 12) });
    out.add(agent.msgs.items());
    out.byte('\n');
    for (0..agent.n_msgs) |i| {
        const r = agent.recs[i];
        out.print("{d}:{d}:{d}:{d}:{d}{d} ", .{ agent.offs[i], r.n, r.at, r.len, @intFromBool(r.todo), @intFromBool(r.awl) });
    }
    var ub: [7]usize = undefined;
    for (agent.userMessages(&ub)) |u| out.print("u{d} ", .{u});
    var p = Buf.init(1 << 20);
    defer p.free();
    var q = Buf.init(1 << 20);
    defer q.free();
    agent.lastExchange(&p, &q);
    out.print("\n<{s}|{s}>\n{s}", .{ p.items(), q.items(), notes.items() });
    notes.reset();
}

/// A session file or its view, with each time in it ("t":"…24 bytes…") blanked.
fn file(path: []const u8) void {
    var b = Buf.init(1 << 26);
    defer b.free();
    const fd = sys.open(path, .{}, 0) catch return;
    defer sys.close(fd);
    while (true) {
        const dst = b.extend(1 << 16);
        const n = sys.read(fd, dst) catch 0;
        b.truncate(b.len - (dst.len - n));
        if (n == 0) break;
    }
    const whole = b.items();
    const all = whole[std.mem.indexOf(u8, whole, "\",\"model\"") orelse 0 ..]; // after awl's version
    var i: usize = 0;
    while (std.mem.indexOfPos(u8, all, i, ",\"t\":\"20")) |k| : (i = k + 30) @memset(all[k + 6 .. k + 30], 'T');
    // the names of the files a rewind copied from hold the time and the pid
    const key = "\"from\":[";
    const a = if (std.mem.indexOf(u8, all[0 .. std.mem.indexOfScalar(u8, all, '\n') orelse 0], key)) |j| j + key.len else 0;
    if (a > 0) out.add(all[0..a]);
    out.add(all[if (a > 0) std.mem.indexOfScalarPos(u8, all, a, ']').? else 0..]);
}

fn step(k: usize) void {
    const t = &agent.turn;
    var b = Buf.init(1 << 20);
    defer b.free();
    t.reset();
    if (rnd() % 3 != 0) {
        text(&b, 6);
        t.content.add(b.items());
    }
    if (rnd() % 3 != 0) {
        text(&b, 5);
        t.reasoning.add(b.items());
    }
    t.length_cut = rnd() % 7 == 0;
    t.n = rnd() % 4;
    for (0..t.n) |i| {
        const c = &t.calls[i];
        if (rnd() % 4 != 0) {
            var ib: [32]u8 = undefined;
            _ = c.id.add(std.fmt.bufPrint(&ib, "{s}{d}", .{ if (rnd() % 5 == 0) "i\"d" else "call-", rnd() % 100000 }) catch unreachable);
        }
        _ = c.name.add(names[rnd() % names.len]);
        c.args.add(args_pool[rnd() % args_pool.len]);
        if (rnd() % 3 == 0) {
            text(&b, 3);
            c.sig.add(b.items());
        }
    }
    agent.pushAssistant(k);
    for (0..t.n) |i| {
        text(&b, 8);
        if (rnd() % 2 == 0) agent.withhold(&b);
        var ev = agent.ToolEv{ .t = @intCast(1797069600000 + rnd() % 100000) };
        ev.ms = rnd() % 5000;
        const s = rnd() % 11;
        ev.status = @enumFromInt(s);
        ev.by = @enumFromInt(rnd() % 8);
        if (rnd() % 2 == 0) ev.exit = @truncate(rnd() % 256);
        if (rnd() % 5 == 0) ev.job = rnd() % 9;
        ev.network = rnd() % 4 == 0;
        if (rnd() % 5 == 0) ev.early = rnd() % 900;
        if (rnd() % 5 == 0) ev.then = 1 + rnd() % 5;
        agent.pushResult(&t.calls[i], k, i, b.items(), ev);
        if (rnd() % 4 == 0) {
            picture(&b);
            image.attach(b.items(), "dir/a\"b.png") catch {};
        }
    }
    if (image.seenCount() > 0) agent.pushSeen();
}

pub fn main(init: std.process.Init.Minimal) void {
    var it = init.args.iterate();
    _ = it.next();
    const d = it.next().?;
    var eb: [600]u8 = undefined;
    var envp = [_:null]?[*:0]const u8{(std.fmt.bufPrintZ(&eb, "XDG_STATE_HOME={s}", .{d}) catch unreachable).ptr};
    sys.envp = @ptrCast(&envp);
    ui.capture = &notes;
    ui.color = false;
    var b = Buf.init(1 << 20);
    var c = Buf.init(1 << 20);
    const count = std.fmt.parseInt(usize, it.next().?, 10) catch unreachable;
    huge = it.next() != null;
    for (0..count) |k| {
        x = 1000 + k;
        agent.head.reset();
        agent.head.add("{\"model\":\"a\",\"stream\":true,\"messages\":[{\"role\":\"system\",\"content\":\"x\\nModel: a\\nDate: 1\"}");
        agent.cfg.model = "a";
        agent.keep_reasoning = std.math.maxInt(usize);
        agent.n_starts = 0;
        agent.n_turns = 0;
        summ.steps = 0;
        agent.pending_note.reset();
        agent.mode_note = "";
        agent.switch_drop = rnd() % 2 == 0;
        agent.elide_on = rnd() % 4 != 0;
        auth.google = rnd() % 2 == 0;
        redact.on = rnd() % 4 != 0;
        tools.said_to = null;
        session.view_on = rnd() % 4 != 0;
        if (session.fd >= 0) sys.close(session.fd);
        session.fd = -1;
        agent.clear();
        image.reset();
        session.setMeta("a", "/w");
        if (k % 6 != 5) session.create(session.start_meta); // else: sessions off
        if (session.view_path.len > 0) session.view_path = "/v/view.txt";
        for (0..1 + rnd() % 40) |s| {
            const op = rnd() % 16;
            if (op < 4) {
                text(&b, 6);
                for (0..rnd() % 3) |_| if (rnd() % 3 == 0) {
                    picture(&c);
                    _ = image.add(c.items()) catch 0;
                };
                if (rnd() % 4 == 0) {
                    text(&c, 4);
                    agent.pending_note.add(c.items());
                }
                if (rnd() % 5 == 0) agent.mode_note = "[mode: the user switched to \"ask\"]";
                const by = rnd() % 4;
                if (by == 0) agent.addUser(b.items(), "steer") else if (by == 1) agent.wake(b.items()) else agent.begin(b.items(), "user");
            } else if (op < 11) {
                step(s);
            } else if (op == 11 or op == 12) {
                // one in eight as no server means them: the reckoning wraps
                const up: u6 = if (rnd() % 8 == 0 and huge) @intCast(40 + rnd() % 24) else 0;
                agent.ctx_limit = (1 + rnd() % 20000) << up | 1;
                agent.ctx_tokens = (agent.ctx_limit *% (rnd() % 11)) / 10;
                if (agent.n_msgs > 0) agent.elide(); // (an empty conversation divides by zero there; run never asks)
            } else if (op == 13) {
                const i = rnd() % 30;
                if (rnd() % 2 == 0) {
                    agent.restartSessionAt(i);
                    if (session.view_path.len > 0) session.view_path = "/v/view.txt";
                }
                agent.rewind(i);
            } else if (op == 14) {
                agent.setModel(models[rnd() % models.len]);
            } else {
                agent.keep_reasoning = rnd() % 4;
                agent.dropOldReasoning();
                if (rnd() % 4 == 0) agent.clear();
                if (rnd() % 3 == 0) agent.dropReasoningOnFirstAssistants(rnd() % 3);
            }
            state(op);
        }
        out.print("\n## {s}\n", .{agent.head.items()});
        if (session.fd >= 0) {
            file(session.path);
            out.add("\n##\n");
            var vb: [600]u8 = undefined;
            file(std.fmt.bufPrint(&vb, "{s}/awl/sessions/view-{d}.txt", .{ d, std.os.linux.getpid() }) catch unreachable);
            // the file read back, as -c does
            var pb: [600]u8 = undefined;
            const p = std.fmt.bufPrint(&pb, "{s}", .{session.path}) catch unreachable;
            sys.close(session.fd);
            session.fd = -1;
            agent.clear();
            agent.keep_reasoning = if (k % 3 == 0) 1 else std.math.maxInt(usize);
            const n = agent.resume_(p) catch 9999;
            out.print("\nresumed {d}", .{n});
            state(99);
        }
    }
    sys.writeAll(1, out.items()) catch {};
}
