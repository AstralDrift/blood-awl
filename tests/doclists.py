#!/usr/bin/env python3
"""A list the docs copy from the code is the code's list: every item src/ has is named in the section that promises it.

Run from the repository root (tests/lint.sh does); --selftest takes each item out of its section in turn and expects a
complaint. On 2026-12-25 nine such copies had drifted (record kinds, `by`, `mode`, commands, hidden folders, ...). For a
new list add a line to RULES. A rule that finds no list or no section fails: it would check nothing.
"""
import re
import sys


def read(path):
    try:
        return open(path, encoding="utf-8").read()
    except OSError:
        return ""


def array(name):
    """The strings of `const NAME: [..] = [..]`, or of the first column when its items are pairs."""
    def get(src):
        m = re.search(r"const %s: [^\n=]*= \[(.*?)\]\n(?=\S|\n|$)" % name, src, re.S)
        body = m.group(1) if m else ""
        return [w for w in re.findall(r'\[\s*"([^"]+)"', body)] or re.findall(r'"([^"]+)"', body)
    return get


def tags(enum, *skip):
    """What ENUM.tag_name returns."""
    def get(src):
        m = re.search(r"pub fn %s\.tag_name\(.*?\n\}" % enum, src, re.S)
        return [w for w in re.findall(r'=> "([^"]+)"', m.group(0) if m else "") if w not in skip]
    return get


def found(pattern):
    return lambda src: sorted(set(re.findall(pattern, src)))


def commands(src):
    names = array("commands")(src)
    m = re.search(r"const commands: .*?\n\]", src, re.S)
    return names + [a for g in re.findall(r"also (/[a-z]+(?:, /[a-z]+)*)", m.group(0) if m else "") for a in g.split(", ")]


def keys(src):
    return sorted({k for row in array("help_keys")(src) for k in re.findall(r"(?:Ctrl|Alt|Shift)-\w+|Esc|Tab|Enter", row)})


def defaults(src):
    """BAWL_X with the number `num` falls back to; 0 stands for "off" in most rows and is left out."""
    return [(k, v) for k, v in re.findall(r'num\(mut a, "(BAWL_\w+)", \w+, ([1-9]\d*)\)', src)]


code = r"`%s`"  # the item alone in backticks
home = r"`~%s/?`"
path = r"`(?:[^`\n]*/)?%s/?`"  # guarded paths are written without their first /
word = r"(?<![A-Za-z_])%s(?![A-Za-z_])"
RULES = [  # (doc, heading or "" for what stands before the first ##, source file, its list, how an item is written)
    ("docs/embedding.md", "Records", "src/*", found(r'session\.event\(mut a, "([a-z_]+)"'), r"(?m)^\| `%s` \|"),
    ("docs/embedding.md", "Records", "src/tools.blood", tags("By", "none"), code),
    ("docs/embedding.md", "Records", "src/tools.blood", tags("Mode"), code),
    ("docs/embedding.md", "Records", "src/tools.blood", tags("Status"), code),
    ("docs/embedding.md", "Records", "src/agent.blood", tags("Outcome"), code),
    ("docs/embedding.md", "Environment", "src/sandbox.blood", array("env_deny"), word),
    ("docs/embedding.md", "Tool results", "src/tools.blood", array("arg_aliases"), code),
    ("docs/safety.md", None, "src/sandbox.blood", lambda s: [p[1:] for p in array("guarded")(s) if p != "/.git"], path),
    ("docs/safety.md", "Your home folder", "src/sandbox.blood", array("secrets"), home),
    ("docs/safety.md", "Your home folder", "src/sandbox.blood", array("caches"), home),
    ("docs/safety.md", "Your home folder", "src/sandbox.blood", array("host_caches"), home),
    ("docs/safety.md", "Your home folder", "src/sandbox.blood", array("configs"), home),
    ("docs/safety.md", None, "src/mcp.blood", lambda s: [w.rstrip("*") for w in array("loaders")(s) if w != "BAWL_"], r"`%s\*?`"),
    ("docs/safety.md", None, "src/mcp.blood", lambda s: [w.split("=")[0] for w in array("own_dirs")(s)], code),
    ("docs/using.md", "Commands", "src/tui.blood", commands, r"`%s(?: [^`]*)?`"),
    ("docs/using.md", "Keys", "src/tui.blood", keys, word),
    ("docs/using.md", "", "src/tools.blood", found(r'"function":\{"name":"([a-z_]+)"'), word),
]


def section(doc, heading):
    if heading is None:
        return doc
    if heading == "":
        return doc.split("\n## ")[0]
    m = re.search(r"(?ms)^(#+) %s\n(.*?)(?=^#{1,3} |\Z)" % re.escape(heading), doc)
    if m and len(m.group(1)) == 2:  # a ## section holds its ###
        m = re.search(r"(?ms)^(##) %s\n(.*?)(?=^#{1,2} |\Z)" % re.escape(heading), doc)
    return m.group(2) if m else ""


def main():
    import glob
    bad, items, selftest = [], 0, "--selftest" in sys.argv
    every = "".join(read(f) for f in sorted(glob.glob("src/*.blood")) if not f.endswith("_tests.blood"))
    for doc, heading, source, get, shape in RULES:
        src = every if source == "src/*" else read(source)
        have, text = list(dict.fromkeys(get(src))), section(read(doc), heading)
        where = doc + (" (%s)" % heading if heading else "")
        if not have or not text:
            bad.append("%s against %s: %s, so this rule checks nothing" % (where, source, "the list is not found" if text else "the section is not found"))
        for w in have:
            items += 1
            rx = shape % re.escape(w)
            if not re.search(rx, text):
                bad.append("%s does not name %s, which %s has" % (where, w, source))
            elif selftest and re.search(rx, re.sub(rx, "", text)):
                bad.append("selftest: %s without %s still passes" % (where, w))
    rows = read("docs/settings.md")
    numbers = defaults(read("src/main.blood"))
    if not numbers:
        bad.append("no numeric default found in src/main.blood")
    for k, v in numbers:
        items += 1
        if not re.search(r"(?m)^\| `%s` \| `?%s`? \|" % (k, v), rows):
            bad.append("docs/settings.md does not give %s the default %s, which src/main.blood has" % (k, v))
    for b in bad:
        print("doclists: " + b)
    if not bad:
        print("doclists: %d items of %d lists" % (items, len(RULES) + 1))
    sys.exit(1 if bad else 0)


main()
