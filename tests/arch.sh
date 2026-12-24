#!/bin/bash
# Runs a command on Arch Linux as an ordinary user, in a container: what Omarchy is built on, and what CI runs.
# Usage: tests/arch.sh [--release] ./dev COMMAND [ARGS]      needs docker, on x86_64
#        ./dev arch test                                     the same, shorter
# --release: with the compiler of RELEASE_DATE and not today's, so that a release can be rebuilt; only to build.
# The tree is used in place (blood-out/ and .blood/ hold the results), by a user with your user id.
set -eu
RELEASE_DATE=2026/12/20
cd "$(dirname "$0")/.."
if [ "${1:-}" != --inside ]; then
  date=
  if [ "${1:-}" = --release ]; then date=$RELEASE_DATE; shift; fi
  case "${1:-}" in ./dev | bash | sh | python3) ;; *) set -- ./dev "$@" ;; esac
  mkdir -p .blood blood-out
  # privileged: bawl's sandbox is made inside this one. init: something has to reap what outlives its parent
  exec docker run --rm --init --privileged --add-host bawl-e2e.test:127.0.0.1 -e CI="${CI:-}" -e GH_TOKEN -e ARCH_DATE="$date" \
    -v "$PWD":"$PWD" -w "$PWD" archlinux:latest bash tests/arch.sh --inside "$@"
fi
shift

if [ -n "${ARCH_DATE:-}" ]; then echo "Server=https://archive.archlinux.org/repos/$ARCH_DATE/\$repo/os/\$arch" >/etc/pacman.d/mirrorlist; fi
sed -i 's/^#*ParallelDownloads.*/ParallelDownloads = 10/' /etc/pacman.conf
packages=(clang musl git which file binutils python hyperfine bubblewrap) # to build, and tests/check.sh
if [ -z "${ARCH_DATE:-}" ]; then
  # to run bawl; what its tests drive; the toolchains the sandbox suite builds with; the linters
  packages+=(ripgrep fd poppler
    python-pip openssl util-linux iproute2 procps-ng tmux diffutils curl jq github-cli
    rust go nodejs npm zig
    shellcheck ruff actionlint)
fi
pacman -Syyuu --noconfirm --needed --disable-download-timeout "${packages[@]}" >/var/log/pacman-setup.log 2>&1 || { tail -30 /var/log/pacman-setup.log; exit 1; }
uid=$(stat -c %u .)
if [ "$uid" = 0 ]; then uid=1000; chown -R 1000 .; fi # a tree of root's: the container's user gets it
useradd -m -u "$uid" tester
mkdir -p "/run/user/$uid" && chown tester "/run/user/$uid"

blood=$(sed -n 's/^ *toolchain: "\(.*\)"$/\1/p' package.blood)
as() { runuser -u tester -- env HOME=/home/tester USER=tester CI="${CI:-}" ${GH_TOKEN:+"GH_TOKEN=$GH_TOKEN"} PATH="/home/tester/.blood/bin:/usr/local/bin:/usr/bin" "$@"; }
as sh -c 'cd ~ && curl -fsSL --retry 5 -o install.sh "https://raw.githubusercontent.com/anomalyco/blood/v$1/tools/install/install.sh" && sh install.sh --version "$1"' _ "$blood" >/var/log/blood-setup.log 2>&1 ||
  { cat /var/log/blood-setup.log; exit 1; }
as git config --global --add safe.directory "$PWD"
as "$@"
