#!/usr/bin/env python3
"""Check that every relative link in every markdown file resolves.

GitHub renders these as clickable links, so a dead one is a visible defect. Skips http(s),
mailto and pure-anchor links; verifies the target file exists (an #fragment is checked only
for existence of the file, not the anchor).

usage: python3 scripts/linkcheck.py
exit code 0 = all good
"""
import os
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)

LINK = re.compile(r"\[[^\]]*\]\(([^)]+)\)")
SKIP_DIRS = {".git", "build", "__pycache__"}


def markdown_files():
    for r, dirs, names in os.walk(ROOT):
        dirs[:] = [d for d in dirs if d not in SKIP_DIRS]
        for n in names:
            if n.endswith(".md"):
                yield os.path.join(r, n)


def main() -> int:
    bad = 0
    checked = 0
    for md in markdown_files():
        base = os.path.dirname(md)
        text = open(md, encoding="utf-8").read()
        for m in LINK.finditer(text):
            target = m.group(1).strip()
            if target.startswith(("http://", "https://", "mailto:", "#")):
                continue
            # strip anchor and title
            target = target.split("#", 1)[0]
            target = target.split(" ", 1)[0]
            if not target:
                continue
            checked += 1
            # URL-decode a few things GitHub links use
            path = target.replace("%20", " ").replace("%E2%80%94", "—")
            full = os.path.normpath(os.path.join(base, path))
            if not os.path.exists(full):
                rel = os.path.relpath(md, ROOT)
                print("  BROKEN  %-46s -> %s" % (rel, target))
                bad += 1

    print("\n%d relative links checked, %d broken" % (checked, bad))
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
