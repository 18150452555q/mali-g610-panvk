#!/usr/bin/env python3
"""Regenerate 校验和.txt (sha256 of every released artifact) at the repo root.

usage: python3 scripts/checksums.py
"""
import hashlib
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)

TARGETS = [
    "驱动模块/panvk_g610_kernelsu_module.zip",
    "驱动模块/libvulkan_panfrost-mesa26.3.1-aarch64.so",
    "驱动模块/libvulkan_panfrost-f4343750-tiler16.so",
    "修复内存泄露/idroid_reap_kernelsu_module.zip",
    "一键部署/PanVK_G610_一键部署包.zip",
    "tools/vkprobe",
    "tools/vkclear",
    "tools/probe",
    "tools/csif",
    "tools/vkbench",
]

OUT = os.path.join(ROOT, "校验和.txt")


def main() -> int:
    lines = []
    missing = 0
    for rel in TARGETS:
        p = os.path.join(ROOT, rel.replace("/", os.sep))
        if not os.path.isfile(p):
            print("missing: %s" % rel)
            missing += 1
            continue
        h = hashlib.sha256(open(p, "rb").read()).hexdigest()
        lines.append("%s  %s" % (h, rel))

    with open(OUT, "w", encoding="utf-8", newline="\n") as f:
        f.write("# 发布产物的 sha256（%d 个）\n" % len(lines))
        f.write("# 校验：sha256sum -c 校验和.txt（在仓库根目录执行）\n")
        f.write("\n".join(lines) + "\n")
    print("wrote %s with %d entries" % (OUT, len(lines)))
    return 1 if missing else 0


if __name__ == "__main__":
    sys.exit(main())
