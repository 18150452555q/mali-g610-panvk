# shellcheck shell=sh
# Shared helpers for the PanVK kbase module. Sourced by service.sh, uninstall.sh and bin/panvkctl.

PANVK_PKG=dev.idroid.panel
PANVK_PERSIST=/data/adb/panvk_g610
PANVK_LOG=$PANVK_PERSIST/apply.log
PANVK_BACKUP=$PANVK_PERSIST/orig-libvulkan_panfrost.so
PANVK_DRV_NAME=libvulkan_panfrost.so

# MODDIR is set by KernelSU for service/post-fs-data scripts; fall back to the usual path.
PANVK_MOD=${MODDIR:-/data/adb/modules/panvk_g610}
PANVK_DRV=$PANVK_MOD/driver/$PANVK_DRV_NAME

mkdir -p "$PANVK_PERSIST" 2>/dev/null

panvk_log() {
   echo "[$(date '+%Y-%m-%d %H:%M:%S')] $*" >> "$PANVK_LOG"
}

# Same-file test that does not need cmp (toybox has it, but be safe).
panvk_same() {
   [ -f "$1" ] && [ -f "$2" ] || return 1
   if command -v cmp >/dev/null 2>&1; then
      cmp -s "$1" "$2"
   else
      [ "$(stat -c %s "$1" 2>/dev/null)" = "$(stat -c %s "$2" 2>/dev/null)" ]
   fi
}

# iDroid's APK path -> its nativeLibraryDir (extractNativeLibs=true, so the .so are real files).
panvk_libdir() {
   _apk=$(pm path "$PANVK_PKG" 2>/dev/null | sed -n 's/^package://p' | head -1)
   [ -n "$_apk" ] || return 1
   _dir=$(dirname "$_apk")
   [ -d "$_dir/lib/arm64" ] && { echo "$_dir/lib/arm64"; return 0; }
   return 1
}

panvk_prefs() {
   for _p in "/data/user/0/$PANVK_PKG/shared_prefs/panel.xml" \
             "/data/data/$PANVK_PKG/shared_prefs/panel.xml"; do
      [ -f "$_p" ] && { echo "$_p"; return 0; }
   done
   return 1
}

# panvk_pref_set <MODE>
panvk_pref_set() {
   _mode=$1
   _prefs=$(panvk_prefs) || { panvk_log "panel.xml not found (app never started?)"; return 1; }
   grep -q "<string name=\"gpu_driver_mode\">$_mode</string>" "$_prefs" && return 0
   _owner=$(stat -c '%u:%g' "$_prefs" 2>/dev/null)
   _sel=$(stat -c '%C' "$_prefs" 2>/dev/null)
   sed -i "s#<string name=\"gpu_driver_mode\">[^<]*</string>#<string name=\"gpu_driver_mode\">$_mode</string>#" "$_prefs"
   [ -n "$_owner" ] && chown "$_owner" "$_prefs"
   [ -n "$_sel" ] && chcon "$_sel" "$_prefs" 2>/dev/null
   panvk_log "gpu_driver_mode -> $_mode"
}

# Replace the app's driver with the module's build. Keeps the app's original in PANVK_BACKUP.
panvk_apply() {
   [ -f "$PANVK_DRV" ] || { panvk_log "ERROR: module driver missing: $PANVK_DRV"; return 1; }

   _libdir=$(panvk_libdir) || { panvk_log "iDroid ($PANVK_PKG) not installed, nothing to do"; return 0; }
   _target=$_libdir/$PANVK_DRV_NAME

   # Back up the app's own driver. Refresh it when the app was updated: an update replaces the
   # file with a NEW stock driver, so the old backup no longer describes what to restore.
   # (target != module driver) and (target != what we already backed up) => fresh stock from an
   # app update, or first run.
   if [ -f "$_target" ] && ! panvk_same "$_target" "$PANVK_DRV"; then
      if [ ! -f "$PANVK_BACKUP" ]; then
         if cp -f "$_target" "$PANVK_BACKUP" 2>/dev/null; then
            panvk_log "backed up the app's driver -> $PANVK_BACKUP ($(stat -c %s "$PANVK_BACKUP") bytes)"
         else
            panvk_log "WARNING: could not back up $_target"
         fi
      elif ! panvk_same "$_target" "$PANVK_BACKUP"; then
         if cp -f "$_target" "$PANVK_BACKUP" 2>/dev/null; then
            panvk_log "app update detected: refreshed the backup from the new stock driver ($(stat -c %s "$PANVK_BACKUP") bytes)"
         else
            panvk_log "WARNING: could not refresh the backup from $_target"
         fi
      fi
   fi

   if panvk_same "$_target" "$PANVK_DRV"; then
      panvk_log "driver already current in $_libdir"
   else
      am force-stop "$PANVK_PKG" 2>/dev/null
      _tmp=$_libdir/.panvk.tmp
      if cat "$PANVK_DRV" > "$_tmp" 2>/dev/null; then
         chown system:system "$_tmp" 2>/dev/null
         chmod 0755 "$_tmp"
         chcon u:object_r:apk_data_file:s0 "$_tmp" 2>/dev/null
         if mv -f "$_tmp" "$_target"; then
            panvk_log "installed driver -> $_target ($(stat -c %s "$_target") bytes)"
         else
            rm -f "$_tmp"
            panvk_log "ERROR: could not rename into place at $_target"
            return 1
         fi
      else
         rm -f "$_tmp"
         panvk_log "ERROR: cannot write to $_libdir (SELinux?)"
         return 1
      fi
   fi

   panvk_pref_set PANVK
   panvk_write_restore
   return 0
}

# A self-contained rescue script, written outside the module dir so it survives the module being
# deleted without its uninstall hook ever running.
panvk_write_restore() {
   [ -f "$PANVK_BACKUP" ] || return 0
   cat > "$PANVK_PERSIST/restore.sh" <<'EOS'
#!/system/bin/sh
# Put iDroid's own libvulkan_panfrost.so back and return the GPU driver mode to AUTO.
B=/data/adb/panvk_g610/orig-libvulkan_panfrost.so
[ -f "$B" ] || { echo "backup missing: $B"; exit 1; }
A=$(pm path dev.idroid.panel 2>/dev/null | sed -n 's/^package://p' | head -1)
[ -n "$A" ] || { echo "iDroid not installed"; exit 1; }
D=$(dirname "$A")/lib/arm64
am force-stop dev.idroid.panel 2>/dev/null
cp -f "$B" "$D/.panvk.orig"
chown system:system "$D/.panvk.orig" 2>/dev/null
chmod 0755 "$D/.panvk.orig"
chcon u:object_r:apk_data_file:s0 "$D/.panvk.orig" 2>/dev/null
mv -f "$D/.panvk.orig" "$D/libvulkan_panfrost.so"
echo "restored: $(stat -c %s "$D/libvulkan_panfrost.so") bytes"
P=/data/user/0/dev.idroid.panel/shared_prefs/panel.xml
if [ -f "$P" ]; then
   O=$(stat -c '%u:%g' "$P"); S=$(stat -c '%C' "$P" 2>/dev/null)
   sed -i 's#<string name="gpu_driver_mode">[^<]*</string>#<string name="gpu_driver_mode">AUTO</string>#' "$P"
   chown "$O" "$P" 2>/dev/null
   [ -n "$S" ] && chcon "$S" "$P" 2>/dev/null
   echo "gpu mode: $(grep -o 'gpu_driver_mode">[^<]*' "$P" | cut -d'>' -f2)"
fi
EOS
   chmod 0755 "$PANVK_PERSIST/restore.sh"
   panvk_log "rescue script written: $PANVK_PERSIST/restore.sh"
}

# Put the app's original driver back and return the setting to AUTO.
panvk_restore() {
   _libdir=$(panvk_libdir)
   _target=
   [ -n "$_libdir" ] && _target=$_libdir/$PANVK_DRV_NAME

   if [ -f "$PANVK_BACKUP" ] && [ -n "$_target" ] && ! panvk_same "$_target" "$PANVK_BACKUP"; then
      am force-stop "$PANVK_PKG" 2>/dev/null
      _tmp=$_libdir/.panvk.orig
      cat "$PANVK_BACKUP" > "$_tmp" 2>/dev/null && chown system:system "$_tmp" 2>/dev/null &&
         chmod 0755 "$_tmp" && chcon u:object_r:apk_data_file:s0 "$_tmp" 2>/dev/null &&
         mv -f "$_tmp" "$_target" && panvk_log "restored the app's original driver"
   else
      panvk_log "restore: nothing to do (backup missing or already original)"
   fi

   panvk_pref_set AUTO
}
