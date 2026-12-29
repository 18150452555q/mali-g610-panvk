#!/system/bin/sh
# post-update-check.sh —— 手动装完新 APK 后跑一次，一条命令看清四件事：
#   1. 版本变没变
#   2. 自带驱动是哪版、能不能建出设备/正确渲染
#   3. 我们的驱动模块有没有误覆盖官方驱动（disable_apply 还在不在）
#   4. 会话泄漏修没修
PKG=dev.idroid.panel

echo "############ 1. 版本 ############"
dumpsys package $PKG | grep -E 'versionName|lastUpdateTime' | sed 's/^/  /'

echo
echo "############ 2. 自带驱动 ############"
A=$(pm path $PKG | sed -n 's/^package://p' | head -1)
D=$(dirname "$A")/lib/arm64/libvulkan_panfrost.so
echo "  大小: $(stat -c %s "$D") B"
echo "  sha : $(sha256sum "$D" | cut -c1-16)"
echo "  版本: $(strings "$D" 2>/dev/null | grep -oE 'Mesa [0-9.]+-devel \(git-[0-9a-f]+\)' | head -1)"
logcat -c 2>/dev/null
echo "  --- 建设备 ---"
/data/local/tmp/vkprobe "$D" 2>&1 | grep -E 'vkCreateDevice|vkGetDeviceQueue|driverInfo' | sed 's/^/  /'
echo "  --- 真实渲染 ---"
/data/local/tmp/vkclear "$D" 2>&1 | grep -E 'pixels matching|RESULT' | sed 's/^/  /'

echo
echo "############ 3. 驱动模块有没有误覆盖 ############"
if [ -f /data/adb/modules/panvk_g610/disable_apply ]; then
   echo "  disable_apply 在 → 官方驱动不会被替换（正确）"
else
   echo "  ⚠ disable_apply 没了 → 下次开机会被换成旧驱动，跑一次："
   echo "    touch /data/adb/modules/panvk_g610/disable_apply"
fi
mod=$(sha256sum /data/adb/modules/panvk_g610/driver/libvulkan_panfrost.so 2>/dev/null | cut -c1-16)
cur=$(sha256sum "$D" | cut -c1-16)
echo "  当前驱动 $cur / 模块 $mod"
[ "$cur" = "$mod" ] && echo "  ⚠ 现在跑的是我们那份旧驱动，不是官方的" || echo "  ✅ 跑的是官方驱动"

echo
echo "############ 4. 会话泄漏 ############"
echo "  当前会话数: $(cat /proc/[0-9]*/cmdline 2>/dev/null | tr '\0' '\n' | grep -c '^/[^ ]*/libikernel\.so$')"
echo "  （刚启动时看；个位数=修好了，100+ = 没修）"
awk '/^MemAvailable/{print "  可用内存: "int($2/1024)" MB"}' /proc/meminfo
free -m | awk '/Swap/{print "  swap: "$3" MB"}'

echo
echo "############ 结论怎么看 ############"
echo "  第2节 VK_SUCCESS + 4096/4096  -> GPU 能正常跑"
echo "  第2节 VK_ERROR_* 或没有数字   -> 新版本又退化了，需要装回驱动模块："
echo "     rm /data/adb/modules/panvk_g610/disable_apply && /data/adb/modules/panvk_g610/bin/panvkctl apply"
echo "  第4节 100+ 会话                -> 泄漏还在，回收器继续用"
