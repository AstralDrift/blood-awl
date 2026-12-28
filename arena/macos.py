#!/usr/bin/env python3
"""What arena/run.py needs on a Mac, where there is no /proc, no mount namespace and no bubblewrap.

- Processes: table() reads every process with macOS's libproc (ctypes), or with `ps` where that does not
  load. Memory is the resident size, as `ps` shows it; Linux reads the same from /proc/PID/statm.
- profile(): the sandbox-exec profile for a harness that has no sandbox of its own (Pi), and for the check of a run,
  which executes what the model wrote. `macos.py check TASK WORKDIR` runs a task's check under it (verify_tasks.sh).
- clean_env(): the environment without the user's keys and tokens.

Python 3.9, which is what macOS brings. Tested by arena/test_mac.py, on Linux too.
"""
import collections
import ctypes
import os
import re
import shutil
import signal
import subprocess
import sys

MAC = sys.platform == "darwin"
SANDBOX_EXEC = "/usr/bin/sandbox-exec"
Proc = collections.namedtuple("Proc", "ppid rss_kb start comm")

# --- processes ---


class BsdInfo(ctypes.Structure):  # struct proc_bsdinfo, <sys/proc_info.h>
    _fields_ = [(n, ctypes.c_uint32) for n in ("flags", "status", "xstatus", "pid", "ppid", "uid", "gid", "ruid", "rgid",
                                               "svuid", "svgid", "rfu")]
    _fields_ += [("comm", ctypes.c_char * 16), ("name", ctypes.c_char * 32)]
    _fields_ += [(n, ctypes.c_uint32) for n in ("nfiles", "pgid", "pjobc", "tdev", "tpgid")]
    _fields_ += [("nice", ctypes.c_int32), ("start_s", ctypes.c_uint64), ("start_us", ctypes.c_uint64)]


class TaskInfo(ctypes.Structure):  # struct proc_taskinfo
    _fields_ = [(n, ctypes.c_uint64) for n in ("virtual", "resident", "user", "system", "threads_user", "threads_system")]
    _fields_ += [("counts", ctypes.c_int32 * 12)]


PROC_PIDTBSDINFO, PROC_PIDTASKINFO = 3, 4
_lib = None
if MAC:
    try:
        _lib = ctypes.CDLL("/usr/lib/libproc.dylib", use_errno=True)
        _lib.proc_pidinfo.argtypes = [ctypes.c_int, ctypes.c_int, ctypes.c_uint64, ctypes.c_void_p, ctypes.c_int]
        _lib.proc_listallpids.argtypes = [ctypes.c_void_p, ctypes.c_int]
    except (OSError, AttributeError):
        _lib = None
HOW = "libproc" if _lib else "ps"


def _info(pid, flavor, kind):
    v = kind()
    n = _lib.proc_pidinfo(pid, flavor, 0, ctypes.byref(v), ctypes.sizeof(v))
    return v if n == ctypes.sizeof(v) else None


def libproc_table():
    room = _lib.proc_listallpids(None, 0) + 64
    pids = (ctypes.c_int * room)()
    n = _lib.proc_listallpids(pids, ctypes.sizeof(pids))
    out = {}
    for pid in pids[:max(n, 0)]:
        b = _info(pid, PROC_PIDTBSDINFO, BsdInfo)
        if not b:
            continue  # gone, or another user's
        t = _info(pid, PROC_PIDTASKINFO, TaskInfo)
        out[pid] = Proc(b.ppid, t.resident // 1024 if t else 0, (b.start_s, b.start_us), (b.name or b.comm).decode("utf-8", "replace"))
    return out


def ps_table():
    env = dict(os.environ, LC_ALL="C")
    text = subprocess.run(["ps", "-A", "-o", "pid=", "-o", "ppid=", "-o", "rss=", "-o", "lstart=", "-o", "comm="],
                          capture_output=True, text=True, errors="replace", env=env).stdout
    out = {}
    for line in text.splitlines():
        f = line.split(None, 8)  # lstart is five words: Mon Dec 28 10:00:00 2026
        if len(f) >= 8 and f[0].isdigit():
            out[int(f[0])] = Proc(int(f[1]), int(f[2]), " ".join(f[3:8]), os.path.basename(f[8]) if len(f) > 8 else "")
    return out


def table():
    """{pid: Proc} of the processes that can be read."""
    return libproc_table() if _lib else ps_table()


def below(procs, roots):
    """The pids of `roots` and everything they started, as far as the chain of parents still shows it."""
    kids = {}
    for pid, p in procs.items():
        kids.setdefault(p.ppid, []).append(pid)
    out, stack = set(), [r for r in roots if r in procs]
    while stack:
        pid = stack.pop()
        if pid not in out:
            out.add(pid)
            stack.extend(kids.get(pid, []))
    return out


class Tree:
    """The processes of one run. A command that left its process group outlives the kill of that group, and on a
    Mac nothing else ends it, so every process seen is remembered (with its start, as pids are used again)."""

    def __init__(self, root):
        self.root = root
        self.seen = {}

    def look(self):
        """(RSS of the root and all below it in KB, RSS of the root in KB, the root's name)"""
        procs = table()
        mine = below(procs, [self.root])
        alive = [p for p, start in self.seen.items() if p in procs and procs[p].start == start]
        for p in mine | below(procs, alive):
            self.seen[p] = procs[p].start
        root = procs.get(self.root)
        return sum(procs[p].rss_kb for p in mine), root.rss_kb if root else 0, root.comm if root else ""

    def kill_left(self):
        """Ends what is left of the run; says how many processes that was."""
        self.look()
        procs, n = table(), 0
        for p, start in self.seen.items():
            if p not in (self.root, os.getpid()) and p in procs and procs[p].start == start:
                try:
                    os.kill(p, signal.SIGKILL)
                    n += 1
                except (ProcessLookupError, PermissionError):
                    pass
        return n


def is_wrapper(comm):
    """The process is still the sandbox starter or the adapter script, not the harness it becomes."""
    return comm.endswith(".sh") or comm in ("", "sandbox-exec", "sh", "bash", "env")


# --- the sandbox for a harness without one ---

# Under the home folder: keys, logins, mail, browsers, other agents' state.
SECRETS = [".ssh", ".aws", ".gnupg", ".azure", ".kube", ".docker", ".netrc", ".npmrc", ".pypirc", ".git-credentials", ".password-store",
           ".config/gh", ".config/hub", ".config/gcloud", ".config/op", ".config/git/credentials", ".config/bawl", ".config/opencode",
           ".cache/huggingface/token", ".local/state/omarchy", ".local/state/bawl", ".local/share/opencode",
           ".pi", ".claude", ".claude.json", ".codex", ".gemini", ".zsh_history", ".bash_history",
           "Library/Keychains", "Library/Cookies", "Library/Mail", "Library/Messages", "Library/Safari", "Library/Accounts",
           "Library/Containers", "Library/Group Containers", "Library/Application Support"]

# The same ground rules as bawl's own profile for commands (src/sandbox_mac.blood): no starting or driving of other
# programs, no keychain service, no terminals but its own.
START = """(version 1)
(deny default)
(allow process-exec*)
(allow process-fork)
(allow process-info* (target same-sandbox))
(allow signal (target same-sandbox))
(allow sysctl-read)
(deny sysctl-read (sysctl-name-prefix "kern.procargs"))
(allow ipc-posix-sem*)
(allow ipc-posix-shm-read* (ipc-posix-name "apple.shm.notification_center"))
(allow ipc-posix-shm* (ipc-posix-name-regex #"^/?(psm_|mp-)"))
(allow mach-lookup
  (global-name "com.apple.system.opendirectoryd.libinfo")
  (global-name "com.apple.system.opendirectoryd.membership")
  (global-name "com.apple.system.notification_center")
  (global-name "com.apple.system.logger")
  (global-name "com.apple.logd")
  (global-name "com.apple.bsd.dirhelper"))
(allow pseudo-tty)
(allow file-read* (subpath "/"))
(deny file-read* file-write* file-ioctl (regex #"^/dev/"))
(allow file-read* file-write-data file-ioctl
  (literal "/dev/null") (literal "/dev/zero") (literal "/dev/ptmx") (subpath "/dev/fd")
  (literal "/dev/stdin") (literal "/dev/stdout") (literal "/dev/stderr") (literal "/dev/dtracehelper"))
(allow file-read* (literal "/dev") (literal "/dev/random") (literal "/dev/urandom"))
(allow file-read* file-write* file-ioctl (require-all (regex #"^/dev/ttys[0-9]+$") (extension "com.apple.sandbox.pty")))
"""


def quoted(path):
    return '"' + path.replace("\\", "\\\\").replace('"', '\\"') + '"'


def under(path, folder):
    return path == folder or path.startswith(folder.rstrip("/") + "/")


def user_temp():
    """The user's own temporary folder on a Mac, /private/var/folders/xx/yyyy/T, or "". mktemp and Apple's compiler
    tools ask the system for it, whatever TMPDIR says. Python's os.confstr has no name for it; getconf has."""
    try:
        out = subprocess.run(["getconf", "DARWIN_USER_TEMP_DIR"], capture_output=True, text=True, timeout=10).stdout.strip()
    except (OSError, subprocess.TimeoutExpired):
        return ""
    return os.path.realpath(out) if out.startswith("/") else ""


def temp_folders():
    if not MAC:
        return ["/tmp", "/var/tmp"]
    return [t for t in dict.fromkeys(["/private/tmp", "/private/var/tmp", user_temp()]) if t]


def program_folders(names):
    """Where the programs `names` are installed, as they are named in PATH and as they really are: some version
    managers keep them in a folder that is hidden (fnm: ~/Library/Application Support)."""
    out = []
    for n in names:
        at = shutil.which(n)
        if not at:
            continue
        real = os.path.realpath(at)
        cut = real.rfind("/node_modules/")
        out += [os.path.dirname(at), os.path.realpath(os.path.dirname(at))]
        out.append(real[:cut] + "/node_modules" if cut >= 0 else os.path.dirname(real))
    return list(dict.fromkeys(out))


def profile(home, workdir, state, port=0, others="", hide=(), show=(), programs=(), temps=None):
    """The profile's text. The last rule that fits decides, among those that name the operation
    itself; only without one do those for the wider operation count. So what "deny file-read-data" shut is opened by name.

    home: the user's; its SECRETS cannot be read. workdir, state: the run's own folders, which it may write, as it may
    the temporary folders. others: the folder of all runs, shut but for those two. hide: more to hide (the tasks'
    answers, the results), show: files and folders in there that stay readable. port: the model proxy on this machine,
    the only place the network leads to; 0: no network."""
    home, workdir, state = (os.path.realpath(p) for p in (home, workdir, state))
    out = [START]

    def rule(what, how, path):
        out.append(f"({what} ({how} {quoted(path)}))\n")

    for t in temp_folders() if temps is None else temps:
        rule("allow file-write*", "subpath", t)
    hidden = []
    for s in SECRETS:
        p = os.path.join(home, s)
        hidden += [p, os.path.realpath(p)]
    hidden = [p for p in dict.fromkeys(hidden) if not under(home, p)]
    for p in hidden + [os.path.realpath(p) for p in hide]:
        rule("deny file-read* file-write*", "subpath", p)
    for p in programs:
        if any(under(p, h) for h in hidden):
            rule("allow file-read*", "subpath", p)
            while p != "/":
                p = os.path.dirname(p)
                rule("allow file-read-metadata", "literal", p)
    for p in show:
        rule("allow file-read*", "subpath" if os.path.isdir(p) else "literal", os.path.realpath(p))
    if others:
        rule("deny file-read-data file-write*", "subpath", os.path.realpath(others))
    for p in (workdir, state):
        rule("allow file-read* file-read-data file-write*", "subpath", p)
    out.append("(deny file-write-setugid)\n")
    if port:
        out.append("(allow system-socket)\n")
        out.append(f'(allow network-outbound (remote ip "localhost:{int(port)}"))\n')
    return "".join(out)


def clean_env(env):
    """env for a harness: without what looks like a key, a token or a password, and without the ssh agent."""
    secret = re.compile(r"(^|_)(API_?KEY|KEY|TOKEN|SECRET|PASSWORD|PASSWD|CREDENTIALS?|PAT)(_|$)|^SSH_AUTH_SOCK$|^AWS_|^GOOGLE_APPLICATION", re.I)
    out = {k: v for k, v in env.items() if k == "ARENA_KEY" or not secret.search(k)}
    out["NO_PROXY"] = out["no_proxy"] = "127.0.0.1,localhost"  # the model proxy is here, whatever proxy the user has
    out["PI_OFFLINE"] = "1"  # its start-up requests cannot get out of the sandbox
    return out


def check_command(script, workdir, state, runs):
    """The command for a task's check.sh or probe.sh. It executes files that the model wrote, so on a Mac it gets a
    profile too: no network, nothing written but in the run's folders and the temporary ones, no keys to read."""
    if not MAC:
        return ["sh", script]
    here = os.path.dirname(os.path.abspath(__file__))
    text = profile(os.path.expanduser("~"), workdir, state, others=runs, hide=[os.path.join(here, "tasks"), os.path.join(here, "results")],
                   show=[os.path.dirname(script)], programs=program_folders(["python3", "cc"]))
    return [SANDBOX_EXEC, "-p", text, "/bin/sh", script]


if __name__ == "__main__":
    if len(sys.argv) != 4 or sys.argv[1] != "check":
        sys.exit("usage: macos.py check TASK_FOLDER WORKDIR")
    task_dir, work_dir = (os.path.abspath(p) for p in sys.argv[2:])
    sys.exit(subprocess.run(check_command(os.path.join(task_dir, "check.sh"), work_dir, work_dir, os.path.dirname(work_dir)), cwd=work_dir,
                            env=dict(clean_env(os.environ), HOME=work_dir, TMPDIR="/private/tmp" if MAC else "/tmp")).returncode)
