# Defects of the Zig program found while porting it

For the awl project: every place where the port to Blood ran into a mistake in `src/*.zig` (version
0.6.0, this repository's copy). The port copies the Zig program, so it has them too unless the last
column says otherwise. When a fix lands in awl, bring the changed Zig files here first, then port the
change and its test.

**How sure**: *run* = reproduced with the Zig code or the released binary; *read* = found by reading
only, so check it first.

## Safety and secrets

| Where | What happens | How sure | In the port |
|---|---|---|---|
| ui.zig:3432-3457, 2934 | `note`, `warn`, `err` and `raw` print their text with its control bytes. A path the model chose reaches them, for one in "... is too large for /undo" (tools.zig:332), so the model can send escape sequences to the user's terminal. | run | same |
| wrap.zig:191 `flush` | A color sequence of more than 96 bytes in one word is copied past the end of `style`, over other memory. The note above gets there: `write` with a path that holds `ESC [`, 300 digits and `m`. | run | not kept, no overflow |
| undo.zig:883 | /undo puts a file that a command deleted back as 0644 or 0755: a deleted 0600 file becomes readable by others. | read | same |
| llm.zig:377 | "the server sent no event stream (not SSE): ..." is cut at 200 bytes before the key is masked: a key quoted across the cut is partly shown. | read | same |
| quota.zig `failure` | Google's error text is printed without masking keys. | read | same |
| mcp.zig:1017, 1051, 1053 | The 48 KB limit on a tool server's result covers its text only: an error message, a resource's or a link's address reaches the model at any length. | read | same |
| auth.zig:78 | `AWL_KEY_CMD` prints into the buffer the key in use points to. A refetch that prints something and then fails leaves a damaged key, a line break included. | run | the old key stays |
| sandbox.zig:2720-2725 | After a sandbox start that was retried, the first watcher keeps running and `stop()` never ends it. | read | same |
| sandbox.zig:2601-2609, 2971 | The same retry closes one descriptor twice and leaks another. | read | avoided |
| tools.zig:1358, 3141-3144 | A notice about a job or an agent cuts the command or prompt at 60 bytes without masking the cut: a key there shows its first half. | read | same |
| dns.zig:47-62 | Of a reply only the 16-bit id is checked, not the sender or the question. | read | same |

## Crashes, hangs and memory errors

| Where | What happens | How sure | In the port |
|---|---|---|---|
| quota.zig:393 | `awl quota` ends with a segmentation fault when Google reports no use in the period (`1..n` with n = 0). | run | shows zeros |
| dash.zig:1447 | Previewing a session whose first line names no folder, with a tool call that has a path or a command, ends awl with a segmentation fault (an empty text is searched for). | run | paths shown unchanged |
| screen.zig:460 `at` | A press or drag after lines were cut away and before the next draw reads past `starts` and `text`. | run (Debug) | selects nothing |
| ui.zig:1841, 1876 | Broken UTF-8 that swallows a `*` in a table cell makes a width wrap below zero; the loop then runs about 2^64 times. | run | same |
| ui.zig `rowEnd`, `askWords` | A question in a window of about 3 columns with a wide character in its text never ends. | run | same |
| ui.zig:438-448 `Gist.char` | Broken UTF-8 with no place to cut writes past the array. | read | bytes left out |
| ui.zig:1144, 1157 | A window of one row prints `ESC[18446744073709551615A`. | run | same |
| ui.zig:691 | `setThink` after `newTurn` during an open thought slices out of range. No caller found. | read | same |
| lex.zig `next` | A line that ends in `/*` reads one byte past it. The byte is not used. | run | not read |
| dash.zig:636-637 | A deleted session's title is copied into 160 bytes; tabs and combining accents make up to 188. | read (the length: run) | kept whole |
| dash.zig:187 | A session file's name over 72 bytes runs past `sel_name_b`. | read | kept whole |
| image.zig:333-335 | A clipboard tool that closes its output and keeps running blocks awl past the time limit; Ctrl-C is not watched meanwhile. | read | same |
| auth.zig:162 | Ctrl-C before the key command has called `setsid` finds no group to kill; awl waits for the command. | read | same |
| undo.zig:98-103 | With the 512 MB undo log full, a record can be cut short; later reads run past the end. | read | same |
| agent.zig:2592 | A model name that is not UTF-8 and stays over 26 bytes after the cut makes a loop run backwards: `/usage` hangs. | read | no padding |
| agent.zig:869, 880 | With more than 16384 messages, `offs[i + 1]` is read one entry past the array. | read | ends at the buffer's end |
| agent.zig:758-819 | `elide` divides by zero on an empty conversation. No caller found that does it. | run | same |
| sandbox.zig:2816-2825 | A mount table over 16 MB is read for ever. | read | same |
| mcp `J.item`, llm `Says` | A JSON list closed by the wrong bracket reaches `unreachable`. | read | an error |

## Wrong results

| Where | What happens | How sure | In the port |
|---|---|---|---|
| undo.zig:286-291 | Two names are formatted into one buffer: git's index is written under a wrong name, is never handed to the next session, and each first snapshot reads everything again. | run | same |
| dash.zig:1424, 1612 | A NUL in the model's text splits the preview's entry and the next byte becomes its style: text of the model's can be shown as the user's words. | run | same |
| agents.zig:1077, dash.zig:727 | An awl killed in the middle of a turn shows as running, with a moving spinner, until its status file goes. | run (cause: read) | same |
| dash.zig:1151, 977 | A job's command of 296 or more spaces garbles the title row; under NO_COLOR details lose their dim style. | run | same |
| tui.zig:1223 | In a repository with no commit yet, `/diff` leaves out what is staged. | run | same |
| tui.zig:608 | The status line counts characters, not columns: wide ones push it past the row. | read | same |
| tui.zig:1097 | Escape pressed twice so fast that both arrive in one read is swallowed: the turn is not interrupted. | read | same |
| tui.zig:776 | Keys typed ahead are cut at 256 bytes, possibly inside an escape sequence. | read | same |
| tui.zig:2727-2729 | A stray first byte of a UTF-8 character takes the next 1 to 3 keys as text, Escape and Ctrl keys too. | run | same |
| tui.zig:1907 | Of several bytes a paste into the dashboard gives back at once, only the first is kept. | run | same |
| tui.zig:2875-2877 | An editor ended by a signal counts as success; a failed `fork` is reported as "exited with 0". | read | same |
| diff.zig:347 `Block.quiet` | In a change of more than 256 rows an added line can be compared with a deleted line of an earlier block and get "only spaces and tabs differ" wrongly. | run | same |
| log.zig:1368-1370 | Approvals without a key are stored under "?" and looked up under the empty key: the report repeats `?  1` rows. | run | same |
| quota.zig `into` | Names are stored cut at 120 bytes and compared whole: a longer model name gets a new row each time. | read | same |
| quota.zig `readQuotas` | `pageToken` goes into the address without encoding. | read | same |
| tls.zig:123-135 | After one time-out every later read failure is reported as a time-out until the next connect. | read | same |
| tls.zig:154-190 | A certificate bundle with only expired roots loads empty; "no CA bundle found" is never said. | read | same |
| session.zig:569, 401-408 | A view rebuilt from JSON has `"call":"todo {} "` with a space the live view does not have. | run | same |
| session.zig:47-50, 179-184 | A first line over 8192 bytes is cut and is no longer JSON; `newChild` can then leave an empty file behind. | run | same |
| session.zig:683-694 | For a very long path, two of `busyNote`'s texts leave out the advice. | run | same |
| agents.zig:993 | A title from a prompt with leading spaces keeps them and loses as many characters at its end. | run | same |
| agents.zig:130, 654-655 | A text cut at its limit can end in half a character. | run | same |
| agents.zig:982 | A folder path over 300 bytes is cut: its sessions are never found by folder. | run | same |
| agents.zig:361, 1059, 1091 | An inbox over 4 MB loses the rest; past 256 agents, finished ones can be announced twice; a failed write leaves a `.tmp` file. | read | same |
| agy.zig:52-55 | `why_not` keeps the reason of a skipped first candidate when a later one is used. | read | same |
| agent.zig:3097-3193 | A forced compaction can replace 0 messages and still add its note: the conversation grows, it says "compacted: 0 older messages replaced", and the run then fails. | run | same |
| agent.zig:2347, 2354, 2373, 2379, 2385 | `attempt -|= 1; continue` at attempt 0 ends at 1: a refreshed token or a dropped image uses up a retry, and the next wait starts at 2 s. | read | same |
| agent.zig:1257, 1276 | When a "too long" refusal leads to a summary request that fails too, the error shown is the summary's. | read | same |
| agent.zig:2081, 2857, 3032 | Sums and products of a server's token counts wrap: about 2^64 input tokens pass the "prompt too long" check, and huge counts or windows give a wrong answer. | run | same |
| agent.zig:951-954 | With a note waiting, note and prompt together are cut at 128 KB: the end of a long prompt of the user's is lost without a word. | read | same |
| agent.zig:940-948 | With a mode note set, waiting notes over 64 KB are cut without a word. | read | same |
| agent.zig:3300-3322 | A session line over 1 MB (an image) ends the search for a model switch: after a resume the old model's reasoning can be sent to the new one. | read | same |
| tools.zig:3834 | After a plan-mode or network command, "a process it started in the background still has this output open" can appear although the command started nothing. | run | same |
| tools.zig:1636, 1642 | `fetch`: a redirect to `HTTP://...` in capitals ends in "not an http:// or https:// URL"; one to another scheme (`ftp://x/`) is taken for a relative path. | run | same |
| tools.zig:1867 | A missing required field of fetch, advisor or agy is reported as "a field has the wrong type". | run | same |
| tools.zig:2519-2522, 2480-2482 | When the last step of a write fails, the message names the error of an earlier call: writing over a folder says `NOTDIR`. | run | same |
| tools.zig:2479 | With the sandbox off, a write through a link that leads nowhere says it worked, and makes the file `/nonexistent`. | run | same |
| tools.zig:2486 | Folders are made before the guarded check: a refused nested GEMINI.md leaves its new folder behind. | run | same |
| tools.zig:2287-2289 | `read` with limit 0 prints `[lines 1-0 of 5; use offset=1 to continue]`. | run | same |
| tools.zig:3583-3587, 3015-3017 | When `fork` fails, a pipe stays open. | read | same |
| tools.zig:1126-1157 | A subagent that fails to start leaves its new, empty session file. | read | same |
| mcp.zig:1120 | A server stopped before its child has called `setsid` gets no SIGTERM, only the SIGKILL a second later. | read | same |

Sums of numbers from a file or a server can overflow in many places (token counts, times). Zig's
release build wraps there; a safe build would stop. The port wraps on purpose.
