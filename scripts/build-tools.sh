#!/usr/bin/env bash
# Cross-build the probe tools for Android arm64 with the Android NDK.
#
#   scripts/build-tools.sh [/path/to/android-ndk] [-o outdir]
#
# Defaults: $ANDROID_NDK_HOME / $ANDROID_NDK_ROOT, output to ./tools.
# Works with the Windows NDK too when run under Git Bash / MSYS (it only needs clang and it
# accepts the .cmd wrappers' directory).
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
NDK="${1:-${ANDROID_NDK_HOME:-${ANDROID_NDK_ROOT:-}}}"
OUT="${2:-$ROOT/tools}"
API=31

if [ -z "$NDK" ] || [ ! -d "$NDK" ]; then
   echo "error: pass the Android NDK path (r29+) or set ANDROID_NDK_HOME" >&2
   exit 1
fi

case "$(uname -s)" in
   Linux*)  HOST=linux-x86_64 ;;
   Darwin*) HOST=darwin-x86_64 ;;
   MINGW*|MSYS*|CYGWIN*) HOST=windows-x86_64 ;;
   *) echo "error: unsupported host $(uname -s)" >&2; exit 1 ;;
esac

BIN="$NDK/toolchains/llvm/prebuilt/$HOST/bin"
CC="$BIN/aarch64-linux-android$API-clang"
if [ ! -e "$CC" ]; then
   echo "error: no $CC -- use NDK r29+ (API $API arm64)" >&2
   exit 1
fi

mkdir -p "$OUT"
for src in vkprobe vkclear probe csif vkbench; do
   extra=""
   [ "$src" = vkprobe ] && extra="-ldl"
   [ "$src" = vkclear ] && extra="-ldl"
   [ "$src" = vkbench ] && extra="-ldl"
   echo "== $src"
   # shellcheck disable=SC2086
   "$CC" -O2 -Wall -static-libstdc++ -o "$OUT/$src" "$ROOT/src/$src.c" $extra
done

echo
echo "built into $OUT:"
for f in vkprobe vkclear probe csif vkbench; do
   printf '  %-8s %s\n' "$f" "$(stat -c %s "$OUT/$f" 2>/dev/null || stat -f %z "$OUT/$f") bytes"
done
