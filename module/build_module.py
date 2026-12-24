#!/usr/bin/env python3
"""Pack module/panvk_g610 into an installable KernelSU module ZIP.

Android unzip implementations treat a backslash in an entry name as a literal character, so a
ZIP made by PowerShell's Compress-Archive (which writes 'dir\\file') unpacks into flat, unusable
names.  This writes '/' separated entries and stores Unix modes in external_attr so the scripts
and the probe binaries keep their exec bit.

usage:
    python3 module/build_module.py [--driver PATH] [--tools DIR] [--out PATH]
"""
import argparse
import hashlib
import os
import stat
import sys
import zipfile

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
MOD = os.path.join(HERE, "panvk_g610")

EXEC = {"service.sh", "uninstall.sh", "lib.sh", "customize.sh", "panvkctl", "vkprobe", "vkclear", "idroid-reap.sh"}
# files that are generated into the module at pack time (not in git)
GENERATED = {"driver/libvulkan_panfrost.so", "bin/vkprobe", "bin/vkclear"}


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--driver", default=os.path.join(ROOT, "dist", "libvulkan_panfrost-mesa26.3.1-aarch64.so"))
    ap.add_argument("--tools", default=os.path.join(ROOT, "tools"))
    ap.add_argument("--out", default=os.path.join(ROOT, "dist", "panvk_g610_kernelsu_module.zip"))
    a = ap.parse_args()

    if not os.path.isfile(a.driver):
        sys.exit("driver not found: %s (see dist/ or docs/03)" % a.driver)

    entries = []  # (arcname, source-path)
    for root, dirs, names in os.walk(MOD):
        dirs.sort()
        for n in sorted(names):
            p = os.path.join(root, n)
            rel = os.path.relpath(p, MOD).replace(os.sep, "/")
            entries.append((rel, p))
    entries.append(("driver/libvulkan_panfrost.so", a.driver))
    for tool in ("vkprobe", "vkclear"):
        p = os.path.join(a.tools, tool)
        if os.path.isfile(p):
            entries.append(("bin/" + tool, p))
        else:
            print("warning: %s missing, the module's self-test will not work" % p)

    entries.sort(key=lambda t: (t[0] != "module.prop", t[0]))

    os.makedirs(os.path.dirname(os.path.abspath(a.out)), exist_ok=True)
    if os.path.exists(a.out):
        os.remove(a.out)
    with zipfile.ZipFile(a.out, "w", zipfile.ZIP_DEFLATED, compresslevel=9) as z:
        for rel, p in entries:
            mode = 0o755 if os.path.basename(rel) in EXEC else 0o644
            zi = zipfile.ZipInfo(rel)
            zi.date_time = (2026, 12, 25, 0, 0, 0)
            zi.external_attr = (stat.S_IFREG | mode) << 16
            zi.compress_type = zipfile.ZIP_DEFLATED
            with open(p, "rb") as f:
                z.writestr(zi, f.read())

    names = [i.filename for i in zipfile.ZipFile(a.out).infolist()]
    assert "module.prop" in names, "module.prop must be at the ZIP root"
    assert not any("\\" in n for n in names), "backslash in an entry name"

    print("wrote %s (%d bytes)" % (a.out, os.path.getsize(a.out)))
    for i in zipfile.ZipFile(a.out).infolist():
        print("  %-42s %10d  mode=%o" % (i.filename, i.file_size, (i.external_attr >> 16) & 0o777))
    print("sha256 %s" % hashlib.sha256(open(a.out, "rb").read()).hexdigest())
    return 0


if __name__ == "__main__":
    sys.exit(main())
