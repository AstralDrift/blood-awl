# What bawl records and how to read it

Every session is one append-only file, `~/.local/state/bawl/sessions/<UTC start>-<pid>.jsonl`
(`$XDG_STATE_HOME/bawl/sessions/` when that is set), mode 0600, in a folder the model's commands
cannot see. `bawl log` reads them back; nothing is sent anywhere.

```
bawl log                  # every project's sessions, newest first (the newest 30)
bawl log yesterday        # also: today, 2026-12-11, --since 2026-12-01
bawl log --here           # only sessions started in this folder
bawl log -g "rm -rf"      # sessions where a prompt, reply, thought, call or output has the text
bawl log 3                # one session as a timeline: a number from the list,
bawl log 20261212-1614    #   the start of its name, or a file (a path with a /, or ending in .jsonl)
bawl log 3 --full         # whole thoughts, arguments and outputs (long ones are folded)
bawl log 3 --json | jq 'select(.type=="tool" and .status!="ok")'
bawl log --approvals      # approvals across saved sessions, candidates, -p refusals
bawl log --approvals DIR  # the same, from that folder of .jsonl files
```

The list shows, per session: when it started (your time zone), how long it spanned, the folder,
the model, prompts, tool calls, files written, tokens, the first prompt, and what went wrong, each
kind that happened: `[2 failed, 1 timed out, 1 refused, 1 declined, stopped mid-run]`. The timeline shows each prompt, each model reply with its thinking, each tool
call with its arguments, output, status and duration, every question bawl asked and the answer, and
ends with a summary (commands run and failed, refusals, approvals, network approvals, files
written, tokens) and where the time went: `time: model 2.6s (1.3s to first tokens) · tools 4.5s (4.1s waiting for you) · retry waits 3.0s · other 1.1s`. Retry waits (shown when there were some) run from a failed request's end to the next request; other is bawl itself, cutting context, anything not a request, a call or a retry wait. `first tokens unknown` when a reply was recorded without `ttft_ms` (before bawl kept it; an empty reply, `ttft_ms: null`, does not count), `first visible tokens` when a reply's reasoning was not streamed, and `other unknown` when a run has no end record (killed): its requests and calls count, its duration does not. A `/compact` typed between runs is in no run: its summary request (and any retry wait) shows on its own line, `outside runs: /compact summaries 3.0s`, not in model. `--json`: `model_ms`, `first_token_ms`, `tool_ms`, `approval_ms`, `retry_ms`, `other_ms`, `compact_ms` (`null` where the text says unknown). Plain text, no pager: pipe it. Colors only on a terminal, never with `NO_COLOR`.
Whatever a session holds is printed as text: a control character in it (an escape sequence in a
command's output, in a tool or model name) shows as `?` or a space and never reaches your terminal.
`--json` prints one object per session, or per event. A background agent's session is in the list
too, marked `[agent]`.

`bawl log --approvals [DIR]` reads every session in the usual folder, or in `DIR`.
`--here`, a day, `--since` and `-n` still narrow which files it opens.
It prints three sections.

1. **approvals.** Each `approval` record pairs with the tool call that follows it.
   Command calls group by prefix.
   The prefix is the same first word or two the TUI offers for `p`.
   File and guarded calls group by path pattern (`lib/a.zig` becomes `lib/*.zig`).
   Network calls group by host.
   Each group shows the count, the yes and no totals, and the median wait.
   Yes is `yes`, `always` or `prefix`.
   The header is the wait summed over those records.
2. **candidates.** A command prefix approved at least twice and never declined.
   A prefix allowed with `p` lasts one session.
   This list is the evidence for or against a saved per-project prefix list.
3. **`-p` refusals.** In a session whose `ui` is `print`, each call refused with `by`
   `no_terminal`, `mode`, `sandbox` or `env`, and the next call the model made.
   A refusal the model worked around stands out.
   The same "what followed" is what a desire-path report looks for.

The file holds two kinds of lines. **Messages** are the conversation as the model gets it (user,
assistant with its `reasoning_content` and `tool_calls`, tool results), unchanged since before
records. **Records** are what bawl knows about them: lines `{"awl":"<kind>","t":"<UTC time, ms>",…}`,
(the key is from when bawl was called awl)
written as each thing happens, one write each (a crash loses at most the line being written).
Records are never sent to the model. When the file cannot be made or written (no permission, a full
disk), bawl goes on and says once that the conversation is not being saved; a line the disk cut is
closed before the next one, and a record too long for its 64 KB buffer is left out, never cut.

Every kind of record, its fields and the values of `status` and `by`: [embedding.md](embedding.md#records).

**Stopped mid-run.** An `end` record is written when a run returns, Ctrl-C included. When bawl
itself is stopped during a run (killed, its terminal closed, the machine off) there is none, and
the call it was running has no result. `bawl log` shows each such call as `NO RESULT` (in `--json`:
`"status":"unfinished"`, `"t":null`), says `no end recorded for this run` where the run breaks off,
and marks the session `stopped mid-run` in the list. A session that is still running reads the same.
`bawl -c` (or `-r`) on such a session gives each of those calls a result saying bawl was stopped and
the call may have run in part, in the request only, and says how many; a tool result that answers
no open call (one written late by another bawl) is left out of the request. The file is unchanged.
Each bawl holds a lock on the session file it writes, so resuming one that another bawl still runs
is refused, with the pid of the bawl that holds it (from the kernel's lock table, btrfs
included; left out if it cannot be found). If that bawl is gone and a process it left
still holds the file, the note says so. A command bawl started keeps no copy of the lock, even one
that outlives a killed bawl. `/resume` on the conversation already open reloads it.

**Redacted.** Tool results are written after credentials in them are replaced with `[REDACTED]`
([safety.md](safety.md)); records pass through the same filter. The endpoint's scheme and host are
recorded; its path, its query and the key never, also when a server's error text quotes the key.
Your prompts, the model's replies and the commands it wrote are saved as they are: a key typed into
one is in the file. `bawl log` withholds the known shapes from everything it prints, sessions from
before redaction included (`BAWL_REDACT=off` shows them); a password or a URL with credentials has no
such shape and is shown.

**Not recorded.** The model's thinking when `BAWL_KEEP_REASONING=0` or when the reply was cut at
the token limit (bawl does not keep it in the message then, and there is no record for it); moving
a refused file to `.bawl-refused` and withholding a credential from a command (each is a sentence
in the tool result, not a field); the system prompt (only its size; AGENTS.md and skills change it); a reply
that was interrupted or failed mid-stream (its `request` record remains, its partial text does
not); what a command changed on disk (only `write` and `edit` are known); the end of a background
job (it is a line in the next tool result, not a record); your own `!` command (its output is in your
next prompt); the fresh-context note bawl sends after a reset (it is derived from the file); keys
you pressed, `/commands` other than `/mode`, `/network` and `/model`, and anything shown only on screen.

**Sessions from before records** (and ones written by other tools in the same format) still list,
show and resume: times read `--:--:--`, tokens `-`, and a call's status is read off its result
where the result's own wording settles it (`[exit N]`, `not run: …`, `The user declined…`).

**Retention.** Nothing is deleted: remove files under the sessions folder yourself
(`<name>.jsonl` and its `<name>.*` companions).

The line format, for programs that read session files: [embedding.md](embedding.md#the-session-file).

## ATIF

`python3 arena/atif.py SESSION.jsonl` writes one ATIF-v1.7 trajectory for that session:
agent `bawl` (version, commit, model, tool schemas), user and agent steps, tool calls matched to
results by the first unused message with the same id, per-step token metrics, and bawl records ATIF
has no field for in `extra`. Subagent sessions beside it are embedded. Harbor converts on the
host after a trial, so the converter is not in the bawl binary.
The Harbor adapter writes `trajectory.json` into the trial logs.
