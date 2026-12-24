#!/usr/bin/env bash
# Build JimVulkan/mali-panvk at f4343750 with the r32p1 (UAPI 1.5) patch on a Linux PC and
# produce the driver packages.
#
# Requirements: Linux (or WSL), git, Android NDK r29+, meson >= 1.4, ninja, python3 (mako,
# packaging, pyyaml), pkg-config, glslangValidator, host clang/LLVM + libclc + the SPIR-V LLVM
# translator of one major version (see panvk build.sh / README).
#
# usage: pc_build_and_package.sh [path-to-android-ndk] [work-dir]
#   The NDK can also come from ANDROID_NDK_HOME / ANDROID_NDK_ROOT.
#   Set PANVK_SRC=/path/to/existing/panvk to reuse an existing fork checkout.
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
NDK="${1:-${ANDROID_NDK_HOME:-${ANDROID_NDK_ROOT:-}}}"
WORK="${2:-$HERE/work}"
FORK_URL="https://github.com/JimVulkan/mali-panvk.git"
FORK_REV="f43437501d8cd8c0733327adaf87d818d86ce64b"
PATCH="$HERE/0001-kbase-add-r32p1-UAPI-1.5-CSF-compat.patch"

if [ -z "$NDK" ] || [ ! -d "$NDK" ]; then
   echo "error: pass the Android NDK path or set ANDROID_NDK_HOME (NDK r29+)" >&2
   exit 1
fi
NDK="$(cd "$NDK" && pwd)"
case "$(uname -s)" in
   Linux*) HOST=linux-x86_64 ;;
   *) echo "error: build on Linux or WSL; PanVK stage 1 needs host LLVM" >&2; exit 1 ;;
esac

for tool in git meson ninja python3 pkg-config glslangValidator; do
   if ! command -v "$tool" >/dev/null 2>&1; then
      echo "error: $tool not found in PATH" >&2
      exit 1
   fi
done

BIN="$NDK/toolchains/llvm/prebuilt/$HOST/bin"
if [ ! -x "$BIN/aarch64-linux-android31-clang" ]; then
   echo "error: no API 31 arm64 compiler in $BIN; use NDK r29+" >&2
   exit 1
fi
if [ ! -f "$PATCH" ]; then
   echo "error: missing $PATCH" >&2
   exit 1
fi

SRC="${PANVK_SRC:-$WORK/panvk}"
mkdir -p "$WORK"
if [ ! -d "$SRC/.git" ]; then
   echo "== cloning $FORK_URL"
   git clone "$FORK_URL" "$SRC"
fi
if ! git -C "$SRC" cat-file -e "$FORK_REV^{commit}" 2>/dev/null; then
   git -C "$SRC" fetch origin "$FORK_REV" 2>/dev/null || git -C "$SRC" fetch origin
fi
echo "== checking out $FORK_REV"
git -C "$SRC" checkout -f "$FORK_REV"
echo "== applying r32p1 compatibility patch"
git -C "$SRC" apply "$PATCH"

echo "== building (stage 1 host tools + stage 2 Android arm64)"
(
   cd "$SRC"
   BUILD_DIR=build-android GRALLOC=1 sh build.sh "$NDK"
)

SO="$SRC/build-android/libvulkan_panfrost.so"
if [ ! -s "$SO" ]; then
   echo "error: build finished without $SO" >&2
   exit 1
fi
if ! "$BIN/llvm-readelf" -h "$SO" | grep -q 'AArch64'; then
   echo "error: $SO is not an AArch64 ELF" >&2
   exit 1
fi
if ! "$BIN/llvm-nm" -D --defined-only "$SO" | grep -q 'vkGetInstanceProcAddr'; then
   echo "warning: vkGetInstanceProcAddr not found in dynamic symbols of $SO" >&2
fi

mkdir -p "$HERE/out"
for z in "$SRC"/dist/mali-panvk-*.zip; do
   [ -f "$z" ] && cp -f "$z" "$HERE/out/"
done

PANVK_OUT="$HERE/out" bash "$HERE/pc_package_existing.sh" "$SO" "$SRC/android/NOTICE.txt"
