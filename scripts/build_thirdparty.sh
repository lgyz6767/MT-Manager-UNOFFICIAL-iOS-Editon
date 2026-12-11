#!/usr/bin/env bash
# 编译第三方静态目标文件（libarchive / 7z / lua），输出到 third_party/*/obj/<arch>/
#
#   ./scripts/build_thirdparty.sh arm64
#   ./scripts/build_thirdparty.sh arm64 arm64e
#
# 需要 THEOS（用其中的 iOS clang 与 SDK），其余参数可用环境变量覆盖：
#   SDK=...  CC=...  IOS_MIN=15.0  ARCH=...
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

: "${THEOS:?请先 export THEOS=<theos 路径>}"
pick_sdk() {
  if [ -d "$THEOS/sdks/iPhoneOS16.5.sdk" ]; then
    echo "$THEOS/sdks/iPhoneOS16.5.sdk"
  else
    ls -d "$THEOS"/sdks/iPhoneOS*.sdk 2>/dev/null | sort -V | tail -1
  fi
}
SDK="${SDK:-$(pick_sdk)}"
CC="${CC_IOS:-$THEOS/toolchain/linux/iphone/bin/clang}"
IOS_MIN="${IOS_MIN:-15.0}"

[ "$#" -ge 1 ] || { echo "用法: $0 <arch> [arch...]" >&2; exit 1; }
[ -d "$SDK" ] || { echo "找不到 SDK: $SDK" >&2; exit 1; }

COMMON_CFLAGS=(-O2 -fPIC -w "-mios-version-min=${IOS_MIN}")

for ARCH in "$@"; do
  CFLAGS=(-target "${ARCH}-apple-ios${IOS_MIN}" -isysroot "$SDK" "${COMMON_CFLAGS[@]}")

  echo "==> libarchive ($ARCH)"
  mkdir -p "third_party/libarchive/obj/$ARCH" "third_party/libarchive/wobj/$ARCH"
  while read -r name; do
    [ -n "$name" ] || continue
    src="third_party/libarchive/$name.c"
    [ -f "$src" ] || { echo "  缺源文件 $src" >&2; exit 1; }
    "$CC" "${CFLAGS[@]}" -DHAVE_CONFIG_H \
      -Ithird_party/libarchive -Ithird_party/lzma_include \
      -c "$src" -o "third_party/libarchive/obj/$ARCH/$name.o"
  done < scripts/libarchive_reader.txt

  while read -r name; do
    [ -n "$name" ] || continue
    src="third_party/libarchive/$name.c"
    [ -f "$src" ] || { echo "  缺源文件 $src" >&2; exit 1; }
    "$CC" "${CFLAGS[@]}" -DHAVE_CONFIG_H -D__LIBARCHIVE_BUILD \
      -Ithird_party/libarchive -Ithird_party/lzma_include \
      -c "$src" -o "third_party/libarchive/wobj/$ARCH/$name.o"
  done < scripts/libarchive_writer.txt

  echo "==> 7-Zip ($ARCH)"
  mkdir -p "third_party/7z/obj/$ARCH"
  while read -r name; do
    [ -n "$name" ] || continue
    src="third_party/7z/$name.c"
    [ -f "$src" ] || { echo "  缺源文件 $src" >&2; exit 1; }
    "$CC" "${CFLAGS[@]}" -Ithird_party/7z -c "$src" -o "third_party/7z/obj/$ARCH/$name.o"
  done < scripts/7z_sources.txt

  echo "==> Lua 5.4 ($ARCH)"
  mkdir -p "third_party/lua/obj/$ARCH"
  while read -r name; do
    [ -n "$name" ] || continue
    src="third_party/lua/src/$name.c"
    [ -f "$src" ] || { echo "  缺源文件 $src" >&2; exit 1; }
    "$CC" "${CFLAGS[@]}" -DLUA_USE_IOS -Ithird_party/lua/src \
      -c "$src" -o "third_party/lua/obj/$ARCH/$name.o"
  done < scripts/lua_sources.txt

done

echo "完成："
for ARCH in "$@"; do
  printf '  %s: libarchive %s + writer %s / 7z %s / lua %s\n' "$ARCH" \
    "$(ls third_party/libarchive/obj/$ARCH | wc -l)" \
    "$(ls third_party/libarchive/wobj/$ARCH | wc -l)" \
    "$(ls third_party/7z/obj/$ARCH | wc -l)" \
    "$(ls third_party/lua/obj/$ARCH | wc -l)"
done