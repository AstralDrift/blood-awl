#!/usr/bin/env python3
"""What the instruction and maintainer text says about the tree is still true, and AGENTS.md stays small.

Run from the repository root (tests/lint.sh does). tests/textlint_test.sh feeds it each thing it
must reject. Seven rules, each one a failure agents and people met as stale prose:

  budget   AGENTS.md is at most CAP bytes. Every byte of it is in every agent's context on every
           turn; two ablations (arena/LOG.md 2026-12-09, 2026-12-25) found too little gain from more.
           A rule a check can hold goes in tests/lint.sh, not here.
  paths    a repository path in backticks (alone or as a word of a command), or a relative
           markdown link, leads to a file.
  settings an BAWL_* name is one src/ holds as a string (a setting that was renamed or removed).
  steps    `./dev X` names a command of ./dev.
  summary  docs/embedding.md's "Run summary" names every key src/summary.blood writes, and no other
           field: the table is the contract embedders read, and a field added in one place only
           is a silent break.

  headings a link to a #heading leads to one of that file.
  names    `NAME` in `src/FILE` is in that file, and what docs/known-defects.md has in backticks is in src/: the row of a defect that names
           code that is gone sends its reader nowhere.

A rule that finds nothing to check against (no setting in src/, no command in ./dev, no key in
src/summary.blood, or one of those files gone) fails: after a refactor it would otherwise pass
without checking anything.
"""
import glob
import os
import re
import sys

CAP = 128
# Text that tells an agent or a maintainer what to do. History (CHANGELOG.md, arena/LOG.md,
# arena/notes/) names things that are gone on purpose and is not checked.
FILES = ["AGENTS.md", "PLAN.md", "README.md", "arena/README.md", "arena/adapters/README.md"]
FILES += sorted(glob.glob("docs/*.md") + glob.glob(".agents/skills/*/SKILL.md"))
ROOTS = ("src/", "tests/", "scripts/", "arena/", "docs/", ".github/")
OUTPUT = ("arena/results", "arena/recordings")  # written by runs, named in .gitignore
# Named in a design that is not built: the file says so itself.
PROPOSED = {"BAWL_EXEC"}  # docs/nested-sandbox.md, option C
ELSEWHERE = {"docs/bawl.md"}  # a file of another project (Hearth), named in docs/nested-sandbox.md

bad = []
if os.path.exists("AGENTS.md"):
    n = os.path.getsize("AGENTS.md")
    if n > CAP:
        bad.append("AGENTS.md is %d B, over the %d B cap: move the rule into tests/lint.sh or a test" % (n, CAP))


def read(f):
    return open(f, encoding="utf-8").read() if os.path.exists(f) else ""


def headings(f):
    """The #names GitHub gives a file's headings."""
    seen, out = {}, set()
    for h in re.findall(r"(?m)^#{1,6} +(.+?) *#*$", re.sub(r"(?ms)^```.*?^```", "", read(f))):
        h = re.sub(r"\[([^\]]*)\]\([^)]*\)", r"\1", h)
        s = re.sub(r"[^\w\- ]", "", h.lower()).replace(" ", "-")
        out.add(s if s not in seen else "%s-%d" % (s, seen[s]))
        seen[s] = seen.get(s, 0) + 1
    return out


# Any helper may read a setting: what counts is the name as a string.
settings = set(re.findall(r'"(BAWL_[A-Z0-9_]+)"', "".join(read(f) for f in glob.glob("src/*.blood"))))
steps = {s for line in re.findall(r"^([a-z0-9_ |-]+)\)", read("dev"), re.M) for s in line.split(" | ")}
if not settings:
    bad.append('no BAWL_* setting found in src/ (this check looks for "BAWL_NAME" strings in src/*.blood)')
if not steps:
    bad.append("no command found in ./dev (this check looks for `name)` at the start of a line)")
settings |= PROPOSED

for f in FILES:
    if not os.path.exists(f):
        continue
    t = open(f, encoding="utf-8").read()
    here = os.path.dirname(f)
    words = set(w.lstrip("(") for span in re.findall(r"`([^`\n]+)`", t) for w in span.split())
    for p in sorted(words):
        if p.startswith(ROOTS) and not p.startswith(OUTPUT) and not re.search(r"[<>*?\[$…{]|NAME", p):
            # src/x.zig:12, :12:5, :3-9, #L12, and the punctuation of the sentence around it
            q = re.sub(r"(:\d+(-\d+)?(:\d+)?|#.*)$", "", p.rstrip("/.,:;)"))
            if not os.path.exists(q) and q not in ELSEWHERE:
                bad.append("%s names `%s`, which does not exist" % (f, q))
    for w, p in sorted(set(re.findall(r"`(\w+)`(?: is| lives)? in `((?:src|tests|scripts)/[\w./]+)`", t))):
        if os.path.isfile(p) and not re.search(r"\b%s\b" % w, read(p)):
            bad.append("%s says `%s` is in %s, which does not name it" % (f, w, p))
    for p in sorted(set(re.findall(r"\]\(([^)#\s]+)", t))):
        if "://" not in p and not p.startswith("mailto:") and not os.path.exists(os.path.normpath(os.path.join(here, p))):
            bad.append("%s links to %s, which does not exist" % (f, p))
    for p, h in sorted(set(re.findall(r"\]\(([^)#\s]*)#([^)\s]+)\)", t))):
        to = os.path.normpath(os.path.join(here, p)) if p else f
        if "://" not in p and to.endswith(".md") and os.path.exists(to) and h != "top" and h not in headings(to):
            bad.append("%s links to #%s, a heading %s does not have" % (f, h, to))
    for v in sorted(set(re.findall(r"\bBAWL_[A-Z0-9_]+\*?", t)) - settings):
        if v.endswith("*") and any(s.startswith(v[:-1]) for s in settings):  # `BAWL_SANDBOX_*`: a family
            continue
        bad.append("%s names %s, which src/ does not read" % (f, v.rstrip("*")))
    for s in sorted(set(re.findall(r"\./dev ([a-z0-9_][a-z0-9_-]*)", t)) - steps):
        bad.append("%s names `./dev %s`, which ./dev does not have" % (f, s))

source = "".join(read(f) for f in glob.glob("src/*.blood"))
for w in sorted(set(re.findall(r"`([A-Za-z_][\w.]*)`", read("docs/known-defects.md")))):
    if not re.search(r"\b%s\b" % re.escape(w), source):
        bad.append("docs/known-defects.md names `%s`, which is not in src/" % w)

doc, code = "docs/embedding.md", "src/summary.blood"
for f in (doc, code):
    if not os.path.exists(f):
        bad.append("%s is missing (the Run summary of %s is checked against the keys %s writes)" % (f, doc, code))
if os.path.exists(doc) and os.path.exists(code):
    m = re.search(r"(?ms)^## Run summary\n(.*?)(?=^## |\Z)", read(doc))
    sec = m.group(1) if m else ""
    keys = set(re.findall(r'\\"([a-z0-9_]+)\\":', read(code)))
    if not keys:
        bad.append('no summary key found in %s (this check looks for \\"key\\": in its strings)' % code)
    if not sec:
        bad.append('%s has no "## Run summary" section (the fields of %s are checked against it)' % (doc, code))
    for k in sorted(keys):
        if sec and not re.search(r"`%s\b" % k, sec):  # `exit`, or `timed_out: true`
            bad.append("%s writes \"%s\", which %s's Run summary does not name" % (code, k, doc))
    for k in sorted(set(re.findall(r"(?m)^\| `([a-z0-9_]+)` \|", sec)) - keys):
        bad.append("%s's Run summary lists `%s`, which %s does not write" % (doc, k, code))

for b in bad:
    print("textlint: " + b)
sys.exit(1 if bad else 0)
