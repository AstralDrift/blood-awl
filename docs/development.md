# Developing bawl

bawl is written in [Blood](https://github.com/anomalyco/blood), an early language, and stays on its newest release:
`package.blood` pins it, and `blood` fetches that version by itself. It is developed and tested on Arch Linux.

## Setup

    sudo pacman -S --needed clang musl bubblewrap git python openssl file binutils ripgrep fd poppler tmux hyperfine shellcheck ruff actionlint
    curl -fsSLO https://github.com/anomalyco/blood/raw/HEAD/tools/install/install.sh
    sh install.sh && export PATH="$HOME/.blood/bin:$PATH"
    ./dev build                      # blood-out/bawl; the first one in a clone installs its git hooks

`./dev` lists every command, `./dev verify` runs the suites for what your branch changed, and each script in `tests/` says
at its top what it covers. No test needs a model or a GPU: they talk to `tests/fake_sse.py`, a scripted server. Run one
suite at a time: several check how fast Ctrl-C and start-up are, and fail on a loaded machine.

## When the same mistake comes twice

Agents write most of this code, and they copy what they find. So a correction goes, in this order: into the code (an
interface in which the mistake cannot be written), into a rule of `tests/lint.sh` or a test, and only then into text.
Delete what is no longer used in the same change. Size is a guide, not a limit: features, polish and reliability come first.

Every week: [weekly.md](weekly.md). Measuring a change on real tasks: [benchmarks.md](benchmarks.md). Releases:
[releasing.md](releasing.md).
