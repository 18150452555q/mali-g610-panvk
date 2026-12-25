#!/system/bin/sh
# Install-time hook (KernelSU). Must never fail the installation.
ui_print "- iDroid session reaper"
ui_print "- 独立模块：只回收 dev.idroid.panel 泄漏的 libikernel 会话进程"
ui_print "- 看门狗每 60 秒检查，满足阈值且 iDroid 不在前台才动手"
ui_print "- 阈值: /data/adb/idroid_reap/config    手动: reapctl status|now|force"
ui_print "- 卸载本模块不会影响 PanVK 驱动模块"

chmod 0755 "$MODPATH/reap.sh" "$MODPATH/watchdog.sh" "$MODPATH/service.sh" \
           "$MODPATH/uninstall.sh" "$MODPATH/action.sh" 2>/dev/null
chmod 0755 "$MODPATH/bin/reapctl" 2>/dev/null

exit 0
