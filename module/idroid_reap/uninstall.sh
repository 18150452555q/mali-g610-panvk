#!/system/bin/sh
# 卸载：停掉看门狗，清掉运行期文件。回收本身不改任何持久状态，所以没有需要“还原”的东西。
PERSIST=/data/adb/idroid_reap

# 按 cmdline 找（pidfile 可能过时）
find_watchdogs() {
   for d in /proc/[0-9]*; do
      [ -r "$d/cmdline" ] || continue
      if tr '\0' '\n' < "$d/cmdline" 2>/dev/null | grep -q '/watchdog\.sh$'; then
         echo "${d#/proc/}"
      fi
   done
}

for p in $(find_watchdogs); do
   kill "$p" 2>/dev/null
done
sleep 1
for p in $(find_watchdogs); do
   kill -9 "$p" 2>/dev/null
done

rm -f "$PERSIST/watchdog.pid"
echo "[$(date '+%Y-%m-%d %H:%M:%S')] module uninstalled, watchdog stopped" >> "$PERSIST/reap.log" 2>/dev/null
