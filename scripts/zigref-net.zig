// Reference output for the "differential: ..." tests of src/dns_tests.blood,
// src/http_tests.blood and src/tls_tests.blood, from the Zig code itself. Not part of any build. To run it, put it beside
// the Zig sources, with dns.zig's private fromHosts made public:
//     mkdir /tmp/ref && cp src/*.zig scripts/zigref-net.zig /tmp/ref && cd /tmp/ref &&
//     sed -i 's/^fn fromHosts/pub fn fromHosts/' dns.zig && zig run --cache-dir cache zigref-net.zig -- dns > out
// (and the same with `http` for src/http_tests.blood, `b64` for src/tls_tests.blood).
// The Blood test redoes the same steps with the same generator and pins the length of `out` and
// its FNV-1a (64 bit): python3 -c "d=open('out','rb').read();h=0xcbf29ce484222325
// for c in d: h=((h^c)*0x100000001b3)&(2**64-1)
// print(len(d),h)"
// Change both sides together.
const std = @import("std");
const linux = std.os.linux;
const dns = @import("dns.zig");
const http = @import("http.zig");
const sys = @import("sys.zig");

var x: u64 = 0;
fn rnd() u64 {
    x = x *% 6364136223846793005 +% 1442695040888963407;
    return x >> 33;
}
fn rb() u8 {
    return @intCast(rnd() & 0xff);
}
var gb: [1 << 17]u8 = undefined;
fn glue(n: u64, frags: []const []const u8) []u8 {
    var k: usize = 0;
    for (0..n) |_| {
        const f = frags[rnd() % frags.len];
        @memcpy(gb[k..][0..f.len], f);
        k += f.len;
    }
    return gb[0..k];
}
fn showIp(w: *std.Io.Writer, ip: ?[4]u8) !void {
    if (ip) |a| try w.print("{d}.{d}.{d}.{d}\n", .{ a[0], a[1], a[2], a[3] }) else try w.writeAll("-\n");
}

fn dnsOut(w: *std.Io.Writer) !void {
    x = 11;
    for (0..4000) |_| {
        const n = 1 + rnd() % 9;
        try showIp(w, dns.parseIp(glue(n, &.{ "1", "0", "255", "256", "+7", "1_0", "_", ".", ".", ".", ".", ".", "a", " ", "-1", "007" })));
    }
    for (0..4000) |_| {
        const n = 1 + rnd() % 14;
        try showIp(w, dns.fromHosts(glue(n, &.{ "10.0.0.1", "10.0.0.2 ", "\t10.2.3.4\t", "::1 ", "Host", "HOST", " host", " other", "#", "\n", "\n", "\r\n", " ", ".x" }), "hosT"));
    }
    for (0..3000) |_| {
        const n = rnd() % 12;
        const name = glue(n, &.{ "api", "example", "com", ".", ".", ".", ".", "a.b.", "x" ** 63, "-" });
        var pkt: [512]u8 = undefined;
        const id0 = rb();
        const id1 = rb();
        try w.writeAll(if (dns.buildQuery(&pkt, .{ id0, id1 }, name)) |k| pkt[0..k] else "-");
        try w.writeByte('\n');
    }
    for (0..20000) |_| {
        var r: [256]u8 = undefined;
        r[0..22].* = .{ 1, 2, 0x81, 0x80, 0, 1, 0, 0, 0, 0, 0, 0, 1, 'a', 2, 'b', 'c', 0, 0, 1, 0, 1 };
        r[7] = @intCast(rnd() % 4);
        const n = rnd() % 4;
        const recs = glue(n, &.{
            "\xc0\x0c\x00\x01\x00\x01\x00\x00\x00\x3c\x00\x04\x0a\x01\x02\x03",
            "\xc0\x0c\x00\x05\x00\x01\x00\x00\x00\x3c\x00\x05\x01x\xc0\x10\x00",
            "\x01q\x00\x00\x01\x00\x01\x00\x00\x00\x3c\x00\x04\x7f\x00\x00\x01",
            "\x00\x00\x1c\x00\x01\x00\x00\x00\x3c\x00\x02zz",
            "\xc0",
        });
        @memcpy(r[22..][0..recs.len], recs);
        var len = 22 + recs.len;
        for (0..rnd() % 4) |_| {
            const at = rnd() % len;
            r[at] = rb();
        }
        if (rnd() % 4 == 0) len = rnd() % (len + 1);
        try showIp(w, dns.parseAnswer(r[0..len], .{ 1, 2 }));
    }
}

const url_frags = [_][]const u8{
    "http://", "https://", "https://", "ftp://", "/", "/v1", "/openai", "/openapi/", "/run/7", "//", ":", ":80", ":8443", ":70000", ":+9",
    "localhost", "10.1.2.3", "1.2.3", "api.example.com", "a-b", "bad_host", "http:", "/" ++ "p" ** 600,
};
const wait_frags = [_][]const u8{ "1", "30", "0", ".", ".5", "-", "999999999", "2", " ", "7", "e" };
const head_frags = [_][]const u8{
    "Content-Length: 5\r\n",         "content-length:  12 \r\n",          "Content-Length: x\r\n",       "Transfer-Encoding: gzip, Chunked\r\n",
    "TRANSFER-ENCODING: chunked\n",  "Connection: Close\r\n",             "connection: keep-alive\r\n",  "Content-Type: text/HTML; x\r\n",
    "content-type: text/plain\r\n", "Retry-After: 3\r\n",                "Retry-After: 1.25\r\n",       "Retry-After: Wed, 21 Oct\r\n",
    "retry-after-ms: 250\r\n",      "retry-after-ms: no\r\n",            "Location: \thttp://x/y \r\n", "no colon here\r\n",
    "X: " ++ "y" ** 900 ++ "\r\n",  "Location: " ++ "z" ** 2049 ++ "\r\n",
};
const first_lines = [_][]const u8{ "HTTP/1.1 200 OK\r\n", "HTTP/1.0 404 Not Found\r\n", "HTTP/1.1 503\n", "HTTP/1.1 2x0 OK\r\n", "HTTP/2 200 fine\r\n", "HTTP/1.1 20\r\n" };
const body_frags = [_][]const u8{ "5\r\nab\ncd\r\n", "1;x=y\r\n\n\r\n", " a \r\n0123456789\r\n", "3\r\n\r\n\n\r\n", "0\r\n\r\n", "0\r\nTrailer: 1\r\n\r\n", "data: x\n", "\r\n", "zz\r\n", "q", "384\r\n" ++ "w" ** 900 ++ "\r\n" };

fn pair() ![2]i32 {
    var fds: [2]i32 = undefined;
    if (linux.errno(linux.socketpair(linux.AF.UNIX, linux.SOCK.SEQPACKET, 0, &fds)) != .SUCCESS) return error.Connect;
    return fds;
}
/// One response: cut into pieces of random lengths, one read each; what the reader made of it.
fn response(w: *std.Io.Writer, wire: []const u8) !void {
    const fds = try pair();
    var at: usize = 0;
    const most: u64 = if (rnd() % 2 == 0) 40 else 6000;
    while (at < wire.len) {
        // at least a 100th: a socketpair holds only some 270 packets, however small
        const k = @min(1 + rnd() % most + wire.len / 100, wire.len - at);
        try sys.writeAll(fds[1], wire[at..][0..k]);
        at += k;
    }
    sys.close(fds[1]);
    var r = http.Response{ .fd = fds[0] };
    defer r.deinit();
    const got = drive(w, &r);
    if (got) |_| try w.writeAll("end") else |e| try w.writeAll(@errorName(e));
    try w.print(" {d} {d}{d}{d}{d}{d} {d} {d} {s}\n", .{ r.status, @intFromBool(r.chunked), @intFromBool(r.done), @intFromBool(r.html), @intFromBool(r.close), @intFromBool(r.reusable()), if (r.left) |l| l +% 1 else 0, if (r.retry_ms) |m| m + 1 else 0, r.location_b[0..r.location_n] });
}
fn drive(w: *std.Io.Writer, r: *http.Response) !void {
    try r.readHead();
    while (try r.nextLine()) |l| {
        try w.writeAll(l);
        try w.writeByte('|');
    }
}
fn sent(w: *std.Io.Writer, url: []const u8, method: []const u8, path: []const u8, key: ?[]const u8, body: []const []const u8, keep: bool, api_head: []const u8) !void {
    const fds = try pair();
    const u = try http.parseUrl(url);
    http.api_head = api_head;
    defer http.api_head = "";
    const got = http.send(fds[1], u, method, path, key, body, keep);
    sys.close(fds[1]);
    var b: [8192]u8 = undefined;
    while (true) {
        const n = try sys.read(fds[0], &b);
        if (n == 0) break;
        try w.writeAll(b[0..n]);
    }
    sys.close(fds[0]);
    if (got) |_| try w.writeAll("\n") else |e| try w.print("{s}\n", .{@errorName(e)});
}

fn httpOut(w: *std.Io.Writer) !void {
    x = 23;
    for (0..8000) |_| {
        const n = 1 + rnd() % 6;
        if (http.parseUrl(glue(n, &url_frags))) |u| {
            try showIp(w, u.ip);
            try w.print("{d} {s} {s} {s} {d}{d}\n", .{ u.port, u.host, u.name, u.base, @intFromBool(u.tls), @intFromBool(u.named) });
        } else |e| try w.print("{s}\n", .{@errorName(e)});
    }
    for (0..3000) |k| {
        const n = rnd() % 6;
        if (http.Response.waitMs(glue(n, &wait_frags), if (k % 2 == 0) 1000 else 1)) |ms| try w.print("{d}\n", .{ms}) else try w.writeAll("-\n");
    }
    for (0..6000) |_| {
        var len: usize = 0;
        var wire: [1 << 17]u8 = undefined;
        const first = first_lines[if (rnd() % 4 == 0) rnd() % first_lines.len else 0];
        @memcpy(wire[0..first.len], first);
        len = first.len;
        for ([_][]const []const u8{ &head_frags, &.{"\r\n"}, &body_frags }, [_]u64{ 5, 0, 7 }) |frags, most| {
            const times = if (most == 0) 1 else rnd() % most * (if (rnd() % 50 == 0) @as(u64, 8) else 1);
            const part = glue(times, frags);
            @memcpy(wire[len..][0..part.len], part);
            len += part.len;
        }
        if (rnd() % 3 == 0) {
            const at = rnd() % len;
            wire[at] = rb();
        }
        if (rnd() % 5 == 0) len = rnd() % (len + 1);
        try response(w, wire[0..len]);
    }
    const seg = [_][]const u8{ "{\"a\":", "", "1}" };
    try sent(w, "http://127.0.0.1:12434/v1", "POST", "/chat/completions", "k" ** 2000, &seg, true, "");
    try sent(w, "http://h", "POST", "/chat/completions", null, &seg, false, "");
    try sent(w, "http://h:80/x", "GET", "/models", null, &.{}, true, "");
    try sent(w, "http://h:443/openai", "GET", "/models", "", &.{}, false, "X-Goog-User-Project: p\r\nX-B: 2\r\n");
    try sent(w, "http://" ++ "n" ** 295 ++ ":65535", "GET", "/models", null, &.{}, false, "");
    try sent(w, "http://" ++ "n" ** 294 ++ ":065535", "GET", "/models", null, &.{}, false, "");
    try sent(w, "http://h:8080", "GET", "/" ++ "m" ** 860, null, &.{}, false, "");
    try sent(w, "http://h:8080", "GET", "/" ++ "m" ** 850, null, &.{}, false, "");
    try sent(w, "http://h:8080", "GET", "/" ++ "m" ** 1000, null, &.{}, false, "");
}

/// tls.zig's decoder of a bundle's PEM blocks.
fn b64Out(w: *std.Io.Writer) !void {
    x = 31;
    const decoder = std.base64.standard.decoderWithIgnore(" \t\r\n");
    const alpha = "AQgwBCz019+/=== \n\t\r-*";
    for (0..20000) |_| {
        const n = rnd() % 14;
        var s: [14]u8 = undefined;
        for (0..n) |i| {
            const k = rnd();
            s[i] = alpha[k % (if (rnd() % 3 == 0) alpha.len else 13)];
        }
        var d: [32]u8 = undefined;
        if (decoder.decode(&d, s[0..n])) |m| try w.print("{x}\n", .{d[0..m]}) else |_| try w.writeAll("-\n");
    }
}

pub fn main(init: std.process.Init) !void {
    var obuf: [1 << 16]u8 = undefined;
    var fw = std.Io.File.stdout().writer(init.io, &obuf);
    const w = &fw.interface;
    var it = init.minimal.args.iterate();
    _ = it.next();
    const what = it.next() orelse "dns";
    if (std.mem.eql(u8, what, "http")) try httpOut(w) else if (std.mem.eql(u8, what, "b64")) try b64Out(w) else try dnsOut(w);
    try w.flush();
}
