<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/img/blood-owl-dark.svg">
  <img src="docs/img/blood-owl-light.svg" alt="" width="200" align="right">
</picture>

# Blood Awl

[![CI](https://github.com/AstralDrift/blood-awl/actions/workflows/ci.yml/badge.svg)](https://github.com/AstralDrift/blood-awl/actions/workflows/ci.yml)

**A small, sharp coding agent for the Linux terminal, written in [Blood](https://blood-lang.org).**

Describe a task to `bawl`. A language model reads your files, edits them and runs commands until it is done. You can
watch, steer or stop it at any time.

*An awl is the small pointed tool that leather harnesses are stitched with. This one is a harness for a language
model.*

- **Use the model you want.** bawl works with any OpenAI-compatible server: a model on your own GPU, or a hosted API.
- **Fewer questions.** Commands run in a sandbox, so bawl doesn't ask before each one. It asks when a command
  needs the network.
- **Little to install.** One program of 3 MB, plus bubblewrap for the sandbox. No telemetry.

## Install

Blood Awl is made for [Omarchy](https://omarchy.org) and is developed and tested on Arch Linux, x86_64. It needs
[bubblewrap](https://github.com/containers/bubblewrap):

    sudo pacman -S --needed bubblewrap

There is no release yet. Build it, with the set-up of [docs/development.md](docs/development.md#setup):

    ./dev build
    install -D blood-out/bawl ~/.local/bin/bawl

If your shell cannot find `bawl` afterwards, add `~/.local/bin` to your PATH.

**Coming from awl?** The first start copies awl's settings and sessions, and leaves awl's own as they are. Settings
named `AWL_...` still work ([docs/settings.md](docs/settings.md#coming-from-awl)).

## First session

**1. Tell bawl where your model is.** Skip this step if Omarchy Local AI is running: bawl finds it by itself.
For any other server, add these lines to your shell's startup file (`~/.bashrc`) and open a new terminal:

    export BAWL_URL=https://api.example.com  # or http://127.0.0.1:PORT for a local one
    export BAWL_KEY=your-api-key             # if the server wants one
    export BAWL_MODEL=your-model-name        # leave out for the server's first model

**2. Start bawl in your project:**

    cd my-project
    bawl

**3. Type what you want** and press Enter:

    › the tests in tests/test_api.py fail, find out why and fix it

| To | Do this |
|---|---|
| correct the model while it works | type and press Enter; it reads your message before its next step |
| stop it | press Esc |
| see every uncommitted change | `/diff` |
| put back the files the last turn changed | `/undo` |
| continue the conversation later | `bawl -c` |
| see all keys and commands | `/help` |

In a script or CI, `bawl -p "fix the failing test"` runs one task and exits. For containers, see
[running bawl in a benchmark or CI container](docs/safety.md#running-bawl-in-a-benchmark-or-ci-container).

## What the model may do

| Without asking | After asking you | Never, from a command |
|---|---|---|
| run commands that write in the project, `/tmp` and build caches | use the network, one command at a time | see the rest of your home folder: keys, documents, other projects |
| use git and your toolchains | edit `AGENTS.md` and other guarded files | write to other folders |
| start a dev server and use it in later commands | | change `.git/hooks` or `.git/config` |

- **To open another folder,** start bawl with `BAWL_SANDBOX_HOME=path` to let commands read it, or
  `BAWL_SANDBOX_WRITE=path` to let them write there too.
- **To be asked more, or less,** press Shift-Tab. It changes the mode: one asks before each edit and command, and
  Plan mode only reads. `/network on` stops the network questions for this session.
- **Keys and tokens** that bawl recognizes in a command's output become `[REDACTED]` before the model sees them.
- **If the sandbox cannot start,** bawl refuses the model's commands and says why.

The sandbox has limits:

- Commands run on the same Linux kernel as everything else, so a kernel flaw could let one out.
- Commands can read files outside your home folder, and `~/.cache`. If you start bawl in your home folder, they can
  read that as well.
- After the model has changed a repository, a git command you run there yourself can start programs that the
  repository's own configuration names.
- What the model reads is sent to the server you chose.

[docs/safety.md](docs/safety.md) has every rule, its limits and how it is tested.

## How it compares

Blood Awl began as [awl](https://github.com/AstralDrift/awl), which is written in Zig. It does the same work and is now a
project of its own. Both on the same machine:

| | Blood Awl | awl 0.6.0 |
|---|---|---|
| Program | 3.1 MB | **1.3 MB** |
| Memory, idle | 3.2 MB | **1.2 MB** |
| Memory, at most over 50 turns | 3.9 MB | **2.1 MB** |
| Start | **0.9 ms** | 1.1 ms |
| One turn, the model's time left out | **3.4 ms** | 3.9 ms |
| Build from nothing | **15 s** | 43 s |
| Build after a change | **3 s** | 31 s |
| Lines of unit tests | **31,900** | 7,400 |

[docs/metrics.md](docs/metrics.md) says how each was measured. Whether it solves as many tasks as awl has not been
measured. awl's own results against other agents are in [docs/comparison.md](docs/comparison.md).

## More

- **Use it:** [every key and command](docs/using.md), [settings and MCP servers](docs/settings.md),
  [what a session records](docs/log.md)
- **More than one model:** [ask a stronger one](docs/advisor.md), [hand tasks to Antigravity](docs/agy.md),
  [see your quota](docs/quota.md)
- **Build on it:** [run bawl from a program](docs/embedding.md), [develop bawl](docs/development.md),
  [benchmark a change](docs/benchmarks.md), [size and speed](docs/metrics.md), [cut a release](docs/releasing.md)
- **Follow it:** [changelog](CHANGELOG.md), [plan](PLAN.md)

## License

Copyright (c) 2026 AstralDrift. Blood Awl is under the [Open Together License 1.0](LICENSE): free for everyone, built for
open models. In short, and the license itself is what counts:

- **Everyone** may use, change, share and sell Blood Awl for free, for any purpose, at work too: people, companies, schools.
  You do not have to credit anyone in your product; pass the license on with Blood Awl.
- **AI labs whose models are all open** are welcome like everyone else. Open means that anyone can download the
  weights for free, run them and change them.
- **A model trained with Blood Awl**, by anyone, has to be open from the day it is offered to others, and its weights carry
  that duty with them, even if the lab is sold, turns for-profit or closes its other models. Using Blood Awl's work or its
  scores to teach a model is training. Writing code with Blood Awl or measuring a model with it is not.
- **AI labs that keep any model closed** need written permission to use Blood Awl, train on it or on what it writes, or
  build it into a product. That ends when they open their models. People who work there may use Blood Awl for themselves.
  Hugging Face has that permission, in the license itself. Without it, nobody may use Blood Awl on a closed lab's behalf or
  supply it with Blood Awl.
- **You can use Blood Awl with any lab's models.** That gives the lab no rights to Blood Awl, and your own code stays yours.

It is not an open source license as the Open Source Initiative defines one, because it treats closed labs
differently: Blood Awl is source-available. An AI lab that wants permission can [open an issue](https://github.com/AstralDrift/blood-awl/issues).

The parts that are other people's work, and their licenses: [THIRD-PARTY.txt](THIRD-PARTY.txt).
