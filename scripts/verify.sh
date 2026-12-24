#!/system/bin/sh
# On-device self test: create a Vulkan device with the installed PanVK, then do a real GPU
# round-trip (clear an image, copy it back, verify every pixel). No shader compiler needed.
#
# usage: su -c 'sh verify.sh' [path-to-libvulkan_panfrost.so]
#   default: iDroid's currently installed driver
#   tools are looked up next to this script first, then in $PATH, then in the module.

HERE=$(cd "$(dirname "$0")" 2>/dev/null && pwd)
MOD=/data/adb/modules/panvk_g610

find_tool() {
   for d in "$HERE" "$HERE/../tools" "$HERE/tools" "$MOD/bin" /data/local/tmp; do
      [ -x "$d/$1" ] && { echo "$d/$1"; return 0; }
   done
   command -v "$1" 2>/dev/null
}

DRV=$1
if [ -z "$DRV" ]; then
   a=$(pm path dev.idroid.panel 2>/dev/null | sed -n 's/^package://p' | head -1)
   [ -n "$a" ] && DRV=$(dirname "$a")/lib/arm64/libvulkan_panfrost.so
fi
[ -f "$DRV" ] || { echo "driver not found: ${DRV:-<none>}"; exit 1; }

VKP=$(find_tool vkprobe); VKC=$(find_tool vkclear)
[ -n "$VKP" ] || { echo "vkprobe not found (build it: scripts/build-tools.sh)"; exit 1; }
[ -n "$VKC" ] || { echo "vkclear not found (build it: scripts/build-tools.sh)"; exit 1; }

echo "driver: $DRV"
echo "        $(stat -c %s "$DRV") bytes  sha256 $(sha256sum "$DRV" | cut -c1-16)…"
echo
"$VKP" "$DRV"
rc1=$?
echo
"$VKC" "$DRV"
rc2=$?
echo
if [ $rc1 -eq 0 ] && [ $rc2 -eq 0 ]; then
   echo "VERIFY OK: device creation and GPU round-trip both passed"
   exit 0
fi
echo "VERIFY FAILED (vkprobe rc=$rc1, vkclear rc=$rc2)"
exit 1
