import glob
import sys

import yaml

ok = True
for f in sorted(glob.glob(r"F:\系统\Redmi Note 11T Pro+ GPU\.github\ISSUE_TEMPLATE\*.yml")):
    d = yaml.safe_load(open(f, encoding="utf-8"))
    good = True
    if "bug_report" in f:
        for k in ("name", "description", "body"):
            if k not in d:
                print("  MISSING %s" % k)
                good = False
        for i, b in enumerate(d.get("body", []), 1):
            if "type" not in b or "attributes" not in b:
                print("  body[%d] missing type/attributes" % i)
                good = False
            if b["type"] == "dropdown" and "options" not in b["attributes"]:
                print("  body[%d] dropdown without options" % i)
                good = False
    else:
        for k in ("blank_issues_enabled", "contact_links"):
            if k not in d:
                print("  MISSING %s" % k)
                good = False
    n = len(d.get("body", []))
    print(("  OK    " if good else "  BAD   ") + f.split("ISSUE_TEMPLATE")[-1] +
          ("  (%d items)" % n if n else ""))
    ok = ok and good

sys.exit(0 if ok else 1)
