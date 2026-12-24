# Size and speed

`./dev metrics` prints a row; the weekly round adds one, always from the same machine if it can. Times are in ms and
means of 200 runs; a turn is one model reply and one command in the sandbox. Lines have neither blanks nor comments,
nor the copied TLS package.

| Day | Commit | Binary, KB | `--version` | Full start | One turn | Idle, KB | Peak over 50 turns, KB | Lines | Lines of tests |
|---|---|---|---|---|---|---|---|---|---|
| 2026-12-24 | 3774013 | 3090 | 0.56 | 0.87 | 3.421 | 3164 | 3948 | 38812 | 48941 |

## Against awl, the Zig program it began as

Both measured on 2026-12-24 on the same 4-core cloud machine, three rounds, the Zig binary built as it was released.
Better is **bold**.

| | Blood Awl | awl 0.6.0 |
|---|---|---|
| Binary | 3.09 MB | **1.32 MB** |
| Binary, gzipped | 1.56 MB | **0.68 MB** |
| `--version` | 0.55 ms | **0.22 ms** |
| Full start without the network | **0.88 ms** | 1.07 ms |
| One turn | **3.4 ms** | 3.9 ms |
| Idle memory | 3.2 MB | **1.2 MB** |
| Peak over 50 turns | 3.9 MB | **2.1 MB** |
| One https request, the system's certificates loaded | 3.5 MB | **2.0 MB** |
| A key's echo, half of them within | 0.4 to 0.6 ms | 0.5 to 0.6 ms |
| Release build from nothing | **15 s** | 43 s |
| Release build after one changed file | **3 s** | 31 s |
| Lines of the program | 38,800 and 10,500 of TLS | **30,700**, TLS from Zig's library |
| Lines of unit tests | **31,900** | 7,400 |

So the Blood program is larger and takes about 2 MB more memory, does a turn a little faster, and is much quicker to
build. The budgets that `./dev check` holds (3 ms, 5 ms, 8 MB) are far from both.
