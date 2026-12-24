#!/bin/sh
# Budget gate. Usage: tests/check.sh [path/to/bawl]
set -eu
B=${1:-blood-out/bawl}
fail() { echo "CHECK FAIL: $*"; exit 1; }
ok() { echo "ok  $*"; }

size=$(stat -c %s "$B")
# Size is reported, not gated: a small binary is the aim, and a feature that earns bytes
# must not fail the build. Startup and peak RSS stay gates.
echo "    size $size B (reported, not checked)"

file "$B" | grep -q 'statically linked' || fail "not static"
ok "static"
# Blood issue #2374: on Arch a build for musl can take the system's glibc and call it a success
! grep -aq 'GNU C Library' "$B" || fail "linked with glibc, not musl"
ok "musl"

# bawl ends on a fault with one line and exit 134, no stack trace: unwind tables would be dead bytes.
if command -v readelf >/dev/null; then
  ! readelf -lW "$B" | grep -q GNU_EH_FRAME || fail "unwind tables (PT_GNU_EH_FRAME) in a release binary"
  ok "no unwind tables"
else
  [ "${CI:-}" = true ] && fail "no readelf: the unwind-table check cannot run"
  echo "skip unwind tables (no readelf)"
fi

# Too little address space for what bawl reserves at start: the binary's own segments (read from the
# file) and 512 KB. The limit is set and bawl started by one process, with no shell between: bawl needs so
# little that a shell cannot start under the same limit.
out=$(python3 - "$B" <<'PY'
import resource, struct, subprocess, sys
b = open(sys.argv[1], "rb").read()
o, = struct.unpack_from("<Q", b, 32)
size, n = struct.unpack_from("<HH", b, 54)
t = 512 << 10
for i in range(n):
    q = o + i * size
    if struct.unpack_from("<I", b, q)[0] == 1:
        v, = struct.unpack_from("<Q", b, q + 16)
        m, = struct.unpack_from("<Q", b, q + 40)
        t += ((v + m + 65535) // 65536 - v // 65536) * 65536
def limit():
    resource.setrlimit(resource.RLIMIT_CORE, (0, 0))
    resource.setrlimit(resource.RLIMIT_AS, (t, t))
p = subprocess.run([sys.argv[1], "-p", "hi"], preexec_fn=limit, capture_output=True, stdin=subprocess.DEVNULL)
print(t >> 10, 128 - p.returncode if p.returncode < 0 else p.returncode, p.stderr.decode("utf-8", "replace").strip())
PY
)
case $out in
*" 134 bawl: panic: mmap") ok "out of memory: one line and exit 134" ;;
*) fail "out of memory: limit in KB, exit, stderr: $out (want 134, 'bawl: panic: mmap')" ;;
esac

idle=$("$B" --idle-rss)
echo "    idle RSS ${idle} KB (reported, not checked)"

if command -v hyperfine >/dev/null; then
  j=$(mktemp)
  hyperfine -N -w 20 -r 200 --export-json "$j" "$B --version" >/dev/null 2>&1
  ms=$(python3 -c 'import json,sys; r=json.load(open(sys.argv[1]))["results"][0]; print(round(r["summary"]["time_wall_clock"]["mean"]*1000 if "summary" in r else r["mean"]*1000,3))' "$j")
  python3 -c "import sys; sys.exit(0 if $ms <= 3 else 1)" || fail "startup ${ms} ms > 3 ms"
  ok "startup ${ms} ms"
  # The whole start but the network (--idle-rss: settings, sandbox, system prompt, skills), where
  # the version flag above stops before any of it. An empty HOME outside any repository, so the
  # figure is the binary's, not this machine's skills.
  e=$(mktemp -d)
  a=$(realpath "$B")
  (cd "$e" && HOME=$e hyperfine -N -w 20 -r 200 --export-json "$j" "$a --idle-rss" >/dev/null 2>&1)
  ms=$(python3 -c 'import json,sys; r=json.load(open(sys.argv[1]))["results"][0]; print(round(r["summary"]["time_wall_clock"]["mean"]*1000 if "summary" in r else r["mean"]*1000,3))' "$j")
  rm -rf "$e" "$j"
  python3 -c "import sys; sys.exit(0 if $ms <= 5 else 1)" || fail "full start ${ms} ms > 5 ms"
  ok "full start without the network ${ms} ms"
else
  [ "${CI:-}" = true ] && fail "no hyperfine: the startup budget cannot be checked"
  echo "skip startup (no hyperfine)"
fi

if [ -x tests/peak.sh ]; then
  peak=$(tests/peak.sh "$B")
  [ "$peak" -le 8192 ] || fail "peak RSS ${peak} KB > 8 MB"
  ok "peak RSS ${peak} KB (50-turn scripted session)"
fi
echo "CHECK PASS"
