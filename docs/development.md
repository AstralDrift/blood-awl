# Developing bawl

bawl is written in [Blood](https://github.com/anomalyco/blood), an early language, and stays on its newest release:
`package.blood` pins it, and `blood` fetches that version by itself. It is developed and tested on Arch Linux, which Omarchy is built on.

## Setup

    sudo pacman -S --needed clang musl bubblewrap git python openssl file binutils ripgrep fd poppler hyperfine shellcheck ruff actionlint
    curl -fsSLO https://github.com/anomalyco/blood/raw/HEAD/tools/install/install.sh
    sh install.sh && export PATH="$HOME/.blood/bin:$PATH"
    tests/push_check.sh --install    # once per clone: the commit-msg and pre-push hooks
    ./dev build                      # blood-out/bawl

`./dev` on its own lists everything there is. No test needs a model or a GPU: every suite talks to
`tests/fake_sse.py`, a scripted OpenAI-compatible server on a local port.

## Checking a change

    ./dev verify          # the suites for what your branch changed over main
    ./dev verify --all    # every one, the lint rules' own tests too
    ./dev arch test       # the same on a fresh Arch Linux, as CI does it (needs docker)

`tests/verify.sh` prints one line per suite and every check that was skipped. Run the suites one at a time, as it
does: several check how fast Ctrl-C and start-up are, and fail on a loaded machine.

| Command | What it covers |
|---|---|
| `./dev lint` | `blood check` and `blood lint`; the project's rules (`tests/lint.sh`): every `BAWL_*` setting is in [settings.md](settings.md) and `bawl -h`, [safety.md](safety.md) and `tests/claims.txt` change together, comments and dropped errors do not grow, no credentials tracked; commit messages; shellcheck, ruff, actionlint |
| `./dev test` | the unit tests, `src/*_tests.blood`. `./dev test -k TEXT` or a file name for some. Blood runs a test again only when something it reaches changed |
| `./dev check` | the binary is static, starts in under 3 ms and peaks under 8 MB over a scripted 50-turn session, and ends with one `bawl: panic:` line and exit 134 when memory runs out; size and idle memory are reported, not checked |
| `./dev e2e` | `tests/e2e.sh`: `bawl -p` against the fake server, then the TUI through a pseudo-terminal (`tests/tui.py`); then `tests/embed.sh`: the contract in [embedding.md](embedding.md) |
| `./dev sandbox` | `tests/sandbox.sh`: a fake model tries each way out of the sandbox through bawl's real tools; `tests/nosandbox.sh`: the sandbox off, or unable to start |
| `tests/arena.sh` | the benchmark scripts, offline |

One suite alone, against any binary: `bash tests/sandbox.sh path/to/bawl`, `python3 tests/tui.py path/to/bawl`.
To look at the TUI yourself, or let an agent look: `tests/screen.sh` types into it and prints what is on the screen.

A golden test pins what a function gives for thousands of made-up inputs as one checksum
(`src/golden_tests.blood`). When one fails and the change was meant, say in the commit what changed and why,
and put in the new value; when it was not meant, it found a mistake.

### On CI

The end-to-end suite runs as three jobs at the same time, `suite (PART)`: `core` is every check in `tests/e2e.sh`
but the TUI's, `tui1` and `tui2` are the halves of `tests/tui.py` (`tests/tui_part.py` cuts it). Here, run the suite
whole: two parts at once disturb each other's timing. `test` passes only when every job did.

A check added to `tests/e2e.sh` goes before the line `fi # core`; a section added to `tests/tui.py`,
a function and the line that calls it, falls into a half by its place. `tests/parts_test.sh`, in
lint, fails when a check is in no part, a part or a test file in no job, or a function of
`tests/tui.py` is never called. When the halves drift apart, `python3 tests/tui_part.py blood-out/bawl all`
prints the seconds each section takes, and `SECOND` in that file moves the cut.

### The one check that skips

`e2e` skips "host-name URL" unless `bawl-e2e.test` resolves, because bawl reads `/etc/hosts` itself
and the test must not depend on outside DNS. To run it:

    echo "127.0.0.1 bawl-e2e.test" | sudo tee -a /etc/hosts

`./dev arch` has that name, and under `CI=true` any skipped check is a failure.

### Before a push

The pre-push hook (`tests/push_check.sh`) runs lint and the unit tests on the tip of each branch a push changes and
stops the push when one fails, with its output and the command to run. `git push --no-verify` goes around it, and
proves nothing: CI runs everything again and is what a merge needs.

The tip may be someone else's code, so its checks run in bubblewrap, in a throwaway clone and not in your working
tree: no network, your home folder hidden, nothing to write but that clone and a cache in `.git/bawl-push/cache`,
emptied when it passes 2 GB. The tools are the ones the install found: after a change of the Blood version, run
`blood toolchain install` and the install line above again. Where bubblewrap cannot start, the hook says so and
leaves the checks to CI. `tests/push_check.sh --uninstall` takes the hooks and the cache out again.

## How the code is laid out

- One module is one file, `src/NAME.blood` with the namespace `bawl.NAME`; a large one is cut into
  `src/NAME_PART.blood`. Its tests are beside it.
- Blood has no mutable globals. Each module's state is a `State` struct, all of them fields of the one
  `bawl.app.App` that is passed as `mut a`, first in every call that needs it.
- A view into `a` cannot be held across a call that takes `mut a`: take the value out
  (`std.mem.replace`), call, put it back; or pass an index.
- Text is bytes (`[u8]`, `Vec<u8>`), never `str`: files, terminals and models send what is not UTF-8.
  `src/bytes.blood` has the searches and splits.
- Everything the system does goes through `needs { bawl.os.Os }`, so a signature says whether a function can touch it.
- Errors are one type, `bawl.err.Err`. Numbers from outside (files, servers, settings) are added with wrapping or
  checked calls: a trap in the middle of a turn loses the user's work.
- `src/xtls_*.blood` is Blood's TLS package, copied by `scripts/xtls-vendor.sh`. Do not edit it by hand.

## When the same mistake comes twice

Agents write most of this code, and they copy what they find. So a correction goes, in this order: into the code (an
interface in which the mistake cannot be written), into a rule of `tests/lint.sh` or a test, and only then into text.
Delete what is no longer used in the same change; the history keeps it. `AGENTS.md` stays under 400 bytes.

## Writing a test

- A check prints `ok   name` or `FAIL name: detail`; the suite exits 1 if any failed.
- Start the fake server with `serve SCRIPT.json` from `tests/lib.sh`. The script is a JSON list
  of the replies the model gives in order; `$LOG` then holds every request bawl sent, one JSON
  object per line. Assert on those requests and on files, not on bawl's progress output.
- Assert a literal result. For "X did not happen", also assert something that proves the code
  ran (the sandbox suite's `INSIDE-` controls): a check that passes when bawl does nothing is
  not a check.
- A sandbox promise in [safety.md](safety.md) gets a line in `tests/claims.txt` naming the
  check that proves it.

## Small and light

Small and light is a guide, not a limit. Performance, features, experience, polish, maintainability,
clean code and reliability come before file size. `./dev check` prints the size and never fails for
it. Spend bytes on what earns them; do not waste them.

## Commits

- One identity: commits carry the repository's configured author and no co-author,
  generated-by or session line (`tests/attribution.sh`, in lint and two hooks).

What is looked after every week: [weekly.md](weekly.md). Measuring a change on real tasks: [benchmarks.md](benchmarks.md). Releases: [releasing.md](releasing.md).
