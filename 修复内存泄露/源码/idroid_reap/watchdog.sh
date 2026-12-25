#!/system/bin/sh
# 看门狗主循环：每 INTERVAL 秒检查一次，满足条件才回收。由 service.sh 在后台拉起。
#
# 睡眠按 5 秒切片，这样改 config 里的 INTERVAL 能较快生效，
# 也不会因为一次长 sleep 错过“刚变卡”的窗口。
MODDIR=${1:-/data/adb/modules/idroid_reap}
[ -x "$MODDIR/reap.sh" ] || MODDIR=/data/adb/modules/idroid_reap

PERSIST=/data/adb/idroid_reap
LOG=$PERSIST/reap.log
mkdir -p "$PERSIST" 2>/dev/null

echo $$ > "$PERSIST/watchdog.pid"

trap 'echo "[$(date "+%Y-%m-%d %H:%M:%S")] watchdog stopping (signal)" >> "$LOG"; rm -f "$PERSIST/watchdog.pid"; exit 0' TERM INT

interval() {
   v=$(sed -n 's/^INTERVAL=//p' "$PERSIST/config" 2>/dev/null | tail -1)
   case "$v" in ''|*[!0-9]*|0) echo 60 ;; *) echo "$v" ;; esac
}

while true; do
   sh "$MODDIR/reap.sh" --auto
   target=$(interval)
   slept=0
   while [ "$slept" -lt "$target" ]; do
      sleep 5
      slept=$((slept + 5))
      # INTERVAL 被改小就立刻生效
      if [ "$(interval)" -lt "$target" ]; then target=$(interval); fi
   done
done
