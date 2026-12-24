#!/usr/bin/env bash
# Package an already-built arm64 libvulkan_panfrost.so.
#
# usage: pc_package_existing.sh /path/to/libvulkan_panfrost.so [NOTICE.txt]
# Output (default under ./out, override with PANVK_OUT=DIR):
#   libvulkan_panfrost.so
#   PanVK_Driver-vendor-lib64.zip       vendor/lib64/libvulkan_panfrost.so (requested layout)
#   mali-panvk-<version>-<commit>.zip   adrenotools-style zip: meta.json + libvulkan_panfrost.so + NOTICE.txt
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SO="${1:-}"
NOTICE="${2:-}"
OUT="${PANVK_OUT:-$HERE/out}"

if [ -z "$SO" ] || [ ! -s "$SO" ]; then
   echo "usage: $0 /path/to/libvulkan_panfrost.so [NOTICE.txt]" >&2
   exit 1
fi

mkdir -p "$OUT"
cp -f "$SO" "$OUT/libvulkan_panfrost.so"

# 1) The requested Android-root-style zip: vendor/lib64/libvulkan_panfrost.so
python3 - "$SO" "$OUT/PanVK_Driver-vendor-lib64.zip" <<'PY'
import os, sys, zipfile
so, out = sys.argv[1], sys.argv[2]
with zipfile.ZipFile(out, 'w', zipfile.ZIP_DEFLATED) as z:
    z.write(so, 'vendor/lib64/libvulkan_panfrost.so')
print('wrote %s (%s entries)' % (out, 'vendor/lib64/libvulkan_panfrost.so'))
PY

# Find NOTICE.txt in the usual places if not passed.
if [ -z "$NOTICE" ]; then
   for cand in \
      "$HERE/work/panvk/android/NOTICE.txt" \
      "$HERE/../panvk/android/NOTICE.txt" \
      "$HERE/../idroid/work/src/panvk/android/NOTICE.txt"; do
      if [ -s "$cand" ]; then NOTICE="$cand"; break; fi
   done
fi

# 2) Adrenotools-style package (the format launchers like Winlator/Bannerlator and the
#    fork's own build.sh use; iDroid uses the same lib with its own APK packaging).
if [ -n "$NOTICE" ] && [ -s "$NOTICE" ]; then
   PKG="$HERE/work/panvk/android/package.py"
   if [ -f "$PKG" ] && python3 "$PKG" "$SO" "$OUT"; then
      :
   else
      echo "pc_package_existing.sh: package.py unavailable or failed; writing a minimal adrenotools zip" >&2
      VERSION="27.0.0-devel"
      if [ -f "$HERE/work/panvk/VERSION" ]; then VERSION="$(cat "$HERE/work/panvk/VERSION")"; fi
      python3 - "$SO" "$NOTICE" "$OUT/PanVK_Driver-adrenotools.zip" "$VERSION" <<'PY'
import json, os, sys, zipfile
so, notice, out, version = sys.argv[1:5]
meta = {
    'schemaVersion': 1,
    'name': 'PanVK Mali Bifrost and Valhall (kbase) (Mesa %s-f434375)' % version,
    'description': 'PanVK for Mali Bifrost and Valhall GPUs on the stock Arm kbase kernel driver, based on Mesa %s (r32p1 UAPI 1.5 compatible build).' % version,
    'author': 'JimVulkan',
    'packageVersion': 1,
    'vendor': 'Mesa',
    'driverVersion': 'Vulkan 1.4.0',
    'minApi': 31,
    'libraryName': 'libvulkan_panfrost.so',
}
with zipfile.ZipFile(out, 'w', zipfile.ZIP_DEFLATED) as z:
    z.writestr('meta.json', json.dumps(meta, indent=2) + '\n')
    z.write(so, 'libvulkan_panfrost.so')
    z.write(notice, 'NOTICE.txt')
print('wrote %s' % out)
PY
   fi
else
   echo "pc_package_existing.sh: NOTICE.txt not found; skipped the adrenotools zip" >&2
fi

echo "--- $OUT"
ls -l "$OUT"
