#!/system/bin/sh
# iDroid 场景启动器：只在"要跑 iOS 虚拟机"时开启紧急兜底，退出后关掉。
# 日常用手机不会开，避免后台误伤。
#
#   su -c 'sh <本文件路径>'           清内存 + 开紧急兜底 + 启动 iDroid
#   su -c 'sh <本文件路径> --off'     只关紧急兜底（不启动）
#   su -c 'sh <本文件路径> --status'  看当前状态
PKG=dev.idroid.panel
P=/data/adb/idroid_reap
MOD=/data/adb/modules/idroid_reap

# 解析自己的路径，提示里给出的命令才能直接复制粘贴
case "$0" in
   /*) SELF=$0 ;;
   *)  SELF=$P/idroid-launch.sh ;;
esac

case "$1" in
--off)
   rm -f "$P/emergency"
   echo "紧急兜底: 关（日常态，前台不会回收）"
   exit 0
   ;;
--status)
   [ -f "$P/emergency" ] && echo "紧急兜底: 开" || echo "紧急兜底: 关"
   exit 0
   ;;
esac

# 1) 先清一遍内存，别让启动就带着上一轮泄漏的会话
if [ -f "$MOD/reap.sh" ]; then
   sh "$MOD/reap.sh" --force 2>/dev/null | head -3
fi

# 2) 开紧急兜底
touch "$P/emergency"
echo "紧急兜底: 开（iDroid 在前台、且已危急时也会回收）"

# 3) 拉起 iDroid
am start -n $PKG/.MainActivity >/dev/null 2>&1 && echo "iDroid 已启动"
echo
echo "玩完记得关："
echo "  su -c 'sh $SELF --off'"
