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
| ui | Broken UTF-8 that swallows a `*` in a table cell makes a width wrap below zero; the loop then runs about 2^64 times. | run |
| ui `rowEnd` `askWords` | A question in a window of about 3 columns with a wide character in its text never ends. | run |
| ui | A window of one row prints `ESC[18446744073709551615A`. | run |
| ui | `setThink` after `newTurn` during an open thought slices out of range. No caller found. | read |

## Wrong results

| Where | What happens | How sure |
|---|---|---|
| tui | In a repository with no commit yet, `/diff` leaves out what is staged. | run |
| tui | The status line counts characters, not columns: wide ones push it past the row. | read |
| tui | Escape pressed twice so fast that both arrive in one read is swallowed: the turn is not interrupted. | read |
| tui | Keys typed ahead are cut at 256 bytes, possibly inside an escape sequence. | read |
| tui | A stray first byte of a UTF-8 character takes the next 1 to 3 keys as text, Escape and Ctrl keys too. | run |
| tui | Of several bytes a paste into the dashboard gives back at once, only the first is kept. | run |
| tui | An editor ended by a signal counts as success; a failed `fork` is reported as "exited with 0". | read |
| diff `Block.quiet` | In a change of more than 256 rows an added line can be compared with a deleted line of an earlier block and get "only spaces and tabs differ" wrongly. | run |
