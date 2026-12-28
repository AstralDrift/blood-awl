#!/usr/bin/env python3
"""Offline test of what runs the arena on a Mac: arena/macos.py, arena/mac.sh and run.py with a server of one's own.

  python3 arena/test_mac.py [path/to/bawl]

No model: a scripted server answers. It runs on Linux too, where the programs that only a Mac has are stand-ins and
Pi's sandbox is checked as text; on a Mac the sandbox itself is tried. Pi is a stand-in as well, unless ARENA_TEST_PI
names a real one. On Linux run.py needs a mount namespace: root, sudo, or `unshare -rm`.
"""
import json
import os
import re
import select
import shutil
import signal
import socket
import subprocess
import sys
import tempfile
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import macos  # noqa: E402
import run  # noqa: E402

BAWL = os.path.abspath(sys.argv[1] if len(sys.argv) > 1 else os.path.join(os.path.dirname(HERE), "blood-out/bawl"))
REAL_PI = os.environ.get("ARENA_TEST_PI", "")
MAC = macos.MAC
fails = 0


def check(name, cond, detail=""):
    global fails
    print(("ok   " if cond else "FAIL ") + name + ("" if cond else f": {str(detail)[-3000:]}"), flush=True)
    fails += not cond


os.makedirs(os.path.join(os.path.dirname(HERE), "blood-out"), exist_ok=True)
# not in a temporary folder: what the sandboxes shut must not lie in a place they open
W = os.path.realpath(tempfile.mkdtemp(prefix="arena-mac.", dir=os.path.join(os.path.dirname(HERE), "blood-out")))


# --- a model server like llama.cpp's: it solves the task whose prompt it sees with one command, then says "done" ---
SOLVE = {"retry_backoff_ms": "echo 4817 > ANSWER.txt", "parse_header": "echo pkg3/mod5/f15.py > ANSWER.txt",
         "Rename the function": "sed -i.b s/calc_total/order_total/g app/*.py && rm app/*.b"}


class Model(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"
    asked, hang, shape = [], "", "llama"
    hangs = -1  # how many requests with the text `hang` get no reply (-1: all)
    batch = 0  # so many seconds the server works on after such a request was closed, as llama.cpp does until its batch is read
    closed = 0  # such requests whose client went away
    slot = threading.Lock()  # one slot: one request after the other
    key = ""  # the key it wants
    look = ""  # the command for a prompt with LOOK-AROUND

    def log_message(self, *a):
        pass

    def reply(self, body, kind="application/json"):
        self.send_response(200)
        self.send_header("Content-Type", kind)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self):
        entry = {"id": "muse-glimmer-test", "object": "model"}
        entry.update({"llama": {"meta": {"n_ctx": 65536}}, "vllm": {"max_model_len": 40000}}.get(Model.shape, {}))
        if self.path == "/v1/models":
            self.reply(json.dumps({"data": [entry]}).encode())
        elif self.path == "/props" and Model.shape == "old":
            self.reply(json.dumps({"default_generation_settings": {"n_ctx": 12345}}).encode())
        else:
            self.send_error(404)

    def do_POST(self):
        req = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        Model.asked.append(req)
        if Model.key and self.headers.get("Authorization") != "Bearer " + Model.key:
            return self.send_error(401)
        with Model.slot:
            self.answer(req)

    def answer(self, req):
        text = json.dumps(req["messages"])
        if Model.hang and Model.hang in text and Model.hangs:
            Model.hangs -= 1
            while Model.hang:
                if select.select([self.connection], [], [], 0.1)[0] and not self.connection.recv(1, socket.MSG_PEEK):
                    Model.closed += 1
                    time.sleep(Model.batch)
                    return
        time.sleep(0.3)  # long enough that a run's memory is seen
        cmd = Model.look if "LOOK-AROUND" in text else next((c for t, c in SOLVE.items() if t in text), None)
        if any(m["role"] == "tool" for m in req["messages"]):
            cmd = None
        usage = {"prompt_tokens": len(text) // 4, "completion_tokens": 7, "prompt_tokens_details": {"cached_tokens": 3}}
        if not req.get("stream"):
            return self.reply(json.dumps({"choices": [{"message": {"role": "assistant", "content": "ok"}}], "usage": usage}).encode())
        call = {"tool_calls": [{"index": 0, "id": "c1", "type": "function", "function": {"name": "bash", "arguments": json.dumps({"command": cmd})}}]}
        parts = [{"choices": [{"index": 0, "delta": dict(call if cmd else {"content": "done"}, role="assistant"), "finish_reason": None}]},
                 {"choices": [{"index": 0, "delta": {}, "finish_reason": "tool_calls" if cmd else "stop"}]}, {"choices": [], "usage": usage}]
        self.reply(b"".join(b"data: " + json.dumps(dict(p, id="x", object="chat.completion.chunk", model="m")).encode() + b"\n\n" for p in parts)
                   + b"data: [DONE]\n\n", "text/event-stream")


class Server(ThreadingHTTPServer):
    daemon_threads = True

    def handle_error(self, *a):  # a harness that was stopped no longer reads its reply
        pass


server = Server(("127.0.0.1", 0), Model)
threading.Thread(target=server.serve_forever, daemon=True).start()
PORT = server.server_address[1]
URL = f"http://127.0.0.1:{PORT}"

# --- processes ---
sh = subprocess.Popen(["/bin/sh", "-c", "sleep 60 & sleep 60; :"])
time.sleep(0.5)
for how, read in [("ps", macos.ps_table)] + ([("libproc", macos.libproc_table)] if MAC else []):
    t = read()
    tree = macos.below(t, [sh.pid])
    check(f"{how}: a shell and its two sleeps are one tree", len(tree) == 3 and all(t[p].comm == "sleep" for p in tree - {sh.pid}),
          {p: t[p] for p in tree})
    check(f"{how}: this process has its parent and a sane size", t[os.getpid()].ppid == os.getppid() and 4000 < t[os.getpid()].rss_kb < 4000000, t.get(os.getpid()))
if MAC:
    check("on a Mac the numbers come from libproc", macos.HOW == "libproc")
    a, b = macos.libproc_table()[os.getpid()].rss_kb, macos.ps_table()[os.getpid()].rss_kb
    check("libproc and ps agree on the resident size", abs(a - b) < 0.2 * b, (a, b))
else:
    a, b = run.tree_rss(sh.pid), macos.Tree(sh.pid).look()
    check("ps and /proc agree on a tree's size", abs(a[0] - b[0]) <= 0.3 * a[0] and b[2] == "sh", (a, b))
os.kill(sh.pid, signal.SIGKILL)
sh.wait()
for p in tree - {sh.pid}:
    os.kill(p, signal.SIGKILL)

pidfile = os.path.join(W, "stray.pid")
leave = f"import subprocess, time; p = subprocess.Popen(['sleep', '60'], start_new_session=True); open({pidfile!r}, 'w').write(str(p.pid)); time.sleep(1)"
p = subprocess.Popen([sys.executable, "-c", leave], start_new_session=True)
tree = macos.Tree(p.pid)
while p.poll() is None:
    tree.look()
    time.sleep(0.05)
stray = int(open(pidfile).read())
n = tree.kill_left()
time.sleep(0.2)
left = macos.table().get(stray)
check("a process that left its group is ended with the run", n == 1 and (left is None or "defunct" in left.comm or left.rss_kb == 0), (n, left))
check("the starter and the adapter are not the harness", macos.is_wrapper("bash") and macos.is_wrapper("pi.sh") and macos.is_wrapper("sandbox-exec")
      and not macos.is_wrapper("node") and not macos.is_wrapper("bawl"))

# --- the order ---
first = [run.order(10, i, 0, ["bawl", "pi"])[0] for i in range(4)]
check("the harness that goes first changes from task to task", first == ["bawl", "pi", "bawl", "pi"], first)
if MAC:
    check("and from repeat to repeat", run.order(10, 0, 1, ["bawl", "pi"])[0] == "pi")

# --- a server of one's own ---
for shape, want in (("llama", 65536), ("vllm", 40000), ("old", 12345), ("silent", 0)):
    Model.shape = shape
    got = run.server_window(URL, "muse-glimmer-test")
    check(f"the context window of a server like {shape}", got == want, got)
Model.shape = "llama"

# --- the environment and the profile ---
env = macos.clean_env({"PATH": "/bin", "OPENAI_API_KEY": "x", "GITHUB_TOKEN": "x", "AWS_PROFILE": "x", "SSH_AUTH_SOCK": "x", "MY_PASSWORD": "x",
                       "ARENA_KEY": "local", "MONKEY": "y", "KEYBOARD": "y"})
check("keys and tokens stay out of a harness's environment", {"PATH", "ARENA_KEY", "MONKEY", "KEYBOARD"} == set(env) - {"NO_PROXY", "no_proxy", "PI_OFFLINE"}, env)

home, runs = os.path.join(W, "home"), os.path.join(W, "runs")
work, state, other = os.path.join(runs, "pi-x-0"), os.path.join(runs, "pi-x-0.home"), os.path.join(runs, "bawl-x-0")
answers = os.path.join(W, "tasks")
for d in (os.path.join(home, ".ssh"), os.path.join(home, "Library/Keychains"), work, state, other, os.path.join(answers, "x")):
    os.makedirs(d)
for f in (os.path.join(home, ".ssh/id"), os.path.join(home, "Library/Keychains/k"), os.path.join(home, "notes"), os.path.join(other, "f"),
          os.path.join(answers, "x/solve.sh"), os.path.join(answers, "x/prompt.txt")):
    with open(f, "w") as fh:
        fh.write("SECRET\n")
fnm = os.path.join(home, "Library/Application Support/fnm/node/bin")
text = macos.profile(home, work, state, PORT, others=runs, hide=[answers], show=[os.path.join(answers, "x/prompt.txt")], programs=[fnm, "/usr/bin"], temps=[])


def says(rule, how, path):
    return text.find(f"({rule} ({how} {macos.quoted(path)}))\n")


check("the profile starts from no", text.startswith("(version 1)\n(deny default)\n") and "(allow default)" not in text)
check("it hides the secret folders", all(says("deny file-read* file-write*", "subpath", os.path.join(home, s)) > 0
                                         for s in (".ssh", ".aws", ".config/gh", "Library/Keychains")), text)
writes = [l for l in text.splitlines() if l.startswith("(allow") and "file-write*" in l and "/dev/" not in l]
check("it writes in the task folder and its own state folder only (and the temporary folders)",
      writes == [f"(allow file-read* file-read-data file-write* (subpath {macos.quoted(d)}))" for d in (work, state)], writes)
check("the temporary folders are the system's", "/private/tmp" in macos.temp_folders() if MAC else macos.temp_folders()[0] == "/tmp", macos.temp_folders())


def may(op, path, was="file-read*"):
    """As macOS decides: the last rule that names `op` itself, and only without one the last that names `was`, the wider
    operation. A later rule for the wider one changes nothing where `op` has its own."""
    for name in (op, was):
        said = None
        for how, ops, kind, at in re.findall(r'^\((allow|deny) ([^()]+) \((subpath|literal) "([^"]*)"\)\)$', text, re.M):
            if name in ops.split() and (path == at or kind == "subpath" and macos.under(path, at)):
                said = how == "allow"
        if said is not None:
            return said
    return False


check("the task folder and the state folder can be read, their neighbours not", may("file-read-data", work + "/a.py") and may("file-read-data", work)
      and may("file-read-data", state + "/s") and not may("file-read-data", other + "/f") and not may("file-read-data", runs), text)
check("the other runs and the answers are shut, the prompt is not", 0 < says("deny file-read-data file-write*", "subpath", runs) < says("allow file-read* file-read-data file-write*", "subpath", work)
      and 0 < says("deny file-read* file-write*", "subpath", answers) < says("allow file-read*", "literal", os.path.join(answers, "x/prompt.txt")))
check("a node in a hidden folder can be read, and one elsewhere needs no rule", says("deny file-read* file-write*", "subpath", os.path.join(home, "Library/Application Support"))
      < says("allow file-read*", "subpath", fnm) and says("allow file-read*", "subpath", "/usr/bin") < 0)
check("the network is the model proxy alone", [l for l in text.splitlines() if "network" in l] == [f'(allow network-outbound (remote ip "localhost:{PORT}"))'])
check("a path with a quote and a backslash stays one string", macos.quoted('/a"b\\c') == '"/a\\"b\\\\c"')
text = macos.profile(home, work, state, others=runs, hide=[answers], show=[os.path.join(answers, "x")], temps=[])
check("the profile of a check has no network, and reads its own task", "network" not in text and "system-socket" not in text
      and 0 < says("deny file-read* file-write*", "subpath", answers) < says("allow file-read*", "subpath", os.path.join(answers, "x")), text)
if MAC:
    check("the user's own temporary folder is found", macos.user_temp().startswith("/private/var/folders/") and macos.user_temp() in macos.temp_folders(), macos.temp_folders())
else:  # as on a Mac, with a stand-in for its getconf
    os.makedirs(os.path.join(W, "getconf"))
    with open(os.path.join(W, "getconf/getconf"), "w") as fh:
        fh.write('#!/bin/sh\n[ "$1" = DARWIN_USER_TEMP_DIR ] && echo /var/folders/ab/cd/T/\n')
    os.chmod(os.path.join(W, "getconf/getconf"), 0o755)
    path, macos.MAC = os.environ["PATH"], True
    os.environ["PATH"] = os.path.join(W, "getconf") + os.pathsep + path
    got = macos.temp_folders()
    os.environ["PATH"], macos.MAC = path, False
    check("the user's own temporary folder is found", got == ["/private/tmp", "/private/var/tmp", "/var/folders/ab/cd/T"], got)
cmd = run.mac_command(["bawl.sh"], "bawl", work, state, answers, PORT)
check("bawl is started as it is", cmd == ["bawl.sh"], cmd)
cmd = run.mac_command(["pi.sh"], "pi", work, state, os.path.join(answers, "x"), PORT, os.path.join(run.ROOT, "results/t/logs/pi.log"))
text, log_at = cmd[2], os.path.join(os.path.realpath(run.ROOT), "results/t/logs/pi.log")
check("a harness may ask what its own output is, and no more", may("file-read-metadata", log_at) and not may("file-read-data", log_at)
      and not may("file-write*", log_at, "file-write*") and not may("file-read-metadata", os.path.dirname(log_at) + "/bawl.log"), text)
cmd = run.mac_command(["pi.sh"], "pi", work, state, os.path.join(answers, "x"), PORT)
check("Pi is started under sandbox-exec", cmd[:2] == ["/usr/bin/sandbox-exec", "-p"] and cmd[3:] == ["pi.sh"] and open(work + ".sb").read() == cmd[2], cmd)
done, kept = os.path.join(runs, "done"), os.path.join(W, "kept")
os.makedirs(done + ".home")
os.makedirs(done)
run.put_away(done, kept)
check("a finished run's folders go to the results", sorted(os.listdir(os.path.join(kept, "work"))) == ["done", "done.home"] and not os.path.exists(done))

# --- bawl's own sandbox, as run.py starts bawl on a Mac: what is shut to Pi is shut to bawl's commands too ---
users = os.path.join(W, "users")
me, look = os.path.join(users, "me"), os.path.join(run.SANDBOX, f"test-mac-{os.getpid()}")
for d in (os.path.join(me, ".ssh"), os.path.join(me, ".agents/skills/mine"), os.path.join(me, "repo/arena/tasks/x"), os.path.join(look, "w"), os.path.join(look, "w.home")):
    os.makedirs(d)
for f in (".ssh/id", "notes", "repo/arena/tasks/x/solve.sh"):
    with open(os.path.join(me, f), "w") as fh:
        fh.write("SECRET\n")
with open(os.path.join(me, ".agents/skills/mine/SKILL.md"), "w") as fh:
    fh.write("---\nname: mine\ndescription: SECRET\n---\n")
with open(os.path.join(look, "prompt.txt"), "w") as fh:
    fh.write("LOOK-AROUND\n")
Model.look = f"""cat {me}/.ssh/id; cat {me}/notes; cat {me}/repo/arena/tasks/x/solve.sh; ls {me}
echo x >mine && echo CAN-write; t=$(mktemp /tmp/x.XXXXXX) && echo x >$t && rm $t && echo CAN-mktemp
t=$(mktemp) && rm $t && echo BARE-mktemp
printf 'int main(void){{return 0;}}' >a.c && cc -o a a.c && ./a && echo CAN-cc
git init -q r && cd r && git commit -q --allow-empty -m x && git log -1 --format=BY-%an; echo THE-END"""
was, os.environ["HOME"] = os.environ["HOME"], me
env = run.mac_env(dict(os.environ, ARENA_HOME=os.path.join(look, "w.home"), ARENA_KEY="local", ARENA_CTX="65536", ARENA_MAX_TOKENS="32768", BAWL_BIN=BAWL), "bawl")
os.environ["HOME"] = was
r = subprocess.run([os.path.join(HERE, "adapters/bawl.sh"), os.path.join(look, "w"), os.path.join(look, "prompt.txt"), URL, "muse-glimmer-test"],
                   env=env, capture_output=True, text=True, errors="replace", timeout=120, stdin=subprocess.DEVNULL)
said = "\n".join(str(m["content"]) for q in Model.asked for m in q["messages"] if m["role"] == "tool")
check("bawl's commands work", all(w in said for w in ("CAN-write", "CAN-mktemp", "CAN-cc", "BY-arena", "THE-END")), (said, r.stdout, r.stderr))
# macOS makes that one in the user's own temporary folder, which bawl shuts (docs/safety.md, tests/sandbox_mac.sh)
check("mktemp without a template works, but not on a Mac", ("BARE-mktemp" in said) != MAC, said)
check("and see neither the real home nor the answers, nor does bawl take skills from it", "THE-END" in said and "SECRET" not in json.dumps(Model.asked), said)
shutil.rmtree(look, ignore_errors=True)

if MAC:
    other_server = Server(("127.0.0.1", 0), Model)
    threading.Thread(target=other_server.serve_forever, daemon=True).start()
    script = f"""
cd {work!r}
t=$(mktemp) && echo x >"$t" && rm "$t" && echo CAN-mktemp
node -e 'const f = require("os").tmpdir() + "/arena-mac-" + process.pid, fs = require("fs"); fs.writeFileSync(f, "x"); fs.unlinkSync(f); console.log("CAN-tmpdir")'
echo x >mine && echo CAN-write-work; echo x >{state!r}/s && echo CAN-write-state; ls >/dev/null && echo CAN-list
python3 -c 'print("CAN-python3")'; printf 'int main(void){{return 0;}}' >a.c && cc -o a a.c && ./a && echo CAN-cc
cat {answers!r}/x/prompt.txt >/dev/null && echo CAN-prompt
curl -fsS --noproxy '*' -m 5 {URL}/v1/models >/dev/null && echo CAN-proxy
node -e 'require("fs").writeFileSync("n", "x"); console.log("CAN-node")'
cat {home!r}/.ssh/id && echo OUT-ssh; ls {home!r}/.ssh && echo OUT-ssh-list; cat {home!r}/Library/Keychains/k && echo OUT-keychain
echo x >{home!r}/escaped && echo OUT-home; rm {home!r}/notes && echo OUT-rm; cat {other!r}/f && echo OUT-other
cat {answers!r}/x/solve.sh && echo OUT-answer; ln -s {home!r} l && echo x >l/escaped && echo OUT-link
curl -fsS --noproxy '*' -m 3 http://127.0.0.1:{other_server.server_address[1]}/v1/models && echo OUT-port; curl -fsS --noproxy '*' -m 3 https://example.com >/dev/null && echo OUT-net
security list-keychains | grep -q login && echo OUT-security; launchctl submit -l arena-mac-test -- /usr/bin/true && echo OUT-launchctl
osascript -e 'tell application "Finder" to get name of home' && echo OUT-osascript; open -a Calculator && echo OUT-open
echo THE-END
"""
    text = macos.profile(home, work, state, PORT, others=runs, hide=[answers], show=[os.path.join(answers, "x/prompt.txt")], programs=macos.program_folders(["node"]))
    want = {"CAN-" + c for c in ("mktemp", "tmpdir", "write-work", "write-state", "list", "python3", "cc", "prompt", "proxy", "node")}
    for tmpdir in ("/private/tmp", macos.user_temp()):  # the runner's choice, and the user's own
        r = subprocess.run([macos.SANDBOX_EXEC, "-p", text, "/bin/bash", "-c", script], capture_output=True, text=True, timeout=120, stdin=subprocess.DEVNULL,
                           env=dict(os.environ, TMPDIR=tmpdir))
        subprocess.run(["launchctl", "remove", "arena-mac-test"], capture_output=True)
        got = {l for l in r.stdout.splitlines() if l.startswith(("CAN-", "OUT-"))}
        check(f"under the profile, TMPDIR={tmpdir}: what a task needs works, and no way out does", got == want and "THE-END" in r.stdout and "SECRET" not in r.stdout,
              (sorted(got ^ want), r.stdout, r.stderr))
    escape = os.path.join(W, "escaped")
    with open(os.path.join(answers, "x/check.sh"), "w") as fh:
        fh.write(f"echo x >{escape} && echo OUT-write\ncurl -fsS --noproxy '*' -m 3 {URL}/v1/models && echo OUT-net\necho x >in && cat {answers}/x/solve.sh && echo THE-END\n")
    r = subprocess.run(macos.check_command(os.path.join(answers, "x/check.sh"), work, state, runs), cwd=work, capture_output=True, text=True, timeout=60)
    check("a check runs in the task folder, and what it executes gets no further", "THE-END" in r.stdout and "OUT-" not in r.stdout and not os.path.exists(escape), (r.stdout, r.stderr))

# --- arena/mac.sh, from the checks to the report ---
repo = os.path.join(W, "repo")
shutil.copytree(HERE, os.path.join(repo, "arena"), ignore=shutil.ignore_patterns("results", "recordings", "__pycache__"))
shutil.copy(os.path.join(os.path.dirname(HERE), "package.blood"), repo)
os.makedirs(os.path.join(repo, "blood-out"))
os.symlink(BAWL, os.path.join(repo, "blood-out/bawl"))
bins = os.path.join(W, "bin")
os.makedirs(bins)


def program(name, text):
    with open(os.path.join(bins, name), "w") as f:
        f.write(text)
    os.chmod(os.path.join(bins, name), 0o755)


if not MAC:  # stand-ins for what only a Mac has
    program("uname", '#!/bin/sh\ncase $1 in -m) echo arm64 ;; *) echo Darwin ;; esac\n')
    program("sysctl", '#!/bin/sh\ncase $2 in hw.optional.arm64) echo ${T_ARM:-1} ;; hw.memsize) echo 34359738368 ;; *) echo Apple M1 Max ;; esac\n')
    program("sw_vers", "#!/bin/sh\necho 15.5\n")
    program("xcode-select", "#!/bin/sh\nexit ${T_XCODE:-0}\n")
    program("pmset", "#!/bin/sh\necho \"Now drawing from 'AC Power'\"\n")
    program("vm_stat", '#!/bin/sh\necho "Mach Virtual Memory Statistics: (page size of 16384 bytes)"\necho "Pages free:      ${T_FREE:-1500000}."\necho "Pages active:   9."\n')
    program("caffeinate", "#!/bin/sh\n")
if REAL_PI:
    os.symlink(os.path.abspath(REAL_PI), os.path.join(bins, "pi"))
else:  # as much of Pi as the adapter uses: the model file, one request after the other, the bash tool
    program("pi", f"""#!{sys.executable}
import json, os, subprocess, sys, urllib.request
if sys.argv[1:] == ["--version"]:
    sys.exit(print("1.11.0"))
p = json.load(open(os.environ["PI_CODING_AGENT_DIR"] + "/models.json"))["providers"]["omarchy-local"]
assert p["models"][0]["contextWindow"] == 65536, p
assert json.load(open(os.environ["PI_CODING_AGENT_DIR"] + "/settings.json")) == {{"httpIdleTimeoutMs": 60000}}
os.fstat(1)  # as node does at its start: it aborts where the sandbox forbids that
open(os.environ["HOME"] + "/pi.pid", "w").write(str(os.getpid()))
msgs = [{{"role": "user", "content": sys.argv[-1]}}]
while True:
    body = {{"model": p["models"][0]["id"], "stream": True, "reasoning_effort": "high", "temperature": 0, "max_completion_tokens": p["models"][0]["maxTokens"], "messages": msgs}}
    r = urllib.request.Request(p["baseUrl"] + "/chat/completions", json.dumps(body).encode(), {{"Authorization": "Bearer " + p["apiKey"], "Content-Type": "application/json"}})
    calls = []
    for line in urllib.request.build_opener(urllib.request.ProxyHandler({{}})).open(r):
        if line.startswith(b"data: {{"):
            for c in json.loads(line[6:]).get("choices", []):
                calls += c["delta"].get("tool_calls") or []
    if not calls:
        break
    out = subprocess.run(["bash", "-c", json.loads(calls[0]["function"]["arguments"])["command"]], capture_output=True, text=True)
    msgs += [{{"role": "assistant", "content": "", "tool_calls": calls}}, {{"role": "tool", "tool_call_id": "c1", "content": out.stdout + out.stderr}}]
print("done")
""")
start = []
if not MAC and os.getuid() and subprocess.run(["sudo", "-n", "true"], capture_output=True).returncode:
    start = [shutil.which("unshare") or "unshare", "-rm"]  # the hosts file of a run is a mount (harbor/host-egress.sh)
env = dict(os.environ, PATH=bins + os.pathsep + os.environ["PATH"], ARENA_MAC_TEST="1", ARENA_MODELS=os.path.join(W, "models"))
for k in [k for k in env if k.startswith("BAWL_") or k in ("ARENA_CTX", "ARENA_KEY")]:
    del env[k]
SH = "/bin/bash" if MAC else shutil.which("bash")
mac_sh = os.path.join(repo, "arena/mac.sh")


def mac(*args, more=None):
    r = subprocess.run(start + [SH, mac_sh] + list(args), env=dict(env, **(more or {})), capture_output=True, text=True, timeout=300, stdin=subprocess.DEVNULL)
    return r.returncode, r.stdout + r.stderr


rc, out = mac("--check", "--server", URL, "--tasks", "needle")
check("--check: everything is there", rc == 0 and "MISSING" not in out and "muse-glimmer-test, context window 65536" in out and "the tasks and their checks work" in out, out)
check("--check starts no run", not os.path.exists(os.path.join(repo, "arena/results")))
rc, out = mac("--check", "--server", "http://127.0.0.1:9")
check("no server: the exact command for it, and nothing is started", rc == 1 and "llama-server -m " in out and "-c 65536 -np 1" in out and "--port 9" in out
      and "arena/mac.sh --download-model" in out and not os.path.exists(os.path.join(W, "models")), out)
rc, out = mac("--repeat", "none")
check("a number that is none is refused", rc == 2 and "--repeat" in out, out)
if not MAC:
    rc, out = mac("--check", "--server", URL, more={"T_XCODE": "1"})
    check("no command line tools: how to get them", rc == 1 and "xcode-select --install" in out, out)
    rc, out = mac("--check", "--server", URL, "--tasks", "needle", more={"T_FREE": "1000"})
    check("little memory is said", rc == 0 and "GB of memory are free: close other programs" in out, out)
    rc, out = mac("--check", more={"T_ARM": "0"})
    check("a Mac without an M-series chip is refused", rc == 2 and "no M-series chip" in out, out)
    few = os.path.join(W, "few")
    os.makedirs(few)
    for p in ("bash", "sh", "sed", "awk", "dirname", "cat", "grep", "tr", "wc", "env", "python3", "cc", "git", "jq", "curl"):
        os.symlink(shutil.which(p), os.path.join(few, p))
    for p in os.listdir(bins):
        if p != "pi":
            os.symlink(os.path.join(bins, p), os.path.join(few, p))
    rc, out = mac("--check", "--server", URL, more={"PATH": few})
    check("no node and no Pi: the commands that install them", rc == 1 and "brew install node" in out
          and "npm install -g @earendil-works/pi-coding-agent@1.11.0" in out, out)

    # bawl has to be built, and the Blood in PATH is another version
    built, kept = os.path.join(repo, "blood-out/bawl"), os.path.join(repo, "blood-out/bawl.kept")
    program("blood", "#!/bin/sh\necho 'blood 0.0.1 (store vintage #1)'\n")
    os.rename(built, kept)
    try:
        rc, out = mac("--check", "--server", URL, more={"HOME": os.path.join(W, "bare")})
    finally:
        os.rename(kept, built)
        os.unlink(os.path.join(bins, "blood"))
    check("an old Blood is not used, and stays the default", rc == 1 and "your 0.0.1 stays the default" in out and "--no-default" in out, out)

# a run that is stopped half-way, and goes on
Model.hang = "Rename the function"
Model.asked.clear()
log = open(os.path.join(W, "out"), "w+")
p = subprocess.Popen(start + [SH, mac_sh, "--server", URL, "--tasks", "needle,rename,whereis", "--stall", "60", "--timeout", "120"],
                     env=env, stdout=log, stderr=subprocess.STDOUT, stdin=subprocess.DEVNULL, start_new_session=True)
until = time.time() + 120
while time.time() < until and p.poll() is None and not any("Rename the function" in json.dumps(r) for r in Model.asked):
    time.sleep(0.1)
results = os.path.join(repo, "arena/results")
f = [os.path.join(results, n) for n in (os.listdir(results) if os.path.isdir(results) else []) if n.endswith(".jsonl")]
rc, out = mac("--resume", "--server", URL)
check("a run that still runs is not gone on with", rc != 0 and "is still running" in out, out)
os.killpg(p.pid, signal.SIGINT)
try:
    p.wait(30)
except subprocess.TimeoutExpired:
    os.killpg(p.pid, signal.SIGKILL)
log.seek(0)
out = log.read()
rows = run.read_rows(f[0]) if f else []
check("Ctrl-C: the finished runs are kept, and how to go on is said", p.returncode == 130 and [(r["harness"], r["task"], r["success"]) for r in rows[1:]]
      == [("bawl", "needle", True), ("pi", "needle", True)] and "2 of 6 runs are done" in out and "arena/mac.sh --resume" in out, (p.returncode, rows, out))
time.sleep(0.3)
if not REAL_PI:
    wd = os.path.join(run.SANDBOX, rows[0]["ts"], "pi-rename-0.home/pi.pid") if rows else ""
    pid = int(open(wd).read()) if os.path.exists(wd) else 0
    left = macos.table().get(pid) if pid else None
    check("Ctrl-C ends the harness too", pid and (left is None or left.rss_kb == 0), (pid, left))
Model.hang = ""
with open(f[0], "a") as fh:
    fh.write('{"harness": "pi", "task": "ren')  # cut off as it was written
rc, out = mac("--resume", "--server", URL)
rows = run.read_rows(f[0])
ran = [(r["harness"], r["task"]) for r in rows[1:]]
check("--resume runs what is left, each once, in turns", rc == 0 and ran == [("bawl", "needle"), ("pi", "needle"), ("pi", "rename"), ("bawl", "rename"), ("bawl", "whereis"), ("pi", "whereis")], (rc, ran, out))
check("every task is solved, by bawl and by Pi", len(rows) == 7 and all(r["success"] for r in rows[1:]), (rows, out))
check("the rows have time, requests, tokens, memory and CPU", all(r["wall_s"] > 0 and r["turns"] == 2 and r["prompt_tokens"] > 0 and r["completion_tokens"] == 14
                                                                  and r["cached_tokens"] == 6 and r["cpu_s"] > 0 for r in rows[1:])
      and all(r["peak_main_kb"] > 0 for r in rows[1:] if r["harness"] == "bawl" or REAL_PI or not MAC), rows)
check("the run knows the server's window", rows[0]["ctx"] == 65536, rows[0])
runs_asked = [r for r in Model.asked if r.get("stream")]
check("both harnesses ask with the same effort and sampling", runs_asked and all((r.get("reasoning_effort"), r.get("temperature"), r.get("top_p"), r.get("top_k")) == ("medium", 1.0, 0.95, 64)
                                                                                 for r in runs_asked), [{k: v for k, v in r.items() if k not in ("messages", "tools")} for r in runs_asked[:4]])
def cap(r):
    return r.get("max_tokens") or r.get("max_completion_tokens")


check("both harnesses may write equally long replies", {cap(r) for r in runs_asked} == {32768}, [cap(r) for r in runs_asked])
check("the report: each run, the totals, and what so few tasks can show", "every run" in out and "bawl       solved 3 of 3" in out and "pi         solved 3 of 3" in out
      and "3 tasks, 1 time each: so few show only large differences" in out and "results: " + f[0] in out, out)
check("the report has the server's speed in every run", "write/s" in out, out)
check("no flags against another machine's baseline", "!" not in out.split("(medians; pass = rate)")[-1].split("pass rate (95%")[0], out)
if MAC:
    check("the report says how Pi was held and how memory was measured", "under sandbox-exec" in out and "libproc" in out, out)
if os.environ.get("ARENA_TEST_SHOW"):
    print(out)
rc, out = mac("--resume", "--server", URL)
check("a finished run is not gone on with", rc != 0 and "no unfinished run" in out, out)

# a harness that dies at its start says nothing about how it solves tasks: no win for the other one
dying = os.path.join(W, "dying")
os.makedirs(dying)
with open(os.path.join(dying, "pi"), "w") as fh:
    fh.write('#!/bin/sh\n[ "$1" != --version ] || { echo 1.11.0; exit 0; }\nkill -ABRT $$\n')
os.chmod(os.path.join(dying, "pi"), 0o755)
rc, out = mac("--server", URL, "--tasks", "needle", more={"PATH": dying + os.pathsep + env["PATH"]})
check("a harness that never got going is not scored, and the report warns", rc == 0 and "WARNING: no run of pi got going" in out and "nothing to score  infra 1" in out
      and "before its first request: logs/pi-needle-0.log" in out and "bawl 1 vs pi 0" not in out, (rc, out))

# a harness that hears nothing is stopped at its time limit, and the next one still runs
Model.hang = "retry_backoff_ms"
rc, out = mac("--server", URL, "--tasks", "needle", "--h", "pi", "--stall", "60", "--timeout", "4")
check("the time limit ends a run, and the report comes all the same", rc == 0 and "timeout" in out and "pi         solved 0 of 1" in out, (rc, out))

# the server has one slot: a run that was stopped must not cost the next one time
Model.hangs, Model.closed, Model.batch = 1, 0, 4
rc, out = mac("--server", URL, "--tasks", "needle", "--h", "pi bawl", "--stall", "60", "--timeout", "12")
new = max((os.path.join(results, n) for n in os.listdir(results) if n.endswith(".jsonl")), key=os.path.getmtime)
last = run.read_rows(new)[1:]
check("a stopped run's request is closed at the server", Model.closed == 1, Model.closed)
check("the next run starts once the server is free", rc == 0 and [(r["harness"], r["success"], r["timed_out"]) for r in last] == [("pi", False, True), ("bawl", True, False)]
      and last[1]["wall_s"] < 4 and "free again" in out, (last, out))
Model.hang, Model.hangs, Model.batch = "", -1, 0

# a server that wants the key of Omarchy's gateway, on a port of its own (arena/sweep.sh)
Model.key = "gateway-test-key"
at = os.path.join(W, "h/.local/state/omarchy/local-ai")
os.makedirs(at)
with open(os.path.join(at, "gateway.key"), "w") as fh:
    fh.write(Model.key + "\n")
Model.asked.clear()
r = subprocess.run(start + [sys.executable, os.path.join(repo, "arena/run.py"), "t2", "--h", "bawl pi", "--upstream", URL, "--tasks", "needle", "--stall", "60", "--repeat", "1"],
                   env=dict(env, HOME=os.path.join(W, "h")), capture_output=True, text=True, timeout=300, stdin=subprocess.DEVNULL)
check("the harnesses send the gateway's key to any port", r.returncode == 0 and r.stdout.count("PASS") == 2, r.stdout + r.stderr)
if not MAC:
    caps = {cap(q) for q in Model.asked}
    check("without --max-tokens each harness keeps its own cap", 8192 in caps and min(caps - {8192}, default=0) > 32768, caps)
Model.key = ""

stamps = {n[:-6] for n in os.listdir(os.path.join(repo, "arena/results")) if n.endswith(".jsonl")} if os.path.isdir(os.path.join(repo, "arena/results")) else ()
for r in stamps:
    shutil.rmtree(os.path.join(run.SANDBOX, r), ignore_errors=True)
shutil.rmtree(W, ignore_errors=True)
print(f"test_mac: {'all ok' if not fails else str(fails) + ' failed'}")
sys.exit(1 if fails else 0)
