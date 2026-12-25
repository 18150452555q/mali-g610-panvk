#!/usr/bin/env python3
"""Sanity-check every text file in the repo.

Three things have actually broken this repo, all of them encoding/line-ending related:

  * a *.ps1 saved as UTF-8 *without* BOM -> Windows PowerShell 5.1 reads it as ANSI, the
    Chinese garbles, and a multi-byte character can swallow a following quote, producing
    bogus "Missing closing '}'" parse errors;
  * a *.sh with CRLF endings -> the shebang line becomes "/system/bin/sh\\r" on Android;
  * a UTF-8 file round-tripped through a tool that guessed the wrong code page -> mojibake
    (and sometimes a lost newline, which silently merges two lines).

usage: python3 scripts/check_encoding.py [--fix-eol]
exit code 0 = clean, 1 = problems found
"""
import os
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)

TEXT_DIRS = ["module", "scripts", "docs", "src", "evidence", "patches",
             "驱动模块", "修复内存泄露", "一键部署"]
TEXT_ROOT_FILES = ["README.md", "THIRD_PARTY.md", "LICENSE", "校验和.txt",
                   ".gitattributes", ".gitignore"]
BINARY = (".zip", ".so", ".png", ".jpg", ".jpeg", ".webp")
LF_REQUIRED = (".sh", ".py", ".md", ".c", ".h", ".txt", ".prop", ".patch")
# Characters that only appear when UTF-8 was decoded as GBK and re-encoded.
# Written as \u escapes on purpose: literal ones would make this file flag itself.
MOJIBAKE = re.compile("[\ufffd\u951b\u93c0\u701b\u6d93\u9428\u95ad\u7460\u6d7c\u9365\u7ee0\u93c2]")


def collect():
    out = []
    for d in TEXT_DIRS:
        base = os.path.join(ROOT, d)
        if os.path.isfile(base):
            out.append(base)
            continue
        for r, dirs, names in os.walk(base):
            dirs[:] = [x for x in dirs if x != "__pycache__"]
            for n in names:
                out.append(os.path.join(r, n))
    for f in TEXT_ROOT_FILES:
        p = os.path.join(ROOT, f)
        if os.path.isfile(p):
            out.append(p)
    return out


def main() -> int:
    fix = "--fix-eol" in sys.argv
    problems = 0
    for f in collect():
        rel = os.path.relpath(f, ROOT)
        if f.endswith(BINARY):
            continue
        b = open(f, "rb").read()

        if f.endswith(".ps1"):
            if not b.startswith(b"\xef\xbb\xbf"):
                print("NO BOM (ps1, PS 5.1 will misparse it): %s" % rel)
                problems += 1
            if b.count(b"\r\n") != b.count(b"\n"):
                print("MIXED EOL (ps1): %s" % rel)
                problems += 1
            continue

        if f.endswith(".bat"):
            if b.count(b"\r\n") != b.count(b"\n"):
                print("MIXED EOL (bat): %s" % rel)
                problems += 1
            continue

        try:
            s = b.decode("utf-8")
        except UnicodeDecodeError as e:
            print("NOT UTF-8: %s (%s)" % (rel, e))
            problems += 1
            continue

        if MOJIBAKE.search(s):
            print("MOJIBAKE: %s" % rel)
            problems += 1

        if b"\r\n" in b and f.endswith(LF_REQUIRED):
            if fix:
                open(f, "wb").write(b.replace(b"\r\n", b"\n"))
                print("fixed CRLF -> LF: %s" % rel)
            else:
                print("CRLF (should be LF): %s" % rel)
                problems += 1

    print("\n%d problem(s)%s" % (problems, "" if problems else " -- clean"))
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())
