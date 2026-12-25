#!/usr/bin/env python3
"""How src/ is laid out, held here so that no text has to say it. Run from the repository root (tests/lint.sh does).

  namespace  src/NAME.blood and src/NAME_PART.blood are `namespace bawl.NAME`
  app first  `mut a: bawl.app.App` is a function's first parameter (after the receiver of a method)
  one error  a function fails with bawl.err.Err; src/tls.blood's private Why never leaves its file
  vendored   src/xtls_*.blood is what scripts/xtls-vendor.sh wrote (src/xtls.sha256), not edited by hand
"""
import glob
import hashlib
import os
import re
import sys

bad = []
files = [f for f in sorted(glob.glob("src/*.blood")) if f != "src/buildinfo.blood"]
own = [f for f in files if not f.startswith("src/xtls_")]
signatures = errors = 0
for f in own:
    text = open(f, encoding="utf-8").read()
    name = os.path.basename(f)[: -len(".blood")]
    m = re.search(r"(?m)^namespace ([\w.]+)", text)
    ns = m.group(1) if m else "none"
    part = ns[len("bawl."):] if ns.startswith("bawl.") else ""
    if not part or not (name == part or name.startswith(part + "_")):
        bad.append("%s has namespace %s: src/NAME.blood and src/NAME_PART.blood are bawl.NAME" % (f, ns))
    if name.endswith("_tests"):
        continue
    for m in re.finditer(r"(?m)^(?:pub |priv )?fn ([\w.]+)(?:<[^>\n]*>)?\(([^{]*)\{", text):
        signatures += 1
        line = text.count("\n", 0, m.start()) + 1
        before, app, _ = m.group(2).partition("mut a: bawl.app.App")
        if app and before.strip() and not ("." in m.group(1) and before.count(",") == 1):
            bad.append("%s:%d: %s takes `mut a: bawl.app.App` after another parameter: it comes first" % (f, line, m.group(1)))
    for m in re.finditer(r"\bfails \{ *([\w.]+)", re.sub(r"//.*", "", text)):
        errors += 1
        if m.group(1) != "bawl.err.Err" and (f, m.group(1)) != ("src/tls.blood", "Why") and not (ns == "bawl.err" and m.group(1) == "Err"):
            bad.append("%s fails with %s: the one error type is bawl.err.Err" % (f, m.group(1)))
want = {}
if os.path.exists("src/xtls.sha256"):
    want = dict(reversed(line.split()) for line in open("src/xtls.sha256"))
have = {f: hashlib.sha256(open(f, "rb").read()).hexdigest() for f in files if f not in own and not f.endswith("_tests.blood")}
for f in sorted(want.keys() | have.keys()):
    if want.get(f) != have.get(f):
        bad.append("%s is not what scripts/xtls-vendor.sh wrote: change the script's patches and run it" % f)
if signatures < 100 or errors < 10 or not want:
    bad.append("found %d functions, %d that fail and %d vendored files in src/: this check no longer reads the code" % (signatures, errors, len(want)))
print("\n".join(bad))
sys.exit(1 if bad else 0)
