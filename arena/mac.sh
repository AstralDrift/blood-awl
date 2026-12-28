#!/bin/bash
# bawl against Pi on this Mac, with a model that llama.cpp serves here. One command:
#
#   arena/mac.sh                      check everything, run the ten t2 tasks with both, print the report
#   arena/mac.sh --check              only the checks
#   arena/mac.sh --tasks needle,rename   a first short try
#   arena/mac.sh --resume             go on with a run that was stopped (Ctrl-C, a closed terminal)
#   arena/mac.sh --download-model     first fetch the model file (13.4 GB); no other option downloads anything
#
#   --repeat N        each task N times (1)          --timeout SECONDS   the time limit of one run (3600)
#   --server URL      the model server (http://127.0.0.1:8080)   --model ID   its model (the first it lists)
#   --reasoning L     low, medium, high (medium)     --stall SECONDS     no data from the model for so long: stop (1800)
#   --h "bawl pi"     the harnesses
#
# It installs nothing and starts or stops no server: it says what is missing and the command for it.
# docs/benchmarks.md, "On a Mac". Written for macOS's own bash 3.2.
set -u
cd "$(dirname "$0")/.." || exit 2

PI_PACKAGE=@earendil-works/pi-coding-agent PI_VERSION=1.11.0
REPO_HF=ISTA-DASLab/Muse-Glimmer-1.5-30B-GSQ-RCO-GGUF
FILE=Muse-Glimmer-1.5-30B-GSQ-RCO-IQ3_S.gguf
FILE_BYTES=13442362880
FILE_SHA=646f88d3fc5837a5d1c2a5e698c26669c800ca3a693ad069301708849ea984a5
MODELS=${ARENA_MODELS:-$HOME/.local/share/bawl-arena}
CTX=65536

check='' resume='' download='' tasks='' repeat=1 timeout=3600 stall=1800 server=http://127.0.0.1:8080 model='' reasoning=medium harnesses="bawl pi"
usage() { sed -n '/^#!/d; /^#/!q; s/^# \{0,1\}//p' "$0"; }
while [ $# -gt 0 ]; do
  case $1 in
  --check) check=1 ;;
  --resume) resume=1 ;;
  --download-model) download=1 ;;
  -h | --help) usage; exit 0 ;;
  --tasks | --repeat | --timeout | --stall | --server | --model | --reasoning | --h)
    [ $# -gt 1 ] || { echo "mac.sh: $1 needs a value" >&2; exit 2; }
    case $1 in
    --tasks) tasks=$2 ;; --repeat) repeat=$2 ;; --timeout) timeout=$2 ;; --stall) stall=$2 ;;
    --server) server=${2%/} server=${server%/v1} ;; --model) model=$2 ;; --reasoning) reasoning=$2 ;; --h) harnesses=$2 ;;
    esac
    shift ;;
  *) echo "mac.sh: unknown option $1 (arena/mac.sh --help)" >&2; exit 2 ;;
  esac
  shift
done
for n in "$repeat" "$timeout" "$stall"; do
  case $n in '' | *[!0-9]* | 0*) echo "mac.sh: --repeat, --timeout and --stall take a number over 0, not '$n'" >&2; exit 2 ;; esac
done

missing=0
ok() { echo "ok       $1"; }
note() { echo "note     $1"; }
need() { # need WHAT COMMAND: something is missing; COMMAND gets it
  echo "MISSING  $1"
  [ -z "${2:-}" ] || echo "         $2"
  missing=$((missing + 1))
}
have() { command -v "$1" >/dev/null 2>&1; }
gb() { awk -v b="$1" 'BEGIN { printf "%.1f", b / 1e9 }'; }
at_least() { # at_least HAVE WANT: versions, by their numbers
  awk -v a="$1" -v b="$2" 'BEGIN { split(a, x, "."); split(b, y, "."); for (i = 1; i <= 3; i++) { if (x[i] + 0 > y[i] + 0) exit 0; if (x[i] + 0 < y[i] + 0) exit 1 } exit 0 }'
}

# --- this Mac ---
[ "$(uname -s)" = Darwin ] || { echo "mac.sh: this is not a Mac. On Linux: arena/run.py t2 --upstream URL --detail --max-tokens 32768 (docs/benchmarks.md)" >&2; exit 2; }
if [ "$(sysctl -n hw.optional.arm64 2>/dev/null)" != 1 ]; then
  echo "mac.sh: this Mac has no M-series chip; bawl is built for those only" >&2
  exit 2
fi
memory=$(sysctl -n hw.memsize)
os=$(sw_vers -productVersion)
ok "$(sysctl -n machdep.cpu.brand_string), $((memory / 1073741824)) GB, macOS $os"
at_least "$os" 15 || note "bawl is built and tested on macOS 15; this is older"
if pmset -g batt 2>/dev/null | grep -q "Battery Power"; then note "on battery: plug it in, a run takes hours and the chip is slower without"; fi

# --- programs ---
# /usr/bin/python3, cc and git are only doors to Apple's command line tools: without those they open a window.
if xcode-select -p >/dev/null 2>&1; then
  for p in python3 cc git; do
    if have $p; then ok "$p: $($p --version 2>&1 | sed -n 1p)"; else need "$p" "xcode-select --install"; fi
  done
else
  need "Apple's command line tools (python3, a C compiler, git)" "xcode-select --install"
fi
have brew || note "no Homebrew: the brew commands below need it (https://brew.sh)"
have jq || need "jq" "brew install jq"
have curl || need "curl" "brew install curl"
if have node; then
  v=$(node --version) v=${v#v}
  if at_least "$v" 22.19.0; then ok "node $v"; else need "node 22.19 or later (this is $v)" "brew install node"; fi
else
  need "node (Pi runs on it, and it brings npm)" "brew install node"
fi
case " $harnesses " in *" pi "*)
  if have pi; then
    v=$(pi --version 2>/dev/null | sed -n 1p)
    if [ "$v" = $PI_VERSION ]; then ok "Pi $v"; else note "Pi is ${v:-of an unknown version}, not $PI_VERSION; for that one: npm install -g $PI_PACKAGE@$PI_VERSION"; fi
  else
    need "Pi" "npm install -g $PI_PACKAGE@$PI_VERSION"
  fi
  [ -x /usr/bin/sandbox-exec ] || [ -n "${ARENA_MAC_TEST:-}" ] || need "/usr/bin/sandbox-exec, which holds Pi in its folder; it is a part of macOS"
  ;;
esac

# --- bawl ---
PATH=$PATH:$HOME/.blood/bin
pin=$(sed -n 's/^ *toolchain: "\(.*\)"$/\1/p' package.blood)
[ ! -x "$HOME/.blood/toolchains/v$pin/blood" ] || export BLOOD_TOOLCHAIN="$pin" PATH="$HOME/.blood/toolchains/v$pin:$PATH" # beside another default
have_blood=$(blood --version 2>/dev/null | awk '{ print $2; exit }')
if [ -x blood-out/bawl ]; then
  ok "$(blood-out/bawl --version 2>&1 | sed -n 1p) (blood-out/bawl; remove it to have it built anew)"
elif [ "$have_blood" = "$pin" ]; then
  if [ -n "$check" ]; then
    note "bawl is not built; arena/mac.sh does it before the run"
  elif xcode-select -p >/dev/null 2>&1; then
    echo "         building bawl ..."
    if scripts/build.sh --gen && mkdir -p blood-out && blood build -o blood-out/bawl; then ok "$(blood-out/bawl --version 2>&1 | sed -n 1p)"; else need "a build of bawl: see above"; fi
  fi
else
  need "Blood $pin, the compiler for bawl${have_blood:+ (your $have_blood stays the default)}" "curl -fsSL https://raw.githubusercontent.com/anomalyco/blood/v$pin/tools/install/install.sh | sh -s -- --version $pin${have_blood:+ --no-default}"
fi

# --- the model file ---
file=$MODELS/$FILE
size=0
[ ! -f "$file" ] || size=$(wc -c <"$file" | tr -d ' ')
if [ -n "$download" ] && [ "$size" != $FILE_BYTES ]; then
  free=$(($(df -Pk "$HOME" | awk 'NR == 2 { print $4 }') * 1024))
  if [ "$free" -lt $((FILE_BYTES - size + 5000000000)) ]; then
    echo "mac.sh: $(gb "$free") GB free on the disk; the model takes $(gb $FILE_BYTES) GB" >&2
    exit 1
  fi
  echo "         downloading $FILE ($(gb $FILE_BYTES) GB) to $MODELS; stopped, the same command goes on"
  mkdir -p "$MODELS"
  curl -fL --retry 5 -C - -o "$file" "https://huggingface.co/$REPO_HF/resolve/main/$FILE" || exit 1
  size=$(wc -c <"$file" | tr -d ' ')
  echo "         checking it ..."
  if [ "$(shasum -a 256 "$file" | cut -d' ' -f1)" != $FILE_SHA ]; then
    echo "mac.sh: $file is not the file this script knows (SHA-256): it is damaged, or was replaced on Hugging Face. Remove it to load it again." >&2
    exit 1
  fi
fi

server_command() {
  local port=${server##*:}
  case $port in *[!0-9]* | '') port=8080 ;; esac
  cat <<END
         llama-server -m "$file" \\
           --alias muse-glimmer-1.5-30b --host 127.0.0.1 --port $port \\
           -ngl 99 -c $CTX -np 1 --cache-ram 2048 --ctx-checkpoints 8
END
}

# --- the model server, and memory for it ---
page=$(vm_stat | sed -n '1s/.*page size of \([0-9]*\) bytes.*/\1/p')
free=$(vm_stat | awk -v p="${page:-16384}" '/^Pages (free|inactive|speculative|purgeable):/ { gsub(/\./, "", $NF); n += $NF } END { printf "%.0f", n * p }')
curl_server() { curl -fsS --noproxy '*' -m 5 -H "Authorization: Bearer ${ARENA_KEY:-local}" "$1" 2>/dev/null; }
if have jq && list=$(curl_server "$server/v1/models") && first=$(printf '%s' "$list" | jq -er '.data[0].id' 2>/dev/null); then
  model=${model:-$first}
  window=$(printf '%s' "$list" | jq -r --arg m "$model" '[.data[] | select(.id == $m) | .max_model_len // .context_length // .meta.n_ctx // empty][0] // empty')
  [ -n "$window" ] || window=$(curl_server "$server/props" | jq -r '.default_generation_settings.n_ctx // empty' 2>/dev/null)
  ok "the model server at $server: $model, context window ${window:-not said}"
  case ${window:-0} in *[!0-9]*) window=0 ;; esac
  if [ "${window:-0}" -gt 0 ] && [ "${window:-0}" -lt 32768 ]; then note "a window of $window tokens is small for a coding agent: start the server with -c $CTX"; fi
  if [ "$free" -lt 2000000000 ]; then note "only $(gb "$free") GB of memory are free: close other programs, or the Mac swaps and the times say nothing"; else ok "$(gb "$free") GB of memory free beside the model"; fi
else
  have llama-server || need "llama.cpp (llama-server)" "brew install llama.cpp"
  if [ "$size" = $FILE_BYTES ]; then ok "the model file $file"; elif [ "$size" != 0 ]; then
    need "the rest of the model file ($(gb "$size") of $(gb $FILE_BYTES) GB)" "arena/mac.sh --download-model"
  else
    need "the model file, $(gb $FILE_BYTES) GB (or name your own server's with --server)" "arena/mac.sh --download-model"
  fi
  wants=$((FILE_BYTES + 4500000000))
  if [ "$memory" -lt 32000000000 ]; then note "this model with these settings is meant for 32 GB of memory"; fi
  if [ "$free" -lt $wants ]; then note "$(gb "$free") GB of memory are free and the server takes up to $(gb $wants): close other programs first"; else ok "$(gb "$free") GB of memory free; the server takes up to $(gb $wants)"; fi
  need "a model server that answers at $server. In another terminal, and leave it open:"
  server_command
fi

if [ $missing -gt 0 ]; then
  echo "mac.sh: $missing missing (above). Then run this again."
  exit 1
fi

# --- the tasks themselves, without a model: each check fails before its reference solution and passes after ---
# shellcheck disable=SC2046 # one task per word
if out=$(arena/verify_tasks.sh $(printf '%s' "${tasks:-t2}" | tr ',' ' ')); then ok "the tasks and their checks work with this Mac's programs"; else
  printf '%s\n' "$out" | grep -v '^ok'
  echo "mac.sh: a task does not work on this Mac, so its result would say nothing"
  exit 1
fi
if env | grep '^BAWL_' >/dev/null; then note "settings in your environment that bawl gets: $(env | sed -n 's/^\(BAWL_[A-Z_]*\)=.*/\1/p' | tr '\n' ' ')"; fi
[ -z "$check" ] || exit 0

# --- the run ---
if [ -n "$resume" ]; then
  set -- --resume
else
  set -- t2 --h "$harnesses" --upstream "$server" --model "$model" --detail --repeat "$repeat" --timeout "$timeout" --stall "$stall" --reasoning "$reasoning" --max-tokens 32768
  [ -z "$tasks" ] || set -- "$@" --tasks "$tasks"
  # the sampling its makers name, on every request of both, whatever a harness would send
  case $model in *[Gg]limmer*) set -- "$@" --set temperature=1.0,top_p=0.95,top_k=64 ;; esac
fi
if have caffeinate; then caffeinate -i -w $$ & fi # no idle sleep while this script runs; a closed lid still sleeps
trap : INT # Ctrl-C is for run.py, which ends the harness and says how to go on
python3 arena/run.py "$@"
rc=$?
[ $rc != 130 ] || echo "or: arena/mac.sh --resume"
exit $rc
