#!/system/bin/sh
JB=/data/user/0/dev.idroid.panel/files/root/private/var/containers/Bundle/Application/.jbroot-000114514191980C
T="$JB/usr/libexec/idroid-anisetted"
cp -f /data/local/tmp/anisetted.nac "$T"
chown 10281:10281 "$T"; chmod 755 "$T"
echo "  sha256: $(sha256sum "$T" | cut -c1-16)  (期望 13e462981dd0ee19)"
echo "  大小  : $(stat -c %s "$T")"
am force-stop dev.idroid.panel; sleep 4
monkey -p dev.idroid.panel -c android.intent.category.LAUNCHER 1 >/dev/null 2>&1
i=0
while [ $i -lt 90 ]; do
   sleep 3; i=$((i+3))
   printf 'GET /health HTTP/1.0\r\n\r\n' | nc -w 2 127.0.0.1 6969 2>/dev/null | grep -q ok && { echo "  第 ${i}s 就绪"; break; }
done
echo "  守护进程: $(for d in /proc/[0-9]*; do cat $d/comm 2>/dev/null; done | grep -cE 'idroid-(anisette|nacd|fairplay)') / 3"
echo -n "  当前 client-info: "
printf 'GET /v1/anisette HTTP/1.0\r\n\r\n' | nc -w 6 127.0.0.1 6969 2>/dev/null | tail -1 | grep -o '"X-Idroid-GSA-Client-Info":"[^"]*"'
echo "  --- anisetted 日志 ---"
tail -4 "$JB/tmp/anisetted.log" | cut -c1-140