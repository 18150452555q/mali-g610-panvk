#!/system/bin/sh
# iDroid 会话进程回收器（核心逻辑）。
#
# 背景：iDroid 启动后 10 秒内会 fork 出 100+ 个 libikernel.so 进程，每个都是完整的
# iOS 沙盒会话（16 线程，睡在 futex 上）。它们不退出，会累积到 170+，把内存挤进 zram，
# 整机开始换页变卡。force-stop 一次能全部回收（实测 1.5–2.3 GB）。
#
#   sh reap.sh --status   只报告，不做任何事
#   sh reap.sh --auto     满足条件且 iDroid 不在前台时才回收（看门狗用这个）
#   sh reap.sh --force    无条件回收（会关掉 iDroid）
#   sh reap.sh --count    只打印会话进程数
#
# 判断逻辑（三个我都实测过，缺一个就会误判）：
#   会话进程数 >= MIN_PROCS  且  iDroid 不在前台  且  满足任一“内存压力”信号：
#       可用内存 < MIN_AVAIL_MB  |  swap 已用 > MAX_SWAP_MB  |  PSI full avg10 > PSI_FULL
#
# 为什么不能只看可用内存：这台机器有 6 GB zram，泄漏会被交换区吸收，
# MemAvailable 一直有 2 GB 左右（看着很健康），但 pswpout 一路涨、整机已经在卡。
# 实测：175 个会话时 MemAvailable 仍有 2.1 GB，而 swap 已用 2.9 GB。
#
# 进程计数也踩过两个坑：
#   1) 不能用 ps -A -o NAME —— KernelSU 的 PATH 里 /data/adb/ksu/bin 优先，那里的 busybox
#      ps 不支持 -o NAME（只有 comm/args/...），会静默返回空，计数恒为 0。
#   2) 不能用 /proc/<pid>/comm —— 这些进程把 comm 改成了 "launchd"。
#   所以扫 cmdline：argv[0] 是以 /libikernel.so 结尾的绝对路径。

PKG=dev.idroid.panel
PERSIST=/data/adb/idroid_reap
CONF=$PERSIST/config
LOG=$PERSIST/reap.log

# 默认值（config 里的同名键会覆盖）
MIN_PROCS=100
MIN_AVAIL_MB=800
MAX_SWAP_MB=2600
PSI_FULL=2
# 紧急兜底（默认关）：iDroid 在前台也允许回收，代价是会关掉正在跑的应用
EMERGENCY=0
EMERGENCY_PSI=25
EMERGENCY_AVAIL_MB=400
MAX_LOG_KB=64

mkdir -p "$PERSIST" 2>/dev/null
[ -f "$CONF" ] || cat > "$CONF" <<'EOC'
# iDroid session reaper -- 改完存盘即可，下一轮生效（不用重启）
#
# 总开关：0 只保留手动/按钮，1 允许看门狗自动回收
ENABLED=1
# 1) 会话进程数达到这个值（正常个位数，泄漏时 100+）
MIN_PROCS=100
# 2) 内存压力信号，满足任意一个就认为“已经开始卡了”
#    可用内存低于这个值（MB）
MIN_AVAIL_MB=800
#    swap 已用超过这个值（MB）；本机开机基线约 1700-2000，泄漏后 2900+
MAX_SWAP_MB=2600
#    PSI 内存 full avg10 超过这个百分比（/proc/pressure/memory）
PSI_FULL=2
# 看门狗检查间隔（秒）
INTERVAL=60

# 紧急兜底：iDroid 在前台（你正在玩）也允许回收。
# 实测前台跑久了会出现 kswapd0 占满 8 核、loadavg 25+，那时不回收就是一直卡。
# 判据（满足任一 + 会话数达标）：PSI full avg10 > EMERGENCY_PSI，或可用内存 < EMERGENCY_AVAIL_MB
# 代价：会 force-stop iDroid，正在跑的应用会被关掉。默认 0（关）。
EMERGENCY=0
EMERGENCY_PSI=25
EMERGENCY_AVAIL_MB=400
EOC

# 读配置（只认 KEY=VALUE，忽略注释）
#
# 老版本装的 config 可能缺新加的键（比如升级后多出来的 MAX_SWAP_MB / PSI_FULL）。
# 缺什么就补什么，值取当前默认，这样升级不用手动删文件。
ensure_key() {
   grep -q "^$1=" "$CONF" 2>/dev/null && return
   echo "# (upgrade) $2" >> "$CONF"
   echo "$1=$3" >> "$CONF"
}

if [ -f "$CONF" ]; then
   ensure_key MIN_PROCS    "会话进程数达到这个值才考虑回收" 100
   ensure_key MIN_AVAIL_MB "可用内存低于这个值(MB)算有压力" 800
   ensure_key MAX_SWAP_MB  "swap 已用超过这个值(MB)算有压力" 2600
   ensure_key PSI_FULL     "PSI 内存 full avg10 超过这个值(%)算有压力" 2
   ensure_key EMERGENCY    "1 = iDroid 在前台也允许紧急回收（会关掉正在跑的应用）" 0
   ensure_key EMERGENCY_PSI        "紧急回收的 PSI 阈值(%)" 25
   ensure_key EMERGENCY_AVAIL_MB   "紧急回收的可用内存阈值(MB)" 400
fi

ENABLED=1
if [ -f "$CONF" ]; then
   v=$(sed -n 's/^ENABLED=//p' "$CONF" | tail -1);        [ -n "$v" ] && ENABLED=$v
   v=$(sed -n 's/^MIN_PROCS=//p' "$CONF" | tail -1);      [ -n "$v" ] && MIN_PROCS=$v
   v=$(sed -n 's/^MIN_AVAIL_MB=//p' "$CONF" | tail -1);   [ -n "$v" ] && MIN_AVAIL_MB=$v
   v=$(sed -n 's/^MAX_SWAP_MB=//p' "$CONF" | tail -1);    [ -n "$v" ] && MAX_SWAP_MB=$v
   v=$(sed -n 's/^PSI_FULL=//p' "$CONF" | tail -1);       [ -n "$v" ] && PSI_FULL=$v
   v=$(sed -n 's/^EMERGENCY=//p' "$CONF" | tail -1);      [ -n "$v" ] && EMERGENCY=$v
   v=$(sed -n 's/^EMERGENCY_PSI=//p' "$CONF" | tail -1);  [ -n "$v" ] && EMERGENCY_PSI=$v
   v=$(sed -n 's/^EMERGENCY_AVAIL_MB=//p' "$CONF" | tail -1); [ -n "$v" ] && EMERGENCY_AVAIL_MB=$v
fi

log() {
   echo "[$(date '+%Y-%m-%d %H:%M:%S')] $*" >> "$LOG"
   if [ -f "$LOG" ]; then
      sz=$(stat -c %s "$LOG" 2>/dev/null || echo 0)
      [ "$sz" -gt $((MAX_LOG_KB * 1024)) ] && tail -c $((MAX_LOG_KB * 512)) "$LOG" > "$LOG.tmp" && mv -f "$LOG.tmp" "$LOG"
   fi
}

count_sessions() {
   cat /proc/[0-9]*/cmdline 2>/dev/null | tr '\0' '\n' | grep -c '^/[^ ]*/libikernel\.so$'
}

avail_mb()     { awk '/^MemAvailable:/{print int($2/1024)}' /proc/meminfo 2>/dev/null; }
swap_used_mb() { free -m 2>/dev/null | awk '/Swap/{print $3}'; }

# PSI 内存 full avg10（百分比，整数）。没有 PSI 就返回 0。
psi_full() {
   [ -r /proc/pressure/memory ] || { echo 0; return; }
   v=$(awk '/^full/{for(i=1;i<=NF;i++) if ($i ~ /^avg10=/) {sub("avg10=","",$i); print int($i); exit}}' /proc/pressure/memory 2>/dev/null)
   case "$v" in ''|*[!0-9]*) echo 0 ;; *) echo "$v" ;; esac
}

gpuhost_rss_mb() {
   p=$(pidof libgpuhost.so 2>/dev/null | awk '{print $1}')
   if [ -n "$p" ] && [ -r "/proc/$p/status" ]; then
      awk '/^VmRSS:/{print int($2/1024); exit}' "/proc/$p/status" 2>/dev/null
   else
      echo 0
   fi
}

is_foreground() {
   dumpsys activity activities 2>/dev/null | grep -m1 -i 'ResumedActivity' | grep -q "$PKG"
}

is_installed() { [ -n "$(pm path "$PKG" 2>/dev/null)" ]; }

# 看门狗是否在跑 —— 按 cmdline 扫，不信 pidfile（它会过时：su 会话结束时可能留下旧值）
watchdog_pid() {
   for d in /proc/[0-9]*; do
      [ -r "$d/cmdline" ] || continue
      if tr '\0' '\n' < "$d/cmdline" 2>/dev/null | grep -q '/watchdog\.sh$'; then
         echo "${d#/proc/}"
         return
      fi
   done
}

print_status() {
   echo "iDroid 会话/内存状态"
   echo "  会话进程数      : $(count_sessions)   (阈值 ${MIN_PROCS})"
   echo "  可用内存        : $(avail_mb) MB   (阈值 ${MIN_AVAIL_MB})"
   echo "  swap 已用       : $(swap_used_mb) MB   (阈值 ${MAX_SWAP_MB})"
   echo "  PSI full avg10  : $(psi_full)%   (阈值 ${PSI_FULL}%)"
   echo "  gpuhost RSS     : $(gpuhost_rss_mb) MB"
   wd=$(watchdog_pid)
   if [ -n "$wd" ]; then
      echo "  看门狗          : 运行中 (pid $wd)"
   else
      echo "  看门狗          : 未运行（重启后会自动启动；想立刻开始监控就重启手机）"
   fi
   echo "  自动回收        : $([ "$ENABLED" = 1 ] && echo 开启 || echo 关闭)"
   echo "  配置            : $CONF"
}

do_reap() {
   why="$1"
   n0=$(count_sessions); f0=$(avail_mb); s0=$(swap_used_mb)
   am force-stop "$PKG" 2>/dev/null
   sleep 2
   n1=$(count_sessions); f1=$(avail_mb); s1=$(swap_used_mb)
   log "reaped ($why): sessions $n0 -> $n1, available ${f0}MB -> ${f1}MB, swap ${s0}MB -> ${s1}MB"
   echo "已回收（$why）"
   echo "  会话 $n0 -> $n1   可用内存 ${f0} MB -> ${f1} MB   swap ${s0} MB -> ${s1} MB"
}

case "$1" in
--status)
   print_status
   ;;
--count)
   count_sessions
   ;;
--force)
   is_installed || { echo "iDroid 未安装，没什么可回收的"; exit 0; }
   if [ "$(count_sessions)" -eq 0 ]; then
      echo "没有残留的会话进程，不用回收"
      print_status
      exit 0
   fi
   do_reap "manual force"
   ;;
--auto)
   [ "$ENABLED" = 1 ] || exit 0
   is_installed || exit 0

   n=$(count_sessions)
   [ "$n" -ge "$MIN_PROCS" ] || exit 0

   a=$(avail_mb); s=$(swap_used_mb); p=$(psi_full)
   reason=
   [ "$a" -lt "$MIN_AVAIL_MB" ] && reason="available ${a}MB < ${MIN_AVAIL_MB}"
   [ -z "$reason" ] && [ "$s" -gt "$MAX_SWAP_MB" ] && reason="swap ${s}MB > ${MAX_SWAP_MB}"
   [ -z "$reason" ] && [ "$p" -gt "$PSI_FULL" ] && reason="psi ${p}% > ${PSI_FULL}%"

   if [ -z "$reason" ]; then
      log "auto: $n sessions but no pressure (available ${a}MB, swap ${s}MB, psi ${p}%), holding"
      exit 0
   fi
   if is_foreground; then
      # 前台默认不动手。紧急兜底可以按场景临时打开：
      #   配置 EMERGENCY=1（长期开），或存在 /data/adb/idroid_reap/emergency（按场景开）
      # 后者给"打开 iOS 虚拟机时开、日常关"这种用法用，不用改配置文件。
      if [ "$EMERGENCY" = 1 ] || [ -f "$PERSIST/emergency" ]; then
         ereason=
         [ "$a" -lt "$EMERGENCY_AVAIL_MB" ] && ereason="available ${a}MB < ${EMERGENCY_AVAIL_MB}"
         [ -z "$ereason" ] && [ "$p" -gt "$EMERGENCY_PSI" ] && ereason="psi ${p}% > ${EMERGENCY_PSI}%"
         if [ -n "$ereason" ]; then
            do_reap "EMERGENCY while foreground: $n sessions, $ereason (iDroid will exit)"
            exit 0
         fi
      fi
      log "auto: $n sessions, $reason, but iDroid is foreground -- skipping"
      exit 0
   fi
   do_reap "auto: $n sessions, $reason"
   ;;
*)
   echo "usage: reap.sh --status | --auto | --force | --count"
   exit 1
   ;;
esac
