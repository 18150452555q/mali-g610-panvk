#!/system/bin/sh
# iDroid 场景启动器：只在"要跑 iOS 虚拟机"时开启紧急兜底，退出后关掉。
# 日常用手机不会开，避免后台误伤。
#
#   su -c 'sh idroid-launch.sh'        打开 iDroid + 开紧急兜底
#   su -c 'sh idroid-launch.sh --off'  只关紧急兜底（不启动）
PKG=dev.idroid.panel
P=/data/adb/idroid_reap

if [ "$1" = "--off" ]; then
   rm -f "$P/emergency"
   echo "紧急兜底: 关"
   exit 0
fi

# 1) 先清一遍内存，别让一开机就带着旧会话
if [ -f /data/adb/modules/idroid_reap/bin/reapctl ]; then
   sh /data/adb/modules/idroid_reap/bin/reapctl force 2>/dev/null
fi

# 2) 开紧急兜底
touch "$P/emergency"
echo "紧急兜底: 开（这台 iDroid 前台也会在危急时回收）"

# 3) 拉起 iDroid
am start -n $PKG/.MainActivity >/dev/null 2>&1 && echo "iDroid 已启动"
echo
echo "玩完记得关：sh /data/local/tmp/idroid-launch.sh --off"
