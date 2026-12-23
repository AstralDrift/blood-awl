// Reference output for the "differential: ..." tests of src/plan_tests.blood, src/skills_tests.blood
// and src/prompts_tests.blood, from the Zig code itself. Not part of any build. To run it, put it
// beside the Zig sources, with skills.zig's private note made public:
//     mkdir /tmp/ref && cp src/*.zig scripts/zigref-prompts.zig /tmp/ref && cd /tmp/ref &&
//     sed -i 's/^fn note(/pub fn note(/' skills.zig &&
//     echo 'pub const version = "0"; pub const commit = "0"; pub const no_skills = false; pub const no_todo = false;' > bo.zig &&
//     zig build-exe --cache-dir cache --dep build_options -Mroot=zigref-prompts.zig -Mbuild_options=bo.zig -femit-bin=ref
//     ./ref plan > out        (or skills, prompts)
//     mkdir D && ./ref files $PWD/D | sed "s|$PWD/D|/T|g" > out        (D: a new, empty folder)
// The Blood test redoes the same steps with the same generator and pins the length of `out` and
// its FNV-1a (64 bit): python3 -c "d=open('out','rb').read();h=0xcbf29ce484222325
// for c in d: h=((h^c)*0x100000001b3)&(2**64-1)
// print(len(d),h)"
// `files` is one output for two modules: "== skills" ends the part src/skills_tests.blood pins.
// Change both sides together.
const std = @import("std");
const plan = @import("plan.zig");
const skills = @import("skills.zig");
const prompts = @import("prompts.zig");
const sys = @import("sys.zig");
const Buf = @import("buf.zig").Buf;
const linux = std.os.linux;

var x: u64 = 0;
fn rnd() u64 {
    x = x *% 6364136223846793005 +% 1442695040888963407;
    return x >> 33;
}
var out: Buf = undefined;

/// `n` pieces of `frags`, back to back, `sep` between them.
fn glue(b: *Buf, n: u64, sep: []const u8, frags: []const []const u8) void {
    for (0..n) |i| {
        if (i > 0) b.add(sep);
        b.add(frags[rnd() % frags.len]);
    }
}

const step_frags = [_][]const u8{
    "{\"command\":\"b\"}",                                     "{\"command\":\"make \"}",
    "\"bare\"",                                                "{\"command\":\"c\",\"timeout\":30,\"exit\":\"2\"}",
    "{\"command\":\"d\",\"exit\":1.0,\"contains\":\"PASS\"}",  "{\"command\":\"e\",\"contains\":\"\",\"exit\":null}",
    "{\"command\":\"f\",\"command\":\"g\\n\"}",                "{ \"contains\" : null , \"command\" : \"h\" }",
    "{\"command\":\"i\",\"timeout\":null,\"timeout\":4294967295}",
};
const odd_frags = [_][]const u8{
    "{\"command\":null}",                     "{\"timeout\":3}",
    "{\"command\":\"b\",\"if\":1}",           "{\"command\":\"b\",\"\\u001b\\u00e9 k\":{}}",
    "{\"command\":\"b\",\"timeout\":-1}",     "{\"command\":\"b\",\"timeout\":4294967296}",
    "{\"command\":\"b\",\"exit\":1.5}",       "7",
    "null",                                   "[]",
    "{\"command\":\" \\t\"}",                 "{\"command\":7}",
    "{\"command\":\"b\"",                     "\"\"",
    "{\"command\":\"b\",\"a key that is longer than what the message has room for, by a good deal, so that it is cut where the two hundred bytes end, and not one byte later than that; it goes on\":1}",
};
const member_frags = [_][]const u8{
    "\"x\":{\"then\":[1,{}]}", "\"y\": \"a \\\"then\\\":1 }\"", "\"then\" : null", "\"timeout\":3", "\"z\":[\"]\",{\"q\":2}]", "\"command\":\"make\"", " \"k\"\t:\ntrue ", "\"th\\u0065n\":[]",
};
const soup_frags = [_][]const u8{ "{", "}", "[", "]", ",", ":", "\"then\"", "\"then\":", "\"", "\\", "\\\"", " ", "\n", "1", "null", "\"a\"" };

/// One text of plan's differential in `b`.
fn planText(b: *Buf, i: usize) void {
    b.reset();
    if (i % 4 == 3) {
        b.add("{");
        glue(b, rnd() % 14, "", &soup_frags);
        return;
    }
    b.add("{");
    const before = rnd() % 3;
    glue(b, before, ",", &member_frags);
    if (before > 0) b.add(",");
    b.add("\"then\":[");
    const odd = rnd() % 3 == 0;
    const n = if (rnd() % 8 == 0) 7 + rnd() % 4 else rnd() % 4;
    glue(b, n, ",", &step_frags);
    if (odd) {
        if (n > 0) b.add(",");
        glue(b, 1, ",", &odd_frags);
    }
    b.add("]");
    const after = rnd() % 3;
    if (after > 0) b.add(", ");
    glue(b, after, " ,", &member_frags);
    b.add("}");
    if (rnd() % 16 == 0) b.add("]");
}

fn planParse(args: []const u8, a: std.mem.Allocator) void {
    var into: [plan.max_steps]plan.Step = undefined;
    switch (plan.parse(args, a, &into)) {
        .none => out.add("none\n"),
        .bad => |m| out.print("bad {s}\n", .{m}),
        .steps => |st| for (st) |s| {
            out.print("step [{s}] ", .{s.command});
            if (s.timeout) |t| out.print("t{d} ", .{t});
            out.print("e{d}", .{s.exit});
            if (s.contains) |c| out.print(" [{s}]", .{c});
            out.add("\n");
        },
    }
}

fn planPart(gpa: std.mem.Allocator) !void {
    out.add(plan.schema_then);
    out.add("\n");
    x = 21;
    var arena = std.heap.ArenaAllocator.init(gpa);
    var b = Buf.init(1 << 16);
    var o = Buf.init(1 << 16);
    var q = Buf.init(1 << 16);
    for (0..12000) |i| {
        planText(&b, i);
        _ = arena.reset(.retain_capacity);
        planParse(b.items(), arena.allocator());
        if (i % 8 == 0) { // the list sent as a JSON string
            q.reset();
            q.add("{\"then\":");
            var l = Buf.init(1 << 16);
            defer l.free();
            l.add("[");
            glue(&l, rnd() % 4, ",", &step_frags);
            if (rnd() % 4 == 0) glue(&l, 1, "", &odd_frags);
            l.add("]");
            if (rnd() % 8 == 0) l.add(" 1");
            @import("buf.zig").str(&q, l.items());
            q.add("}");
            planParse(q.items(), arena.allocator());
        }
        o.reset();
        o.add("kept");
        out.print("{s} {s}\n", .{ if (plan.strip(b.items(), &o)) "cut" else "none", o.items() });
        for ([_][]const u8{ "x", "timeout", "k" }) |k| if (plan.member(b.items(), k)) |sp| out.print("{d}-{d} ", .{ sp[0], sp[1] });
        out.add("\n");
    }
    // the guards' texts; a wanted text is shown cut at 200 bytes
    const long: [230]u8 = @splat('w');
    const st = [_]plan.Step{ .{ .command = "x" }, .{ .command = "x", .exit = 7 }, .{ .command = "x", .contains = "PASS" }, .{ .command = "x", .contains = "" }, .{ .command = "x", .contains = &long } };
    for (st) |s| for ([_]@import("summary.zig").Ran{ .not_run, .{ .exited = 0 }, .{ .exited = 7 }, .{ .exited = 4294967295 }, .timed_out, .interrupted, .{ .background = 3 } }) |r| {
        for ([_][]const u8{ "", "all PASS\n" }) |text| {
            const r2 = plan.refused(s, r, text, &out);
            out.print(" {s}\n", .{if (r2) "no" else "yes"});
        }
    };
}

const fm_frags = [_][]const u8{
    "---",            "--- ",            "name: tdd",         "name: \"a b\"", "name:'q'",  "name: \"",  "description: one line",
    "description: >", "description: |-", "description: 'q'", "description:",  "  folded ", "\tmore\t", "",
    "icon: x",        "disable-model-invocation: true", "disable-model-invocation: \"true\"", "disable-model-invocation: no", " description: in", "\r",
};
const byte_frags = [_][]const u8{ "a", "z", "0", "-", "-", "b", "A", "_", " ", "\t", "\n", "\x1b", "\x7f", "\xc2", "\x80", "\x9f", "\xa0", "\xc3\xa9", "\xe2\x82\xac", "\xf0\x9f\xa6\x89" };

fn skillsPart() void {
    x = 22;
    var b = Buf.init(1 << 16);
    var db: [256]u8 = undefined;
    for (0..12000) |_| {
        b.reset();
        if (rnd() % 8 != 0) b.add("---\n");
        glue(&b, rnd() % 9, if (rnd() % 4 == 0) "\r\n" else "\n", &fm_frags);
        const room = ([_]usize{ 0, 7, 12, 256 })[rnd() % 4];
        if (skills.parse(b.items(), db[0..room])) |m| {
            out.print("[{s}] [{s}] {s}\n", .{ m.name, m.desc, if (m.model) "model" else "user" });
        } else out.add("-\n");
    }
    for (0..12000) |_| {
        b.reset();
        glue(&b, rnd() % 12, "", &byte_frags);
        out.print("{s} [{s}] [{s}]\n", .{ if (skills.validName(b.items())) "ok" else "no", skills.clean(&db, b.items()), skills.cut(b.items(), rnd() % 9) });
    }
    for (0..3000) |_| {
        b.reset();
        glue(&b, rnd() % 7, "", &.{ "/a", "/b", "/a/b", "\n", "\n", "\r\n", "\r", " " });
        out.add(if (skills.trusts(b.items(), "/a/b")) "y" else "n");
        out.add(if (skills.trusts(b.items(), "")) "y" else "n");
    }
    for (0..27) |i| for ([_]usize{ 0, 9, 30, 60, 80 }) |room|
        out.print("{s}\n", .{skills.offText(db[0..room], i % 3, i / 3 % 3, i / 9 * 7)});
    // the notes: one too long for its line, then more than there is room for
    const long: [1300]u8 = @splat('n');
    for ([_]usize{ 1197, 1198, 1300 }) |n| skills.note("n {s}", .{long[0..n]});
    for (0..200) |i| {
        skills.note("note {d}: \x1b]0;{s}\xc2\x9b\ty", .{ i, "text\n" });
        if (i % 20 == 0) out.print("{d}\n", .{skills.notes().len});
    }
    out.add(skills.notes());
}

const prompt_frags = [_][]const u8{ "---\n", "\n---", "---", "\n", "\n", "description: \"say hi\"", "description:'x' ", "x: 1", " $ARGUMENTS", "$1", "$2 ", "$9", "$0", "$", "$ARG", "text", " ", "\xc3\xa9" };
const arg_frags = [_][]const u8{ "a", "bc", " ", " ", "\t", "\n", "d-e", "$1", "\r" };

fn promptsPart() void {
    var b = Buf.init(1 << 16);
    var o = Buf.init(1 << 16);
    for ([_][]const u8{ "review", "init", "other", "", "a.b", "a/b" }) |n| {
        b.reset();
        const got = prompts.load("/nowhere", n, &b);
        out.print("{s} {s} {s}\n[{s}]\n", .{ n, if (got) "y" else "n", if (prompts.builtIn(n, b.items())) "y" else "n", b.items() });
    }
    x = 23;
    for (0..12000) |_| {
        b.reset();
        if (rnd() % 2 == 0) b.add("---\n");
        glue(&b, rnd() % 9, "", &prompt_frags);
        const s = prompts.split(b.items());
        out.print("[{s}] [{s}]\n", .{ s.description, s.body });
        o.reset();
        if (rnd() % 4 == 0) o.add("kept \n");
        var ab = Buf.init(4096);
        defer ab.free();
        glue(&ab, rnd() % 24, "", &arg_frags);
        prompts.expand(s.body, ab.items(), &o);
        out.print("[{s}]\n", .{o.items()});
    }
    const table = [_]prompts.Profile{ .{ .match = "qwen" }, .{ .match = "" }, .{ .match = "Qwen4" }, .{ .match = "WEN4-" }, .{ .match = "ds" }, .{ .match = "n4-3" } };
    for (0..3000) |_| {
        b.reset();
        glue(&b, rnd() % 6, "", &.{ "q", "WEN", "wen", "4", "-", "3", "Ds", "/", "Q" });
        if (prompts.pick(&table, b.items())) |p| out.print("{d}\n", .{(@intFromPtr(p) - @intFromPtr(&table)) / @sizeOf(prompts.Profile)}) else out.add("-\n");
    }
    const long: [70]u8 = @splat('n');
    for (0..6000) |_| {
        b.reset();
        b.add("xy");
        glue(&b, rnd() % 6, "", &.{ "{\"name\":\"read\",\"description\":\"Old \\\"one\\\".\",\"p\":{}}", "{\"name\":\"bash\",\"description\":\"\"}", "\"name\":\"read\",\"description\":\"open \\", "\"", "\\", "," });
        const from = rnd() % 3;
        const name = ([_][]const u8{ "read", "bash", &long, "agent" })[rnd() % 4];
        const done = prompts.overrideTool(&b, from, name, "New \"two\"\n\xff\xc3\xa9");
        out.print("{s} {s}\n", .{ if (done) "y" else "n", b.items() });
    }
}

var base: []const u8 = "";
var pb: [4096]u8 = undefined;
fn at(sub: []const u8) []const u8 {
    return std.fmt.bufPrint(&pb, "{s}/{s}", .{ base, sub }) catch unreachable;
}
/// Write `data` to base/`sub`, its folders made.
fn put(sub: []const u8, data: []const u8) void {
    var zb: [4096]u8 = undefined;
    for (sub, 0..) |c, i| if (c == '/') {
        _ = linux.mkdirat(linux.AT.FDCWD, sys.z(&zb, at(sub[0..i])), 0o755);
    };
    const fd = sys.open(at(sub), .{ .ACCMODE = .WRONLY, .CREAT = true, .TRUNC = true, .CLOEXEC = true }, 0o644) catch @panic("open");
    defer sys.close(fd);
    sys.writeAll(fd, data) catch @panic("write");
}

/// Skills and prompt files from disk, one entry a folder where the order of a folder shows.
fn filesPart(gpa: std.mem.Allocator) !void {
    const wide = "0123456789" ** 15 ++ "012345678\xc3\xa9 and more";
    put("d1/tdd/SKILL.md", "---\nname: tdd\ndescription: \"Write <the> failing test\"\n---\n\nBody $1 $ARGUMENTS\n");
    put("d2/other/SKILL.md", "---\nname: tdd\ndescription: second\n---\nb");
    put("d3/x", "");
    var z1: [4096]u8 = undefined;
    var z2: [4096]u8 = undefined;
    _ = linux.symlinkat(sys.z(&z1, at("d1/tdd")), linux.AT.FDCWD, sys.z(&z2, at("d3/link")));
    put("d4/two words/SKILL.md", "---\nname: two words\ndescription: d\n---\n");
    put("d5/caps/SKILL.md", "---\nname: Ca\"p&s\ndescription: the caps\n---\nx\n");
    put("d6/noname/SKILL.md", "---\ndescription: >\n  " ++ wide ++ "\n---\nx\n");
    put("d7/quiet/SKILL.md", "---\nname: quiet\ndescription: user only\ndisable-model-invocation: true\n---\nq\n");
    put("d8/nodesc/SKILL.md", "---\nname: nodesc\n---\n");
    put("d9/crlf/SKILL.md", "---\r\nname: crlf\r\ndescription: a\x1b[2J\xc2\x9bb\tc\r\n---\r\nawk '{print $1}' \"$2\"\r\nend\r\n\r\n");
    put("d10/.dot/SKILL.md", "---\nname: dot\ndescription: d\n---\n");
    const names = [_][]const u8{ "d1", "d2", "d3", "d4", "", "d5", "d6", "d7", "d8", "d9", "d10", "gone" };
    var ds: [names.len][]const u8 = undefined;
    for (names, 0..) |n, i| ds[i] = if (n.len == 0) "" else try std.fmt.allocPrint(gpa, "{s}/{s}", .{ base, n });
    for (ds) |d| out.print("{d} {d};", .{ skills.count(d), skills.all().len });
    var head = Buf.init(1 << 20);
    out.print("\n{d}\n{s}\n{s}", .{ skills.add(&head, &ds), head.items(), skills.notes() });
    for (skills.all()) |s| out.print("[{s}] [{s}] [{s}] {s}\n", .{ s.name, s.desc, s.path, if (s.id[1] != 0) "id" else "-" });
    out.print("{s} {s}\n", .{ if (skills.find("tdd")) |s| s.desc else "-", if (skills.find("td") == null) "-" else "?" });

    // more than the list, then more than the table takes (which ones: the folder's order, so only counts)
    for ([_]usize{ 33, 35, 514 }) |n| {
        for (0..n) |i| {
            var nb: [64]u8 = undefined;
            put(std.fmt.bufPrint(&nb, "s{d}/k{d:0>3}/SKILL.md", .{ n, i }) catch unreachable, "---\ndescription: d\n---\n");
        }
        const d = try std.fmt.allocPrint(gpa, "{s}/s{d}", .{ base, n });
        head.reset();
        out.print("{d} {d} ", .{ skills.count(d), skills.add(&head, &.{d}) });
        const h = head.items();
        const keeps = std.mem.count(u8, skills.notes(), ": not loaded, awl keeps 512 skills\n");
        out.print("{d} {d} {d}{s}\n", .{ skills.all().len, keeps, h.len - base.len, h[std.mem.indexOf(u8, h, "\\n(").?..] });
        const nt = skills.notes();
        out.add(nt[std.mem.lastIndexOf(u8, nt, "skills: ").?..]);
    }

    // the trust file
    put("trusted", "/a/b\r\n/c");
    for ([_][]const u8{ "/a/b", "/c", "/a", "" }) |r| out.add(if (skills.trustedIn(at("trusted"), r)) "y" else "n");
    out.add(if (skills.trustedIn(at("none"), "/c")) "y" else "n");
    out.add(if (skills.trustedIn("", "/c")) "y\n" else "n\n");
    out.add("== skills\n");

    // the commands
    var line: Buf = Buf.init(1 << 20);
    var desc: Buf = Buf.init(1 << 20);
    const env = [_][*:0]const u8{ (try std.fmt.allocPrintSentinel(gpa, "XDG_CONFIG_HOME={s}/cfg", .{base}, 0)).ptr, "HOME=/h" };
    sys.envp = &env;
    put("proj/.agents/prompts/fix.md", "---\ndescription: \"fix\x1b[2J it\"\n---\nfix $1 in $2\n\n");
    put("cfg/awl/prompts/review.md", "my own review");
    put("many/a.md", "x");
    put("many/.md", "x");
    put("many/b.txt", "x");
    put("many/x.y.md", "x");
    put("many/" ++ "n" ** 64 ++ ".md", "x");
    put("many/" ++ "n" ** 65 ++ ".md", "x");
    put("many/dir.md/f", "x");
    out.print("{d} {d}\n", .{ prompts.count(at("many")), prompts.count(at("none")) });
    const root = try std.fmt.allocPrint(gpa, "{s}/proj", .{base});
    put("d11/gone/SKILL.md", "---\nname: gone\ndescription: d\n---\n");
    put("d11b/big/SKILL.md", "---\nname: big\ndescription: d\n---\n" ++ "b" ** (1 << 20));
    var more: [names.len + 2][]const u8 = undefined;
    for (ds, 0..) |d, i| more[i] = d;
    more[names.len] = try std.fmt.allocPrint(gpa, "{s}/d11", .{base});
    more[names.len + 1] = try std.fmt.allocPrint(gpa, "{s}/d11b", .{base});
    head.reset();
    _ = skills.add(&head, &more);
    _ = linux.unlinkat(linux.AT.FDCWD, sys.z(&z1, at("d11/gone/SKILL.md")), 0);
    for ([_]bool{ false, true }) |trusted| {
        skills.project_trusted = trusted;
        line.reset();
        prompts.list(root, &line);
        out.add(line.items());
        for ([_][]const u8{ "/fix parse  lib.zig x", "/fix", "/review look\tat it ", "/init", "/nope x", "/skill:tdd  a $1\n", "/skill:crlf", "/skill:Ca\"p&s", "/skill:quiet\tx", "/skill:none", "/skill:gone", "/skill:big", "/" }) |l| {
            line.reset();
            desc.reset();
            if (prompts.expandLine(root, l, &line, &desc)) |k| {
                out.print("{s} [{s}] [{s}]\n", .{ if (k) |kk| @tagName(kk) else "null", desc.items(), line.items() });
            } else |e| out.print("{s} [{s}] [{s}]\n", .{ @errorName(e), desc.items(), line.items() });
        }
    }
}

pub fn main(init: std.process.Init) !void {
    const gpa = std.heap.page_allocator;
    out = Buf.init(1 << 28);
    var args = init.minimal.args.iterate();
    _ = args.next();
    const part = args.next() orelse "";
    if (std.mem.eql(u8, part, "plan")) try planPart(gpa);
    if (std.mem.eql(u8, part, "skills")) skillsPart();
    if (std.mem.eql(u8, part, "prompts")) promptsPart();
    if (std.mem.eql(u8, part, "files")) {
        base = args.next().?;
        try filesPart(gpa);
    }
    try sys.writeAll(1, out.items());
}
