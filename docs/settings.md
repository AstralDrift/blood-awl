# Settings

Environment variables only; `bawl -h` lists them too.

### Coming from awl

bawl was called awl. A setting under its old name (`AWL_URL` for `BAWL_URL`) still counts, unless the new one is set
too. At the first start bawl copies `~/.config/awl` to `~/.config/bawl` and awl's session files to
`~/.local/state/bawl/sessions`, each only when bawl has none, and says so in one line. What cannot be copied whole (a full disk, a file size
limit, a file it may not read) is not copied at all, and bawl names the folder. The copies are bawl's from then on:
a later change in one program's folder does not reach the other's. `/undo` does not reach back into copied sessions.

| Variable | Default | Meaning |
|---|---|---|
| `BAWL_URL` | `http://127.0.0.1:12434` | OpenAI-compatible server: `http://` or `https://`, an address or a host name (resolved through /etc/hosts and the resolv.conf nameservers), with an optional path (`https://openrouter.ai/api`; a path ending in `/v1`, `/openai` or `/openapi` is used as it is, any other gets `/v1` added). `gcp`: Vertex AI in the accounts file's project ([quota.md](quota.md#vertex-ai-as-bawls-own-model-server)) |
| `BAWL_CA_FILE` | system bundle | PEM file of trusted CAs for `https://` (default: the first of /etc/ssl/certs/ca-certificates.crt, /etc/pki/tls/certs/ca-bundle.crt, /etc/ssl/ca-bundle.pem, /etc/ssl/cert.pem) |
| `BAWL_MODEL` | first model the server lists | model id; `--model` sets it for one run |
| `BAWL_KEY` | Local AI gateway key, if `BAWL_URL` is `localhost` or `127.*` | bearer token |
| `BAWL_KEY_CMD` | unset | shell command that prints a bearer token; run at start, again before 30 minutes are up and when the server answers 401 (e.g. `gcloud auth print-access-token`) |
| `BAWL_ACCOUNTS` | `~/.config/bawl/accounts.json` | the accounts file `/quota`, `bawl quota`, the quota tool and `BAWL_URL=gcp` read (an absolute path to a file), or `off` for none; not read where the model's commands can write it ([quota.md](quota.md)) |
| `BAWL_AGY` | `~/.local/bin/agy`, `/usr/local/bin/agy`, `/usr/bin/agy` | the agy tool: an absolute path to Antigravity's `agy` CLI, or `off` for none; never `PATH`, and never a path the model's commands can write ([agy.md](agy.md)) |
| `BAWL_AGY_MODEL` | agy's default | `--model` for the agy tool's calls; `/agy model NAME` replaces it. Once set, a call may name no other model outside `BAWL_AGY_MODELS`; set but empty holds agy's default |
| `BAWL_AGY_MODELS` | none | more agy models a call may name, separated by commas or spaces; with neither this nor a model set, a call may name any ([agy.md](agy.md)) |
| `BAWL_MCP` | `~/.config/bawl/mcp.json` | the MCP servers' config file (an absolute path to a file; anything else starts none), read instead of `~/.config/bawl/mcp.json`; `off` starts none ([below](#mcp-servers)) |
| `BAWL_MCP_TIMEOUT` | 60 | seconds an MCP server may take to start (initialize, then tools/list) and to answer one call |
| `BAWL_MAX_STEPS` | 10000 | model calls per prompt (at least 1), in the TUI, `-p` and each subagent alike. The default is a guard against a run that never ends, not a budget: a long benchmark task is cut off by its own time limit first. A twentieth of the limit before the end (ten steps for a limit of 200 or less, fewer below 100, none below 10), the last tool result tells the model how many steps are left; at the limit bawl asks for one report with tools off. Set it lower to cap a run, e.g. `BAWL_MAX_STEPS=200`, the default up to 0.3.0 |
| `BAWL_DEADLINE` | unset | seconds a run (one prompt, or all of `bawl -p`, startup included) may take, or `@` and a Unix time (`@1766160000`); `--deadline` sets it for one bawl; `0`: none. The time after each tool result reads `[time 3m12s of 15m, …]`; at `BAWL_DEADLINE_WRAP` percent the model is told once how long is left and to wrap up; a bash call's timeout is cut to the time left (a command still running then goes on as a background job, as at its own timeout; one that cannot, a command with the network or in plan mode, is stopped). A tenth of the time, at most 60 s, is kept for the final report: at that point no more tools run (calls of a reply still waiting are answered `not run`), and bawl asks for the report as at `BAWL_MAX_STEPS`, without thinking, and ends the run as `deadline` ([embedding.md](embedding.md)). A subagent gets its parent's stop point as `@TIME`, so it ends first. A model request already under way when the time runs out is not cut |
| `BAWL_DEADLINE_WRAP` | 80 | when the wrap-up note comes, in percent of the deadline or of the token budget (`0`: no note, 0 to 100) |
| `BAWL_BUDGET_TOKENS` | unset | tokens a run (one prompt, or all of `bawl -p`) may use: prompt and completion of every request, cached input, retries, the final report and subagents included; `--budget-tokens` sets it for one bawl; `0`: none. The line after each tool result reads `[time …, context …, tokens 1.2M of 3M]`. At `BAWL_DEADLINE_WRAP` percent, or earlier when only one or two more replies fit, the model is told once to wrap up. Before each request `max_tokens` is lowered so that the request at its largest and a final report after it still fit; when a step no longer does, bawl asks for the report as at the deadline and ends the run as `budget` ([embedding.md](embedding.md)). With `BAWL_MAX_TOKENS=0` bawl still sends a cap while a budget is set (65536 or less): without one a single reply could spend it all. A subagent or advisor gets an equal share of what is left, split with this run and those started with it. Prompt sizes are estimated (bytes / 3, or the server's last measured rate when higher), so a server that counts far more, sends no usage or ignores `max_tokens` can pass the limit; a request that failed before any reply is not counted, and neither are `agy` and `BAWL_ADVISOR_CMD` |
| `BAWL_METER` | short | `full`: the line after each tool result has the run's tokens without a budget too, with their parts: `tokens 1.2M (in 1.2M, cached 1.1M, out 22k)`; `cached` is a part of `in`, and `~` marks a count that is mostly estimated |
| `BAWL_PRICE` | unset | `IN,CACHED,OUT` in dollars per million tokens (`0.5,0.05,2`): with `BAWL_METER=full` the line ends with the run's cost, `cost $0.84`. bawl has no price table. The one price is used for all of the run's tokens, a subagent's or advisor's on another model too |
| `BAWL_RETRIES` | 5 | retries for transient model errors |
| `BAWL_TIMEOUT` | 600 | seconds without data from the model before a request is given up (`0`: never) |
| `BAWL_CTX` | from the server | context window in tokens, when the server does not report it or reports it for another model |
| `BAWL_CTX_MODE` | fresh | when the context fills: `fresh` (fresh context + session view) or `compact` (model-written summary; kept until the full Terminal-Bench run confirms fresh) |
| `BAWL_ELIDE` | off | `on`: old tool outputs are trimmed from 60% of the window; off, they stay, so the server's cached prompt prefix holds until the one context reset ([using.md](using.md#long-sessions)) |
| `BAWL_RESET_AT` | 85 | the context reset point in percent of the window, 50 to 95 (another value is exit 2) |
| `BAWL_REASONING` | `medium` | `reasoning_effort` to send (`minimal`, `low`, `medium`, `high`, `xhigh`, ...; `off` sends none); `--effort` sets it for one run; one with a quote or backslash is not sent. Local AI's Qwen defaults to xhigh, about twice the tokens per turn; dropped automatically if a server rejects it. A request without thinking (`BAWL_THINKING=off`, `BAWL_THINK_MAX`, after a reply cut off mid-thought) still sends it; if the server's chat template raises on that pair (llama.cpp's Qwen4: HTTP 500), it is sent again once without it, and no-think requests leave it out until `/model` |
| `BAWL_MAX_TOKENS` | `65536` | output cap per reply (`max_tokens`; `0` sends none, except with `BAWL_BUDGET_TOKENS`). Lowered to the room left in the window, by the server's last count and an estimate of what came since. Generous so heavy thinkers are not cut off. A reply cut off before any tool call gets a note asking the model to continue; one cut off inside a tool call runs nothing and asks for the call again |
| `BAWL_SUMMARY` | unset | with `-p`: a file bawl writes one JSON object to when the run ends (status, exit, steps, tool calls, each command's outcome, files written; [docs/embedding.md](embedding.md#run-summary)) |
| `BAWL_SYSTEM` | `~/.config/bawl/SYSTEM.md` if there, else built in | file whose text is the system prompt instead of the built-in one. Up to 16 KB (16384 bytes); a file that cannot be read or is larger is exit 2 before any request. An empty file is allowed: no base prompt is sent, only what bawl adds. Set to nothing (`BAWL_SYSTEM=`), the built-in prompt is sent and `SYSTEM.md` is not read ([using.md](using.md#your-own-system-prompt)) |
| `BAWL_PROFILE` | auto | the per-model profile: `auto` (bawl's built-in table, by model id; empty for now), `off`, or a file whose text is added to the end of the system prompt (up to 16 KB; one that cannot be read or is larger is left out with a note). Unset, `~/.config/bawl/APPEND_SYSTEM.md` is added if there; set to anything, `auto` and `off` too, it is not ([using.md](using.md#your-own-system-prompt)) |
| `BAWL_AGENTS` | on | `off` loads no AGENTS.md files (clean evals and benchmarks) |
| `BAWL_SANDBOX` | on | `off`: the model's commands run unsandboxed (only in a throwaway container or VM: [safety.md](safety.md#running-bawl-in-a-benchmark-or-ci-container)). Unset, `bawl -p` stops before its first request where bubblewrap is missing or cannot start; `on`, set, runs it anyway with every command refused. `docker`: they run in a Docker container instead of bubblewrap (stock Ubuntu 24.04 without sudo: [safety.md](safety.md#the-docker-sandbox)). WSL is not maintained; WSL1 is not supported. See [safety.md](safety.md) |
| `BAWL_SANDBOX_IMAGE` | ubuntu:24.04 | With `BAWL_SANDBOX=docker`: the image commands run in; installed already (bawl never pulls), run by its ID |
| `BAWL_DOCKER_PLATFORM_OK` | unset | With `BAWL_SANDBOX=docker`: `1` runs an image of another architecture than this machine's (emulated, much slower) instead of refusing it |
| `BAWL_SANDBOX_MEMORY` | 4096 | With `BAWL_SANDBOX=docker`: MiB of memory, no swap |
| `BAWL_SANDBOX_CPUS` | unset | With `BAWL_SANDBOX=docker`: CPUs (`1.5`); unset: no limit |
| `BAWL_SANDBOX_PIDS` | 1024 | With `BAWL_SANDBOX=docker`: processes and threads at once |
| `BAWL_SANDBOX_FILE_SIZE` | 1024 | With `BAWL_SANDBOX=docker`: MiB a command may write to one file |
| `BAWL_SANDBOX_TMP` | unset | With `BAWL_SANDBOX=docker`: MiB of a `/tmp` of the container's own; unset: the host's `/tmp` |
| `BAWL_VISION` | on | `0`: `read` refuses images (and scanned PDFs) instead of attaching them, for a model without vision. A server whose model list says no images, or that refuses the first image as a model without vision, turns this off until the next `/model` ([using.md](using.md)) |
| `BAWL_REDACT` | on | `off`: credentials in tool output go to the model and the session file as they are, and `bawl log` prints those it finds. See [safety.md](safety.md) |
| `BAWL_SANDBOX_NET` | off | `on`: every command gets the host network without asking. `/network on` or `off` changes it for the session from inside bawl |
| `BAWL_NETWORK` | unset | `off`: a command that asks for the network is refused without asking anyone, and `BAWL_SANDBOX_NET=on` and `/network on` are ignored (CI, sandboxes) |
| `BAWL_SANDBOX_WRITE` | unset | `dir:dir`: more places commands may write (the project, `/tmp` and build caches always are) |
| `BAWL_SANDBOX_HOME` | unset | `path:path`: more of your home folder that commands and `read` may see, read-only (the project, toolchains and caches always are: [safety.md](safety.md#your-home-folder)) |
| `BAWL_SANDBOX_HIDE` | unset | `path:path`: files and folders of the project hidden from the model: commands find a device they cannot open or an empty read-only folder there, and `read`, `write`, `edit`, `@file`, `/undo` and the AGENTS.md and skill loaders skip them, through links too. A relative path is in the project (the git root); `~` is not expanded; a name with `:` cannot be listed. Only paths in the project, and each must be there (create it first, even empty): an entry that starts with `~`, holds the project, is outside it, is not there, is past 32 paths, is a folder holding a symbolic link or a file with a second name (hard link), or is reached through a link that leads outside the project, has `..` in its target or leads on through a second link stops bawl (exit 2). Your own links from before bawl started are followed, and where they lead hidden too; a link made, changed or removed at a hidden path while bawl runs, or a hidden path gone, stops every command. A command already running when you replace a hidden file (an editor's save) can read the new contents before bawl stops it: save secrets while the agent is idle. With `BAWL_SANDBOX=off` only the file tools refuse ([safety.md](safety.md#hiding-files-from-the-model)) |
| `BAWL_SANDBOX_SOCKETS` | unset | `path:path`: Unix sockets of the host's that commands may still reach (every other one is hidden) |
| `BAWL_MODE` | `auto` | `ask` (Supervised: approve commands and edits), `edits` (Auto-accept edits: approve commands), `auto` (Auto: approve the network), `full` (Full access: no prompts but guarded files) or `plan` (read-only); the names work too (`supervised`, `auto-accept-edits`, `full-access`). [safety.md](safety.md) has what each allows |
| `BAWL_STATUS` | `model,mode,branch,net,agents,ctx` | items of the status line under the prompt, in order (one that does not fit is left out; `ctx` last stands at the right): `model`, `ctx`, `mode`, `view` (“view normal”, and the thinking view when it is not the view's own), `think` (the thinking view alone: “thinking peek”), `net` (“network on” while commands have the network), `tokens` (input ↑ and output ↓ tokens since bawl started; `~` when much of it is estimated), `branch`, `dir`, `session`, `agents` (background agents running or waiting); `off` hides it |
| `BAWL_WELCOME` | auto | the owl at a fresh start. `auto`: drawn above a prompt that is already in use, in a terminal that answers within 250 ms that it shows pictures (the Kitty graphics protocol: Ghostty, Kitty) and has 18 rows; a key ends its motion. It comes in a dark and a light version, chosen by the terminal's background. Elsewhere, over SSH, in tmux, with `--full` and with `NO_COLOR`: text alone. `vector`: the same, over SSH too. `still`: the owl without its motion. `text`: never an owl (Herdr says yes in any terminal: where the owl's rows stay empty, use this). `ascii`: an older owl made of characters, in any terminal of 28 rows by 29 columns. `off`: no owl, and the startup text is one line |
| `BAWL_ADVISOR` | unset | a stronger model that the `advisor` tool asks for a second opinion ([docs/advisor.md](advisor.md)) |
| `BAWL_ADVISOR_URL` | bawl's server | the advisor's server, in `BAWL_URL`'s form; bawl's own key does not go there |
| `BAWL_ADVISOR_KEY` | unset | the advisor's bearer token |
| `BAWL_ADVISOR_KEY_CMD` | unset | a command that prints the advisor's token |
| `BAWL_ADVISOR_CMD` | unset | a headless command used as the advisor instead (`gemini -p`, `claude -p`): the prompt on stdin, the answer on stdout |
| `BAWL_ADVISOR_MAX` | `3` | advisor calls per prompt |
| `BAWL_MODELS` | unset | comma-separated models that Ctrl-P cycles through |
| `BAWL_THINK_BUDGET` | unset | `N`: send `custom_params: {thinking_budget: N}` (SGLang started with `--enable-strict-thinking` ends reasoning after N tokens) |
| `BAWL_THINK_MAX` | unset | `N`: a reply that has thought past N tokens is stopped, its reasoning so far stays in the history, and the next request asks the model to act without thinking (`enable_thinking: false`; the effort as `BAWL_REASONING` says) (opt-in; cut one first think from ~16 min to ~3 min on a 33B model) |
| `BAWL_THINKING` | on | `off`: every request sends `chat_template_kwargs: {enable_thinking: false}` (Nanbeige4.3, Qwen3.x templates), with the effort as usual (a template that raises on the pair: see `BAWL_REASONING`); faster, less deliberate |
| `BAWL_REPEAT` | on | `off`: a reply stuck repeating itself runs on to the token limit (`BAWL_MAX_TOKENS`). On, a reply whose reasoning or text ends with the same block of 200 bytes or more said at least 4 times back to back, over 4 KB or more (16 KB when it is made of a unit under 200 bytes, such as one line said over and over), is stopped before any tool call it would make, kept up to the block's first copy, and the model is told to go on (a loop in the reasoning: without thinking, as after `BAWL_THINK_MAX`); a third such reply in a row fails the run. A repeating bash call is also stopped if its command string already exceeds the Linux single argument limit, and any tool call once 256 KB of its arguments in a row are one block repeated exactly. The entire call batch is discarded |
| `BAWL_KEEP_REASONING` | on | send each turn's reasoning back as `reasoning_content`, so the model sees its own plan. Qwen3-style templates re-render every tool-call turn's reasoning into the prompt, so a long run carries all of it (two thirds of each request at medium effort). `N`: only the newest N turns' reasoning goes back (the older turns are rewritten, one short re-prefill per step); `0`: none |
| `BAWL_SWITCH_REASONING` | `keep` | what happens to earlier reasoning when `/model` or Ctrl-P switches models: `keep` sends it to the new model; `drop` strips `reasoning_content` from turns written before the switch (the session file keeps the text). A value other than `keep` or `drop` is exit 2. The default stays `keep` until a live switch A/B says otherwise |
| `BAWL_PLAN` | off | `on`: the bash tool takes `then`, the commands the model already knows it will run next, each with a guard on the result before it (`exit`, default 0; `contains`). bawl runs them after the call without another request while the guards hold, and stops at the first that does not ([using.md](using.md#planned-steps-bawl_plan)). Opt-in until an A/B shows it saves tokens without losing tasks |
| `BAWL_CHANGES` | off | `on`: after a command that is not read-only and not a background job, bawl appends the files it created, modified or deleted, and flags ones the model had read ([using.md](using.md#command-file-changes-bawl_changes)). Under `-p` the working directory is snapshotted only when this is on. `/undo` still tracks commands only in the TUI. Opt-in until an A/B shows it saves requests without losing tasks |
| `BAWL_VIEW` | `normal` | how much of the work shows: `compact`, `normal`, `detailed` or `behind` ([using.md](using.md#views)). Display only; `/view` and Ctrl-O change it in a session. `bawl -p` ignores it |
| `BAWL_THINK_VIEW` | the view's | how much reasoning shows: `peek` (whole sentences of it live, one more every 2 s at most, folded into one `thought` row when it answers), `full` (all of it, dimmed, kept in the scrollback) or `off` (the `thought` row only). Unset: `off` in the `compact` view, `peek` in `normal`, `full` in the others. Display only; `/think` changes it in a session, and Ctrl-O with the view |
| `BAWL_THINK_ROWS` | from the window | rows at most for the reasoning shown live in `peek`; unset, a sixth of the window's height, 3 to 8. `1`: one sentence at a time. `0`: the `off` view |
| `BAWL_DEBUG_KEYS` | unset | file to append every raw input chunk to, escaped (`\e` = Esc): shows exactly what the terminal sends on a keypress or paste |
| `BAWL_NOTIFY` | `15` | desktop notifications (`notify-send`): `off` sends none; `N`: the seconds a turn (or a background agent's run) must last before its end is notified. Only when nobody is looking: the TUI notifies a turn's end only after its terminal reported focus out; an approval question at once then, or after 30 s unanswered when the terminal sends no focus reports. A background agent notifies its question or a long run's end unless a bawl TUI reported focus in |
| `BAWL_COPY_SELECT` | on | `off`: text you highlight in bawl's terminal is not copied to the clipboard. On (Wayland with `wl-paste`, not under tmux, screen or zellij), bawl watches the PRIMARY selection with `wl-paste --primary --watch wc -c`, which hands bawl only each new selection's size, and copies (OSC 52, up to 256 KiB) a selection seen after its terminal reported focus in and before focus out; with no focus report yet, or after Ctrl-Z and `fg`, nothing is copied; see [using.md](using.md) |
| `BAWL_TOOL_DIR` | unset | where bawl finds desktop helpers (notify-send, wl-paste, wc, xclip) before /usr/local/bin, /usr/bin, /bin; never PATH, which sandboxed commands may write |
| `BAWL_TITLE` | on | `off`: leave the terminal's title alone |
| `BAWL_FULL` | unset | `1` starts in full-screen mode (same as `--full`) |
| `NO_COLOR` | unset | any value drops colors ([no-color.org](https://no-color.org)); bold and layout stay |

A numeric setting that is not a whole number (`BAWL_MAX_STEPS=many`; not `BAWL_NOTIFY`, which is then 15) is refused at start, exit 2,
like a bad `BAWL_MODE`; nothing runs.

## MCP servers

bawl can use the tools of [Model Context Protocol](https://modelcontextprotocol.io) servers that run
on this machine (stdio). Their config is the `mcpServers` shape that Claude Desktop, Cursor and
others use, so an existing one can be pasted as it is:

    {
      "mcpServers": {
        "github": {
          "command": "npx",
          "args": ["-y", "@modelcontextprotocol/server-github"],
          "env": { "GITHUB_PERSONAL_ACCESS_TOKEN": "..." }
        },
        "fs": { "command": "/usr/local/bin/mcp-fs", "args": ["/home/me/notes"] }
      }
    }

- **Where.** `$XDG_CONFIG_HOME/bawl/mcp.json`, else `~/.config/bawl/mcp.json` (a relative
  `XDG_CONFIG_HOME` is ignored, here and everywhere, as its specification says). `BAWL_MCP=FILE` reads
  that file instead; `BAWL_MCP=off` starts nothing. A project's `.agents/mcp.json` is not read, even
  with `--trust`: its servers would run the project's code as you, outside the sandbox, and the
  model's commands can change that code between sessions (`/mcp` says so when there is one).
- **Each server**: `command` (a program name, found on `PATH`, or an absolute path), `args`, `env`
  (added to bawl's environment; a `PATH` there is also where `command` is looked for), and
  `"disabled": true` to keep one without starting it; at most 256 `env` variables. A server runs in
  its config file's folder, with bawl's environment less the `BAWL_` variables, those that point code
  loading at a folder (`PYTHONPATH`, `NODE_OPTIONS`, `VIRTUAL_ENV`, `npm_config_*`, `UV_*`, `GIT_*`
  and others, listed in [safety.md](safety.md)) and any whose value names a place the model's
  commands can write; a `PATH` without those places; its temporary files in a folder of this run's
  own in `~/.local/state/bawl/sessions`; and caches of its own in `.../sessions/mcp-cache`
  (`XDG_CACHE_HOME`, `npm_config_cache`, `UV_CACHE_DIR`, `GOMODCACHE`, and the browser caches of
  puppeteer, Cypress, Selenium and Playwright): the first `npx -y` or `uvx` downloads its package
  there once. Its `env` can set any of these. Names are 1 to 32 letters,
  digits, `-` or `_`. Up to 16 servers. A `url` server (Streamable HTTP or SSE) is skipped with a note:
  bawl speaks stdio only for now.
- **Tools.** The model sees each tool as `SERVER__TOOL` (other characters become `_`, at most 64), with
  the server's description (up to 2 KB) and input schema as written. The servers' tools add at most
  32 KB to every request (about 8k tokens); tools past that, in config order and then each server's
  own order, are left out and `/mcp` says how many. A result's text parts go to the model as tool
  output (48 KB at most, the rest counted), an image part is attached as `read` attaches one, other
  parts are named.
- **When.** Servers start with bawl, while it asks the model server for its models; the first request
  waits for their answers (`BAWL_MCP_TIMEOUT` for initialize, as much again for the tool lists) and
  carries their tools from then on. A server that does not answer in time, exits, or sends what bawl
  cannot read, or that a message to was cut off, is stopped and noted once; the rest go on; past
  0.5 s bawl says which it waits for, and
  Ctrl-C goes on without them. A call that does not answer in time (lines that are not its answer do
  not count) stops the server, and the model is told; Esc or Ctrl-C stops a call
  (`notifications/cancelled`) and the server goes on. A server that is stopped or exits is not
  restarted in that session.
- **Approval.** Every call asks in every mode but Full access, plan included. With no
  terminal (`bawl -p`), no server starts unless the mode is Full access. See MCP servers in
  [safety.md](safety.md).
- **Logs.** A server's stderr goes to `~/.local/state/bawl/sessions/mcp-NAME.log` (appended to,
  emptied past 1 MB), never to the terminal. `/mcp` lists the servers, their state, tool counts and
  why one failed.
- **Not started**: in a subagent (the agent and advisor tools), under `BAWL_NETWORK=off`, and when a
  config, a program or its `#!` interpreter is somewhere the model's commands can write (as this
  session's sandbox sees it: see [safety.md](safety.md) for a server under another project), and
  while bawl's session folder is in a folder they can write (a project that is the home, a state
  folder under `/tmp`). The config is hidden from them: it holds tokens.
