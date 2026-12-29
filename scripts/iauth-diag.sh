#!/system/bin/sh
# ============================================================================
# iAuth / Apple 账户插件诊断（只读，不改任何东西）
#
#   sh iauth-diag.sh
#
# 背景：iDroid 的越狱根不在 iOS 根目录，而是
#   private/var/containers/Bundle/Application/.jbroot-*
# 插件（ellekit 注入器、appleauth、三个守护进程）都装在那一层里。
# 只看 /usr/lib 会得出"没装"的错误结论。
#
# 2026-12-30 实测结论：本脚本报告的链路全部正常时，登录仍可能失败
# 并提示「验证失败」——那是 iDroid 上游已知问题 #2377，不是装错。
# ============================================================================

R=/data/user/0/dev.idroid.panel/files/root
JB=$(ls -d "$R"/private/var/containers/Bundle/Application/.jbroot-* 2>/dev/null | head -1)

say() { echo "$@"; }
hr()  { echo "------------------------------------------------------------"; }

say "########## 0. 越狱根 ##########"
if [ -z "$JB" ]; then
   say "  ！没找到 .jbroot-*，越狱环境尚未建立（先在 iOS 里装 IRISIN / 插件）"
   exit 1
fi
say "  $JB"
say "  iDroid: $(dumpsys package dev.idroid.panel 2>/dev/null | grep -m1 versionName | tr -d ' ')"

hr
say "########## 1. 插件文件（0.7.0 的清单） ##########"
for p in usr/lib/ellekit/libinjector.dylib \
         usr/lib/TweakInject/AuthCompat.dylib \
         usr/lib/TweakInject/AuthCompat.plist \
         usr/libexec/idroid-anisetted \
         usr/libexec/idroid-nacd \
         usr/libexec/idroid-fairplayd \
         Library/LaunchDaemons/dev.idroid.ext.anisetted.plist ; do
   if [ -e "$JB/$p" ]; then
      say "  OK   $p  $(stat -c %s "$JB/$p") B"
   else
      say "  缺失 $p"
   fi
done

hr
say "########## 2. 守护进程（comm 会被截断成 15 字符） ##########"
n=0
for d in /proc/[0-9]*; do
   [ -r "$d/comm" ] || continue
   c=$(cat "$d/comm" 2>/dev/null)
   case "$c" in
      idroid-anisette*|idroid-nacd*|idroid-fairplay*)
         say "  pid=${d#/proc/}  $c"
         n=$((n+1)) ;;
   esac
done
[ "$n" = 0 ] && say "  ！一个都没跑"
say "  合计: $n / 3"

hr
say "########## 3. 端口与健康 ##########"
for p in 6969 6968 19836; do
   o=$(printf 'GET /health HTTP/1.0\r\n\r\n' | nc -w 2 127.0.0.1 "$p" 2>/dev/null | head -1)
   say "  $p  ${o:-无响应}"
done
say ""
say "  anisette /health:"
printf 'GET /health HTTP/1.0\r\n\r\n' | nc -w 3 127.0.0.1 6969 2>/dev/null | tail -1 | sed 's/^/    /'

hr
say "########## 4. 插件注入记录（最近） ##########"
tail -5 "$JB/tmp/auth-compat.log" 2>/dev/null | cut -c1-170 | sed 's/^/  /'

hr
say "########## 5. 登录失败的关键指纹 ##########"
L="$JB/tmp/auth-compat.log"
if [ -f "$L" ]; then
   say "  GSA 拒绝身份次数 : $(grep -c 'GSA refused the identity' "$L" 2>/dev/null)"
   say "  nat_erase 总次数 : $(grep -c 'nat_erase' "$L" 2>/dev/null)"
   say "  AIAS op=init     : $(grep -c 'AIASSession.*op=init' "$L" 2>/dev/null)"
   say "  AIAS op=complete : $(grep -c 'AIASSession.*op=complete' "$L" 2>/dev/null)"
   say "  （op=init 有、op=complete 无 = 认证请求没走完，属 #2377 特征）"
fi

hr
say "########## 6. 崩溃（0.13 的 #5548 已由 0.14 修复，这里应无新增） ##########"
say "  GSSCred 崩溃报告: $(ls "$R"/private/var/mobile/Library/Logs/CrashReporter/GSSCred-*.ips 2>/dev/null | wc -l) 个"
ls -t "$R"/private/var/mobile/Library/Logs/CrashReporter/GSSCred-*.ips 2>/dev/null | head -1 | \
   while read f; do say "  最近一次: $(stat -c '%y' "$f" | cut -d. -f1)"; done

hr
say "########## 7. 原始日志位置（报告问题时附上） ##########"
say "  $JB/tmp/auth-compat.log"
say "  $JB/tmp/anisetted.log"
say "  $JB/tmp/nacd.log"
say "  $JB/tmp/fairplayd.log"
