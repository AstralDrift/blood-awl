# Known defects

Mistakes that came over with the port from Zig and are not fixed here yet, found while porting. The awl project
has the same list and fixes them there; a fix is brought over with its test, and its row goes. *run*: reproduced;
*read*: found by reading only, so check it first.


## Safety and secrets

| Where | What happens | How sure |
|---|---|---|
| ui | `note`, `warn`, `err` and `raw` print their text with its control bytes. A path the model chose reaches them, for one in "... is too large for /undo", so the model can send escape sequences to the user's terminal. | run |
| undo | /undo puts a file that a command deleted back as 0644 or 0755: a deleted 0600 file becomes readable by others. | read |
| llm | "the server sent no event stream (not SSE): ..." is cut at 200 bytes before the key is masked: a key quoted across the cut is partly shown. | read |
| quota `failure` | Google's error text is printed without masking keys. | read |
| mcp | The 48 KB limit on a tool server's result covers its text only: an error message, a resource's or a link's address reaches the model at any length. | read |
| sandbox | After a sandbox start that was retried, the first watcher keeps running and `stop()` never ends it. | read |
| tools | A notice about a job or an agent cuts the command or prompt at 60 bytes without masking the cut: a key there shows its first half. | read |
| dns | Of a reply only the 16-bit id is checked, not the sender or the question. | read |

## Crashes, hangs and memory errors

| Where | What happens | How sure |
|---|---|---|
| ui | Broken UTF-8 that swallows a `*` in a table cell makes a width wrap below zero; the loop then runs about 2^64 times. | run |
| ui `rowEnd` `askWords` | A question in a window of about 3 columns with a wide character in its text never ends. | run |
| ui | A window of one row prints `ESC[18446744073709551615A`. | run |
| ui | `setThink` after `newTurn` during an open thought slices out of range. No caller found. | read |
| image | A clipboard tool that closes its output and keeps running blocks awl past the time limit; Ctrl-C is not watched meanwhile. | read |
| auth | Ctrl-C before the key command has called `setsid` finds no group to kill; awl waits for the command. | read |
| undo | With the 512 MB undo log full, a record can be cut short; later reads run past the end. | read |
| agent | `elide` divides by zero on an empty conversation. No caller found that does it. | run |
| sandbox | A mount table over 16 MB is read for ever. | read |

## Wrong results

| Where | What happens | How sure |
|---|---|---|
| undo | Two names are formatted into one buffer: git's index is written under a wrong name, is never handed to the next session, and each first snapshot reads everything again. | run |
| dash | A NUL in the model's text splits the preview's entry and the next byte becomes its style: text of the model's can be shown as the user's words. | run |
| agents | An awl killed in the middle of a turn shows as running, with a moving spinner, until its status file goes. | run (cause: read) |
| dash | A job's command of 296 or more spaces garbles the title row; under NO_COLOR details lose their dim style. | run |
| tui | In a repository with no commit yet, `/diff` leaves out what is staged. | run |
| tui | The status line counts characters, not columns: wide ones push it past the row. | read |
| tui | Escape pressed twice so fast that both arrive in one read is swallowed: the turn is not interrupted. | read |
| tui | Keys typed ahead are cut at 256 bytes, possibly inside an escape sequence. | read |
| tui | A stray first byte of a UTF-8 character takes the next 1 to 3 keys as text, Escape and Ctrl keys too. | run |
| tui | Of several bytes a paste into the dashboard gives back at once, only the first is kept. | run |
| tui | An editor ended by a signal counts as success; a failed `fork` is reported as "exited with 0". | read |
| diff `Block.quiet` | In a change of more than 256 rows an added line can be compared with a deleted line of an earlier block and get "only spaces and tabs differ" wrongly. | run |
| log | Approvals without a key are stored under "?" and looked up under the empty key: the report repeats `? 1` rows. | run |
| quota `into` | Names are stored cut at 120 bytes and compared whole: a longer model name gets a new row each time. | read |
| quota `readQuotas` | `pageToken` goes into the address without encoding. | read |
| tls | After one time-out every later read failure is reported as a time-out until the next connect. | read |
| tls | A certificate bundle with only expired roots loads empty; "no CA bundle found" is never said. | read |
| session | A view rebuilt from JSON has `"call":"todo {} "` with a space the live view does not have. | run |
| session | A first line over 8192 bytes is cut and is no longer JSON; `newChild` can then leave an empty file behind. | run |
| session | For a very long path, two of `busyNote`'s texts leave out the advice. | run |
| agents | A title from a prompt with leading spaces keeps them and loses as many characters at its end. | run |
| agents | A text cut at its limit can end in half a character. | run |
| agents | A folder path over 300 bytes is cut: its sessions are never found by folder. | run |
| agents | An inbox over 4 MB loses the rest; past 256 agents, finished ones can be announced twice; a failed write leaves a `.tmp` file. | read |
| agy | `why_not` keeps the reason of a skipped first candidate when a later one is used. | read |
| agent | A forced compaction can replace 0 messages and still add its note: the conversation grows, it says "compacted: 0 older messages replaced", and the run then fails. | run |
| agent | `attempt -|= 1; continue` at attempt 0 ends at 1: a refreshed token or a dropped image uses up a retry, and the next wait starts at 2 s. | read |
| agent | When a "too long" refusal leads to a summary request that fails too, the error shown is the summary's. | read |
| agent | Sums and products of a server's token counts wrap: about 2^64 input tokens pass the "prompt too long" check, and huge counts or windows give a wrong answer. | run |
| agent | With a note waiting, note and prompt together are cut at 128 KB: the end of a long prompt of the user's is lost without a word. | read |
| agent | With a mode note set, waiting notes over 64 KB are cut without a word. | read |
| agent | A session line over 1 MB (an image) ends the search for a model switch: after a resume the old model's reasoning can be sent to the new one. | read |
| tools | After a plan-mode or network command, "a process it started in the background still has this output open" can appear although the command started nothing. | run |
| tools | `fetch`: a redirect to `HTTP://...` in capitals ends in "not an http:// or https:// URL"; one to another scheme (`ftp://x/`) is taken for a relative path. | run |
| tools | A missing required field of fetch, advisor or agy is reported as "a field has the wrong type". | run |
| tools | When the last step of a write fails, the message names the error of an earlier call: writing over a folder says `NOTDIR`. | run |
| tools | With the sandbox off, a write through a link that leads nowhere says it worked, and makes the file `/nonexistent`. | run |
| tools | Folders are made before the guarded check: a refused nested GEMINI.md leaves its new folder behind. | run |
| tools | `read` with limit 0 prints `[lines 1-0 of 5; use offset=1 to continue]`. | run |
| tools | When `fork` fails, a pipe stays open. | read |
| tools | A subagent that fails to start leaves its new, empty session file. | read |
| mcp | A server stopped before its child has called `setsid` gets no SIGTERM, only the SIGKILL a second later. | read |
