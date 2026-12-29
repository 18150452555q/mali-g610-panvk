#!/system/bin/sh
JB=/data/user/0/dev.idroid.panel/files/root/private/var/containers/Bundle/Application/.jbroot-000114514191980C
T="$JB/usr/libexec/idroid-anisetted"

echo "===== 1. 安装补丁 ====="
cp -f /data/local/tmp/anisetted.patched "$T"
chown 10281:10281 "$T"
chmod 755 "$T"
echo "  sha256: $(sha256sum "$T" | cut -c1-16)  (期望 f33a62e33f8a838e)"
echo "  大小  : $(stat -c %s "$T")  权限: $(stat -c %A "$T")"
echo "  字符串: $(strings "$T" | grep -o '<MacBookPro[0-9,]*>' | head -1)"

echo
echo "===== 2. 重启 iDroid ====="
am force-stop dev.idroid.panel
sleep 4
monkey -p dev.idroid.panel -c android.intent.category.LAUNCHER 1 2>&1 | tail -1
echo "  等待 anisetted 起来..."
i=0
while [ $i -lt 60 ]; do
   sleep 3; i=$((i+3))
   printf 'GET /health HTTP/1.0\r\n\r\n' | nc -w 2 127.0.0.1 6969 2>/dev/null | grep -q ok && { echo "  第 ${i}s：已就绪"; break; }
done

echo
echo "===== 3. 守护进程状态 ====="
for d in /proc/[0-9]*; do
   c=$(cat "$d/comm" 2>/dev/null)
   case "$c" in idroid-anisette*|idroid-nacd*|idroid-fairplay*) echo "  pid=${d#/proc/}  $c";; esac
done

echo
echo "===== 4. 现在发给苹果的 client-info（关键验证）====="
printf 'GET /v1/anisette HTTP/1.0\r\n\r\n' | nc -w 6 127.0.0.1 6969 2>/dev/null | tail -1 | grep -o '"X-Idroid-GSA-Client-Info":"[^"]*"'

echo
echo "===== 5. anisetted 日志（有没有因签名/格式被拒）====="
tail -6 "$JB/tmp/anisetted.log" 2>/dev/null | cut -c1-150