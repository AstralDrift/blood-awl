# Running the benchmarks

For people working on bawl. Nothing here is needed to use it. The benchmarks answer one question:
did a change to bawl make it solve more tasks, or the same tasks with fewer tokens or less time?
Every run goes through `arena/proxy.py`, which records requests, tokens, cached tokens, cost and
model time, so two runs can be compared.

Results are not kept in this file. Every experiment gets a dated row in
[arena/LOG.md](../arena/LOG.md): hypothesis, change, result, decision. One run of a task set is
noisy, so repeat a run before reading a small difference as real.

## Reading a result

Decide on three runs per task (`--repeat 3`), not one or two. The reports say how far a number
can be trusted (`arena/stats.py`, tested by `python3 arena/test_stats.py`):

- **Pass rate** comes with its 95% Wilson interval. Two arms whose intervals overlap widely are
  not told apart by this run.
- **Noise line:** the smallest gap in pass rate that this many runs can detect (5% test, 80%
  power). With 40 runs per arm it is about 31 points, so a gap of one to three tasks is noise.
- **Paired by task:** for every two harnesses, the tasks only one of them passed, with an exact
  sign test. "within noise" means the split could be chance.
- **Failure classes:** `infra` (stalled, or no model request at all) is left out of the pass rate
  and counted apart, since it says nothing about the harness; `runaway` (one endless reply),
  `timeout` and `check` (the task's check said no) are model or harness failures.
- **Baseline flags:** a median is marked `!` only when it is more than 10% worse than the
  baseline and the gap is larger than the run-to-run spread.
- **Frontier score:** when a file has two or more harnesses, `report.py` prints a 0-100
  lift of each harness past the others, weighing pass rate against median tokens
  (`arena/frontier.py`, tested by `python3 arena/test_frontier.py`). A result scores only
  for the part of that rectangle no other harness already covers. A tier whose baselines
  leave under 5% of the area is not scored.

- **Tasks that split the harnesses:** a second pass line over only the tasks where the harnesses
  differ. Tasks every harness passed or every one failed say nothing about the gap, but leaving
  them out also overstates it, so the full set stays the headline.
- **Against expected steps:** where a task has `expected.json` (`{"turns": N, "tool_calls": M}`),
  each harness's pooled turn and call ratio over its passing runs; 1.00 is as expected.
  `python3 arena/expected.py RESULTS.jsonl --write` writes them from a run's passing bawl runs
  (at least two per task). Check them by hand before committing: they define "as expected".

`arena/tb_report.py` does the same for Harbor jobs: a trial that errored before the tests ran
(`E`) is left out of the score and counted, and each pass rate has its interval.

All of these need a model: the Omarchy Local AI server on this machine (the default), or
OpenRouter with a key in `~/.local/state/bawl-arena/openrouter.key` (which costs money; each
script takes a budget in dollars and stops at it). `arena/run.py t0` is the exception: it needs
no model.

## Arena: bawl's own tasks

    python3 arena/run.py t0                                   # no model: ./dev check + e2e
    python3 arena/run.py t3                                   # the t3 tasks, twice each, on Local AI
    python3 arena/run.py t3 --upstream openrouter --budget 1  # the same on OpenRouter, at most $1
    python3 arena/run.py t3 --h "bawl" --tasks flaky,refactor  # one harness, chosen tasks
    python3 arena/status.py                                   # progress of a running arena
    python3 arena/report.py [results.jsonl] [--accept]        # the table for a finished run
    python3 arena/frontier.py RESULTS.jsonl [--baseline H ...] [--by tokens|wall]
    python3 arena/paths.py SESSIONS                           # desire paths in saved session files

- Tiers (`arena/tiers.txt`): `t1` and `t2` are short fixes, `t3` real coding and build tasks,
  `t4` long tasks, `t5` 40 to 100 steps in a small context window, `t6` tasks that stress the
  harness itself (edit precision, small-window recall, buried failures, long-running commands,
  output floods, homonym renames).
- `--h` names the harnesses to run on the same tasks (default `"bawl pi"`; `all` adds `omp` and
  `grok`). A second harness is there as a reference point: it shows whether a task or the model
  got harder, as opposed to bawl getting worse. Each must be installed; adapters are in
  `arena/adapters/`. A harness that sends no model request for 300 s (120 s for its first) is
  stopped as stalled.
- Other options: `--repeat N`, `--timeout SECONDS`, `--model ID`, `--provider NAME`.
- A task is `arena/tasks/<id>/`: `prompt.txt`, `setup/`, `check.sh`, hidden tests, `solve.sh`.
  `arena/verify_tasks.sh` proves each check fails on the untouched setup and passes after
  `solve.sh`; `./dev verify` runs it for the tasks a branch changed.
- Work happens in `/tmp/bawl-arena/<timestamp>/`, outside the repository, so no harness reads this
  repo's `AGENTS.md`. Results go to `arena/results/` (not tracked). Session files stay in
  each run's own home there.
- `arena/paths.py SESSIONS` reads those session files and reports desire paths: bash that
  redoes `read`, `edit`, `fetch` or a background job; the same command shape in several
  runs; a sandbox, mode or `no_terminal` refusal followed by a different command that
  reaches the same goal; and a paving list when a path shows up in at least 3 tasks and
  2 models. Issue #112's failure miner is a separate script and is not this report.
  `python3 arena/test_paths.py` checks the detectors on fixtures.
- Each harness process maps GitHub and Hugging Face hosts to `127.0.0.1` for that run.
  Task setup and the check stay outside that map. The model proxy stays on `127.0.0.1`.
  A request to the raw IP is not stopped by the hosts-file map.
- Every task prompt, checker and expected file carries the canary in `arena/canary.txt`. Adapters
  strip it before the harness sees the prompt.

Two more scripts run bawl on its own repository, in a throwaway clone with no git remote:

    arena/dogfood.sh NAME PROMPT_FILE --h bawl   # a real task from the backlog; changes stay in /tmp/bawl-dogfood/
    arena/qa.sh NAME                            # a QA task from arena/qa/NAME.txt, then the clone's own checks

`dogfood.sh` uses OpenRouter and, without `--h`, gives the same task to bawl and pi in separate clones.
`arena/bawl-or.sh` starts an interactive bawl on an OpenRouter model through the same proxy, so its
tokens and cost are logged.

## On a Mac

    arena/mac.sh --check                 # what is missing, and the command that installs it
    arena/mac.sh --tasks needle,rename   # a first short try
    arena/mac.sh                         # the ten t2 tasks with bawl and with Pi, then the report
    arena/mac.sh --resume                # go on after Ctrl-C; finished runs are kept

For a Mac with an M-series chip and 32 GB, with Muse Glimmer 1.5 30B (IQ3_S, 13.4 GB) on llama.cpp. The script installs
nothing and starts or stops no server. `arena/mac.sh --download-model` fetches the model file; nothing else downloads it.
Start the server in another terminal with the command the script prints:

    llama-server -m FILE --alias muse-glimmer-1.5-30b --host 127.0.0.1 --port 8080 \
      -ngl 99 -c 65536 -np 1 --cache-ram 2048 --ctx-checkpoints 8

- `-c 65536`: these tasks need less, and at about 100 tokens read per second a full window would already take 11 minutes to read.
  The window itself costs about 1 GB (52 layers with 2 key-value heads, 39 of them with a window of 2,048 tokens). `-np 1`: one
  slot, as runs go one at a time. `--cache-ram 2048 --ctx-checkpoints 8`: llama.cpp keeps up to 8 GB of old prompts by default,
  too much here. By this count the server takes up to 18 GB; nobody has measured it on a Mac yet.
- The model is new. If llama-server does not know it, `brew upgrade llama.cpp`, or start one that you built yourself.
- Another file of the model does as well, such as Unsloth's UD-Q4_K_XL (15.7 GB): the runner only talks to the server.
- Another Pi or Blood stays as it is. Pi can be in a folder of its own: `npm install --prefix ~/pi-1.11.0
  @earendil-works/pi-coding-agent@1.11.0`, then `PATH=~/pi-1.11.0/node_modules/.bin:$PATH arena/mac.sh`.
- Another model or server: `--server URL`, any OpenAI-compatible one on this machine. Its context window is read from it.
- The proxy sets the same reasoning effort (`--reasoning`, default `medium`) and, for Muse Glimmer, the sampling its makers
  name (temperature 1.0, top-p 0.95, top-k 64) on every request of both. A reply may have 32,768 tokens in both, less where
  the window has less room (`arena/run.py --max-tokens`; without it Pi's adapter allows 8,192 and bawl 65,536).
- The one that starts changes from task to task, so that a warm laptop favours neither. Keep it plugged in, its lid open
  and other programs closed.
- A run ends after `--timeout` seconds (default 3600), or when the model has sent nothing for `--stall` seconds (default 1800).
  When a run is stopped so, its request is closed, and the next run's clock starts once the server answers again.
  Expect hours for the whole set: 10 tasks with 2 harnesses, and a model that wrote 6 to 44 tokens per second on an M1 Max.
  The report gives the speed at the server for every run: it can change by more than half within a day.
- `--repeat 3` runs each task three times. Ten tasks show only large differences, and the report says how large.
- Pi has no sandbox. The runner starts it under `sandbox-exec`: it writes only in its task folder, its own state folder and the
  temporary folders, cannot read `~/.ssh`, `~/.aws`, `~/.config/gh`, the keychains and other such places (`arena/macos.py`), and
  reaches only the model proxy. Other files of yours it can read.
- bawl runs with its own sandbox, which shuts your home folder to the model except for toolchains and the folders on your `PATH`. For that
  its `HOME` is the folder above yours (`/Users`), so it reads none of your settings or skills either.
- One difference is left as it is: `mktemp` without a template fails in bawl's sandbox on a Mac ([safety.md](safety.md)) and works
  for Pi, whose profile opens the user's own temporary folder. A model that uses it needs another step with bawl.
- Neither can read the tasks' answers or the runs before it: the clone has to be in your home folder, and each finished run's
  folders move to `arena/results/RUN/work/`.
- The check after a run executes files the model wrote. It runs under `sandbox-exec` too: no network, and it writes only in the run's
  folders and the temporary ones.
- Only the tasks of t1 and t2 run on a Mac.
- Memory is each process's resident size from macOS's libproc, so do not compare it with numbers from Linux.

`arena/run.py t2 --upstream http://127.0.0.1:8080 --detail --max-tokens 32768` is the same comparison on Linux, and `--resume` goes on there too.
`arena/verify_tasks.sh t1 t2` checks the tasks without a model. CI runs it on a Mac, and `arena/mac.sh` with a scripted model.

## Terminal-Bench 2.0 (Harbor)

Needs [Harbor](https://github.com/harbor-framework/harbor) and Docker.

    harbor dataset download terminal-bench@2.0 -o arena/results/tb/tb2   # once
    arena/tb.sh bawl -i fix-git                    # one task
    arena/tb.sh bawl $(arena/tb.sh --subset)       # the 20-task subset (4 easy, 16 medium)
    arena/tb.sh bawl $(arena/tb.sh --smoke)        # 4 quick tasks: catches breakage
    python3 arena/tb_report.py                    # per-task table, tokens, time

- The first argument is the agent: `bawl`, `pi`, `opencode`, `terminus-2`, `mini-swe-agent` or
  `hermes`. `arena/harbor/bawl_agent.py` is bawl's Harbor adapter; it uploads the static binary into
  each task container, writes `trajectory.json` (ATIF) from the session after the trial, and holds
  fixes for Harbor's mini-swe-agent and Hermes installs.
- Every agent reaches the model through one proxy container that adds the key, logs tokens and
  cost per agent and sends the same `reasoning_effort` for all (`TB_REASONING`, default `medium`).
  Task containers get no `AGENTS.md`. The compose overlay maps GitHub and Hugging Face hosts to
  `127.0.0.1`, so a trial cannot fetch public tests. terminus-2 runs on the host:
  `arena/harbor/host-egress.sh` maps those names to `127.0.0.1` for that `harbor run` only.
  `harbor dataset download` is unchanged. The model proxy stays on `127.0.0.1`.
  `tb_report.py` prints that restriction. Arena harnesses use the same hosts-file map for each run.
- Settings (environment): `TB_N` concurrent trials (default 1), `TB_TASKS` the task directory
  (another set, such as Terminal-Bench 2.1), `TB_UPSTREAM=openrouter` for OpenRouter in place of
  Local AI, with `TB_MODEL` (the model id), `TB_PROVIDER` (pin one provider) and `TB_BUDGET`
  (dollars, default 2; the proxy refuses requests past it). The header of `arena/tb.sh` has the
  rest, and the default model.

## Harness Hub's recipe (`arena/board.sh`)

[Harness Hub's leaderboard](https://huggingface.co/spaces/harness-hub/harness-leaderboard) runs open-source
harnesses on the same open models and ranks them. `arena/board.sh` runs its recipe through `tb.sh`, so a score
can be read against its columns:

    harbor dataset download terminal-bench/terminal-bench-2-1 -o arena/results/tb/tb21   # once
    harbor dataset download datacurve/deep-swe-1-1 -o arena/results/tb/deepswe            # once
    arena/board.sh bawl                         # TB 2.1 and DeepSWE v1.1, 3 attempts per task
    arena/board.sh mini-swe-agent              # a harness on the board, as the yardstick
    python3 arena/tb_report.py JOB... --board  # macro average, interval, reliability, paired ties

- Same as the board: both benchmarks, three attempts per task, one reasoning effort for every agent
  (`TB_REASONING`, default `high` here), the benchmark's own time limits, and bawl's own defaults: its step
  limit (`BAWL_MAX_STEPS`, 10000 model calls) is out of reach within Terminal-Bench 2.1's longest time limit
  (12000 s) unless a step takes under 1.2 s. The score is the macro average of the two benchmarks' resolve
  rates with a 95% bootstrap interval; another run name counts as tied when the paired bootstrap interval of
  the difference covers 0 (`arena/stats.py`, tested by `python3 arena/test_stats.py`). Each line names its task count beside the board's
  87 and 108: a task whose every attempt errored before its tests ran is listed and left out, so check that
  count before reading the score against the board's. `--ref NAME` picks the run name the others are compared
  with (default: the first); the benchmarks are told apart by the dataset Harbor records in each trial.
- Not the same yet: the board runs DeepSWE with no internet, and leaves out 2 Terminal-Bench and 5 DeepSWE
  tasks that its page does not name (`arena/board-exclude.txt` takes them once known). Its proxy and its
  answer-leak scan are its own. Harbor's `--official-config` (a dataset's own timeouts and network) applies only
  to hub datasets run with `-d`, not the downloaded folders `tb.sh` runs with `-p`.
- Run a board model to compare with its column (for example DeepSeek-V4.1-Flash at high effort through
  `TB_UPSTREAM=openrouter`), and run a board harness beside bawl: if its score matches its board score, bawl's
  can be read against the board. A full cell is 585 trials per agent; set `TB_BUDGET` on a paid upstream.

## Tuning the system prompt (`arena/evolve.py`)

    python3 arena/evolve.py init NAME                          # start from the built-in system prompt
    python3 arena/evolve.py step NAME --steps 3 --upstream URL # propose, probe, confirm, adopt or reject
    python3 arena/evolve.py step NAME --k 2 --upstream URL    # K candidates, compose, then the same adopt rule
    python3 arena/evolve.py step NAME --simple --upstream URL  # one pasted message, for a small window
    python3 arena/evolve.py heldout NAME --upstream URL        # held-out tier t5: best prompt against the start
    python3 arena/evolve.py show NAME

After Harness2's propose / probe / compose. Each step writes the tune runs' logs (pass and fail) to
`arena/evolve/NAME/ctx/STEP/` with the current prompt, `lessons.md` and the result rows. A log over
50,000 characters keeps its head and tail; the cap is never under 10,000. By default the proposer is
bawl in Plan mode on that folder, and the `<rationale>` / `<prompt>` answer is parsed from its final
reply. `--simple` pastes one message instead, for a small window. A proposal that names a task or a
task file is rejected. The candidate runs the tune tasks; if it passes more of them, or as many in
at least 5% less time, both prompts run again, and it is adopted only if that still holds with both
runs pooled. Adopted and rejected edits go to `lessons.md` with their numbers, and the proposer sees
them next time. Tier t5 is never shown to the proposer. State: `arena/evolve/NAME/`.

`--k K` proposes K candidates from the same evidence, probes each once, then asks for one composed
prompt. Candidates alternate two roles: **general** (how to work: tools, checking, finishing) and
**model** (what this model gets wrong; suffix only, so `profile` can ship it). Each role is told what
the other owns. The composer may answer `KEEP`; the best prompt then stays. A composed prompt is
adopted only under the same pooled rule. Without `--k`, a step still proposes one edit. The K=1 vs
K=2 GPU comparison is a local run, not part of this command.
Each probed edit writes one
`lessons.jsonl` record: the prompt diff, per-task paired pass and wall for each run, recoveries and
regressions, and a verdict (`helped`, `hurt`, `no effect`, or `confounded`). The verdict is `confounded`
when only one run backs the difference, or the two runs disagree (or one moved and the rerun sat inside
the 5% band). After the step the model may write one distilled entry (`cue`, `lesson`, `evidence`,
`confidence`); it is kept only when the evidence cites a record that is not confounded. The proposer
sees every distilled entry plus the last 10 records. An old `lessons.md` is migrated once. Tier t5 is
never shown to the proposer. State: `arena/evolve/NAME/`. The 10-step count of repeated hurt or no-effect
edits is a local measure ([#168](https://github.com/AstralDrift/awl/issues/168)), not part of the offline tests.
A proposal whose detector fires on most passing runs is rejected. Tier t5 is never shown to
the proposer. State: `arena/evolve/NAME/`. Session mining: `arena/mine.py` ([arena/README.md](../arena/README.md)).
Before proposing an edit, evolve scans evidence for checker strings, expected output and the arena canary. A match stops the step.

    python3 arena/evolve.py init NAME --objective tokens [--env BAWL_THINKING=off]   # tune for tokens per task
    python3 arena/evolve.py step NAME --steps 3 --upstream URL

`--objective tokens` (after HarnessMinusMinus, [arXiv 2610.32813](https://arxiv.org/abs/2610.32813), which
searches a harness for fewer tokens per task at the same success) adopts an edit that passes more tasks, or as
many with at least 5% fewer tokens, instead of 5% less time. Tokens are every request's prompt and completion
tokens over the whole run, failed and timed-out tasks included, as the proxy counted them (a reply cut off with no
usage event is estimated from its bytes); the proposer is told the goal and sees each run's prompt and output
tokens. Both arms must have run the same tasks, and neither may have no tokens recorded (an upstream that sends no
usage). A failure that gives up early is cheap, so read an adopted edit's failures too. `--env` (repeatable, `BAWL_*` only) runs every arm with
that setting, for example to tune the prompt for `BAWL_PLAN=on` ([below](#the-plan-ab-bawl_plan)) or `BAWL_THINKING=off`. Both are fixed at `init` (`setup.json`), so a
state's lessons never mix objectives; a state from before has the wall-time objective.

## The plan A/B (`BAWL_PLAN`)

    arena/run.py t3 --h "bawl bawl-plan" --repeat 4       # same binary, BAWL_PLAN off and on
    python3 arena/report.py                             # pass rate, turns and prompt tokens per arm

`bawl-plan` is bawl with `BAWL_PLAN=on` ([using.md](using.md#planned-steps-bawl_plan)). Keep it only if it passes
as many tasks with fewer prompt tokens; the steps that ran are the `tool` records with `"then"` in each run's
session file.

## Recording a result

Add a row to [arena/LOG.md](../arena/LOG.md) for every experiment, kept or not. A decision that
says `next: …` is a promise: `./dev lint` fails once it is 14 days old without a follow-up.
