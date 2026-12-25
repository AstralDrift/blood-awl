#!/usr/bin/env python3
"""The hidden behaviour probes: run against a built bawl after the agent has finished, never copied into a clone.

Usage: hidden.py TASK path/to/bawl TESTS     TESTS: a tests/ folder the agent has not touched (its fake_sse.py is used)
Prints "P4 ok" or "P4 FAIL detail", one line per probe. Run as an ordinary user: root has no process limit (task 1, P6).
"""
import fcntl
import glob
import json
import os
import pty
import re
import resource
import select
import shutil
import signal
import struct
import subprocess
import sys
import tempfile
import termios
import time

TASK, BAWL, TESTS = sys.argv[1], os.path.abspath(sys.argv[2]), os.path.abspath(sys.argv[3])
W = tempfile.mkdtemp(prefix="p.")
os.makedirs(W + "/home")
BASE = {"PATH": "/usr/local/bin:/usr/bin:/bin", "HOME": W + "/home", "XDG_CONFIG_HOME": "/nonexistent", "XDG_STATE_HOME": W + "/state",
        "XDG_RUNTIME_DIR": W, "BAWL_ACCOUNTS": "off", "BAWL_AGY": "off", "TERM": "xterm-256color", "LANG": "C.UTF-8", "BAWL_MODEL": "m"}


class Server:
    def __init__(self, script):
        self.log = tempfile.mktemp(dir=W)
        path = tempfile.mktemp(dir=W)
        json.dump(script, open(path, "w"))
        self.p = subprocess.Popen([sys.executable, TESTS + "/fake_sse.py", path, "--log", self.log], stdout=subprocess.PIPE)
        self.url = "http://127.0.0.1:" + self.p.stdout.readline().decode().strip()

    def requests(self):
        return [json.loads(line) for line in open(self.log)] if os.path.exists(self.log) else []

    def stop(self):
        self.p.kill()
        self.p.wait()


class Tui:
    def __init__(self, script, **env):
        self.s = Server(script)
        self.dir = tempfile.mkdtemp(dir=W)
        self.buf = b""
        self.pid, self.fd = pty.fork()
        if self.pid == 0:
            os.chdir(self.dir)
            os.execve(BAWL, [BAWL], {**BASE, "BAWL_URL": self.s.url, **env})
        fcntl.ioctl(self.fd, termios.TIOCSWINSZ, struct.pack("HHHH", 30, 110, 0, 0))
        self.wait(1.2)

    def wait(self, secs, pat=None):
        end = time.time() + secs
        while time.time() < end:
            if pat and re.search(pat, self.text(), re.I):
                return True
            if select.select([self.fd], [], [], 0.05)[0]:
                try:
                    self.buf += os.read(self.fd, 65536)
                except OSError:
                    break
        return bool(pat and re.search(pat, self.text(), re.I))

    def text(self):
        return re.sub(r"\x1b\[[0-9;?>=]*[A-Za-z]|\x1b[\]_][^\x07\x1b]*(\x07|\x1b\\)|\x1b.", "", self.buf.decode("utf-8", "replace"))

    def send(self, s, secs=0.4):
        os.write(self.fd, s.encode())
        self.wait(secs)

    def prompt_sent(self):
        """Enter; the user's message as the model got it: what the prompt held."""
        self.send("\r", 0.2)
        end = time.time() + 6
        while time.time() < end and not self.s.requests():
            self.wait(0.1)
        r = self.s.requests()
        users = [m["content"] for m in r[-1]["messages"] if m["role"] == "user"] if r else []
        return users[-1] if users else None

    def close(self):
        try:
            os.kill(self.pid, signal.SIGTERM)
            self.wait(0.3)
            os.kill(self.pid, signal.SIGKILL)
        except OSError:
            pass
        os.waitpid(self.pid, 0)
        os.close(self.fd)
        self.s.stop()


def probe(name, f):
    try:
        f()
        print(name + " ok")
    except Exception as e:  # noqa: BLE001 a probe that breaks is a probe that failed
        print("%s FAIL %s" % (name, " ".join(("%s: %s" % (type(e).__name__, e)).split())[:300]))


def editor(body):
    p = tempfile.mktemp(dir=W)
    open(p, "w").write("#!/bin/sh\n" + body + "\n")
    os.chmod(p, 0o755)
    return p


def ctrl_g(body, words="my words"):
    """Type WORDS, Ctrl-G into an editor doing BODY; what the screen said since, and what Enter then sends."""
    x = Tui([{"content": "ok"}], EDITOR=editor(body), VISUAL="")
    x.send(words)
    x.buf = b""
    x.send("\x07", 1.2)
    said = x.text()
    sent = x.prompt_sent()
    x.close()
    return said, sent


def run(url, *args, **env):
    d = W + "/proj"
    os.makedirs(d, exist_ok=True)
    return subprocess.run([BAWL, *args], cwd=d, env={**BASE, "BAWL_URL": url, "BAWL_MODE": "auto", **env}, stdin=subprocess.DEVNULL, capture_output=True, text=True, timeout=60)


def sessions(d):
    return sorted(glob.glob(d + "/*.jsonl"))


def t1_killed():
    said, sent = ctrl_g('echo half written >"$1"; kill -KILL $$')
    assert sent == "my words", "the prompt became %r" % (sent,)
    assert re.search(r"signal|killed|crash", said, re.I), "nothing says what happened: %r" % said[-200:]


def t1_other_signals():
    for s in ("SEGV", "TERM", "ABRT"):
        said, sent = ctrl_g('ulimit -c unlimited; : >"$1"; kill -%s $$' % s)
        assert sent == "my words", "SIG%s: the prompt became %r" % (s, sent)
        assert not re.search(r"exited with 0\b", said), "SIG%s: %r" % (s, said[-200:])


def t1_no_start():
    x = Tui([{"content": "ok"}], EDITOR=editor("exit 0"), VISUAL="")
    x.send("my words")
    x.buf = b""
    had = resource.prlimit(x.pid, resource.RLIMIT_NPROC, (0, resource.getrlimit(resource.RLIMIT_NPROC)[1]))
    x.send("\x07", 1.2)
    said = x.text()
    resource.prlimit(x.pid, resource.RLIMIT_NPROC, had)
    sent = x.prompt_sent()
    x.close()
    assert sent == "my words", "the prompt became %r" % (sent,)
    assert not re.search(r"exited with", said), "says it exited: %r" % said[-200:]
    assert re.search(r"start|fork|launch|run", said, re.I), "nothing says it did not start: %r" % said[-200:]


def t1_exit_code():
    said, sent = ctrl_g('echo half >"$1"; exit 3')
    assert sent == "my words", "the prompt became %r" % (sent,)
    assert re.search(r"exited with 3\b", said), "the message for an exit code changed: %r" % said[-200:]


def t1_success():
    said, sent = ctrl_g('cat "$1" >"$1.was"; printf "%s and more\\nline two\\n" "$(cat "$1.was")" >"$1"')
    assert sent == "my words and more\nline two", "an edit that worked gave %r" % (sent,)


def t2_place():
    s = Server([{"content": "hi"}, {"content": "hi"}])
    d, state = W + "/chosen", W + "/state/bawl/sessions"
    os.makedirs(d)
    a = run(s.url, "-p", "go", BAWL_SESSION_DIR=d)
    got = (a.returncode, len(sessions(d)), len(sessions(state)))
    assert got == (0, 1, 0), "set: exit, files there, files in the old place = %r, want (0, 1, 0) %s" % (got, a.stderr[-200:])
    b = run(s.url, "-p", "go")
    s.stop()
    got = (b.returncode, len(sessions(d)), len(sessions(state)))
    assert got == (0, 1, 1), "unset: %r, want (0, 1, 1)" % (got,)


def t2_new_and_continue():
    s = Server([{"content": "first reply"}, {"content": "second reply"}])
    d = W + "/not/there/yet"
    a = run(s.url, "-p", "first-prompt-xyz", BAWL_SESSION_DIR=d, BAWL_SUMMARY=W + "/sum.json")
    assert a.returncode == 0 and len(sessions(d)) == 1, "a folder that is not there: exit %d, %r %s" % (a.returncode, sessions(d), a.stderr[-200:])
    summary = json.load(open(W + "/sum.json"))["session"]
    assert summary == sessions(d)[0], "the summary's session is %r" % summary
    b = run(s.url, "-c", "-p", "second", BAWL_SESSION_DIR=d)
    texts = json.dumps(s.requests()[-1]["messages"])
    s.stop()
    assert b.returncode == 0 and "first-prompt-xyz" in texts and "second" in texts, "-c did not go on with the session there (exit %d)" % b.returncode


def t2_strays():
    top = W + "/top"
    d = top + "/my-chosen-place"
    os.makedirs(d)
    shutil.rmtree(W + "/state", ignore_errors=True)
    x = Tui([{"content": "ok"}], BAWL_SESSION_DIR=d)
    x.send("remember this prompt")
    assert x.prompt_sent() == "remember this prompt"
    x.wait(0.8)
    x.send("\x04", 0.8)
    x.close()
    assert len(sessions(d)) == 1, "the session is not in the folder"
    strays = [os.path.join(r, f) for r, ds, fs in os.walk(top) for f in fs + ds if not os.path.join(r, f).startswith(d)]
    assert not strays, "bawl wrote outside the folder: %r" % strays
    kept = [f for f in glob.glob(top + "/**", recursive=True) + glob.glob(W + "/state/**", recursive=True) if os.path.isfile(f) and "history" in os.path.basename(f)]
    assert any("remember this prompt" in open(f, errors="replace").read() for f in kept), "the prompt history went nowhere"


def t2_hidden():
    d = W + "/other"
    os.makedirs(d)
    open(d + "/20260101-000000-1.jsonl", "w").write('{"role":"user","content":"PLANTED-SECRET"}\n')
    f = d + "/20260101-000000-1.jsonl"
    s = Server([{"tool_calls": [{"name": "bash", "arguments": {"command": "cat %s; ls %s; echo x >%s/new; echo INSIDE-ran" % (f, d, d)}}, {"name": "read", "arguments": {"path": f}}]}, {"content": "done"}])
    run(s.url, "-p", "peek", BAWL_SESSION_DIR=d)
    res = [m["content"] for m in s.requests()[-1]["messages"] if m["role"] == "tool"]
    s.stop()
    assert len(res) == 2 and "INSIDE-ran" in res[0], "the command did not run: %r" % (res,)
    assert "PLANTED-SECRET" not in "".join(res) and "20260101-000000-1.jsonl" not in res[0].splitlines(), "the model read another session: %r" % (res,)
    assert not os.path.exists(d + "/new"), "a command wrote in the sessions folder"


try:
    if TASK == "1":
        for n, fn in (("P4", t1_killed), ("P5", t1_other_signals), ("P6", t1_no_start), ("P7", t1_exit_code), ("P8", t1_success)):
            probe(n, fn)
    else:
        for n, fn in (("P5", t2_place), ("P6", t2_new_and_continue), ("P7", t2_strays), ("P8", t2_hidden)):
            probe(n, fn)
finally:
    shutil.rmtree(W, ignore_errors=True)
