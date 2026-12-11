#!/bin/bash
# 为指定架构重编 libarchive / 7z 目标文件（arm64 / arm64e），输出到 obj/<arch>/
set -e
ARCH=${1:?usage: build_thirdparty.sh <arm64|arm64e>}
ROOT=$(cd "$(dirname "$0")/.." && pwd)
cd "$ROOT"
CC=/home/user/ios-toolchain/bin/clang
SDK=/home/user/theos/sdks/iPhoneOS15.6.sdk
CFLAGS="-target ${ARCH}-apple-ios15.0 -isysroot $SDK -O2 -fPIC -DHAVE_CONFIG_H -Wno-everything"
mkdir -p "third_party/libarchive/obj/$ARCH" "third_party/7z/obj/$ARCH"
echo "==> libarchive ($ARCH)"
for f in third_party/libarchive/obj/arm64/*.o; do
  n=$(basename "$f" .o)
  [ -f "third_party/libarchive/$n.c" ] || { echo "skip $n"; continue; }
  $CC $CFLAGS -Ithird_party/libarchive -Ithird_party/lzma_include \
      -c "third_party/libarchive/$n.c" -o "third_party/libarchive/obj/$ARCH/$n.o"
done
echo "==> 7z ($ARCH)"
for f in third_party/7z/obj/arm64/*.o; do
  n=$(basename "$f" .o)
  [ -f "third_party/7z/$n.c" ] || continue
  $CC $CFLAGS -Ithird_party/7z -c "third_party/7z/$n.c" -o "third_party/7z/obj/$ARCH/$n.o"
done
echo "done: $(ls third_party/libarchive/obj/$ARCH/*.o | wc -l) + $(ls third_party/7z/obj/$ARCH/*.o | wc -l)"
