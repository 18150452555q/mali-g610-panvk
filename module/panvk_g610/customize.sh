#!/system/bin/sh
# Install-time hook (KernelSU). Must never fail the installation.
ui_print "- PanVK kbase for Mali-G610 (r32p1 / kbase UAPI 1.5)"
ui_print "- driver: Mesa 26.3.0-devel git-795ca7ff3e (panvk-kbase)"
ui_print "- target: dev.idroid.panel  ->  lib/arm64/libvulkan_panfrost.so"
ui_print "- the app's own driver is backed up; uninstalling restores it"
ui_print "- extra: panvkctl reap  -- frees RAM from iDroid's leaked session processes"

chmod 0755 "$MODPATH/service.sh" "$MODPATH/uninstall.sh" "$MODPATH/lib.sh" 2>/dev/null
chmod 0755 "$MODPATH/bin/panvkctl" "$MODPATH/bin/idroid-reap.sh" 2>/dev/null
chmod 0755 "$MODPATH/bin/vkclear" "$MODPATH/bin/vkprobe" 2>/dev/null

exit 0
