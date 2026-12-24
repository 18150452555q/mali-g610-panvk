#!/system/bin/sh
# iDroid 进程回收器：清掉 iDroid 泄漏的 libikernel 会话进程，把内存还回来。
#
# 背景（实测）：iDroid 启动后 10 秒内会 fork 出 100+ 个 libikernel.so 进程，
# 每个 16 线程、常年睡在 futex 上；运行久了会积累到 170+ 个，吃掉 2 GB 以上，
# 导致 zram 疯狂换页、整机卡顿。force-stop 一次能全部回收。
#
# 安全策略：默认只在 iDroid 不是前台应用时才动手（不会打断你正在用的会话）。
#
# usage:
#   su -c 'sh idroid-reap.sh'          # 安全模式：iDroid 在前台就只报告不动手
#   su -c 'sh idroid-reap.sh --force'  # 强制回收（会关掉 iDroid）
#   su -c 'sh idroid-reap.sh --status' # 只看状态

PKG=dev.idroid.panel

count_ik() { ps -A -o NAME 2>/dev/null | grep -c '^libikernel.so$'; }
memfree() { awk '/MemFree/{print int($2/1024)}' /proc/meminfo; }
swapused() { free -m 2>/dev/null | awk '/Swap/{print $3}'; }
foreground() {
   dumpsys activity activities 2>/dev/null | grep -m1 -i 'ResumedActivity' | grep -q "$PKG"
}

report() {
   echo "  libikernel 实例 : $(count_ik)"
   echo "  空闲内存        : $(memfree) MB"
   echo "  swap 已用       : $(swapused) MB"
}

case "$1" in
--status)
   echo "iDroid 内存状态："
   report
   pg=$(pidof libgpuhost.so 2>/dev/null | awk '{print $1}')
   [ -n "$pg" ] && echo "  gpuhost RSS     : $(( $(awk '/VmRSS/{print $2}' /proc/$pg/status 2>/dev/null) / 1024 )) MB"
   exit 0
   ;;
esac

before_ik=$(count_ik)
before_free=$(memfree)

if [ "$before_ik" -lt 10 ]; then
   echo "没有需要回收的进程（libikernel=$before_ik）。"
   report
   exit 0
fi

if foreground && [ "$1" != "--force" ]; then
   echo "iDroid 正在前台运行，跳过（避免打断会话）。"
   echo "要强制回收请加 --force，或先切到桌面。"
   report
   exit 1
fi

echo "回收前："
report
am force-stop "$PKG"
sleep 2
echo
echo "回收后："
report
echo
echo "净释放：$(( $(memfree) - before_free )) MB 内存，$(( before_ik - $(count_ik) )) 个进程"
