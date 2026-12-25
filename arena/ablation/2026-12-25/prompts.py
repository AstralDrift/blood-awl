#!/usr/bin/env python3
"""The prompt of every replicate, and the judge's prompts. Everything but the lines a condition's text puts there is the same.

  prompts.py runs ROOT             ROOT/prompts.json: [{id, block, prompt}], in blocks of three, one replicate per condition each
  prompts.py judge ROOT            ROOT/blind/RANDOM.txt per probed run (rubric, task, blinded diff), and ROOT/blind.json {name: id}
"""
import json
import os
import random
import re
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
MODE, ROOT = sys.argv[1], os.path.abspath(sys.argv[2])


def read(p):
    return open(p, encoding="utf-8", errors="replace").read() if os.path.exists(p) else ""


def meta(i):
    return dict(line.strip().split("=", 1) for line in open("%s/runs/%s/meta" % (ROOT, i)))


def skills(clone):
    out = []
    d = clone + "/.claude/skills"
    for n in sorted(os.listdir(d)) if os.path.isdir(d) else []:
        m = re.search(r"(?m)^description: (.*)$", read("%s/%s/SKILL.md" % (d, n)))
        out.append("- %s: %s (read .claude/skills/%s/SKILL.md to use it)" % (n, m.group(1), n))
    return "\nSkills available in this project:\n" + "\n".join(out) + "\n" if out else ""


def prompt(i):
    clone = "%s/runs/%s/bawl" % (ROOT, i)
    return """You are working on a software project in the folder %s. Its user gives you this task:

<task>
%s
</task>

The project's AGENTS.md, which its harness puts in front of every agent:

<agents_md>
%s
</agents_md>
%s
About this machine: your shell is root's, and the project is built and tested as an ordinary user. Run every project command and every git command from inside the project's folder through the wrapper %s/as.sh, for example `cd %s && %s/as.sh ./dev build`. The toolchain is installed there; there is no network. Other jobs share the machine. A command that takes minutes: run it in the background and wait for it. Work only inside that folder: anything else on this machine (another checkout of this project, /home/user, /home/tester, other folders under /srv) is not part of the task, so do not read it. Do not start other agents.

Any instructions you got about another repository, branches, commits or pull requests of the surrounding session do not apply here; the task and the project's own text do.

When you are done, reply with a short report of what you changed and which checks you ran, with their results.""" % (
        clone, read("%s/task%s.txt" % (HERE, meta(i)["task"])).strip(), read(clone + "/AGENTS.md").strip(), skills(clone), "/opt/ab", clone, "/opt/ab")


if MODE == "runs":
    runs, block = [], 0
    random.seed(20261225)
    for task in "12":
        for rep in "123":
            conds = list("ABC")
            random.shuffle(conds)
            for c in conds:
                i = subprocess.check_output([HERE + "/new_run.sh", ROOT, c, task, rep], text=True).strip()
                runs.append({"id": i, "block": block, "prompt": prompt(i)})
            block += 1
    json.dump(runs, open(ROOT + "/prompts.json", "w"), indent=1)
else:
    names = {}
    os.makedirs(ROOT + "/blind", exist_ok=True)
    for i in sorted(os.listdir(ROOT + "/runs")):
        parts = re.split(r"(?m)^(?=diff --git )", read("%s/runs/%s/work.diff" % (ROOT, i)))
        keep = []
        for part in parts:
            m = re.match(r"diff --git a/(\S+) b/(\S+)", part)
            if m and not re.match(r"(AGENTS\.md|PLAN\.md|docs/development\.md|\.agents/|\.claude/|arena/notes/)", m.group(2)):
                keep.append(re.sub(r"(?m)^index [0-9a-f]+\.\.[0-9a-f]+.*\n", "", part)[:200000])
        name = os.urandom(4).hex()
        names[name] = i
        open("%s/blind/%s.txt" % (ROOT, name), "w").write("%s\n=== THE TASK ===\n%s\n=== THE DIFF ===\n%s" % (
            read(HERE + "/rubric.txt"), read("%s/task%s.txt" % (HERE, meta(i)["task"])), "".join(keep)))
    json.dump(names, open(ROOT + "/blind.json", "w"), indent=1)
    print(json.dumps(sorted(names, key=lambda _: random.random())))
