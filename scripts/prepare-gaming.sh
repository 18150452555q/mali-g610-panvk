#!/system/bin/sh
# prepare-gaming.sh —— 开 iDroid 游戏前清一遍，把 CPU 从"换页/后台"手里抢回来。
#
#   su -c 'sh prepare-gaming.sh'          只做安全项（回收会话 + 丢缓存）
#   su -c 'sh prepare-gaming.sh --apps'   额外停掉下面 BACKGROUND_APPS 列的 App
#
# 为什么需要它（2026-12-29 实测，0.13.0-98）：
#   开游戏前: loadavg 13.7 / 可用内存 2039 MB / swap 2956 MB / 会话 131 / CPU PSI avg10 6.1%
#   清理后  : loadavg 12.1→ 核心利用率 0-8% / 可用 4354 MB / swap 1606 MB / 会话 0 / PSI 1.05%
#   而 kswapd0 曾占到 250%、QQ 后台 332% —— 游戏是在跟它们抢 CPU。
#
# 注意：loadavg 是 1/5/15 分钟指数平均，清完不会立刻掉，要等 1-2 分钟。

PKG=dev.idroid.panel
# 想额外停的后台大户，按需加减（停掉后它们重开就会回来，不丢数据）
BACKGROUND_APPS="com.tencent.mobileqq com.tencent.mm"

avail() { awk '/^MemAvailable/{print int($2/1024)}' /proc/meminfo; }
swapu() { free -m 2>/dev/null | awk '/Swap/{print $3}'; }
sess()  { cat /proc/[0-9]*/cmdline 2>/dev/null | tr '\0' '\n' | grep -c '^/[^ ]*/libikernel\.so$'; }
psi()   { awk '/^some/{for(i=1;i<=NF;i++) if($i ~ /^avg10=/){sub("avg10=","",$i);print $i}}' /proc/pressure/cpu 2>/dev/null; }
say()   { echo "$*"; }

report() {
   say "  loadavg : $(cut -d' ' -f1-3 /proc/loadavg)"
   say "  可用内存: $(avail) MB     swap: $(swapu) MB"
   say "  会话数  : $(sess)          CPU PSI avg10: $(psi)%"
   say "  D 状态(等 I/O): $(ps -A -o STAT 2>/dev/null | grep -c '^D')"
}

say "===== 清理前 ====="
report

say ""
say "===== 1. 回收 iDroid 泄漏的会话 ====="
if [ "$(sess)" -gt 0 ]; then
   am force-stop "$PKG" 2>/dev/null
   sleep 3
   say "  已回收，剩 $(sess) 个"
else
   say "  没有会话，跳过"
fi

if [ "$1" = "--apps" ]; then
   say ""
   say "===== 2. 停掉后台大户 ====="
   for p in $BACKGROUND_APPS; do
      if [ -n "$(pidof "$p" 2>/dev/null)" ]; then
         am force-stop "$p" 2>/dev/null && say "  停了 $p"
      fi
   done
else
   say ""
   say "===== 2. 后台 App 未处理（加 --apps 可停：$BACKGROUND_APPS）====="
fi

say ""
say "===== 3. 丢页面缓存 + 等换页收敛 ====="
sync
echo 1 > /proc/sys/vm/drop_caches 2>/dev/null && say "  drop_caches 完成"
sleep 5

say ""
say "===== 清理后 ====="
report

say ""
say "说明：loadavg 是 1/5/15 分钟平均，要 1-2 分钟才降到真实值；"
say "      真正看是否还卡，盯 CPU PSI avg10（<3% 就很好）和 D 状态数（个位数即可）。"
