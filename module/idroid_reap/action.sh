#!/system/bin/sh
# KernelSU 模块页的“动作”按钮（ksud module action idroid_reap 也走这里）。
#
# 注意：这里不自己数进程。KernelSU 调 action.sh 时的执行环境未必和 root shell 一样
# （/proc 可见性可能受限），自己数会得到 0。全部判断交给 reap.sh，它在同一个环境里
# 用同一套逻辑算，结论才一致。
MODDIR=${MODDIR:-/data/adb/modules/idroid_reap}
[ -x "$MODDIR/reap.sh" ] || MODDIR=/data/adb/modules/idroid_reap

echo "== iDroid session reaper =="
echo
sh "$MODDIR/reap.sh" --status
echo

pkg=dev.idroid.panel
if dumpsys activity activities 2>/dev/null | grep -m1 -i 'ResumedActivity' | grep -q "$pkg"; then
   echo "iDroid 正在前台，这次不动手，避免打断你正在用的会话。"
   echo "确实要回收：su -c 'sh $MODDIR/reap.sh --force'"
   exit 0
fi

echo "开始回收..."
# --force 内部会判断“没有可回收的进程”并给出提示
sh "$MODDIR/reap.sh" --force
