#!/usr/bin/env python3
"""Assemble dist/PanVK_G610_一键部署包.zip — the "unzip and double-click" package.

Contents (all at the zip root, so the .bat works right after extraction):

    configure.ps1
    一键部署.bat
    一键部署说明.md
    panvk_g610_kernelsu_module.zip      driver
    idroid_reap_kernelsu_module.zip     session reaper (independent module)
"""
import hashlib
import os
import stat
import sys
import zipfile

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
DIST = os.path.join(ROOT, "dist")
OUT = os.path.join(DIST, "PanVK_G610_一键部署包.zip")

FILES = [
    (os.path.join(HERE, "configure.ps1"), "configure.ps1"),
    (os.path.join(HERE, "一键部署.bat"), "一键部署.bat"),
    (os.path.join(HERE, "一键部署说明.md"), "一键部署说明.md"),
    (os.path.join(DIST, "panvk_g610_kernelsu_module.zip"), "panvk_g610_kernelsu_module.zip"),
    (os.path.join(DIST, "idroid_reap_kernelsu_module.zip"), "idroid_reap_kernelsu_module.zip"),
]


def main() -> int:
    for src, _ in FILES:
        if not os.path.isfile(src):
            sys.exit("missing: %s (build the modules first: python3 module/build_module.py)" % src)

    if os.path.exists(OUT):
        os.remove(OUT)
    with zipfile.ZipFile(OUT, "w", zipfile.ZIP_DEFLATED, compresslevel=9) as z:
        for src, name in FILES:
            zi = zipfile.ZipInfo(name)
            zi.date_time = (2026, 12, 25, 0, 0, 0)
            zi.external_attr = (stat.S_IFREG | 0o644) << 16
            zi.compress_type = zipfile.ZIP_DEFLATED
            with open(src, "rb") as f:
                z.writestr(zi, f.read())

    print("wrote %s (%d bytes)" % (OUT, os.path.getsize(OUT)))
    for i in zipfile.ZipFile(OUT).infolist():
        print("  %-38s %10d" % (i.filename, i.file_size))
    print("sha256 %s" % hashlib.sha256(open(OUT, "rb").read()).hexdigest())
    return 0


if __name__ == "__main__":
    sys.exit(main())
