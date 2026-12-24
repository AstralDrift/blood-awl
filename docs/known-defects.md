# Known defects

What is wrong and not fixed yet. A fix takes its row away and brings a test, and where the same mistake was made in
several places it changes the code so that it cannot be made again (as `src/text.blood` did for text that reaches the
terminal). *run*: reproduced; *read*: found by reading only, so check it first.

## Safety and secrets

| Where | What happens | How sure |
|---|---|---|

## Crashes, hangs and memory errors

| Where | What happens | How sure |
|---|---|---|
| ui | `setThink` after `newTurn` during an open thought slices out of range. No caller found. | read |

## Wrong results

| Where | What happens | How sure |
|---|---|---|
| tui | In a repository with no commit yet, `/diff` leaves out what is staged. | run |
| tui | Keys typed ahead are cut at 256 bytes, possibly inside an escape sequence. | read |
| tui | Of several bytes a paste into the dashboard gives back at once, only the first is kept. | run |
| tui | An editor ended by a signal counts as success; a failed `fork` is reported as "exited with 0". | read |
