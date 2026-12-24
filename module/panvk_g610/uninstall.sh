#!/system/bin/sh
# KernelSU runs this when the module is removed: put iDroid's own driver back and return the
# GPU driver setting to AUTO, so uninstalling really undoes everything.

case "$0" in
   /*) _self=$0 ;;
   *)  _self=/data/adb/modules/panvk_g610/uninstall.sh ;;
esac
MODDIR=${MODDIR:-$(dirname "$_self")}
[ -f "$MODDIR/lib.sh" ] || MODDIR=/data/adb/modules/panvk_g610

mkdir -p /data/adb/panvk_g610 2>/dev/null
echo "[$(date '+%Y-%m-%d %H:%M:%S')] uninstall hook fired (MODDIR=$MODDIR)" >> /data/adb/panvk_g610/apply.log

. "$MODDIR/lib.sh"

export PATH=/system/bin:/system/xbin:/vendor/bin:/data/adb/ksu/bin:$PATH

panvk_log "--- module uninstall: restoring ---"
panvk_restore
panvk_log "uninstall restore finished"
