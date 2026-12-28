#!/usr/bin/env python3
"""Print the arena scoreboard for a results file (default: newest).

  arena/report.py [results.jsonl] [--accept]

--accept stores this run's per-harness medians as arena/baseline.json (t1/t2) or baseline-<tier>.json.
Medians use passing runs only (a timeout would otherwise dominate); pass is over all runs but
infra failures (a run that stalled or sent no model request: arena/stats.py), which are counted
apart. A metric more than 10% worse than the baseline is flagged only when the gap is also larger
than the run-to-run spread (median absolute deviation for medians, the minimum detectable effect
for the pass rate), so one slow run does not turn a cell red. Under the table: the frontier
score when two or more harnesses ran (arena/frontier.py), then each pass rate with its 95%
Wilson interval, and for every pair of harnesses, the tasks only one of them passed.
"""
import glob
import json
import os
import statistics
import sys

import stats
import frontier

ROOT = os.path.dirname(os.path.abspath(__file__))
files = [a for a in sys.argv[1:] if a.endswith(".jsonl")] or [max(glob.glob(os.path.join(ROOT, "results", "*.jsonl")))]
path = ", ".join(os.path.basename(f) for f in files)
rows, metas = [], []
for f in files:  # several files: their runs pooled, when they ran the same tier on the same model
    rs = [json.loads(l) for l in open(f)]
    metas += [r for r in rs if r.get("meta")]
    rows += [r for r in rs if not r.get("meta")]
meta = metas[0] if metas else {}
if len({(m.get("tier"), m.get("model"), m.get("recipe", "")) for m in metas}) > 1:
    sys.exit("report: these files ran different tiers or models; report them one at a time")
color = sys.stdout.isatty()
mac = meta.get("os") == "darwin"
detail = bool(meta.get("detail"))  # run.py --detail, and every run on a Mac
if mac:
    print("on a Mac. bawl runs its commands in its own sandbox, as shipped; with no terminal (-p) it refuses them the network, and its own")
    print("  fetch too, and they do not see your home folder. Pi has no sandbox, so the runner starts it (and any harness but bawl) under")
    print("  sandbox-exec: it writes only in its task folder, its own state folder and the temporary folders, cannot read ~/.ssh, ~/.aws,")
    print("  ~/.config/gh, the keychains and the like, nor the tasks' answers, and reaches only the model proxy on this machine. arena/macos.py has the list.")
    print("  the check of a run, which executes what the model wrote, runs under sandbox-exec as well, with no network")
    print(f"  a reply may have {meta.get('max_tokens')} tokens at most, for each harness alike")
    print(f"  memory is the resident size by {meta.get('memory_by')}, ten times a second (on Linux: /proc, fifty times): do not compare it with Linux numbers")
else:
    print("arena egress: host harnesses map github.com, raw.githubusercontent.com, huggingface.co, hf.co (and related hosts) to 127.0.0.1; a raw IP is not blocked")

# metric, label, format, lower-is-better
METRICS = [
    ("success", "pass", "{:.0%}", False),
    ("wall_s", "wall s", "{:.1f}", True),
    ("harness_s", "harness s", "{:.1f}", True),
    ("turns", "turns", "{:.0f}", True),
    ("prompt_tokens", "prompt tok", "{:.0f}", True),
    ("completion_tokens", "compl tok", "{:.0f}", True),
    ("first_prompt_bytes", "1st req B", "{:.0f}", True),
    ("peak_main_kb", "main MB", "{:.1f}", True),
    ("peak_tree_kb", "tree MB", "{:.1f}", True),
    ("cost", "cost $", "{:.4f}", True),
]


def scored(rs):
    """The runs that say something about the harness: all but infra failures. Maybe none."""
    return [r for r in rs if stats.failure_class(r) != "infra"]


def summarize(rs):
    out, spread = {}, {}
    rs = scored(rs) or rs
    ok = [r for r in rs if r["success"]] or rs
    for k, *_ in METRICS:
        vals = [float(r.get(k, 0) or 0) for r in (rs if k == "success" else ok)]
        out[k] = sum(vals) / len(vals) if k == "success" else statistics.median(vals)
        spread[k] = stats.mde(len(vals)) if k == "success" else stats.mad(vals)
    return out, spread


harnesses = list(dict.fromkeys(r["harness"] for r in rows))
summary, spread = {}, {}
for h in harnesses:
    summary[h], spread[h] = summarize([r for r in rows if r["harness"] == h])
unscored = [h for h in harnesses if not scored([r for r in rows if r["harness"] == h])]
tier = meta.get("tier", "t2")
hosted = meta.get("upstream", "").startswith("https")
if hosted:  # one baseline per hosted model, never mixed with the local Qwen numbers
    bpath = os.path.join(ROOT, f"baseline-{tier}-{meta.get('model', '?').split('/')[-1]}.json")
else:
    bpath = os.path.join(ROOT, "baseline.json" if tier in ("t1", "t2") else f"baseline-{tier}.json")
base = json.load(open(bpath)) if os.path.exists(bpath) and not (detail and not hosted) else {}

print(f"\n{meta.get('tier', '?')} on {meta.get('model', '?')} — {os.path.basename(path)} (medians; pass = rate)")
hdr = f"{'harness':8}" + "".join(f"{lab:>12}" for _, lab, _, _ in METRICS)
print(hdr)
print("-" * len(hdr))
for h in harnesses:
    line = f"{h:8}"
    for k, _, fmt, lower in METRICS:
        v = summary[h][k]
        shown = v / 1024 if k.endswith("_kb") else v
        cell = "-" if k == "success" and h in unscored else fmt.format(shown)
        b = base.get(h, {}).get(k)
        flag = ""
        if b:
            worse = (v - b) / b if lower else (b - v) / b
            if worse > 0.10 and abs(v - b) > spread[h][k]:
                flag = "!"
        cell += flag
        if flag and color:
            cell = f"\x1b[31m{cell:>12}\x1b[0m"
            line += cell
        else:
            line += f"{cell:>12}"
    print(line)

for h in unscored:
    print(f"\nWARNING: no run of {h} got going (no model request, or it stalled). This compares nothing with {h}: see the failures below.")
if len(harnesses) - len(unscored) > 1:
    frontier.print_scores([r for r in rows if r["harness"] not in unscored], meta)

print("\npass rate (95% Wilson interval; infra failures left out and counted apart)")
for h in harnesses:
    rs = [r for r in rows if r["harness"] == h]
    sc = scored(rs)
    k, n = sum(r["success"] for r in sc), len(sc)
    lo, hi = stats.wilson(k, n) if n else (0, 1)
    infra = len(rs) - len(sc)
    print(f"  {h:8} " + (f"{k}/{n} = {k / n:.0%}  ({lo:.0%} to {hi:.0%})" if n else "nothing to score") + (f"  infra {infra}" if infra else ""))
n_min = min((len(scored([r for r in rows if r["harness"] == h])) for h in harnesses), default=0)
if n_min:
    print(f"  with {n_min} runs per harness, gaps under {stats.mde(n_min):.0%} in pass rate are noise (5% test, 80% power)")

tasks = list(dict.fromkeys(r["task"] for r in rows))


def task_rate(h, t):
    rs = scored([r for r in rows if r["task"] == t and r["harness"] == h])
    return sum(r["success"] for r in rs) / len(rs) if rs else None


if len(harnesses) > 1:
    print("\npaired by task (a task counts for the harness that passed more of its runs)")
    for i, a in enumerate(harnesses):
        for b in harnesses[i + 1:]:
            pairs = [(task_rate(a, t), task_rate(b, t)) for t in tasks]
            pairs = [(x, y) for x, y in pairs if x is not None and y is not None]
            a_only = sum(x > y for x, y in pairs)
            b_only = sum(y > x for x, y in pairs)
            print(f"  {a} vs {b}: " + stats.verdict(a_only, b_only, a, b))

if len(harnesses) > 1:  # deepagents' harness comparison: tasks every harness passed, or every one failed, tell them nothing
    split = [t for t in tasks if len({task_rate(h, t) for h in harnesses} - {None}) > 1]
    if split and len(split) < len(tasks):
        print(f"\non the {len(split)} of {len(tasks)} tasks that split the harnesses")
        for h in harnesses:
            sc = scored([r for r in rows if r["harness"] == h and r["task"] in split])
            k, n = sum(r["success"] for r in sc), len(sc)
            print(f"  {h:8} {k}/{n} = {k / n if n else 0:.0%}")
        print("  (leaving out tasks all passed or all failed overstates the gaps; the full set above is the headline)")

# Efficiency against each task's expected count (arena/tasks/<id>/expected.json, written by
# arena/expected.py): pooled sum actual / sum expected over passing runs (deepagents' step_ratio),
# so the number reads the same whatever mix of short and long tasks a run had.
expected = {}
for t in tasks:
    ef = os.path.join(ROOT, "tasks", t, "expected.json")
    if os.path.exists(ef):
        expected[t] = json.load(open(ef))
if expected:
    print(f"\nagainst expected steps ({len(expected)} of {len(tasks)} tasks have expected.json; passing runs only; 1.00 = as expected)")
    for h in harnesses:
        ok = [r for r in rows if r["harness"] == h and r["success"] and r["task"] in expected]
        cells = []
        for key, label in (("turns", "turn ratio"), ("tool_calls", "call ratio")):
            exp = sum(expected[r["task"]].get(key, 0) for r in ok)
            if exp:
                cells.append(f"{label} {sum(r.get(key, 0) or 0 for r in ok) / exp:.2f}")
        print(f"  {h:8} " + ("  ".join(cells) if cells else "no passing runs"))

print("\nper task (passes / runs)")
w = max([8] + [len(h) + 2 for h in harnesses])
print(f"{'task':12}" + "".join(f"{h:>{w}}" for h in harnesses))
for t in tasks:
    cells = []
    for h in harnesses:
        rs = [r for r in rows if r["task"] == t and r["harness"] == h]
        cells.append(f"{sum(r['success'] for r in rs)}/{len(rs)}")
    print(f"{t:12}" + "".join(f"{c:>{w}}" for c in cells))
if detail:
    def per_s(tokens, seconds):
        return f"{tokens / seconds:.1f}" if seconds else "-"
    print("\nevery run (tokens read include cached ones: the model server had those from the request before)")
    print(f"{'task':12} {'harness':10} {'rep':>3} {'solved':>7} {'time':>8} {'requests':>9} {'read':>9} {'cached':>9} {'written':>8} {'read/s':>7} {'write/s':>7} {'cpu s':>7}")
    for r in sorted(rows, key=lambda r: (tasks.index(r["task"]), r["rep"], harnesses.index(r["harness"]))):
        t = f"{r['wall_s'] // 60:.0f}:{r['wall_s'] % 60:04.1f}"
        print(f"{r['task']:12} {r['harness']:10} {r['rep'] + 1:>3} {'yes' if r['success'] else 'infra' if stats.failure_class(r) == 'infra' else 'no':>7} {t:>8} {r['turns']:>9} "
              f"{r['prompt_tokens']:>9} {r['cached_tokens']:>9} {r['completion_tokens']:>8} "
              f"{per_s(r['prompt_tokens'] - r['cached_tokens'], r.get('read_s')):>7} {per_s(r['completion_tokens'], r.get('write_s')):>7} {r.get('cpu_s', 0):>7.1f}")
    print("  read/s, write/s: tokens per second at the model server. Where they differ much between runs, the times say less about the harness.")
    print("  cpu s: the harness and its commands, without the model server; what ran past a time limit is not all in it")
    for h in harnesses:
        rs = [r for r in rows if r["harness"] == h]
        print(f"  {h:10} solved {sum(r['success'] for r in rs)} of {len(rs)}, {sum(r['wall_s'] for r in rs) / 60:.1f} min, {sum(r['turns'] for r in rs)} requests, "
              f"{sum(r['prompt_tokens'] for r in rs)} tokens read, {sum(r['completion_tokens'] for r in rs)} written")
    if len(rows) < meta.get("total", 0):
        print(f"  NOT FINISHED: {len(rows)} of {meta['total']} runs. The totals are of different tasks where a harness is one run behind.")
    need = next(k for k in range(1, 99) if stats.sign_test(k, 0) < 0.05)
    print(f"\n{len(tasks)} task{'s' * (len(tasks) != 1)}, {meta.get('repeat', '?')} time{'s' * (meta.get('repeat') != 1)} each: so few show only large differences. One harness has to solve {need} tasks that the other fails,"
          f" and fail none\nthat it solves, before chance is unlikely (sign test, 5%). Anything less is no proof that one is better.")
if any(r.get("cost") for r in rows):
    print(f"\ntotal cost ${sum(r.get('cost', 0) or 0 for r in rows):.3f}, rate-limit retries {sum(r.get('retries', 0) for r in rows)}")
    from collections import Counter
    print("providers per run:", dict(Counter(",".join(r.get("providers", [])) or "?" for r in rows)))
fails = [r for r in rows if not r["success"]]
if fails:
    print("\nfailures")
    for r in fails:
        print(f"  {r['harness']:5} {r['task']:12} rep {r['rep']}  {stats.failure_class(r):8} {r.get('why') or ('timeout' if r['timed_out'] else '?')}")
    from collections import Counter
    for h in harnesses:
        c = Counter(stats.failure_class(r) for r in fails if r["harness"] == h)
        if c:
            print(f"  {h}: " + ", ".join(f"{n} {k}" for k, n in c.most_common()))
if any(r.get("switch_to") or r.get("tools_after") is not None for r in rows):
    print("\nswitch (before / after the proxy swapped the model)")
    print(f"{'harness':8} {'pass':>8} {'tools':>14} {'prompt tok':>18} {'cache miss':>14} {'refused':>12}")
    for h in harnesses:
        rs = [r for r in rows if r["harness"] == h]
        if not rs:
            continue
        def med(k):
            vals = [float(r.get(k, 0) or 0) for r in rs]
            return statistics.median(vals) if vals else 0
        print(f"{h:8} {sum(r['success'] for r in rs)}/{len(rs):<5} "
              f"{med('tools_before'):.0f}/{med('tools_after'):.0f}     "
              f"{med('prompt_before'):.0f}/{med('prompt_after'):.0f}        "
              f"{med('cache_miss_before'):.0f}/{med('cache_miss_after'):.0f}     "
              f"{med('refused_before'):.0f}/{med('refused_after'):.0f}")

print("\nmain MB = harness process only; tree MB = harness + its children (tools, workers). ! = >10% worse than baseline and past the run-to-run spread.")

if "--accept" in sys.argv and detail and not hosted:
    sys.exit("report: a run with --detail is compared with no baseline and makes none")
if "--accept" in sys.argv:
    base.update(summary)  # medians and pass rate only; the spread is recomputed from each run
    json.dump(base, open(bpath, "w"), indent=1)
    print(f"baseline updated: {', '.join(harnesses)}")
