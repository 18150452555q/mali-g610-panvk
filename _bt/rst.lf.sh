#!/system/bin/sh
JB=/data/user/0/dev.idroid.panel/files/root/private/var/containers/Bundle/Application/.jbroot-000114514191980C
T="$JB/usr/libexec/idroid-anisetted"
cp -f /data/local/tmp/anisetted.orig "$T"
chown 10281:10281 "$T"; chmod 755 "$T"
echo "  还原后 sha256: $(sha256sum "$T" | cut -c1-16)   (官方原版应为 8f351c587f505371)"
echo "  大小        : $(stat -c %s "$T")"
am force-stop dev.idroid.panel; sleep 4
monkey -p dev.idroid.panel -c android.intent.category.LAUNCHER 1 >/dev/null 2>&1
i=0
while [ $i -lt 90 ]; do
   sleep 3; i=$((i+3))
   printf 'GET /health HTTP/1.0\r\n\r\n' | nc -w 2 127.0.0.1 6969 2>/dev/null | grep -q ok && { echo "  第 ${i}s 就绪"; break; }
done
echo "  守护进程: $(for d in /proc/[0-9]*; do cat $d/comm 2>/dev/null; done | grep -cE 'idroid-(anisette|nacd|fairplay)') / 3"
echo -n "  client-info: "
printf 'GET /v1/anisette HTTP/1.0\r\n\r\n' | nc -w 6 127.0.0.1 6969 2>/dev/null | tail -1 | grep -o '"X-Idroid-GSA-Client-Info":"[^"]*"'
rm -f /data/local/tmp/anisetted.orig /data/local/tmp/anisetted.patched /data/local/tmp/anisetted.nac /data/local/tmp/ins.sh /data/local/tmp/ins2.sh /data/local/tmp/lc.sh