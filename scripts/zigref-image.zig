// Reference output for the "zig 0.16: ..." tests of src/image_tests.blood, src/agy_tests.blood and
// src/owl_tests.blood, from the Zig code itself. Not part of any build. To run it, put it beside the
// Zig sources in a folder of its own (DIR):
//     cp src/*.zig scripts/zigref-image.zig DIR && cd DIR && zig run --cache-dir DIR/cache zigref-image.zig
// It prints one line a family: name, length of the output, its FNV-1a (64 bit). The Blood tests redo the
// same steps with the same generator (awl.zigref.Lcg) and pin both. `zig run .. -- NAME` prints
// that family's whole output instead, to diff on a mismatch. Change both sides together.
const std = @import("std");
const image = @import("image.zig");
const agy = @import("agy.zig");
const owl = @import("owl.zig");
const ui = @import("ui.zig");
const sys = @import("sys.zig");
const Buf = @import("buf.zig").Buf;

var x: u64 = 0;
fn rnd() u64 {
    x = x *% 6364136223846793005 +% 1442695040888963407;
    return x >> 33;
}
fn text(b: *Buf, frags: []const []const u8, max: u64) void {
    b.reset();
    for (0..rnd() % (max + 1)) |_| b.add(frags[rnd() % frags.len]);
}

const parts = [_][]const u8{
    "{\"role\":\"user\",\"content\":[",                         "{\"role\":\"user\",\"content\":",
    "{\"type\":\"text\",\"text\":\"[Images from read: ",          "a.png]\"}",
    ",",                                                         "{\"type\":\"image_url\",\"image_url\":{\"url\":\"data:image/png;base64,QUJD",
    "\"}}",                                                      "]}",
    "\"",                                                        "}",
    "\"hi\"}",                                                   "\"url\":\"data:",
    "{\"type\":\"text\",\"text\":\"x\"}",                         "[",
    "]",                                                         "{\"type\":\"image_url\"",
    ",{\"type\":\"text\",\"text\":\"[Images from read: ",         "\xc3\xa9",
};
const magic = [_][]const u8{ "\x89PNG\r\n\x1a\n", "\xff\xd8\xff", "GIF87a", "GIF89a", "RIFF", "WEBP", "\x00\x00\x00\x00", "A", "\xff", "%PDF-", "\x89PNG" };
const names = [_][]const u8{ "a.png", "b \"x\"", "\\", "\xc3\xa9", "\xff", "\n", "d/e" };

fn images(o: *Buf) void {
    var a = Buf.init(1 << 16);
    var b = Buf.init(1 << 16);
    x = 11;
    for (0..4000) |i| { // the text functions
        text(&a, &parts, 9);
        if (i % 2 == 0) { // half of them messages with only read's images
            a.reset();
            a.add(image.seen_json ++ "a.png]\"}");
            for (0..rnd() % 3) |_| a.add(",{\"type\":\"image_url\",\"image_url\":{\"url\":\"data:image/png;base64,QQ==\"}}");
            if (rnd() % 8 != 0) a.add("]}");
        }
        text(&b, parts[if (i % 3 == 0) 0 else 1..], 5);
        if (i % 5 == 0) {
            b.reset();
            b.add("{\"role\":\"user\",\"content\":\"q\"}");
        }
        var m = Buf.init(1 << 17);
        o.print("{d} ", .{@intFromBool(image.merge(a.items(), b.items(), &m))});
        o.add(m.items());
        o.add("\nu ");
        image.unmerge(m.items(), o);
        image.unmerge(a.items(), o);
        o.print("\ns {d} ", .{image.strip(m.items(), "[gone]", o)});
        o.print("{d}\n", .{image.strip(b.items(), "", o)});
        for ([_][]const u8{ a.items(), b.items(), m.items() }) |t| {
            const r = image.urlBytes(t);
            o.print("{d}/{d} ", .{ r.bytes, r.n });
        }
        m.free();
    }
    for (0..1500) |_| { // what is held, and how it is written
        text(&a, &magic, 6);
        o.print("\n{s} ", .{image.mimeOf(a.items()) orelse "-"});
        if (rnd() % 2 == 0) {
            if (image.add(a.items())) |n| o.print("{d}", .{n}) else |e| o.add(@errorName(e));
        } else {
            text(&b, &names, 4);
            if (image.attach(a.items(), b.items())) |_| {} else |e| o.add(@errorName(e));
        }
        o.print(" {d} {d} {d} {d}", .{ image.count(), image.partsLen(), image.seenCount(), image.seenLen() });
        if (rnd() % 24 == 0) {
            b.reset();
            for (0..rnd() % 9) |_| b.print("[image {d}]", .{rnd() % 10});
            o.print("\nw {d}\n", .{image.writeParts(b.items(), o)});
        }
        if (rnd() % 24 == 0) image.takeSeen(o);
    }
}

const frag = [_][]const u8{
    "\"conversation_id\":\"c-1\"", "\"status\":\"SUCCESS\"",   "\"status\":\"WAITING\"",  "\"status\":null",           "\"response\":\" done \\u00e9\\n\"",
    "\"response\":\" \\n\"",       "\"error\":\"agy LOGIN\"",  "\"error\":\"\"",          "\"num_turns\":2",           "\"num_turns\":\"3\"",
    "\"num_turns\":4.0",           "\"num_turns\":4.5",        "\"usage\":null",          "\"usage\":{}",              "\"usage\":{\"input_tokens\":7,\"x\":[1,{}]}",
    "\"usage\":{\"output_tokens\":\"8\",\"thinking_tokens\":9}", "\"extra\":{\"a\":[1,2]}", "\"status\":7",         "\"usage\":{\"input_tokens\":null}", "\"error\":\"bad\"",
};
const before = [_][]const u8{ "", "", "note\n", "x{", "a {b}\n", "\n", "} \n" };
const after = [_][]const u8{ "", "", "\n", "}", " x", "\n{\"a\":1}\n" };
const said = [_][]const u8{ "", "", " \n", " Not Logged In\n", "Error: authentication required", "boom", "agy: not signed in" };
const codes = [_]u32{ 0, 1, 3, 124, 127, 255 };
const models = [_][]const u8{ "", "gemini-4", "gemini-4-flash", "a/b:c", "-m", "a b", "models/x", "9", "a=b", "_a", ".a" };

fn agys(o: *Buf) void {
    var s = Buf.init(1 << 16);
    x = 12;
    for (0..6000) |_| {
        var mem: [16384]u8 = undefined;
        var fba = std.heap.FixedBufferAllocator.init(&mem);
        s.reset();
        s.add(before[rnd() % before.len]);
        const k = rnd() % 6;
        if (k > 0) {
            s.byte('{');
            for (0..k) |i| {
                if (i > 0) s.byte(',');
                s.add(frag[rnd() % frag.len]);
            }
            s.byte('}');
        }
        s.add(after[rnd() % after.len]);
        const r = agy.parse(fba.allocator(), s.items());
        const m = models[rnd() % models.len];
        const e = said[rnd() % said.len];
        const c = codes[rnd() % codes.len];
        o.print("\n{d}\n", .{@intFromBool(agy.report(r, m, s.items(), e, c, o))});
    }
    s.reset();
    while (s.len < 2500) s.add("0123456789abcdef");
    o.print("\n{d}\n", .{@intFromBool(agy.report(null, "", s.items(), "", 0, o))}); // cut at 2000 bytes
    const envs = [_][]const [*:0]const u8{
        &.{},                                    &.{"AWL_AGY_MODEL=gemini-4"},
        &.{"AWL_AGY_MODEL="},                    &.{"AWL_AGY_MODELS=gemini-4-flash, a/b:c"},
        &.{"AWL_AGY_MODELS= ,\t\r\n"},          &.{ "AWL_AGY_MODELS=9,gemini-4\tmodels/x", "AWL_AGY_MODEL=gemini-4" },
    };
    agy.path = "/opt/agy";
    for (envs) |env| {
        sys.envp = env;
        for (0..models.len + 1) |i| {
            const ok = agy.setModel(if (i == models.len) null else models[i]);
            const d = agy.defaultModel();
            var cb: [230]u8 = undefined;
            o.print("{d}{d} {s}|{s}|{s}|", .{ @intFromBool(ok), @intFromBool(agy.modelsSet()), d.name, d.from, agy.childEnv(&cb) orelse "-" });
            agy.addAllowed(o);
            for (models) |m| {
                o.print("\n{s} {d}{d}{d} ", .{ m, @intFromBool(agy.validModel(m)), @intFromBool(agy.validConversation(m)), @intFromBool(agy.mayRun(m)) });
                var mem: [16384]u8 = undefined;
                var fba = std.heap.FixedBufferAllocator.init(&mem);
                if (agy.argv(fba.allocator(), if (m.len % 2 == 0) "-x\ny" else "do", if (m.len % 3 == 0) "c-1" else null, m, m.len % 4 == 0)) |av| {
                    var n: usize = 0;
                    while (av[n]) |a| : (n += 1) o.print("<{s}>", .{std.mem.span(a)});
                } else |e| o.add(@errorName(e));
            }
            o.byte('\n');
        }
        _ = agy.setModel(null);
    }
}

fn owls(o: *Buf) void {
    for (0..owl.frames + 2) |was| for (was..owl.frames + 2) |t| {
        owl.paint(o, t, was, 15 + (was + t) % 9);
        o.byte('\n');
    };
}
fn owlPrint(o: *Buf) void {
    var c = Buf.init(1 << 16);
    ui.capture = &c;
    owl.print();
    ui.capture = null;
    o.add(c.items());
}

pub fn main(init: std.process.Init) !void {
    var it = init.minimal.args.iterate();
    _ = it.next();
    const want = it.next();
    ui.color = false;
    var i: usize = 0;
    while (i < 6) : (i += 1) {
        var o = Buf.init(64 << 20);
        const name = switch (i) {
            0 => "image",
            1 => "agy",
            2 => "owl-plain",
            3 => "owl-print-plain",
            4 => "owl-colour",
            else => "owl-print-colour",
        };
        ui.color = i >= 4;
        if (i >= 4) {
            sys.envp = &.{};
            ui.loadTheme();
        }
        switch (i) {
            0 => images(&o),
            1 => agys(&o),
            2, 4 => owls(&o),
            else => owlPrint(&o),
        }
        if (want) |w| {
            if (std.mem.eql(u8, w, name)) sys.writeAll(1, o.items()) catch {};
            continue;
        }
        var h: u64 = 0xcbf29ce484222325;
        for (o.items()) |c| h = (h ^ c) *% 0x100000001b3;
        var l = Buf.init(256);
        l.print("{s} {d} {d}\n", .{ name, o.len, h });
        sys.writeAll(1, l.items()) catch {};
    }
}
