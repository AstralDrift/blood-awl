# Adapters

`<harness>.sh WORKDIR PROMPT_FILE BASE_URL MODEL` runs one harness headless in WORKDIR,
pointed at BASE_URL (the arena proxy, no `/v1`), and exits when it is done.
Each one `exec`s the harness so the runner can measure its process tree.

| Harness | Invocation | Notes |
|---|---|---|
| bawl | `bawl --trust -p` | `BAWL_URL`, `BAWL_MODEL`, `BAWL_KEY`. Thinking is the server default. `--trust` loads the task's AGENTS.md and skills, which the other harnesses read unasked. |
| bawl-plan | `bawl -p` with `BAWL_PLAN=on` | the plan A/B: bash takes `then` ([using.md](../../docs/using.md#planned-steps-bawl_plan)); `arena/run.py t3 --h "bawl bawl-plan"` |
| pi | `pi --print --no-session --thinking medium` | `PI_CODING_AGENT_DIR` with a generated models.json |
| omp | `omp --print --auto-approve --approval-mode=yolo --no-session --thinking medium` | same models.json as pi |
| grok | `grok -p --always-approve --disable-web-search --max-turns 200` | `GROK_HOME` with a generated config.toml. bawl's own cap is 10,000 (`BAWL_MAX_STEPS`). |

On a Mac Pi, and every harness but bawl, runs under `sandbox-exec` with a profile from `arena/macos.py`
([docs/benchmarks.md](../../docs/benchmarks.md#on-a-mac)). bawl gets the folder of the user's home as `HOME` there
(`ARENA_HIDE_HOME`), so that its own sandbox shuts the real one. `ARENA_MAX_TOKENS` (`run.py --max-tokens`) caps a reply.

Versions are recorded per run by `run.py` into the results file.

## Fairness rules

- Workdirs live in `/tmp/bawl-arena/<ts>/`, outside the repo and home, so no harness reads an unrelated
  `AGENTS.md` (before 2026-10-21 bawl read the bawl repo's own dev rules on every run). Each run's
  `HOME` and harness state sit under that tree, so a concurrent run does not see them.
- With a hosted upstream the proxy strips `reasoning_effort` / `reasoning` / `include_reasoning`, so every
  harness gets the model's default reasoning, and retries 429/502/503 itself, so rate limits never
  count against one harness.

## Hosted model (OpenRouter)

    echo 'sk-or-...' > ~/.local/state/bawl-arena/openrouter.key && chmod 600 ~/.local/state/bawl-arena/openrouter.key
    arena/run.py t3 --upstream openrouter [--model deepseek/deepseek-v4.1-flash] [--provider NAME] [--budget 1.50]

The proxy records OpenRouter's per-request cost; the runner stops starting runs once `--budget` USD is
spent. Baselines are kept per model (`baseline-<tier>-<model>.json`).
