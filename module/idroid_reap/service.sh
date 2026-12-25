#!/system/bin/sh
# 启动看门狗（KernelSU late_start service 阶段跑一次）。
MODDIR=${MODDIR:-/data/adb/modules/idroid_reap}
[ -x "$MODDIR/reap.sh" ] || MODDIR=/data/adb/modules/idroid_reap

PERSIST=/data/adb/idroid_reap
LOG=$PERSIST/reap.log
mkdir -p "$PERSIST" 2>/dev/null

log() { echo "[$(date '+%Y-%m-%d %H:%M:%S')] $*" >> "$LOG"; }

log "service.sh started (MODDIR=$MODDIR)"

# 等系统真的起来
i=0
while [ "$(getprop sys.boot_completed)" != "1" ] && [ "$i" -lt 75 ]; do
   sleep 2
   i=$((i + 1))
done

# 按 cmdline 找已经存在的看门狗（pidfile 可能过时，不能只信它）
find_watchdog() {
   for d in /proc/[0-9]*; do
      [ -r "$d/cmdline" ] || continue
      if tr '\0' '\n' < "$d/cmdline" 2>/dev/null | grep -q '/watchdog\.sh$'; then
         echo "${d#/proc/}"
         return
      fi
   done
}

old=$(find_watchdog)
if [ -n "$old" ]; then
   log "stopping previous watchdog (pid $old)"
   kill "$old" 2>/dev/null
   sleep 1
fi
rm -f "$PERSIST/watchdog.pid"

# 后台脱离，不阻塞 KernelSU 的启动流程
if command -v setsid >/dev/null 2>&1; then
   setsid sh "$MODDIR/watchdog.sh" "$MODDIR" >/dev/null 2>&1 &
else
   nohup sh "$MODDIR/watchdog.sh" "$MODDIR" >/dev/null 2>&1 &
fi

sleep 1
now=$(find_watchdog)
if [ -n "$now" ]; then
   echo "$now" > "$PERSIST/watchdog.pid"
   log "watchdog started, pid $now"
else
   log "WARNING: watchdog did not start"
fi
