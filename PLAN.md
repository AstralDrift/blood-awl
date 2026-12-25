# Blood Awl: plan

What is not built yet, and why. Known mistakes: [docs/known-defects.md](docs/known-defects.md).

**Aim:** "Arch Linux for agents": a minimal base that gets real work done and is easy to build on. More tasks solved,
faster, on more models. Terminal-Bench 2.0 (`arena/tb.sh`) and our arena are the scoreboard; what their failure logs point
at comes first.

- awl's changes since the split ([docs/awl-watch.md](docs/awl-watch.md)): port what matters here too.
- Blood's TLS package is unaudited ([docs/safety.md](docs/safety.md)): follow its releases.
- `/undo` and the sandbox as models that a test walks, as `src/gate.blood` is.
- Decide the two builds still behind a switch, `--no-skills` and `--no-todo` (`scripts/build.sh`), by an A/B in the arena.
- Approve the network per host, only if per-call approval proves too coarse: a proxy in bawl, with a session allowlist.
- Limits on processes in bubblewrap: RLIMIT_NPROC counts every thread of the user even inside a user namespace, so a cap
  breaks commands or stops nothing. It takes cgroups.
- An Omarchy Local AI agent entry (`local-ai/agents/bawl`).
- MCP: Streamable HTTP; a trusted server's calls in Auto mode without asking; project configs (`.agents/mcp.json`), whose
  servers run the project's code and so need the sandbox, or a question at every start.
