#!/usr/bin/env python3
"""Assemble 一键部署/PanVK_G610_一键部署包.zip — the "unzip and double-click" package.

Contents (all at the zip root, so the .bat works right after extraction):

    configure.ps1
    一键部署.bat
    一键部署说明.md
    panvk_g610_kernelsu_module.zip      driver      (from 驱动模块/)
    idroid_reap_kernelsu_module.zip     reaper      (from 修复内存泄露/)

The modules are copied in, so the extracted package is self-contained.
"""
import hashlib
import os
import stat
import sys
import zipfile

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
ONE = os.path.join(ROOT, "一键部署")
DRV_DIR = os.path.join(ROOT, "驱动模块")
REAP_DIR = os.path.join(ROOT, "修复内存泄露")

FILES = [
    (os.path.join(ONE, "configure.ps1"), "configure.ps1"),
    (os.path.join(ONE, "一键部署.bat"), "一键部署.bat"),
    (os.path.join(ONE, "一键部署说明.md"), "一键部署说明.md"),
    (os.path.join(DRV_DIR, "panvk_g610_kernelsu_module.zip"), "panvk_g610_kernelsu_module.zip"),
    (os.path.join(REAP_DIR, "idroid_reap_kernelsu_module.zip"), "idroid_reap_kernelsu_module.zip"),
]
OUT = os.path.join(ONE, "PanVK_G610_一键部署包.zip")


def main() -> int:
    for src, _ in FILES:
        if not os.path.isfile(src):
            sys.exit("missing: %s (build the modules first: python3 module/build_module.py)" % src)

    if os.path.exists(OUT):
        os.remove(OUT)
    with zipfile.ZipFile(OUT, "w", zipfile.ZIP_DEFLATED, compresslevel=9) as z:
        for src, name in FILES:
            zi = zipfile.ZipInfo(name)
            zi.date_time = (2026, 12, 26, 0, 0, 0)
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
