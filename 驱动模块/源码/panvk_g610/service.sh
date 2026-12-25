#!/system/bin/sh
# Applied on every boot (KernelSU late_start service). Waits for the system to finish booting,
# then makes iDroid's bundled PanVK slot point at this module's driver.
#
# Module directory resolution matters: KernelSU exports MODDIR for module scripts, and $0 is not
# guaranteed to be a path if the script is sourced, so never rely on $0 alone.

case "$0" in
   /*) _self=$0 ;;
   *)  _self=/data/adb/modules/panvk_g610/service.sh ;;
esac
MODDIR=${MODDIR:-$(dirname "$_self")}
[ -f "$MODDIR/lib.sh" ] || MODDIR=/data/adb/modules/panvk_g610

# Fired marker: proves the boot hook ran even if anything below fails. Keep it cheap.
mkdir -p /data/adb/panvk_g610 2>/dev/null
echo "[$(date '+%Y-%m-%d %H:%M:%S')] hook fired: MODDIR=$MODDIR argv0=$0" >> /data/adb/panvk_g610/apply.log

. "$MODDIR/lib.sh"

export PATH=/system/bin:/system/xbin:/vendor/bin:/data/adb/ksu/bin:$PATH

# wait for boot_completed (cap ~150 s, then try anyway)
_i=0
while [ "$(getprop sys.boot_completed)" != "1" ] && [ "$_i" -lt 75 ]; do
   sleep 2
   _i=$((_i + 1))
done

# and for the package service to answer
_i=0
while [ -z "$(pm path "$PANVK_PKG" 2>/dev/null)" ] && [ "$_i" -lt 20 ]; do
   sleep 3
   _i=$((_i + 1))
done

panvk_log "--- boot apply (boot_completed=$(getprop sys.boot_completed)) ---"

if [ -f "$MODDIR/disable_apply" ]; then
   panvk_log "disable_apply present, skipping"
   exit 0
fi

panvk_apply
panvk_log "apply finished (rc=$?)"
