#!/system/bin/sh
# Put iDroid's own libvulkan_panfrost.so back and return the GPU driver mode to AUTO.
#
# Self-contained on purpose: this is also the rescue script the module writes to
# /data/adb/panvk_g610/restore.sh, so it must keep working after the module dir is deleted.
#
# usage: su -c 'sh install_working_driver.sh --rollback'      (same as rollback_idroid_driver.sh)
#        su -c 'sh install_working_driver.sh <libvulkan_panfrost.so>'

PKG=dev.idroid.panel
PERSIST=/data/adb/panvk_g610
BK=$PERSIST/orig-libvulkan_panfrost.so
NAME=libvulkan_panfrost.so

libdir() {
   a=$(pm path "$PKG" 2>/dev/null | sed -n 's/^package://p' | head -1)
   [ -n "$a" ] || return 1
   d=$(dirname "$a")/lib/arm64
   [ -d "$d" ] && { echo "$d"; return 0; }
   return 1
}

prefs() {
   for p in "/data/user/0/$PKG/shared_prefs/panel.xml" "/data/data/$PKG/shared_prefs/panel.xml"; do
      [ -f "$p" ] && { echo "$p"; return 0; }
   done
   return 1
}

set_mode() {
   p=$(prefs) || return 0
   o=$(stat -c '%u:%g' "$p"); s=$(stat -c '%C' "$p" 2>/dev/null)
   sed -i "s#<string name=\"gpu_driver_mode\">[^<]*</string>#<string name=\"gpu_driver_mode\">$1</string>#" "$p"
   chown "$o" "$p" 2>/dev/null
   [ -n "$s" ] && chcon "$s" "$p" 2>/dev/null
   echo "   gpu_driver_mode = $1"
}

[ "$(id -u)" = 0 ] || { echo "run as root (su)"; exit 1; }
mkdir -p "$PERSIST"

if [ "$1" = "--rollback" ] || [ "$1" = "restore" ] || [ -z "$1" ]; then
   d=$(libdir) || { echo "iDroid not installed"; exit 1; }
   [ -f "$BK" ] || { echo "no backup at $BK"; exit 1; }
   am force-stop "$PKG" 2>/dev/null
   cp -f "$BK" "$d/.panvk.tmp"
   chown system:system "$d/.panvk.tmp"; chmod 0755 "$d/.panvk.tmp"
   chcon u:object_r:apk_data_file:s0 "$d/.panvk.tmp" 2>/dev/null
   mv -f "$d/.panvk.tmp" "$d/$NAME"
   echo "restored iDroid's own driver: $(stat -c %s "$d/$NAME") bytes"
   set_mode AUTO
   exit 0
fi

[ -f "$1" ] || { echo "no such file: $1"; exit 1; }
d=$(libdir) || { echo "iDroid not installed"; exit 1; }
if [ ! -f "$BK" ]; then
   cp -f "$d/$NAME" "$BK" && echo "backed up iDroid's driver -> $BK"
fi
am force-stop "$PKG" 2>/dev/null
cp -f "$1" "$d/.panvk.tmp"
chown system:system "$d/.panvk.tmp"; chmod 0755 "$d/.panvk.tmp"
chcon u:object_r:apk_data_file:s0 "$d/.panvk.tmp" 2>/dev/null
mv -f "$d/.panvk.tmp" "$d/$NAME"
echo "installed: $(stat -c %s "$d/$NAME") bytes"
set_mode PANVK
