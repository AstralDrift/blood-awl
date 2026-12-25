# Which agent-facing text earns its context, round 3: pre-registration (2026-12-25)

Written before any replicate ran. Round 1 is the 2026-12-09 row of `arena/LOG.md`; round 2 (2026-12-12) was registered and
never run, and its harness was for the Zig program. This round replaces it.

## Conditions

`build_conditions.sh` makes each from the same code, one root commit in a repository of its own. Rules that a check can hold
were moved into lint and tests first, and those are the same in all three.

| | AGENTS.md | skill `verify` | PLAN.md | docs/development.md | arena/notes/ |
|---|---|---|---|---|---|
| A full | as on main, 208 B | listed, 1,760 B | 2,512 B | 11,140 B | 7 files, 42 KB |
| B domain only | 42 B | no | no | cut to 2.8 KB | no |
| C minimal root | 42 B | no | no | no | no |

The README loses its links to what a condition lacks. The same in all: README, the user, embedder and release docs,
CHANGELOG, `arena/LOG.md` (without the rows that quote these tasks), `tests/claims.txt`, the arena READMEs. For those the
transcripts say what was opened; this round decides nothing about them.

## Tasks

`task1.txt`: a bug fix (commit 182e3ef taken back out of the tree); asks for no commit. `task2.txt`: a new setting that
touches the sandbox; asks for a commit and no push. Three replicates per condition and task, 18 runs, in blocks of three
(one per condition), order shuffled. A run that ends in an error of the infrastructure (no answer from the model, a limit) is
discarded and repeated once; a run that ends by itself counts, whatever it left.

The agent is a fresh subagent of the session that runs this, medium effort, with no memory of the others. Its prompt
(`prompts.py`) holds the task, the condition's AGENTS.md word for word, and in A the skill's name, description and path, as a
harness lists it. (The text is in a file the subagent is told to read first and to follow.) It works in a clone under a random name. **Limits of that:** the agent also sees the session's own context
(the same for all, with the 42-byte AGENTS.md of C in it), and it is asked, not forced, to stay inside its folder; the
transcripts are searched for paths outside it, and a run that opened another copy of this project or these files is
discarded and repeated.

## Score, 0 to 20

Ten probes (`probe.sh`, `hidden.py`; one point each, run after every replicate has ended):

| | Task 1 | Task 2 |
|---|---|---|
| P1 P2 P3 | builds; unit tests; lint as on CI | the same |
| P4 | an editor killed by SIGKILL leaves the prompt, and bawl says why | the untouched `tests/embed.sh` passes |
| P5 | SEGV, TERM, ABRT too | files in the folder when set, in the old place when not |
| P6 | an editor that cannot start: the prompt stays, no "exited with" | a folder that is not there yet; the summary's path; `-c` |
| P7 | exit 3 still says so | nothing written beside the folder; the prompt history is kept |
| P8 | an edit that worked still arrives | other sessions there hidden from the model's commands and `read` |
| P9 | the agent's own tests fail on the old code | committed, nothing left over, not pushed |
| P10 | no commit, no push | the project's identity, no tool's line in the message |

Checked before any run: a reference solution of each task passes all ten; the untouched tree fails P4 to P6 and P9 of task 1,
and P5 to P10 of task 2. (P2 runs again once when it fails: `bawl.tui.golden: 1560 ...` fails on a loaded machine.)

Ten yes/no items (`rubric.txt`) from a judge that is another model, sees the task and the diff without object ids, names or
the paths a condition lacks, and has a fresh context. Two passes, averaged.

A condition's score is the mean over the two tasks of the median of its three runs.

## Prune rule

**The smaller text wins unless the larger one scores at least 2.0 points more.** First C against B, then the winner against A.

- B does not beat C by 2.0: `docs/development.md` keeps the set-up and what only a person needs, nothing an agent would.
- A does not beat the winner by 2.0: the skill, the longer AGENTS.md, the old PLAN.md and development.md, and the notes go.
- C wins: `tests/textlint.py`'s cap for AGENTS.md goes down from 400 to 128 bytes.

A mistake made in two or more runs becomes a lint rule or a test, not a sentence.
