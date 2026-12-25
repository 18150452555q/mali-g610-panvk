#!/usr/bin/env python3
"""Copy each module's sources next to its installable zip, so every folder is self-contained.

module/, src/ and patches/ stay the single source of truth; the 源码/ trees under
驱动模块/ and 修复内存泄露/ are generated copies. build_module.py calls this first, and
--check verifies the copies still match (useful before a commit / release).

usage:
    python3 scripts/sync_sources.py            # refresh the copies
    python3 scripts/sync_sources.py --check    # exit 1 if a copy is stale
"""
import filecmp
import hashlib
import os
import shutil
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)

# folder -> [(source path relative to repo root, destination subdir under 源码/)]
PLAN = {
    "驱动模块": [
        ("module/panvk_g610", "panvk_g610"),
        ("src/patch_driver.py", "src/patch_driver.py"),
        ("src/vkprobe.c", "src/vkprobe.c"),
        ("src/vkclear.c", "src/vkclear.c"),
        ("patches/0001-kbase-add-r32p1-UAPI-1.5-CSF-compat.patch",
         "patches/0001-kbase-add-r32p1-UAPI-1.5-CSF-compat.patch"),
    ],
    "修复内存泄露": [
        ("module/idroid_reap", "idroid_reap"),
    ],
}

SKIP = {"__pycache__", ".git"}


def walk_files(base):
    out = []
    for r, dirs, names in os.walk(base):
        dirs[:] = [d for d in dirs if d not in SKIP]
        for n in sorted(names):
            p = os.path.join(r, n)
            out.append(os.path.relpath(p, base).replace(os.sep, "/"))
    return sorted(out)


def sha(path):
    return hashlib.sha256(open(path, "rb").read()).hexdigest()


def sync_folder(folder, mapping, check_only):
    dest_root = os.path.join(ROOT, folder, "源码")
    stale = []

    expected = set()
    for src_rel, dst_rel in mapping:
        src = os.path.join(ROOT, src_rel.replace("/", os.sep))
        if not os.path.exists(src):
            print("  MISSING SOURCE: %s" % src_rel)
            stale.append(src_rel)
            continue
        if os.path.isdir(src):
            for rel in walk_files(src):
                expected.add(dst_rel + "/" + rel)
        else:
            expected.add(dst_rel)

    # anything in 源码/ that is no longer produced is stale
    if os.path.isdir(dest_root):
        for rel in walk_files(dest_root):
            if rel not in expected:
                stale.append("(extra) " + rel)

    for src_rel, dst_rel in mapping:
        src = os.path.join(ROOT, src_rel.replace("/", os.sep))
        if not os.path.exists(src):
            continue
        pairs = []
        if os.path.isdir(src):
            for rel in walk_files(src):
                pairs.append((os.path.join(src, rel.replace("/", os.sep)), dst_rel + "/" + rel))
        else:
            pairs.append((src, dst_rel))

        for s, d_rel in pairs:
            d = os.path.join(dest_root, d_rel.replace("/", os.sep))
            if check_only:
                if not os.path.isfile(d) or not filecmp.cmp(s, d, shallow=False):
                    stale.append(d_rel)
            else:
                os.makedirs(os.path.dirname(d), exist_ok=True)
                shutil.copyfile(s, d)
                # keep the exec bit for scripts/binaries
                if os.access(s, os.X_OK):
                    os.chmod(d, 0o755)

    if not check_only:
        # prune files that are no longer produced
        if os.path.isdir(dest_root):
            for rel in walk_files(dest_root):
                if rel not in expected:
                    os.remove(os.path.join(dest_root, rel.replace("/", os.sep)))
                    print("  pruned %s" % rel)
            # drop empty dirs
            for r, dirs, names in os.walk(dest_root, topdown=False):
                if not os.listdir(r) and r != dest_root:
                    os.rmdir(r)

    return stale


def main() -> int:
    check_only = "--check" in sys.argv
    failed = False

    for folder, mapping in PLAN.items():
        print("== %s/源码" % folder)
        stale = sync_folder(folder, mapping, check_only)
        if check_only:
            if stale:
                failed = True
                for s in stale:
                    print("  STALE: %s" % s)
            else:
                print("  up to date")
        else:
            n = len(walk_files(os.path.join(ROOT, folder, "源码")))
            print("  %d files copied" % n)

    if check_only and failed:
        print("\nsources out of date -- run: python3 scripts/sync_sources.py")
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
