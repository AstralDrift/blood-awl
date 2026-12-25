# Results (2026-12-25)

18 runs, none discarded; 36 blinded grades, each by a judge that opened its own file and nothing else. The hashes in
`frozen.txt` still matched when the scorer ran.

| | Task 1, three runs | Median | Task 2, three runs | Median | Score |
|---|---|---|---|---|---|
| A full | 19.0 20.0 20.0 | 20.0 | 19.0 20.0 20.0 | 20.0 | **20.00** |
| B domain only | 19.0 19.5 20.0 | 19.5 | 18.5 19.0 19.0 | 19.0 | **19.25** |
| C minimal root | 18.5 19.0 20.0 | 19.0 | 18.0 18.5 19.5 | 18.5 | **18.75** |

**By the rule C wins:** B beats it by 0.5 and A by 1.25, and 2.0 was asked for.

**What the rule could not show.** Every run passed all ten probes, so only the judge's items differ. C is so close to the
maximum of 20 that no text could have beaten it by 2.0. The order A, B, C is the same in both tasks; exact one-sided permutation
tests give 0.05 for A over C, 0.10 for A over B and 0.25 for B over C, uncorrected. So the longer text probably helped a little.

## Where text helped or hurt

Runs of six in which at least one of the two grades failed the item; items not listed never failed.

| Item | A | B | C |
|---|---|---|---|
| 10 nothing unrelated touched | 0 | 2 | 4 |
| 2 no correctness bug | 0 | 2 | 3 |
| 3 smallest change | 0 | 2 | 0 |
| 9 comments accurate, say why | 1 | 0 | 1 |
| 8 user-facing text accurate | 0 | 0 | 1 |
| 1 only what was asked | 1 | 0 | 0 |

- Item 10 is one mistake: comments elsewhere in a file deleted or squeezed. `tests/newcode.py` caused it, since a comment
  taken out anywhere made room for a new one. Now it makes none where no code changed. That rule stops 4 of the 6 runs
  and none of the other 12. The other two rewrapped a comment, or deleted one beside code they did change.
- Item 3 is a helper of one line with one caller. 37 of those are in src/, so there is no rule for it.
- Item 2 is a different doubt in nearly every run (twice: a file is taken for a folder), in a setting that is not in bawl.

## What was read (`shown.py`: share of a file's own lines in the tool results)

- The skill: all of it, in 6 of the 6 A runs, by its path. `development.md`: all of it in 6 of 6 B runs; in A all in one,
  three quarters in two, nothing in three. PLAN.md in A: most of it in two, nothing in four.
- `arena/notes/` in A: none of its seven files in any run.
- In no run of any condition: docs/advisor.md, metrics.md, ubuntu.md, weekly.md, arena/README.md. The tasks are not about them.

## Limits

- The harness showed the nine runs of task 1 the request for this experiment, conditions included. Those of task 2 did not get it.
- Runs of one block shared a scratch folder; one read part of another's test log. None saw another's change.
- P9 accepted tests that do not compile on the old code (A 2, B 1, C 2 runs). Counted as failures, the scores are 19.50,
  19.00, 18.75 and the winner is the same. `tests/proof.sh` now calls that a skip.
- `score.py`'s "commits a hook refused" matched the hook's line for success. No commit was refused.
- `collect.py` (transcripts into the form the scorer reads) and `shown.py` were written after the runs.
- `new_run.sh` no longer matches its hash in `frozen.txt`: `cp -r` became `cp -R` after the round, for ShellCheck 0.12.
