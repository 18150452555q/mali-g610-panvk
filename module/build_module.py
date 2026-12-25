#!/usr/bin/env python3
"""Pack one (or both) module trees into installable KernelSU module ZIPs.

Android unzip implementations treat a backslash in an entry name as a literal character, so a
ZIP made by PowerShell's Compress-Archive (which writes 'dir\\file') unpacks into flat, unusable
names.  This writes '/' separated entries and stores Unix modes in external_attr so the scripts
and the probe binaries keep their exec bit.

Output goes straight into the folder users are told to open:

    panvk_g610.zip  -> 驱动模块/
    idroid_reap.zip -> 修复内存泄露/

usage:
    python3 module/build_module.py                  # build both
    python3 module/build_module.py --module idroid_reap
    python3 module/build_module.py --driver /path/to/libvulkan_panfrost.so
"""
import argparse
import hashlib
import os
import stat
import sys
import zipfile

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
DRIVER_DIR = os.path.join(ROOT, "驱动模块")
DRIVER = os.path.join(DRIVER_DIR, "libvulkan_panfrost-mesa26.3.1-aarch64.so")

MODULES = {
    "panvk_g610": {
        "outdir": DRIVER_DIR,
        "extra": {
            "driver/libvulkan_panfrost.so": DRIVER,
            "bin/vkprobe": os.path.join(ROOT, "tools", "vkprobe"),
            "bin/vkclear": os.path.join(ROOT, "tools", "vkclear"),
        },
        "required": ["module.prop", "service.sh", "uninstall.sh", "lib.sh", "bin/panvkctl"],
    },
    "idroid_reap": {
        "outdir": os.path.join(ROOT, "修复内存泄露"),
        "extra": {},
        "required": ["module.prop", "service.sh", "uninstall.sh", "action.sh",
                     "reap.sh", "watchdog.sh", "bin/reapctl"],
    },
}

EXEC = {
    "service.sh", "uninstall.sh", "lib.sh", "customize.sh", "action.sh",
    "reap.sh", "watchdog.sh", "panvkctl", "reapctl", "vkprobe", "vkclear",
}


def build(name, driver):
    spec = MODULES[name]
    moddir = os.path.join(HERE, name)
    outdir = spec["outdir"]
    out = os.path.join(outdir, "%s_kernelsu_module.zip" % name)

    entries = []
    for root, dirs, names in os.walk(moddir):
        dirs.sort()
        for n in sorted(names):
            p = os.path.join(root, n)
            rel = os.path.relpath(p, moddir).replace(os.sep, "/")
            entries.append((rel, p))

    for rel, src in spec["extra"].items():
        src = driver if rel.endswith("libvulkan_panfrost.so") and driver else src
        if not os.path.isfile(src):
            if name == "panvk_g610" and rel.startswith("bin/"):
                print("  warning: %s missing, the module's self-test will not work" % src)
                continue
            sys.exit("  missing %s for module %s" % (src, name))
        entries.append((rel, src))

    have = {rel for rel, _ in entries}
    for req in spec["required"]:
        if req not in have:
            sys.exit("  module %s is missing %s" % (name, req))

    entries.sort(key=lambda t: (t[0] != "module.prop", t[0]))

    os.makedirs(outdir, exist_ok=True)
    if os.path.exists(out):
        os.remove(out)
    with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED, compresslevel=9) as z:
        for rel, p in entries:
            mode = 0o755 if os.path.basename(rel) in EXEC else 0o644
            zi = zipfile.ZipInfo(rel)
            zi.date_time = (2026, 12, 26, 0, 0, 0)
            zi.external_attr = (stat.S_IFREG | mode) << 16
            zi.compress_type = zipfile.ZIP_DEFLATED
            with open(p, "rb") as f:
                z.writestr(zi, f.read())

    names = [i.filename for i in zipfile.ZipFile(out).infolist()]
    assert "module.prop" in names, "module.prop must be at the ZIP root"
    assert not any("\\" in n for n in names), "backslash in an entry name"

    print("wrote %s (%d bytes)" % (out, os.path.getsize(out)))
    for i in zipfile.ZipFile(out).infolist():
        print("  %-42s %10d  mode=%o" % (i.filename, i.file_size, (i.external_attr >> 16) & 0o777))
    print("  sha256 %s" % hashlib.sha256(open(out, "rb").read()).hexdigest())
    return out


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--module", default="all", choices=sorted(MODULES) + ["all"])
    ap.add_argument("--driver", default=DRIVER)
    ap.add_argument("--no-sync", action="store_true",
                    help="skip refreshing <module folder>/源码/ copies")
    a = ap.parse_args()

    # Keep the self-contained 源码/ copies in step with module/ before packing.
    if not a.no_sync:
        import subprocess
        subprocess.run([sys.executable, os.path.join(ROOT, "scripts", "sync_sources.py")],
                       check=False)

    names = sorted(MODULES) if a.module == "all" else [a.module]
    for n in names:
        print("== %s" % n)
        build(n, a.driver)
        print()
    return 0


if __name__ == "__main__":
    sys.exit(main())
