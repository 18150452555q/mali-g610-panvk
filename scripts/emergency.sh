#!/system/bin/sh
# 场景开关：打开 iDroid（iOS 虚拟机）时允许紧急兜底，平时关闭。
# 复用 reap.sh 现有的 disable_apply 式开关文件机制：/data/adb/idroid_reap/emergency
#   emergency-on.sh  ->  touch 该文件（EMERGENCY 生效）
#   emergency-off.sh ->  rm   该文件
# 为什么这么做：改 config 要重读、要小心 sed 误改，用文件存在与否最简单且可逆。
P=/data/adb/idroid_reap

case "$1" in
  on)
     touch "$P/emergency"
     echo "紧急兜底: 开（iDroid 前台时也会在危急状态回收）"
     ;;
  off)
     rm -f "$P/emergency"
     echo "紧急兜底: 关（前台绝不回收，日常使用推荐）"
     ;;
  status|"")
     if [ -f "$P/emergency" ]; then echo "紧急兜底: 开"; else echo "紧急兜底: 关"; fi
     ;;
  *)
     echo "usage: emergency.sh on|off|status"
     ;;
esac
