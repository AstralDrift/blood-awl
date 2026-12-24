#!/usr/bin/env python3
"""Looks for a crash or a hang of the whole program. Usage: tests/fuzz.py [path/to/bawl] [--seconds N] [--seed S]

Three kinds of input, each made from a sound one by damaging it:
  reply    what a model server sends: status, headers, chunks, events, tool calls (read and todo alone)
  session  a session file, read by `bawl log` and continued by `bawl -r`
  keys     keystrokes, pastes, mouse and window sizes in the TUI (never a `!`, which would run a command)

Everything happens in a throwaway home. A finding is an exit by a signal or a panic, no end after 20 s, or a process
still running 3 s after bawl ended; its input
goes to blood-out/fuzz/ and the line printed names the seed that makes it again. Exit 1 when there is one.
"""
import fcntl
import json
import os
import pty
import random
import select
import signal
import socket
import struct
import subprocess
import sys
import tempfile
import termios
import threading
import time

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
args = sys.argv[1:]


def opt(name, default):
    if name in args:
        i = args.index(name)
        v = args[i + 1]
        del args[i:i + 2]
        return v
    return default


seconds = int(opt("--seconds", "60"))
first = int(opt("--seed", str(int(time.time()) % 10**8)))
once = "--once" in args
BAWL = os.path.abspath(([a for a in args if not a.startswith("-")] or [os.path.join(ROOT, "blood-out", "bawl")])[0])
KEEP = os.path.join(ROOT, "blood-out", "fuzz")
LIMIT = 20

ODD = [b"", b"\x00", b"\xff", b"\xe2\x82", b"\xf0\x9f\x98\x80", b"\x1b]52;c;aGk=\x07", b"\x1b[31m", b"\xc2\x9b", b"\r", b"\n\n", b"\\u0000",
       b"\\ud800", b'"', b"{", b"}", b"[" * 200, b"-1", b"18446744073709551616", b"1e999", b"null", b"0", "漢字".encode(), "e\u0301\u200d".encode(), b"```", b"|", b"*" * 50, b" " * 300]


def damage(r, b, most=6):
    b = bytearray(b)
    for _ in range(r.randrange(most + 1)):
        i = r.randrange(len(b) + 1)
        how = r.randrange(5)
        if how == 0:
            b[i:i] = r.choice(ODD)
        elif how == 1:
            del b[i:i + r.choice([1, 2, 9, 200])]
        elif how == 2 and i < len(b):
            b[i] = r.randrange(256)
        elif how == 3:
            j = r.randrange(len(b) + 1)
            b[i:i] = b[j:j + r.choice([3, 40, 500])]
        elif how == 4 and i < len(b):
            b[i:i + 1] = bytes([b[i]]) * r.choice([2, 90, 5000])
    return bytes(b)


def words(r):
    return "".join(r.choice(["word ", "漢字", "\n", "\n\n", "```py\nx = 1\n```\n", "| a | b |\n|---|---|\n| 1 | **2** |\n", "**b** ", "`c` ", "# h\n", "- item\n", "\t", "é", "> q\n", "1. x\n", "[l](http://x)", "\x1b[2J", "a" * 200]) for _ in range(r.randrange(40)))


def events(r):
    out = []
    for _ in range(r.randrange(1, 8)):
        kind = r.randrange(5)
        if kind == 0:
            d = {"reasoning_content": words(r)}
        elif kind == 1:
            tool = r.choice([("read", {"path": r.choice(["a.txt", "", "/", "x" * 5000]), "offset": r.choice([0, 1, -1, 2**64 - 1, 1.5, "7", None]), "limit": r.choice([0, 1, 2**63])}),
                             ("todo", {"items": [{"text": words(r), "status": r.choice(["done", "doing", "pending", "", 5])} for _ in range(r.randrange(5))]}),
                             ("nothing", {})])
            a = json.dumps(tool[1])
            cut = r.randrange(len(a) + 1)
            d = {"tool_calls": [{"index": r.choice([0, 0, 1, 15, 16, 2**40]), "id": "c", "type": "function", "function": {"name": tool[0], "arguments": a[:cut]}}]}
            out.append({"choices": [{"index": 0, "delta": d, "finish_reason": None}]})
            d = {"tool_calls": [{"index": 0, "function": {"arguments": a[cut:]}}]}
        else:
            d = {"content": words(r)}
        out.append({"choices": [{"index": 0, "delta": d, "finish_reason": None}]})
    out.append({"choices": [{"index": 0, "delta": {}, "finish_reason": r.choice(["stop", "stop", "length", "tool_calls", "odd"])}],
                "usage": {"prompt_tokens": r.choice([1, 2**32, 2**64 - 1, -1]), "completion_tokens": r.choice([1, 2**63])}})
    return b"".join(b"data: " + json.dumps(e, ensure_ascii=r.random() < 0.5).encode("utf-8", "surrogatepass") + b"\n\n" for e in out) + b"data: [DONE]\n\n"


def reply(r):
    body = damage(r, events(r)) if r.random() < 0.7 else events(r)
    if r.random() < 0.15:
        body = damage(r, b'{"error":{"message":"Rate limit reached, try again in 0.1s","code":"rate_limit_exceeded"}}')
    status = r.choice([b"200 OK"] * 9 + [b"400 Bad Request", b"429 Too Many Requests", b"500 Oops", b"", b"999"])
    head = b"HTTP/1.1 " + status + b"\r\nContent-Type: text/event-stream\r\n"
    if r.random() < 0.5:
        sizes, at, chunks = r.choice([[7], [4096], [1, 50, 3]]), 0, b""
        while at < len(body):
            n = r.choice(sizes)
            chunks += b"%x\r\n" % len(body[at:at + n]) + body[at:at + n] + b"\r\n"
            at += n
        whole = head + b"Transfer-Encoding: chunked\r\n\r\n" + chunks + b"0\r\n\r\n"
    else:
        whole = head + b"Content-Length: %d\r\n\r\n" % r.choice([len(body)] * 6 + [0, len(body) + 9, 2**63]) + body
    return damage(r, whole, 3) if r.random() < 0.3 else whole


def serve(r, log):
    s = socket.create_server(("127.0.0.1", 0))

    def run():
        while True:
            try:
                c, _ = s.accept()
            except OSError:
                return
            try:
                c.settimeout(2)
                q = b""
                while b"\r\n\r\n" not in q:
                    d = c.recv(65536)
                    if not d:
                        break
                    q += d
                if q.startswith(b"GET"):
                    out = b'HTTP/1.1 200 OK\r\nContent-Length: 27\r\nConnection: close\r\n\r\n{"data":[{"id":"a-model"}]}'
                else:
                    n = int((q.lower().split(b"content-length:")[1].split(b"\r\n")[0]) if b"content-length:" in q.lower() else 0)
                    while len(q.split(b"\r\n\r\n", 1)[1]) < n:
                        q += c.recv(65536)
                    out = reply(r)
                    log.append(out)
                c.sendall(out)
            except (OSError, IndexError, ValueError):
                pass
            c.close()

    threading.Thread(target=run, daemon=True).start()
    return s, s.getsockname()[1]


def hang_up(s):
    try:
        s.shutdown(socket.SHUT_RDWR)  # wakes the thread that waits in accept; close alone leaves it there
    except OSError:
        pass
    s.close()


def place():
    d = tempfile.mkdtemp(prefix="bawl-fuzz-", dir="/var/tmp")
    os.makedirs(d + "/p")
    open(d + "/p/a.txt", "w").write("one\ntwo\n" * 50)
    keep = {k: v for k, v in os.environ.items() if k in ("PATH", "LANG")}
    return d, dict(keep, HOME=d, XDG_STATE_HOME=d + "/state", TERM="xterm-256color", BAWL_MAX_STEPS="4", BAWL_DEADLINE="15", EDITOR="true", BAWL_TOOL_DIR=d)


def bad(rc, err):
    return rc in (134, 139, 136, -6, -11, -8, -7, -4) or b"bawl: panic" in err


def run(cmd, d, env, stdin=b""):
    p = subprocess.Popen(cmd, cwd=d + "/p", env=env, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE, start_new_session=True)
    try:
        _, err = p.communicate(stdin, timeout=LIMIT)
    except subprocess.TimeoutExpired:
        os.killpg(p.pid, signal.SIGKILL)
        p.communicate()
        return "no end after %d s" % LIMIT
    return "exit %d: %s" % (p.returncode, err[-300:].decode("utf-8", "replace")) if bad(p.returncode, err) else None


def fuzz_reply(r, d, env, log):
    s, port = serve(r, log)
    try:
        return run([BAWL, "-p", "go"], d, dict(env, BAWL_URL="http://127.0.0.1:%d" % port))
    finally:
        hang_up(s)


def fuzz_session(r, d, env, log):
    lines = [{"awl": "0.6.0", "model": "m", "cwd": d + "/p"}, {"awl": "start", "t": "2026-12-12T10:00:00.000Z", "how": "new", "model": "m", "mode": "ask"},
             {"awl": "prompt", "t": "2026-12-12T10:00:01.000Z", "by": "user"}, {"role": "user", "content": words(r)},
             {"awl": "request", "t": "2026-12-12T10:00:01.000Z", "ms": 100, "model": "m", "in": 10, "out": 2, "cached": 0},
             {"role": "assistant", "content": words(r), "reasoning_content": words(r), "tool_calls": [{"id": "a", "type": "function", "function": {"name": "read", "arguments": '{"path":"a.txt"}'}}]},
             {"awl": "tool", "t": "2026-12-12T10:00:02.000Z", "ms": 2600, "tool": "read", "status": "ok", "by": "user"}, {"role": "tool", "tool_call_id": "a", "content": words(r)}]
    r.random() < 0.3 and r.shuffle(lines)
    text = damage(r, b"".join(json.dumps(x).encode() + b"\n" for x in lines), 8)
    log.append(text)
    os.makedirs(d + "/state/bawl/sessions")
    f = d + "/state/bawl/sessions/20261212-100000-1.jsonl"
    open(f, "wb").write(text)
    for cmd in (["log", f], ["log"], ["log", f, "--json"], ["log", "approvals"]):
        why = run([BAWL] + cmd, d, env)
        if why:
            return " ".join(cmd) + ": " + why
    s, port = serve(r, log)
    try:
        return run([BAWL, "-r", f, "-p", "go on"], d, dict(env, BAWL_URL="http://127.0.0.1:%d" % port))
    finally:
        hang_up(s)


KEYS = [b"\r", b"\x1b", b"\x1b\x1b", b"\x03", b"\x02", b"\x0f", b"\x14", b"\x10", b"\x0c", b"\x15", b"\x17", b"\x0b", b"\x7f", b"\t", b"\x1b[Z", b"\x1b[A", b"\x1b[B", b"\x1b[C", b"\x1b[D",
        b"\x1b[H", b"\x1b[F", b"\x1b[5~", b"\x1b[6~", b"\x1b[1;5C", b"\x1b[200~pas\nted\x1b[201~", b"\x1b[200~", b"\x1b[<0;5;5M", b"\x1b[<32;9;9M", b"\x1b[<0;9;9m", b"\x1b[<64;5;5M",
        b"\x1b[I", b"\x1b[O", b"/help\r", b"/full\r", b"/usage\r", b"/rewind\r", b"/resume\r", b"/diff\r", b"/undo\r", b"/expand\r", b"/new\r", b"/mode plan\r", b"/", b"@", b"@a", "é漢".encode(),
        b"\xe6", b"\xff", b"hello", b" ", b"go\r", b"x" * 300, b"\x1b]11;rgb:00/00/00\x07", b"\x1b[24;80R", b"\x1bb", b"\x1bf", b"\x1bd", b"y", b"n", b"1", b"s"]


def fuzz_keys(r, d, env, log):
    s, port = serve(r, log)
    pid, fd = pty.fork()
    if pid == 0:
        os.chdir(d + "/p")
        os.execve(BAWL, [BAWL] + r.choice([[], [], ["--full"]]), dict(env, BAWL_URL="http://127.0.0.1:%d" % port, BAWL_DEADLINE=""))
    out, rc, end = b"", None, time.time() + 6
    log.append(b"")
    try:
        while time.time() < end and rc is None:
            if r.random() < 0.15:
                fcntl.ioctl(fd, termios.TIOCSWINSZ, struct.pack("HHHH", r.choice([1, 2, 5, 24, 60, 300]), r.choice([1, 2, 3, 8, 20, 80, 400]), 0, 0))
            k = b"".join(r.choice(KEYS) for _ in range(r.randrange(1, 6)))
            log[-1] += k + b"\n--\n"
            try:
                os.write(fd, k)
                while select.select([fd], [], [], r.choice([0, 0.01, 0.05]))[0]:
                    out = (out + os.read(fd, 65536))[-4000:]
            except OSError:
                pass
            got, st = os.waitpid(pid, os.WNOHANG)
            if got:
                rc = os.waitstatus_to_exitcode(st)
        if rc is None:  # it still answers: a window size it can use, out of whatever is open, and it quits
            fcntl.ioctl(fd, termios.TIOCSWINSZ, struct.pack("HHHH", 24, 80, 0, 0))
            end = time.time() + LIMIT
            while rc is None and time.time() < end:
                try:
                    os.write(fd, b"\x03")
                    while select.select([fd], [], [], 0.1)[0]:
                        out = (out + os.read(fd, 65536))[-4000:]
                except OSError:
                    pass
                got, st = os.waitpid(pid, os.WNOHANG)
                if got:
                    rc = os.waitstatus_to_exitcode(st)
            if rc is None:
                os.kill(pid, signal.SIGKILL)
                os.waitpid(pid, 0)
                return "Ctrl-C does not end it: " + repr(out[-300:])
        return "exit %d: %r" % (rc, out[-300:]) if bad(rc, out) else None
    finally:
        os.close(fd)
        hang_up(s)


def left(d):
    """What still runs in this home, 3 s after bawl ended."""
    end = time.time() + 3
    while True:
        found = []
        for p in os.listdir("/proc"):
            if not p.isdigit() or int(p) == os.getpid():
                continue
            try:
                if os.readlink("/proc/%s/cwd" % p).startswith(d) or d.encode() in open("/proc/%s/environ" % p, "rb").read():
                    found.append((int(p), open("/proc/%s/cmdline" % p, "rb").read().replace(b"\0", b" ")[:120].decode("utf-8", "replace")))
            except OSError:
                pass
        if not found:
            return None
        if time.time() > end:
            for p, _ in found:
                try:
                    os.kill(p, signal.SIGKILL)
                except OSError:
                    pass
            return "left running: " + "; ".join("%d %s" % x for x in found)
        time.sleep(0.1)


KINDS = [("reply", fuzz_reply), ("session", fuzz_session), ("keys", fuzz_keys)]
os.makedirs(KEEP, exist_ok=True)
t0, n, found, broken, lock = time.time(), {k: 0 for k, _ in KINDS}, [], [], threading.Lock()
turn = iter(range(10**9))


def worker():
    while True:
        with lock:
            i = next(turn)
        if (once and i > 0) or time.time() - t0 > seconds:
            return
        seed = first + i
        name, f = KINDS[seed % 3]
        d, env = place()
        log = []
        try:
            why = f(random.Random(seed), d, env, log) or left(d)
        except Exception as e:  # the fuzzer's own: it must not go quiet
            broken.append(repr(e))
            return
        subprocess.run(["rm", "-rf", d])
        with lock:
            n[name] += 1
            if why:
                p = os.path.join(KEEP, "%s-%d" % (name, seed))
                open(p, "wb").write(b"\n=====\n".join(log))
                found.append(p)
                print("FOUND %s (tests/fuzz.py --once --seed %d; input in %s)\n      %s" % (name, seed, os.path.relpath(p, ROOT), why), flush=True)


ts = [threading.Thread(target=worker) for _ in range(1 if once else 4)]
[t.start() for t in ts]
[t.join() for t in ts]
print("fuzz: %s in %d s from seed %d, %d found" % (", ".join("%d %s" % (v, k) for k, v in n.items()), time.time() - t0, first, len(found)))
if broken:
    print("fuzz: BROKEN, the search ended early: " + "; ".join(broken))
sys.exit(1 if found or broken else 0)
