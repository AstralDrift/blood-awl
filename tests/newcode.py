#!/usr/bin/env python3
"""What a branch adds to src/ that the next agent would copy. Usage: newcode.py BASE-COMMIT

  comments  no more comment lines than BASE has: a comment is where a shortcut gets its excuse, and the
            next agent takes both. A name, a type or a test says it instead. To write one, remove one
            from the code you change: one taken out where no code changed makes no room for another.
  dropped   no more errors thrown away (`let _ = try f()`, `catch { _ => {} }`) than BASE has: handle them.

Test files and the vendored TLS package (src/xtls_*) are not counted.
"""
import difflib
import glob
import pathlib
import re
import subprocess
import sys

DROPPED = re.compile(r"let _ = try\b|catch \{ [\w.]+(?: \{ \.\. \})? => (?:\{ *\}|\(\)) \}")


def split(line):
    """A line of Blood as (code, comment): strings and characters blanked in the code, "" for what it has not."""
    code = re.sub(r"""r#".*?"#|"(?:[^"\\]|\\.)*"|'(?:[^'\\]|\\.)*'""", lambda m: "s" * len(m.group()), line)
    at = code.find("//")
    return (code, "") if at < 0 else (code[:at], line[at:].strip())


def scan(files):
    comments, dropped = [], 0
    for name, text in files:
        for n, line in enumerate(re.sub(r'r(#+)"(?s:.*?)"\1', lambda m: "s" + "\n" * m.group().count("\n"), text).splitlines(), 1):
            code, c = split(line)
            dropped += len(DROPPED.findall(code))
            if c.strip("/! "):
                comments.append((c, f"{name}:{n}"))
    return comments, dropped


def git(*a):
    return subprocess.run(("git",) + a, capture_output=True, text=True, check=True).stdout


def ours(names):
    return sorted(f for f in names if f.endswith(".blood") and not f.endswith("_tests.blood") and not f.startswith("src/xtls_") and f != "src/buildinfo.blood")


def tidied(base, files):
    """Comments gone from where no code changed (a hunk of the diff without a code line), less those that only moved or changed."""
    gone, added = [], set()
    for hunk in re.split(r"(?m)^(?:@@ .*|diff --git .*)$", git("diff", "--no-ext-diff", "--no-renames", base, "--", *files))[1:]:
        lines = [(x[0], *split(x[1:])) for x in hunk.splitlines() if x[:1] in ("+", "-") and not x.startswith(("+++ ", "--- "))]
        minus, plus = ([c for s, _, c in lines if s == sign and c.strip("/! ")] for sign in "-+")
        added.update(plus)
        if not any(code.strip() for _, code, _ in lines) and len(minus) > len(plus):
            gone += [c for c in minus if c not in plus][: len(minus) - len(plus)]
    return [c for c in gone if not difflib.get_close_matches(c, added, 1, 0.8)]


base = sys.argv[1]
old, old_dropped = scan((f, git("show", f"{base}:{f}")) for f in ours(git("ls-tree", "-r", "--name-only", base, "src/").split()))
new, new_dropped = scan((f, pathlib.Path(f).read_text("utf-8")) for f in ours(glob.glob("src/**/*.blood", recursive=True)))
olds = ours(git("ls-tree", "-r", "--name-only", base, "src/").split())
away = tidied(base, olds) if set(c for c, _ in new) - set(c for c, _ in old) else []
bad = 0
if len(new) + len(away) > len(old):
    before = {c for c, _ in old}
    for c, where in new:
        if c not in before:
            print(f"{where}: {c[:90]}")
    print(f"src: {len(new)} comment lines, {len(old)} before this branch")
    for c in away:
        print(f"  makes no room, no code changed beside it: put back {c[:90]}")
    bad = 1
if new_dropped > old_dropped:
    print(f"src: {new_dropped} dropped errors (let _ = try, an empty catch), {old_dropped} before this branch: handle the error")
    bad = 1
if not bad:
    print(f"{len(new)} comment lines in src (before: {len(old)}), {new_dropped} dropped errors (before: {old_dropped})")
sys.exit(bad)
