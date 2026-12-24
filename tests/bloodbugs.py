#!/usr/bin/env python3
"""Code that Blood compiles and then runs wrong, without a word: open issues of github.com/anomalyco/blood.

tests/lint.sh runs it on src/. It reads lines, not the program, so it finds the plain forms only. When an issue is
closed in a release bawl is on, its line here goes. Usage: bloodbugs.py FILE...
"""
import re
import sys

PLACE = r"([a-z_]\w*(?:\.\w+)*(?:\[[^\]]*\])?)"
BUGS = [
    (1215, "what the call writes to the place is lost", r"(?<![\w.])" + PLACE + r"\s*(?:[-+*/%&|^]|<<|>>)=\s*[^=].*\bmut \1(?![\w.\[])"),
    (917, "the first argument is read after the second changed it", r"\((?:[^()]*, )?(?!mut )([a-z_]\w*), [^()]*\w\((?:[^()]*, )?mut \1[,)]"),
    (1982, "the call changes a copy", r"\(.*\bmut (?:if|match)\b"),
    (3996, "the bounds check is skipped when the call fails", r"\w\[[^\]]+\]\s*(?:[-+*/%&|^]|<<|>>)\s*[\w.]+\([^{}]*\)\?"),
    (2768, "the text gets the whole list and then [0]", r'"(?:[^"\\]|\\.)*(?<!\$)\$[a-z_]\w*\['),
    (1770, "false for a NaN in a release build", r"<= 0\.0 \|\| .*<= 0\.0"),
    (3249, "wrong bits in a release build on x86-64", r"reverse_bits\(\)\.swap_bytes\(\)|swap_bytes\(\)\.reverse_bits\(\)"),
]
bad = 0
for name in sys.argv[1:]:
    text = open(name, encoding="utf-8").read()
    text = re.sub(r'r(#+)"(?s:.*?)"\1', lambda m: '""' + "\n" * m.group().count("\n"), text)
    for n, line in enumerate(text.splitlines(), 1):
        if line.lstrip().startswith("//"):
            continue
        code = re.sub(r'"(?:[^"\\]|\\.)*"', '""', line).split("//")[0]
        for issue, why, pattern in BUGS:
            if re.search(pattern, line if issue == 2768 else code):
                print(f"{name}:{n}: Blood issue #{issue}, {why}: {line.strip()[:100]}")
                bad = 1
sys.exit(bad)
