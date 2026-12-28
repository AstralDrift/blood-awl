#!/usr/bin/env python3
"""Arena runner: same model, same tasks, different harnesses.

  arena/run.py t0                       # bawl only, no GPU: budgets + e2e (seconds)
  arena/run.py t1 [--h "bawl pi" | --h all] [--repeat 1]   # default bawl vs pi; all = + omp grok
  arena/run.py t2 [--h ...] [--repeat 2] [--timeout 300] [--tasks a,b]
  arena/run.py t3 [...]                 # real coding/build tasks, 600 s timeout
  arena/run.py t4 [...]                 # long-horizon tasks (server, big log, migration, wrong fix, rules)
  arena/run.py t5 [...]                 # 40-100 steps in a small window: 8 issues, 40-file API move, spec implementation
  arena/run.py t6 [...]                 # harness stress: twin blocks, small-window migration, buried failure, watchers, floods, homonyms
  arena/run.py t3 --upstream openrouter [--model deepseek/deepseek-v4.1-flash] [--provider P] [--budget 1.50]
  arena/run.py t4 --switch-after K --switch-to MODEL [--switch-upstream URL] [--switch-reasoning keep|drop]
  arena/run.py t2 --upstream http://127.0.0.1:8080 [--model ID] [--stall 900] [--detail]   # any OpenAI-compatible server here
  arena/run.py --resume [results.jsonl] # go on with a stopped run (default: the newest unfinished one)

--deadline M gives bawl BAWL_DEADLINE = the timeout less M seconds (M=10: 290 s of a 300 s timeout), so it is
told the time it has and writes its final report before the runner kills it. Off by default: an A/B of a
deadline runs the same tier with and without it.

--upstream URL: the server's first model unless --model names one, and the context window the server gives (its
model list, or llama.cpp's /props) unless ARENA_CTX is set. A server that wants a key gets ARENA_KEY. --stall N stops a
run that has had no data from the model for N seconds (default 300), and gives the harnesses the same patience.
--max-tokens N: the most tokens one reply may have, for bawl, Pi, omp and opencode alike (on a Mac 32768; elsewhere each
adapter's own: 8192 for Pi and omp, bawl's default for bawl).
--detail prints every run's time, requests and tokens and compares with no stored baseline; on a Mac it is always on.
On a Mac (arena/mac.sh checks one and starts this) a harness other than bawl runs under sandbox-exec: arena/macos.py.

--upstream openrouter reads the key from ~/.local/state/bawl-arena/openrouter.key (or
OPENROUTER_API_KEY). --budget (USD, default 1.50 there) stops starting new runs once the
proxy-recorded OpenRouter cost reaches it. Task workdirs live in /tmp/bawl-arena/<ts>/, outside the
repo and home, so no harness picks up an unrelated AGENTS.md.

A task is tasks/<name>/{prompt.txt, setup/, check.sh, solve.sh} plus an optional setup.sh
(run in the fresh workdir) and hidden tests next to check.sh ($TASK points at the task dir).

Every harness talks to the model through proxy.py. Results go to
arena/results/<ts>.jsonl (one row per harness x task x repeat), then report.py prints the table.

Switch mode (#116): --switch-after K sends the first K chat requests of each run to the
starting model and later ones to --switch-to, keeping the transcript. A task's optional
`switch` file (one integer: the turn) overrides K. --switch-upstream URL (and
--switch-key-file) send the later requests to another server, for a local-to-cloud pair.
--switch-reasoning keep|drop is passed to the proxy (default keep). The live A/B is #166.
"""
import glob
import json
import os
import resource
import shutil
import signal
import subprocess
import sys
import time
import urllib.request

import macos

ROOT = os.path.dirname(os.path.abspath(__file__))
MAC = macos.MAC
SANDBOX = "/private/tmp/bawl-arena" if MAC else "/tmp/bawl-arena"  # on a Mac /tmp is a link, and its sandbox wants real paths
OMARCHY = "http://127.0.0.1:12434"
OR_KEY = os.path.expanduser("~/.local/state/bawl-arena/openrouter.key")
OR_MODEL = "deepseek/deepseek-v4.1-flash"
REPO = os.path.dirname(ROOT)
PAGE = os.sysconf("SC_PAGE_SIZE")


def arg(name, default):
    a = sys.argv
    return a[a.index(name) + 1] if name in a else default


def tier_tasks(tier):
    for line in open(os.path.join(ROOT, "tiers.txt")):
        k, _, v = line.partition(":")
        if k.strip() == tier:
            return v.split()
    sys.exit(f"unknown tier {tier}")


def gateway_key():
    if os.environ.get("ARENA_KEY"):
        return os.environ["ARENA_KEY"]
    try:
        return open(os.path.expanduser("~/.local/state/omarchy/local-ai/gateway.key")).read().strip()
    except OSError:
        return ""


def ask(url, body=None, timeout=5):
    req = urllib.request.Request(url, json.dumps(body).encode() if body else None,
                                 {"Authorization": "Bearer " + gateway_key(), "Content-Type": "application/json"})
    # no proxy: the server is on this machine, and a Mac's network settings may name one
    with urllib.request.build_opener(urllib.request.ProxyHandler({})).open(req, timeout=timeout) as r:
        return json.load(r)


def first_model(upstream):
    try:
        return ask(upstream + "/v1/models")["data"][0]["id"]
    except Exception as e:  # noqa: BLE001 - any failure means "no model"
        hint = "Start a model in Omarchy Local AI first." if upstream == OMARCHY else "Start the model server, wait until it has loaded, and try again."
        sys.exit(f"ARENA: model server unreachable at {upstream} ({e}). {hint}")


def server_window(upstream, model):
    """The context window the server gives `model`, or 0 when it does not say."""
    def num(v):
        return v if isinstance(v, int) and not isinstance(v, bool) and v > 0 else 0
    try:
        ms = [m for m in ask(upstream + "/v1/models").get("data") or [] if isinstance(m, dict)]
        m = next((m for m in ms if m.get("id") == model), ms[0] if ms else {})
        n = num(m.get("max_model_len")) or num(m.get("context_length")) or num((m.get("meta") or {}).get("n_ctx"))
        if n:
            return n
    except (OSError, ValueError, AttributeError):
        pass
    try:  # llama.cpp before its model list had n_ctx
        d = ask(upstream + "/props")
        return num((d.get("default_generation_settings") or {}).get("n_ctx")) or num(d.get("n_ctx"))
    except (OSError, ValueError, AttributeError):
        return 0


def warm_up(upstream, model, timeout, after=False):
    """One short reply before the first run: the first request after a load pays for it, not a harness; and a server
    that cannot answer is found out here. After a run that was stopped at its limit: the server may still work on its
    last prompt, and the next run's clock starts once it is free."""
    t0 = time.time()
    try:
        ask(upstream + "/v1/chat/completions", {"model": model, "max_tokens": 16, "messages": [{"role": "user", "content": "Say ok."}]}, timeout)
    except Exception as e:  # noqa: BLE001
        sys.exit(f"ARENA: the model at {upstream} does not answer ({e})")
    if after:
        print(f"  the model server is free again ({time.time() - t0:.1f} s, in no run's time)", flush=True)
    else:
        print(f"  the model answers ({time.time() - t0:.1f} s for a first short reply)", flush=True)


def order(n_tasks, i, rep, harnesses):
    """The harnesses for task i of repeat rep, in the order they run: the one that goes first changes from task to
    task, so none always meets a cold model or cache, or a hot laptop."""
    # On a Mac it changes from repeat to repeat too; with an even number of tasks the older rule does not do that.
    k = (rep + i if MAC else rep * n_tasks + i) % len(harnesses)
    return harnesses[k:] + harnesses[:k]


def unfinished():
    """The newest results file that has fewer runs than it was started for."""
    folder = os.path.join(ROOT, "results")
    files = [os.path.join(folder, f) for f in (os.listdir(folder) if os.path.isdir(folder) else []) if f.endswith(".jsonl")]
    for f in sorted(files, key=os.path.getmtime, reverse=True):
        rows = read_rows(f)
        if rows and rows[0].get("argv") and len(rows) - 1 < rows[0].get("total", 0):
            return f
    sys.exit("ARENA: no unfinished run to go on with")


def running(outdir):
    """The runner that wrote this folder still works."""
    try:
        pid = open(os.path.join(outdir, "pid")).read().strip()
    except OSError:
        return False
    out = subprocess.run(["ps", "-p", pid, "-o", "command="], capture_output=True, text=True).stdout if pid.isdigit() else ""
    return "run.py" in out and pid != str(os.getpid())


def read_rows(path):
    """A results file's rows; a last line that was cut off as it was written is left out."""
    out = []
    for line in open(path):
        try:
            out.append(json.loads(line))
        except ValueError:
            break
    return out


def mac_command(cmd, h, wd, home, tdir, port, log=""):
    """cmd as it is started on a Mac. bawl has its own sandbox for commands, and macOS has no sandbox in a sandbox."""
    if h.startswith("bawl"):
        return cmd
    text = macos.profile(os.path.expanduser("~"), wd, home, port, others=SANDBOX,
                         hide=[os.path.join(ROOT, "tasks"), os.path.join(ROOT, "results")],
                         show=[os.path.join(tdir, "prompt.txt")], programs=macos.program_folders([h, "node"]))
    if log:  # its output goes there. node asks what kind of file that is, and aborts where it may not; reading it stays shut
        text += f"(allow file-read-metadata (literal {macos.quoted(os.path.realpath(log))}))\n"
    with open(wd + ".sb", "w") as f:  # to read what was allowed
        f.write(text)
    return [macos.SANDBOX_EXEC, "-p", text] + cmd


def mac_env(env, h):
    """The environment of a run on a Mac: no keys, and the temporary folder that bawl gives its commands, for all."""
    env = dict(macos.clean_env(env), TMPDIR="/private/tmp" if MAC else "/tmp")
    if h.startswith("bawl"):  # its sandbox empties the home folder: that has to be the real one, not the run's (adapters/bawl.sh)
        env["ARENA_HIDE_HOME"] = above_home()
    return env


def above_home():
    """The folder of all homes, /Users: with it for a home bawl shuts the real one, and finds no settings or skills."""
    return os.path.dirname(os.path.realpath(os.path.expanduser("~")))


def put_away(wd, outdir):
    """Moves a finished run's folders to the results, which no harness on a Mac can read: they hold its solution."""
    to = os.path.join(outdir, "work")
    os.makedirs(to, exist_ok=True)
    for p in (wd, wd + ".home", wd + ".sb"):
        if os.path.lexists(p):
            shutil.move(p, os.path.join(to, os.path.basename(p)))


def check_openrouter_model(model):
    try:
        with urllib.request.urlopen("https://openrouter.ai/api/v1/models", timeout=20) as r:
            ids = {m["id"] for m in json.load(r)["data"]}
    except Exception as e:  # noqa: BLE001
        sys.exit(f"ARENA: cannot reach OpenRouter ({e})")
    if model not in ids:
        sys.exit(f"ARENA: OpenRouter has no model {model}")


def version(h):
    bawl = [os.path.join(REPO, "blood-out/bawl"), "--version"]
    cmd = bawl if h.startswith("bawl") else [h, "--version"]
    try:
        out = subprocess.run(cmd, capture_output=True, text=True, timeout=20)
        return (out.stdout or out.stderr).strip().splitlines()[0][:80]
    except Exception:  # noqa: BLE001
        return "unknown"


def harness_pid(root):
    """The harness's process: root, or below it where sudo started it (sudo stays its parent). None: not there yet."""
    pid = root
    while True:
        try:
            with open(f"/proc/{pid}/comm") as f:
                comm = f.read().strip()
            if not (comm.endswith(".sh") or comm in ("sudo", "unshare", "setpriv", "env")):
                return pid
            if comm != "sudo":
                return None
            with open(f"/proc/{pid}/task/{pid}/children") as f:
                pid = int(f.read().split()[0])
        except (OSError, IndexError):
            return None


def tree_rss(root):
    """(total RSS of root and all descendants, RSS of root) in KB."""
    kids = {}
    for p in os.listdir("/proc"):
        if not p.isdigit():
            continue
        try:
            with open(f"/proc/{p}/stat") as f:
                s = f.read()
            ppid = int(s[s.rindex(")") + 2:].split()[1])
            kids.setdefault(ppid, []).append(int(p))
        except (OSError, ValueError):
            pass
    total, main, stack = 0, 0, [root]
    while stack:
        pid = stack.pop()
        try:
            with open(f"/proc/{pid}/statm") as f:
                kb = int(f.read().split()[1]) * PAGE // 1024
        except (OSError, ValueError, IndexError):
            kb = 0
        total += kb
        if pid == root:
            main = kb
        stack.extend(kids.get(pid, []))
    return total, main


def tool_env():
    """PATH with the zig that arena/mise.toml pins first, so tasks build outside the repo."""
    env = dict(os.environ)
    try:
        z = subprocess.run(["mise", "where", "zig"], cwd=ROOT, capture_output=True, text=True, timeout=20).stdout.strip()
        if z:
            env["PATH"] = z + os.pathsep + env["PATH"]
    except (OSError, subprocess.TimeoutExpired):
        pass
    env.setdefault("ARENA_CTX", "180224")
    return env


def spent(outdir):
    total = 0.0
    pdir = os.path.join(outdir, "proxy")
    for f in os.listdir(pdir) if os.path.isdir(pdir) else []:
        if f.endswith(".jsonl"):
            total += sum(json.loads(l).get("cost", 0) or 0 for l in open(os.path.join(pdir, f)))
    return total


def cpu_children():
    """CPU seconds of every process this runner has waited for, and of those that they waited for."""
    u = resource.getrusage(resource.RUSAGE_CHILDREN)
    return u.ru_utime + u.ru_stime


def kill_group(p):
    try:
        os.killpg(p.pid, signal.SIGKILL)
    except (ProcessLookupError, PermissionError):  # macOS says the second of a group that has only ended processes
        pass


def stop(p, tree):
    """Ends the harness, if it still runs, and what it left behind."""
    kill_group(p)  # stray children
    p.wait()
    if tree:
        tree.kill_left()


def watch(p, tree, t0, timeout, stall, outdir, rid):
    """Waits for the harness: (peak RSS of its tree, of itself, whether time ran out, whether it stalled)."""
    peak_tree = peak_main = 0
    timed_out = stalled = False
    while p.poll() is None:
        # skip samples taken before the adapter script has exec'd the harness
        if tree:
            t, m, comm = tree.look()
            wrapper = macos.is_wrapper(comm)
        else:
            pid = harness_pid(p.pid)
            wrapper = pid is None
            t, m = (0, 0) if wrapper else tree_rss(pid)
        if not wrapper:
            peak_tree, peak_main = max(peak_tree, t), max(peak_main, m)
        # stall watchdog: no first request in 120 s, or none for 300 s -> stop now, not at the timeout
        # activity = a finished request (.jsonl) or bytes streaming in (.active heartbeat from the proxy)
        acts = [os.path.getmtime(f) for f in (os.path.join(outdir, "proxy", rid + ".jsonl"),
                                               os.path.join(outdir, "proxy", rid + ".active")) if os.path.exists(f)]
        idle = time.time() - (max(acts) if acts else t0)
        if idle > (stall or (300 if acts else 120)):
            stalled = True
        if time.time() - t0 > timeout or stalled:
            timed_out = True
            kill_group(p)
            p.wait()
            break
        time.sleep(0.1 if tree else 0.02)  # reading every process costs more on a Mac
    return peak_tree, peak_main, timed_out, stalled


def run_one(h, task, rep, base, model, timeout, outdir, wd_root, env0, stall=0):
    rid = f"{h}-{task}-{rep}"
    wd = os.path.join(wd_root, rid)
    shutil.rmtree(wd, ignore_errors=True)
    tdir = os.path.join(ROOT, "tasks", task)
    shutil.copytree(os.path.join(tdir, "setup"), wd)
    env = dict(env0, SETUP=os.path.join(tdir, "setup"), TASK=tdir, ARENA_HOME=wd + ".home")
    shutil.rmtree(env["ARENA_HOME"], ignore_errors=True)
    for f in glob.glob(os.path.join(glob.escape(os.path.join(outdir, "proxy", rid)) + ".*")):
        os.remove(f)  # a run that was stopped half-way starts over (--resume)
    # The window the harness is told: the task's own (forces compaction), and/or ARENA_CTX when set
    # explicitly (the smaller wins), so a context-strategy A/B can make every task overflow.
    wins = [int(open(os.path.join(tdir, "ctx")).read().strip())] if os.path.exists(os.path.join(tdir, "ctx")) else []
    wins += [int(os.environ["ARENA_CTX"])] if os.environ.get("ARENA_CTX") else []
    if wins:
        env["ARENA_CTX"] = str(min(wins))
        os.makedirs(os.path.join(outdir, "proxy"), exist_ok=True)  # the proxy answers /v1/models with it for this run
        with open(os.path.join(outdir, "proxy", rid + ".ctx"), "w") as f:
            f.write(f"{model}\n{env['ARENA_CTX']}\n")
    sw_to = arg("--switch-to", "")
    sw_after = None
    if os.path.exists(os.path.join(tdir, "switch")):
        sw_after = int(open(os.path.join(tdir, "switch")).read().strip())
    elif "--switch-after" in sys.argv:
        sw_after = int(arg("--switch-after", "0"))
    if sw_after is not None and sw_to:
        os.makedirs(os.path.join(outdir, "proxy"), exist_ok=True)
        line = f"{sw_after} {sw_to}"
        if arg("--switch-upstream", ""):
            line += " " + arg("--switch-upstream", "")
        with open(os.path.join(outdir, "proxy", rid + ".switch"), "w") as f:
            f.write(line + "\n")
    if os.path.exists(os.path.join(tdir, "setup.sh")):
        subprocess.run(["sh", os.path.join(tdir, "setup.sh")], cwd=wd, env=env, check=True, capture_output=True)
    prompt = os.path.join(ROOT, "tasks", task, "prompt.txt")
    log = open(os.path.join(outdir, "logs", rid + ".log"), "w")
    t0 = time.time()
    # Host harnesses (pi, opencode, omp, grok, bawl) share the host network. Map GitHub and Hugging Face
    # to 127.0.0.1 for this process only. setup.sh and check.sh stay outside that map. The model proxy
    # stays on 127.0.0.1. A request to the raw IP is not stopped by a hosts-file map.
    # A Mac has no such map: there the sandbox of a harness other than bawl reaches the proxy only (mac_command).
    adapter = [os.path.join(ROOT, "adapters", h + ".sh"), wd, prompt, f"{base}/run/{rid}", model]
    if MAC:
        os.makedirs(env["ARENA_HOME"], mode=0o700)
        env = mac_env(env, h)
        cmd = mac_command(adapter, h, wd, env["ARENA_HOME"], tdir, base.rsplit(":", 1)[1], log.name)
    else:
        cmd = [os.path.join(ROOT, "harbor", "host-egress.sh")] + adapter
    p = subprocess.Popen(cmd, stdout=log, stderr=subprocess.STDOUT, stdin=subprocess.DEVNULL, start_new_session=True, env=env)
    tree = macos.Tree(p.pid) if MAC else None
    cpu0 = cpu_children()
    try:
        peak_tree, peak_main, timed_out, stalled = watch(p, tree, t0, timeout, stall, outdir, rid)
    except BaseException:  # Ctrl-C: the harness has a session of its own and would work on
        stop(p, tree)
        raise
    wall = time.time() - t0
    stop(p, tree)
    cpu = cpu_children() - cpu0
    judge = dict(cwd=wd, env=dict(env, HOME=env["ARENA_HOME"]) if MAC else env, capture_output=True)  # for what check.sh and probe.sh execute
    ok, why = False, "stalled (no model request)" if stalled else "timeout"
    if not timed_out:
        try:
            c = subprocess.run(macos.check_command(os.path.join(tdir, "check.sh"), wd, env["ARENA_HOME"], SANDBOX),
                               text=True, errors="replace", timeout=120, **judge)
            ok = c.returncode == 0
            why = "" if ok else ((c.stdout + c.stderr).strip().splitlines() or ["check failed"])[-1][:200]
        except subprocess.TimeoutExpired:
            why = "check timed out"
    probe = None  # a task's probe.sh checks one thing apart from the pass (recall: the exact detail was used)
    if os.path.exists(os.path.join(tdir, "probe.sh")):
        try:
            probe = subprocess.run(macos.check_command(os.path.join(tdir, "probe.sh"), wd, env["ARENA_HOME"], SANDBOX), timeout=60, **judge).returncode == 0
        except subprocess.TimeoutExpired:
            probe = False
    reqs = []
    pf = os.path.join(outdir, "proxy", rid + ".jsonl")
    if timed_out:  # the proxy records the reply the kill cut off once its write fails: wait for that line
        killed = time.time()
        while time.time() - killed < 5 and not (os.path.exists(pf) and os.path.getmtime(pf) >= killed - 0.5):
            time.sleep(0.1)
    if os.path.exists(pf):
        reqs = [json.loads(l) for l in open(pf)]
    model_s = sum(r["model_s"] for r in reqs)
    # a run that timed out inside one endless reply is the model running away, not the harness being slow
    if timed_out and not stalled and reqs and reqs[-1].get("cut") and reqs[-1].get("completion_tokens", 0) >= 8000:
        why = f"runaway: {reqs[-1]['completion_tokens']} tokens in one reply"
    if not ok and not reqs and p.returncode and not timed_out:
        why = f"ended with {p.returncode} before its first request: logs/{rid}.log"
    return {
        "harness": h, "task": task, "rep": rep, "success": ok, "probe": probe, "why": why, "timed_out": timed_out, "exit": p.returncode,
        "wall_s": round(wall, 2), "model_s": round(model_s, 2), "harness_s": round(wall - model_s, 2),
        "turns": len(reqs), "tool_calls": sum(r["tool_calls"] for r in reqs),
        "prompt_tokens": sum(r["prompt_tokens"] for r in reqs),
        "completion_tokens": sum(r["completion_tokens"] for r in reqs),
        "read_s": round(sum(r.get("ttfb_s") or 0 for r in reqs), 1),
        "write_s": round(sum(r.get("model_s", 0) - r["ttfb_s"] for r in reqs if r.get("ttfb_s") is not None), 1),
        "cached_tokens": sum(r["cached_tokens"] for r in reqs),
        "bytes_sent": sum(r["bytes_sent"] for r in reqs),
        "first_prompt_bytes": reqs[0]["bytes_sent"] if reqs else 0,
        "peak_tree_kb": peak_tree, "peak_main_kb": peak_main, "cpu_s": round(cpu, 2),
        "cost": round(sum(r.get("cost", 0) or 0 for r in reqs), 5), "retries": sum(r.get("retries", 0) for r in reqs),
        "providers": sorted({r["provider"] for r in reqs if r.get("provider")}),
        **switch_cols(reqs, t0, h),
    }


def switch_cols(reqs, t0, harness):
    """Before/after columns for a switch run: tools, prompt tokens, cache misses, refusals."""
    if not any(r.get("switched") for r in reqs) and "--switch-to" not in sys.argv:
        return {}
    cut = next((i for i, r in enumerate(reqs) if r.get("switched")), len(reqs))
    before, after = reqs[:cut], reqs[cut:]

    def n(rs, k):
        return sum(r.get(k, 0) or 0 for r in rs)

    def misses(rs):
        return sum(1 for r in rs if not r.get("cached_tokens"))

    out = {
        "switch_after": cut, "switch_to": arg("--switch-to", ""),
        "tools_before": n(before, "tool_calls"), "tools_after": n(after, "tool_calls"),
        "prompt_before": n(before, "prompt_tokens"), "prompt_after": n(after, "prompt_tokens"),
        "cache_miss_before": misses(before), "cache_miss_after": misses(after),
        "refused_before": 0, "refused_after": 0, "next_after_refuse": [],
    }
    if not str(harness).startswith("bawl"):
        return out
    # bawl adapter: XDG_STATE_HOME=$STATE/bawl with STATE=~/.local/state/bawl-arena
    sdir = os.path.expanduser("~/.local/state/bawl-arena/bawl/bawl/sessions")
    newest, mt = None, t0 - 1
    if os.path.isdir(sdir):
        for name in os.listdir(sdir):
            if not name.endswith(".jsonl"):
                continue
            p = os.path.join(sdir, name)
            m = os.path.getmtime(p)
            if m >= mt:
                newest, mt = p, m
    if not newest:
        return out
    req_n, pending_refuse = 0, False
    after_sw = False
    for line in open(newest):
        try:
            rec = json.loads(line)
        except ValueError:
            continue
        if rec.get("awl") == "request":
            req_n += 1
            after_sw = req_n > cut
        if rec.get("awl") == "tool":
            if rec.get("status") == "refused":
                out["refused_after" if after_sw else "refused_before"] += 1
                pending_refuse = True
            elif pending_refuse:
                out["next_after_refuse"].append(rec.get("tool") or "")
                pending_refuse = False
    return out


def main():
    resumed, rows = "", []
    if len(sys.argv) > 1 and sys.argv[1] == "--resume":
        resumed = os.path.abspath(sys.argv[2]) if len(sys.argv) > 2 else unfinished()
        rows = read_rows(resumed)
        if not rows or not rows[0].get("argv"):
            sys.exit(f"ARENA: {resumed} cannot be gone on with: it does not say how it was started")
        sys.argv = sys.argv[:1] + rows[0]["argv"]
        if rows[0].get("env_ctx"):
            os.environ["ARENA_CTX"] = rows[0]["env_ctx"]
    argv = sys.argv[1:]
    known = {"t0"} | {l.split(":")[0].strip() for l in open(os.path.join(ROOT, "tiers.txt")) if ":" in l}
    if len(sys.argv) < 2 or sys.argv[1] not in known:
        sys.exit(__doc__)
    tier = sys.argv[1]
    if tier == "t0":
        rc = subprocess.run("./dev check && ./dev e2e", shell=True, cwd=REPO).returncode
        sys.exit(rc)
    # Default: bawl vs pi, the closest rival (cheapest comparison). --h all for a full baseline per new tier.
    harnesses = arg("--h", "bawl pi").split()
    if harnesses == ["all"]:
        harnesses = "bawl pi omp grok".split()
    repeat = int(arg("--repeat", "1" if tier == "t1" else "2"))
    timeout = int(arg("--timeout", {"t5": "1200", "t6": "900", "t3": "600", "t4": "600"}.get(tier, "300")))
    tasks = arg("--tasks", "").split(",") if "--tasks" in sys.argv else tier_tasks(tier)
    for t in tasks:
        if not os.path.exists(os.path.join(ROOT, "tasks", t, "prompt.txt")):
            sys.exit(f"ARENA: no task {t!r} in arena/tasks")
    if MAC:
        short = set(tier_tasks("t1") + tier_tasks("t2"))
        if not set(tasks) <= short:
            sys.exit(f"ARENA: on a Mac only the tasks of t1 and t2 run ({' '.join(sorted(short))}): others need a network of their own or GNU tools")
        if not macos.under(os.path.realpath(ROOT), above_home()):
            sys.exit(f"ARENA: {REPO} is not in your home folder, so bawl could read the tasks' answers in it: move the clone there")
    upstream = arg("--upstream", OMARCHY)
    detail = MAC or "--detail" in sys.argv
    stall = int(arg("--stall", "0"))
    env0 = tool_env()
    deadline = arg("--deadline", "")  # margin in seconds: bawl's BAWL_DEADLINE is the timeout less it
    if deadline:
        env0["BAWL_DEADLINE"] = str(max(timeout - int(deadline), 1))
    pargs = []
    provider = arg("--provider", "")
    if upstream == "openrouter":
        key = OR_KEY if os.path.exists(OR_KEY) else ""
        if not key and not os.environ.get("OPENROUTER_API_KEY"):
            sys.exit(f"ARENA: no OpenRouter key. Save it to {OR_KEY} (chmod 600) or export OPENROUTER_API_KEY.")
        upstream = "https://openrouter.ai/api"
        model = arg("--model", OR_MODEL)
        check_openrouter_model(model)
        pargs = ["--model", model, "--ctx", env0["ARENA_CTX"]] + (["--key-file", key] if key else [])
        pargs += ["--provider", provider] if provider else []
        if "--keep-reasoning" in sys.argv:  # each harness sends its own reasoning setting
            pargs += ["--keep-reasoning-params"]
        budget = float(arg("--budget", "1.50"))
    else:
        upstream = upstream.rstrip("/")
        upstream = upstream[:-3] if upstream.endswith("/v1") else upstream
        model = arg("--model", None) or first_model(upstream)
        if upstream != OMARCHY:
            env0["ARENA_KEY"] = gateway_key() or "local"  # a server that Local AI started wants its key on any port (sweep.sh)
            if not os.environ.get("ARENA_CTX"):
                window = server_window(upstream, model)
                if window:
                    env0["ARENA_CTX"] = str(window)
                else:
                    print(f"ARENA: the server does not say its context window; {env0['ARENA_CTX']} is assumed (ARENA_CTX=N sets it)", file=sys.stderr)
        budget = float(arg("--budget", "0"))
    max_tokens = int(arg("--max-tokens", "32768" if MAC else "0"))
    if max_tokens:
        env0["ARENA_MAX_TOKENS"] = str(max_tokens)
    own_server = detail and upstream.startswith("http://")
    if own_server:
        pargs += ["--follow-harness"]
    if stall:  # the proxy and the harnesses wait as long as this runner does
        pargs += ["--idle", str(max(stall, 900))]
        env0["ARENA_STALL"] = str(stall)
    # --reasoning LEVEL: the proxy sets reasoning_effort=LEVEL on every chat request, so every harness runs at the
    # same effort (and a value the server rejects, e.g. Hermes's "none" on tqLLM, never reaches it)
    reasoning = arg("--reasoning", "")
    pargs += ["--reasoning", reasoning] if reasoning else []
    sets = arg("--set", "")  # k=v,k=v: the same request fields (sampling) on every request, every harness
    pargs += ["--set", sets] if sets else []
    if "--switch-to" in sys.argv:
        pargs += ["--switch-to", arg("--switch-to", "")]
        if "--switch-after" in sys.argv:
            pargs += ["--switch-after", arg("--switch-after", "0")]
        if arg("--switch-upstream", ""):
            pargs += ["--switch-upstream", arg("--switch-upstream", "")]
        if arg("--switch-key-file", ""):
            pargs += ["--switch-key-file", arg("--switch-key-file", "")]
        sr = arg("--switch-reasoning", os.environ.get("BAWL_SWITCH_REASONING", "keep"))
        if sr not in ("keep", "drop"):
            sys.exit("ARENA: --switch-reasoning must be keep or drop")
        pargs += ["--switch-reasoning", sr]
        if sr == "drop":
            env0["BAWL_SWITCH_REASONING"] = "drop"

    ts = time.strftime("%Y%m%d-%H%M%S") + f"-{os.getpid()}-{int(time.time() * 1000) % 1000:03d}"
    versions = {h: version(h) for h in harnesses}
    if resumed:
        was = rows[0]
        for what, a, b in (("model", was["model"], model), ("context window", was["ctx"], int(env0["ARENA_CTX"])), ("versions", was["versions"], versions)):
            if a != b:
                sys.exit(f"ARENA: {resumed} was started with another {what} ({a}, now {b}): one table cannot hold both. Start a new run.")
        ts = was["ts"]
        if running(resumed[:-6]):
            sys.exit(f"ARENA: {resumed} is still running")
    outdir = resumed[:-6] if resumed else os.path.join(ROOT, "results", ts)
    os.makedirs(os.path.join(outdir, "logs"), exist_ok=bool(resumed))
    os.chmod(outdir, 0o700)
    with open(os.path.join(outdir, "pid"), "w") as f:
        f.write(str(os.getpid()))
    wd_root = os.path.join(SANDBOX, ts)
    os.makedirs(wd_root, mode=0o700, exist_ok=True)
    os.chmod(wd_root, 0o700)

    def interrupt(*_):
        raise KeyboardInterrupt
    for sig in (signal.SIGTERM, signal.SIGHUP):  # a closed terminal is a Ctrl-C too; nohup stays nohup
        if signal.getsignal(sig) != signal.SIG_IGN:
            signal.signal(sig, interrupt)
    proxy = subprocess.Popen([sys.executable, os.path.join(ROOT, "proxy.py"), "--upstream", upstream,
                              "--out", os.path.join(outdir, "proxy")] + pargs, stdout=subprocess.PIPE)
    base = f"http://127.0.0.1:{proxy.stdout.readline().decode().strip()}"
    results = resumed or os.path.join(ROOT, "results", ts + ".jsonl")
    meta = {"meta": True, "tier": tier, "model": model, "ts": ts, "upstream": upstream, "provider": provider,
            "ctx": int(env0["ARENA_CTX"]), "budget": budget, "keep_reasoning": "--keep-reasoning" in sys.argv,
            "reasoning": reasoning, "set": sets, "deadline": env0.get("BAWL_DEADLINE", ""), "recipe": arg("--recipe", ""),
            "bawl_reasoning": os.environ.get("BAWL_REASONING", ""), "total": repeat * len(tasks) * len(harnesses), "versions": versions, "argv": argv, "env_ctx": os.environ.get("ARENA_CTX", ""),
            "detail": detail, "timeout": timeout, "stall": stall, "max_tokens": max_tokens, "repeat": repeat, "tasks": tasks, "os": sys.platform, "memory_by": macos.HOW if MAC else "/proc",
            "switch_after": arg("--switch-after", ""), "switch_to": arg("--switch-to", ""),
            "switch_upstream": arg("--switch-upstream", ""),
            "switch_reasoning": arg("--switch-reasoning", os.environ.get("BAWL_SWITCH_REASONING", "keep")) if "--switch-to" in sys.argv else ""}
    with open(results + ".new", "w") as f:  # a resumed run: the same rows, without a line that was cut off
        for r in rows or [meta]:
            f.write(json.dumps(r) + "\n")
    os.replace(results + ".new", results)
    done = {(r["harness"], r["task"], r["rep"]) for r in rows[1:]}
    print(f"arena {tier}: {len(tasks)} tasks x {len(harnesses)} harnesses x {repeat} on {model}")
    for k, v in meta["versions"].items():
        print(f"  {k}: {v}")
    if resumed:
        print(f"  going on with {os.path.basename(results)}: {len(done)} of {meta['total']} runs are done")
    stopped = interrupted = False
    try:
        left = meta["total"] - len(done)
        if own_server and left:
            warm_up(upstream, model, stall or 300)
        for rep in range(repeat):
            for i, task in enumerate(tasks):
                for h in order(len(tasks), i, rep, harnesses):
                    if (h, task, rep) in done:
                        continue
                    if budget and spent(outdir) >= budget:
                        stopped = True
                        break
                    r = run_one(h, task, rep, base, model, timeout, outdir, wd_root, env0, stall)
                    with open(results, "a") as f:
                        f.write(json.dumps(r) + "\n")
                    print(f"  {'PASS' if r['success'] else 'fail'}  {h:5} {task:12} {r['wall_s']:6.1f}s  "
                          f"turns {r['turns']:2}  prompt {r['prompt_tokens']:7}  tree {r['peak_tree_kb'] / 1024:6.1f} MB"
                          + (f"  ({r['why']})" if r["why"] else ""),
                          flush=True)
                    left -= 1
                    if MAC:
                        put_away(os.path.join(wd_root, f"{h}-{task}-{rep}"), outdir)
                    if own_server and r["timed_out"] and left:
                        warm_up(upstream, model, stall or 900, after=True)
                if stopped:
                    break
            if stopped:
                break
    except KeyboardInterrupt:
        interrupted = True
    finally:
        proxy.kill()
    if interrupted:
        n = len(read_rows(results)) - 1
        print(f"\nstopped: {n} of {meta['total']} runs are done and kept in {results}\ngo on with: arena/run.py --resume {results}")
        sys.exit(130)
    if budget:
        print(f"spent ${spent(outdir):.3f} of ${budget:.2f} budget" + ("  (STOPPED: budget reached)" if stopped else ""))
    subprocess.run([sys.executable, os.path.join(ROOT, "report.py"), results])
    if detail:
        print(f"\nresults: {results}\nlogs, requests and tokens of each run: {outdir}\nthe work folders: {os.path.join(outdir, 'work') if MAC else wd_root}")


if __name__ == "__main__":
    main()
