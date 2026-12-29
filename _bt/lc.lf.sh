#!/system/bin/sh
JB=/data/user/0/dev.idroid.panel/files/root/private/var/containers/Bundle/Application/.jbroot-000114514191980C
BK=/data/local/tmp/iauth-bin-backup

echo "===== 1. 哪些文件含 MacBookPro13,3 ====="
for f in \
   "$JB/usr/libexec/idroid-anisetted" \
   "$JB/usr/libexec/idroid-nacd" \
   "$JB/usr/libexec/idroid-fairplayd" \
   "$JB/usr/libexec/idroid-auth-selftest" \
   "$JB/usr/lib/TweakInject/AuthCompat.dylib" \
   "$JB/Applications/AppleAuthImporter.app/AppleAuthImporter" ; do
   [ -f "$f" ] || continue
   n=$(strings "$f" 2>/dev/null | grep -c 'MacBookPro13,3')
   hit=$(grep -c 'MacBookPro13,3' "$f" 2>/dev/null)
   printf '  %-46s strings命中=%s  直接命中=%s  %s B\n' "$(basename "$f")" "$n" "$hit" "$(stat -c %s "$f")"
done

echo
echo "===== 2. 完整字符串（看同一行里还有什么）====="
for f in "$JB/usr/libexec/idroid-anisetted" "$JB/usr/lib/TweakInject/AuthCompat.dylib"; do
   [ -f "$f" ] || continue
   echo "  --- $(basename "$f") ---"
   strings "$f" 2>/dev/null | grep 'MacBookPro13,3' | head -3 | sed 's/^/    /'
done

echo
echo "===== 3. 备份原始二进制（可回滚）====="
rm -rf "$BK"; mkdir -p "$BK"
for f in "$JB/usr/libexec/idroid-anisetted" "$JB/usr/lib/TweakInject/AuthCompat.dylib"; do
   [ -f "$f" ] || continue
   cp -p "$f" "$BK/$(basename "$f")" && \
     echo "  已备份 $(basename "$f")  $(sha256sum "$f" | cut -c1-16)"
done
ls -l "$BK" | sed 's/^/  /'

echo
echo "===== 4. 确认 /var/jb 确实不存在（降级无效的依据）====="
R=/data/user/0/dev.idroid.panel/files/root
for p in "$R/var/jb" "$R/private/var/jb"; do
   [ -e "$p" ] && echo "  存在: $p" || echo "  不存在: $p"
done
