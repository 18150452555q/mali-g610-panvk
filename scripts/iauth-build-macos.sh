#!/bin/bash
# =============================================================================
# 在 macOS 上编译 iAuth 的 AuthCompat.dylib —— 不需要完整 Xcode
#
#   只用 Command Line Tools 的 clang（约 700 MB）+ theos 的 iOS SDK（约 221 MB），
#   单文件编译约 9 秒。完整 Xcode 约 30 GB，这里不需要。
#
# 用法：
#   ./iauth-build-macos.sh                      # 自动找 ~/build/sdks 下的 SDK
#   ./iauth-build-macos.sh --sdk <path> --src <iauth 源码目录> --out <输出目录>
#
# 准备：
#   xcode-select --install                      # 安装 CLT
#   mkdir -p ~/build && cd ~/build
#   git clone --filter=blob:none --sparse --depth 1 https://github.com/theos/sdks sdks
#   cd sdks && git sparse-checkout set iPhoneOS16.5.sdk
#
# 注意：只编译 AuthCompat.dylib 不需要 mbedtls / apple-auth / unicorn；
#       要编译 idroid-anisetted 或 idroid-nacd 时，需先跑源码里的 build_deps.sh。
# =============================================================================
set -euo pipefail

SDK=""
SRC=""
OUT=""
VERSION="0.7.0-local"

while [ $# -gt 0 ]; do
    case "$1" in
        --sdk)     SDK="$2"; shift 2 ;;
        --src)     SRC="$2"; shift 2 ;;
        --out)     OUT="$2"; shift 2 ;;
        --version) VERSION="$2"; shift 2 ;;
        -h|--help) sed -n '2,25p' "$0"; exit 0 ;;
        *) echo "未知参数: $1" >&2; exit 2 ;;
    esac
done

[ -n "$SDK" ] || SDK="$(ls -d "$HOME"/build/sdks/iPhoneOS*.sdk 2>/dev/null | head -n 1 || true)"
[ -n "$SRC" ] || SRC="$HOME/build/iauth-main"
[ -n "$OUT" ] || OUT="$SRC/out"

[ -d "$SDK" ] || { echo "找不到 iOS SDK，用 --sdk 指定" >&2; exit 1; }
[ -f "$SRC/src/auth_compat.mm" ] || { echo "找不到 $SRC/src/auth_compat.mm，用 --src 指定" >&2; exit 1; }
command -v clang++ >/dev/null || { echo "没有 clang++，先 xcode-select --install" >&2; exit 1; }

mkdir -p "$OUT"

echo "==> SDK     : $SDK"
echo "==> 源码    : $SRC"
echo "==> 版本标记: $VERSION"

# build.sh 用 xcrun --sdk iphoneos 找 SDK；CLT 没有 iOS SDK，所以放一个垫片在前面。
SHIM_DIR="$(mktemp -d)"
trap 'rm -rf "$SHIM_DIR"' EXIT
cat > "$SHIM_DIR/xcrun" <<SHIM
#!/bin/bash
if [ "\$1" = "--sdk" ] && [ "\$2" = "iphoneos" ]; then
    shift 2
    case "\$1" in
        --show-sdk-path) echo "$SDK" ;;
        --show-sdk-version) echo "$(basename "$SDK" | sed 's/iPhoneOS//; s/\.sdk//')" ;;
        *) ;;
    esac
    exit 0
fi
exec /usr/bin/xcrun "\$@"
SHIM
chmod +x "$SHIM_DIR/xcrun"
export PATH="$SHIM_DIR:$PATH"

START=$(date +%s)
clang++ -target arm64e-apple-ios15.0 -isysroot "$SDK" \
    -dynamiclib -std=c++20 -O2 -fobjc-arc -Wall -Wextra \
    -DIDROID_PKG_VERSION="\"$VERSION\"" \
    -install_name @rpath/AuthCompat.dylib \
    -framework Foundation -framework Security \
    "$SRC/src/auth_compat.mm" "$SRC/src/function_hooks.mm" \
    -o "$OUT/AuthCompat.dylib"

codesign -f -s - "$OUT/AuthCompat.dylib"
ELAPSED=$(( $(date +%s) - START ))

echo
echo "==> 完成，${ELAPSED}s"
echo "    架构  : $(lipo -info "$OUT/AuthCompat.dylib" | sed 's/.*: //')"
echo "    大小  : $(stat -f%z "$OUT/AuthCompat.dylib") B"
echo "    sha256: $(shasum -a 256 "$OUT/AuthCompat.dylib" | cut -c1-16)"
echo
echo "部署到设备（先备份原文件）："
cat <<'NEXT'
    adb push out/AuthCompat.dylib /data/local/tmp/AuthCompat.new
    adb shell su -c 'JB=$(ls -d /data/user/0/dev.idroid.panel/files/root/private/var/containers/Bundle/Application/.jbroot-*);
      D=$JB/usr/lib/TweakInject/AuthCompat.dylib;
      cp -p "$D" /data/local/tmp/AuthCompat.orig;
      cp -f /data/local/tmp/AuthCompat.new "$D";
      chown 10281:10281 "$D"; chmod 755 "$D";
      am force-stop dev.idroid.panel'
NEXT
